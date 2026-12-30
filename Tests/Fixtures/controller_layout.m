// Intel macOS, link AppKit. A window can host an embedded controller
// without having a contentViewController of its own.
#import <AppKit/AppKit.h>

static int appearing, appeared, layingOut, laidOut;
@interface EmbeddedController : NSViewController
@end
@implementation EmbeddedController
- (void)viewWillAppear { ++appearing; }
- (void)viewDidAppear { ++appeared; }
- (void)viewWillLayout { ++layingOut; }
- (void)viewDidLayout {
    ++laidOut;
    [self setPreferredContentSize:NSMakeSize(150, 80)];
}
@end

int main(void) {
    [NSApplication sharedApplication];
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 200, 150)
        styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    EmbeddedController *controller = [EmbeddedController new];
    NSView *view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 20, 10)];
    [controller setView:view];
    [view setTranslatesAutoresizingMaskIntoConstraints:NO];
    [[window contentView] addSubview:view];
    [[[view leadingAnchor] constraintEqualToAnchor:[[window contentView] leadingAnchor]] setActive:YES];
    [[[view topAnchor] constraintEqualToAnchor:[[window contentView] topAnchor]] setActive:YES];
    [view setNeedsLayout:YES];
    [window orderFront:nil];
    [window orderFront:nil];
    if (appearing != 1 || appeared != 1) return 1;
    [[window contentView] layoutSubtreeIfNeeded];
    if (layingOut == 0 || layingOut != laidOut) return 2;
    [[window contentView] setNeedsLayout:YES];
    [[window contentView] layoutSubtreeIfNeeded];
    NSRect frame = [view frame];
    if (frame.size.width != 150 || frame.size.height != 80) return 3;
    [window orderOut:nil];
    return 0;
}
