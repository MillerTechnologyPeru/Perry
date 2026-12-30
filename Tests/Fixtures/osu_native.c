// Intel macOS. Pass the absolute path of libSystem.Native.dylib from
// osu!.app/Contents/MacOS. The two libraries must resolve independently.
extern void *dlopen(const char *, int);
extern void *dlsym(void *, const char *);
extern int getpid(void);

int main(int argc, char **argv) {
    if (argc != 2) return 1;
    void *native = dlopen(argv[1], 2);
    if (!native) return 2;
    int (*pid)(void) = dlsym(native, "SystemNative_GetPid");
    if (!pid || pid() != getpid()) return 3;

    void *icu = dlopen("/usr/lib/libicucore.dylib", 2);
    if (!icu) return 4;
    void (*convert)(const char *, unsigned short *, int) = dlsym(icu, "u_charsToUChars");
    if (!convert) return 5;
    unsigned short text[4] = {0};
    convert("osu!", text, 4);
    if (text[0] != 'o' || text[1] != 's' || text[2] != 'u' || text[3] != '!') return 6;

    int (*language)(const char *, char *, int, int *) = dlsym(icu, "uloc_getLanguage");
    if (!language) return 7;
    int error = 0;
    char result[8] = {0};
    if (language("en_US", result, sizeof(result), &error) != 2 || error ||
        result[0] != 'e' || result[1] != 'n' || result[2]) return 8;
    return 0;
}
