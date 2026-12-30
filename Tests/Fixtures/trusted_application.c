// Intel macOS, link Security and CoreFoundation. No keychain writes.
extern int SecTrustedApplicationCreateFromPath(const char *, void **);
extern unsigned long SecTrustedApplicationGetTypeID(void);
extern unsigned long CFGetTypeID(const void *);
extern void CFRelease(const void *);

int main(void) {
    void *application = 0;
    if (SecTrustedApplicationCreateFromPath(0, 0) != -50) return 1;
    if (SecTrustedApplicationCreateFromPath(0, &application) || !application) return 2;
    if (CFGetTypeID(application) != SecTrustedApplicationGetTypeID()) return 3;
    CFRelease(application);
    application = (void *)1;
    if (SecTrustedApplicationCreateFromPath("/missing.app", &application) != -4 || application) return 4;
    return 0;
}
