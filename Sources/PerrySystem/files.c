// Files with Darwin's ABI over glibc's: open's flags, fcntl's commands and
// file locks, the *at functions' AT_FDCWD and flags, struct stat and
// struct dirent, which are laid out differently. open, openat and fcntl
// are variadic on Darwin; thunks.S hands them their arguments as a
// va_list.

#define _GNU_SOURCE
#include "PerrySystem.h"

#include <dirent.h>
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#if defined(__GLIBC__)
#include <fstab.h>
#include <glob.h>
#endif
#include <limits.h>
#include <linux/ioprio.h>
#include <linux/openat2.h>
#include <stdarg.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <time.h>
#include <sys/file.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/statfs.h>
#include "CHardwareVolumes.h"
#include <sys/statvfs.h>
#include <sys/syscall.h>
#include <sys/sysmacros.h>
#include <sys/time.h>
#include <unistd.h>

#ifdef __ANDROID__
// Bionic at API 28 declares none of these: the first two are the kernel's system calls, and Android has no
// POSIX shared memory objects, so those two fail as an unsupported system call does.
static int statx(int directory, const char *path, int flags, unsigned mask, struct statx *info) {
    return (int)syscall(__NR_statx, directory, path, flags, mask, info);
}
static int renameat2(int from_directory, const char *from, int to_directory, const char *to, unsigned flags) {
    return (int)syscall(__NR_renameat2, from_directory, from, to_directory, to, flags);
}
static int shm_open(const char *name, int flags, mode_t mode) {
    (void)name; (void)flags; (void)mode;
    errno = ENOSYS;
    return -1;
}
static int shm_unlink(const char *name) {
    (void)name;
    errno = ENOSYS;
    return -1;
}
#endif

// MARK: - Flags

enum {
    DARWIN_O_NONBLOCK = 0x4,
    DARWIN_O_APPEND = 0x8,
    DARWIN_O_SHLOCK = 0x10,
    DARWIN_O_EXLOCK = 0x20,
    DARWIN_O_ASYNC = 0x40,
    DARWIN_O_SYNC = 0x80,
    DARWIN_O_NOFOLLOW = 0x100,
    DARWIN_O_CREAT = 0x200,
    DARWIN_O_TRUNC = 0x400,
    DARWIN_O_EXCL = 0x800,
    DARWIN_O_NOCTTY = 0x20000,
    DARWIN_O_DIRECTORY = 0x100000,
    DARWIN_O_DSYNC = 0x400000,
    DARWIN_O_CLOEXEC = 0x1000000,

    DARWIN_AT_FDCWD = -2,
    DARWIN_AT_EACCESS = 0x10,
    DARWIN_AT_SYMLINK_NOFOLLOW = 0x20,
    DARWIN_AT_SYMLINK_FOLLOW = 0x40,
    DARWIN_AT_REMOVEDIR = 0x80,

    DARWIN_F_GETLK = 7,
    DARWIN_F_SETLK = 8,
    DARWIN_F_SETLKW = 9,
    DARWIN_F_PREALLOCATE = 42,
    DARWIN_F_RDAHEAD = 45,
    DARWIN_F_NOCACHE = 48,
    DARWIN_F_GETPATH = 50,
    DARWIN_F_FULLFSYNC = 51,
    DARWIN_F_DUPFD_CLOEXEC = 67,
    DARWIN_F_SETNOSIGPIPE = 73,
    DARWIN_F_GETNOSIGPIPE = 74,
    DARWIN_F_BARRIERFSYNC = 85,

    DARWIN_F_RDLCK = 1,
    DARWIN_F_UNLCK = 2,
    DARWIN_F_WRLCK = 3,
};

static const struct { int darwin, linux_value; } open_flags[] = {
    { DARWIN_O_NONBLOCK, O_NONBLOCK }, { DARWIN_O_APPEND, O_APPEND }, { DARWIN_O_ASYNC, O_ASYNC },
    { DARWIN_O_SYNC, O_SYNC }, { DARWIN_O_NOFOLLOW, O_NOFOLLOW }, { DARWIN_O_CREAT, O_CREAT },
    { DARWIN_O_TRUNC, O_TRUNC }, { DARWIN_O_EXCL, O_EXCL }, { DARWIN_O_NOCTTY, O_NOCTTY },
    { DARWIN_O_DIRECTORY, O_DIRECTORY }, { DARWIN_O_DSYNC, O_DSYNC }, { DARWIN_O_CLOEXEC, O_CLOEXEC },
};

#define COUNT(array) (sizeof(array) / sizeof((array)[0]))

static int open_flags_to_linux(int flags) {
    int out = flags & O_ACCMODE;
    for (size_t i = 0; i < COUNT(open_flags); i++)
        if (flags & open_flags[i].darwin)
            out |= open_flags[i].linux_value;
    return out;
}

static int open_flags_to_darwin(int flags) {
    int out = flags & O_ACCMODE;
    for (size_t i = 0; i < COUNT(open_flags); i++)
        // O_SYNC includes O_DSYNC on Linux; report it only when all of it is set.
        if ((flags & open_flags[i].linux_value) == open_flags[i].linux_value)
            out |= open_flags[i].darwin;
    if ((out & DARWIN_O_SYNC) && (out & DARWIN_O_DSYNC))
        out &= ~DARWIN_O_DSYNC;
    return out;
}

static int directory_to_linux(int fd) {
    return fd == DARWIN_AT_FDCWD ? AT_FDCWD : fd;
}

// For other files' wrappers: Darwin's open flags as Linux's.
int perry_open_flags_to_linux(int flags) { return open_flags_to_linux(flags); }

static int at_flags_to_linux(int flags) {
    int out = 0;
    if (flags & DARWIN_AT_EACCESS) out |= AT_EACCESS;
    if (flags & DARWIN_AT_SYMLINK_NOFOLLOW) out |= AT_SYMLINK_NOFOLLOW;
    if (flags & DARWIN_AT_SYMLINK_FOLLOW) out |= AT_SYMLINK_FOLLOW;
    if (flags & DARWIN_AT_REMOVEDIR) out |= AT_REMOVEDIR;
    return out;
}

// O_EXLOCK and O_SHLOCK take a flock() lock as the file opens.
static int lock_on_open(int fd, int flags) {
    if (fd < 0 || !(flags & (DARWIN_O_EXLOCK | DARWIN_O_SHLOCK)))
        return fd;
    int operation = (flags & DARWIN_O_EXLOCK) ? LOCK_EX : LOCK_SH;
    if (flags & DARWIN_O_NONBLOCK)
        operation |= LOCK_NB;
    if (flock(fd, operation) != 0) {
        int saved = errno;
        close(fd);
        errno = saved;
        return -1;
    }
    return fd;
}

// MARK: - Names in either case

// Darwin's file systems ignore the case of names, and apps count on it: an
// iOS game asks for "VOICE01.AFS" where its bundle has "voice01.afs".
// Linux's do not. A path that is not found is looked for again, each
// component that is missing matched to an entry of its directory whatever
// its case; only files that exist are found so, and files made keep the
// name they are given.

// Looking for a name in any case reads a whole directory. An app that probes
// for files that are not there (a game looks for each asset in several
// places) would read the same big directory again at every miss, so the
// names of the directories read last are kept, each until its directory
// changes.

#define NAME_CACHE_DIRECTORIES 32
// A directory changed this recently may change again within the time its
// modification time can tell: its names are read again, not kept.
#define NAME_CACHE_SETTLE_NS 50000000LL

typedef struct {
    char *path;                 // the directory, as it was asked for
    dev_t device;
    ino_t inode;
    struct timespec modified;   // its modification time as its names were read
    char **names;               // sorted by compare_names
    size_t count;
} cached_directory;

static pthread_mutex_t name_cache_lock = PTHREAD_MUTEX_INITIALIZER;
static cached_directory name_cache[NAME_CACHE_DIRECTORIES];
static size_t name_cache_next;

static int compare_names(const void *a, const void *b) {
    int order = strcasecmp(*(char *const *)a, *(char *const *)b);
    return order ? order : strcmp(*(char *const *)a, *(char *const *)b);
}

static void drop_cached_directory(cached_directory *entry) {
    for (size_t i = 0; i < entry->count; i++)
        free(entry->names[i]);
    free(entry->names);
    free(entry->path);
    memset(entry, 0, sizeof(*entry));
}

/// The names in `path`, sorted, or false when it can't be read.
static bool read_directory_names(const char *path, char ***names_out, size_t *count_out) {
    DIR *directory = opendir(path);
    if (!directory)
        return false;
    size_t capacity = 64, count = 0;
    char **names = malloc(capacity * sizeof(char *));
    struct dirent *entry;
    while (names && (entry = readdir(directory))) {
        if (count == capacity) {
            char **grown = realloc(names, capacity * 2 * sizeof(char *));
            if (!grown) {
                names = NULL;
                break;
            }
            names = grown;
            capacity *= 2;
        }
        char *copy = strdup(entry->d_name);
        if (!copy) {
            names = NULL;
            break;
        }
        names[count++] = copy;
    }
    closedir(directory);
    if (!names)
        return false;
    qsort(names, count, sizeof(char *), compare_names);
    *names_out = names;
    *count_out = count;
    return true;
}

/// The entry of directory `path` (the current one when empty) named `name`
/// in any case, copied to `found`; false when there is none.
static bool directory_entry_in_any_case(const char *path, const char *name, char *found) {
    const char *directory_path = *path ? path : ".";
    struct stat info;
    if (stat(directory_path, &info) != 0)
        return false;
    size_t length = strlen(name);
    pthread_mutex_lock(&name_cache_lock);
    cached_directory *cached = NULL;
    for (size_t i = 0; i < NAME_CACHE_DIRECTORIES; i++) {
        cached_directory *entry = &name_cache[i];
        if (!entry->path || strcmp(entry->path, directory_path) != 0)
            continue;
        if (entry->device == info.st_dev && entry->inode == info.st_ino &&
            entry->modified.tv_sec == info.st_mtim.tv_sec && entry->modified.tv_nsec == info.st_mtim.tv_nsec) {
            cached = entry;
        } else {
            drop_cached_directory(entry);
        }
        break;
    }
    char **names = NULL;
    size_t count = 0;
    bool owned = false;
    if (cached) {
        names = cached->names;
        count = cached->count;
    } else {
        if (!read_directory_names(directory_path, &names, &count)) {
            pthread_mutex_unlock(&name_cache_lock);
            return false;
        }
        struct timespec now;
        clock_gettime(CLOCK_REALTIME, &now);
        long long age = (long long)(now.tv_sec - info.st_mtim.tv_sec) * 1000000000LL + (now.tv_nsec - info.st_mtim.tv_nsec);
        char *path_copy = age > NAME_CACHE_SETTLE_NS ? strdup(directory_path) : NULL;
        if (path_copy) {
            cached_directory *slot = &name_cache[name_cache_next];
            name_cache_next = (name_cache_next + 1) % NAME_CACHE_DIRECTORIES;
            if (slot->path)
                drop_cached_directory(slot);
            *slot = (cached_directory){path_copy, info.st_dev, info.st_ino, info.st_mtim, names, count};
        } else {
            owned = true;
        }
    }
    bool matched = false;
    // The names equal in any case are adjacent: take the first of that
    // length, as a scan of the directory would take one.
    size_t low = 0, high = count;
    while (low < high) {
        size_t middle = low + (high - low) / 2;
        if (strcasecmp(names[middle], name) < 0)
            low = middle + 1;
        else
            high = middle;
    }
    for (size_t i = low; i < count && strcasecmp(names[i], name) == 0; i++) {
        if (strlen(names[i]) == length) {
            memcpy(found, names[i], length + 1);
            matched = true;
            break;
        }
    }
    if (owned) {
        for (size_t i = 0; i < count; i++)
            free(names[i]);
        free(names);
    }
    pthread_mutex_unlock(&name_cache_lock);
    return matched;
}

// macOS clients such as VSCodium normalize directory listings to NFC.
// Try canonical spellings only after the exact component was not found.
// Never use compatibility folding, which could change a filename to a path.
static char *(*normalize_utf8)(const char *, long, int);
static void (*release_utf8)(void *);
static pthread_once_t normalization_once = PTHREAD_ONCE_INIT;

static void load_normalization(void) {
    void *lib = dlopen("libglib-2.0.so.0", RTLD_LOCAL | RTLD_NOW);
    if (!lib) return;
    normalize_utf8 = dlsym(lib, "g_utf8_normalize");
    release_utf8 = dlsym(lib, "g_free");
}

static bool normalized_component(const char *name, char *path, char *end, size_t available) {
    const unsigned char *p = (const unsigned char *)name;
    while (*p && *p < 0x80) p++;
    if (!*p) return false;
    pthread_once(&normalization_once, load_normalization);
    if (!normalize_utf8 || !release_utf8) return false;
    for (int form = 0; form <= 1; form++) { // G_NORMALIZE_NFD, G_NORMALIZE_NFC
        char *other = normalize_utf8(name, -1, form);
        if (!other) return false;
        size_t length = strlen(other);
        bool match = false;
        if (length <= NAME_MAX && length < available && strcmp(name, other) != 0) {
            memcpy(end, other, length + 1);
            struct stat info;
            match = lstat(path, &info) == 0;
        }
        release_utf8(other);
        if (match) return true;
    }
    return false;
}

/// Resolve each missing component using canonical Unicode forms, then case variants.
/// For creation and rename only normalize existing parent directories.
/// Keep the final entry exact for replacement, O_EXCL and O_NOFOLLOW.
static bool resolve_path_spelling(const char *path, char *out, size_t size, bool creating) {
    if (!path || !*path || size < 2)
        return false;
    size_t length = 0;
    out[0] = 0;
    if (path[0] == '/') {
        out[0] = '/';
        out[1] = 0;
        length = 1;
    }
    bool normalized = false;
    const char *component = path;
    while (*component) {
        while (*component == '/')
            component++;
        if (!*component)
            break;
        size_t component_length = strcspn(component, "/");
        char name[NAME_MAX + 1];
        if (component_length > NAME_MAX)
            return false;
        memcpy(name, component, component_length);
        name[component_length] = 0;
        component += component_length;
        bool separator = length > 0 && out[length - 1] != '/';
        if (length + separator + component_length + 1 > size)
            return false;
        char *end = out + length;
        if (separator)
            *end++ = '/';
        memcpy(end, name, component_length + 1);
        if (creating && !*component)
            return normalized;
        struct stat info;
        if (strcmp(name, ".") == 0 || strcmp(name, "..") == 0 || lstat(out, &info) == 0) {
            length = (size_t)(end - out) + component_length;
            continue;
        }
        if (errno == ENOENT && normalized_component(name, out, end, size - (size_t)(end - out))) {
            normalized = true;
            length = (size_t)(end - out) + strlen(end);
            continue;
        }
        if (creating) return false;
        // Not there as asked: the directory's entry of that name, in any case.
        *end = 0;
        char entry_name[NAME_MAX + 1];
        if (!directory_entry_in_any_case(length ? out : "", name, entry_name))
            return false;
        memcpy(end, entry_name, component_length + 1);
        length = (size_t)(end - out) + component_length;
    }
    return !creating && strcmp(out, path) != 0;
}

// Darwin's files that describe the system, which a Linux host lacks.
// Programs read them directly: Swift Playgrounds reads SystemVersion.plist
// for the macOS version. Each is written once to the temporary directory,
// and a path that is not found there is answered with it. The version is
// PERRY_OS_VERSION's, else 26.0.
static bool darwin_system_file(const char *path, char *out, size_t size) {
    if (strcmp(path, "/System/Library/CoreServices/SystemVersion.plist") != 0 &&
        strcmp(path, "/System/Library/CoreServices/SystemVersionCompat.plist") != 0)
        return false;
    const char *directory = getenv("PERRY_TMP");
    snprintf(out, size, "%s/perry-SystemVersion-%u.plist", directory && *directory ? directory : "/tmp", (unsigned)getuid());
    if (access(out, R_OK) == 0)
        return true;
    const char *version = getenv("PERRY_OS_VERSION");
    if (!version || !*version)
        version = "26.0";
    char temporary[PATH_MAX];
    snprintf(temporary, sizeof(temporary), "%s.%d", out, (int)getpid());
    FILE *file = fopen(temporary, "w");
    if (!file)
        return false;
    fprintf(file,
            "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
            "<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n"
            "<plist version=\"1.0\">\n<dict>\n"
            "\t<key>ProductBuildVersion</key>\n\t<string>25A354</string>\n"
            "\t<key>ProductCopyright</key>\n\t<string>1983-2026 Apple Inc.</string>\n"
            "\t<key>ProductName</key>\n\t<string>macOS</string>\n"
            "\t<key>ProductUserVisibleVersion</key>\n\t<string>%s</string>\n"
            "\t<key>ProductVersion</key>\n\t<string>%s</string>\n"
            "\t<key>iOSSupportVersion</key>\n\t<string>%s</string>\n"
            "</dict>\n</plist>\n", version, version, version);
    fclose(file);
    return rename(temporary, out) == 0;
}

