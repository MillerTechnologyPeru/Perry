// Build with clang -arch x86_64 -framework Foundation -framework IOKit.
// Use the Intel user-space ABI directly to test the width of IOByteCount
// even with an SDK that omits the deprecated event status declarations.
extern unsigned NXOpenEventStatus(void);
extern void NXCloseEventStatus(unsigned);
extern unsigned IOHIDGetParameter(unsigned, const void *, unsigned, void *, unsigned *);
extern unsigned IOHIDSetParameter(unsigned, const void *, const void *, unsigned);

int main(void) {
    const unsigned notOpen = 0xe00002cd;
    for (int i = 0; i < 3; ++i) {
        unsigned handle = NXOpenEventStatus();
        if (handle != 0) return 1;
        unsigned size[2] = {4, 123}, data = 42;
        if (IOHIDGetParameter(handle, 0, sizeof(data), &data, size) != notOpen) return 2;
        if (size[0] != 0 || size[1] != 123 || data != 42) return 3;
        if (IOHIDGetParameter(handle, 0, 0, 0, 0) != notOpen) return 4;
        if (IOHIDSetParameter(handle, 0, &data, sizeof(data)) != notOpen) return 5;
        NXCloseEventStatus(handle);
    }
    return 0;
}
