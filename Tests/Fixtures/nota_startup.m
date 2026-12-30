// Intel macOS. Exercise CoreCLR's library probing, thread roots and
// Avalonia's buffered window setup independently of the application.
#import <AppKit/AppKit.h>

extern void *dlopen(const char *, int);
extern void *dlsym(void *, const char *);
extern char *dlerror(void);
extern unsigned mach_thread_self(void);
extern int thread_get_register_pointer_values(unsigned, unsigned long *, unsigned long *, unsigned long *);

@interface NSWindow (BackingStoreProbe)
- (unsigned long)backingType;
- (void)setBackingType:(unsigned long)type;
@end

int main(void) {
    if (dlopen("perry_missing_engine.dylib", 2) || !dlerror()) return 1;
    void *system = dlopen("libSystem.B.dylib", 2);
    if (!system || !dlsym(system, "getpid")) return 2;

    unsigned thread = mach_thread_self();
    unsigned long values[32], count = 0, sp = 0;
    if (thread_get_register_pointer_values(thread, &sp, &count, 0) != 52 || !count) return 3;
    if (!sp || sp >= (unsigned long)&sp) return 4;
    if (thread_get_register_pointer_values(thread, 0, &count, 0) != 4) return 5;
    count = 32;
    if (thread_get_register_pointer_values(thread, 0, &count, values) || !count || count > 32) return 6;
    for (unsigned i = 0; i < count; ++i)
        if (values[i] <= 4096) return 7;

    [NSApplication sharedApplication];
    NSWindow *window = [NSWindow new];
    [window setBackingType:2];
    return [window backingType] == 2 ? 0 : 8;
}
