// Match the display by its UUID value, including across CFUUID objects.
extern unsigned CGMainDisplayID(void);
extern void *CGDisplayCreateUUIDFromDisplayID(unsigned);
extern unsigned CGDisplayGetDisplayIDFromUUID(void *);
extern void *CFUUIDCreate(void *);
extern void CFRelease(void *);

int main(void) {
    unsigned display = CGMainDisplayID();
    void *uuid = CGDisplayCreateUUIDFromDisplayID(display);
    void *other = CFUUIDCreate(0);
    if (!display || !uuid || !other) return 1;
    if (CGDisplayGetDisplayIDFromUUID(uuid) != display) return 2;
    if (CGDisplayGetDisplayIDFromUUID(other) != 0) return 3;
    CFRelease(other);
    CFRelease(uuid);
    return 0;
}
