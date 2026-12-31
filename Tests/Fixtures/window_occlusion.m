// Intel macOS, link AppKit. Run with a display.
#import <AppKit/AppKit.h>

static unsigned changes;
static NSWindowOcclusionState last;
static NSWindow *sender;

@interface VisibilityDelegate : NSObject <NSWindowDelegate>
@end
@implementation VisibilityDelegate
- (void)windowDidChangeOcclusionState:(NSNotification *)note {
    sender = [note object];
    last = [sender occlusionState];
    ++changes;
}
@end

static void drain(void) {
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
}

int main(void) {
    [NSApplication sharedApplication];
    VisibilityDelegate *delegate = [VisibilityDelegate new];
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(30, 30, 320, 180)
        styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:YES];
    [window setDelegate:delegate];
    if ([window occlusionState]) return 1;
    [window orderFront:nil];
    drain();
    if (changes != 1 || sender != window || last != NSWindowOcclusionStateVisible) return 2;
    [window orderFront:nil];
    drain();
    if (changes != 1) return 3;
    [window orderOut:nil];
    drain();
    if (changes != 2 || last) return 4;
    [window orderOut:nil];
    drain();
    if (changes != 2) return 5;
    [window makeKeyAndOrderFront:nil];
    drain();
    if (changes != 3 || last != NSWindowOcclusionStateVisible) return 6;
    // Ordering out and back in before delivery leaves visibility unchanged.
    [window orderOut:nil];
    [window orderFront:nil];
    drain();
    if (changes != 3 || [window occlusionState] != NSWindowOcclusionStateVisible) return 7;
    [window setDelegate:nil];
    [window orderOut:nil];
    return 0;
}
