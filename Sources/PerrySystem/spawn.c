// posix_spawn and its file actions and attributes. Darwin's
// posix_spawn_file_actions_t and posix_spawnattr_t are a pointer each, to
// an object the init functions make; here that object is glibc's. The
// flags both systems have (reset IDs, set the process group, set signals'
// defaults, set the signal mask, start a session) are kept. Darwin's
// own flags (set exec, start suspended, close on exec by default) are
// not. Signal sets are renumbered. A Mac program to spawn, or to exec,
// runs under Perry, as this one does.

#define _GNU_SOURCE
#include "PerrySystem.h"

#include <errno.h>
#include <signal.h>
#include <spawn.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <fcntl.h>
#include <dirent.h>
#include <pwd.h>
#include <sys/stat.h>
#include <unistd.h>

int perry_signal_to_linux(int signal);
int perry_open_flags_to_linux(int flags);

static void sigset_from_darwin(sigset_t *set, const uint32_t *darwin) {
    sigemptyset(set);
    if (!darwin) return;
    for (int signal = 1; signal <= 31; signal++)
        if (*darwin & (1u << (signal - 1)) && perry_signal_to_linux(signal) > 0)
            sigaddset(set, perry_signal_to_linux(signal));
}

// MARK: - File actions

int darwin_posix_spawn_file_actions_init(void **actions) DARWIN_SYMBOL(posix_spawn_file_actions_init);
int darwin_posix_spawn_file_actions_init(void **actions) {
    posix_spawn_file_actions_t *made = malloc(sizeof *made);
    if (!made) return ENOMEM;
    int status = posix_spawn_file_actions_init(made);
    if (status) {
        free(made);
        return status;
    }
    *actions = made;
    return 0;
}

int darwin_posix_spawn_file_actions_destroy(void **actions) DARWIN_SYMBOL(posix_spawn_file_actions_destroy);
int darwin_posix_spawn_file_actions_destroy(void **actions) {
    if (!actions || !*actions) return EINVAL;
    posix_spawn_file_actions_destroy(*actions);
    free(*actions);
    *actions = NULL;
    return 0;
}

int darwin_posix_spawn_file_actions_adddup2(void **actions, int fd, int target) DARWIN_SYMBOL(posix_spawn_file_actions_adddup2);
int darwin_posix_spawn_file_actions_adddup2(void **actions, int fd, int target) {
    return actions && *actions ? posix_spawn_file_actions_adddup2(*actions, fd, target) : EINVAL;
}

int darwin_posix_spawn_file_actions_addclose(void **actions, int fd) DARWIN_SYMBOL(posix_spawn_file_actions_addclose);
int darwin_posix_spawn_file_actions_addclose(void **actions, int fd) {
    return actions && *actions ? posix_spawn_file_actions_addclose(*actions, fd) : EINVAL;
}

int darwin_posix_spawn_file_actions_addopen(void **actions, int fd, const char *path, int flags, mode_t mode)
    DARWIN_SYMBOL(posix_spawn_file_actions_addopen);
int darwin_posix_spawn_file_actions_addopen(void **actions, int fd, const char *path, int flags, mode_t mode) {
    return actions && *actions ? posix_spawn_file_actions_addopen(*actions, fd, path, perry_open_flags_to_linux(flags), mode) : EINVAL;
}

// Record the directory change in sequence with opens and other actions.
// Resolving a relative path here would use the parent's working directory.
int darwin_posix_spawn_file_actions_addchdir_np(void **actions, const char *path)
    DARWIN_SYMBOL(posix_spawn_file_actions_addchdir_np);
int darwin_posix_spawn_file_actions_addchdir_np(void **actions, const char *path) {
    if (!actions || !*actions || !path) return EINVAL;
#if defined(__ANDROID__) && __ANDROID_API__ < 34
    return ENOTSUP;
#else
    return posix_spawn_file_actions_addchdir_np(*actions, path);
#endif
}

int darwin_posix_spawn_file_actions_addinherit_np(void **actions, int fd) DARWIN_SYMBOL(posix_spawn_file_actions_addinherit_np);
int darwin_posix_spawn_file_actions_addinherit_np(void **actions, int fd) {
    (void)actions; (void)fd;
    return 0;   // descriptors are inherited unless closed on exec
}