// An iOS app sees an iOS file system, not this Linux host's: paths that
// exist here but never in an iOS app's sandbox report as absent, as they do
// on a device. These are the Unix shells and package-manager and tweak
// locations that only a Linux box (or a jailbroken phone) has; an app that
// checks for them to tell whether it is on a tampered system (Microsoft
// Authenticator, banking apps) finds the same nothing an untouched iPhone
// gives. The app's own bundle, its container and the iOS system paths
// (/usr/lib, /System, /var, /private) are real and untouched. Set
// PERRY_EXPOSE_HOST=1 to turn this off (for debugging the host itself).
static const char *const host_only_paths[] = {
    // Unix shells and login tools, which an iOS sandbox has none of.
    "/bin/bash", "/bin/sh", "/bin/zsh", "/bin/csh", "/bin/tcsh", "/bin/dash",
    "/bin/ksh", "/bin/su", "/bin/login", "/bin/busybox",
    "/sbin/bash", "/usr/bin/bash", "/usr/bin/sh", "/usr/bin/zsh",
    // SSH and package managers.
    "/usr/bin/ssh", "/usr/bin/scp", "/usr/bin/sftp", "/usr/sbin/sshd",
    "/usr/bin/sshd", "/etc/ssh", "/etc/apt", "/var/lib/apt", "/var/cache/apt",
    "/var/lib/dpkg", "/private/var/lib/apt", "/private/var/cache/apt",
    // Jailbreak runtimes, package tools and their stores.
    "/Library/MobileSubstrate", "/Library/TweakInject", "/Library/Frameworks/CydiaSubstrate.framework",
    "/usr/lib/libjailbreak.dylib", "/usr/lib/libhooker.dylib", "/usr/lib/libsubstitute.dylib",
    "/usr/lib/libsubstrate.dylib", "/usr/lib/substrate", "/usr/lib/TweakInject",
    "/usr/libexec/cydia", "/usr/libexec/sftp-server", "/usr/libexec/ssh-keysign",
    "/usr/bin/cycript", "/usr/local/bin/cycript", "/usr/bin/frida-server", "/usr/sbin/frida-server",
    "/private/var/lib/cydia", "/private/var/stash", "/private/var/tmp/cydia.log",
    "/private/var/mobile/Library/Cydia", "/var/jb", "/jb",
    "/.installed_unc0ver", "/.bootstrapped_electra", "/.cydia_no_stash",
    "/Applications/Cydia.app", "/Applications/Sileo.app", "/Applications/Zebra.app",
    "/Applications/Installer.app", "/Applications/Unc0ver.app", "/Applications/Checkra1n.app",
    "/Applications/FakeCarrier.app", "/Applications/WinterBoard.app", "/Applications/SBSettings.app",
    "/Applications/MxTube.app", "/Applications/IntelliScreen.app", "/Applications/RockApp.app",
    "/Applications/blackra1n.app", "/Applications/Icy.app",
};

uint32_t darwin_dyld_get_active_platform(void) DARWIN_SYMBOL(dyld_get_active_platform);

/// Whether `path` is one of the host-only paths, or a file inside one: an
/// exact match, or the path continues after the entry with a '/'.
static bool perry_path_hidden(const char *path) {
    static int exposed = -1;
    if (exposed < 0) {
        const char *setting = getenv("PERRY_EXPOSE_HOST");
        exposed = setting && *setting && strcmp(setting, "0") != 0;
    }
    if (exposed || !path || path[0] != '/')
        return false;
    for (size_t i = 0; i < sizeof(host_only_paths) / sizeof(host_only_paths[0]); i++) {
        size_t length = strlen(host_only_paths[i]);
        if (strncmp(path, host_only_paths[i], length) != 0 || (path[length] && path[length] != '/'))
            continue;
        // Mac terminal applications check their shell before spawning it.
        // On merged-/usr systems realpath also visits the /usr/bin alias.
        if (darwin_dyld_get_active_platform() == 1 && // PLATFORM_MACOS
            (!strcmp(path, "/bin/bash") || !strcmp(path, "/usr/bin/bash") ||
             !strcmp(path, "/bin/sh") || !strcmp(path, "/usr/bin/sh") ||
             !strcmp(path, "/bin/zsh") || !strcmp(path, "/usr/bin/zsh")))
            return false;
        return true;
    }
    return false;
}

// MARK: - Discs and USB disks

// Optical discs and disc images mounted on this machine are volumes of
// their own, as a Mac shows them: at /Volumes/<name>, from a partition of
// /dev/disk2 and on (/dev/disk2s1), which getmntinfo lists after the volume
// at / and IOKit names under its IOCDMedia (Sources/PerryIOKit/Discs.swift
// finds the same discs in the same order). A disc is a file system mounted from an optical drive (/dev/sr0),
// or from a loop device with a disc's file system (ISO 9660, UDF, HFS,
// HFS+), which is how a desktop mounts a disc image; PERRY_DISCS names
// others, as paths or Name=path pairs, colon-separated.
//
// The mounted volumes of USB disks (an iPod used as a disk among them)
// follow the discs, from swift-hardware's list, which PerryIOKit reads too
// (Sources/PerryIOKit/Volumes.swift). One is mounted at the directory it is
// mounted at here, so that every file call reaches it, writing included.
// Its BSD name comes from the kernel's, so it stays the same whatever else
// comes and goes: /dev/disk13s1 is the first partition of sdd.
enum { PERRY_MAX_DISCS = 8, PERRY_MAX_VOLUMES = 16, PERRY_USB_DISK_UNIT = 10 };

struct perry_disc {
    char name[256];
    /// Where its files are on this machine.
    char mount[PATH_MAX];
    /// The path the program sees it mounted at.
    char mounted_on[PATH_MAX];
    /// The BSD name, "disk2s1", and the file system's name on Darwin.
    char device[32];
    char type[16];
    bool read_only;
};

/// A mountinfo field, with its octal escapes (\040 for a space) undone.
static void mountinfo_field(const char *field, size_t length, char *out, size_t size) {
    size_t written = 0;
    for (size_t i = 0; i < length && written + 1 < size; i++) {
        if (field[i] == '\\' && i + 3 < length && field[i + 1] >= '0' && field[i + 1] <= '3' &&
            field[i + 2] >= '0' && field[i + 2] <= '7' && field[i + 3] >= '0' && field[i + 3] <= '7') {
            out[written++] = (char)(((field[i + 1] - '0') << 6) | ((field[i + 2] - '0') << 3) | (field[i + 3] - '0'));
            i += 3;
        } else {
            out[written++] = field[i];
        }
    }
    out[written] = '\0';
}

static const char *last_component(const char *path) {
    const char *end = path + strlen(path);
    while (end > path && end[-1] == '/') end--;
    const char *start = end;
    while (start > path && start[-1] != '/') start--;
    return start;
}

static int add_disc(struct perry_disc *discs, int count, const char *name, size_t name_length, const char *mount) {
    if (count >= PERRY_MAX_DISCS || !*mount) return count;
    for (int i = 0; i < count; i++)
        if (strcmp(discs[i].mount, mount) == 0) return count;
    while (name_length > 0 && name[name_length - 1] == '/') name_length--;
    if (name_length == 0 || name_length >= sizeof(discs[count].name)) return count;
    memcpy(discs[count].name, name, name_length);
    discs[count].name[name_length] = '\0';
    snprintf(discs[count].mount, sizeof(discs[count].mount), "%s", mount);
    snprintf(discs[count].mounted_on, sizeof(discs[count].mounted_on), "/Volumes/%s", discs[count].name);
    snprintf(discs[count].device, sizeof(discs[count].device), "disk%ds1", count + 2);
    strcpy(discs[count].type, "cd9660");
    discs[count].read_only = true;
    return count + 1;
}

/// The mounted volumes of USB disks, after the `count` discs.
static int add_usb_volumes(struct perry_disc *discs, int count) {
    struct hwvol_volume *volumes = calloc(PERRY_MAX_VOLUMES, sizeof(*volumes));
    if (!volumes) return count;
    size_t found = hwvol_list(NULL, volumes, PERRY_MAX_VOLUMES);
    for (size_t i = 0; i < found && i < PERRY_MAX_VOLUMES && count < PERRY_MAX_VOLUMES; i++) {
        const struct hwvol_volume *volume = &volumes[i];
        const char *mount = volume->mount_point;
        // A disc image is listed already.
        bool listed = !*mount;
        for (int j = 0; j < count && !listed; j++) listed = strcmp(discs[j].mount, mount) == 0;
        if (listed) continue;
        struct perry_disc *disc = &discs[count++];
        const char *name = last_component(mount);
        snprintf(disc->name, sizeof(disc->name), "%.255s", name);
        snprintf(disc->mount, sizeof(disc->mount), "%s", mount);
        snprintf(disc->mounted_on, sizeof(disc->mounted_on), "%s", mount);
        unsigned unit = PERRY_USB_DISK_UNIT + volume->disk_index;
        if (volume->partition)
            snprintf(disc->device, sizeof(disc->device), "disk%us%u", unit, volume->partition);
        else
            snprintf(disc->device, sizeof(disc->device), "disk%u", unit);
        const char *type = volume->file_system;
        snprintf(disc->type, sizeof(disc->type), "%s",
                 strcmp(type, "vfat") == 0 ? "msdos" : strcmp(type, "hfsplus") == 0 ? "hfs" : type);
        disc->read_only = volume->read_only;
    }
    free(volumes);
    return count;
}

/// PERRY_DISC_TRACE says what a program asks about discs and volumes.
static bool disc_tracing(void) {
    static int enabled = -1;
    if (enabled < 0) enabled = getenv("PERRY_DISC_TRACE") != NULL;
    return enabled;
}

#define DISC_TRACE(...) do { if (disc_tracing()) { fprintf(stderr, "perry: discs: " __VA_ARGS__); fputc('\n', stderr); } } while (0)

/// The discs mounted now, at most PERRY_MAX_DISCS.
static int optical_discs(struct perry_disc *discs) {
    int count = 0;
    const char *setting = getenv("PERRY_DISCS");
    while (setting && *setting) {
        const char *end = strchrnul(setting, ':');
        char item[PATH_MAX];
        size_t length = (size_t)(end - setting);
        if (length > 0 && length < sizeof(item)) {
            memcpy(item, setting, length);
            item[length] = '\0';
            char *equals = strchr(item, '=');
            if (equals && !memchr(item, '/', (size_t)(equals - item))) {
                count = add_disc(discs, count, item, (size_t)(equals - item), equals + 1);
            } else {
                const char *name = last_component(item);
                count = add_disc(discs, count, name, strlen(name), item);
            }
        }
        setting = *end ? end + 1 : end;
    }
    // "id parent major:minor root mount options [tags] - type source super".
    FILE *file = fopen("/proc/self/mountinfo", "r");
    if (!file) return count;
    char line[4096];
    while (fgets(line, sizeof(line), file)) {
        char *rest = strstr(line, " - ");
        if (!rest) continue;
        *rest = '\0';
        char type[64] = "", source[256] = "";
        if (sscanf(rest + 3, "%63s %255s", type, source) != 2) continue;
        bool optical = strncmp(source, "/dev/sr", 7) == 0;
        bool image = strncmp(source, "/dev/loop", 9) == 0 &&
                     (strcmp(type, "iso9660") == 0 || strcmp(type, "udf") == 0 || strcmp(type, "hfs") == 0 ||
                      strcmp(type, "hfsplus") == 0);
        if (!optical && !image) continue;
        // The mount point is the fifth field.
        const char *field = line;
        for (int skipped = 0; skipped < 4 && field; skipped++) {
            field = strchr(field, ' ');
            if (field) field++;
        }
        if (!field) continue;
        char mount[PATH_MAX];
        mountinfo_field(field, strcspn(field, " "), mount, sizeof(mount));
        const char *name = last_component(mount);
        count = add_disc(discs, count, name, strlen(name), mount);
    }
    fclose(file);
    return count;
}

/// The discs and USB volumes mounted now, at most PERRY_MAX_VOLUMES.
static int perry_discs(struct perry_disc *discs) {
    return add_usb_volumes(discs, optical_discs(discs));
}

/// For Perry's other providers (CoreServices' and Carbon's File Managers),
/// which find it in this library by name: how many discs and USB volumes are
/// mounted, and the name and mount point of the one at `index`, from 0, if
/// there is one.
int perry_disc_volume(int index, char *name, size_t name_size, char *mount, size_t mount_size)
    __attribute__((visibility("default"), used));
int perry_disc_volume(int index, char *name, size_t name_size, char *mount, size_t mount_size) {
    struct perry_disc discs[PERRY_MAX_VOLUMES];
    int count = perry_discs(discs);
    if (index >= 0 && index < count) {
        if (name && name_size) snprintf(name, name_size, "%s", discs[index].name);
        if (mount && mount_size) snprintf(mount, mount_size, "%s", discs[index].mount);
    }
    return count;
}

/// The BSD name of the volume at `index`, "disk2s1", and whether it is
/// locked: 1 if it is read-only, 0 if it can be written, -1 if there is none.
int perry_volume_device(int index, char *device, size_t device_size)
    __attribute__((visibility("default"), used));
int perry_volume_device(int index, char *device, size_t device_size) {
    struct perry_disc discs[PERRY_MAX_VOLUMES];
    int count = perry_discs(discs);
    if (index < 0 || index >= count) return -1;
    if (device && device_size) snprintf(device, device_size, "%s", discs[index].device);
    return discs[index].read_only;
}

/// Where a path under /Volumes/<a disc's name> is on this machine.
static bool disc_path(const char *path, char *out, size_t size) {
    if (!path || strncmp(path, "/Volumes/", 9) != 0) return false;
    struct perry_disc discs[PERRY_MAX_VOLUMES];
    int count = perry_discs(discs);
    for (int i = 0; i < count; i++) {
        size_t length = strlen(discs[i].name);
        const char *rest = path + 9 + length;
        if (strncmp(path + 9, discs[i].name, length) != 0 || (*rest != '\0' && *rest != '/')) continue;
        bool fits = (size_t)snprintf(out, size, "%s%s", discs[i].mount, rest) < size;
        DISC_TRACE("%s is %s", path, fits ? out : "too long");
        return fits;
    }
    DISC_TRACE("%s is on no disc", path);
    return false;
}

/// The file at an absolute path in PERRY_DARWIN_ROOT, a Mac OS X install,
/// in any case, as HFS+ finds it: Apple's own programs open their system's
/// files by absolute paths a Linux host lacks.
static bool darwin_root_file(const char *path, char *out, size_t size) {
    static const char *root;
    static bool read;
    if (!read) {
        const char *setting = getenv("PERRY_DARWIN_ROOT");
        root = setting && *setting ? setting : NULL;
        read = true;
    }
    if (!root || path[0] != '/')
        return false;
    char rooted[PATH_MAX];
    if (snprintf(rooted, sizeof(rooted), "%s%s", root, path) >= (int)sizeof(rooted))
        return false;
    struct stat info;
    if (lstat(rooted, &info) == 0) {
        snprintf(out, size, "%s", rooted);
        return true;
    }
    return resolve_path_spelling(rooted, out, size, false);
}

// Some renderers read the system faces directly instead of using Core Text.
// Only substitute for missing files on reads, after checking the Darwin root.
static bool system_font(const char *path, char *out, size_t size) {
    bool mono = strcmp(path, "/System/Library/Fonts/SFNSMono.ttf") == 0;
    if (!mono && strcmp(path, "/System/Library/Fonts/SFNS.ttf") != 0 &&
        strcmp(path, "/System/Library/Fonts/HelveticaNeue.dfont") != 0)
        return false;
    const char *fonts[] = {
        mono ? "dejavu/DejaVuSansMono.ttf" : "dejavu/DejaVuSans.ttf",
        mono ? "liberation2/LiberationMono-Regular.ttf" : "liberation2/LiberationSans-Regular.ttf",
        mono ? "liberation/LiberationMono-Regular.ttf" : "liberation/LiberationSans-Regular.ttf",
    };
    for (size_t i = 0; i < COUNT(fonts); i++) {
        if (snprintf(out, size, "/usr/share/fonts/truetype/%s", fonts[i]) < (int)size && access(out, R_OK) == 0)
            return true;
    }
    return false;
}

/// Whether a failed lookup of `path` is worth trying again: it was not
/// found, and another name for it is, in the Darwin root, in another case,
/// a system file made here, a disc's or a read-only font substitute. errno is kept.
static bool alternate_path(const char *path, char *out, size_t size, bool read_only) {
    if (errno != ENOENT)
        return false;
    bool found = disc_path(path, out, size) || darwin_root_file(path, out, size) ||
                 darwin_system_file(path, out, size) || resolve_path_spelling(path, out, size, false) ||
                 (read_only && system_font(path, out, size));
    errno = ENOENT;
    return found;
}

// MARK: - ndbm

// Darwin and Berkeley DB 1.85 both append ".db" and use the original
// hash file format. Newer Berkeley DB releases can't read these books.
// libdb1-compat's datum has an int length, Darwin's has a size_t.
struct host_datum { char *data; int size; };
struct darwin_datum { void *data; size_t size; };

