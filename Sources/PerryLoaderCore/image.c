// Mach-O image mapping, dependency loading, initializers and entry.

#define _GNU_SOURCE
#include "image.h"
#include "perry_cache.h"
#include "log.h"
#include "native_frameworks.h"
#include "perry_interface.h"

#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <link.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/statvfs.h>
#include <unistd.h>

#ifndef MAP_FIXED_NOREPLACE
#define MAP_FIXED_NOREPLACE 0x100000
#endif

static size_t host_page_size;

// MARK: - Loader setup

static void add_library_dir(perry_loader *loader, const char *dir) {
    loader->library_dirs = realloc(loader->library_dirs, sizeof(char *) * (loader->library_dir_count + 1));
    loader->library_dirs[loader->library_dir_count++] = strdup(dir);
}

void perry_loader_init(perry_loader *loader) {
    memset(loader, 0, sizeof(*loader));
    loader->images_tail = &loader->images;
    host_page_size = (size_t)sysconf(_SC_PAGESIZE);
    if (host_page_size > 0x4000)
        perry_fatal("host page size %zu is larger than the 16 KB Mach-O segment alignment", host_page_size);

#if defined(__powerpc__) && !defined(__powerpc64__)
    perry_ppc_note_thread();
#endif

    const char *env = getenv("PERRY_LIBRARY_PATH");
    if (env) {
        char *copy = strdup(env);
        for (char *save = NULL, *dir = strtok_r(copy, ":", &save); dir; dir = strtok_r(NULL, ":", &save))
            add_library_dir(loader, dir);
        free(copy);
    }

    // Swift's runtime and overlays are Darwin's own Mach-O libraries, such
    // as the iOS Simulator's (RuntimeRoot/usr/lib/swift), loaded like the
    // app's: their classes are Objective-C classes, laid out as Darwin's.
    const char *swift = getenv("PERRY_SWIFT_RUNTIME");
    if (swift && *swift)
        loader->swift_runtime_dir = strdup(swift);

    // Native mode: Apple's own libraries from a Mac OS X install, above
    // the kernel boundary that stays Perry's (native_boundary).
    const char *darwin_root = getenv("PERRY_DARWIN_ROOT");
    if (darwin_root && *darwin_root) {
        char resolved[PATH_MAX];
        loader->darwin_root = strdup(realpath(darwin_root, resolved) ? resolved : darwin_root);
        const char *native = getenv("PERRY_NATIVE");
        loader->native = native && *native && strcmp(native, "0") != 0;
    } else if (getenv("PERRY_NATIVE") && strcmp(getenv("PERRY_NATIVE"), "0") != 0) {
        perry_fatal("PERRY_NATIVE needs PERRY_DARWIN_ROOT, a Mac OS X install (Scripts/extract-darwin-root)");
    }

    char exe[PATH_MAX];
    ssize_t len = readlink("/proc/self/exe", exe, sizeof(exe) - 1);
    if (len > 0) {
        exe[len] = 0;
        char *slash = strrchr(exe, '/');
        if (slash) {
            *slash = 0;
            char dir[PATH_MAX + 32];
            add_library_dir(loader, exe);
            snprintf(dir, sizeof(dir), "%s/../lib/perry", exe);
            add_library_dir(loader, dir);
            // An installation's own Swift runtime, for programs started
            // without PERRY_SWIFT_RUNTIME (through binfmt_misc, a launcher
            // or a service).
            struct stat info;
            snprintf(dir, sizeof(dir), "%s/swift-runtime", exe);
            if (!loader->swift_runtime_dir && stat(dir, &info) == 0 && S_ISDIR(info.st_mode))
                loader->swift_runtime_dir = strdup(dir);
        }
    }
}

static void release_segment_gaps(perry_image *image);

// MARK: - Address helpers

void *perry_image_vmaddr(const perry_image *image, uint64_t unslid) {
    return (void *)(uintptr_t)(unslid + (uint64_t)image->slide);
}

void *perry_image_fileoff(const perry_image *image, uint64_t fileoff) {
    for (uint32_t i = 0; i < image->segment_count; i++) {
        const perry_segment *seg = &image->segments[i];
        if (seg->mapped && seg->filesize && fileoff >= seg->fileoff && fileoff < seg->fileoff + seg->filesize)
            return perry_image_vmaddr(image, seg->vmaddr + (fileoff - seg->fileoff));
    }
    return NULL;
}

const section_t *perry_image_section(const perry_image *image, const char *segname, const char *sectname) {
    for (uint32_t i = 0; i < image->segment_count; i++) {
        const perry_segment *seg = &image->segments[i];
        if (segname && strncmp(seg->name, segname, 16) != 0)
            continue;
        for (uint32_t j = 0; j < seg->nsects; j++)
            if (strncmp(seg->sections[j].sectname, sectname, 16) == 0)
                return &seg->sections[j];
    }
    return NULL;
}

const char *perry_platform_name(uint32_t platform) {
    switch (platform) {
    case PLATFORM_MACOS: return "macOS";
    case PLATFORM_IOS: return "iOS";
    case PLATFORM_TVOS: return "tvOS";
    case PLATFORM_WATCHOS: return "watchOS";
    case PLATFORM_MACCATALYST: return "Mac Catalyst";
    case PLATFORM_IOSSIMULATOR: return "iOS Simulator";
    case 0: return "unknown";
    default: return "other";
    }
}

static char *dirname_of(const char *path) {
    const char *slash = strrchr(path, '/');
    if (!slash)
        return strdup(".");
    return strndup(path, (size_t)(slash - path));
}

// The directory of an image's file with symbolic links resolved, as dyld
// takes @loader_path: a library reached through a link (Swift Playgrounds'
// host/lib_InternalSwiftScan.dylib, a link to compiler/lib_InternalSwiftScan.dylib)
// finds the libraries beside the file itself.
static char *real_dirname_of(const char *path) {
    char resolved[PATH_MAX];
    if (realpath(path, resolved))
        return dirname_of(resolved);
    return dirname_of(path);
}

static bool file_exists(const char *path) {
    struct stat st;
    return stat(path, &st) == 0 && S_ISREG(st.st_mode);
}

// MARK: - File access

typedef struct macho_file {
    uint8_t *map;
    size_t map_size;
    const uint8_t *data;   // start of the slice for this loader's architecture
    size_t size;
    int fd;             // to map segments from, or -1 to copy them
} macho_file;

// Universal headers are big-endian, as ppc is: they swap only on a
// little-endian loader.
#if __BYTE_ORDER__ == __ORDER_BIG_ENDIAN__
static uint32_t be32(uint32_t v) { return v; }
static uint64_t be64(uint64_t v) { return v; }
#else
static uint32_t be32(uint32_t v) { return __builtin_bswap32(v); }
static uint64_t be64(uint64_t v) { return __builtin_bswap64(v); }
#endif

#if defined(__x86_64__)
#define NATIVE_CPU_TYPE CPU_TYPE_X86_64
#define NATIVE_CPU_NAME "x86_64"
#elif defined(__i386__)
#define NATIVE_CPU_TYPE CPU_TYPE_I386
#define NATIVE_CPU_NAME "i386"
#elif defined(__powerpc__)
#define NATIVE_CPU_TYPE CPU_TYPE_POWERPC
#define NATIVE_CPU_NAME "ppc"
#elif defined(__LP64__)
#define NATIVE_CPU_TYPE CPU_TYPE_ARM64
#define NATIVE_CPU_NAME "arm64"
#else
#define NATIVE_CPU_TYPE CPU_TYPE_ARM
#define NATIVE_CPU_NAME "armv7"
#endif

// Whether this loader can run a slice of the architecture given. A 64-bit
// loader runs arm64 (not arm64e); a 32-bit one runs armv7 and its variants
// and armv6, whose code the armv7 cores run. A ppc one runs every 32-bit
// PowerPC slice, the G5's (970) included, though a G4 cannot run that.
static bool cpu_supported(int32_t cputype, int32_t cpusubtype) {
    uint32_t sub = (uint32_t)cpusubtype & ~CPU_SUBTYPE_MASK;
    if (cputype != NATIVE_CPU_TYPE)
        return false;
#if defined(__x86_64__) || defined(__i386__) || defined(__powerpc__)
    (void)sub;
    return true;
#elif defined(__LP64__)
    return sub != CPU_SUBTYPE_ARM64E;
#else
    return sub == CPU_SUBTYPE_ARM_ALL || sub == CPU_SUBTYPE_ARM_V6 || sub == CPU_SUBTYPE_ARM_V7 ||
           sub == CPU_SUBTYPE_ARM_V7F || sub == CPU_SUBTYPE_ARM_V7S || sub == CPU_SUBTYPE_ARM_V7K;
#endif
}

// How much a slice is preferred: later ARM generations over earlier ones,
// and any PowerPC slice over the G5's, whose code a G4 cannot run.
static int cpu_rank(int32_t cpusubtype) {
#if defined(__LP64__) || defined(__i386__)
    (void)cpusubtype;
    return 0;
#elif defined(__powerpc__)
    return ((uint32_t)cpusubtype & ~CPU_SUBTYPE_MASK) == CPU_SUBTYPE_POWERPC_970 ? 0 : 1;
#else
    switch ((uint32_t)cpusubtype & ~CPU_SUBTYPE_MASK) {
    case CPU_SUBTYPE_ARM_V7S: return 4;
    case CPU_SUBTYPE_ARM_V7K: return 3;
    case CPU_SUBTYPE_ARM_V7F: return 3;
    case CPU_SUBTYPE_ARM_V7: return 2;
    case CPU_SUBTYPE_ARM_V6: return 1;
    default: return 0;
    }
#endif
}

static void check_cpu(const char *path, int32_t cputype, int32_t cpusubtype) {
#if defined(__x86_64__)
    (void)cpusubtype;
    if (cputype != CPU_TYPE_X86_64)
        perry_fatal("%s: not an x86_64 binary (cputype 0x%x)", path, cputype);
#elif defined(__i386__)
    (void)cpusubtype;
    if (cputype != CPU_TYPE_I386)
        perry_fatal("%s: not an i386 binary (cputype 0x%x)", path, cputype);
#elif defined(__powerpc__)
    (void)cpusubtype;
    if (cputype != CPU_TYPE_POWERPC)
        perry_fatal("%s: not a ppc binary (cputype 0x%x)", path, cputype);
#elif defined(__LP64__)
    if (cputype != CPU_TYPE_ARM64)
        perry_fatal("%s: not an arm64 binary (cputype 0x%x)", path, cputype);
    if (((uint32_t)cpusubtype & ~CPU_SUBTYPE_MASK) == CPU_SUBTYPE_ARM64E)
        perry_fatal("%s: arm64e binaries are not supported (pointer authentication)", path);
#else
    if (!cpu_supported(cputype, cpusubtype))
        perry_fatal("%s: not an armv7 binary (cputype 0x%x, subtype %u)", path, cputype,
                    (uint32_t)cpusubtype & ~CPU_SUBTYPE_MASK);
#endif
}

unsigned perry_macho_architectures(const char *path) {
    int fd = open(path, O_RDONLY | O_CLOEXEC);
    if (fd < 0)
        return 0;
    union {
        struct mach_header mh;
        struct fat_header fat;
        uint8_t bytes[4096];
    } head;
    ssize_t got = pread(fd, &head, sizeof(head), 0);
    unsigned archs = 0;
    if (got >= (ssize_t)sizeof(struct mach_header)) {
        uint32_t magic = head.fat.magic;
        if (magic == MH_MAGIC || magic == MH_MAGIC_64) {
            if (head.mh.cputype == CPU_TYPE_ARM)
                archs |= PERRY_ARCH_ARMV7;
            else if (head.mh.cputype == CPU_TYPE_ARM64)
                archs |= PERRY_ARCH_ARM64;
            else if (head.mh.cputype == CPU_TYPE_X86_64)
                archs |= PERRY_ARCH_X86_64;
            else if (head.mh.cputype == CPU_TYPE_I386)
                archs |= PERRY_ARCH_I386;
            else if (head.mh.cputype == CPU_TYPE_POWERPC)
                archs |= PERRY_ARCH_PPC;
        } else if (magic == be32(FAT_MAGIC) || magic == be32(FAT_MAGIC_64)) {
            bool is64 = magic == be32(FAT_MAGIC_64);
            size_t entry = is64 ? sizeof(struct fat_arch_64) : sizeof(struct fat_arch);
            uint32_t count = be32(head.fat.nfat_arch);
            for (uint32_t i = 0; i < count && sizeof(struct fat_header) + (i + 1) * entry <= (size_t)got; i++) {
                const struct fat_arch *arch = (const struct fat_arch *)(head.bytes + sizeof(struct fat_header) + i * entry);
                int32_t cputype = (int32_t)be32((uint32_t)arch->cputype);
                if (cputype == CPU_TYPE_ARM)
                    archs |= PERRY_ARCH_ARMV7;
                else if (cputype == CPU_TYPE_ARM64)
                    archs |= PERRY_ARCH_ARM64;
                else if (cputype == CPU_TYPE_X86_64)
                    archs |= PERRY_ARCH_X86_64;
                else if (cputype == CPU_TYPE_I386)
                    archs |= PERRY_ARCH_I386;
                else if (cputype == CPU_TYPE_POWERPC)
                    archs |= PERRY_ARCH_PPC;
            }
        }
    }
    close(fd);
    return archs;
}

