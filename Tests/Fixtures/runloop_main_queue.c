// Intel macOS, compile with -fblocks and link CoreFoundation.
// A block that reschedules itself must not starve main-queue callbacks
// when an application polls for one source at a time.
#include <CoreFoundation/CoreFoundation.h>
#include <dispatch/dispatch.h>

static int passes, callbacks;

static void post_again(void) {
    CFRunLoopPerformBlock(CFRunLoopGetMain(), kCFRunLoopDefaultMode, ^{
        if (++passes < 64) post_again();
    });
}

int main(void) {
    post_again();
    dispatch_async(dispatch_get_main_queue(), ^{ ++callbacks; });
    for (int i = 0; i < 8; ++i)
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0, 1);
    if (!passes) return 1;
    if (callbacks != 1) return 2;
    return 0;
}