static struct {
    void *(*open)(const char *, int, int);
    void (*close)(void *);
    struct host_datum (*fetch)(void *, struct host_datum);
    struct host_datum (*firstkey)(void *);
    struct host_datum (*nextkey)(void *);
    int (*store)(void *, struct host_datum, struct host_datum, int);
    int (*delete_key)(void *, struct host_datum);
    int (*error)(void *);
    int (*clearerr)(void *);
    int (*dirfno)(void *);
} ndbm;

static void load_ndbm(void) {
    void *lib = dlopen("libdb1.so.2", RTLD_LOCAL | RTLD_NOW);
    if (!lib) return;
    ndbm.close = dlsym(lib, "dbm_close");
    ndbm.fetch = dlsym(lib, "dbm_fetch");
    ndbm.firstkey = dlsym(lib, "dbm_firstkey");
    ndbm.nextkey = dlsym(lib, "dbm_nextkey");
    ndbm.store = dlsym(lib, "dbm_store");
    ndbm.delete_key = dlsym(lib, "dbm_delete");
    ndbm.error = dlsym(lib, "dbm_error");
    ndbm.clearerr = dlsym(lib, "dbm_clearerr");
    ndbm.dirfno = dlsym(lib, "dbm_dirfno");
    if (ndbm.close && ndbm.fetch && ndbm.firstkey && ndbm.nextkey && ndbm.store &&
        ndbm.delete_key && ndbm.error && ndbm.clearerr && ndbm.dirfno)
        ndbm.open = dlsym(lib, "dbm_open");
}

void *darwin_dbm_open(const char *name, int flags, uint16_t mode) DARWIN_SYMBOL(dbm_open);
void *darwin_dbm_open(const char *name, int flags, uint16_t mode) {
    if (!name) { errno = EFAULT; return NULL; }
    char path[PATH_MAX];
    if (snprintf(path, sizeof(path), "%s.db", name) >= (int)sizeof(path)) {
        errno = ENAMETOOLONG;
        return NULL;
    }
    if (perry_path_hidden(path)) { errno = ENOENT; return NULL; }
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    pthread_once(&once, load_ndbm);
    if (!ndbm.open) { errno = ENOSYS; return NULL; }
    return ndbm.open(name, open_flags_to_linux(flags), mode);
}

void darwin_dbm_close(void *db) DARWIN_SYMBOL(dbm_close);
void darwin_dbm_close(void *db) { ndbm.close(db); }

static struct darwin_datum darwin_record(struct host_datum record) {
    if (!record.data || record.size < 0) return (struct darwin_datum){0};
    return (struct darwin_datum){record.data, (size_t)record.size};
}

struct darwin_datum darwin_dbm_fetch(void *db, struct darwin_datum key) DARWIN_SYMBOL(dbm_fetch);
struct darwin_datum darwin_dbm_fetch(void *db, struct darwin_datum key) {
    if (key.size > INT_MAX) { errno = EOVERFLOW; return (struct darwin_datum){0}; }
    return darwin_record(ndbm.fetch(db, (struct host_datum){key.data, (int)key.size}));
}

struct darwin_datum darwin_dbm_firstkey(void *db) DARWIN_SYMBOL(dbm_firstkey);
struct darwin_datum darwin_dbm_firstkey(void *db) { return darwin_record(ndbm.firstkey(db)); }
struct darwin_datum darwin_dbm_nextkey(void *db) DARWIN_SYMBOL(dbm_nextkey);
struct darwin_datum darwin_dbm_nextkey(void *db) { return darwin_record(ndbm.nextkey(db)); }

int darwin_dbm_store(void *db, struct darwin_datum key, struct darwin_datum value, int flags) DARWIN_SYMBOL(dbm_store);
int darwin_dbm_store(void *db, struct darwin_datum key, struct darwin_datum value, int flags) {
    if (key.size > INT_MAX || value.size > INT_MAX) { errno = EOVERFLOW; return -1; }
    return ndbm.store(db, (struct host_datum){key.data, (int)key.size},
                      (struct host_datum){value.data, (int)value.size}, flags);
}

int darwin_dbm_delete(void *db, struct darwin_datum key) DARWIN_SYMBOL(dbm_delete);
int darwin_dbm_delete(void *db, struct darwin_datum key) {
    if (key.size > INT_MAX) { errno = EOVERFLOW; return -1; }
    return ndbm.delete_key(db, (struct host_datum){key.data, (int)key.size});
}

int darwin_dbm_error(void *db) DARWIN_SYMBOL(dbm_error);
int darwin_dbm_error(void *db) { return ndbm.error(db); }
int darwin_dbm_clearerr(void *db) DARWIN_SYMBOL(dbm_clearerr);
int darwin_dbm_clearerr(void *db) { return ndbm.clearerr(db); }
int darwin_dbm_dirfno(void *db) DARWIN_SYMBOL(dbm_dirfno);
int darwin_dbm_dirfno(void *db) { return ndbm.dirfno(db); }

// MARK: - open

int perry_vopen(const char *path, int flags, va_list arguments) {
    mode_t mode = (flags & DARWIN_O_CREAT) ? (mode_t)va_arg(arguments, int) : 0;
    if (perry_path_hidden(path)) {
        errno = ENOENT;
        return -1;
    }
    int fd = open(path, open_flags_to_linux(flags), mode);
    char found[PATH_MAX];
    bool read_only = !(flags & (O_ACCMODE | DARWIN_O_TRUNC | DARWIN_O_APPEND));
    if (fd < 0 && errno == ENOENT) {
        bool retry = (flags & DARWIN_O_CREAT)
            ? resolve_path_spelling(path, found, sizeof(found), true)
            : alternate_path(path, found, sizeof(found), read_only);
        if (retry && !perry_path_hidden(found))
            fd = open(found, open_flags_to_linux(flags), mode);
        else
            errno = ENOENT;
    }
    return lock_on_open(fd, flags);
}

/// Retry a rename through canonically equivalent parent directories.
/// Either side can already have its exact spelling. Keep the operation atomic.
int perry_rename(const char *from, const char *to) {
    if (perry_path_hidden(from) || perry_path_hidden(to)) {
        errno = ENOENT;
        return -1;
    }
    int result = rename(from, to);
    if (result == 0 || errno != ENOENT) return result;
    char source[PATH_MAX], destination[PATH_MAX];
    bool retry_from = resolve_path_spelling(from, source, sizeof(source), true);
    bool retry_to = resolve_path_spelling(to, destination, sizeof(destination), true);
    if ((!retry_from && !retry_to) || (retry_from && perry_path_hidden(source)) ||
        (retry_to && perry_path_hidden(destination))) {
        errno = ENOENT;
        return -1;
    }
    return rename(retry_from ? source : from, retry_to ? destination : to);
}

/// fopen, finding a file to read in any case.
FILE *perry_fopen(const char *path, const char *mode) {
#if defined(__arm__) || defined(__i386__) || defined(__powerpc__)
    // Large files, as Darwin's fopen opens them.
    FILE *(*open_file)(const char *, const char *) = fopen64;
#else
    FILE *(*open_file)(const char *, const char *) = fopen;
#endif
    if (perry_path_hidden(path)) {
        errno = ENOENT;
        return NULL;
    }
    FILE *file = open_file(path, mode);
    char found[PATH_MAX];
    if (!file && mode && mode[0] == 'r' && alternate_path(path, found, sizeof(found), !strchr(mode, '+')))
        file = open_file(found, mode);
    return file;
}

/// access, finding the file in any case.
int perry_access(const char *path, int how) {
    if (perry_path_hidden(path)) {
        errno = ENOENT;
        return -1;
    }
    int result = access(path, how);
    char found[PATH_MAX];
    if (result != 0 && alternate_path(path, found, sizeof(found), !(how & W_OK)))
        result = access(found, how);
    return result;
}

int perry_vopenat(int directory, const char *path, int flags, va_list arguments) {
    mode_t mode = (flags & DARWIN_O_CREAT) ? (mode_t)va_arg(arguments, int) : 0;
    return lock_on_open(openat(directory_to_linux(directory), path, open_flags_to_linux(flags), mode), flags);
}

// open with a data protection class, which Linux files do not have.
int perry_vopen_dprotected(const char *path, int flags, int protection_class, int dpflags, va_list arguments) {
    (void)protection_class;
    (void)dpflags;
    return perry_vopen(path, flags, arguments);
}

int darwin_creat(const char *path, mode_t mode) DARWIN_SYMBOL(creat);
int darwin_creat(const char *path, mode_t mode) {
    return creat(path, mode);
}

// MARK: - fcntl

struct darwin_flock {
    off_t l_start;
    off_t l_len;
    pid_t l_pid;
    short l_type;
    short l_whence;
};

static short lock_type_to_linux(short type) {
    switch (type) {
    case DARWIN_F_RDLCK: return F_RDLCK;
    case DARWIN_F_WRLCK: return F_WRLCK;
    default: return F_UNLCK;
    }
}

static short lock_type_to_darwin(short type) {
    switch (type) {
    case F_RDLCK: return DARWIN_F_RDLCK;
    case F_WRLCK: return DARWIN_F_WRLCK;
    default: return DARWIN_F_UNLCK;
    }
}

static int lock_command(int fd, int command, struct darwin_flock *darwin) {
    if (!darwin) {
        errno = EFAULT;
        return -1;
    }
    struct flock lock = {
        .l_type = lock_type_to_linux(darwin->l_type), .l_whence = darwin->l_whence,
        .l_start = darwin->l_start, .l_len = darwin->l_len, .l_pid = darwin->l_pid,
    };
    int result = fcntl(fd, command, &lock);
    if (result == 0 && command == F_GETLK) {
        darwin->l_type = lock_type_to_darwin(lock.l_type);
        darwin->l_whence = lock.l_whence;
        darwin->l_start = lock.l_start;
        darwin->l_len = lock.l_len;
        darwin->l_pid = lock.l_pid;
    }
    return result;
}

int perry_vfcntl(int fd, int command, va_list arguments) {
    long argument = va_arg(arguments, long);
    switch (command) {
    case F_DUPFD:
    case DARWIN_F_DUPFD_CLOEXEC: {
        int copy = fcntl(fd, command == F_DUPFD ? F_DUPFD : F_DUPFD_CLOEXEC, (int)argument);
        if (copy >= 0) perry_kqueue_duplicated(fd, copy);
        return copy;
    }
    case F_GETFD:
    case F_SETFD:
        return fcntl(fd, command, (int)argument);
    case F_GETFL: {
        int flags = fcntl(fd, F_GETFL);
        return flags < 0 ? flags : open_flags_to_darwin(flags);
    }
    case F_SETFL:
        return fcntl(fd, F_SETFL, open_flags_to_linux((int)argument));
    case DARWIN_F_GETLK:
        return lock_command(fd, F_GETLK, (struct darwin_flock *)argument);
    case DARWIN_F_SETLK:
        return lock_command(fd, F_SETLK, (struct darwin_flock *)argument);
    case DARWIN_F_SETLKW:
        return lock_command(fd, F_SETLKW, (struct darwin_flock *)argument);
    case DARWIN_F_GETPATH: {
        // The path into a MAXPATHLEN (1024) buffer.
        char link[64], target[PATH_MAX];
        snprintf(link, sizeof(link), "/proc/self/fd/%d", fd);
        ssize_t length = readlink(link, target, sizeof(target) - 1);
        if (length < 0)
            return -1;
        if (length >= 1024) {
            errno = ENAMETOOLONG;
            return -1;
        }
        target[length] = 0;
        memcpy((char *)argument, target, (size_t)length + 1);
        return 0;
    }
    case DARWIN_F_FULLFSYNC:
    case DARWIN_F_BARRIERFSYNC:
        return fsync(fd);
    case DARWIN_F_NOCACHE:
    case DARWIN_F_RDAHEAD:
    case DARWIN_F_SETNOSIGPIPE:
    case DARWIN_F_PREALLOCATE:
        // Hints with nothing to do here; sockets never raise SIGPIPE.
        return fcntl(fd, F_GETFD) < 0 ? -1 : 0;
    case DARWIN_F_GETNOSIGPIPE:
        return fcntl(fd, F_GETFD) < 0 ? -1 : 1;
    default:
        errno = EINVAL;
        return -1;
    }
}

// MARK: - stat

// On i386, x86_64 and ppc, programs built for 64-bit inodes (the default
// from 10.6, an option on 10.5) call the functions by a suffixed name; the
// plain names have the layouts programs for earlier systems were built with,
// at the end of this file. arm64 has only 64-bit inodes, by the plain names.
#if defined(__i386__) || defined(__x86_64__) || defined(__powerpc__)
#define LEGACY_INODES 1
#endif
#if LEGACY_INODES
#define INODE64_SYMBOL(name) __asm__("_" #name "$INODE64") __attribute__((visibility("default"), used))
#else
#define INODE64_SYMBOL(name) DARWIN_SYMBOL(name)
#endif

// Darwin's glob_t puts the match count and flags before the path vector.
// Keep the vector owned by glob(3), including any leading offset slots.
#if defined(__GLIBC__)
typedef int (*glob_error_fn)(const char *, int);
struct darwin_glob {
    size_t count;
    int matches;
    size_t offset;
    int flags;
    char **paths;
    glob_error_fn error;
};

static __thread glob_error_fn glob_error_handler;

static int glob_error(const char *path, int error) {
    return glob_error_handler(path, perry_darwin_errno_from_linux(error));
}

int darwin_glob(const char *pattern, int flags, glob_error_fn error, struct darwin_glob *out) INODE64_SYMBOL(glob);
int darwin_glob(const char *pattern, int flags, glob_error_fn error, struct darwin_glob *out) {
    int options = 0;
    if (flags & 0x0001) options |= GLOB_APPEND;
    if (flags & 0x0002) options |= GLOB_DOOFFS;
    if (flags & 0x0004) options |= GLOB_ERR;
    if (flags & 0x0008) options |= GLOB_MARK;
    if (flags & 0x0010) options |= GLOB_NOCHECK;
    if (flags & 0x0020) options |= GLOB_NOSORT;
    if (flags & 0x0080) options |= GLOB_BRACE;
    if (flags & 0x0200) options |= GLOB_NOMAGIC;
    if (flags & 0x0800) options |= GLOB_TILDE;
    if (flags & 0x2000) options |= GLOB_NOESCAPE;

    glob_t result = {0};
    if (options & GLOB_DOOFFS) result.gl_offs = out->offset;
    if (options & GLOB_APPEND) {
        result.gl_pathc = out->count;
        result.gl_pathv = out->paths;
    }
    size_t previous = result.gl_pathc;
    out->offset = result.gl_offs;
    out->count = previous;
    out->paths = result.gl_pathv;
    out->matches = 0;
    out->flags = flags;
    out->error = error;
    // Alternate directory callbacks, resource limits and block callbacks
    // cannot be handed to glibc.
    if (flags & (0x0040 | 0x1000 | 0x80000000U)) return -4;
    if (perry_path_hidden(pattern)) return -3;

    glob_error_fn saved = glob_error_handler;
    glob_error_handler = error;
    int status = glob(pattern, options, error ? glob_error : NULL, &result);
    glob_error_handler = saved;
    if (result.gl_flags & GLOB_MAGCHAR) out->flags |= 0x0100;
    out->paths = result.gl_pathv;
    if (result.gl_pathv) {
        char **paths = result.gl_pathv + result.gl_offs;
        for (size_t i = previous; i < result.gl_pathc; i++) {
            if (perry_path_hidden(paths[i])) free(paths[i]);
            else paths[out->count++] = paths[i];
        }
        paths[out->count] = NULL;
    }
    out->matches = (int)(out->count - previous);
    if (status == GLOB_NOSPACE) return -1;
    if (status == GLOB_ABORTED) return -2;
    return status || !out->matches ? -3 : 0;
}

void darwin_globfree(struct darwin_glob *out) DARWIN_SYMBOL(globfree);
void darwin_globfree(struct darwin_glob *out) {
    glob_t result = {.gl_pathc = out->count, .gl_pathv = out->paths, .gl_offs = out->offset};
    globfree(&result);
    out->paths = NULL;
    out->count = 0;
    out->matches = 0;
}
#endif

// Darwin's armv7 aligns 64-bit members to 4 bytes, so st_size is at offset 60
// and the structure is 108 bytes; arm64's is 144. ppc's aligns them to 8, as
// Linux's does, but its timespecs are 8 bytes, so st_size is at 64 and the
// structure is 112.
#if defined(__arm__) || defined(__i386__)
#pragma pack(push, 4)
#endif
struct darwin_stat {
    int32_t st_dev;
    uint16_t st_mode;
    uint16_t st_nlink;
    uint64_t st_ino;
    uint32_t st_uid;
    uint32_t st_gid;
    int32_t st_rdev;
    struct timespec st_atimespec;
    struct timespec st_mtimespec;
    struct timespec st_ctimespec;
    struct timespec st_birthtimespec;
    int64_t st_size;
    int64_t st_blocks;
    int32_t st_blksize;
    uint32_t st_flags;
    uint32_t st_gen;
    int32_t st_lspare;
    int64_t st_qspare[2];
};
#if defined(__arm__) || defined(__i386__)
#pragma pack(pop)
_Static_assert(sizeof(struct darwin_stat) == 108, "struct stat is 108 bytes on Darwin armv7");
_Static_assert(offsetof(struct darwin_stat, st_size) == 60, "st_size is at 60 on Darwin armv7");
#elif defined(__powerpc__)
_Static_assert(sizeof(struct darwin_stat) == 112, "struct stat is 112 bytes on Darwin ppc");
_Static_assert(offsetof(struct darwin_stat, st_size) == 64, "st_size is at 64 on Darwin ppc");
#else
_Static_assert(sizeof(struct darwin_stat) == 144, "struct stat is 144 bytes on Darwin");
#endif