// MARK: - Attributes

int darwin_posix_spawnattr_init(void **attributes) DARWIN_SYMBOL(posix_spawnattr_init);
int darwin_posix_spawnattr_init(void **attributes) {
    posix_spawnattr_t *made = malloc(sizeof *made);
    if (!made) return ENOMEM;
    int status = posix_spawnattr_init(made);
    if (status) {
        free(made);
        return status;
    }
    *attributes = made;
    return 0;
}

int darwin_posix_spawnattr_destroy(void **attributes) DARWIN_SYMBOL(posix_spawnattr_destroy);
int darwin_posix_spawnattr_destroy(void **attributes) {
    if (!attributes || !*attributes) return EINVAL;
    posix_spawnattr_destroy(*attributes);
    free(*attributes);
    *attributes = NULL;
    return 0;
}

// POSIX_SPAWN_RESETIDS 1, SETPGROUP 2, SETSIGDEF 4, SETSIGMASK 8 are both
// systems'. Translate SETSID explicitly in both directions. Darwin's
// SETEXEC (0x40) would otherwise select glibc's USEVFORK, and
// START_SUSPENDED (0x80) would start a session on glibc.
#define DARWIN_SPAWN_SETSID 0x0400
int darwin_posix_spawnattr_setflags(void **attributes, short flags) DARWIN_SYMBOL(posix_spawnattr_setflags);
int darwin_posix_spawnattr_setflags(void **attributes, short flags) {
    if (!attributes || !*attributes) return EINVAL;
    short native = flags & 0x0f;
    if (flags & DARWIN_SPAWN_SETSID) {
#ifdef POSIX_SPAWN_SETSID
        native |= POSIX_SPAWN_SETSID;
#else
        return ENOTSUP;
#endif
    }
    return posix_spawnattr_setflags(*attributes, native);
}

int darwin_posix_spawnattr_getflags(void **attributes, short *flags) DARWIN_SYMBOL(posix_spawnattr_getflags);
int darwin_posix_spawnattr_getflags(void **attributes, short *flags) {
    if (!attributes || !*attributes || !flags) return EINVAL;
    short native;
    int status = posix_spawnattr_getflags(*attributes, &native);
    if (status) return status;
    *flags = native & 0x0f;
#ifdef POSIX_SPAWN_SETSID
    if (native & POSIX_SPAWN_SETSID) *flags |= DARWIN_SPAWN_SETSID;
#endif
    return 0;
}

int darwin_posix_spawnattr_setpgroup(void **attributes, pid_t group) DARWIN_SYMBOL(posix_spawnattr_setpgroup);
int darwin_posix_spawnattr_setpgroup(void **attributes, pid_t group) {
    return attributes && *attributes ? posix_spawnattr_setpgroup(*attributes, group) : EINVAL;
}

int darwin_posix_spawnattr_setsigmask(void **attributes, const uint32_t *mask) DARWIN_SYMBOL(posix_spawnattr_setsigmask);
int darwin_posix_spawnattr_setsigmask(void **attributes, const uint32_t *mask) {
    if (!attributes || !*attributes) return EINVAL;
    sigset_t set;
    sigset_from_darwin(&set, mask);
    return posix_spawnattr_setsigmask(*attributes, &set);
}

int darwin_posix_spawnattr_setsigdefault(void **attributes, const uint32_t *signals) DARWIN_SYMBOL(posix_spawnattr_setsigdefault);
int darwin_posix_spawnattr_setsigdefault(void **attributes, const uint32_t *signals) {
    if (!attributes || !*attributes) return EINVAL;
    sigset_t set;
    sigset_from_darwin(&set, signals);
    return posix_spawnattr_setsigdefault(*attributes, &set);
}

// Which processor types a child may run: one, here.
int darwin_posix_spawnattr_setbinpref_np(void **attributes, size_t count, const int *types, size_t *copied)
    DARWIN_SYMBOL(posix_spawnattr_setbinpref_np);
int darwin_posix_spawnattr_setbinpref_np(void **attributes, size_t count, const int *types, size_t *copied) {
    (void)attributes; (void)types;
    if (copied) *copied = count;
    return 0;
}

