#include "CPerryFoundation.h"

#include <errno.h>
#include <fcntl.h>
#include <spawn.h>
#include <unistd.h>

int perry_spawn_task(pid_t *child, const char *path, char *const argv[], char *const envp[], int input, int output,
                     int error, const char *directory) {
    int descriptors[3] = { input, output, error };
#ifdef __ANDROID__
    pid_t pid = fork();
    if (pid < 0) return errno;
    if (pid == 0) {
        for (int i = 0; i < 3; i++)
            if (descriptors[i] >= 0 && dup2(descriptors[i], i) < 0) _exit(127);
        if (directory && chdir(directory) != 0) _exit(127);
        execve(path, argv, envp);
        _exit(127);
    }
    *child = pid;
    return 0;
#else
    posix_spawn_file_actions_t actions;
    posix_spawn_file_actions_init(&actions);
    for (int i = 0; i < 3; i++)
        if (descriptors[i] >= 0) posix_spawn_file_actions_adddup2(&actions, descriptors[i], i);
    if (directory) posix_spawn_file_actions_addchdir_np(&actions, directory);
    int result = posix_spawn(child, path, &actions, NULL, argv, envp);
    posix_spawn_file_actions_destroy(&actions);
    return result;
#endif
}
