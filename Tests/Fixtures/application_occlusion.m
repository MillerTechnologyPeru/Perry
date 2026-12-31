// Intel macOS, link AppKit. Run with a display.
#import <AppKit/AppKit.h>

static unsigned changes;
static NSApplicationOcclusionState last;
static NSApplication *sender;

@interface VisibilityDelegate : NSObject <NSApplicationDelegate>
@end
@implementation VisibilityDelegate
- (void)applicationDidChangeOcclusionState:(NSNotification *)note {
    sender = [note object];
    last = [sender occlusionState];
    ++changes;
}
@end

static void drain(void) {
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
}

int main(void) {
    NSApplication *app = [NSApplication sharedApplication];
    VisibilityDelegate *delegate = [VisibilityDelegate new];
    [app setDelegate:delegate];
    NSWindow *first = [[NSWindow alloc] initWithContentRect:NSMakeRect(30, 30, 320, 180)
        styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:YES];
    NSWindow *second = [[NSWindow alloc] initWithContentRect:NSMakeRect(400, 30, 320, 180)
        styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:YES];
    if ([app occlusionState]) return 1;
    [first orderFront:nil];
    drain();
    if (changes != 1 || sender != app || last != NSApplicationOcclusionStateVisible) return 2;
    [second orderFront:nil];
    drain();
    [first orderOut:nil];
    drain();
    if (changes != 1 || ![app occlusionState]) return 3;
    [second orderOut:nil];
    [second orderFront:nil];
    drain();
    if (changes != 1) return 4;
    [second orderOut:nil];
    drain();
    if (changes != 2 || last || [app occlusionState]) return 5;
    [app setDelegate:nil];
    return 0;
}
