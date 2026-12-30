// Intel macOS, link AppKit. Run on an isolated display.
#import <AppKit/AppKit.h>

int main(void) {
    [NSApplication sharedApplication];
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(30, 30, 180, 40)
        styleMask:0 backing:NSBackingStoreBuffered defer:NO];
    NSView *root = [window contentView];
    NSTextField *label = [NSTextField labelWithString:@"December"];
    NSViewController *controller = [NSViewController new];
    NSView *agenda = [NSView new];
    [controller setView:agenda];
    [label setTranslatesAutoresizingMaskIntoConstraints:NO];
    [agenda setTranslatesAutoresizingMaskIntoConstraints:NO];
    [root addSubview:label];
    [root addSubview:agenda];
    [[[label topAnchor] constraintEqualToAnchor:[root topAnchor]] setActive:YES];
    [[[agenda topAnchor] constraintEqualToAnchor:[label bottomAnchor]] setActive:YES];
    [[[agenda bottomAnchor] constraintEqualToAnchor:[root bottomAnchor]] setActive:YES];
    [controller setPreferredContentSize:NSMakeSize(0, 144)];
    [window orderFront:nil];
    [window layoutIfNeeded];
    NSRect initial = [window frame];
    double height = [label frame].size.height;
    if (height <= 0 || [agenda frame].size.height != 144) return 1;
    [controller setPreferredContentSize:NSMakeSize(0, 56)];
    [window layoutIfNeeded];
    NSRect smaller = [window frame];
    if (initial.size.height - smaller.size.height != 88) return 2;
    if (smaller.origin.y - initial.origin.y != 88) return 3;
    if ([label frame].size.height != height || [agenda frame].size.height != 56) return 4;
    [controller setPreferredContentSize:NSMakeSize(0, 144)];
    [window layoutIfNeeded];
    if ([window frame].size.height != initial.size.height) return 5;
    [window orderOut:nil];
    return 0;
}