// Darwin's dev_t packs the major number into the top 8 bits.
static int32_t device_to_darwin(uint32_t major_number, uint32_t minor_number) {
    return (int32_t)((major_number << 24) | (minor_number & 0xffffff));
}

static struct timespec timestamp(struct statx_timestamp time) {
    return (struct timespec){ .tv_sec = time.tv_sec, .tv_nsec = time.tv_nsec };
}

// statx, for the birth time struct stat lacks; birth is the change time
// where the file system does not record it.
static int stat_at(int directory, const char *path, int flags, struct darwin_stat *out) {
    struct statx info;
    if (statx(directory, path, flags, STATX_BASIC_STATS | STATX_BTIME, &info) != 0)
        return -1;
    memset(out, 0, sizeof(*out));
    out->st_dev = device_to_darwin(info.stx_dev_major, info.stx_dev_minor);
    out->st_mode = (uint16_t)info.stx_mode;
    out->st_nlink = info.stx_nlink > UINT16_MAX ? UINT16_MAX : (uint16_t)info.stx_nlink;
    out->st_ino = info.stx_ino;
    out->st_uid = info.stx_uid;
    out->st_gid = info.stx_gid;
    out->st_rdev = device_to_darwin(info.stx_rdev_major, info.stx_rdev_minor);
    out->st_atimespec = timestamp(info.stx_atime);
    out->st_mtimespec = timestamp(info.stx_mtime);
    out->st_ctimespec = timestamp(info.stx_ctime);
    out->st_birthtimespec = timestamp((info.stx_mask & STATX_BTIME) ? info.stx_btime : info.stx_ctime);
    out->st_size = (int64_t)info.stx_size;
    out->st_blocks = (int64_t)info.stx_blocks;
    out->st_blksize = (int32_t)info.stx_blksize;
    return 0;
}

int darwin_stat(const char *path, struct darwin_stat *out) INODE64_SYMBOL(stat);
int darwin_stat(const char *path, struct darwin_stat *out) {
    if (perry_path_hidden(path)) {
        errno = ENOENT;
        return -1;
    }
    int result = stat_at(AT_FDCWD, path, 0, out);
    char found[PATH_MAX];
    if (result != 0 && alternate_path(path, found, sizeof(found), true))
        result = stat_at(AT_FDCWD, found, 0, out);
    return result;
}

int darwin_lstat(const char *path, struct darwin_stat *out) INODE64_SYMBOL(lstat);
int darwin_lstat(const char *path, struct darwin_stat *out) {
    if (perry_path_hidden(path)) {
        errno = ENOENT;
        return -1;
    }
    int result = stat_at(AT_FDCWD, path, AT_SYMLINK_NOFOLLOW, out);
    char found[PATH_MAX];
    if (result != 0 && alternate_path(path, found, sizeof(found), true))
        result = stat_at(AT_FDCWD, found, AT_SYMLINK_NOFOLLOW, out);
    return result;
}

int darwin_fstat(int fd, struct darwin_stat *out) INODE64_SYMBOL(fstat);
int darwin_fstat(int fd, struct darwin_stat *out) {
    return stat_at(fd, "", AT_EMPTY_PATH, out);
}

int darwin_fstatat(int directory, const char *path, struct darwin_stat *out, int flags) DARWIN_SYMBOL(fstatat);
int darwin_fstatat(int directory, const char *path, struct darwin_stat *out, int flags) {
    return stat_at(directory_to_linux(directory), path, at_flags_to_linux(flags), out);
}

// MARK: - fts

#if defined(__LP64__)
#include <fts.h>

// Darwin's struct stat from glibc's, with the change time for the birth.
static void stat_to_darwin(const struct stat *in, struct darwin_stat *out) {
    memset(out, 0, sizeof(*out));
    out->st_dev = device_to_darwin(major(in->st_dev), minor(in->st_dev));
    out->st_mode = (uint16_t)in->st_mode;
    out->st_nlink = in->st_nlink > UINT16_MAX ? UINT16_MAX : (uint16_t)in->st_nlink;
    out->st_ino = in->st_ino;
    out->st_uid = in->st_uid;
    out->st_gid = in->st_gid;
    out->st_rdev = device_to_darwin(major(in->st_rdev), minor(in->st_rdev));
    out->st_atimespec = in->st_atim;
    out->st_mtimespec = in->st_mtim;
    out->st_ctimespec = in->st_ctim;
    out->st_birthtimespec = in->st_ctim;
    out->st_size = (int64_t)in->st_size;
    out->st_blocks = (int64_t)in->st_blocks;
    out->st_blksize = (int32_t)in->st_blksize;
}

// Darwin's FTSENT, with 64-bit inodes: glibc's walk, each entry given in
// this layout, beside the Linux entry it is made from, which keeps it in its
// fts_pointer.
struct darwin_ftsent {
    struct darwin_ftsent *fts_cycle, *fts_parent, *fts_link;
    long fts_number;
    void *fts_pointer;
    char *fts_accpath, *fts_path;
    int fts_errno, fts_symfd;
    unsigned short fts_pathlen, fts_namelen;
    uint64_t fts_ino;
    int32_t fts_dev;
    uint16_t fts_nlink;
    short fts_level;
    unsigned short fts_info, fts_flags, fts_instr;
    struct darwin_stat *fts_statp;
    char fts_name[1];
};
_Static_assert(offsetof(struct darwin_ftsent, fts_ino) == 72, "fts_ino is at 72 on Darwin");
_Static_assert(offsetof(struct darwin_ftsent, fts_statp) == 96, "fts_statp is at 96 on Darwin");
_Static_assert(offsetof(struct darwin_ftsent, fts_name) == 104, "fts_name is at 104 on Darwin");

typedef struct darwin_entry {
    FTSENT *linux_entry;
    struct darwin_entry *next_made;
    struct darwin_stat stat;
    struct darwin_ftsent entry;   // last: the name runs on past it
} darwin_entry;

typedef struct {
    FTS *fts;
    darwin_entry *made;
    int options;
} darwin_fts;

static struct darwin_ftsent *darwin_entry_for(darwin_fts *walk, FTSENT *linux_entry) {
    if (!linux_entry) return NULL;
    darwin_entry *made = linux_entry->fts_pointer;
    if (!made) {
        made = calloc(1, sizeof(*made) + linux_entry->fts_namelen + 1);
        if (!made) return NULL;
        made->linux_entry = linux_entry;
        made->next_made = walk->made;
        walk->made = made;
        linux_entry->fts_pointer = made;
    }
    struct darwin_ftsent *out = &made->entry;
    // The roots' parent, at FTS_ROOTPARENTLEVEL, has no parent of its own
    // (glibc leaves the field unset), and only a cycle has a cycle entry.
    out->fts_parent = linux_entry->fts_level > FTS_ROOTPARENTLEVEL && linux_entry->fts_parent
        ? darwin_entry_for(walk, linux_entry->fts_parent) : NULL;
    out->fts_cycle = linux_entry->fts_info == FTS_DC && linux_entry->fts_cycle
        ? darwin_entry_for(walk, linux_entry->fts_cycle) : NULL;
    out->fts_link = NULL;
    out->fts_accpath = linux_entry->fts_accpath;
    out->fts_path = linux_entry->fts_path;
    out->fts_errno = linux_entry->fts_errno ? perry_darwin_errno_from_linux(linux_entry->fts_errno) : 0;
    out->fts_symfd = linux_entry->fts_symfd;
    out->fts_pathlen = (unsigned short)linux_entry->fts_pathlen;
    out->fts_namelen = (unsigned short)linux_entry->fts_namelen;
    out->fts_ino = linux_entry->fts_ino;
    out->fts_dev = device_to_darwin(major(linux_entry->fts_dev), minor(linux_entry->fts_dev));
    out->fts_nlink = linux_entry->fts_nlink > UINT16_MAX ? UINT16_MAX : (uint16_t)linux_entry->fts_nlink;
    out->fts_level = linux_entry->fts_level;
    out->fts_info = linux_entry->fts_info;
    out->fts_flags = linux_entry->fts_flags;
    out->fts_instr = linux_entry->fts_instr;
    // With FTS_NOSTAT glibc stats into a buffer of its own and leaves an
    // entry's fts_statp unset, whatever its type.
    if (!(walk->options & FTS_NOSTAT) && linux_entry->fts_statp
        && linux_entry->fts_info != FTS_NS && linux_entry->fts_info != FTS_NSOK) {
        stat_to_darwin(linux_entry->fts_statp, &made->stat);
        out->fts_statp = &made->stat;
    } else {
        out->fts_statp = NULL;
    }
    memcpy(out->fts_name, linux_entry->fts_name, linux_entry->fts_namelen);
    out->fts_name[linux_entry->fts_namelen] = 0;
    return out;
}

/// Darwin's options are glibc's, with whiteouts, which Linux has none of,
/// and the comparison flags, left out. Entries are walked in directory
/// order: a comparison function, which would take Darwin's entries, isn't
/// used.
void *darwin_fts_open(char *const *paths, int options, void *compare) INODE64_SYMBOL(fts_open);
void *darwin_fts_open(char *const *paths, int options, void *compare) {
    (void)compare;
    darwin_fts *walk = calloc(1, sizeof *walk);
    if (!walk) {
        errno = perry_darwin_errno_from_linux(ENOMEM);
        return NULL;
    }
    walk->options = options & 0x7f;
    walk->fts = fts_open(paths, walk->options, NULL);
    if (!walk->fts) {
        int error = errno;
        free(walk);
        errno = perry_darwin_errno_from_linux(error);
        return NULL;
    }
    return walk;
}

struct darwin_ftsent *darwin_fts_read(darwin_fts *walk) INODE64_SYMBOL(fts_read);
struct darwin_ftsent *darwin_fts_read(darwin_fts *walk) {
    if (!walk) return NULL;
    errno = 0;
    FTSENT *entry = fts_read(walk->fts);
    if (!entry && errno) errno = perry_darwin_errno_from_linux(errno);
    return darwin_entry_for(walk, entry);
}

int darwin_fts_set(darwin_fts *walk, struct darwin_ftsent *entry, int instruction) INODE64_SYMBOL(fts_set);
int darwin_fts_set(darwin_fts *walk, struct darwin_ftsent *entry, int instruction) {
    if (!walk || !entry) return -1;
    darwin_entry *made = (darwin_entry *)((char *)entry - offsetof(darwin_entry, entry));
    entry->fts_instr = (unsigned short)instruction;
    return fts_set(walk->fts, made->linux_entry, instruction);
}

int darwin_fts_close(darwin_fts *walk) INODE64_SYMBOL(fts_close);
int darwin_fts_close(darwin_fts *walk) {
    if (!walk) return -1;
    int result = fts_close(walk->fts);
    for (darwin_entry *made = walk->made, *next; made; made = next) {
        next = made->next_made;
        free(made);
    }
    free(walk);
    return result;
}
#endif

// MARK: - Attribute lists

// getattrlist for the attributes programs ask for most: the object's type,
// name, ids, times, owner, mode, link count and sizes. Attributes come in
// the order of their bits, after the returned set when it is asked for;
// those not supported are left out of the set, and where the caller did
// not ask for the set, they fail the call.

struct darwin_attrlist {
    uint16_t bitmapcount;
    uint16_t reserved;
    uint32_t commonattr, volattr, dirattr, fileattr, forkattr;
};

enum {
    ATTRLIST_CMN_NAME = 0x1, ATTRLIST_CMN_DEVID = 0x2, ATTRLIST_CMN_FSID = 0x4, ATTRLIST_CMN_OBJTYPE = 0x8,
    ATTRLIST_CMN_OBJID = 0x20, ATTRLIST_CMN_CRTIME = 0x200, ATTRLIST_CMN_MODTIME = 0x400, ATTRLIST_CMN_CHGTIME = 0x800,
    ATTRLIST_CMN_ACCTIME = 0x1000, ATTRLIST_CMN_OWNERID = 0x8000, ATTRLIST_CMN_GRPID = 0x10000,
    ATTRLIST_CMN_ACCESSMASK = 0x20000, ATTRLIST_CMN_FILEID = 0x02000000, ATTRLIST_CMN_RETURNED_ATTRS = 0x80000000,
    ATTRLIST_CMN_SUPPORTED = 0x1 | 0x2 | 0x4 | 0x8 | 0x20 | 0x200 | 0x400 | 0x800 | 0x1000 | 0x8000 | 0x10000 | 0x20000 | 0x02000000,
    ATTRLIST_FILE_LINKCOUNT = 0x1, ATTRLIST_FILE_TOTALSIZE = 0x2, ATTRLIST_FILE_ALLOCSIZE = 0x4, ATTRLIST_FILE_IOBLOCKSIZE = 0x8,
    ATTRLIST_FILE_DATALENGTH = 0x200, ATTRLIST_FILE_DATAALLOCSIZE = 0x400,
    ATTRLIST_FILE_SUPPORTED = 0x1 | 0x2 | 0x4 | 0x8 | 0x200 | 0x400,
    ATTRLIST_DIR_LINKCOUNT = 0x1, ATTRLIST_DIR_ENTRYCOUNT = 0x2,
    ATTRLIST_DIR_SUPPORTED = 0x1 | 0x2,
    ATTRLIST_VOL_FSTYPE = 0x1, ATTRLIST_VOL_SIGNATURE = 0x2,
    ATTRLIST_VOL_CAPABILITIES = 0x00020000, ATTRLIST_VOL_ATTRIBUTES = 0x40000000, ATTRLIST_VOL_INFO = 0x80000000,
    ATTRLIST_VOL_SUPPORTED = ATTRLIST_VOL_FSTYPE | ATTRLIST_VOL_SIGNATURE | ATTRLIST_VOL_CAPABILITIES |
                             ATTRLIST_VOL_ATTRIBUTES | ATTRLIST_VOL_INFO,
    DARWIN_VOLUME_TYPE = 0x1a,
};

// Volume records use 32-bit words, including their two attribute masks and
// the four capability words followed by the mask of known capability bits.
static int volume_attribute_list(const struct darwin_attrlist *list, void *buffer, size_t size, unsigned long options) {
    uint32_t requested = list->volattr;
    uint32_t supported = requested & ATTRLIST_VOL_SUPPORTED;
    bool wants_returned = (list->commonattr & ATTRLIST_CMN_RETURNED_ATTRS) != 0;
    if (!(requested & ATTRLIST_VOL_INFO) || list->dirattr || list->fileattr) {
        errno = EINVAL;
        return -1;
    }
    if (!wants_returned && (list->commonattr || requested != supported)) {
        errno = ENOTSUP;
        return -1;
    }

    uint32_t result[26] = {0};
    size_t words = 1;
    if (wants_returned) {
        result[words++] = ATTRLIST_CMN_RETURNED_ATTRS;
        result[words++] = supported;
        words += 3;
    }
    if (supported & ATTRLIST_VOL_FSTYPE) result[words++] = DARWIN_VOLUME_TYPE;
    if (supported & ATTRLIST_VOL_SIGNATURE) result[words++] = 0x4244;  // Generic Carbon volume signature, 'BD'.
    if (supported & ATTRLIST_VOL_CAPABILITIES) {
        const uint32_t attrlist_interface = 0x2;
        result[words + 1] = attrlist_interface;
        result[words + 5] = attrlist_interface;
        words += 8;
    }
    if (supported & ATTRLIST_VOL_ATTRIBUTES) {
        result[words++] = ATTRLIST_CMN_SUPPORTED | ATTRLIST_CMN_RETURNED_ATTRS;
        result[words++] = ATTRLIST_VOL_SUPPORTED;
        result[words++] = ATTRLIST_DIR_SUPPORTED;
        result[words++] = ATTRLIST_FILE_SUPPORTED;
        words += 6;  // Fork attributes and native filesystem attributes.
    }
    size_t length = words * sizeof(result[0]);
    size_t copy = length < size ? length : size;
    result[0] = options & 0x4 ? (uint32_t)length : (uint32_t)copy;  // FSOPT_REPORT_FULLSIZE.
    memcpy(buffer, result, copy);
    return 0;
}