// The code signing monitor's flags for a child (CSM_ALLOW_INVALID_CODE_PAGES
// for one that makes code): there is no code signing to set them for.
int darwin_posix_spawnattr_set_csm_np(void **attributes, uint32_t flags) DARWIN_SYMBOL(posix_spawnattr_set_csm_np);
int darwin_posix_spawnattr_set_csm_np(void **attributes, uint32_t flags) {
    (void)attributes; (void)flags;
    return 0;
}

// MARK: - Spawning

// Whether the file at `path` is a Mach-O executable (thin or universal).
static int is_macho(const char *path) {
    int fd = open(path, O_RDONLY | O_CLOEXEC);
    if (fd < 0) return 0;
    uint32_t magic = 0;
    ssize_t count = read(fd, &magic, sizeof magic);
    close(fd);
    if (count != sizeof magic) return 0;
    return magic == 0xfeedface || magic == 0xfeedfacf || magic == 0xcefaedfe || magic == 0xcffaedfe
        || magic == 0xcafebabe || magic == 0xbebafeca;
}

// The program's path for `name`, searching PATH when it has no slash.
static char *resolve(const char *name, int search) {
    if (!search || strchr(name, '/')) return strdup(name);
    const char *path = getenv("PATH");
    if (!path) path = "/usr/bin:/bin";
    char *copy = strdup(path), *saved = NULL;
    for (char *dir = strtok_r(copy, ":", &saved); dir; dir = strtok_r(NULL, ":", &saved)) {
        size_t length = strlen(dir) + strlen(name) + 2;
        char *candidate = malloc(length);
        snprintf(candidate, length, "%s/%s", dir, name);
        if (access(candidate, X_OK) == 0) {
            free(copy);
            return candidate;
        }
        free(candidate);
    }
    free(copy);
    return strdup(name);
}

// Perry's own path, and an argument list that has it run `path` with
// `argv`'s arguments after the first: perry <path> <arguments>.
static char **loader_arguments(const char *path, char *const argv[], char *loader, size_t size) {
    ssize_t length = readlink("/proc/self/exe", loader, size - 1);
    if (length <= 0) return NULL;
    loader[length] = 0;
    size_t count = 0;
    while (argv && argv[count]) count++;
    char **arguments = calloc(count + 3, sizeof *arguments);
    if (!arguments) return NULL;
    arguments[0] = loader;
    arguments[1] = (char *)path;
    for (size_t index = 1; index < count; index++) arguments[index + 1] = argv[index];
    return arguments;
}

// The environment of a Linux program a Mac program starts: envp with
// PERRY_LOADER naming perry, and libPerryExecShim.so (beside perry) first in
// LD_PRELOAD, so that the Mac programs it runs in turn (a shell running
// Xcode's compiler) run under perry too. NULL, for envp as it is, when the
// shim isn't there. Its last two entries are its own, which
// free_environment frees.
// perry's path and libPerryExecShim.so's beside it; false if the shim
// isn't there.
static int shim_paths(char *loader, size_t loader_size, char *shim, size_t shim_size) {
    ssize_t length = readlink("/proc/self/exe", loader, loader_size - 1);
    if (length <= 0) return 0;
    loader[length] = 0;
    char *slash = strrchr(loader, '/');
    if (!slash) return 0;
    snprintf(shim, shim_size, "%.*s/libPerryExecShim.so", (int)(slash - loader), loader);
    return access(shim, R_OK) == 0;
}

// The same in perry's own environment, once, for the Linux programs started
// without an environment of their own: popen's and system's shell.
__attribute__((constructor)) static void export_shim(void) {
    char loader[4096], shim[4200];
    if (!shim_paths(loader, sizeof loader, shim, sizeof shim)) return;
    setenv("PERRY_LOADER", loader, 1);
    const char *preload = getenv("LD_PRELOAD");
    if (preload && strstr(preload, shim)) return;
    size_t size = strlen(shim) + (preload ? strlen(preload) : 0) + 2;
    char *value = malloc(size);
    if (!value) return;
    snprintf(value, size, "%s%s%s", shim, preload && *preload ? ":" : "", preload ? preload : "");
    setenv("LD_PRELOAD", value, 1);
    free(value);
}

