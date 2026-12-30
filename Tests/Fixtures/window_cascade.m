// Intel macOS. Vanilla walks occupied top-left points before showing a window.
#import <AppKit/AppKit.h>

int main(void) {
    [NSApplication sharedApplication];
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 400, 300)
                                                  styleMask:1 backing:2 defer:1];
    NSRect original = [window frame];
    NSPoint point = NSMakePoint(100, 500);
    for (int i = 0; i < 3; ++i) {
        NSPoint next = [window cascadeTopLeftFromPoint:point];
        if (next.x != point.x + 29 || next.y != point.y - 29) return 1;
        NSRect frame = [window frame];
        if (frame.origin.x != point.x || frame.origin.y + frame.size.height != point.y) return 2;
        if (frame.size.width != original.size.width || frame.size.height != original.size.height) return 3;
        point = next;
    }
    NSPoint first = [window cascadeTopLeftFromPoint:NSZeroPoint];
    NSRect placed = [window frame];
    if (first.x != placed.origin.x + 29 || first.y != placed.origin.y + placed.size.height - 29) return 4;
    return 0;
}