static int attribute_list(int directory, const char *path, int flags, struct darwin_attrlist *list, void *buffer, size_t size,
                          unsigned long options) {
    if (list == NULL || buffer == NULL || list->bitmapcount != 5 || list->forkattr != 0) {
        errno = EINVAL;
        return -1;
    }
    struct statx info;
    if (statx(directory, path, flags, STATX_BASIC_STATS | STATX_BTIME, &info) != 0)
        return -1;
    if (list->volattr) return volume_attribute_list(list, buffer, size, options);
    uint32_t type = S_ISDIR(info.stx_mode) ? 2 : S_ISLNK(info.stx_mode) ? 5 : S_ISREG(info.stx_mode) ? 1 : 0;
    int wants_returned = (list->commonattr & ATTRLIST_CMN_RETURNED_ATTRS) != 0;
    uint32_t common = list->commonattr & ~ATTRLIST_CMN_RETURNED_ATTRS;
    uint32_t file = type == 2 ? 0 : list->fileattr;
    uint32_t dir = type == 2 ? list->dirattr : 0;
    uint32_t got_common = common & ATTRLIST_CMN_SUPPORTED, got_file = file & ATTRLIST_FILE_SUPPORTED, got_dir = dir & ATTRLIST_DIR_SUPPORTED;
    if (!wants_returned && (got_common != common || got_file != file || got_dir != dir)) {
        errno = ENOTSUP;
        return -1;
    }

    const char *name = strrchr(path, '/');
    name = name != NULL && name[1] != '\0' ? name + 1 : path;
    size_t name_size = strlen(name) + 1;

    uint8_t out[1024];
    size_t at = 4;  // after the length
    memset(out, 0, sizeof(out));
#define PUT(type_, value_) do { type_ v_ = (value_); memcpy(out + at, &v_, sizeof(v_)); at += sizeof(v_); } while (0)
    if (wants_returned) {
        PUT(uint32_t, got_common); PUT(uint32_t, 0); PUT(uint32_t, got_dir); PUT(uint32_t, got_file); PUT(uint32_t, 0);
    }
    size_t reference_at = 0;
    if (got_common & ATTRLIST_CMN_NAME) {
        reference_at = at;
        PUT(int32_t, 0); PUT(uint32_t, (uint32_t)name_size);
    }
    if (got_common & ATTRLIST_CMN_DEVID) PUT(uint32_t, device_to_darwin(info.stx_dev_major, info.stx_dev_minor));
    if (got_common & ATTRLIST_CMN_FSID) { PUT(int32_t, device_to_darwin(info.stx_dev_major, info.stx_dev_minor)); PUT(int32_t, 0); }
    if (got_common & ATTRLIST_CMN_OBJTYPE) PUT(uint32_t, type);
    if (got_common & ATTRLIST_CMN_OBJID) { PUT(uint32_t, (uint32_t)info.stx_ino); PUT(uint32_t, (uint32_t)(info.stx_ino >> 32)); }
    if (got_common & ATTRLIST_CMN_CRTIME) { struct timespec t = timestamp((info.stx_mask & STATX_BTIME) ? info.stx_btime : info.stx_ctime); PUT(struct timespec, t); }
    if (got_common & ATTRLIST_CMN_MODTIME) { struct timespec t = timestamp(info.stx_mtime); PUT(struct timespec, t); }
    if (got_common & ATTRLIST_CMN_CHGTIME) { struct timespec t = timestamp(info.stx_ctime); PUT(struct timespec, t); }
    if (got_common & ATTRLIST_CMN_ACCTIME) { struct timespec t = timestamp(info.stx_atime); PUT(struct timespec, t); }
    if (got_common & ATTRLIST_CMN_OWNERID) PUT(uint32_t, info.stx_uid);
    if (got_common & ATTRLIST_CMN_GRPID) PUT(uint32_t, info.stx_gid);
    if (got_common & ATTRLIST_CMN_ACCESSMASK) PUT(uint32_t, info.stx_mode);
    if (got_common & ATTRLIST_CMN_FILEID) PUT(uint64_t, info.stx_ino);
    if (got_dir & ATTRLIST_DIR_LINKCOUNT) PUT(uint32_t, info.stx_nlink);
    if (got_dir & ATTRLIST_DIR_ENTRYCOUNT) PUT(uint32_t, 0);
    if (got_file & ATTRLIST_FILE_LINKCOUNT) PUT(uint32_t, info.stx_nlink);
    if (got_file & ATTRLIST_FILE_TOTALSIZE) PUT(int64_t, (int64_t)info.stx_size);
    if (got_file & ATTRLIST_FILE_ALLOCSIZE) PUT(int64_t, (int64_t)info.stx_blocks * 512);
    if (got_file & ATTRLIST_FILE_IOBLOCKSIZE) PUT(uint32_t, info.stx_blksize);
    if (got_file & ATTRLIST_FILE_DATALENGTH) PUT(int64_t, (int64_t)info.stx_size);
    if (got_file & ATTRLIST_FILE_DATAALLOCSIZE) PUT(int64_t, (int64_t)info.stx_blocks * 512);
#undef PUT
    // The name goes at the end, its reference relative to where the reference is.
    if (reference_at != 0) {
        int32_t offset = (int32_t)(at - reference_at);
        memcpy(out + reference_at, &offset, sizeof(offset));
        if (at + name_size > sizeof(out)) { errno = ERANGE; return -1; }
        memcpy(out + at, name, name_size);
        at += (name_size + 3) & ~(size_t)3;
    }
    uint32_t total = (uint32_t)at;
    memcpy(out, &total, sizeof(total));
    size_t copy = total < size ? total : size;
    memcpy(buffer, out, copy);
    if (total > size && size >= 4) {
        // As Darwin does: the length says what was needed.
    }
    return 0;
}

int darwin_getattrlist(const char *path, struct darwin_attrlist *list, void *buffer, size_t size, unsigned long options)
    DARWIN_SYMBOL(getattrlist);
int darwin_getattrlist(const char *path, struct darwin_attrlist *list, void *buffer, size_t size, unsigned long options) {
    return attribute_list(AT_FDCWD, path, (options & 1) ? AT_SYMLINK_NOFOLLOW : 0, list, buffer, size, options);
}

int darwin_fgetattrlist(int fd, struct darwin_attrlist *list, void *buffer, size_t size, unsigned long options)
    DARWIN_SYMBOL(fgetattrlist);
int darwin_fgetattrlist(int fd, struct darwin_attrlist *list, void *buffer, size_t size, unsigned long options) {
    return attribute_list(fd, "", AT_EMPTY_PATH, list, buffer, size, options);
}

// MARK: - File systems

#if !(defined(__arm__) || defined(__i386__) || defined(__powerpc__))
// Darwin's struct statvfs: its block and file counts are 32-bit
// (fsblkcnt_t, fsfilcnt_t), so a large file system's are given in larger
// fragments, as Darwin's libc scales them.
struct darwin_statvfs {
    unsigned long f_bsize;
    unsigned long f_frsize;
    uint32_t f_blocks;
    uint32_t f_bfree;
    uint32_t f_bavail;
    uint32_t f_files;
    uint32_t f_ffree;
    uint32_t f_favail;
    unsigned long f_fsid;
    unsigned long f_flag;
    unsigned long f_namemax;
};

static void convert_statvfs(const struct statvfs *in, struct darwin_statvfs *out) {
    unsigned long fragment = in->f_frsize ? in->f_frsize : in->f_bsize;
    uint64_t blocks = in->f_blocks, bfree = in->f_bfree, bavail = in->f_bavail;
    while (blocks > UINT32_MAX) {
        fragment *= 2;
        blocks /= 2;
        bfree /= 2;
        bavail /= 2;
    }
    out->f_bsize = in->f_bsize;
    out->f_frsize = fragment;
    out->f_blocks = (uint32_t)blocks;
    out->f_bfree = (uint32_t)bfree;
    out->f_bavail = (uint32_t)bavail;
    out->f_files = in->f_files > UINT32_MAX ? UINT32_MAX : (uint32_t)in->f_files;
    out->f_ffree = in->f_ffree > UINT32_MAX ? UINT32_MAX : (uint32_t)in->f_ffree;
    out->f_favail = in->f_favail > UINT32_MAX ? UINT32_MAX : (uint32_t)in->f_favail;
    out->f_fsid = in->f_fsid;
    // ST_RDONLY 1 and ST_NOSUID 2, as Linux's.
    out->f_flag = in->f_flag & 3;
    out->f_namemax = in->f_namemax;
}

int darwin_statvfs(const char *path, struct darwin_statvfs *buffer) DARWIN_SYMBOL(statvfs);
int darwin_statvfs(const char *path, struct darwin_statvfs *buffer) {
    struct statvfs info;
    if (statvfs(path, &info) != 0) return -1;
    convert_statvfs(&info, buffer);
    return 0;
}

int darwin_fstatvfs(int fd, struct darwin_statvfs *buffer) DARWIN_SYMBOL(fstatvfs);
int darwin_fstatvfs(int fd, struct darwin_statvfs *buffer) {
    struct statvfs info;
    if (fstatvfs(fd, &info) != 0) return -1;
    convert_statvfs(&info, buffer);
    return 0;
}

#endif

// struct statfs with 64-bit inodes, as on arm64.
struct darwin_statfs {
    uint32_t f_bsize;
    int32_t f_iosize;
    uint64_t f_blocks;
    uint64_t f_bfree;
    uint64_t f_bavail;
    uint64_t f_files;
    uint64_t f_ffree;
    int32_t f_fsid[2];
    uint32_t f_owner;
    uint32_t f_type;
    uint32_t f_flags;
    uint32_t f_fssubtype;
    char f_fstypename[16];
    char f_mntonname[1024];
    char f_mntfromname[1024];
    uint32_t f_flags_ext;
    uint32_t f_reserved[7];
};

_Static_assert(sizeof(struct darwin_statfs) == 2168, "struct statfs is 2168 bytes on Darwin");

enum { DARWIN_MNT_RDONLY = 0x1, DARWIN_MNT_NOSUID = 0x8, DARWIN_MNT_LOCAL = 0x1000 };

// Every file system is a local APFS volume mounted at /, as an app's
// container is on iOS: the sizes are the real ones.
static void statfs_to_darwin(const struct statfs *info, struct darwin_statfs *out, int fd, const char *path) {
    memset(out, 0, sizeof *out);
    out->f_bsize = (uint32_t)info->f_bsize;
    out->f_iosize = (int32_t)info->f_bsize;
    out->f_blocks = info->f_blocks;
    out->f_bfree = info->f_bfree;
    out->f_bavail = info->f_bavail;
    out->f_files = info->f_files;
    out->f_ffree = info->f_ffree;
    // Match stat's st_dev and getattrlist's ATTR_CMN_FSID. Linux's
    // opaque filesystem ID need not contain the device number.
    struct statx device;
    if (statx(fd, path, *path ? 0 : AT_EMPTY_PATH, STATX_BASIC_STATS, &device) == 0)
        out->f_fsid[0] = device_to_darwin(device.stx_dev_major, device.stx_dev_minor);
    else
        memcpy(out->f_fsid, &info->f_fsid, sizeof out->f_fsid);
    out->f_owner = 0;
    out->f_type = DARWIN_VOLUME_TYPE;
    out->f_flags = DARWIN_MNT_LOCAL | (info->f_flags & ST_RDONLY ? DARWIN_MNT_RDONLY : 0) |
                   (info->f_flags & ST_NOSUID ? DARWIN_MNT_NOSUID : 0);
    strcpy(out->f_fstypename, "apfs");
    strcpy(out->f_mntonname, "/");
    strcpy(out->f_mntfromname, "/dev/disk1s1");
}

#if defined(__arm__) || defined(__i386__) || defined(__powerpc__)
// struct statvfs on 32-bit Darwin: eleven 32-bit words, where glibc's
// has 64-bit counts.
struct darwin_statvfs {
    uint32_t f_bsize, f_frsize, f_blocks, f_bfree, f_bavail, f_files, f_ffree, f_favail, f_fsid, f_flag, f_namemax;
};

// A count too large for 32 bits is the largest there is.
static uint32_t count32(uint64_t count) { return count > UINT32_MAX ? UINT32_MAX : (uint32_t)count; }

static void statvfs_to_darwin(const struct statvfs64 *info, struct darwin_statvfs *out) {
    out->f_bsize = (uint32_t)info->f_bsize;
    out->f_frsize = (uint32_t)info->f_frsize;
    out->f_blocks = count32(info->f_blocks);
    out->f_bfree = count32(info->f_bfree);
    out->f_bavail = count32(info->f_bavail);
    out->f_files = count32(info->f_files);
    out->f_ffree = count32(info->f_ffree);
    out->f_favail = count32(info->f_favail);
    out->f_fsid = (uint32_t)info->f_fsid;
    // ST_RDONLY and ST_NOSUID are bits 0 and 1 on both.
    out->f_flag = (uint32_t)info->f_flag & 3;
    out->f_namemax = (uint32_t)info->f_namemax;
}

int darwin_statvfs(const char *path, struct darwin_statvfs *out) DARWIN_SYMBOL(statvfs);
int darwin_statvfs(const char *path, struct darwin_statvfs *out) {
    struct statvfs64 info;
    if (statvfs64(path, &info) != 0) return -1;
    statvfs_to_darwin(&info, out);
    return 0;
}

int darwin_fstatvfs(int fd, struct darwin_statvfs *out) DARWIN_SYMBOL(fstatvfs);
int darwin_fstatvfs(int fd, struct darwin_statvfs *out) {
    struct statvfs64 info;
    if (fstatvfs64(fd, &info) != 0) return -1;
    statvfs_to_darwin(&info, out);
    return 0;
}
#endif

#if defined(__GLIBC__)
// Configured filesystems come from /etc/fstab, separately from the
// live volumes below. Darwin and glibc share the struct fstab layout.
int darwin_setfsent(void) DARWIN_SYMBOL(setfsent);
int darwin_setfsent(void) { return setfsent(); }

struct fstab *darwin_getfsent(void) DARWIN_SYMBOL(getfsent);
struct fstab *darwin_getfsent(void) { return getfsent(); }

void darwin_endfsent(void) DARWIN_SYMBOL(endfsent);
void darwin_endfsent(void) { endfsent(); }
#endif

// getmntinfo: the file systems mounted, as an array the library keeps and
// the next call reuses. There is the volume at /, as statfs reports every
// file system of this machine's own, with the sizes of the one the
// program's home is on, where it keeps what it writes; and after it the
// discs mounted, each read-only at /Volumes/<its name> from /dev/disk2s1
// and on, and the USB volumes.
static void describe_volume(const struct perry_disc *disc, struct darwin_statfs *out) {
    if (disc->read_only) out->f_flags |= DARWIN_MNT_RDONLY;
    snprintf(out->f_fstypename, sizeof(out->f_fstypename), "%s", disc->type);
    snprintf(out->f_mntonname, sizeof(out->f_mntonname), "%s", disc->mounted_on);
    snprintf(out->f_mntfromname, sizeof(out->f_mntfromname), "/dev/%s", disc->device);
}

static int mounted(struct darwin_statfs *out) {
    struct statfs info;
    const char *home = getenv("HOME");
    if (!home || statfs(home, &info) != 0) {
        home = "/";
        if (statfs(home, &info) != 0) return 0;
    }
    statfs_to_darwin(&info, &out[0], AT_FDCWD, home);
    struct perry_disc discs[PERRY_MAX_VOLUMES];
    int count = perry_discs(discs), volumes = 1;
    for (int i = 0; i < count; i++) {
        struct darwin_statfs *volume = &out[volumes];
        if (statfs(discs[i].mount, &info) != 0) continue;
        statfs_to_darwin(&info, volume, AT_FDCWD, discs[i].mount);
        describe_volume(&discs[i], volume);
        volumes++;
    }
    return volumes;
}

int darwin_getmntinfo(struct darwin_statfs **out, int flags) INODE64_SYMBOL(getmntinfo);
int darwin_getmntinfo(struct darwin_statfs **out, int flags) {
    (void)flags;
    static struct darwin_statfs volumes[1 + PERRY_MAX_VOLUMES];
    if (!out) return 0;
    int count = mounted(volumes);
    *out = volumes;
    for (int i = 0; i < count; i++)
        DISC_TRACE("getmntinfo: %s on %s", volumes[i].f_mntfromname, volumes[i].f_mntonname);
    return count;
}

// getfsstat: the same list, how many there are with no buffer, else as many
// as fit in the caller's buffer of `size` bytes, and how many were copied.
int darwin_getfsstat(struct darwin_statfs *out, int size, int mode) INODE64_SYMBOL(getfsstat);
int darwin_getfsstat(struct darwin_statfs *out, int size, int mode) {
    (void)mode;
    struct darwin_statfs volumes[1 + PERRY_MAX_VOLUMES];
    int count = mounted(volumes);
    if (!out) return count;
    if (size < 0) {
        errno = EINVAL;
        return -1;
    }
    int room = size / (int)sizeof(*out);
    if (count > room) count = room;
    memcpy(out, volumes, (size_t)count * sizeof(*out));
    return count;
}

// getmntinfo_r_np: the same list in an array of the caller's, which it
// frees. On failure, 0 and errno.
int darwin_getmntinfo_r_np(struct darwin_statfs **out, int flags) INODE64_SYMBOL(getmntinfo_r_np);
int darwin_getmntinfo_r_np(struct darwin_statfs **out, int flags) {
    (void)flags;
    if (!out) {
        errno = EINVAL;
        return 0;
    }
    struct darwin_statfs *volumes = calloc(1 + PERRY_MAX_VOLUMES, sizeof(*volumes));
    if (!volumes) {
        errno = ENOMEM;
        return 0;
    }
    int count = mounted(volumes);
    if (count == 0) {
        free(volumes);
        return 0;
    }
    *out = volumes;
    return count;
}

