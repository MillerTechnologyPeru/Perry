// Intel macOS. Child launchers enumerate environ after changing variables.
extern char **environ;
extern char ***_NSGetEnviron(void);
extern int setenv(const char *, const char *, int);
extern int unsetenv(const char *);
extern int putenv(char *);
extern int strcmp(const char *, const char *);

static int contains(const char *entry) {
    for (char **p = environ; *p; ++p)
        if (strcmp(*p, entry) == 0) return 1;
    return 0;
}

int main(void) {
    static char replacement[] = "PERRY_ENV_FIXTURE=two";
    if (setenv("PERRY_ENV_FIXTURE", "one", 1)) return 1;
    if (!contains("PERRY_ENV_FIXTURE=one")) return 2;
    if (&environ != _NSGetEnviron()) return 3;
    if (putenv(replacement)) return 4;
    if (!contains(replacement) || contains("PERRY_ENV_FIXTURE=one")) return 5;
    if (unsetenv("PERRY_ENV_FIXTURE") || contains(replacement)) return 6;
    return 0;
}
