// perry: runs arm64 iOS and macOS Mach-O binaries on arm64 Linux, and, built
// as a 32-bit program (perry32), armv7 iOS binaries on a kernel that runs
// 32-bit ARM programs.

#define _GNU_SOURCE
#include "bundle.h"
#include "gdb_mi.h"
#include "image.h"
#include "log.h"
#include "macho.h"
#include "perry_settings.h"

#include <errno.h>
#include <spawn.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/personality.h>
#include <sys/resource.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

extern char **environ;

#if defined(__x86_64__)
// Qt 6 reads the AVX-512F bit directly from Darwin's commpage during
// initialization. Publish only baseline x86_64 features, even on newer CPUs.
// Offsets and masks follow XNU's osfmk/i386/cpu_capabilities.h.
static void map_cpu_capabilities(void) {
    void *address = (void *)0x7fffffe00000ULL;
    unsigned char *page = mmap(address, 4096, PROT_READ | PROT_WRITE,
                               MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED_NOREPLACE, -1, 0);
    if (page != address) {
        // Older kernels may treat the address as a hint.
        if (page != MAP_FAILED)
            munmap(page, 4096);
        perry_warn("cannot map the x86_64 CPU capabilities commpage");
        return;
    }
    long count = sysconf(_SC_NPROCESSORS_ONLN);
    unsigned cpus = count < 1 ? 1 : count > 255 ? 255 : (unsigned)count;
    uint32_t flags = 0x227u | (cpus << 16); // MMX, SSE, SSE2, 64-byte lines, 64-bit
    if (cpus == 1)
        flags |= 0x8000u;
    *(uint64_t *)(page + 0x10) = flags;
    *(uint32_t *)(page + 0x20) = flags;
    *(uint16_t *)(page + 0x26) = 64;
    page[0x34] = page[0x36] = cpus;
    if (mprotect(page, 4096, PROT_READ) != 0)
        perry_fatal("cannot protect the x86_64 commpage: %s", strerror(errno));
}
#endif

// Makes a directory and its parents, as mkdir -p does.
static void make_directories(const char *path) {
    char partial[PATH_MAX];
    snprintf(partial, sizeof(partial), "%s", path);
    for (char *slash = partial + 1; *slash; slash++) {
        if (*slash != '/')
            continue;
        *slash = 0;
        mkdir(partial, 0755);
        *slash = '/';
    }
    if (mkdir(partial, 0755) != 0 && errno != EEXIST)
        perry_fatal("cannot make %s", path);
}

// A directory of the container kept elsewhere, as a port keeps its saves
// beside it: `name` in the container links to `variable`'s directory, made
// if missing. An empty directory already there is replaced; one with files
// in it is left, and the setting ignored, so nothing is lost.
static void redirect(const char *container, const char *name, const char *variable) {
    const char *target = getenv(variable);
    if (!target || !*target)
        return;
    make_directories(target);
    char link[PATH_MAX];
    snprintf(link, sizeof(link), "%s/%s", container, name);
    char parent[PATH_MAX];
    snprintf(parent, sizeof(parent), "%s", link);
    char *slash = strrchr(parent, '/');
    if (slash) {
        *slash = 0;
        make_directories(parent);
    }
    struct stat status;
    if (lstat(link, &status) == 0) {
        if (S_ISLNK(status.st_mode)) {
            unlink(link);
        } else if (!S_ISDIR(status.st_mode) || rmdir(link) != 0) {
            fprintf(stderr, "perry: %s has files in it, so %s is not used\n", link, variable);
            return;
        }
    }
    if (symlink(target, link) != 0)
        fprintf(stderr, "perry: cannot link %s to %s: %s\n", link, target, strerror(errno));
}

