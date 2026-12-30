// PyObjC looks up the shared CF class before registering a custom type.
extern void *objc_getClass(const char *);
extern void *object_getClass(void *);
extern void *class_getSuperclass(void *);
extern unsigned long _CFRuntimeRegisterClass(const void *);
extern void *_CFRuntimeCreateInstance(void *, unsigned long, long, unsigned char *);
extern void CFRelease(void *);

static int finalized;
static void finalize(void *object) { finalized = 1; }
static const struct {
    long version;
    const char *name;
    void (*initialize)(void *);
    void *(*copy)(void *, void *);
    void (*finalize)(void *);
    void *reserved[9];
} type = { 0, "LookupTest", 0, 0, finalize, {0} };

int main(void) {
    void *cls = objc_getClass("__NSCFType");
    if (!cls) return 1;
    void *base = objc_getClass("NSCFType");
    if (!base || base == cls || class_getSuperclass(cls) != base) return 4;
    unsigned long id = _CFRuntimeRegisterClass(&type);
    void *instance = _CFRuntimeCreateInstance(0, id, 0, 0);
    if (!instance || object_getClass(instance) != cls) return 2;
    CFRelease(instance);
    return finalized ? 0 : 3;
}
