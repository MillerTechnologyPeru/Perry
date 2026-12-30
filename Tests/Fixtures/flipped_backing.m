// Flutter uses the sign of backing points to convert AppKit mouse events.
#import <AppKit/AppKit.h>

@interface FlippedView : NSView
@end
@implementation FlippedView
- (BOOL)isFlipped { return YES; }
@end

static int checkPoint(NSView *view, double y, double direction) {
    NSPoint point = NSMakePoint(12.5, y);
    NSSize unit = [view convertSizeToBacking:NSMakeSize(1, 1)];
    NSPoint pixel = [view convertPointToBacking:point];
    if (unit.width <= 0 || unit.height <= 0) return 1;
    if (pixel.x != point.x * unit.width || pixel.y != direction * y * unit.height) return 2;
    NSPoint back = [view convertPointFromBacking:pixel];
    if (back.x != point.x || back.y != point.y) return 3;
    return 0;
}

int main(void) {
    [NSApplication sharedApplication];
    NSRect bounds = NSMakeRect(0, 0, 200, 100);
    NSView *plain = [[NSView alloc] initWithFrame:bounds];
    NSView *flipped = [[FlippedView alloc] initWithFrame:bounds];
    if (checkPoint(plain, 24.5, 1)) return 1;
    if (checkPoint(flipped, 24.5, -1)) return 2;
    if (checkPoint(flipped, -8, -1)) return 3;
    return 0;
}
