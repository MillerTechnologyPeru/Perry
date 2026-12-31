// Intel macOS, link with libSystem and invoke by absolute path.
int posix_spawnattr_init(void **);
int posix_spawnattr_destroy(void **);
int posix_spawnattr_setflags(void **, short);
int posix_spawnattr_getflags(void **, short *);
int posix_spawn(int *, const char *, void **, void **, char **, char **);
int getpid(void);
int getpgrp(void);
int getsid(int);
int waitpid(int, int *, int);

#define POSIX_SPAWN_SETSID 0x0400
#define POSIX_SPAWN_SETSIGMASK 0x0008

int main(int argc, char **argv, char **envp) {
    if (argc == 2) {
        if (argv[1][0] == 'n') return getsid(0) != getpid() || getpgrp() != getpid();
        return getsid(0) == getpid();
    }
    int session = getsid(0);
    void *attr = 0;
    short flags;
    if (argv[0][0] != '/' || session < 0 || posix_spawnattr_init(&attr)) return 1;
    if (posix_spawnattr_setflags(&attr, POSIX_SPAWN_SETSID | POSIX_SPAWN_SETSIGMASK)) return 2;
    if (posix_spawnattr_getflags(&attr, &flags) ||
        flags != (POSIX_SPAWN_SETSID | POSIX_SPAWN_SETSIGMASK)) return 3;
    for (int i = 0; i < 2; ++i) {
        short requested = i ? 0 : POSIX_SPAWN_SETSID;
        if (posix_spawnattr_setflags(&attr, requested)) return 4;
        if (posix_spawnattr_getflags(&attr, &flags) || flags != requested) return 5;
        char *args[] = { argv[0], i ? "inherited" : "new", 0 };
        int child, status;
        if (posix_spawn(&child, argv[0], 0, &attr, args, envp)) return 6;
        if (waitpid(child, &status, 0) != child || status) return 7;
        if (getsid(0) != session) return 8;
    }
    return posix_spawnattr_destroy(&attr);
}
