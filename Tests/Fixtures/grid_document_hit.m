// Intel macOS, link AppKit. Run with an isolated display.
#import <AppKit/AppKit.h>

static int check(CGFloat width, CGFloat height) {
    NSClipView *clip = [[NSClipView alloc] initWithFrame:NSMakeRect(0, 0, 300, 100)];
    NSTextField *field = [NSTextField labelWithString:@"Break"];
    NSGridView *grid = [NSGridView gridViewWithViews:@[@[field]]];
    [grid setFrameSize:NSMakeSize(width, height)];
    [clip setDocumentView:grid];
    [grid setNeedsLayout:YES];
    [clip layoutSubtreeIfNeeded];
    NSRect frame = [grid frame];
    NSSize fit = [grid fittingSize];
    if (fit.width <= 0 || fit.height <= 0) return 1;
    if (frame.size.width != (width ? width : fit.width)) return 2;
    if (frame.size.height != (height ? height : fit.height)) return 3;
    NSRect cell = [field frame];
    NSPoint center = NSMakePoint(cell.origin.x + cell.size.width / 2,
                                 cell.origin.y + cell.size.height / 2);
    if ([clip hitTest:[grid convertPoint:center toView:nil]] != field) return 4;
    if ([clip hitTest:NSMakePoint(290, 90)] != clip) return 5;
    return 0;
}

int main(void) {
    [NSApplication sharedApplication];
    int result = check(0, 0);
    if (result) return result;
    result = check(240, 0);
    if (result) return 10 + result;
    result = check(0, 60);
    if (result) return 20 + result;
    result = check(240, 60);
    return result ? 30 + result : 0;
}