int darwin_statfs_path(const char *path, struct darwin_statfs *out) INODE64_SYMBOL(statfs);
int darwin_statfs_path(const char *path, struct darwin_statfs *out) {
    struct statfs info;
    char found[PATH_MAX];
    int result = statfs(path, &info);
    if (result != 0 && errno == ENOENT && disc_path(path, found, sizeof(found))) {
        path = found;
        result = statfs(path, &info);
    }
    if (result != 0) return -1;
    statfs_to_darwin(&info, out, AT_FDCWD, path);
    // A path on a disc is on that disc's volume.
    struct perry_disc discs[PERRY_MAX_VOLUMES];
    int count = perry_discs(discs);
    for (int i = 0; i < count; i++) {
        size_t length = strlen(discs[i].mount);
        if (strncmp(path, discs[i].mount, length) != 0 || (path[length] != '\0' && path[length] != '/')) continue;
        describe_volume(&discs[i], out);
        break;
    }
    return 0;
}

int darwin_fstatfs(int fd, struct darwin_statfs *out) INODE64_SYMBOL(fstatfs);
int darwin_fstatfs(int fd, struct darwin_statfs *out) {
    struct statfs info;
    if (fstatfs(fd, &info) != 0) return -1;
    statfs_to_darwin(&info, out, fd, "");
    return 0;
}

// MARK: - Times and file system control

// Darwin's struct timeval: a long tv_sec and a 32-bit tv_usec.
struct darwin_file_timeval {
    long tv_sec;
    int32_t tv_usec;
};

int darwin_futimes(int fd, const struct darwin_file_timeval times[2]) DARWIN_SYMBOL(futimes);
int darwin_futimes(int fd, const struct darwin_file_timeval times[2]) {
    if (!times) return futimes(fd, NULL);
    struct timeval converted[2] = {
        { .tv_sec = times[0].tv_sec, .tv_usec = times[0].tv_usec },
        { .tv_sec = times[1].tv_sec, .tv_usec = times[1].tv_usec },
    };
    return futimes(fd, converted);
}

/// A file's access and modification times, or a symbolic link's own.
int darwin_lutimes(const char *path, const struct darwin_file_timeval times[2]) DARWIN_SYMBOL(lutimes);
int darwin_lutimes(const char *path, const struct darwin_file_timeval times[2]) {
    if (!times) return lutimes(path, NULL);
    struct timeval converted[2] = {
        { .tv_sec = times[0].tv_sec, .tv_usec = times[0].tv_usec },
        { .tv_sec = times[1].tv_sec, .tv_usec = times[1].tv_usec },
    };
    return lutimes(path, converted);
}

// Setting attributes by list: Finder info, flags and creation dates, which
// Linux files don't keep. The file must exist; then nothing changes.
int darwin_setattrlist(const char *path, void *list, void *buffer, size_t size, unsigned options) DARWIN_SYMBOL(setattrlist);
int darwin_setattrlist(const char *path, void *list, void *buffer, size_t size, unsigned options) {
    (void)list; (void)buffer; (void)size;
    // FSOPT_NOFOLLOW 1: the link itself.
    struct stat info;
    return (options & 1) ? lstat(path, &info) : stat(path, &info);
}

int darwin_fsetattrlist(int fd, void *list, void *buffer, size_t size, unsigned options) DARWIN_SYMBOL(fsetattrlist);
int darwin_fsetattrlist(int fd, void *list, void *buffer, size_t size, unsigned options) {
    (void)list; (void)buffer; (void)size; (void)options;
    struct stat info;
    return fstat(fd, &info);
}

// File flags (chflags). Of Darwin's, Linux's inode flags (FS_IOC_SETFLAGS,
// chattr's) have three: UF_NODUMP is FS_NODUMP_FL, UF_IMMUTABLE and
// SF_IMMUTABLE are FS_IMMUTABLE_FL, UF_APPEND and SF_APPEND are FS_APPEND_FL
// (Linux has one of each, which only a process with CAP_LINUX_IMMUTABLE may
// set or clear: EPERM otherwise). The rest (UF_HIDDEN, SF_ARCHIVED and the
// like) have no place on a Linux file: asking for one is ENOTSUP and changes
// nothing. A file system without inode flags holds none, so there taking
// them all away succeeds and giving any is ENOTSUP. The file is opened to
// reach its flags, so one its owner can't read is EACCES.
#ifndef FS_IOC_GETFLAGS
#define FS_IOC_GETFLAGS _IOR('f', 1, long)
#define FS_IOC_SETFLAGS _IOW('f', 2, long)
#endif
enum {
    DARWIN_UF_NODUMP = 0x1, DARWIN_UF_IMMUTABLE = 0x2, DARWIN_UF_APPEND = 0x4,
    DARWIN_SF_IMMUTABLE = 0x20000, DARWIN_SF_APPEND = 0x40000,
    LINUX_FS_IMMUTABLE_FL = 0x10, LINUX_FS_APPEND_FL = 0x20, LINUX_FS_NODUMP_FL = 0x40,
};

static int set_file_flags(int fd, uint32_t flags) {
    const uint32_t immutable = DARWIN_UF_IMMUTABLE | DARWIN_SF_IMMUTABLE, append = DARWIN_UF_APPEND | DARWIN_SF_APPEND;
    if (flags & ~(DARWIN_UF_NODUMP | immutable | append)) {
        errno = ENOTSUP;
        return -1;
    }
    const int kept = LINUX_FS_NODUMP_FL | LINUX_FS_IMMUTABLE_FL | LINUX_FS_APPEND_FL;
    int wanted = ((flags & DARWIN_UF_NODUMP) ? LINUX_FS_NODUMP_FL : 0) | ((flags & immutable) ? LINUX_FS_IMMUTABLE_FL : 0) |
                 ((flags & append) ? LINUX_FS_APPEND_FL : 0);
    int current = 0;
    if (ioctl(fd, FS_IOC_GETFLAGS, &current) != 0) {
        if (errno != ENOTTY && errno != ENOTSUP && errno != EINVAL)
            return -1;
        if (wanted) {
            errno = ENOTSUP;
            return -1;
        }
        return 0;
    }
    int changed = (current & ~kept) | wanted;
    return changed == current ? 0 : ioctl(fd, FS_IOC_SETFLAGS, &changed);
}

int darwin_chflags(const char *path, uint32_t flags) DARWIN_SYMBOL(chflags);
int darwin_chflags(const char *path, uint32_t flags) {
    int fd = open(path, O_RDONLY | O_NONBLOCK | O_NOCTTY | O_CLOEXEC);
    if (fd < 0)
        return -1;
    int result = set_file_flags(fd, flags);
    int error = errno;
    close(fd);
    errno = error;
    return result;
}

int darwin_fchflags(int fd, uint32_t flags) DARWIN_SYMBOL(fchflags);
int darwin_fchflags(int fd, uint32_t flags) { return set_file_flags(fd, flags); }

// quotactl(path, command, id, data): disk quotas, which Darwin keeps on a
// volume that has them turned on. Linux's name a block device and number
// their commands otherwise, and the volumes here have none for a program to
// use: ENOTSUP, as Darwin says for a volume without quotas, once the path
// is found.
int darwin_quotactl(const char *path, int command, int id, char *data) DARWIN_SYMBOL(quotactl);
int darwin_quotactl(const char *path, int command, int id, char *data) {
    (void)command, (void)id, (void)data;
    struct statfs64 info;
    if (statfs64(path, &info) != 0)
        return -1;
    errno = ENOTSUP;
    return -1;
}

// File system controls are HFS's and APFS's, which no Linux file system has.
int darwin_fsctl(const char *path, unsigned long request, void *data, unsigned options) DARWIN_SYMBOL(fsctl);
int darwin_fsctl(const char *path, unsigned long request, void *data, unsigned options) {
    (void)path; (void)request; (void)data; (void)options;
    errno = ENOTSUP;
    return -1;
}

// MARK: - The other *at functions

int darwin_unlinkat(int directory, const char *path, int flags) DARWIN_SYMBOL(unlinkat);
int darwin_unlinkat(int directory, const char *path, int flags) {
    return unlinkat(directory_to_linux(directory), path, at_flags_to_linux(flags));
}

int darwin_mkdirat(int directory, const char *path, mode_t mode) DARWIN_SYMBOL(mkdirat);
int darwin_mkdirat(int directory, const char *path, mode_t mode) {
    return mkdirat(directory_to_linux(directory), path, mode);
}

int darwin_mkfifoat(int directory, const char *path, mode_t mode) DARWIN_SYMBOL(mkfifoat);
int darwin_mkfifoat(int directory, const char *path, mode_t mode) {
    return mkfifoat(directory_to_linux(directory), path, mode);
}

int darwin_mkfifo(const char *path, mode_t mode) DARWIN_SYMBOL(mkfifo);
int darwin_mkfifo(const char *path, mode_t mode) { return mkfifo(path, mode); }

int darwin_renameat(int from_directory, const char *from, int to_directory, const char *to) DARWIN_SYMBOL(renameat);
int darwin_renameat(int from_directory, const char *from, int to_directory, const char *to) {
    return renameat(directory_to_linux(from_directory), from, directory_to_linux(to_directory), to);
}

// Pin the parent directory after resolving its path without following links.
// Linux renames the final directory entry itself, including a symbolic link.
static int open_rename_parent(int directory, const char *path, const char **leaf) {
    if (!path) { errno = EFAULT; return -1; }
    size_t length = strlen(path);
    if (!length) { errno = ENOENT; return -1; }
    while (length && path[length - 1] == '/') length--;
    if (!length) { errno = EBUSY; return -1; }
    size_t parent_length = length;
    while (parent_length && path[parent_length - 1] != '/') parent_length--;
    *leaf = path + parent_length;
    char parent[PATH_MAX];
    if (parent_length >= sizeof(parent)) { errno = ENAMETOOLONG; return -1; }
    if (parent_length) {
        memcpy(parent, path, parent_length);
        parent[parent_length] = '\0';
    } else {
        strcpy(parent, ".");
    }
    struct open_how how = {
        .flags = O_PATH | O_DIRECTORY | O_CLOEXEC,
        .resolve = RESOLVE_NO_SYMLINKS,
    };
    return (int)syscall(SYS_openat2, directory, parent, &how, sizeof(how));
}

int darwin_renameatx_np(int from_directory, const char *from, int to_directory, const char *to, unsigned flags)
    DARWIN_SYMBOL(renameatx_np);
int darwin_renameatx_np(int from_directory, const char *from, int to_directory, const char *to, unsigned flags) {
    enum {
        DARWIN_RENAME_SECLUDE = 0x1, DARWIN_RENAME_SWAP = 0x2, DARWIN_RENAME_EXCL = 0x4,
        DARWIN_RENAME_NOFOLLOW_ANY = 0x10, DARWIN_RENAME_RESOLVE_BENEATH = 0x20,
    };
    unsigned operation = flags & (DARWIN_RENAME_SWAP | DARWIN_RENAME_EXCL);
    if ((flags & ~(DARWIN_RENAME_SECLUDE | DARWIN_RENAME_SWAP | DARWIN_RENAME_EXCL |
                   DARWIN_RENAME_NOFOLLOW_ANY | DARWIN_RENAME_RESOLVE_BENEATH)) ||
        operation == (DARWIN_RENAME_SWAP | DARWIN_RENAME_EXCL)) {
        errno = EINVAL;
        return -1;
    }
    if (flags & (DARWIN_RENAME_SECLUDE | DARWIN_RENAME_RESOLVE_BENEATH)) {
        errno = ENOTSUP;
        return -1;
    }
    unsigned linux_flags = operation == DARWIN_RENAME_SWAP ? RENAME_EXCHANGE :
                           operation == DARWIN_RENAME_EXCL ? RENAME_NOREPLACE : 0;
    from_directory = directory_to_linux(from_directory);
    to_directory = directory_to_linux(to_directory);
    if (!(flags & DARWIN_RENAME_NOFOLLOW_ANY))
        return renameat2(from_directory, from, to_directory, to, linux_flags);
    int from_parent = open_rename_parent(from_directory, from, &from);
    if (from_parent < 0) return -1;
    int to_parent = open_rename_parent(to_directory, to, &to);
    int result = to_parent < 0 ? -1 : renameat2(from_parent, from, to_parent, to, linux_flags);
    int error = errno;
    if (to_parent >= 0) close(to_parent);
    close(from_parent);
    errno = error;
    return result;
}

int darwin_renamex_np(const char *from, const char *to, unsigned flags) DARWIN_SYMBOL(renamex_np);
int darwin_renamex_np(const char *from, const char *to, unsigned flags) {
    return darwin_renameatx_np(DARWIN_AT_FDCWD, from, DARWIN_AT_FDCWD, to, flags);
}

int darwin_faccessat(int directory, const char *path, int mode, int flags) DARWIN_SYMBOL(faccessat);
int darwin_faccessat(int directory, const char *path, int mode, int flags) {
    return faccessat(directory_to_linux(directory), path, mode, at_flags_to_linux(flags));
}

ssize_t darwin_readlinkat(int directory, const char *path, char *buffer, size_t size) DARWIN_SYMBOL(readlinkat);
ssize_t darwin_readlinkat(int directory, const char *path, char *buffer, size_t size) {
    return readlinkat(directory_to_linux(directory), path, buffer, size);
}

int darwin_symlinkat(const char *target, int directory, const char *path) DARWIN_SYMBOL(symlinkat);
int darwin_symlinkat(const char *target, int directory, const char *path) {
    return symlinkat(target, directory_to_linux(directory), path);
}

// A host that cannot change the link's own mode must report failure.
// Falling back to chmod would change the target instead.
int darwin_lchmod(const char *path, uint16_t mode) DARWIN_SYMBOL(lchmod);
int darwin_lchmod(const char *path, uint16_t mode) {
    return fchmodat(AT_FDCWD, path, mode, AT_SYMLINK_NOFOLLOW);
}

int darwin_fchmodat(int directory, const char *path, mode_t mode, int flags) DARWIN_SYMBOL(fchmodat);
int darwin_fchmodat(int directory, const char *path, mode_t mode, int flags) {
    return fchmodat(directory_to_linux(directory), path, mode, at_flags_to_linux(flags));
}

int darwin_linkat(int from_directory, const char *from, int to_directory, const char *to, int flags) DARWIN_SYMBOL(linkat);
int darwin_linkat(int from_directory, const char *from, int to_directory, const char *to, int flags) {
    return linkat(directory_to_linux(from_directory), from, directory_to_linux(to_directory), to, at_flags_to_linux(flags));
}

// realpath under its Darwin name for programs built for 10.5 and later.
char *darwin_realpath(const char *path, char *resolved) __asm__("_realpath$DARWIN_EXTSN")
    __attribute__((visibility("default"), used));
char *darwin_realpath(const char *path, char *resolved) {
    return realpath(path, resolved);
}

char *darwin_realpath_plain(const char *path, char *resolved) DARWIN_SYMBOL(realpath);
char *darwin_realpath_plain(const char *path, char *resolved) {
    return realpath(path, resolved);
}

// MARK: - Directories

struct darwin_dirent {
    uint64_t d_ino;
    uint64_t d_seekoff;
    uint16_t d_reclen;
    uint16_t d_namlen;
    uint8_t d_type;
    char d_name[1024];
};

_Static_assert(offsetof(struct darwin_dirent, d_name) == 21, "d_name is at 21 on Darwin");

#if LEGACY_INODES
// struct dirent before 64-bit inodes.
struct darwin_dirent32 {
    uint32_t d_ino;
    uint16_t d_reclen;
    uint8_t d_type;
    uint8_t d_namlen;
    char d_name[256];
};
_Static_assert(sizeof(struct darwin_dirent32) == 264, "struct dirent is 264 bytes before 64-bit inodes");
#endif

// A Darwin DIR: glibc's stream and the entry readdir returns.
typedef struct darwin_dir {
    DIR *dir;
    struct darwin_dirent entry;
#if LEGACY_INODES
    struct darwin_dirent32 entry32;
#endif
} darwin_dir;

static darwin_dir *wrap_dir(DIR *dir) {
    if (!dir)
        return NULL;
    darwin_dir *wrapped = calloc(1, sizeof(*wrapped));
    if (!wrapped) {
        closedir(dir);
        errno = ENOMEM;
        return NULL;
    }
    wrapped->dir = dir;
    return wrapped;
}

static void entry_to_darwin(const struct dirent *entry, struct darwin_dirent *out) {
    size_t length = strnlen(entry->d_name, sizeof(out->d_name) - 1);
    out->d_ino = entry->d_ino;
    out->d_seekoff = (uint64_t)entry->d_off;
    out->d_namlen = (uint16_t)length;
    out->d_type = entry->d_type;    // DT_* values agree
    memcpy(out->d_name, entry->d_name, length);
    out->d_name[length] = 0;
    // The record length Darwin's getdirentries reports: rounded to 4.
    out->d_reclen = (uint16_t)((offsetof(struct darwin_dirent, d_name) + length + 1 + 3) & ~3u);
}

