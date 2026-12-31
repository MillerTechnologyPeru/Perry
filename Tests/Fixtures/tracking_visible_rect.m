// Intel macOS, link AppKit. A hover overlay extends past its parent.
#import <AppKit/AppKit.h>

static int enters, moves, exits;
@interface HoverOwner : NSObject
@end
@implementation HoverOwner
- (void)mouseEntered:(NSEvent *)event { ++enters; }
- (void)mouseMoved:(NSEvent *)event { ++moves; }
- (void)mouseExited:(NSEvent *)event { ++exits; }
@end

static void move(NSWindow *window, NSView *view, double x) {
    NSPoint location = [view convertPoint:NSMakePoint(x, 10) toView:nil];
    [window sendEvent:[NSEvent mouseEventWithType:NSEventTypeMouseMoved location:location
        modifierFlags:0 timestamp:0 windowNumber:[window windowNumber] context:nil
        eventNumber:1 clickCount:0 pressure:0]];
}

int main(void) {
    [NSApplication sharedApplication];
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 300, 150)
        styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:YES];
    NSView *parent = [[NSView alloc] initWithFrame:NSMakeRect(10, 10, 100, 80)];
    NSView *view = [[NSView alloc] initWithFrame:NSMakeRect(50, 10, 100, 40)];
    [[window contentView] addSubview:parent];
    [parent addSubview:view];
    HoverOwner *owner = [HoverOwner new];
    NSTrackingArea *area = [[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingMouseEnteredAndExited | NSTrackingMouseMoved |
                NSTrackingActiveAlways | NSTrackingInVisibleRect owner:owner userInfo:nil];
    [view addTrackingArea:area];
    move(window, view, 75);
    if (enters || moves || exits) return 1;
    move(window, view, 10);
    move(window, view, 20);
    if (enters != 1 || moves != 2 || exits) return 2;
    move(window, view, 75);
    if (exits != 1 || moves != 2) return 3;
    [parent setHidden:YES];
    move(window, view, 20);
    if (enters != 1 || moves != 2) return 4;
    [parent setHidden:NO];
    move(window, view, 20);
    if (enters != 2 || moves != 3) return 5;
    [view removeTrackingArea:area];
    move(window, view, 30);
    return moves == 3 ? 0 : 6;
}
