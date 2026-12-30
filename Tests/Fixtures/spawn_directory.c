// Intel macOS, link with libSystem. Invoke by absolute path from outside /tmp.
int posix_spawn_file_actions_init(void **);
int posix_spawn_file_actions_destroy(void **);
int posix_spawn_file_actions_addchdir_np(void **, const char *);
int posix_spawn(int *, const char *, void **, void **, char **, char **);
int waitpid(int, int *, int);
char *getcwd(char *, unsigned long);
int strcmp(const char *, const char *);

int main(int argc, char **argv, char **envp) {
    char before[4096], after[4096];
    if (!getcwd(before, sizeof before)) return 1;
    if (argc == 2) return strcmp(before, "/tmp") != 0;
    if (argv[0][0] != '/' || strcmp(before, "/tmp") == 0) return 2;
    void *actions = 0;
    if (posix_spawn_file_actions_init(&actions)) return 3;
    if (posix_spawn_file_actions_addchdir_np(&actions, "/")) return 4;
    if (posix_spawn_file_actions_addchdir_np(&actions, "tmp")) return 5;
    int pid, status;
    char *args[] = {argv[0], "child", 0};
    if (posix_spawn(&pid, argv[0], &actions, 0, args, envp)) return 6;
    if (posix_spawn_file_actions_destroy(&actions)) return 7;
    if (waitpid(pid, &status, 0) != pid || status) return 8;
    if (!getcwd(after, sizeof after) || strcmp(before, after)) return 9;
    return 0;
}
