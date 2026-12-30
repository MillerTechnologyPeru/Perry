// An executable linked only with libSystem can open CoreServices before Cocoa.
extern void *dlopen(const char *, int);
extern void *dlsym(void *, const char *);

int main(void) {
    void *services = dlopen("/System/Library/Frameworks/CoreServices.framework/CoreServices", 2);
    if (!services) return 1;
    return dlsym(services, "UTTypeConformsTo") ? 0 : 2;
}
