// Deferred termination must run the modal loop and finish on the main thread.
#include "darwin.h"

typedef struct objc_class *Class;
typedef struct objc_selector *SEL;
typedef signed char BOOL;

extern Class objc_getClass(const char *);
extern void exit(int);
extern int usleep(unsigned int);

@interface NSObject { Class isa; }
+ (id)alloc;
- (id)init;
- (void)performSelectorInBackground:(SEL)selector withObject:(id)arg;
- (void)performSelectorOnMainThread:(SEL)selector withObject:(id)arg waitUntilDone:(BOOL)wait;
- (void)performSelector:(SEL)selector withObject:(id)arg afterDelay:(double)delay;
@end
@interface NSAutoreleasePool : NSObject @end
@interface NSApplication : NSObject
+ (id)sharedApplication;
- (void)setDelegate:(id)delegate;
- (void)run;
- (BOOL)isRunning;
- (void)terminate:(id)sender;
- (void)replyToApplicationShouldTerminate:(BOOL)allow;
@end
@interface RunLoop : NSObject
+ (id)currentRunLoop;
- (id)currentMode;
@end
@interface Mode : NSObject
- (BOOL)isEqualToString:(id)mode;
@end
@interface Thread : NSObject
+ (BOOL)isMainThread;
@end

@interface Delegate : NSObject {
    int attempts;
    int mainCallbacks;
}
@end

@implementation Delegate
- (void)start {
    [[NSApplication sharedApplication] terminate:0];
    if (mainCallbacks != 1) exit(5);
    printf("deferred cancellation returned\n");
    [[NSApplication sharedApplication] terminate:0];
    exit(7);
}
- (void)applicationDidFinishLaunching:(id)note {
    if (![[NSApplication sharedApplication] isRunning]) exit(10);
    [self performSelectorInBackground:@selector(watchdog:) withObject:0];
    [self performSelector:@selector(start) withObject:0 afterDelay:0];
}
- (void)watchdog:(id)arg {
    for (int i = 0; i < 15; ++i) usleep(900000);
    printf("deferred termination did not complete\n");
    exit(8);
}
- (int)applicationShouldTerminate:(id)app {
    ++attempts;
    [self performSelector:@selector(defaultTimer:) withObject:0 afterDelay:0];
    [self performSelectorInBackground:@selector(worker:) withObject:0];
    return 2;
}
- (void)defaultTimer:(id)arg {
    printf("default-mode timer fired while the quit reply was pending\n");
    exit(2);
}
- (void)onMain:(id)arg {
    if (![(id)objc_getClass("NSThread") isMainThread]) exit(3);
    id loop = [(id)objc_getClass("NSRunLoop") currentRunLoop];
    if (![[loop currentMode] isEqualToString:@"NSModalPanelRunLoopMode"]) exit(4);
    ++mainCallbacks;
    printf("synchronous callback ran in the modal mode\n");
}
- (void)worker:(id)arg {
    [self performSelectorOnMainThread:@selector(onMain:) withObject:0 waitUntilDone:1];
    [[NSApplication sharedApplication] replyToApplicationShouldTerminate:attempts == 2];
}
- (void)applicationWillTerminate:(id)note {
    if (![(id)objc_getClass("NSThread") isMainThread] || mainCallbacks != 2 || attempts != 2) exit(6);
    printf("worker's approval terminated on the main thread\n");
}
@end
int main(void) {
    [[NSAutoreleasePool alloc] init];
    NSApplication *app = [NSApplication sharedApplication];
    [app setDelegate:[[Delegate alloc] init]];
    [app run];
    return 1;
}