// MARK: - Terminfo

// A terminal database a Mac app names in TERMINFO (Ghostty's, in its
// bundle) is in macOS's layout, an entry's directory named by its first
// letter in hex ("78/xterm-ghostty"); Linux's ncurses looks for the letter
// ("x/xterm-ghostty"), and the entries themselves are the same. For a
// Linux program, TERMINFO names a directory of the letters, each linked to
// its hex directory, made once in the user's runtime directory.

// A directory this user owns and only it can write, made if missing.
static int private_directory(const char *path) {
    if (mkdir(path, 0700) != 0 && errno != EEXIST) return 0;
    struct stat info;
    return lstat(path, &info) == 0 && S_ISDIR(info.st_mode) && info.st_uid == getuid() && (info.st_mode & 022) == 0;
}

// "TERMINFO=<letters>" for a database in macOS's layout, or NULL.
static const char *linux_terminfo(const char *database) {
    static char *last_database, *last_variable;
    if (last_database && strcmp(last_database, database) == 0) return last_variable;
    DIR *directory = opendir(database);
    if (!directory) return NULL;
    char letters[4096];
    const char *runtime = getenv("XDG_RUNTIME_DIR");
    uint64_t hash = 1469598103934665603ull;
    for (const char *c = database; *c; c++) hash = (hash ^ (unsigned char)*c) * 1099511628211ull;
    snprintf(letters, sizeof letters, "%s/perry-terminfo-%u", runtime && *runtime ? runtime : "/tmp", (unsigned)getuid());
    int made = 0, usable = private_directory(letters);
    size_t length = strlen(letters);
    snprintf(letters + length, sizeof letters - length, "/%016llx", (unsigned long long)hash);
    usable = usable && private_directory(letters);
    struct dirent *entry;
    while (usable && (entry = readdir(directory))) {
        const char *name = entry->d_name;
        char *end;
        long letter = strtol(name, &end, 16);
        if (strlen(name) != 2 || *end || letter < 0x21 || letter > 0x7e || letter == '/') continue;
        char path[4096], target[4096];
        snprintf(path, sizeof path, "%s/%c", database, (int)letter);
        struct stat info;
        if (stat(path, &info) == 0) continue; // it has the letter too: Linux's layout
        snprintf(path, sizeof path, "%s/%c", letters, (int)letter);
        snprintf(target, sizeof target, "%s/%s", database, name);
        if (symlink(target, path) == 0 || errno == EEXIST) made = 1;
    }
    closedir(directory);
    if (!made) return NULL;
    char *variable;
    if (asprintf(&variable, "TERMINFO=%s", letters) < 0) return NULL;
    // The last one is kept, not freed: another thread may be starting a
    // program with it.
    last_database = strdup(database);
    last_variable = variable;
    return variable;
}

static char **linux_environment(char *const envp[]) {
    char loader[4096], shim[4200];
    if (!shim_paths(loader, sizeof loader, shim, sizeof shim)) return NULL;
    size_t count = 0;
    while (envp && envp[count]) count++;
    char **environment = calloc(count + 3, sizeof *environment);
    if (!environment) return NULL;
    size_t used = 0;
    const char *preload = NULL;
    for (size_t index = 0; index < count; index++) {
        if (strncmp(envp[index], "PERRY_LOADER=", 13) == 0) continue;
        if (strncmp(envp[index], "LD_PRELOAD=", 11) == 0) {
            preload = envp[index] + 11;
            continue;
        }
        if (strncmp(envp[index], "TERMINFO=", 9) == 0) {
            const char *terminfo = linux_terminfo(envp[index] + 9);
            if (terminfo) {
                environment[used++] = (char *)terminfo;
                continue;
            }
        }
        environment[used++] = envp[index];
    }
    size_t size = strlen(loader) + 16;
    char *loader_variable = malloc(size);
    snprintf(loader_variable, size, "PERRY_LOADER=%s", loader);
    size = strlen(shim) + (preload ? strlen(preload) : 0) + 16;
    char *preload_variable = malloc(size);
    if (preload && strstr(preload, shim)) snprintf(preload_variable, size, "LD_PRELOAD=%s", preload);
    else snprintf(preload_variable, size, "LD_PRELOAD=%s%s%s", shim, preload && *preload ? ":" : "", preload ? preload : "");
    environment[used++] = loader_variable;
    environment[used++] = preload_variable;
    return environment;
}