// An app's container, as iOS gives each app: its home directory, with
// Documents, Library (Application Support, Caches, Preferences) and tmp,
// which HOME and TMPDIR name while it runs. Application Support is there
// from the start, as it is in a Mac's home, where apps make their own
// folder in it without making it first. PERRY_DOCUMENTS, PERRY_LIBRARY, PERRY_CACHES,
// PERRY_PREFERENCES and PERRY_TMP put those directories elsewhere.
static void container_path(const perry_bundle *bundle, char *path, size_t size) {
    perry_bundle_container_path(bundle, path, size);
}

static void enter_container(const perry_bundle *bundle) {
    char path[PATH_MAX];
    container_path(bundle, path, sizeof(path));
    const char *container = path;
    make_directories(container);
    redirect(container, "Documents", "PERRY_DOCUMENTS");
    redirect(container, "Library", "PERRY_LIBRARY");
    redirect(container, "Library/Caches", "PERRY_CACHES");
    redirect(container, "Library/Preferences", "PERRY_PREFERENCES");
    redirect(container, "tmp", "PERRY_TMP");
    const char *directories[] = { "Documents", "Library/Application Support", "Library/Caches", "Library/Logs",
                                  "Library/Preferences", "tmp" };
    for (size_t index = 0; index < sizeof(directories) / sizeof(directories[0]); index++) {
        char directory[PATH_MAX];
        snprintf(directory, sizeof(directory), "%s/%s", container, directories[index]);
        make_directories(directory);
    }
    // Before iOS 8 an app's bundle was in its home directory, beside
    // Documents, and apps of that time look for it there (some by listing
    // the directory for a name ending in .app): a link to the bundle, for
    // apps that run on those versions.
    const char *minimum = perry_plist_get_string(bundle->info, "MinimumOSVersion");
    const char *name = strrchr(bundle->path, '/');
    if (minimum && atoi(minimum) < 8 && name && name[1]) {
        char link[PATH_MAX];
        snprintf(link, sizeof(link), "%s%s", container, name);
        struct stat status;
        if (lstat(link, &status) == 0 && S_ISLNK(status.st_mode))
            unlink(link);
        if (lstat(link, &status) != 0 && symlink(bundle->path, link) != 0)
            fprintf(stderr, "perry: cannot link %s to %s: %s\n", link, bundle->path, strerror(errno));
    }
    char tmp[PATH_MAX];
    snprintf(tmp, sizeof(tmp), "%s/tmp/", container);
    setenv("HOME", container, 1);
    setenv("TMPDIR", tmp, 1);
}

// macOS 10.14.4 introduced the system Swift runtime. Apps targeting
// earlier systems can carry the back-deployed Swift 5 runtime from the
// 10.14 SDK, which aborts at startup on 10.14.4 or later. Only choose
// the older OS when that copy actually loaded from the app bundle.
static void select_swift_os_version(const perry_loader *loader, const perry_image *main_image) {
    const uint32_t mojave = (10u << 16) | (14u << 8);
    if (!loader->bundle_path || main_image->platform != PLATFORM_MACOS ||
        main_image->minos >= mojave + 4 || getenv("PERRY_OS_VERSION"))
        return;
    size_t length = strlen(loader->bundle_path);
    for (const perry_image *lib = loader->images; lib; lib = lib->next) {
        if (lib->sdk == mojave && lib->install_name &&
            !strcmp(lib->install_name, "@rpath/libswiftCore.dylib") &&
            perry_image_section(lib, "__TEXT", "__swift5_types") &&
            !strncmp(lib->path, loader->bundle_path, length) && lib->path[length] == '/') {
            perry_trace(PERRY_TRACE_LOAD, "using macOS 10.14.3 for bundled %s", lib->path);
            setenv("PERRY_OS_VERSION", "10.14.3", 0);
            return;
        }
    }
}

