// Intel macOS. Closing an unrecognized handle must leave live handles alone.
extern void *dlopen(const char *, int);
extern int dlclose(void *);
extern char *dlerror(void);
extern int puts(const char *);

int main(void) {
    void *first = dlopen(0, 1);
    void *second = dlopen(0, 1);
    if (!first || !second || dlclose(first))
        return 1;
    if (!dlclose(&first) || !dlerror() || dlerror())
        return 2;
    if (dlclose(second))
        return 3;
    if (!dlclose(second) || !dlerror() || dlerror())
        return 4;
    puts("PASS dlclose valid, repeated and foreign handles");
    return 0;
}