static void free_environment(char **environment) {
    if (!environment) return;
    size_t count = 0;
    while (environment[count]) count++;
    if (count >= 2) {
        free(environment[count - 1]);
        free(environment[count - 2]);
    }
    free(environment);
}

// MARK: - Commands Darwin has and Linux doesn't

// The page size Darwin programs of this architecture see.
#if defined(__aarch64__)
#define EMULATED_PAGE_SIZE 16384
#else
#define EMULATED_PAGE_SIZE 4096
#endif
#define _STR_(x) #x
#define _STR(x) _STR_(x)

// Darwin's vm_stat, from /proc/meminfo, in its output's layout: Electron
// apps (through systeminformation) read memory use from its page counts.
// Counters Linux has no equivalent for are zero.
static const char vm_stat_script[] =
    "awk -v page=" _STR(EMULATED_PAGE_SIZE) " '"
    "function row(label, kib) { printf \"%-34s%15d.\\n\", label \":\", kib * 1024 / page }"
    "/^MemFree:/ { free = $2 } /^Active:/ { active = $2 } /^Inactive:/ { inactive = $2 }"
    "/^Unevictable:/ { wired = $2 } /^Cached:/ { cached = $2 } /^AnonPages:/ { anonymous = $2 }"
    "/^SwapCached:/ { swapped = $2 }"
    "END { printf \"Mach Virtual Memory Statistics: (page size of %d bytes)\\n\", page;"
    " row(\"Pages free\", free); row(\"Pages active\", active); row(\"Pages inactive\", inactive);"
    " row(\"Pages speculative\", 0); row(\"Pages throttled\", 0); row(\"Pages wired down\", wired);"
    " row(\"Pages purgeable\", 0); row(\"File-backed pages\", cached); row(\"Anonymous pages\", anonymous);"
    " row(\"Pages stored in compressor\", 0); row(\"Pages occupied by compressor\", 0);"
    " row(\"Swapins\", swapped); row(\"Swapouts\", 0) }"
    "' /proc/meminfo";

// Linux's sysctl, for the keys Darwin programs ask it for that Linux names
// differently or lacks: the page size, which Electron apps (through
// systeminformation and Heroic) multiply the vm_stat counts by, and the
// memory size. Anything else goes to the real sysctl, which is $0.
static const char sysctl_script[] =
    "if [ \"$1\" = -n ]; then case \"$2\" in"
    " vm.pagesize|hw.pagesize) echo " _STR(EMULATED_PAGE_SIZE) "; exit 0;;"
    " hw.memsize) awk '/^MemTotal:/ { print $2 * 1024 }' /proc/meminfo; exit 0;;"
    " esac; fi; exec \"$0\" \"$@\"";

// /bin/sh's arguments to run the Darwin command `path` names in place of the
// Linux program there (or none): sh -c <script> <path> <arguments>. NULL
// when it is not one of those. The caller frees the array.
static char **emulated_command(const char *path, char *const argv[]) {
    const char *base = strrchr(path, '/');
    base = base ? base + 1 : path;
    const char *script;
    if (strcmp(base, "vm_stat") == 0 && access(path, X_OK) != 0) script = vm_stat_script;
    else if (strcmp(base, "sysctl") == 0 && !is_macho(path)) script = sysctl_script;
    else return NULL;
    size_t count = 0;
    while (argv && argv[count]) count++;
    char **arguments = calloc(count + 4, sizeof *arguments);
    if (!arguments) return NULL;
    arguments[0] = "/bin/sh";
    arguments[1] = "-c";
    arguments[2] = (char *)script;
    arguments[3] = (char *)path;
    for (size_t index = 1; index < count; index++) arguments[index + 3] = argv[index];
    return arguments;
}