// iOS starts an app with / as its working directory, and apps count on it:
// some open their files by paths with no leading slash. So that the paths a
// user gave in settings still name what they did where perry was run, they
// are made absolute before that.
static char *absolute_paths(const char *directory, const char *value) {
    char *result = NULL;
    size_t size = 0;
    FILE *out = open_memstream(&result, &size);
    if (!out)
        perry_fatal("out of memory");
    for (const char *entry = value;;) {
        size_t length = strcspn(entry, ":");
        // A library's name with no directory is searched for, not a path.
        bool searched = !memchr(entry, '/', length) && memmem(entry, length, ".so", 3);
        if (length && entry[0] != '/' && !searched)
            fprintf(out, "%s/", directory);
        fwrite(entry, 1, length, out);
        if (!entry[length])
            break;
        fputc(':', out);
        entry += length + 1;
    }
    if (fclose(out) != 0)
        perry_fatal("out of memory");
    return result;
}

static void make_settings_absolute(void) {
    char directory[PATH_MAX];
    if (!getcwd(directory, sizeof(directory)))
        return;
    for (int i = 0; i < PERRY_SETTING_COUNT; i++) {
        const perry_setting *setting = &perry_settings[i];
        if (setting->kind != perry_setting_path && strcmp(setting->name, "PERRY_LIBRARY_PATH") != 0)
            continue;
        const char *value = getenv(setting->name);
        if (!value || !*value)
            continue;
        char *absolute = absolute_paths(directory, value);
        setenv(setting->name, absolute, 1);
        free(absolute);
    }
}

// An app that ships Metal libraries has their shaders converted for this
// GPU before it starts, by perry-shader-prepare, which shows a window and
// does nothing when it has been done, there is no display, or there is no
// GPU. The app starts whatever becomes of it. PERRY_METAL_PREPARE=0 turns
// it off.
static void prepare_shaders(const perry_bundle *bundle) {
    const char *setting = getenv("PERRY_METAL_PREPARE");
    if (setting && strcmp(setting, "0") == 0)
        return;
    char tool[PATH_MAX];
    const char *named = getenv("PERRY_SHADER_PREPARE");
    if (named && *named) {
        snprintf(tool, sizeof(tool), "%s", named);
    } else {
        ssize_t length = readlink("/proc/self/exe", tool, sizeof(tool) - 32);
        if (length <= 0)
            return;
        tool[length] = 0;
        char *slash = strrchr(tool, '/');
        if (!slash)
            return;
        snprintf(slash + 1, sizeof(tool) - (size_t)(slash + 1 - tool), "perry-shader-prepare");
    }
    if (access(tool, X_OK) != 0)
        return;
    char *arguments[6];
    int count = 0;
    arguments[count++] = tool;
    if (setting && strcmp(setting, "force") == 0)
        arguments[count++] = "--force";
    arguments[count++] = "--launch";
    if (setting && strcmp(setting, "headless") == 0)
        arguments[count++] = "--headless";
    arguments[count++] = bundle->path;
    arguments[count] = NULL;
    pid_t child;
    if (posix_spawn(&child, tool, NULL, NULL, arguments, environ) != 0)
        return;
    int status;
    while (waitpid(child, &status, 0) < 0 && errno == EINTR)
        ;
}

// Every setting in perry_settings.def, a group at a time in the table's
// order.
static void list_settings(FILE *out) {
    const char *group = NULL;
    for (int i = 0; i < PERRY_SETTING_COUNT; i++) {
        const perry_setting *setting = &perry_settings[i];
        if (!group || strcmp(group, setting->group) != 0) {
            group = setting->group;
            fprintf(out, "%s%s:\n", i ? "\n" : "", group);
        }
        fprintf(out, "  %-32s %s\n", setting->name, setting->summary);
    }
}

