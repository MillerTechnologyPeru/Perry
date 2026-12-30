// Intel macOS, link AppKit. Run on a private display.
#import <AppKit/AppKit.h>

static NSWindow *show(double x) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(x, 100, 240, 200)
        styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
    [window orderFront:nil];
    return window;
}

static NSInteger hit(double x, NSInteger below) {
    return [NSWindow windowNumberAtPoint:NSMakePoint(x, 180) belowWindowWithWindowNumber:below];
}

int main(void) {
    [NSApplication sharedApplication];
    NSWindow *back = show(100);
    NSWindow *front = show(200);
    if (!back.windowNumber || !front.windowNumber || back.windowNumber == front.windowNumber) return 1;
    if (hit(150, 0) != back.windowNumber || hit(250, 0) != front.windowNumber) return 2;
    if (hit(250, front.windowNumber) != back.windowNumber) return 3;
    if (hit(250, back.windowNumber) || hit(500, 0)) return 4;
    [front orderOut:nil];
    if (hit(250, 0) != back.windowNumber || hit(400, 0)) return 5;
    [back orderOut:nil];
    if (hit(250, 0)) return 6;
    return 0;
}