static DIR *open_guest_directory(const char *path) {
    if (perry_path_hidden(path)) {
        errno = ENOENT;
        return NULL;
    }
    DIR *directory = opendir(path);
    char found[PATH_MAX];
    if (!directory && alternate_path(path, found, sizeof(found), false))
        directory = opendir(found);
    return directory;
}

darwin_dir *darwin_opendir(const char *path) DARWIN_SYMBOL(opendir);
darwin_dir *darwin_opendir(const char *path) {
    return wrap_dir(open_guest_directory(path));
}

/// libc's own opendir, with flags for union mounts' whiteouts and duplicate
/// entries (DTF_HIDEW, DTF_NODUP, DTF_REWIND), which Linux's directories
/// have none of: the directory opens as opendir opens it. Apps import it
/// weakly to check that libc's functions are unhooked.
darwin_dir *darwin___opendir2(const char *path, int flags) INODE64_SYMBOL(__opendir2);
darwin_dir *darwin___opendir2(const char *path, int flags) {
    (void)flags;
    return darwin_opendir(path);
}

darwin_dir *darwin_fdopendir(int fd) DARWIN_SYMBOL(fdopendir);
darwin_dir *darwin_fdopendir(int fd) {
    return wrap_dir(fdopendir(fd));
}

struct darwin_dirent *darwin_readdir(darwin_dir *dir) INODE64_SYMBOL(readdir);
struct darwin_dirent *darwin_readdir(darwin_dir *dir) {
    struct dirent *entry = readdir(dir->dir);
    if (!entry)
        return NULL;
    entry_to_darwin(entry, &dir->entry);
    return &dir->entry;
}

int darwin_readdir_r(darwin_dir *dir, struct darwin_dirent *entry, struct darwin_dirent **result) INODE64_SYMBOL(readdir_r);
int darwin_readdir_r(darwin_dir *dir, struct darwin_dirent *entry, struct darwin_dirent **result) {
    int saved = errno;
    errno = 0;
    struct dirent *found = readdir(dir->dir);
    int error = errno;
    errno = saved;
    if (!found) {
        *result = NULL;
        return perry_darwin_errno_from_linux(error);
    }
    entry_to_darwin(found, entry);
    *result = entry;
    return 0;
}

// A directory's entries, those `select` takes, each allocated on its own
// and sorted with `compare`, in an array the caller frees with them.
int darwin_scandir(const char *path, struct darwin_dirent ***list, int (*select)(const struct darwin_dirent *),
                   int (*compare)(const struct darwin_dirent **, const struct darwin_dirent **)) INODE64_SYMBOL(scandir);
int darwin_scandir(const char *path, struct darwin_dirent ***list, int (*select)(const struct darwin_dirent *),
                   int (*compare)(const struct darwin_dirent **, const struct darwin_dirent **)) {
    DIR *dir = open_guest_directory(path);
    if (!dir)
        return -1;
    struct darwin_dirent **entries = NULL;
    size_t count = 0, capacity = 0;
    struct dirent *found;
    while ((found = readdir(dir))) {
        struct darwin_dirent *entry = malloc(sizeof(*entry));
        if (!entry)
            goto failed;
        entry_to_darwin(found, entry);
        if (select && !select(entry)) {
            free(entry);
            continue;
        }
        if (count == capacity) {
            capacity = capacity ? capacity * 2 : 16;
            struct darwin_dirent **grown = realloc(entries, capacity * sizeof(*entries));
            if (!grown) {
                free(entry);
                goto failed;
            }
            entries = grown;
        }
        entries[count++] = entry;
    }
    closedir(dir);
    if (compare && count > 1)
        qsort(entries, count, sizeof(*entries), (int (*)(const void *, const void *))compare);
    *list = entries;
    return (int)count;

failed:
    for (size_t i = 0; i < count; i++)
        free(entries[i]);
    free(entries);
    closedir(dir);
    errno = ENOMEM;
    return -1;
}

int darwin_alphasort(const struct darwin_dirent **a, const struct darwin_dirent **b) INODE64_SYMBOL(alphasort);
int darwin_alphasort(const struct darwin_dirent **a, const struct darwin_dirent **b) {
    return strcoll((*a)->d_name, (*b)->d_name);
}

int darwin_closedir(darwin_dir *dir) DARWIN_SYMBOL(closedir);
int darwin_closedir(darwin_dir *dir) {
    int result = closedir(dir->dir);
    free(dir);
    return result;
}

void darwin_rewinddir(darwin_dir *dir) DARWIN_SYMBOL(rewinddir);
void darwin_rewinddir(darwin_dir *dir) {
    rewinddir(dir->dir);
}

long darwin_telldir(darwin_dir *dir) DARWIN_SYMBOL(telldir);
long darwin_telldir(darwin_dir *dir) {
    return telldir(dir->dir);
}

void darwin_seekdir(darwin_dir *dir, long position) DARWIN_SYMBOL(seekdir);
void darwin_seekdir(darwin_dir *dir, long position) {
    seekdir(dir->dir, position);
}

int darwin_dirfd(darwin_dir *dir) DARWIN_SYMBOL(dirfd);
int darwin_dirfd(darwin_dir *dir) {
    return dirfd(dir->dir);
}

// MARK: - copyfile

// copyfile(3)'s flags: ACL, stat, extended attributes, data. Linux files
// have no ACLs or extended attributes this copies; their permissions are
// the stat information, and the data is copied whole.
enum {
    DARWIN_COPYFILE_STAT = 1 << 1,
    DARWIN_COPYFILE_DATA = 1 << 3,
};

/// copyfile_state_t: what copyfile_state_get answers of the last copy.
typedef struct {
    off_t copied;
} copyfile_state;

void *darwin_copyfile_state_alloc(void) DARWIN_SYMBOL(copyfile_state_alloc);
void *darwin_copyfile_state_alloc(void) { return calloc(1, sizeof(copyfile_state)); }
int darwin_copyfile_state_free(void *state) DARWIN_SYMBOL(copyfile_state_free);
int darwin_copyfile_state_free(void *state) { free(state); return 0; }

// copyfile_state_get(state, flag, out): the bytes copied, which Rust's
// fs::copy returns. Nothing else is kept.
int darwin_copyfile_state_get(copyfile_state *state, uint32_t flag, void *out) DARWIN_SYMBOL(copyfile_state_get);
int darwin_copyfile_state_get(copyfile_state *state, uint32_t flag, void *out) {
    enum { DARWIN_COPYFILE_STATE_COPIED = 8 };
    if (!state || !out) {
        errno = EFAULT;
        return -1;
    }
    if (flag != DARWIN_COPYFILE_STATE_COPIED) {
        errno = EINVAL;
        return -1;
    }
    *(int64_t *)out = state->copied;
    return 0;
}

static int copy_file_data(int from, int to, copyfile_state *state, uint32_t flags) {
    if (state) state->copied = 0;
    if (flags & DARWIN_COPYFILE_DATA) {
        char buffer[65536];
        off_t offset = 0;
        for (;;) {
            ssize_t got = pread(from, buffer, sizeof(buffer), offset);
            if (got < 0) {
                if (errno == EINTR) continue;
                return -1;
            }
            if (got == 0) break;
            for (ssize_t done = 0; done < got;) {
                ssize_t put = pwrite(to, buffer + done, (size_t)(got - done), offset + done);
                if (put < 0) {
                    if (errno == EINTR) continue;
                    return -1;
                }
                done += put;
            }
            offset += got;
            if (state) state->copied = offset;
        }
        if (ftruncate(to, offset) != 0) return -1;
    }
    if (flags & DARWIN_COPYFILE_STAT) {
        struct stat info;
        if (fstat(from, &info) != 0 || fchmod(to, info.st_mode & 07777) != 0) return -1;
    }
    return 0;
}

// fcopyfile(from, to, state, flags): between open files, from their
// starts. Unity copies its cache files so.
int darwin_fcopyfile(int from, int to, void *state, uint32_t flags) DARWIN_SYMBOL(fcopyfile);
int darwin_fcopyfile(int from, int to, void *state, uint32_t flags) {
    return copy_file_data(from, to, state, flags);
}

// copyfile(from, to, state, flags): by path, making the destination.
int darwin_copyfile(const char *from, const char *to, void *state, uint32_t flags) DARWIN_SYMBOL(copyfile);
int darwin_copyfile(const char *from, const char *to, void *state, uint32_t flags) {
    if (!from || !to) {
        errno = EINVAL;
        return -1;
    }
    int in = open(from, O_RDONLY | O_CLOEXEC);
    if (in < 0) return -1;
    struct stat info;
    int out = fstat(in, &info) == 0 ? open(to, O_WRONLY | O_CREAT | O_CLOEXEC, info.st_mode & 0777) : -1;
    if (out < 0) {
        int saved = errno;
        close(in);
        errno = saved;
        return -1;
    }
    int result = copy_file_data(in, out, state, flags);
    int saved = errno;
    close(in);
    close(out);
    errno = saved;
    return result;
}

// fclonefileat(from, directory, to, flags): a copy that shares its blocks.
// Only APFS makes them; as on Darwin's other file systems, programs are
// told so and copy the data.
int darwin_fclonefileat(int from, int directory, const char *to, uint32_t flags) DARWIN_SYMBOL(fclonefileat);
int darwin_fclonefileat(int from, int directory, const char *to, uint32_t flags) {
    (void)from, (void)directory, (void)to, (void)flags;
    errno = ENOTSUP;
    return -1;
}

int darwin_chroot(const char *path) DARWIN_SYMBOL(chroot);
int darwin_chroot(const char *path) { return chroot(path); }

// MARK: - The transitional names

// The names from 10.5, with the layout of $INODE64. x86_64's libSystem has
// them too, and Go's syscall package calls them there.
int darwin_stat64(const char *path, struct darwin_stat *out) DARWIN_SYMBOL(stat64);
int darwin_stat64(const char *path, struct darwin_stat *out) { return darwin_stat(path, out); }
int darwin_lstat64(const char *path, struct darwin_stat *out) DARWIN_SYMBOL(lstat64);
int darwin_lstat64(const char *path, struct darwin_stat *out) { return darwin_lstat(path, out); }
int darwin_fstat64(int fd, struct darwin_stat *out) DARWIN_SYMBOL(fstat64);
int darwin_fstat64(int fd, struct darwin_stat *out) { return darwin_fstat(fd, out); }
int darwin_fstatat64(int directory, const char *path, struct darwin_stat *out, int flags) DARWIN_SYMBOL(fstatat64);
int darwin_fstatat64(int directory, const char *path, struct darwin_stat *out, int flags) {
    return darwin_fstatat(directory, path, out, flags);
}
int darwin_statfs64(const char *path, struct darwin_statfs *out) DARWIN_SYMBOL(statfs64);
int darwin_statfs64(const char *path, struct darwin_statfs *out) { return darwin_statfs_path(path, out); }
int darwin_fstatfs64(int fd, struct darwin_statfs *out) DARWIN_SYMBOL(fstatfs64);
int darwin_fstatfs64(int fd, struct darwin_statfs *out) { return darwin_fstatfs(fd, out); }

// MARK: - The layouts from before 64-bit inodes

// i386's, x86_64's and ppc's. Their longs and timespecs are the host's.
#if LEGACY_INODES
struct darwin_stat32 {
    int32_t st_dev;
    uint32_t st_ino;
    uint16_t st_mode;
    uint16_t st_nlink;
    uint32_t st_uid;
    uint32_t st_gid;
    int32_t st_rdev;
    struct timespec st_atimespec;
    struct timespec st_mtimespec;
    struct timespec st_ctimespec;
    int64_t st_size;
    int64_t st_blocks;
    int32_t st_blksize;
    uint32_t st_flags;
    uint32_t st_gen;
    int32_t st_lspare;
    int64_t st_qspare[2];
};
#if defined(__x86_64__)
_Static_assert(sizeof(struct darwin_stat32) == 120, "x86_64's struct stat is 120 bytes before 64-bit inodes");
_Static_assert(offsetof(struct darwin_stat32, st_size) == 72, "x86_64's st_size is at 72 before 64-bit inodes");
#else
_Static_assert(sizeof(struct darwin_stat32) == 96, "struct stat is 96 bytes before 64-bit inodes");
_Static_assert(offsetof(struct darwin_stat32, st_size) == 48, "st_size is at 48 before 64-bit inodes");
#endif

static int stat_to_32(int result, const struct darwin_stat *in, struct darwin_stat32 *out) {
    if (result != 0)
        return result;
    memset(out, 0, sizeof(*out));
    out->st_dev = in->st_dev;
    out->st_ino = (uint32_t)in->st_ino;
    out->st_mode = in->st_mode;
    out->st_nlink = in->st_nlink;
    out->st_uid = in->st_uid;
    out->st_gid = in->st_gid;
    out->st_rdev = in->st_rdev;
    out->st_atimespec = in->st_atimespec;
    out->st_mtimespec = in->st_mtimespec;
    out->st_ctimespec = in->st_ctimespec;
    out->st_size = in->st_size;
    out->st_blocks = in->st_blocks;
    out->st_blksize = in->st_blksize;
    return 0;
}

int darwin_stat32(const char *path, struct darwin_stat32 *out) DARWIN_SYMBOL(stat);
int darwin_stat32(const char *path, struct darwin_stat32 *out) {
    struct darwin_stat info;
    return stat_to_32(darwin_stat(path, &info), &info, out);
}

int darwin_lstat32(const char *path, struct darwin_stat32 *out) DARWIN_SYMBOL(lstat);
int darwin_lstat32(const char *path, struct darwin_stat32 *out) {
    struct darwin_stat info;
    return stat_to_32(darwin_lstat(path, &info), &info, out);
}

int darwin_fstat32(int fd, struct darwin_stat32 *out) DARWIN_SYMBOL(fstat);
int darwin_fstat32(int fd, struct darwin_stat32 *out) {
    struct darwin_stat info;
    return stat_to_32(darwin_fstat(fd, &info), &info, out);
}

struct darwin_statfs32 {
    int16_t f_otype;
    int16_t f_oflags;
    long f_bsize;
    long f_iosize;
    long f_blocks;
    long f_bfree;
    long f_bavail;
    long f_files;
    long f_ffree;
    int32_t f_fsid[2];
    uint32_t f_owner;
    int16_t f_reserved1;
    int16_t f_type;
    long f_flags;
    long f_reserved2[2];
    char f_fstypename[15];
    char f_mntonname[90];
    char f_mntfromname[90];
    char f_reserved3;
    long f_reserved4[4];
};
#if defined(__x86_64__)
_Static_assert(sizeof(struct darwin_statfs32) == 336, "x86_64's struct statfs is 336 bytes before 64-bit inodes");
#else
_Static_assert(sizeof(struct darwin_statfs32) == 272, "struct statfs is 272 bytes before 64-bit inodes");
#endif

// A count too large for a long is scaled by a larger block size, so that
// free space still reads correctly; these programs expect a local HFS volume.
static int statfs_to_32(int result, const struct darwin_statfs *in, struct darwin_statfs32 *out) {
    if (result != 0)
        return result;
    memset(out, 0, sizeof(*out));
    uint64_t blocks = in->f_blocks, free_blocks = in->f_bfree, available = in->f_bavail;
    uint32_t block_size = in->f_bsize;
    while (blocks > LONG_MAX && block_size < 0x40000000u) {
        blocks /= 2; free_blocks /= 2; available /= 2; block_size *= 2;
    }
    out->f_bsize = (long)block_size;
    out->f_iosize = in->f_iosize;
    out->f_blocks = blocks > LONG_MAX ? LONG_MAX : (long)blocks;
    out->f_bfree = free_blocks > LONG_MAX ? LONG_MAX : (long)free_blocks;
    out->f_bavail = available > LONG_MAX ? LONG_MAX : (long)available;
    out->f_files = in->f_files > LONG_MAX ? LONG_MAX : (long)in->f_files;
    out->f_ffree = in->f_ffree > LONG_MAX ? LONG_MAX : (long)in->f_ffree;
    out->f_fsid[0] = in->f_fsid[0];
    out->f_fsid[1] = in->f_fsid[1];
    out->f_type = 17;
    out->f_flags = (long)in->f_flags;
    strcpy(out->f_fstypename, "hfs");
    // The old structure's names are 90 bytes.
    snprintf(out->f_mntonname, sizeof(out->f_mntonname), "%s", in->f_mntonname);
    snprintf(out->f_mntfromname, sizeof(out->f_mntfromname), "%s", in->f_mntfromname);
    return 0;
}

int darwin_statfs32_path(const char *path, struct darwin_statfs32 *out) DARWIN_SYMBOL(statfs);
int darwin_statfs32_path(const char *path, struct darwin_statfs32 *out) {
    struct darwin_statfs info;
    return statfs_to_32(darwin_statfs_path(path, &info), &info, out);
}

