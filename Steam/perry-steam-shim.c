// Preloaded into a game's launch script and what it starts, when Steam's
// macOS command line for a game is a script rather than its .app or binary
// (FNA and Source games have one). Such scripts ask uname which system they
// are on and then run the game's Mach-O binary themselves, which Linux
// can't. Here uname says Darwin, and running a Mach-O file runs Perry on it
// (PERRY_STEAM_PERRY) instead, without this library preloaded.

#define _GNU_SOURCE
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/utsname.h>
#include <unistd.h>

#define EXPORT __attribute__((visibility("default")))

int uname(struct utsname *name) {
    static int (*real)(struct utsname *);
    if (!real)
        real = (int (*)(struct utsname *))dlsym(RTLD_NEXT, "uname");
    int result = real(name);
    if (result == 0) {
        // macOS 11's kernel; scripts look at the system's name, and some
        // at the release.
        strcpy(name->sysname, "Darwin");
        strcpy(name->release, "20.6.0");
    }
    return result;
}

static int is_mach_o(const char *path) {
    int fd = open(path, O_RDONLY | O_CLOEXEC);
    if (fd < 0)
        return 0;
    uint32_t magic = 0;
    ssize_t got = read(fd, &magic, sizeof(magic));
    close(fd);
    if (got != sizeof(magic))
        return 0;
    // Thin 32- and 64-bit images, and fat ones (big-endian 0xcafebabe,
    // which Java class files share; a game's launcher doesn't exec those).
    return magic == 0xfeedfacfu || magic == 0xfeedfaceu ||
           magic == 0xcffaedfeu || magic == 0xcefaedfeu ||
           magic == 0xbebafecau || magic == 0xbfbafecau ||
           magic == 0xcafebabeu || magic == 0xcafebabfu;
}

// The environment without this library in LD_PRELOAD.
static char **without_shim(char *const envp[]) {
    size_t count = 0;
    while (envp && envp[count])
        count++;
    char **copy = calloc(count + 1, sizeof(char *));
    if (!copy)
        return (char **)envp;
    size_t out = 0;
    for (size_t i = 0; i < count; i++) {
        if (strncmp(envp[i], "LD_PRELOAD=", 11) == 0 && strstr(envp[i], "perry-steam-shim")) {
            char *entries = strdup(envp[i] + 11);
            char *value = calloc(strlen(envp[i]) + 1, 1);
            if (!entries || !value) {
                free(entries);
                free(value);
                continue;
            }
            strcpy(value, "LD_PRELOAD=");
            char *save = NULL;
            for (char *entry = strtok_r(entries, ": ", &save); entry; entry = strtok_r(NULL, ": ", &save)) {
                const char *base = strrchr(entry, '/');
                if (!strcmp(base ? base + 1 : entry, "libperry-steam-shim.so"))
                    continue;
                if (strlen(value) > 11)
                    strcat(value, ":");
                strcat(value, entry);
            }
            free(entries);
            copy[out++] = value;
            continue;
        }
        copy[out++] = envp[i];
    }
    return copy;
}

EXPORT int execve(const char *path, char *const argv[], char *const envp[]) {
    static int (*real)(const char *, char *const[], char *const[]);
    if (!real)
        real = (int (*)(const char *, char *const[], char *const[]))dlsym(RTLD_NEXT, "execve");
    const char *perry = getenv("PERRY_STEAM_PERRY");
    if (!perry || !is_mach_o(path))
        return real(path, argv, envp);

    size_t count = 0;
    while (argv[count])
        count++;
    char **arguments = calloc(count + 3, sizeof(char *));
    if (!arguments) {
        errno = ENOMEM;
        return -1;
    }
    arguments[0] = (char *)perry;
    arguments[1] = "run";
    arguments[2] = (char *)path;
    for (size_t i = 1; i < count; i++)
        arguments[i + 2] = argv[i];
    return real(perry, arguments, without_shim(envp));
}

EXPORT int execv(const char *path, char *const argv[]) {
    extern char **environ;
    return execve(path, argv, environ);
}
