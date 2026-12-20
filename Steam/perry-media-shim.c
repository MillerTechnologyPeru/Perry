// Debian WPE WebKit has a compile-time libexec directory, while Steam
// compatibility tools can be installed in arbitrary directories. Redirect
// WPE's GLib subprocess arguments to the matching packaged helpers.
#define _GNU_SOURCE
#include <dlfcn.h>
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