static bool open_macho(const char *path, macho_file *out) {
    int fd = open(path, O_RDONLY | O_CLOEXEC);
    if (fd < 0)
        return false;
    struct stat st;
    if (fstat(fd, &st) != 0 || st.st_size < (off_t)sizeof(mach_header_t)) {
        close(fd);
        perry_fatal("%s: file too small to be a Mach-O binary", path);
    }
    void *map = mmap(NULL, (size_t)st.st_size, PROT_READ, MAP_PRIVATE, fd, 0);
    if (map == MAP_FAILED)
        perry_fatal("%s: mmap failed: %s", path, strerror(errno));
    // Pages of a file on a noexec mount can never be made executable, so its
    // segments are copied.
    struct statvfs fs;
    if (fstatvfs(fd, &fs) != 0 || (fs.f_flag & ST_NOEXEC)) {
        close(fd);
        fd = -1;
    }
    out->fd = fd;

    out->map = map;
    out->map_size = (size_t)st.st_size;
    out->data = map;
    out->size = (size_t)st.st_size;

    uint32_t magic = *(const uint32_t *)map;
    if (magic == be32(FAT_MAGIC) || magic == be32(FAT_MAGIC_64)) {
        const struct fat_header *fat = map;
        bool is64 = magic == be32(FAT_MAGIC_64);
        uint32_t count = be32(fat->nfat_arch);
        const uint8_t *arches = (const uint8_t *)(fat + 1);
        bool found = false;
        int best = -1;
        for (uint32_t i = 0; i < count; i++) {
            int32_t cputype, cpusubtype;
            uint64_t offset, size;
            if (is64) {
                const struct fat_arch_64 *arch = (const struct fat_arch_64 *)arches + i;
                cputype = (int32_t)be32((uint32_t)arch->cputype);
                cpusubtype = (int32_t)be32((uint32_t)arch->cpusubtype);
                offset = be64(arch->offset);
                size = be64(arch->size);
            } else {
                const struct fat_arch *arch = (const struct fat_arch *)arches + i;
                cputype = (int32_t)be32((uint32_t)arch->cputype);
                cpusubtype = (int32_t)be32((uint32_t)arch->cpusubtype);
                offset = be32(arch->offset);
                size = be32(arch->size);
            }
            if (cpu_supported(cputype, cpusubtype) && cpu_rank(cpusubtype) > best) {
                if (offset + size > out->map_size)
                    perry_fatal("%s: truncated fat slice", path);
                out->data = (const uint8_t *)map + offset;
                out->size = size;
                best = cpu_rank(cpusubtype);
                found = true;
            }
        }
        if (!found)
            perry_fatal("%s: universal binary has no " NATIVE_CPU_NAME " slice", path);
    }

    const mach_header_t *mh = (const mach_header_t *)out->data;
    if (mh->magic != MH_MAGIC_NATIVE)
        perry_fatal("%s: not a %d-bit Mach-O binary (magic 0x%08x)", path, (int)(sizeof(void *) * 8), mh->magic);
    check_cpu(path, mh->cputype, mh->cpusubtype);
    if (sizeof(*mh) + mh->sizeofcmds > out->size)
        perry_fatal("%s: load commands exceed file size", path);
    return true;
}

static void close_macho(macho_file *file) {
    munmap(file->map, file->map_size);
    if (file->fd >= 0)
        close(file->fd);
}

// Whether a library opened while the program runs is a Mach-O with code
// for this CPU: a plug-in without one (Interface Builder's Carbon plug-in
// is 32-bit) fails to load, as on Darwin, rather than ending the program.
static bool macho_loadable(const char *path) {
    int fd = open(path, O_RDONLY | O_CLOEXEC);
    if (fd < 0)
        return false;
    uint8_t head[4096];
    ssize_t length = read(fd, head, sizeof head);
    close(fd);
    if (length < (ssize_t)sizeof(uint32_t))
        return false;
    uint32_t magic = *(const uint32_t *)head;
    if (magic == be32(FAT_MAGIC) || magic == be32(FAT_MAGIC_64)) {
        const struct fat_header *fat = (const struct fat_header *)head;
        bool is64 = magic == be32(FAT_MAGIC_64);
        uint32_t count = be32(fat->nfat_arch);
        size_t entry = is64 ? sizeof(struct fat_arch_64) : sizeof(struct fat_arch);
        for (uint32_t i = 0; i < count && sizeof *fat + (i + 1) * entry <= (size_t)length; i++) {
            const uint8_t *arch = head + sizeof *fat + i * entry;
            int32_t cputype = (int32_t)be32(*(const uint32_t *)arch);
            int32_t cpusubtype = (int32_t)be32(*(const uint32_t *)(arch + 4));
            if (cpu_supported(cputype, cpusubtype))
                return true;
        }
        fprintf(stderr, "perry: warning: %s has no " NATIVE_CPU_NAME " code, not loaded\n", path);
        return false;
    }
    if (length < (ssize_t)sizeof(mach_header_t) || magic != MH_MAGIC_NATIVE ||
        !cpu_supported(((const mach_header_t *)head)->cputype, ((const mach_header_t *)head)->cpusubtype)) {
        fprintf(stderr, "perry: warning: %s is not a Mach-O with " NATIVE_CPU_NAME " code, not loaded\n", path);
        return false;
    }
    return true;
}

// Libraries whose providers are the system's only: an app's own copy, such
// as the OpenSSL 3 and libffi a PyInstaller program unpacks, has more than
// the provider and is loaded itself.
static bool ships_its_own(const char *path) {
    const char *base = strrchr(path, '/');
    base = base ? base + 1 : path;
    // .NET's native support libraries share the prefix that provider
    // lookup strips to "System", but are not versions of libSystem.
    if (strncmp(base, "libSystem.", 10) == 0 && strstr(base, ".Native."))
        return true;
    return (strncmp(base, "libcrypto.", 10) == 0 || strncmp(base, "libssl.", 7) == 0 ||
            strncmp(base, "libffi.", 7) == 0);
}

// MARK: - Load command parsing

#define FOR_EACH_LOAD_COMMAND(mh, lc) \
    for (const struct load_command *lc = (const struct load_command *)((const mach_header_t *)(mh) + 1), \
         *lc##_end = (const struct load_command *)((const uint8_t *)(lc) + (mh)->sizeofcmds); \
         lc < lc##_end && lc->cmdsize >= sizeof(struct load_command); \
         lc = (const struct load_command *)((const uint8_t *)lc + lc->cmdsize))

// Parses load commands from the mapped header so that every pointer kept in
// the image stays valid after the file mapping is released.
static void parse_load_commands(perry_image *image, bool report) {
    const mach_header_t *mh = image->header;
    uint32_t dep_cap = 0, rpath_cap = 0;

    FOR_EACH_LOAD_COMMAND(mh, lc) {
        switch (lc->cmd) {
        case LC_LOAD_DYLIB:
        case LC_LOAD_WEAK_DYLIB:
        case LC_REEXPORT_DYLIB:
        case LC_LOAD_UPWARD_DYLIB:
        case LC_LAZY_LOAD_DYLIB: {
            const struct dylib_command *dc = (const void *)lc;
            if (image->dep_count == dep_cap) {
                dep_cap = dep_cap ? dep_cap * 2 : 8;
                image->deps = realloc(image->deps, sizeof(perry_dependency) * dep_cap);
            }
            perry_dependency *dep = &image->deps[image->dep_count++];
            memset(dep, 0, sizeof(*dep));
            dep->install_name = (const char *)dc + dc->name_offset;
            dep->weak = lc->cmd == LC_LOAD_WEAK_DYLIB;
            dep->reexport = lc->cmd == LC_REEXPORT_DYLIB;
            break;
        }
        case LC_ID_DYLIB: {
            const struct dylib_command *dc = (const void *)lc;
            image->install_name = (const char *)dc + dc->name_offset;
            break;
        }
        // A library's initialization routine from before __mod_init_func:
        // Mac OS X 10.5's CoreFoundation has its __CFInitialize here. It is
        // { cmd, cmdsize, init_address, init_module, … }, words of the
        // image's size.
        case LC_ROUTINES:
        case LC_ROUTINES_64:
            if (lc->cmd == (sizeof(void *) == 8 ? LC_ROUTINES_64 : LC_ROUTINES))
                image->routines_init = sizeof(void *) == 8 ? ((const uint64_t *)lc)[1] : ((const uint32_t *)lc)[2];
            break;
        case LC_RPATH: {
            const struct rpath_command *rc = (const void *)lc;
            if (image->rpath_count == rpath_cap) {
                rpath_cap = rpath_cap ? rpath_cap * 2 : 4;
                image->rpaths = realloc(image->rpaths, sizeof(char *) * rpath_cap);
            }
            image->rpaths[image->rpath_count++] = (const char *)rc + rc->path_offset;
            break;
        }
        case LC_MAIN: {
            const struct entry_point_command *ep = (const void *)lc;
            image->has_entry = true;
            image->entryoff = ep->entryoff;
            break;
        }
        case LC_UNIXTHREAD:
#if defined(__LP64__)
            // Mac OS X's executables before 10.8 start at crt1's `start`
            // too; their _main is called as LC_MAIN's entry is.
            if (mh->filetype == MH_EXECUTE) {
                const struct thread_command *thread = (const void *)lc;
                image->unixthread = true;
                if (thread->flavor == X86_THREAD_STATE64 && thread->count > 2 * X86_THREAD_STATE64_RIP + 1)
                    image->thread_pc = thread->state[2 * X86_THREAD_STATE64_RIP] |
                                       (uint64_t)thread->state[2 * X86_THREAD_STATE64_RIP + 1] << 32;
            }
#else
            // iOS before 6 starts an executable at crt1's `start`, with the
            // kernel's stack. It calls _main, so find that and call it as
            // LC_MAIN's entry is; a stripped executable has no _main to
            // find, and is started at `start` itself.
            if (mh->filetype == MH_EXECUTE) {
                const struct thread_command *thread = (const void *)lc;
                image->unixthread = true;
#if defined(__i386__)
                if (thread->flavor == X86_THREAD_STATE32 && thread->count > X86_THREAD_STATE32_EIP)
                    image->thread_pc = thread->state[X86_THREAD_STATE32_EIP];
#elif defined(__powerpc__)
                if (thread->flavor == PPC_THREAD_STATE && thread->count > PPC_THREAD_STATE_SRR0)
                    image->thread_pc = thread->state[PPC_THREAD_STATE_SRR0];
#else
                if (thread->flavor == ARM_THREAD_STATE && thread->count > ARM_THREAD_STATE_PC)
                    image->thread_pc = thread->state[ARM_THREAD_STATE_PC];
#endif
            }
#endif
            break;
        case LC_ENCRYPTION_INFO_NATIVE: {
            const encryption_info_command_t *ec = (const void *)lc;
            image->cryptid = ec->cryptid;
            image->encrypted = ec->cryptid != 0;
            break;
        }
        case LC_BUILD_VERSION: {
            const struct build_version_command *bv = (const void *)lc;
            image->platform = bv->platform;
            image->minos = bv->minos;
            image->sdk = bv->sdk;
            break;
        }
        case LC_VERSION_MIN_IPHONEOS:
        case LC_VERSION_MIN_MACOSX: {
            const struct version_min_command *vm = (const void *)lc;
            if (!image->platform) {
                image->platform = lc->cmd == LC_VERSION_MIN_IPHONEOS ? PLATFORM_IOS : PLATFORM_MACOS;
                image->minos = vm->version;
                image->sdk = vm->sdk;
            }
            break;
        }
        case LC_SYMTAB:
            image->symtab = (const void *)lc;
            break;
        case LC_DYSYMTAB:
            image->dysymtab = (const void *)lc;
            break;
        case LC_DYLD_CHAINED_FIXUPS:
            image->chained_fixups = (const void *)lc;
            break;
        case LC_DYLD_INFO:
        case LC_DYLD_INFO_ONLY: {
            const struct dyld_info_command *di = (const void *)lc;
            image->dyld_info = di;
            if (di->export_size && !image->exports_trie) {
                image->exports_trie = perry_image_fileoff(image, di->export_off);
                image->exports_trie_size = di->export_size;
            }
            break;
        }
        case LC_DYLD_EXPORTS_TRIE: {
            const struct linkedit_data_command *ld = (const void *)lc;
            image->exports_trie = perry_image_fileoff(image, ld->dataoff);
            image->exports_trie_size = ld->datasize;
            break;
        }
        default:
            // dyld refuses a command with LC_REQ_DYLD that it doesn't know:
            // the image needs something done for it that isn't. A report
            // still lists the rest.
            if ((lc->cmd & LC_REQ_DYLD) && report)
                perry_warn("%s: unknown required load command 0x%x", image->path, lc->cmd);
            else if (lc->cmd & LC_REQ_DYLD)
                perry_fatal("%s: unknown required load command 0x%x", image->path, lc->cmd);
            break;
        }
    }
}

// MARK: - Mapping

static uint64_t round_up(uint64_t value, uint64_t align) {
    return (value + align - 1) & ~(align - 1);
}

// Darwin code assumes user addresses are small: the Objective-C runtime masks
// class data pointers to 47 bits, and iOS processes normally live below
// 64 GB. Linux hands out mmap addresses just under 2^48, so images are placed
// upward from 4 GB, where dyld puts them, instead.
//
// A 32-bit process has 4 GB in all. Executables linked without PIE sit at
// their own addresses, from 0x1000; slid images are placed from 256 MB, where
// iOS's dyld puts them, up to 1.75 GB, leaving the rest to Linux's own
// mappings (providers, the stack and the heap) at the top of the space.
#if defined(__LP64__)
#define PERRY_IMAGE_REGION_START  0x100000000ull
#define PERRY_IMAGE_REGION_END    0x1000000000ull     // 64 GB
#else
#define PERRY_IMAGE_REGION_START  0x10000000ull
#define PERRY_IMAGE_REGION_END    0x70000000ull       // 1.75 GB
#endif
#define PERRY_IMAGE_ALIGN         0x4000ull           // Mach-O segment alignment