static void usage(FILE *out) {
    fputs("usage: perry [options] <executable | App.app> [arguments...]\n"
          "\n"
          "options:\n"
          "  --report    load and bind without running; print imports, missing\n"
          "              symbols and Objective-C references\n"
          "  --report=json  the same, as a JSON object\n"
          "  --strict    fail when a non-weak import cannot be resolved\n"
          "  --settings  list every PERRY_* environment variable, by group\n"
          "  -h, --help  show this help\n"
          "\n"
          "environment:\n"
          "  PERRY_TRACE         comma-separated: load, bind, init, all\n"
          "  PERRY_PROFILE       a path: sample the main thread's stacks there\n"
          "                      (PERRY_PROFILE_HZ a second of its CPU time, 250 by\n"
          "                      default; Scripts/perry-profile.py reports them)\n"
          "  PERRY_CRASH_REPORT  1: on a fatal signal, print registers and frames\n"
          "                      (with PERRY_KEEP_CRASH_HANDLERS=1, so an app's crash\n"
          "                      reporter doesn't take the signal first)\n"
          "  PERRY_UNIMPLEMENTED continue: an unresolved function reports itself\n"
          "                      once and returns 0 instead of aborting\n"
          "  PERRY_OBJC_UNRECOGNIZED continue: likewise for unrecognized selectors\n"
          "  PERRY_SWIFT_THROW_TRACE 1: print each Swift error thrown, its task's name\n"
          "                      and the frames that threw it\n"
          "  PERRY_URL_TRACE     1: print each URL task as it completes, and who\n"
          "                      cancels one\n"
          "  PERRY_BUNDLE_TRACE  1: print info dictionary lookups and missing resources\n"
          "  PERRY_LIBRARY_PATH  colon-separated directories with provider libraries\n"
          "  PERRY_CONTAINER     an app's home directory; ~/.perry/Containers/<bundle id>\n"
          "                      unless set\n"
          "  PERRY_DOCUMENTS, PERRY_LIBRARY, PERRY_CACHES, PERRY_PREFERENCES, PERRY_TMP\n"
          "                      directories to keep the container's Documents,\n"
          "                      Library, Library/Caches, Library/Preferences and tmp\n"
          "                      in instead, as a port keeps saves beside it\n",
          out);
}