static int spawn(pid_t *pid, const char *name, void **actions, void **attributes, char *const argv[], char *const envp[], int search) {
    char *path = resolve(name, search);
    int status;
    char **emulated = emulated_command(path, argv);
    if (emulated) {
        status = posix_spawn(pid, emulated[0], actions ? *actions : NULL, attributes ? *attributes : NULL, emulated, envp);
        free(emulated);
    } else if (is_macho(path)) {
        // Perry itself runs it: perry <path> <its arguments>.
        char loader[4096];
        char **arguments = loader_arguments(path, argv, loader, sizeof loader);
        if (!arguments) {
            free(path);
            return ENOEXEC;
        }
        status = posix_spawn(pid, loader, actions ? *actions : NULL, attributes ? *attributes : NULL, arguments, envp);
        free(arguments);
    } else {
        char **environment = linux_environment(envp);
        status = posix_spawn(pid, path, actions ? *actions : NULL, attributes ? *attributes : NULL, argv,
                             environment ? environment : envp);
        free_environment(environment);
    }
    free(path);
    return status;
}

int darwin_posix_spawn(pid_t *pid, const char *path, void **actions, void **attributes, char *const argv[], char *const envp[])
    DARWIN_SYMBOL(posix_spawn);
int darwin_posix_spawn(pid_t *pid, const char *path, void **actions, void **attributes, char *const argv[], char *const envp[]) {
    return spawn(pid, path, actions, attributes, argv, envp, 0);
}

int darwin_posix_spawnp(pid_t *pid, const char *file, void **actions, void **attributes, char *const argv[], char *const envp[])
    DARWIN_SYMBOL(posix_spawnp);
int darwin_posix_spawnp(pid_t *pid, const char *file, void **actions, void **attributes, char *const argv[], char *const envp[]) {
    return spawn(pid, file, actions, attributes, argv, envp, 1);
}

// MARK: - Exec

extern char **environ;

static int exec(const char *name, char *const argv[], char *const envp[], int search);

/// An environment with HOME, SHELL, USER and LOGNAME the user's, as login
/// sets them: after the rest of `envp` when `keep` (-p), else after TERM alone.
static char **login_environment(char *const envp[], int keep, const struct passwd *user) {
    size_t count = 0;
    while (keep && envp && envp[count]) count++;
    char **made = calloc(count + 7, sizeof *made);
    if (!made) return NULL;
    size_t used = 0;
    static const char *const set[] = { "HOME=", "SHELL=", "USER=", "LOGNAME=" };
    for (size_t i = 0; envp && envp[i]; i++) {
        int replaced = 0;
        for (size_t j = 0; j < 4; j++)
            replaced |= strncmp(envp[i], set[j], strlen(set[j])) == 0;
        if (!replaced && (keep || strncmp(envp[i], "TERM=", 5) == 0))
            made[used++] = envp[i];
    }
    const char *values[] = { user->pw_dir, user->pw_shell, user->pw_name, user->pw_name };
    for (size_t j = 0; j < 4; j++)
        if (asprintf(&made[used], "%s%s", set[j], values[j] ? values[j] : "") >= 0) used++;
    if (!keep) made[used++] = "PATH=/usr/bin:/bin:/usr/sbin:/sbin";
    made[used] = NULL;
    return made;
}