// Images sit back to back, so code far inside a large one has no free address
// within a branch's reach (±128 MB) for the islands that replace instructions
// the core lacks. A hole is left before and after each such image.
#define PERRY_LARGE_IMAGE         0x6000000ull        // 96 MB
#define PERRY_ISLAND_HOLE         0x400000ull         // 4 MB

static void *reserve_low(perry_loader *loader, size_t span) {
    if (!loader->next_image_address)
        loader->next_image_address = PERRY_IMAGE_REGION_START;
    uint64_t hole = span >= PERRY_LARGE_IMAGE ? PERRY_ISLAND_HOLE : 0;
    for (uint64_t addr = loader->next_image_address + hole; addr + span <= PERRY_IMAGE_REGION_END;) {
        void *p = mmap((void *)(uintptr_t)addr, span, PROT_NONE,
                       MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED_NOREPLACE, -1, 0);
        if (p == (void *)(uintptr_t)addr) {
            loader->next_image_address = round_up(addr + span, PERRY_IMAGE_ALIGN) + hole;
            return p;
        }
        if (p != MAP_FAILED)
            munmap(p, span);    // kernels without MAP_FIXED_NOREPLACE treat it as a hint
        else if (errno != EEXIST)
            break;
        addr += 0x1000000;      // skip past whatever occupies this range
    }
    perry_warn("no free address range in the image region; mapping image high");
    return mmap(NULL, span, PROT_NONE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
}

// Maps the whole pages of a segment's contents from the file, over the
// anonymous memory at `addr`, and returns how many bytes that is. Pages
// nothing writes to then stay in the page cache, shared by every process
// with the image. The rest is left to copy: the last, partial page, whose end
// must be zero, or everything when the host's pages don't line up with the
// file's.
static size_t map_file_pages(uint8_t *addr, const macho_file *file, uint64_t fileoff, size_t filesize, bool executable) {
    uint64_t offset = (uint64_t)(file->data - (const uint8_t *)file->map) + fileoff;
    size_t whole = filesize & ~(host_page_size - 1);
    if (file->fd < 0 || whole == 0 || offset % host_page_size)
        return 0;
#ifdef __ANDROID__
    // Fixups write to the code, and SELinux does not let a process make executable a private file mapping it has
    // written to (execmod), so code is copied into anonymous memory, which it does let it.
    if (executable)
        return 0;
#else
    (void)executable;
#endif
    if (mmap(addr, whole, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_FIXED, file->fd, (off_t)offset) != MAP_FAILED)
        return whole;
    // A failed MAP_FIXED may have removed what was there.
    if (mmap(addr, whole, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED, -1, 0) == MAP_FAILED)
        perry_fatal("cannot map %zu bytes at %p: %s", whole, (void *)addr, strerror(errno));
    return 0;
}

static perry_image *map_image(perry_loader *loader, const char *path, const macho_file *file) {
    const mach_header_t *fmh = (const mach_header_t *)file->data;
    if (fmh->filetype != MH_EXECUTE && fmh->filetype != MH_DYLIB && fmh->filetype != MH_BUNDLE)
        perry_fatal("%s: unsupported Mach-O file type %u", path, fmh->filetype);

    perry_image *image = calloc(1, sizeof(*image));
    image->path = strdup(path);

    // Collect segments from the file copy of the load commands.
    uint32_t seg_cap = 0;
    uint64_t vm_start = UINT64_MAX, vm_end = 0, header_vmaddr = UINT64_MAX;
    FOR_EACH_LOAD_COMMAND(fmh, lc) {
        if (lc->cmd != LC_SEGMENT_NATIVE)
            continue;
        const segment_command_t *sc = (const void *)lc;
        bool pagezero = sc->vmaddr == 0 && sc->filesize == 0 && sc->initprot == 0;
        if ((uint64_t)sc->fileoff + sc->filesize > file->size)
            perry_fatal("%s: segment %.16s extends past end of file", path, sc->segname);
        if (image->segment_count == seg_cap) {
            seg_cap = seg_cap ? seg_cap * 2 : 8;
            image->segments = realloc(image->segments, sizeof(perry_segment) * seg_cap);
        }
        perry_segment *seg = &image->segments[image->segment_count++];
        memset(seg, 0, sizeof(*seg));
        memcpy(seg->name, sc->segname, 16);
        seg->vmaddr = sc->vmaddr;
        seg->vmsize = sc->vmsize;
        seg->fileoff = sc->fileoff;
        seg->filesize = sc->filesize;
        seg->initprot = sc->initprot;
        seg->flags = sc->flags;
        seg->nsects = sc->nsects;
        seg->mapped = !pagezero && sc->vmsize != 0;
        // Section headers follow the segment command; rebased to the mapped copy below.
        seg->sections = (const section_t *)((const uint8_t *)sc - file->data + sizeof(*sc));
        if (!seg->mapped)
            continue;
        if (sc->vmaddr < vm_start)
            vm_start = sc->vmaddr;
        if ((uint64_t)sc->vmaddr + sc->vmsize > vm_end)
            vm_end = (uint64_t)sc->vmaddr + sc->vmsize;
        if (sc->fileoff == 0 && sc->filesize)
            header_vmaddr = sc->vmaddr;
    }
    if (vm_end == 0 || header_vmaddr == UINT64_MAX)
        perry_fatal("%s: no segment maps the Mach-O header", path);

    // Reserve the whole range, then map each segment into it.
    size_t span = round_up(vm_end - vm_start, host_page_size);
    bool pie = fmh->filetype != MH_EXECUTE || (fmh->flags & MH_PIE);
    void *reserve = MAP_FAILED;
    if (!pie)
        reserve = mmap((void *)(uintptr_t)vm_start, span, PROT_NONE,
                       MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED_NOREPLACE, -1, 0);
    if (reserve == MAP_FAILED && !pie)
        perry_fatal("%s: cannot map non-PIE executable at 0x%llx%s", path, (unsigned long long)vm_start,
                    vm_start < 0x10000 ? " (below vm.mmap_min_addr? try: sudo sysctl vm.mmap_min_addr=4096)" : "");
    if (reserve == MAP_FAILED)
        reserve = reserve_low(loader, span);
    if (reserve == MAP_FAILED)
        perry_fatal("%s: cannot reserve %zu bytes: %s", path, span, strerror(errno));
    image->vm_start = vm_start;
    image->vm_size = span;
    image->slide = (intptr_t)((uintptr_t)reserve - vm_start);

    for (uint32_t i = 0; i < image->segment_count; i++) {
        perry_segment *seg = &image->segments[i];
        if (!seg->mapped)
            continue;
        uint8_t *addr = perry_image_vmaddr(image, seg->vmaddr);
        if ((uintptr_t)addr % host_page_size)
            perry_fatal("%s: segment %s is not page aligned on this host", path, seg->name);
        size_t size = round_up(seg->vmsize, host_page_size);
        if (mmap(addr, size, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED, -1, 0) == MAP_FAILED)
            perry_fatal("%s: cannot map segment %s: %s", path, seg->name, strerror(errno));
        size_t from_file = map_file_pages(addr, file, seg->fileoff, seg->filesize < size ? seg->filesize : size,
                                          (seg->initprot & PROT_EXEC) != 0);
        memcpy(addr + from_file, file->data + seg->fileoff + from_file, seg->filesize - from_file);
        // Mac OS X encrypts a few of its own programs' code (Finder, the
        // Dock, SystemUIServer); Perry doesn't decrypt them. A report reads
        // only what isn't encrypted, the symbol tables.
        if ((seg->flags & SG_PROTECTED_VERSION_1) && !loader->report)
            perry_fatal("%s: segment %s is encrypted by Mac OS X, and Perry doesn't run encrypted programs", path, seg->name);
        perry_trace(PERRY_TRACE_LOAD, "  %-16s %p-%p prot %c%c%c", seg->name, (void *)addr,
                    (void *)(addr + seg->vmsize), seg->initprot & 1 ? 'r' : '-',
                    seg->initprot & 2 ? 'w' : '-', seg->initprot & 4 ? 'x' : '-');
    }

    release_segment_gaps(image);

    image->base = perry_image_vmaddr(image, header_vmaddr);
    image->header = (const mach_header_t *)image->base;
    for (uint32_t i = 0; i < image->segment_count; i++)
        image->segments[i].sections = (const section_t *)(image->base + (uintptr_t)image->segments[i].sections);

    parse_load_commands(image, loader->report);

    *loader->images_tail = image;
    loader->images_tail = &image->next;
    return image;
}

// Gives back the reservation between an image's segments where they are far
// apart: Apple's split-segment frameworks (Mac OS X's own, and Xcode 2's
// private ones) have their data 256 MB after their text. Reserved, each
// such gap keeps other images and the islands a branch must reach out of
// the space beside the text, and a handful of them fill a 32-bit process.
static void release_segment_gaps(perry_image *image) {
    enum { GAP_TO_RELEASE = 16 * 1024 * 1024 };
    uintptr_t start = (uintptr_t)perry_image_vmaddr(image, image->vm_start);
    uintptr_t limit = start + image->vm_size;
    // From the lowest address up: the end of what is mapped so far, then
    // the next segment above it.
    uintptr_t covered = start;
    for (;;) {
        uintptr_t next = limit, next_end = limit;
        for (uint32_t i = 0; i < image->segment_count; i++) {
            const perry_segment *seg = &image->segments[i];
            if (!seg->mapped)
                continue;
            uintptr_t a = (uintptr_t)perry_image_vmaddr(image, seg->vmaddr);
            uintptr_t b = a + round_up(seg->vmsize, host_page_size);
            if (a < covered && b > covered)
                covered = b;
            else if (a >= covered && a < next) {
                next = a;
                next_end = b;
            }
        }
        if (next >= limit)
            return;
        if (next - covered >= GAP_TO_RELEASE) {
            munmap((void *)covered, next - covered);
            perry_trace(PERRY_TRACE_LOAD, "  released %p-%p between segments", (void *)covered, (void *)next);
        }
        covered = next_end;
    }
}

// Darwin keeps a pointer to the thread's values, pthread_getspecific's, in
// the register TPIDRRO_EL0, and programs read them through it directly:
//     mrs x9, TPIDRRO_EL0;  and x9, x9, #~7;  ldr x0, [x9, key, lsl #3]
// Linux leaves that register zero. Its thread pointer is in TPIDR_EL0, a
// fixed distance above pthread_self(), and libPerrySystem numbers Darwin's
// keys so that a key's value is its word from 0xe0 into pthread_self(), as
// on iOS. So the first two instructions become
//     mrs x9, TPIDR_EL0;    sub x9, x9, #distance
// in the image's code, before it is made read-only.
#if defined(__aarch64__)
static void use_linux_thread_pointer(perry_image *image, const perry_segment *seg) {
    enum { DARWIN_TSD_OFFSET = 0xe0 };
    long distance = (long)((uintptr_t)__builtin_thread_pointer() - (uintptr_t)pthread_self()) - DARWIN_TSD_OFFSET;
    if (distance <= 0 || distance > 4095 || (distance & 7))
        return;
    for (uint32_t j = 0; j < seg->nsects; j++) {
        const struct section_64 *sect = &seg->sections[j];
        // S_ATTR_PURE_INSTRUCTIONS or S_ATTR_SOME_INSTRUCTIONS.
        if (!(sect->flags & 0x80000400u))
            continue;
        uint32_t *words = perry_image_vmaddr(image, sect->addr);
        for (uint64_t k = 0; k + 1 < sect->size / 4; k++) {
            uint32_t reg = words[k] & 31, next = words[k + 1];
            if ((words[k] & 0xffffffe0u) != 0xd53bd060u || (next & 0xfffffc00u) != 0x927df000u || ((next >> 5) & 31) != reg)
                continue;
            words[k] = 0xd53bd040u | reg;
            words[k + 1] = 0xd1000000u | (uint32_t)distance << 10 | reg << 5 | (next & 31);
        }
    }
}
#else
// armv7 code calls pthread_getspecific, or reads the thread register for
// keys libPerrySystem places the same way; there is nothing to rewrite.
static void use_linux_thread_pointer(perry_image *image, const perry_segment *seg) {
    (void)image;
    (void)seg;
}
#endif

// Applies each segment's protection once fixups are done. Segments made
// read-only after fixups (SG_READ_ONLY: __DATA_CONST) stay writable until the
// image's Objective-C metadata is registered, which rewrites selector and
// protocol references there, as dyld leaves them for libobjc; seal_image then
// drops write.
static void protect_image(perry_image *image) {
    for (uint32_t i = 0; i < image->segment_count; i++) {
        perry_segment *seg = &image->segments[i];
        if (!seg->mapped)
            continue;
        uint8_t *addr = perry_image_vmaddr(image, seg->vmaddr);
        size_t size = round_up(seg->vmsize, host_page_size);
        int prot = seg->initprot & (PROT_READ | PROT_WRITE | PROT_EXEC);
        if (prot & PROT_EXEC)
            use_linux_thread_pointer(image, seg);
        if (prot & PROT_EXEC)
            perry_clear_cache(addr, (char *)addr + seg->vmsize);
        if (mprotect(addr, size, prot) != 0)
            perry_fatal("%s: mprotect of %s failed: %s", image->path, seg->name, strerror(errno));
    }
}

static void seal_image(perry_image *image) {
    for (uint32_t i = 0; i < image->segment_count; i++) {
        perry_segment *seg = &image->segments[i];
        if (!seg->mapped || !(seg->flags & SG_READ_ONLY))
            continue;
        uint8_t *addr = perry_image_vmaddr(image, seg->vmaddr);
        size_t size = round_up(seg->vmsize, host_page_size);
        int prot = seg->initprot & (PROT_READ | PROT_EXEC);
        if (mprotect(addr, size, prot) != 0)
            perry_fatal("%s: mprotect of %s failed: %s", image->path, seg->name, strerror(errno));
    }
}

// MARK: - Dependencies

static perry_image *load_image(perry_loader *loader, const char *path);

#define SWIFT_LIBRARY_DIR "/usr/lib/swift/"
#define FRAMEWORKS_DIR "/System/Library/Frameworks/"
#define PRIVATE_FRAMEWORKS_DIR "/System/Library/PrivateFrameworks/"

// All images in the process use the executable's Swift runtime. The flat
// layout is still accepted for installations made with older releases.
static void select_swift_runtime(perry_loader *loader, uint32_t platform) {
    if (!loader->swift_runtime_dir)
        return;
    char *root = loader->swift_runtime_dir;
    char directory[PATH_MAX];
    struct stat info;
    int length = snprintf(directory, sizeof(directory), "%s/platforms", root);
    if (length < 0 || (size_t)length >= sizeof(directory) || stat(directory, &info) || !S_ISDIR(info.st_mode))
        return;

    const char *name;
    switch (platform) {
    case PLATFORM_MACOS: name = "macos"; break;
    case PLATFORM_IOS: name = "ios"; break;
    case PLATFORM_MACCATALYST: name = "maccatalyst"; break;
    default:
#if defined(__aarch64__)
        name = "ios";
#else
        name = "macos";
#endif
        break;
    }
    char resolved[PATH_MAX];
    const char *absolute = realpath(root, resolved) ? resolved : root;
    if (asprintf(&loader->swift_runtime_dir, "%s/platforms/%s", absolute, name) < 0 ||
        (platform == PLATFORM_MACCATALYST &&
         asprintf(&loader->swift_runtime_base, "%s/platforms/macos", absolute) < 0))
        perry_fatal("out of memory selecting the Swift runtime");
    loader->swift_runtime_split = true;
    perry_trace(PERRY_TRACE_LOAD, "Swift runtime for %s: %s", perry_platform_name(platform), loader->swift_runtime_dir);
    free(root);
}

static bool runtime_relative_file(perry_loader *loader, const char *relative,
                                  bool allow_base, char *out, size_t out_size) {
    if (!loader->swift_runtime_dir)
        return false;
    int length = snprintf(out, out_size, "%s/%s", loader->swift_runtime_dir, relative);
    if (length >= 0 && (size_t)length < out_size && file_exists(out))
        return true;
    if (!allow_base || !loader->swift_runtime_base)
        return false;
    length = snprintf(out, out_size, "%s/%s", loader->swift_runtime_base, relative);
    return length >= 0 && (size_t)length < out_size && file_exists(out);
}

// Where a library of Darwin's /usr/lib/swift is in the Swift runtime
// given, if it is there.
static bool swift_runtime_file(perry_loader *loader, const char *path, char *out, size_t out_size) {
    return strncmp(path, SWIFT_LIBRARY_DIR, strlen(SWIFT_LIBRARY_DIR)) == 0 &&
        runtime_relative_file(loader, path + strlen(SWIFT_LIBRARY_DIR), true, out, out_size);
}

// The images whose dependencies are being loaded, outermost first.
static const perry_image *loading[64];   // beyond 64 deep, the outermost 64
static uint32_t loading_count;

// A framework the Swift runtime given holds as Name.framework/Name, for
// /System/Library/Frameworks/Name.framework/Name, and for a Mac app's
// Name.framework/Versions/A/Name when the runtime has no versioned copy:
// iOS's flat frameworks serve Mac apps too.
static bool swiftui_install_name(const char *path) {
    const char *relative = path;
    static const char catalyst_prefix[] = "/System/iOSSupport";
    if (strncmp(relative, catalyst_prefix, sizeof(catalyst_prefix) - 1) == 0)
        relative += sizeof(catalyst_prefix) - 1;
    if (strncmp(relative, FRAMEWORKS_DIR, strlen(FRAMEWORKS_DIR)) == 0)
        relative += strlen(FRAMEWORKS_DIR);
    else if (strncmp(relative, "@rpath/", 7) == 0)
        relative += 7;
    else
        return false;
    if (strcmp(relative, "SwiftUI.framework/SwiftUI") == 0 ||
        strcmp(relative, "SwiftUI.framework/Contents/MacOS/SwiftUI") == 0)
        return true;
    const char *version = "SwiftUI.framework/Versions/";
    if (strncmp(relative, version, strlen(version)) != 0)
        return false;
    const char *leaf = strchr(relative + strlen(version), '/');
    return leaf && strcmp(leaf, "/SwiftUI") == 0;
}

static bool swift_runtime_framework(perry_loader *loader, const char *path, char *out, size_t out_size) {
    if (loader->swift_runtime_split && swiftui_install_name(path))
        return runtime_relative_file(loader, "SwiftUI.framework/SwiftUI", false, out, out_size);
    const char *relative;
    if (strncmp(path, FRAMEWORKS_DIR, strlen(FRAMEWORKS_DIR)) == 0)
        relative = path + strlen(FRAMEWORKS_DIR);
    else if (strncmp(path, PRIVATE_FRAMEWORKS_DIR, strlen(PRIVATE_FRAMEWORKS_DIR)) == 0)
        // Private frameworks live in their own directory in the runtime.
        relative = path + strlen("/System/Library/");
    else
        return false;
    if (runtime_relative_file(loader, relative, true, out, out_size))
        return true;
    const char *versions = strstr(relative, ".framework/Versions/");
    if (!versions)
        return false;
    const char *name = strrchr(relative, '/');
    char flat[PATH_MAX];
    int length = snprintf(flat, sizeof(flat), "%.*s.framework/%s", (int)(versions - relative), relative, name + 1);
    return length >= 0 && (size_t)length < sizeof(flat) &&
        runtime_relative_file(loader, flat, true, out, out_size);
}

// A library of /usr/lib built for Perry as Mach-O, beside the loader where
// the providers are: LLVM's libc++ for armv7 (libc++.1.dylib), which has to
// be Darwin's own code, as 32-bit Darwin and Linux pass arguments and lay
// out structures differently, and C++ is mostly code inlined in the program
// that shares its objects with the library.
static bool darwin_library_file(perry_loader *loader, const char *path, char *out, size_t out_size) {
    static const char directory[] = "/usr/lib/";
    size_t length = strlen(path);
    if (strncmp(path, directory, strlen(directory)) != 0 || length < 6 || strcmp(path + length - 6, ".dylib") != 0)
        return false;
    const char *name = path + strlen(directory);
    if (strchr(name, '/'))
        return false;
    for (uint32_t i = 0; i < loader->library_dir_count; i++) {
        snprintf(out, out_size, "%s/%s", loader->library_dirs[i], name);
        if (file_exists(out))
            return true;
    }
    return false;
}

// The first of DYLD_LIBRARY_PATH's directories with a file of this name, as
// a malloc'd path, or NULL.
static char *library_path_file(const char *base) {
    const char *list = getenv("DYLD_LIBRARY_PATH");
    if (!list || !*list || !*base)
        return NULL;
    char *copy = strdup(list);
    char *found = NULL;
    for (char *save = NULL, *dir = strtok_r(copy, ":", &save); dir && !found; dir = strtok_r(NULL, ":", &save)) {
        char buf[PATH_MAX];
        snprintf(buf, sizeof(buf), "%s/%s", dir, base);
        if (file_exists(buf))
            found = strdup(buf);
    }
    free(copy);
    return found;
}

// Expands @executable_path, @loader_path and @rpath. Returns a malloc'd path
// to an existing file, or NULL.
static char *expand_install_name(perry_loader *loader, perry_image *image, const char *name) {
    char buf[PATH_MAX];
    if (strncmp(name, "@executable_path/", 17) == 0) {
        char *dir = dirname_of(loader->main_image ? loader->main_image->path : image->path);
        snprintf(buf, sizeof(buf), "%s/%s", dir, name + 17);
        free(dir);
        return file_exists(buf) ? strdup(buf) : NULL;
    }
    if (strncmp(name, "@loader_path/", 13) == 0) {
        char *dir = real_dirname_of(image->path);
        snprintf(buf, sizeof(buf), "%s/%s", dir, name + 13);
        free(dir);
        return file_exists(buf) ? strdup(buf) : NULL;
    }
    if (strncmp(name, "@rpath/", 7) == 0) {
        // As dyld does from iOS 12.2: the system's Swift runtime libraries
        // over the copies apps built for earlier versions embed (which stop
        // the app on a later one), when the runtime given has the library.
        if (strncmp(name + 7, "libswift", 8) == 0) {
            snprintf(buf, sizeof(buf), "%s%s", SWIFT_LIBRARY_DIR, name + 7);
            char mapped[PATH_MAX];
            if (swift_runtime_file(loader, buf, mapped, sizeof(mapped)))
                return strdup(mapped);
        }
        // An image already loaded by that install name, as dyld finds it:
        // a plug-in opened later names the frameworks the executable
        // loaded (Xcode's, by @rpath) with rpaths it has none of.
        for (perry_image *loaded = loader->images; loaded; loaded = loaded->next)
            if (!loaded->stood_in_for && loaded->install_name && strcmp(loaded->install_name, name) == 0)
                return strdup(loaded->path);
        // As dyld does, search the rpaths of the loading image, then of each
        // image that led to loading it, out to the main executable: Swift's
        // embedded overlays have none of their own. A library opened while
        // the program runs has only itself in that chain, and the main
        // executable's rpaths after it.
        uint32_t depth = loading_count < 64 ? loading_count : 64;
        for (int s = (int)depth; s >= -1; s--) {
            const perry_image *src = s == (int)depth ? image : s == -1 ? loader->main_image : loading[s];
            if (!src || (s < (int)depth && src == image))
                continue;
            for (uint32_t i = 0; i < src->rpath_count; i++) {
                char base[PATH_MAX];
                const char *rpath = src->rpaths[i];
                if (strncmp(rpath, "@executable_path", 16) == 0) {
                    char *dir = dirname_of(loader->main_image ? loader->main_image->path : image->path);
                    snprintf(base, sizeof(base), "%s%s", dir, rpath + 16);
                    free(dir);
                } else if (strncmp(rpath, "@loader_path", 12) == 0) {
                    char *dir = real_dirname_of(src->path);
                    snprintf(base, sizeof(base), "%s%s", dir, rpath + 12);
                    free(dir);
                } else {
                    snprintf(base, sizeof(base), "%s", rpath);
                }
                snprintf(buf, sizeof(buf), "%s/%s", base, name + 7);
                char mapped[PATH_MAX];
                if (swift_runtime_file(loader, buf, mapped, sizeof(mapped)))
                    return strdup(mapped);
                if (file_exists(buf))
                    return strdup(buf);
            }
        }
        // Swift's overlays name the runtime and each other by @rpath, and
        // have no rpaths of their own: the libraries beside them.
        if (strncmp(name + 7, "libswift", 8) == 0) {
            snprintf(buf, sizeof(buf), "%s%s", SWIFT_LIBRARY_DIR, name + 7);
            char mapped[PATH_MAX];
            if (swift_runtime_file(loader, buf, mapped, sizeof(mapped)))
                return strdup(mapped);
        }
        // Frameworks of Xcode's toolchain that test bundles link by @rpath
        // (Testing.framework), when no rpath has them: the copy built for
        // Perry that the runtime given holds, as for a system framework.
        if (strstr(name + 7, ".framework/")) {
            snprintf(buf, sizeof(buf), "/System/Library/Frameworks/%s", name + 7);
            char mapped[PATH_MAX];
            if (swift_runtime_framework(loader, buf, mapped, sizeof(mapped)))
                return strdup(mapped);
        }
        return NULL;
    }
    return NULL;
}

static perry_image *find_loaded_as(perry_loader *loader, const char *path, bool stood_in_for) {
    char real[PATH_MAX];
    if (!realpath(path, real))
        return NULL;
    for (perry_image *img = loader->images; img; img = img->next) {
        char other[PATH_MAX];
        if (img->stood_in_for == stood_in_for && realpath(img->path, other) && strcmp(real, other) == 0)
            return img;
    }
    return NULL;
}

static perry_image *find_loaded(perry_loader *loader, const char *path) { return find_loaded_as(loader, path, false); }

// Since iOS 17, a framework's Swift API (Foundation's Data, String.Encoding,
// UIKit's extensions) is in the framework itself, and Swift code built for
// iOS 17 binds it there. Providers have no Swift code: a Swift image's
// frameworks get the Swift overlay of the same name from the runtime given,
// where their Swift symbols are looked for when the provider lacks them,
// then libswift<Framework>Additions.dylib beside it: Swift API newer than
// the overlay, which Perry builds (Scripts/build-overlay.sh).
static void attach_swift_overlays(perry_loader *loader, perry_image *image) {
    if (!loader->swift_runtime_dir)
        return;
    bool is_swift = false;
    for (uint32_t i = 0; i < image->dep_count && !is_swift; i++)
        is_swift = strncmp(image->deps[i].install_name, SWIFT_LIBRARY_DIR, strlen(SWIFT_LIBRARY_DIR)) == 0;
    if (!is_swift)
        return;
    for (uint32_t i = 0; i < image->dep_count; i++) {
        perry_dependency *dep = &image->deps[i];
        // Code built against an SDK from before iOS 17 binds a framework's
        // Swift API to its overlay, /usr/lib/swift/libswift<Name>.dylib:
        // the additions beside it are searched after the overlay too.
        size_t prefix = strlen(SWIFT_LIBRARY_DIR "libswift");
        size_t length = strlen(dep->install_name);
        if (dep->image && length > prefix + 6 &&
            strncmp(dep->install_name, SWIFT_LIBRARY_DIR "libswift", prefix) == 0 &&
            strcmp(dep->install_name + length - 6, ".dylib") == 0) {
            char relative[PATH_MAX], path[PATH_MAX];
            snprintf(relative, sizeof(relative), "libswift%.*sAdditions.dylib",
                     (int)(length - prefix - 6), dep->install_name + prefix);
            if (runtime_relative_file(loader, relative, true, path, sizeof(path))) {
                perry_image *additions = find_loaded(loader, path);
                if (!additions)
                    additions = load_image(loader, path);
                if (additions != image && additions != dep->image)
                    dep->swift_additions = additions;
            }
            continue;
        }
        const char *framework = strstr(dep->install_name, "/System/Library/Frameworks/");
        if (!dep->provider || !framework)
            continue;
        const char *base = strrchr(dep->install_name, '/') + 1;
        char relative[PATH_MAX], path[PATH_MAX];
        snprintf(relative, sizeof(relative), "libswift%s.dylib", base);
        if (runtime_relative_file(loader, relative, true, path, sizeof(path))) {
            perry_image *overlay = find_loaded(loader, path);
            if (!overlay)
                overlay = load_image(loader, path);
            if (overlay != image)
                dep->swift_overlay = overlay;
        }
        snprintf(relative, sizeof(relative), "libswift%sAdditions.dylib", base);
        if (runtime_relative_file(loader, relative, true, path, sizeof(path))) {
            perry_image *additions = find_loaded(loader, path);
            if (!additions)
                additions = load_image(loader, path);
            if (additions != image)
                dep->swift_additions = additions;
        }
    }
}

// A Mac Catalyst image's libraries are iOS apps' own here. Darwin keeps
// its iOS ones under /System/iOSSupport, and all of its frameworks are
// versioned: /System/iOSSupport/System/Library/Frameworks/UIKit.framework/Versions/A/UIKit
// is /System/Library/Frameworks/UIKit.framework/UIKit, CoreText's
// Versions/A/CoreText is iOS's CoreText (UIKit's, not a Mac app's AppKit's),
// and /System/iOSSupport/usr/lib/swift/X is /usr/lib/swift/X.
static bool catalyst_install_name(const char *name, char *out, size_t out_size) {
    static const char prefix[] = "/System/iOSSupport/";
    const char *rest = name;
    if (strncmp(name, prefix, strlen(prefix)) == 0)
        rest = name + strlen(prefix) - 1;
    else if (strncmp(name, "/System/Library/", 16) != 0 || !strstr(name, ".framework/Versions/"))
        return false;
    const char *versions = strstr(rest, ".framework/Versions/");
    if (versions) {
        const char *leaf = strrchr(rest, '/');
        snprintf(out, out_size, "%.*s.framework/%s", (int)(versions - rest), rest, leaf + 1);
    } else {
        snprintf(out, out_size, "%s", rest);
    }
    return true;
}

// The kernel boundary of native mode: libraries that are always Perry's,
// as they are where Apple's code meets the kernel (libSystem and its
// parts) or Perry's own unwinder (libgcc_s). IOKit is Apple's: Perry's
// needs a newer Objective-C runtime than Mac OS X 10.5's.
static bool native_boundary(const char *name) {
    return strncmp(name, "/usr/lib/libSystem.", 19) == 0 || strncmp(name, "/usr/lib/system/", 16) == 0 ||
           strncmp(name, "/usr/lib/libgcc_s.", 18) == 0;
}

// In native mode, the file at an install name under the Darwin root, for
// any library above the boundary, as a malloc'd path; else NULL.
static char *native_library_file(perry_loader *loader, const char *name) {
    if (!loader->native || name[0] != '/' || native_boundary(name))
        return NULL;
    char rooted[PATH_MAX];
    snprintf(rooted, sizeof(rooted), "%s%s", loader->darwin_root, name);
    return file_exists(rooted) ? strdup(rooted) : NULL;
}

// Outside native mode, a library nothing else supplies (no provider, not in
// the app) at an absolute path, from the Darwin root when one is given:
// Apple's private frameworks, over Perry's
// providers. NULL if there is none.
static char *darwin_root_fallback(perry_loader *loader, const char *name) {
    if (!loader->darwin_root || loader->native || name[0] != '/')
        return NULL;
    char rooted[PATH_MAX];
    snprintf(rooted, sizeof(rooted), "%s%s", loader->darwin_root, name);
    return file_exists(rooted) ? strdup(rooted) : NULL;
}

// MARK: - Native frameworks

// The Mach-O framework of the runtime that stands for a system library, when
// the process uses them (native_frameworks.h).
static bool native_framework_file(perry_loader *loader, const char *name, char *out, size_t out_size) {
    char relative[PATH_MAX];
    return loader->native_frameworks && native_framework_file_name(name, relative, sizeof(relative)) &&
        runtime_relative_file(loader, relative, false, out, out_size);
}

#if NATIVE_FRAMEWORKS_SUPPORTED
// The files looked at for what they link, by path.
typedef struct {
    char **paths;
    size_t count;
} scanned_files;

// The first library that a file of the app's links, itself or through the
// app's other libraries, whose provider can't be in a process with the native
// frameworks; NULL if there is none. The name returned is malloc'd.
static char *needs_replaced_provider(perry_loader *loader, const char *path, scanned_files *seen) {
    for (size_t i = 0; i < seen->count; i++)
        if (strcmp(seen->paths[i], path) == 0)
            return NULL;
    seen->paths = realloc(seen->paths, sizeof(char *) * (seen->count + 1));
    if (!seen->paths)
        perry_fatal("out of memory");
    seen->paths[seen->count++] = strdup(path);

    macho_file file;
    if (!macho_loadable(path) || !open_macho(path, &file))
        return NULL;
    // As much of an image as finding its libraries takes.
    perry_image image = { .path = (char *)path, .header = (const mach_header_t *)file.data };
    FOR_EACH_LOAD_COMMAND(image.header, lc) {
        if (lc->cmd != LC_RPATH)
            continue;
        const struct rpath_command *rc = (const void *)lc;
        image.rpaths = realloc(image.rpaths, sizeof(char *) * (image.rpath_count + 1));
        if (!image.rpaths)
            perry_fatal("out of memory");
        image.rpaths[image.rpath_count++] = (const char *)rc + rc->path_offset;
    }
    char *needed = NULL;
    FOR_EACH_LOAD_COMMAND(image.header, command) {
        if (command->cmd != LC_LOAD_DYLIB && command->cmd != LC_LOAD_WEAK_DYLIB && command->cmd != LC_REEXPORT_DYLIB &&
            command->cmd != LC_LOAD_UPWARD_DYLIB && command->cmd != LC_LAZY_LOAD_DYLIB)
            continue;
        const struct dylib_command *dc = (const void *)command;
        const char *name = (const char *)dc + dc->name_offset;
        if (strncmp(name, "/System/", 8) == 0 || strncmp(name, "/usr/lib/", 9) == 0) {
            char short_name[256], found[PATH_MAX];
            if (!native_framework_file(loader, name, found, sizeof(found)) &&
                !swift_runtime_framework(loader, name, found, sizeof(found)) &&
                provider_short_name(name, short_name, sizeof(short_name)) && replaced_by_native_frameworks(short_name))
                needed = strdup(name);
        } else {
            char *library = name[0] == '@' ? expand_install_name(loader, &image, name) : file_exists(name) ? strdup(name) : NULL;
            if (library)
                needed = needs_replaced_provider(loader, library, seen);
            free(library);
        }
        if (needed)
            break;
    }
    free(image.rpaths);
    close_macho(&file);
    return needed;
}
#endif

// Decides, once the program is mapped and before what it links is loaded,
// whether this process has the native frameworks or the providers.
static void select_native_frameworks(perry_loader *loader) {
#if NATIVE_FRAMEWORKS_SUPPORTED
    char file[PATH_MAX];
    loader->native_frameworks = !loader->native && loader->main_image->platform == PLATFORM_MACOS &&
        native_frameworks_wanted(getenv("PERRY_NATIVE_FRAMEWORKS"));
    if (!native_framework_file(loader, "/System/Library/Frameworks/AppKit.framework/AppKit", file, sizeof(file))) {
        loader->native_frameworks = false;
        return;
    }
    scanned_files seen = {0};
    char *needed = needs_replaced_provider(loader, loader->main_image->path, &seen);
    for (size_t i = 0; i < seen.count; i++)
        free(seen.paths[i]);
    free(seen.paths);
    if (needed) {
        perry_trace(PERRY_TRACE_LOAD, "AppKit's provider rather than the native one, for %s", needed);
        loader->native_frameworks = false;
    } else {
        // The FontConfig that Core Text's engine is over is Darwin's build
        // of it, which looks for its settings where a Mac has them: the
        // fonts are this machine's.
        setenv("FONTCONFIG_PATH", "/etc/fonts", 0);
    }
    free(needed);
#else
    loader->native_frameworks = false;
#endif
}

bool perry_native_frameworks_lookup(perry_loader *loader, const char *name, perry_symbol *out) {
    if (!loader->native_frameworks)
        return false;
    for (perry_image *image = loader->images; image; image = image->next) {
        if (!image->path || !strstr(image->path, "/" NATIVE_FRAMEWORKS_DIR) || image->searching)
            continue;
        // Its re-exports may lead back here.
        image->searching = true;
        bool found = perry_exports_lookup(loader, image, name, out, 0);
        image->searching = false;
        if (found)
            return true;
    }
    return false;
}

static void load_dependencies(perry_loader *loader, perry_image *image) {
    for (uint32_t i = 0; i < image->dep_count; i++) {
        perry_dependency *dep = &image->deps[i];
        const char *name = dep->install_name;

        // Native mode: Apple's library from the root, before anything of
        // Perry's that would stand in for it. A process has Apple's
        // CoreFoundation or Perry's, never both, as their objects are bridged
        // to different Objective-C runtimes.
        char *native = native_library_file(loader, name);
        if (native) {
            perry_trace(PERRY_TRACE_LOAD, "%s -> %s (native)", name, native);
            dep->image = find_loaded(loader, native);
            if (!dep->image)
                dep->image = load_image(loader, native);
            free(native);
            continue;
        }

        // Mac Catalyst code is iOS code: its UIKit is iOS apps' provider. Its
        // AppKit, which such an app links for a few Mac touches, is not
        // AppKit's provider, which defines classes UIKit's does
        // (NSLayoutConstraint) when one process can hold only one of each.
        // The text constants both frameworks export (NSFontAttributeName,
        // UIFontWeightBold, NSHTMLTextDocumentType), which a Mac Catalyst
        // image binds to AppKit, come from UIKit's.
        char catalyst_name[PATH_MAX];
        if (image->platform == PLATFORM_MACCATALYST) {
            if (strstr(name, "/AppKit.framework/")) {
                dep->provider = perry_find_provider(loader, "/System/Library/Frameworks/UIKit.framework/UIKit");
                perry_trace(PERRY_TRACE_LOAD, "%s: UIKit's provider for a Mac Catalyst image", name);
                continue;
            }
            if (catalyst_install_name(name, catalyst_name, sizeof(catalyst_name))) {
                perry_trace(PERRY_TRACE_LOAD, "%s -> %s", name, catalyst_name);
                name = catalyst_name;
            }
        }

        // AppKit and the frameworks under it, as Mach-O. Cocoa, which is
        // AppKit's here, re-exports Foundation too.
        char native_path[PATH_MAX];
        if (native_framework_file(loader, name, native_path, sizeof(native_path))) {
            perry_trace(PERRY_TRACE_LOAD, "%s -> %s", name, native_path);
            dep->image = find_loaded(loader, native_path);
            if (!dep->image)
                dep->image = load_image(loader, native_path);
            if (strstr(name, "/Cocoa.framework/"))
                dep->provider = perry_find_provider(loader, "/System/Library/Frameworks/Foundation.framework/Foundation");
            continue;
        }

        // Swift's libraries, from the Darwin runtime given, when it has them,
        // and frameworks written in Swift that it holds (Combine).
        char swift_path[PATH_MAX];
        // The C library's Swift API, which newer SDKs split into libswift_errno,
        // libswift_DarwinFoundation1-3 and libswift_Builtin_float, is the
        // Darwin overlay's in a runtime without those libraries (Swift 5.0's,
        // or Perry's own Darwin overlay, which has all of it).
        static const char *const darwin_parts[] = {
            "/usr/lib/swift/libswift_errno.dylib",
            "/usr/lib/swift/libswift_DarwinFoundation1.dylib",
            "/usr/lib/swift/libswift_DarwinFoundation2.dylib",
            "/usr/lib/swift/libswift_DarwinFoundation3.dylib",
            "/usr/lib/swift/libswift_Builtin_float.dylib",
        };
        // XCTest's Swift API, which test bundles built with a current Xcode
        // link as @rpath/libXCTestSwiftSupport.dylib, is the XCTest overlay's.
        const char *leaf = strrchr(name, '/');
        if (leaf && strcmp(leaf, "/libXCTestSwiftSupport.dylib") == 0) {
            perry_trace(PERRY_TRACE_LOAD, "%s -> /usr/lib/swift/libswiftXCTest.dylib", name);
            name = "/usr/lib/swift/libswiftXCTest.dylib";
        }
        for (size_t part = 0; part < sizeof(darwin_parts) / sizeof(darwin_parts[0]); part++)
            if (strcmp(name, darwin_parts[part]) == 0 && !swift_runtime_file(loader, name, swift_path, sizeof(swift_path))) {
                name = "/usr/lib/swift/libswiftDarwin.dylib";
                break;
            }
        if (swift_runtime_file(loader, name, swift_path, sizeof(swift_path)) ||
            swift_runtime_framework(loader, name, swift_path, sizeof(swift_path))) {
            dep->image = find_loaded(loader, swift_path);
            if (!dep->image)
                dep->image = load_image(loader, swift_path);
#if defined(__x86_64__)
            // Older Mac apps bind Swift URL initializers to the overlay.
            // Look in the Foundation provider after the loaded overlay,
            // whose URL conversions the provider uses.
            if (dep->image && loader->main_image->platform == PLATFORM_MACOS &&
                strcmp(name, SWIFT_LIBRARY_DIR "libswiftFoundation.dylib") == 0) {
                dep->provider = perry_find_provider(loader, FRAMEWORKS_DIR "Foundation.framework/Foundation");
                continue;
            }
#endif
            // A framework with Swift code (StoreKit's) may have Objective-C
            // classes of a provider too: lookups try the image, then it.
            if (name[0] == '/')
                dep->provider = perry_find_provider(loader, name);
            continue;
        }

        if (loader->swift_runtime_split && swiftui_install_name(name)) {
            if (!dep->weak && !loader->report)
                perry_fatal("SwiftUI for %s is missing from %s", perry_platform_name(loader->main_image->platform),
                            loader->swift_runtime_dir);
            continue;
        }

        // A framework that is only Swift (CreateML), which newer SDKs link by
        // the framework's path and older ones as /usr/lib/swift/libswift<Name>:
        // without a provider or a framework built for Perry, it is that
        // overlay of the runtime given.
        if (loader->swift_runtime_dir && strncmp(name, FRAMEWORKS_DIR, strlen(FRAMEWORKS_DIR)) == 0
            && !perry_find_provider(loader, name)) {
            const char *start = name + strlen(FRAMEWORKS_DIR);
            const char *dot = strstr(start, ".framework/");
            char relative[PATH_MAX], overlay[PATH_MAX];
            if (dot) {
                snprintf(relative, sizeof(relative), "libswift%.*s.dylib", (int)(dot - start), start);
                if (runtime_relative_file(loader, relative, true, overlay, sizeof(overlay))) {
                    perry_trace(PERRY_TRACE_LOAD, "%s -> %s", name, overlay);
                    dep->image = find_loaded(loader, overlay);
                    if (!dep->image)
                        dep->image = load_image(loader, overlay);
                    continue;
                }
            }
        }

        // A system library built for Perry as Mach-O, over a provider.
        char darwin_path[PATH_MAX];
        if (darwin_library_file(loader, name, darwin_path, sizeof(darwin_path))) {
            perry_trace(PERRY_TRACE_LOAD, "%s -> %s", name, darwin_path);
            dep->image = find_loaded(loader, darwin_path);
            if (!dep->image)
                dep->image = load_image(loader, darwin_path);
            continue;
        }

        // PerryBom supplies the copier. A container with Leopard's Bom
        // also has its storage and tree APIs for ProKit theme archives.
        // Load one implementation so handles stay with their creator.
        bool supplied_bom = false;
        if (loader->root && strcmp(name, "/System/Library/PrivateFrameworks/Bom.framework/Versions/A/Bom") == 0) {
            char rooted[PATH_MAX];
            int length = snprintf(rooted, sizeof(rooted), "%s%s", loader->root, name);
            supplied_bom = length > 0 && (size_t)length < sizeof(rooted) && file_exists(rooted);
        }

        // Linux providers stand in for system libraries.
        if (name[0] == '/' && !supplied_bom)
            dep->provider = perry_find_provider(loader, name);
        if (dep->provider) {
            perry_trace(PERRY_TRACE_LOAD, "%s -> provider %s", name, dep->provider->path);
            continue;
        }

        // A library the app ships that a provider stands in for by its name,
        // as for one it opens while it runs: libsteam_api.dylib's is
        // libPerrysteam_api.so, over the Linux Steam client.
        const char *base = strrchr(name, '/');
        base = base ? base + 1 : name;
        if (name[0] == '@' && strncmp(base, "lib", 3) == 0 && !ships_its_own(base) &&
            (dep->provider = perry_find_provider(loader, base))) {
            perry_trace(PERRY_TRACE_LOAD, "%s -> provider %s", name, dep->provider->path);
            continue;
        }

        // As dyld does, DYLD_LIBRARY_PATH's directories first, by the
        // library's file name, for all but the system's: Valve's GoldSrc
        // games' launch script points it at the game's directory, where
        // hw.dylib's release/vgui.dylib is.
        if (strncmp(name, "/System/", 8) != 0 && strncmp(name, "/usr/lib/", 9) != 0) {
            char *found = library_path_file(base);
            if (found) {
                perry_trace(PERRY_TRACE_LOAD, "%s -> %s (DYLD_LIBRARY_PATH)", name, found);
                dep->image = find_loaded(loader, found);
                if (!dep->image)
                    dep->image = load_image(loader, found);
                free(found);
                continue;
            }
        }

        // Libraries shipped inside the app are loaded as Mach-O; one at an
        // absolute path the host lacks may be in the app's container, which
        // is its root: Xcode 2 links its private frameworks in
        // /System/Library/PrivateFrameworks, where its installer put them.
        char *path = name[0] == '@' ? expand_install_name(loader, image, name)
                                    : (file_exists(name) ? strdup(name) : NULL);
        if (!path && name[0] == '/' && loader->root) {
            char rooted[PATH_MAX];
            snprintf(rooted, sizeof(rooted), "%s%s", loader->root, name);
            if (file_exists(rooted)) {
                perry_trace(PERRY_TRACE_LOAD, "%s -> %s", name, rooted);
                path = strdup(rooted);
            }
        }
        if (!path && (path = darwin_root_fallback(loader, name)))
            perry_trace(PERRY_TRACE_LOAD, "%s -> %s (Darwin root)", name, path);
        if (path) {
            dep->image = find_loaded(loader, path);
            if (!dep->image)
                dep->image = load_image(loader, path);
            free(path);
            continue;
        }

        if (dep->weak)
            perry_trace(PERRY_TRACE_LOAD, "weak dependency %s not found", name);
        else if (!loader->report)
            perry_warn("%s: library not available: %s", image->path, name);
    }
    attach_swift_overlays(loader, image);
}

static perry_image *load_image(perry_loader *loader, const char *path) {
    macho_file file;
    if (!open_macho(path, &file))
        perry_fatal("cannot open %s: %s", path, strerror(errno));
    perry_trace(PERRY_TRACE_LOAD, "loading %s", path);
    perry_image *image = map_image(loader, path, &file);
    close_macho(&file);
    if (!loader->main_image) {
        loader->main_image = image;
        select_swift_runtime(loader, image->platform);
        select_native_frameworks(loader);
    } else if (loader->swift_runtime_split && !loader->native && image->install_name &&
               swiftui_install_name(image->install_name)) {
        uint32_t expected = loader->main_image->platform;
        if ((expected == PLATFORM_MACOS || expected == PLATFORM_IOS || expected == PLATFORM_MACCATALYST) &&
            image->platform != expected)
            perry_fatal("%s: SwiftUI is for %s, expected %s", path,
                        perry_platform_name(image->platform), perry_platform_name(expected));
    }
    {
        const char *name = strrchr(path, '/');
        perry_trace(PERRY_TRACE_LOAD, "image %s at %p", name != NULL ? name + 1 : path, (void *)image->base);
    }
    if (!loader->report)
        perry_make_calls_once(image);

    if (image->encrypted && !loader->report)
        perry_fatal("%s: binary is encrypted (cryptid %u); only decrypted binaries can be loaded",
                    path, image->cryptid);
    if (image->platform == PLATFORM_TVOS || image->platform == PLATFORM_WATCHOS)
        perry_warn("%s: built for %s; only iOS and macOS binaries are supported",
                   path, perry_platform_name(image->platform));

    if (loading_count < sizeof(loading) / sizeof(loading[0]))
        loading[loading_count] = image;
    loading_count++;
    load_dependencies(loader, image);
    loading_count--;
    return image;
}

perry_image *perry_load_executable(perry_loader *loader, const char *path) {
    macho_file file;
    if (!open_macho(path, &file))
        perry_fatal("cannot open %s: %s", path, strerror(errno));
    const mach_header_t *mh = (const mach_header_t *)file.data;
    // A report may be of a library or a bundle: what it needs is listed the
    // same way, and nothing of it runs.
    bool reported = loader->report && (mh->filetype == MH_DYLIB || mh->filetype == MH_BUNDLE);
    if (mh->filetype != MH_EXECUTE && !reported)
        perry_fatal("%s: not an executable (file type %u)", path, mh->filetype);
    close_macho(&file);

    perry_image *loaded = load_image(loader, path);

    // DYLD_INSERT_LIBRARIES, as dyld has it: Mach-O libraries, separated by
    // colons, loaded with the program though it does not link them. Their
    // initializers run before the program's.
    const char *inserted = getenv("DYLD_INSERT_LIBRARIES");
    while (inserted && *inserted) {
        size_t length = strcspn(inserted, ":");
        char *library = strndup(inserted, length);
        if (length && !find_loaded(loader, library)) {
            if (file_exists(library))
                load_image(loader, library);
            else
                perry_warn("DYLD_INSERT_LIBRARIES: %s: not found", library);
        }
        free(library);
        inserted += length + (inserted[length] == ':');
    }

    // A gamepad's settings (PERRY_GAMECONTROLLER_..., PERRY_COREMOTION_...)
    // are GameController's provider's, which reads gamepads: it is loaded
    // for them though the program links neither framework, as one from
    // before either does not.
    for (char **variable = environ; variable && *variable; variable++) {
        if (strncmp(*variable, "PERRY_GAMECONTROLLER_", 21) == 0 || strncmp(*variable, "PERRY_COREMOTION_", 17) == 0) {
            perry_find_provider(loader, "/System/Library/Frameworks/GameController.framework/GameController");
            break;
        }
    }

    // Bind every image after all of them are mapped, so symbols resolve across images.
    for (perry_image *img = loader->images; img; img = img->next) {
        perry_apply_fixups(loader, img);
        if (!loader->report) {
            perry_register_unwind_info(img);
            perry_setup_thread_locals(img);
        }
        protect_image(img);
    }
    return loaded;
}

// MARK: - Initializers and entry

// Matches the ProgramVars structure dyld passes to initializers.
struct program_vars {
    const void *mh;
    int *NXArgcPtr;
    char ***NXArgvPtr;
    char ***environPtr;
    const char **__prognamePtr;
};

static int program_argc;
static char **program_argv;
static char **program_envp;
static const char *program_name;

typedef void (*initializer_fn)(int, char **, char **, char **, const struct program_vars *);

// Providers' image hooks (perry_provider_image_init), found at startup.
static perry_provider_image_fn *image_hooks;
static uint32_t image_hook_count;

// Providers' image_map hooks (perry_provider_image_map): told of every
// image before any initializer runs.
static perry_provider_image_fn *map_hooks;
static uint32_t map_hook_count;

// An image after the libraries it links, as initializers run: an old
// Objective-C image's classes are linked to their superclasses by name as
// it is registered, so a framework's must be there before a subclass's in
// the program or another framework (Adium's plug-ins subclass its
// framework's AIPlugin).
static void notify_image_mapped(perry_image *image) {
    if (image->map_notified)
        return;
    image->map_notified = true;
    for (uint32_t i = 0; i < image->dep_count; i++)
        if (image->deps[i].image)
            notify_image_mapped(image->deps[i].image);
    perry_image_info info = { image->header, image->slide, image->path };
    for (uint32_t i = 0; i < map_hook_count; i++)
        map_hooks[i](&info);
}

static void notify_images_mapped(perry_loader *loader) {
    for (perry_image *img = loader->images; img; img = img->next)
        notify_image_mapped(img);
}

static void notify_image_init(perry_image *image) {
    perry_image_info info = { image->header, image->slide, image->path };
    for (uint32_t i = 0; i < image_hook_count; i++)
        image_hooks[i](&info);
}

static void run_image_initializers(perry_loader *loader, perry_image *image, int argc, char **argv,
                                   char **envp, char **apple) {
    if (image->initialized || image->initializing)
        return;
    image->initializing = true;
    for (uint32_t i = 0; i < image->dep_count; i++)
        if (image->deps[i].image)
            run_image_initializers(loader, image->deps[i].image, argc, argv, envp, apple);

    notify_image_init(image);
    seal_image(image);

    struct program_vars vars = {
        image->header, &program_argc, &program_argv, &program_envp, &program_name,
    };
    // dyld runs LC_ROUTINES' routine before the image's initializers.
    if (image->routines_init) {
        initializer_fn fn = (initializer_fn)perry_image_vmaddr(image, image->routines_init);
        perry_trace(PERRY_TRACE_INIT, "initialization routine %p in %s", (void *)fn, image->path);
        PERRY_DARWIN_CALL(PERRY_DARWIN_FUNCTION(fn)(argc, argv, envp, apple, &vars));
    }
    for (uint32_t s = 0; s < image->segment_count; s++) {
        const perry_segment *seg = &image->segments[s];
        for (uint32_t j = 0; j < seg->nsects; j++) {
            const section_t *sect = &seg->sections[j];
            uint32_t type = sect->flags & SECTION_TYPE;
            if (type == S_MOD_INIT_FUNC_POINTERS) {
                initializer_fn *fns = perry_image_vmaddr(image, sect->addr);
                for (uint64_t k = 0; k < sect->size / sizeof(void *); k++) {
                    perry_trace(PERRY_TRACE_INIT, "initializer %p in %s", (void *)fns[k], image->path);
                    PERRY_DARWIN_CALL(PERRY_DARWIN_FUNCTION(fns[k])(argc, argv, envp, apple, &vars));
                }
            } else if (type == S_INIT_FUNC_OFFSETS) {
                const uint32_t *offsets = perry_image_vmaddr(image, sect->addr);
                for (uint64_t k = 0; k < sect->size / sizeof(uint32_t); k++) {
                    initializer_fn fn = (initializer_fn)(void *)(image->base + offsets[k]);
                    perry_trace(PERRY_TRACE_INIT, "initializer %p in %s", (void *)fn, image->path);
                    PERRY_DARWIN_CALL(PERRY_DARWIN_FUNCTION(fn)(argc, argv, envp, apple, &vars));
                }
            }
        }
    }
    image->initializing = false;
    image->initialized = true;
}

static perry_loader *startup_loader;

static void *find_symbol(const char *install_name, const char *name) {
    perry_loader *loader = startup_loader;
    char swift_path[PATH_MAX];
    if (install_name && !loader->native && swiftui_install_name(install_name)) {
        if (runtime_relative_file(loader, "SwiftUI.framework/SwiftUI",
                                  !loader->swift_runtime_split, swift_path, sizeof(swift_path)))
            install_name = swift_path;
        else if (loader->swift_runtime_split)
            return NULL;
    }
    if (install_name && native_framework_file(loader, install_name, swift_path, sizeof(swift_path)))
        install_name = swift_path;
    // The embedded framework may use a versioned LC_ID_DYLIB even when
    // the caller opened its unversioned symlink.
    if (install_name && !strncmp(install_name, "@rpath/", 7) && loader->main_image) {
        char *resolved = expand_install_name(loader, loader->main_image, install_name);
        perry_image *loaded = resolved ? find_loaded(loader, resolved) : NULL;
        free(resolved);
        if (loaded)
            install_name = loaded->path;
    }
    for (perry_image *image = loader->images; image; image = image->next) {
        if (image->stood_in_for)
            continue;
        // By install name, or by path: the main program's, and a library's
        // that was opened by its path while the program ran.
        if (install_name && !(image->install_name && strcmp(image->install_name, install_name) == 0) &&
            !(image->path && strcmp(image->path, install_name) == 0))
            continue;
        perry_symbol sym = {0};
        if (perry_exports_lookup(loader, image, name, &sym, 0) && sym.found)
            return sym.address;
        if (install_name)
            return NULL;
    }
    if (install_name)
        return perry_provider_symbol(loader, install_name, name);
    // Metal's functions by name, as Unity looks MTLCreateSystemDefaultDevice
    // up with dlsym: Metal's provider before QuartzCore's, which has
    // stand-ins that answer there is no device, for when Metal's is missing.
    if (strncmp(name, "_MTL", 4) == 0) {
        void *address = perry_provider_symbol(loader, "/System/Library/Frameworks/Metal.framework/Metal", name);
        if (address)
            return address;
    }
    for (uint32_t i = 0; i < loader->provider_count; i++) {
        perry_provider *provider = loader->providers[i];
        if (!provider->handle)
            continue;
        void *address = perry_provider_symbol(loader, provider->install_name, name);
        if (address)
            return address;
    }
    return NULL;
}

// As dlsym(RTLD_NEXT) looks for code at `caller`: in the images loaded
// after the one it is in, then in the providers. A library that defines a
// function of the system's, to wrap it, finds the system's so.
static void *find_symbol_after(const void *caller, const char *name) {
    perry_loader *loader = startup_loader;
    perry_image *from = NULL;
    for (perry_image *image = loader->images; image && !from; image = image->next) {
        const uint8_t *start = perry_image_vmaddr(image, image->vm_start);
        if ((const uint8_t *)caller >= start && (const uint8_t *)caller < start + image->vm_size)
            from = image;
    }
    for (perry_image *image = from ? from->next : loader->images; image; image = image->next) {
        perry_symbol sym = {0};
        if (!image->stood_in_for && perry_exports_lookup(loader, image, name, &sym, 0) && sym.found)
            return sym.address;
    }
    for (uint32_t i = 0; i < loader->provider_count; i++) {
        perry_provider *provider = loader->providers[i];
        if (!provider->handle)
            continue;
        void *address = perry_provider_symbol(loader, provider->install_name, name);
        if (address)
            return address;
    }
    return NULL;
}

// What dlsym and the like give Darwin code, which may call it: on ppc a Linux
// function's stub that sets r2.
static void *darwin_callable(void *address) {
#if defined(__powerpc__) && !defined(__powerpc64__)
    return perry_ppc_linux_entry(address);
#else
    return address;
#endif
}

static void *lookup_symbol(const char *install_name, const char *name) {
    return darwin_callable(find_symbol(install_name, name));
}

static void *lookup_symbol_after(const void *caller, const char *name) {
    return darwin_callable(find_symbol_after(caller, name));
}

// Darwin's layering: libSystem, then libobjc, then libdispatch (whose
// objects are Objective-C classes here), then Foundation, then the
// frameworks above them, which may use the layers below at startup, then
// the frameworks whose classes subclass UIKit's.
static int provider_layer(const perry_provider *provider) {
    const char *name = provider->install_name;
    if (strcmp(name, "/usr/lib/system/libdispatch.dylib") == 0)
        return 2;
    if (strncmp(name, "/usr/lib/system/", 16) == 0 || strstr(name, "/libSystem."))
        return 0;
    if (strstr(name, "/libobjc."))
        return 1;
    if (strstr(name, "/Foundation.framework/") || strstr(name, "/CoreFoundation.framework/"))
        return 3;
    // UIKit's views are QuartzCore's layers' delegates, and MapKit's views
    // are UIKit's (or AppKit's, a layer down, in a Mac app): by the provider's library, as UIKit's stands in for
    // several frameworks (AdSupport, OpenGLES, WebKit…), any of which an
    // app may name first.
    const char *library = provider->path ? strrchr(provider->path, '/') : NULL;
    library = library ? library + 1 : provider->path;
    if ((library && strcmp(library, "libPerryUIKit.so") == 0) || strstr(name, "/UIKit.framework/") ||
        strstr(name, "/OpenGLES.framework/") || strstr(name, "/GLKit.framework/") || strstr(name, "/WebKit.framework/"))
        return 5;
    if ((library && (strcmp(library, "libPerryMapKit.so") == 0 || strcmp(library, "libPerryMapKitAppKit.so") == 0)) ||
        strstr(name, "/MapKit.framework/"))
        return 6;
    // Quartz's Quick Look panel is an AppKit panel.
    if ((library && strcmp(library, "libPerryQuartz.so") == 0) || strstr(name, "/Quartz.framework/") ||
        strstr(name, "/QuickLookUI.framework/"))
        return 6;
    // SceneKit's and SpriteKit's nodes and views subclass UIKit's or
    // AppKit's responders and views.
    if ((library && strcmp(library, "libPerrySceneKit.so") == 0) || strstr(name, "/SceneKit.framework/") ||
        strstr(name, "/SpriteKit.framework/") || strstr(name, "/GameplayKit.framework/"))
        return 6;
    return 4;
}

// Passes the program's arguments and bundle to providers, e.g. for
// _NSGetArgv in libSystem and the main bundle in Foundation. Providers
// start a layer at a time, in load order within a layer.
static bool load_library(const char *path);
static void *lookup_shipped_symbol(const char *path, const char *name);

// Called again when a library opened while the program runs brings in
// providers that weren't loaded: only those are started.
static void start_providers(perry_loader *loader, perry_image *image) {
    startup_loader = loader;
    static perry_startup_info info;
    if (!info.version) {
        info = (perry_startup_info){
            .version = PERRY_STARTUP_INFO_VERSION,
            .argc = program_argc,
            .argv = program_argv,
            .envp = program_envp,
            .progname = program_name,
            .executable_path = image->path,
            .bundle_path = loader->bundle_path,
            .main_header = image->header,
            .lookup_symbol = lookup_symbol,
            .load_library = load_library,
            .lookup_symbol_after = lookup_symbol_after,
            .main_platform = image->platform,
            .main_minos = image->minos,
            .main_sdk = image->sdk,
            .lookup_shipped_symbol = lookup_shipped_symbol,
        };
    }
    // A provider that loads another as it starts (QuartzCore loads
    // CoreGraphics) comes back here: then only the layers up to its own
    // start, as the layers above need it to have finished starting, and
    // the pass that is under way starts them after it.
    static int starting_layer = -1;
    int last_layer = starting_layer >= 0 ? starting_layer : 6;
    // Several install names may share one provider; start each library once.
    for (int layer = 0; layer <= last_layer; layer++)
    for (uint32_t i = 0; i < loader->provider_count; i++) {
        void *handle = loader->providers[i]->handle;
        bool seen = !handle || loader->providers[i]->started;
        for (uint32_t j = 0; j < i && !seen; j++)
            seen = loader->providers[j]->handle == handle;
        if (seen || provider_layer(loader->providers[i]) != layer)
            continue;
        loader->providers[i]->started = true;
        perry_provider_startup_fn fn = (perry_provider_startup_fn)dlsym(handle, PERRY_PROVIDER_STARTUP_SYMBOL);
        if (fn) {
            int outer_layer = starting_layer;
            starting_layer = layer;
            fn(&info);
            starting_layer = outer_layer;
        }
        perry_provider_image_fn hook = (perry_provider_image_fn)dlsym(handle, PERRY_PROVIDER_IMAGE_INIT_SYMBOL);
        if (hook) {
            image_hooks = realloc(image_hooks, sizeof(*image_hooks) * (image_hook_count + 1));
            image_hooks[image_hook_count++] = hook;
        }
        perry_provider_image_fn map_hook = (perry_provider_image_fn)dlsym(handle, PERRY_PROVIDER_IMAGE_MAP_SYMBOL);
        if (map_hook) {
            map_hooks = realloc(map_hooks, sizeof(*map_hooks) * (map_hook_count + 1));
            map_hooks[map_hook_count++] = map_hook;
            // The images already announced were announced without it.
            for (perry_image *img = loader->images; img; img = img->next) {
                if (!img->map_notified)
                    continue;
                perry_image_info info = { img->header, img->slide, img->path };
                map_hook(&info);
            }
        }
    }
}

void perry_start_late_providers(perry_loader *loader) {
    if (startup_loader == loader && loader->main_image)
        start_providers(loader, loader->main_image);
}

void perry_run_initializers(perry_loader *loader, perry_image *image, int argc, char **argv, char **envp,
                            char **apple) {
    program_argc = argc;
    program_argv = argv;
    program_envp = envp;
    const char *slash = strrchr(argv[0], '/');
    program_name = slash ? slash + 1 : argv[0];
    start_providers(loader, image);
    perry_resolve_pending_ivar_offsets(loader);
    perry_make_witness_tables(loader);
    notify_images_mapped(loader);
    // Dependencies first, in load order, then the main executable last.
    for (perry_image *img = loader->images; img; img = img->next)
        if (img != image)
            run_image_initializers(loader, img, argc, argv, envp, apple);
    run_image_initializers(loader, image, argc, argv, envp, apple);
}

// Finds _main in an executable's symbol table, with the Thumb bit its
// definition carries, for executables that LC_UNIXTHREAD starts.
static void *find_main(perry_image *image) {
    const struct symtab_command *st = image->symtab;
    if (!st)
        return NULL;
#if defined(__LP64__)
    const struct nlist_64 *syms = perry_image_fileoff(image, st->symoff);
#else
    const struct nlist *syms = perry_image_fileoff(image, st->symoff);
#endif
    const char *strings = perry_image_fileoff(image, st->stroff);
    if (!syms || !strings)
        return NULL;
    for (uint32_t i = 0; i < st->nsyms; i++) {
        const __typeof__(*syms) *sym = &syms[i];
        if ((sym->n_type & N_STAB) || (sym->n_type & N_TYPE) != N_SECT || sym->n_strx >= st->strsize)
            continue;
        if (strcmp(strings + sym->n_strx, "_main") != 0)
            continue;
#if defined(__arm__)
        uintptr_t address = (uintptr_t)perry_image_vmaddr(image, sym->n_value & ~1u);
        return (void *)(address | ((sym->n_desc & N_ARM_THUMB_DEF) || (sym->n_value & 1) ? 1 : 0));
#else
        return perry_image_vmaddr(image, sym->n_value);
#endif
    }
    return NULL;
}

#if defined(__arm__)
// Starts a program at crt1's `start` as the kernel does: sp at argc, then
// argv, the environment and the apple strings, each ended by a NULL. `start`
// calls main with them and exits with its result.
__attribute__((noreturn))
static void run_start(void *start, int argc, char **argv, char **envp, char **apple) {
    size_t envc = 0, applec = 0;
    while (envp && envp[envc]) envc++;
    while (apple && apple[applec]) applec++;
    size_t words = 1 + (size_t)argc + 1 + envc + 1 + applec + 1;
    // On this thread's stack, below this frame, which is never returned to.
    uintptr_t *stack = __builtin_alloca(words * sizeof(uintptr_t) + 8);
    stack = (uintptr_t *)(((uintptr_t)stack + 7) & ~(uintptr_t)7);
    size_t n = 0;
    stack[n++] = (uintptr_t)argc;
    for (int i = 0; i < argc; i++) stack[n++] = (uintptr_t)argv[i];
    stack[n++] = 0;
    for (size_t i = 0; i < envc; i++) stack[n++] = (uintptr_t)envp[i];
    stack[n++] = 0;
    for (size_t i = 0; i < applec; i++) stack[n++] = (uintptr_t)apple[i];
    stack[n++] = 0;
    __asm__ volatile("mov sp, %0\n mov lr, #0\n bx %1" : : "r"(stack), "r"(start));
    __builtin_unreachable();
}
#elif defined(__i386__)
// Starts a program at crt1's `start` as the kernel does: esp at argc, then
// argv, the environment and the apple strings, each ended by a NULL.
__attribute__((noreturn))
static void run_start(void *start, int argc, char **argv, char **envp, char **apple) {
    size_t envc = 0, applec = 0;
    while (envp && envp[envc]) envc++;
    while (apple && apple[applec]) applec++;
    size_t words = 1 + (size_t)argc + 1 + envc + 1 + applec + 1;
    uintptr_t *stack = __builtin_alloca(words * sizeof(uintptr_t) + 16);
    stack = (uintptr_t *)(((uintptr_t)stack + 15) & ~(uintptr_t)15);
    size_t n = 0;
    stack[n++] = (uintptr_t)argc;
    for (int i = 0; i < argc; i++) stack[n++] = (uintptr_t)argv[i];
    stack[n++] = 0;
    for (size_t i = 0; i < envc; i++) stack[n++] = (uintptr_t)envp[i];
    stack[n++] = 0;
    for (size_t i = 0; i < applec; i++) stack[n++] = (uintptr_t)apple[i];
    stack[n++] = 0;
    __asm__ volatile("mov %0, %%esp\n xor %%ebp, %%ebp\n jmp *%1" : : "r"(stack), "r"(start));
    __builtin_unreachable();
}
#elif defined(__powerpc__)
// Starts a program at crt1's `start` as the kernel does: r1 at argc, then
// argv, the environment and the apple strings, each ended by a NULL, and lr
// zero, which ends a back trace.
__attribute__((noreturn))
static void run_start(void *start, int argc, char **argv, char **envp, char **apple) {
    size_t envc = 0, applec = 0;
    while (envp && envp[envc]) envc++;
    while (apple && apple[applec]) applec++;
    size_t words = 1 + (size_t)argc + 1 + envc + 1 + applec + 1;
    uintptr_t *stack = __builtin_alloca(words * sizeof(uintptr_t) + 16);
    stack = (uintptr_t *)(((uintptr_t)stack + 15) & ~(uintptr_t)15);
    size_t n = 0;
    stack[n++] = (uintptr_t)argc;
    for (int i = 0; i < argc; i++) stack[n++] = (uintptr_t)argv[i];
    stack[n++] = 0;
    for (size_t i = 0; i < envc; i++) stack[n++] = (uintptr_t)envp[i];
    stack[n++] = 0;
    for (size_t i = 0; i < applec; i++) stack[n++] = (uintptr_t)apple[i];
    stack[n++] = 0;
    __asm__ volatile("mr 1, %0\n li 0, 0\n mtlr 0\n mtctr %1\n bctr" : : "r"(stack), "r"(start) : "r0");
    __builtin_unreachable();
}
#elif defined(__x86_64__)
// Starts a program at crt1's `start` as the kernel does: rsp at argc, then
// argv, the environment and the apple strings, each ended by a NULL.
__attribute__((noreturn))
static void run_start(void *start, int argc, char **argv, char **envp, char **apple) {
    size_t envc = 0, applec = 0;
    while (envp && envp[envc]) envc++;
    while (apple && apple[applec]) applec++;
    size_t words = 1 + (size_t)argc + 1 + envc + 1 + applec + 1;
    uintptr_t *stack = __builtin_alloca(words * sizeof(uintptr_t) + 16);
    stack = (uintptr_t *)(((uintptr_t)stack + 15) & ~(uintptr_t)15);
    size_t n = 0;
    stack[n++] = (uintptr_t)argc;
    for (int i = 0; i < argc; i++) stack[n++] = (uintptr_t)argv[i];
    stack[n++] = 0;
    for (size_t i = 0; i < envc; i++) stack[n++] = (uintptr_t)envp[i];
    stack[n++] = 0;
    for (size_t i = 0; i < applec; i++) stack[n++] = (uintptr_t)apple[i];
    stack[n++] = 0;
    __asm__ volatile("mov %0, %%rsp\n xor %%ebp, %%ebp\n jmp *%1" : : "r"(stack), "r"(start));
    __builtin_unreachable();
}
#endif

// Libraries load one at a time. Their initializers may load others, on the
// same thread; other threads wait.
static pthread_mutex_t loading_lock = PTHREAD_RECURSIVE_MUTEX_INITIALIZER_NP;

/// Maps the Mach-O library at `path` and what it links that isn't loaded
/// yet, binds them and runs their initializers. NULL if it isn't one.
static perry_image *load_while_running(perry_loader *loader, const char *path, bool stood_in_for) {
    macho_file file;
    if (!macho_loadable(path) || !open_macho(path, &file))
        return NULL;
    close_macho(&file);
    perry_image *last = loader->images;
    while (last && last->next)
        last = last->next;
    perry_image *image = load_image(loader, path);
    if (image)
        image->stood_in_for = stood_in_for;
    // Bind what was mapped once all of it is, so symbols resolve across
    // the new images, as at startup.
    for (perry_image *img = last ? last->next : loader->images; img; img = img->next) {
        perry_apply_fixups(loader, img);
        perry_register_unwind_info(img);
        perry_setup_thread_locals(img);
        protect_image(img);
    }
    start_providers(loader, loader->main_image);
    perry_make_witness_tables(loader);
    notify_images_mapped(loader);
    static char *no_apple[] = { NULL };
    for (perry_image *img = last ? last->next : loader->images; img; img = img->next)
        run_image_initializers(loader, img, program_argc, program_argv, program_envp, no_apple);
    return image;
}

static void *lookup_shipped_symbol(const char *path, const char *name) {
    perry_loader *loader = startup_loader;
    if (!loader || !path || !name)
        return NULL;
    pthread_mutex_lock(&loading_lock);
    perry_image *image = find_loaded_as(loader, path, true);
    if (!image && file_exists(path)) {
        perry_trace(PERRY_TRACE_LOAD, "%s for its provider", path);
        image = load_while_running(loader, path, true);
    }
    perry_symbol sym = {0};
    bool found = image && perry_exports_lookup(loader, image, name, &sym, 0) && sym.found;
    pthread_mutex_unlock(&loading_lock);
    return found ? sym.address : NULL;
}

// A library the program opens while it runs.
static bool load_library(const char *path) {
    perry_loader *loader = startup_loader;
    if (!loader || !path)
        return false;
    pthread_mutex_lock(&loading_lock);
    // dlopen can use a run-path install name just like a linked dependency.
    if (strncmp(path, "@rpath/", 7) == 0) {
        char *resolved = loader->main_image ? expand_install_name(loader, loader->main_image, path) : NULL;
        bool loaded = resolved && resolved[0] == '/' && load_library(resolved);
        free(resolved);
        pthread_mutex_unlock(&loading_lock);
        return loaded;
    }
    // Native mode: Apple's library from the root, as for one linked.
    char *native = native_library_file(loader, path);
    char swift_path[PATH_MAX];
    bool swiftui = swiftui_install_name(path);
    if (native) {
        perry_trace(PERRY_TRACE_LOAD, "%s -> %s (native)", path, native);
        path = native;
    } else if (native_framework_file(loader, path, swift_path, sizeof(swift_path))) {
        path = swift_path;
    } else if (swiftui &&
               runtime_relative_file(loader, "SwiftUI.framework/SwiftUI",
                                     !loader->swift_runtime_split, swift_path, sizeof(swift_path))) {
        path = swift_path;
    } else if (loader->swift_runtime_split && swiftui) {
        pthread_mutex_unlock(&loading_lock);
        return false;
    } else if (!file_exists(path) && !perry_find_provider(loader, path) && (native = darwin_root_fallback(loader, path))) {
        // Not native, but the file is only in the root.
        perry_trace(PERRY_TRACE_LOAD, "%s -> %s (Darwin root)", path, native);
        path = native;
    }
    perry_image *image = find_loaded(loader, path);
    // A Linux provider stands in for a library by its name, as for those a
    // program links, even when the app ships its own: libsteam_api.dylib's
    // is libPerrysteam_api.so, over the Linux Steam client. dlsym then finds
    // the provider's symbols by the same name.
    // Only a library by its name: Mono's probe for "System.Core.dll.dylib"
    // beside an assembly, or in /usr/local's AOT cache, is not libSystem's.
    const char *base = strrchr(path, '/');
    base = base ? base + 1 : path;
    bool library_name = strncmp(path, "/System/", 8) == 0 ||
                        (strncmp(path, "/usr/", 5) == 0 && strncmp(path, "/usr/local/", 11) != 0) ||
                        strncmp(base, "lib", 3) == 0;
    bool own = strncmp(path, "/usr/", 5) != 0 && ships_its_own(path) && macho_loadable(path);
    if (!image && !native && library_name && !own && perry_find_provider(loader, path)) {
        perry_trace(PERRY_TRACE_LOAD, "%s -> provider %s", path, perry_find_provider(loader, path)->path);
        pthread_mutex_unlock(&loading_lock);
        return true;
    }
    if (!image)
        image = load_while_running(loader, path, false);
    pthread_mutex_unlock(&loading_lock);
    free(native);
    return image != NULL;
}

void perry_run_main(perry_loader *loader, perry_image *image, int argc, char **argv, char **envp, char **apple) {
    (void)loader;
#if !defined(__LP64__)
    if (!image->has_entry && image->unixthread)
        image->legacy_main = find_main(image);
#if defined(__arm__)
    if (!image->has_entry && !image->legacy_main && image->thread_pc) {
        void *start = perry_image_vmaddr(image, image->thread_pc & ~(uint64_t)1);
        perry_trace(PERRY_TRACE_INIT, "starting at LC_UNIXTHREAD's pc %p", start);
        run_start((void *)((uintptr_t)start | (image->thread_pc & 1)), argc, argv, envp, apple);
    }
#elif defined(__i386__) || defined(__powerpc__)
    if (!image->has_entry && !image->legacy_main && image->thread_pc) {
        void *start = perry_image_vmaddr(image, image->thread_pc);
        perry_trace(PERRY_TRACE_INIT, "starting at LC_UNIXTHREAD's pc %p", start);
        run_start(start, argc, argv, envp, apple);
    }
#endif
    if (!image->has_entry && !image->legacy_main)
        perry_fatal("%s: no LC_MAIN entry point and no _main", image->path);
#else
    if (!image->has_entry && image->unixthread)
        image->legacy_main = find_main(image);
#if defined(__x86_64__)
    if (!image->has_entry && !image->legacy_main && image->thread_pc) {
        void *start = perry_image_vmaddr(image, image->thread_pc);
        perry_trace(PERRY_TRACE_INIT, "starting at LC_UNIXTHREAD's pc %p", start);
        run_start(start, argc, argv, envp, apple);
    }
#endif
    if (!image->has_entry && !image->legacy_main)
        perry_fatal("%s: no LC_MAIN entry point and no _main", image->path);
#endif
    typedef int (*main_fn)(int, char **, char **, char **);
    main_fn entry = image->has_entry ? (main_fn)(void *)(image->base + image->entryoff)
                                     : (main_fn)image->legacy_main;
    perry_trace(PERRY_TRACE_INIT, "calling main at %p", (void *)entry);
#if defined(__LP64__)
    // argv, the environment and the apple strings in one block, each ended by
    // a NULL, as the kernel leaves them above argc. Go's runtime finds the
    // apple strings by walking on from argv's end and the environment's,
    // rather than by the pointers main gets.
    {
        size_t envc = 0, applec = 0;
        while (envp && envp[envc]) envc++;
        while (apple && apple[applec]) applec++;
        char **block = calloc((size_t)argc + 1 + envc + 1 + applec + 1, sizeof(char *));
        if (!block) perry_fatal("out of memory");
        size_t n = 0;
        char **block_argv = block;
        for (int i = 0; i < argc; i++) block[n++] = argv[i];
        block[n++] = NULL;
        char **block_envp = block + n;
        for (size_t i = 0; i < envc; i++) block[n++] = envp[i];
        block[n++] = NULL;
        char **block_apple = block + n;
        for (size_t i = 0; i < applec; i++) block[n++] = apple[i];
        block[n++] = NULL;
        argv = block_argv;
        envp = block_envp;
        apple = block_apple;
    }
#endif
    int status;
    PERRY_DARWIN_CALL(status = PERRY_DARWIN_FUNCTION(entry)(argc, argv, envp, apple));
    exit(status);
}