#if defined(__LP64__)
// Darwin's runtimes keep pointers in 47 bits: libobjc's class_rw/ro data
// pointers, which Swift's runtime masks with 0x7ffffffffff8, for one. Its
// heap is there, but arm64 Linux maps memory from the top of its 48-bit
// address space down, and puts the brk heap above 2^47 too. The legacy
// layout maps from a quarter of the address space (2^46) up instead: the
// kernel takes it with ADDR_COMPAT_LAYOUT, which container seccomp profiles
// often refuse, or an unlimited stack, and both only for a new program, so
// perry runs itself again. The brk heap then gets a page placed above it,
// so that glibc's malloc grows its main arena by mapping memory instead.
static bool maps_low(void) {
    void *probe = mmap(NULL, 4096, PROT_NONE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (probe == MAP_FAILED)
        return false;
    munmap(probe, 4096);
    return (uintptr_t)probe < (1ull << 47);
}

static void use_low_addresses(char **argv) {
    const uint64_t limit = 1ull << 47;
    bool low = maps_low();
    if (!low && !getenv("PERRY_REEXECUTED")) {
        int persona = personality(0xffffffff);
        bool changed = persona != -1 && personality((unsigned long)persona | ADDR_COMPAT_LAYOUT) != -1;
        struct rlimit stack;
        if (!changed && getrlimit(RLIMIT_STACK, &stack) == 0 && stack.rlim_max == RLIM_INFINITY) {
            stack.rlim_cur = RLIM_INFINITY;
            changed = setrlimit(RLIMIT_STACK, &stack) == 0;
        }
        if (changed) {
            // By its own path, so that it keeps its name.
            char self[PATH_MAX];
            ssize_t length = readlink("/proc/self/exe", self, sizeof(self) - 1);
            if (length > 0) {
                self[length] = 0;
                setenv("PERRY_REEXECUTED", "1", 1);
                execv(self, argv);
            }
        }
    }
    unsetenv("PERRY_REEXECUTED");
    if (!low && !maps_low())
        perry_warn("memory is mapped above 2^47, where Darwin's runtimes cannot use it");

    uintptr_t page = (uintptr_t)sysconf(_SC_PAGESIZE);
    uintptr_t top = ((uintptr_t)sbrk(0) + page - 1) & ~(page - 1);
    if (top >= limit)
        mmap((void *)top, page, PROT_NONE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED_NOREPLACE, -1, 0);
}

#else
// A 32-bit process has no address space above 4 GB to avoid.
static void use_low_addresses(char **argv) { (void)argv; }
#endif

#if defined(__aarch64__) || defined(__x86_64__)
// A program with no code for this machine's 64-bit architecture but code for
// its 32-bit one (armv7 under arm64, i386 under x86_64) is run by perry32, the
// same loader built as a 32-bit program, which maps that Mach-O beside 32-bit
// providers: one process cannot hold both. It is found beside this program,
// or at PERRY32.
static void run_in_32_bit_loader(const char *executable, char **argv) {
    unsigned archs = perry_macho_architectures(executable);
#if defined(__aarch64__)
    if (!(archs & PERRY_ARCH_ARMV7) || (archs & PERRY_ARCH_ARM64))
        return;
    const char *architecture = "armv7";
#else
    if (!(archs & PERRY_ARCH_I386) || (archs & PERRY_ARCH_X86_64))
        return;
    const char *architecture = "i386";
#endif
    const char *named = getenv("PERRY32");
    char self[PATH_MAX], sibling[PATH_MAX + 16];
    const char *path = named;
    if (!path) {
        ssize_t length = readlink("/proc/self/exe", self, sizeof(self) - 1);
        if (length > 0) {
            self[length] = 0;
            char *slash = strrchr(self, '/');
            if (slash)
                *slash = 0;
            snprintf(sibling, sizeof(sibling), "%s/perry32", self);
            path = sibling;
        }
    }
    if (!path || access(path, X_OK) != 0)
        perry_fatal("%s is an %s program, which perry32 runs, and it was not found%s", executable, architecture,
                    path ? "" : " (set PERRY32)");
    execv(path, argv);
    perry_fatal("cannot run %s: %s", path, strerror(errno));
}
#endif

int main(int argc, char **argv) {
    use_low_addresses(argv);
    make_settings_absolute();
    perry_log_init();

    bool report = false, json = false, strict = false;
    int i = 1;
    for (; i < argc && argv[i][0] == '-'; i++) {
        if (strcmp(argv[i], "--report") == 0)
            report = true;
        else if (strcmp(argv[i], "--report=json") == 0)
            report = json = true;
        else if (strcmp(argv[i], "--strict") == 0)
            strict = true;
        else if (strcmp(argv[i], "--settings") == 0) {
            list_settings(stdout);
            return 0;
        } else if (strcmp(argv[i], "-h") == 0 || strcmp(argv[i], "--help") == 0) {
            usage(stdout);
            return 0;
        } else if (strcmp(argv[i], "--") == 0) {
            i++;
            break;
        } else {
            fprintf(stderr, "perry: unknown option %s\n", argv[i]);
            usage(stderr);
            return 2;
        }
    }
    if (i >= argc) {
        usage(stderr);
        return 2;
    }

    const char *target = argv[i];
    perry_bundle bundle;
    bool has_bundle = perry_bundle_open(target, &bundle);
    char resolved[PATH_MAX];
    const char *executable = has_bundle ? bundle.executable_path
                           : (realpath(target, resolved) ? resolved : target);
    // An executable of an app's Contents/MacOS, run by its path (as the
    // apps run their helpers), is the app's: its bundle is the one it is in.
    bool by_path = false;
    if (!has_bundle && executable == resolved) {
        const char *inside = strstr(resolved, ".app/Contents/MacOS/");
        if (inside) {
            char root[PATH_MAX];
            snprintf(root, sizeof(root), "%.*s", (int)(inside - resolved) + 4, resolved);
            char plist[PATH_MAX + 32];
            snprintf(plist, sizeof(plist), "%s/Contents/Info.plist", root);
            if (access(plist, R_OK) == 0)
                by_path = has_bundle = perry_bundle_open(root, &bundle);
            // The executable is the one run, whatever the bundle names, and
            // it has no container of its own: the app's is its parent's.
        }
    }

    if (perry_gdb_mi_wanted(executable))
        return perry_gdb_mi(argc - i, argv + i);

#if defined(__aarch64__) || defined(__x86_64__)
    run_in_32_bit_loader(executable, argv);
#endif

    perry_loader loader;
    perry_loader_init(&loader);
    loader.report = report;
    loader.strict = strict;
    loader.bundle_path = has_bundle ? bundle.path : NULL;
    // The container is the app's root too: a library at an absolute path
    // the host lacks is looked for in it.
    char root[PATH_MAX];
    if (has_bundle && bundle.identifier && !by_path) {
        container_path(&bundle, root, sizeof(root));
        loader.root = root;
    }

    perry_image *image = perry_load_executable(&loader, executable);

    if (report && json) {
        perry_print_report_json(&loader, has_bundle ? bundle.path : NULL, has_bundle ? bundle.identifier : NULL);
        return 0;
    }
    if (report) {
        if (has_bundle)
            printf("bundle\t%s\t%s\n", bundle.path, bundle.identifier ? bundle.identifier : "-");
        perry_print_report(&loader);
        return 0;
    }

#if defined(__x86_64__)
    map_cpu_capabilities();
#endif
    select_swift_os_version(&loader, image);
    if (has_bundle && bundle.identifier && !by_path)
        enter_container(&bundle);
    if (has_bundle && !by_path && (image->platform == PLATFORM_IOS || image->platform == PLATFORM_IOSSIMULATOR) &&
        chdir("/") != 0)
        perry_warn("cannot make / the working directory: %s", strerror(errno));
    if (has_bundle && !by_path && bundle.identifier)
        prepare_shaders(&bundle);

    // The program sees its own path as argv[0], as it would under dyld.
    int app_argc = argc - i;
    char *apple_exe = NULL;
    if (asprintf(&apple_exe, "executable_path=%s", executable) < 0)
        perry_fatal("out of memory");

    // argv, the environment and the apple strings in one block of
    // NULL-ended vectors, as the kernel lays them out on the stack. A Go
    // library's initializer finds the environment past argv's end.
    size_t env_count = 0;
    while (environ && environ[env_count])
        env_count++;
    char **app_argv = calloc((size_t)app_argc + 1 + env_count + 1 + 2, sizeof(char *));
    app_argv[0] = (char *)executable;
    // A command can use the link that launched it to locate its environment
    // (Python looks for pyvenv.cfg). Keep the resolved image for dyld.
    struct stat entry;
    if (!has_bundle && lstat(target, &entry) == 0 && S_ISLNK(entry.st_mode)) {
        if (target[0] == '/') {
            app_argv[0] = argv[i];
        } else {
            char directory[PATH_MAX];
            if (getcwd(directory, sizeof(directory)) &&
                asprintf(&app_argv[0], "%s/%s", directory, target) < 0)
                perry_fatal("out of memory");
        }
    }
    for (int k = 1; k < app_argc; k++)
        app_argv[k] = argv[i + k];
    char **app_envp = app_argv + app_argc + 1;
    for (size_t k = 0; k < env_count; k++)
        app_envp[k] = environ[k];
    char **apple = app_envp + env_count + 1;
    apple[0] = apple_exe;

    perry_install_crash_reporter(&loader);
    perry_install_profiler(&loader);
    perry_run_initializers(&loader, image, app_argc, app_argv, app_envp, apple);
    perry_run_main(&loader, image, app_argc, app_argv, app_envp, apple);
}