int darwin_fstatfs32(int fd, struct darwin_statfs32 *out) DARWIN_SYMBOL(fstatfs);
int darwin_fstatfs32(int fd, struct darwin_statfs32 *out) {
    struct darwin_statfs info;
    return statfs_to_32(darwin_fstatfs(fd, &info), &info, out);
}

int darwin_getmntinfo32(struct darwin_statfs32 **out, int flags) DARWIN_SYMBOL(getmntinfo);
int darwin_getmntinfo32(struct darwin_statfs32 **out, int flags) {
    (void)flags;
    static struct darwin_statfs32 volumes[1 + PERRY_MAX_VOLUMES];
    struct darwin_statfs info[1 + PERRY_MAX_VOLUMES];
    if (!out) return 0;
    int count = mounted(info);
    for (int i = 0; i < count; i++) {
        statfs_to_32(0, &info[i], &volumes[i]);
        if (i > 0) strcpy(volumes[i].f_fstypename, "cd9660");
        DISC_TRACE("getmntinfo: %s on %s", volumes[i].f_mntfromname, volumes[i].f_mntonname);
    }
    *out = volumes;
    return count;
}

// getfsstat in the layout before 64-bit inodes, which Mac OS X 10.5's
// programs ask for: how many there are with no buffer, else as many as fit.
int darwin_getfsstat32(struct darwin_statfs32 *out, int size, int mode) DARWIN_SYMBOL(getfsstat);
int darwin_getfsstat32(struct darwin_statfs32 *out, int size, int mode) {
    (void)mode;
    struct darwin_statfs info[1 + PERRY_MAX_VOLUMES];
    int count = mounted(info);
    if (!out) return count;
    if (size < 0) {
        errno = EINVAL;
        return -1;
    }
    int room = size / (int)sizeof(*out);
    if (count > room) count = room;
    for (int i = 0; i < count; i++) {
        statfs_to_32(0, &info[i], &out[i]);
        if (i > 0) strcpy(out[i].f_fstypename, "cd9660");
    }
    return count;
}

// Names longer than the old d_name are cut short; Linux allows 255 bytes, as
// the old layout does, so none are.
static void entry_to_32(const struct dirent *entry, struct darwin_dirent32 *out) {
    size_t length = strnlen(entry->d_name, sizeof(out->d_name) - 1);
    out->d_ino = (uint32_t)entry->d_ino;
    out->d_type = entry->d_type;
    out->d_namlen = (uint8_t)length;
    memcpy(out->d_name, entry->d_name, length);
    out->d_name[length] = 0;
    out->d_reclen = (uint16_t)((offsetof(struct darwin_dirent32, d_name) + length + 1 + 3) & ~3u);
}

int darwin_getdirentries(int fd, char *buffer, int size, long *base) DARWIN_SYMBOL(getdirentries);
int darwin_getdirentries(int fd, char *buffer, int size, long *base) {
    if (!buffer || size <= 0) {
        errno = EINVAL;
        return -1;
    }
    off64_t start = lseek64(fd, 0, SEEK_CUR);
    if (start < 0) return -1;

    _Alignas(struct dirent64) char entries[4096];
    long count = syscall(SYS_getdents64, fd, entries, sizeof entries);
    if (count < 0) return -1;

    int written = 0;
    off64_t resume = start;
    for (long offset = 0; offset < count;) {
        const struct dirent64 *entry = (const void *)(entries + offset);
        struct darwin_dirent32 converted = {0};
        size_t length = strnlen(entry->d_name, sizeof converted.d_name - 1);
        converted.d_ino = (uint32_t)entry->d_ino;
        converted.d_namlen = (uint8_t)length;
        converted.d_type = entry->d_type;
        converted.d_reclen = (uint16_t)((offsetof(struct darwin_dirent32, d_name) + length + 4) & ~3u);
        if (converted.d_reclen > size - written) {
            if (lseek64(fd, resume, SEEK_SET) < 0) return -1;
            if (written == 0) {
                errno = EINVAL;
                return -1;
            }
            break;
        }
        memcpy(converted.d_name, entry->d_name, length);
        memcpy(buffer + written, &converted, converted.d_reclen);
        written += converted.d_reclen;
        resume = entry->d_off;
        offset += entry->d_reclen;
    }
    if (base) *base = (long)start;
    return written;
}

struct darwin_dirent32 *darwin_readdir32(darwin_dir *dir) DARWIN_SYMBOL(readdir);
struct darwin_dirent32 *darwin_readdir32(darwin_dir *dir) {
    struct dirent *entry = readdir(dir->dir);
    if (!entry)
        return NULL;
    entry_to_32(entry, &dir->entry32);
    return &dir->entry32;
}

int darwin_readdir32_r(darwin_dir *dir, struct darwin_dirent32 *entry, struct darwin_dirent32 **result) DARWIN_SYMBOL(readdir_r);
int darwin_readdir32_r(darwin_dir *dir, struct darwin_dirent32 *entry, struct darwin_dirent32 **result) {
    int saved = errno;
    errno = 0;
    struct dirent *found = readdir(dir->dir);
    int error = errno;
    errno = saved;
    if (!found) {
        *result = NULL;
        return perry_darwin_errno_from_linux(error);
    }
    entry_to_32(found, entry);
    *result = entry;
    return 0;
}

int darwin_scandir32(const char *path, struct darwin_dirent32 ***list, int (*select)(const struct darwin_dirent32 *),
                     int (*compare)(const struct darwin_dirent32 **, const struct darwin_dirent32 **)) DARWIN_SYMBOL(scandir);
int darwin_scandir32(const char *path, struct darwin_dirent32 ***list, int (*select)(const struct darwin_dirent32 *),
                     int (*compare)(const struct darwin_dirent32 **, const struct darwin_dirent32 **)) {
    DIR *dir = open_guest_directory(path);
    if (!dir)
        return -1;
    struct darwin_dirent32 **entries = NULL;
    size_t count = 0, capacity = 0;
    struct dirent *found;
    while ((found = readdir(dir))) {
        struct darwin_dirent32 *entry = malloc(sizeof(*entry));
        if (!entry)
            goto failed;
        entry_to_32(found, entry);
        if (select && !select(entry)) {
            free(entry);
            continue;
        }
        if (count == capacity) {
            capacity = capacity ? capacity * 2 : 16;
            struct darwin_dirent32 **grown = realloc(entries, capacity * sizeof(*entries));
            if (!grown) {
                free(entry);
                goto failed;
            }
            entries = grown;
        }
        entries[count++] = entry;
    }
    closedir(dir);
    if (compare && count > 1)
        qsort(entries, count, sizeof(*entries), (int (*)(const void *, const void *))compare);
    *list = entries;
    return (int)count;

failed:
    for (size_t i = 0; i < count; i++)
        free(entries[i]);
    free(entries);
    closedir(dir);
    errno = ENOMEM;
    return -1;
}

int darwin_alphasort32(const struct darwin_dirent32 **a, const struct darwin_dirent32 **b) DARWIN_SYMBOL(alphasort);
int darwin_alphasort32(const struct darwin_dirent32 **a, const struct darwin_dirent32 **b) {
    return strcoll((*a)->d_name, (*b)->d_name);
}
#endif

// MARK: - <sysdir.h>

// The standard directories, one after another: here the user's only, as
// paths from the home directory ("~/Library/Caches") that the caller
// expands. The state is the directory asked for and how far the
// enumeration is; zero ends it.
typedef unsigned int darwin_sysdir_state;

darwin_sysdir_state darwin_sysdir_start_search_path_enumeration(int directory, int domains)
    DARWIN_SYMBOL(sysdir_start_search_path_enumeration);
darwin_sysdir_state darwin_sysdir_start_search_path_enumeration(int directory, int domains) {
    // SYSDIR_DOMAIN_MASK_USER is 1.
    return (domains & 1) ? ((unsigned)directory << 8) | 1 : 0;
}

darwin_sysdir_state darwin_sysdir_start_search_path_enumeration_private(int directory, int domains)
    DARWIN_SYMBOL(sysdir_start_search_path_enumeration_private);
darwin_sysdir_state darwin_sysdir_start_search_path_enumeration_private(int directory, int domains) {
    return darwin_sysdir_start_search_path_enumeration(directory, domains);
}

static const char *sysdir_user_path(int directory) {
    switch (directory) {
        case 1: case 100: return "~/Applications";
        case 5: case 101: return "~/Library";
        case 7: return "~";
        case 9: return "~/Documents";
        case 11: return "~/Library/Autosave Information";
        case 12: return "~/Desktop";
        case 13: return "~/Library/Caches";
        case 14: return "~/Library/Application Support";
        case 15: return "~/Downloads";
        case 16: return "~/Library/Input Methods";
        case 17: return "~/Movies";
        case 18: return "~/Music";
        case 19: return "~/Pictures";
        case 21: return "~/Public";
        case 22: return "~/Library/PreferencePanes";
        default: return NULL;
    }
}

darwin_sysdir_state darwin_sysdir_get_next_search_path_enumeration(darwin_sysdir_state state, char *path)
    DARWIN_SYMBOL(sysdir_get_next_search_path_enumeration);
darwin_sysdir_state darwin_sysdir_get_next_search_path_enumeration(darwin_sysdir_state state, char *path) {
    if ((state & 0xff) != 1) return 0;
    const char *found = sysdir_user_path((int)(state >> 8));
    if (found == NULL || path == NULL) return 0;
    // The caller's buffer holds PATH_MAX (1024) bytes.
    strncpy(path, found, 1023);
    path[1023] = '\0';
    return (state & ~0xffu) | 2;
}

// MARK: - Shared memory

/// A shared memory object's name for glibc: one slash, then the rest
/// without any (glibc's names are files in /dev/shm).
static void shared_memory_name(const char *name, char *out, size_t size) {
    while (*name == '/') name++;
    snprintf(out, size, "/%s", name);
    for (char *c = out + 1; *c; c++)
        if (*c == '/') *c = '_';
}

// shm_open(name, flags, mode): glibc's, with Darwin's open flags. Its mode,
// passed variadically, is an int in the third argument's place on every
// architecture Perry runs.
int darwin_shm_open(const char *name, int flags, int mode) DARWIN_SYMBOL(shm_open);
int darwin_shm_open(const char *name, int flags, int mode) {
    if (!name) { errno = EINVAL; return -1; }
    char path[256];
    shared_memory_name(name, path, sizeof path);
    int linux_flags = open_flags_to_linux(flags);
    return shm_open(path, linux_flags, linux_flags & O_CREAT ? (mode_t)mode : 0);
}

// tempnam(dir, prefix): a new file name, malloc'd, in $TMPDIR as Darwin
// prefers it, else the directory given, else /tmp; up to five characters of
// the prefix and six random ones. Made with mkstemp, so the name is free
// when it's returned.
char *darwin_tempnam(const char *dir, const char *prefix) DARWIN_SYMBOL(tempnam);
char *darwin_tempnam(const char *dir, const char *prefix) {
    const char *candidates[] = { getenv("TMPDIR"), dir, P_tmpdir, "/tmp" };
    for (size_t i = 0; i < sizeof candidates / sizeof *candidates; i++) {
        const char *directory = candidates[i];
        struct stat status;
        if (!directory || !*directory || stat(directory, &status) != 0 || !S_ISDIR(status.st_mode)) continue;
        size_t length = strlen(directory);
        const char *separator = directory[length - 1] == '/' ? "" : "/";
        char *path = NULL;
        if (asprintf(&path, "%s%s%.5sXXXXXX", directory, separator, prefix ? prefix : "") < 0) return NULL;
        int fd = mkstemp(path);
        if (fd < 0) { free(path); continue; }
        close(fd);
        unlink(path);
        return path;
    }
    errno = ENOENT;
    return NULL;
}

int darwin_shm_unlink(const char *name) DARWIN_SYMBOL(shm_unlink);
int darwin_shm_unlink(const char *name) {
    if (!name) { errno = EINVAL; return -1; }
    char path[256];
    shared_memory_name(name, path, sizeof path);
    return shm_unlink(path);
}

// Darwin uses -1/-2 for UTIME_NOW/UTIME_OMIT and -2 for AT_FDCWD.
struct darwin_file_time { long seconds; long nanoseconds; };
int darwin_utimensat(int fd, const char *path, const struct darwin_file_time times[2], int flags)
    DARWIN_SYMBOL(utimensat);
int darwin_utimensat(int fd, const char *path, const struct darwin_file_time times[2], int flags) {
    if (flags & ~DARWIN_AT_SYMLINK_NOFOLLOW) { errno = EINVAL; return -1; }
    struct timespec converted[2];
    if (times) {
        for (int i = 0; i < 2; i++) {
            converted[i].tv_sec = times[i].seconds;
            converted[i].tv_nsec = times[i].nanoseconds == -1 ? UTIME_NOW :
                                   times[i].nanoseconds == -2 ? UTIME_OMIT : times[i].nanoseconds;
        }
    }
    return utimensat(directory_to_linux(fd), path, times ? converted : NULL, at_flags_to_linux(flags));
}

int darwin_futimens(int fd, const struct darwin_file_time times[2]) DARWIN_SYMBOL(futimens);
int darwin_futimens(int fd, const struct darwin_file_time times[2]) {
    struct timespec converted[2];
    if (times) {
        for (int i = 0; i < 2; i++) {
            converted[i].tv_sec = times[i].seconds;
            converted[i].tv_nsec = times[i].nanoseconds == -1 ? UTIME_NOW :
                                   times[i].nanoseconds == -2 ? UTIME_OMIT : times[i].nanoseconds;
        }
    }
    return futimens(fd, times ? converted : NULL);
}

// change_fdguard_np guards a descriptor against being closed or passed on by
// code that does not hold the guard. Linux has no guards, so none is set.
int darwin_change_fdguard_np(int fd, const uint64_t *guard, unsigned flags, const uint64_t *new_guard, unsigned new_flags,
                             int *descriptor_flags) DARWIN_SYMBOL(change_fdguard_np);
int darwin_change_fdguard_np(int fd, const uint64_t *guard, unsigned flags, const uint64_t *new_guard, unsigned new_flags,
                             int *descriptor_flags) {
    (void)guard, (void)flags, (void)new_guard, (void)new_flags, (void)descriptor_flags;
    return fcntl(fd, F_GETFD) < 0 ? -1 : 0;
}

// Closes a guarded descriptor: with no guards set, it is just closed.
int darwin_guarded_close_np(int fd, const uint64_t *guard) DARWIN_SYMBOL(guarded_close_np);
int darwin_guarded_close_np(int fd, const uint64_t *guard) {
    (void)guard;
    return close(fd);
}

// Darwin's tmpnam accepts either an L_tmpnam (1024 byte) caller buffer or
// NULL for internal storage. Like tempnam, this leaves no file behind.
char *darwin_tmpnam(char *buffer) DARWIN_SYMBOL(tmpnam);
char *darwin_tmpnam(char *buffer) {
    static _Thread_local char path[1024];
    char *name = darwin_tempnam(NULL, "tmp");
    if (!name) return NULL;
    if (strlen(name) >= sizeof path) {
        free(name);
        errno = ENAMETOOLONG;
        return NULL;
    }
    char *result = strcpy(buffer ? buffer : path, name);
    free(name);
    return result;
}

// Map Darwin disk policy hints to the Linux task's I/O class. Linux
// children inherit their creator's priority. Never change a host process
// group, which can include the program that launched Perry.
int darwin_getiopolicy_np(int type, int scope) DARWIN_SYMBOL(getiopolicy_np);
int darwin_getiopolicy_np(int type, int scope) {
    if (type != 0 || (scope != 0 && scope != 1)) {
        errno = EINVAL;
        return -1;
    }
#ifdef SYS_ioprio_get
    int priority = (int)syscall(SYS_ioprio_get, IOPRIO_WHO_PROCESS, scope ? 0 : getpid());
    if (priority < 0) return -1;
    switch (IOPRIO_PRIO_CLASS(priority)) {
    case IOPRIO_CLASS_NONE: return 0;
    case IOPRIO_CLASS_IDLE: return 3;
    case IOPRIO_CLASS_BE: return IOPRIO_PRIO_DATA(priority) == 7 ? 2 : 1;
    default: return 1;
    }
#else
    errno = ENOTSUP;
    return -1;
#endif
}

int darwin_setiopolicy_np(int type, int scope, int policy) DARWIN_SYMBOL(setiopolicy_np);
int darwin_setiopolicy_np(int type, int scope, int policy) {
    if (type != 0 || (scope != 0 && scope != 1) || policy < 0 || policy > 3) {
        errno = EINVAL;
        return -1;
    }
#ifdef SYS_ioprio_set
    int priority = 0;
    if (policy == 1) priority = IOPRIO_PRIO_VALUE(IOPRIO_CLASS_BE, 4);
    if (policy == 2) priority = IOPRIO_PRIO_VALUE(IOPRIO_CLASS_BE, 7);
    if (policy == 3) priority = IOPRIO_PRIO_VALUE(IOPRIO_CLASS_IDLE, 0);
    return (int)syscall(SYS_ioprio_set, IOPRIO_WHO_PROCESS, scope ? 0 : getpid(), priority);
#else
    errno = ENOTSUP;
    return -1;
#endif
}
