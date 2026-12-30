// Run on a 1600x900 X11 display without a window manager. Both alerts
// must fit on screen. Press Return on the first and Escape on the second.
#import <AppKit/AppKit.h>

int main(void) {
    [NSApplication sharedApplication];
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(1410, 640, 180, 250)
        styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
    [window makeKeyAndOrderFront:nil];
    NSAlert *simple = [NSAlert new];
    [simple setMessageText:@"Check the position of this alert."];
    if ([simple runModal] != NSAlertFirstButtonReturn) return 1;

    NSAlert *choice = [NSAlert new];
    [choice setMessageText:@"Dismiss with Escape."];
    [choice addButtonWithTitle:@"OK"];
    [choice addButtonWithTitle:@"Cancel"];
    if ([choice runModal] != NSAlertSecondButtonReturn) return 2;
    return 0;
}
