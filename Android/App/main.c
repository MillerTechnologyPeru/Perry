// SDL's Android activity runs SDL_main on a thread of its own. This one starts
// the Perry loader in the app's process, on that thread, with the first
// .app bundle in the app's private files directory, and sends the output
// of the process to logcat.
#define _GNU_SOURCE
#include <android/log.h>
#include <dirent.h>
#include <dlfcn.h>
#include <limits.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#define TAG "Perry"

static void *forward_output(void *argument) {
    int fd = (int)(intptr_t)argument;
    char line[2048];
    size_t used = 0;
    char c;
    while (read(fd, &c, 1) == 1) {
        if (c == '\n' || used == sizeof(line) - 1) {
            line[used] = 0;
            __android_log_write(ANDROID_LOG_INFO, TAG, line);
            used = 0;
        } else {
            line[used++] = c;
        }
    }
    return NULL;
}

// The first directory ending in .app in a directory, or an empty path.
static void find_bundle(const char *directory, char *bundle, size_t size) {
    bundle[0] = 0;
    DIR *entries = opendir(directory);
    if (!entries)
        return;
    struct dirent *entry;
    while ((entry = readdir(entries))) {
        size_t length = strlen(entry->d_name);
        if (length > 4 && strcmp(entry->d_name + length - 4, ".app") == 0) {
            snprintf(bundle, size, "%s/%s", directory, entry->d_name);
            break;
        }
    }
    closedir(entries);
}

__attribute__((visibility("default"))) int SDL_main(int argc, char *argv[]) {
    int pipes[2];
    if (pipe(pipes) == 0) {
        dup2(pipes[1], 1);
        dup2(pipes[1], 2);
        setvbuf(stdout, NULL, _IOLBF, 0);
        pthread_t thread;
        pthread_create(&thread, NULL, forward_output, (void *)(intptr_t)pipes[0]);
    }

    Dl_info info;
    char directory[PATH_MAX] = "";
    if (dladdr((void *)SDL_main, &info) && info.dli_fname) {
        strncpy(directory, info.dli_fname, sizeof(directory) - 1);
        char *slash = strrchr(directory, '/');
        if (slash) *slash = 0;
    }

    // The process is named after the package.
    char package[256] = "";
    FILE *cmdline = fopen("/proc/self/cmdline", "r");
    if (cmdline) {
        if (!fgets(package, sizeof(package), cmdline)) package[0] = 0;
        fclose(cmdline);
    }

    char files[PATH_MAX], bundle[PATH_MAX], home[PATH_MAX], libraries[PATH_MAX * 2], loader[PATH_MAX];
    // The app's data is under the user it runs as: /data/user/0 is /data/data.
    snprintf(files, sizeof(files), "/data/user/%d/%s/files", (int)(getuid() / 100000), package);
    find_bundle(files, bundle, sizeof(bundle));
    snprintf(home, sizeof(home), "%s/home", files);
    snprintf(libraries, sizeof(libraries), "%s:%s/darwin", directory, files);
    snprintf(loader, sizeof(loader), "%s/libperry.so", directory);
    if (!bundle[0]) {
        __android_log_print(ANDROID_LOG_ERROR, TAG, "no .app bundle in %s", files);
        return 1;
    }
    mkdir(home, 0700);
    setenv("HOME", home, 1);
    setenv("TMPDIR", files, 1);
    setenv("PERRY_LIBRARY_PATH", libraries, 1);
    setenv("PERRY_UNIMPLEMENTED", "continue", 1);
    // Settings for a run: KEY=VALUE lines in the files directory's environment file.
    char settings[PATH_MAX];
    snprintf(settings, sizeof(settings), "%s/environment", files);
    FILE *environment = fopen(settings, "r");
    if (environment) {
        char line[1024];
        while (fgets(line, sizeof(line), environment)) {
            line[strcspn(line, "\n")] = 0;
            char *equals = strchr(line, '=');
            if (equals && line[0] != '#') {
                *equals = 0;
                setenv(line, equals + 1, 1);
            }
        }
        fclose(environment);
    }

    void *handle = dlopen(loader, RTLD_NOW | RTLD_GLOBAL);
    if (!handle) {
        __android_log_print(ANDROID_LOG_ERROR, TAG, "cannot load %s: %s", loader, dlerror());
        return 1;
    }
    int (*loader_main)(int, char **) = (int (*)(int, char **))dlsym(handle, "main");
    if (!loader_main) {
        __android_log_print(ANDROID_LOG_ERROR, TAG, "%s has no main", loader);
        return 1;
    }
    char *arguments[] = {"perry", bundle, NULL};
    __android_log_print(ANDROID_LOG_INFO, TAG, "running %s", bundle);
    int status = loader_main(2, arguments);
    __android_log_print(ANDROID_LOG_INFO, TAG, "loader returned %d", status);
    return status;
}
