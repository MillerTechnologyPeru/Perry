// Debian WPE WebKit has a compile-time libexec directory, while Steam
// compatibility tools can be installed in arbitrary directories. Redirect
// WPE's GLib subprocess arguments to the matching packaged helpers.
#define _GNU_SOURCE
#include <dlfcn.h>
#if defined(__i386__)
#include <linux/filter.h>
#include <linux/seccomp.h>
#include <stdarg.h>
#include <stdint.h>
#include <sys/prctl.h>
#include <sys/syscall.h>
#include <unistd.h>
#endif
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef void *(*spawn_function)(void *, const char *const *, void **);

void *g_subprocess_launcher_spawnv(void *launcher, const char *const *argv, void **error) {
    spawn_function real = (spawn_function)dlsym(RTLD_NEXT, "g_subprocess_launcher_spawnv");
    if (!real) {
        void *gio = dlopen("libgio-2.0.so.0", RTLD_LAZY | RTLD_NOLOAD);
        if (gio) {
            real = (spawn_function)dlsym(gio, "g_subprocess_launcher_spawnv");
            dlclose(gio);
        }
        if (!real)
            return NULL;
    }
    const char *directory = getenv("PERRY_WPE_PROCESS_DIR");
    if (!directory)
        return real(launcher, argv, error);
    size_t count = 0;
    while (argv[count])
        count++;
    const char **arguments = calloc(count + 1, sizeof(*arguments));
    if (!arguments)
        return real(launcher, argv, error);
    for (size_t i = 0; i < count; i++) {
        arguments[i] = argv[i];
        const char *name = NULL;
        if (!strcmp(argv[i], "/usr/bin/bwrap"))
            name = "perry-wpe-bwrap";
        else if (!strcmp(argv[i], "/usr/bin/xdg-dbus-proxy"))
            name = "xdg-dbus-proxy";
        else {
            const char *component = strstr(argv[i], "/wpe-webkit-2.0/");
            if (!component || strncmp(argv[i], "/usr/lib/", 9))
                continue;
            name = component + strlen("/wpe-webkit-2.0/");
            if (strcmp(name, "WPEWebProcess") && strcmp(name, "WPENetworkProcess") &&
                strcmp(name, "WPEGPUProcess"))
                continue;
        }
        char *path = NULL;
        if (asprintf(&path, "%s/%s", directory, name) >= 0)
            arguments[i] = path;
    }
    void *result = real(launcher, arguments, error);
    for (size_t i = 0; i < count; i++)
        if (arguments[i] != argv[i])
            free((void *)arguments[i]);
    free(arguments);
    return result;
}

#if defined(__i386__)
// FEX 2612.1 reads an i386 program's struct sock_fprog with the 64-bit
// layout and crashes on the pointer, so bubblewrap can't install WebKit's
// system call filter. This one is right in both layouts: the i386 pointer
// lies in the padding of the 64-bit one. Linux reads the i386 fields.
int prctl(int option, ...) {
    va_list list;
    unsigned long arguments[4];
    va_start(list, option);
    for (int i = 0; i < 4; i++)
        arguments[i] = va_arg(list, unsigned long);
    va_end(list);
    if (option == PR_SET_SECCOMP && arguments[0] == SECCOMP_MODE_FILTER && arguments[1]) {
        const struct sock_fprog *program = (const struct sock_fprog *)arguments[1];
        struct {
            uint16_t length;
            uint16_t padding;
            uint32_t filter;
            uint64_t wide_filter;
        } both = {program->len, 0, (uint32_t)(uintptr_t)program->filter, (uintptr_t)program->filter};
        return syscall(SYS_prctl, option, arguments[0], &both, 0, 0);
    }
    return syscall(SYS_prctl, option, arguments[0], arguments[1], arguments[2], arguments[3]);
}
#endif