/// Darwin's `login -f [-lpq] [-h host] user [program [arguments]]`, for the
/// user this process runs as, already authenticated: Terminal and Ghostty
/// start shells so. Linux's login takes other options and authenticates
/// again, so this execs the program, or the user's shell, itself. It's a
/// login session (argv[0] begins with a hyphen, in the home directory)
/// unless -l. Returns -1 with errno set, or 1 when it isn't such a call.
static int exec_login(char *const argv[], char *const envp[]) {
    int preauthenticated = 0, not_session = 0, keep = 0, index = 1;
    for (; argv[index] && argv[index][0] == '-' && argv[index][1]; index++) {
        if (strcmp(argv[index], "--") == 0) { index++; break; }
        for (const char *flag = argv[index] + 1; *flag; flag++) {
            switch (*flag) {
            case 'f': preauthenticated = 1; break;
            case 'l': not_session = 1; break;
            case 'p': keep = 1; break;
            case 'q': break;
            case 'h':
                if (!flag[1] && argv[index + 1]) index++;
                flag += strlen(flag) - 1;
                break;
            default: return 1;
            }
        }
    }
    struct passwd *user = getpwuid(getuid());
    if (!preauthenticated || !argv[index] || !user || strcmp(argv[index], user->pw_name) != 0)
        return 1;
    char *const *rest = argv + index + 1;
    const char *program = rest[0] ? rest[0] : (user->pw_shell && *user->pw_shell ? user->pw_shell : "/bin/sh");
    size_t count = 0;
    while (rest[count]) count++;
    char **arguments = calloc(count + 2, sizeof *arguments);
    char **environment = login_environment(envp, keep, user);
    if (!arguments || !environment) {
        free(arguments);
        free(environment);
        errno = ENOMEM;
        return -1;
    }
    for (size_t i = 1; i < count; i++) arguments[i] = rest[i];
    const char *base = strrchr(program, '/');
    base = base ? base + 1 : program;
    char *dashed = NULL;
    if (!not_session && asprintf(&dashed, "-%s", base) >= 0) arguments[0] = dashed;
    else arguments[0] = (char *)base;
    if (!not_session && user->pw_dir && chdir(user->pw_dir) != 0) (void)chdir("/");
    exec(program, arguments, environment, 1);
    int error = errno;
    free(dashed);
    free(arguments);
    free(environment);
    errno = error;
    return -1;
}

// The exec family: a Mac program replaces this one with Perry running it
// (Xcode's gcc driver runs the compiler for the architecture this way);
// anything else, as the system execs it.
static int exec(const char *name, char *const argv[], char *const envp[], int search) {
    if (argv && argv[0] && name && strcmp(name, "/usr/bin/login") == 0) {
        int status = exec_login(argv, envp);
        if (status <= 0) return status;
    }
    char *path = resolve(name, search);
    char **emulated = emulated_command(path, argv);
    if (emulated) {
        execve(emulated[0], emulated, envp);
        int error = errno;
        free(emulated);
        free(path);
        errno = error;
        return -1;
    }
    if (is_macho(path)) {
        char loader[4096];
        char **arguments = loader_arguments(path, argv, loader, sizeof loader);
        if (!arguments) {
            free(path);
            errno = ENOEXEC;
            return -1;
        }
        execve(loader, arguments, envp);
        int error = errno;
        free(arguments);
        free(path);
        errno = error;
        return -1;
    }
    char **environment = linux_environment(envp);
    execve(path, argv, environment ? environment : envp);
    int error = errno;
    free_environment(environment);
    // A file found on PATH that isn't a program at all is run by the shell,
    // as execvp does.
    if (search && error == ENOEXEC) execvp(name, argv);
    free(path);
    errno = error;
    return -1;
}

int darwin_execv(const char *path, char *const argv[]) DARWIN_SYMBOL(execv);
int darwin_execv(const char *path, char *const argv[]) { return exec(path, argv, environ, 0); }

int darwin_execve(const char *path, char *const argv[], char *const envp[]) DARWIN_SYMBOL(execve);
int darwin_execve(const char *path, char *const argv[], char *const envp[]) { return exec(path, argv, envp, 0); }

int darwin_execvp(const char *file, char *const argv[]) DARWIN_SYMBOL(execvp);
int darwin_execvp(const char *file, char *const argv[]) { return exec(file, argv, environ, 1); }

// The variadic thunk provides a host va_list on both x86_64 and arm64.
// Reuse execv's path handling for both Mac programs and host commands.
int perry_vexecl(const char *path, const char *first, va_list args) {
    va_list scan;
    va_copy(scan, args);
    size_t count = 0;
    for (const char *arg = first; arg; arg = va_arg(scan, char *))
        count++;
    va_end(scan);

    char **argv = calloc(count + 1, sizeof *argv);
    if (!argv) return -1;
    if (count) argv[0] = (char *)first;
    for (size_t i = 1; i < count; i++)
        argv[i] = va_arg(args, char *);
    int result = darwin_execv(path, argv);
    int error = errno;
    free(argv);
    errno = error;
    return result;
}
