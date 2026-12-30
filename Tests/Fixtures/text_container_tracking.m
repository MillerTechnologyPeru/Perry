// Intel macOS, link AppKit.
#import <AppKit/AppKit.h>

int main(void) {
    [NSApplication sharedApplication];
    // A growing field starts without its final width, then fills its row.
    NSTextView *view = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 0, 34)];
    NSTextContainer *container = [view textContainer];
    NSLayoutManager *manager = [view layoutManager];
    [container setWidthTracksTextView:YES];
    [view setTextContainerInset:NSMakeSize(4, 0)];
    [view setFrameSize:NSMakeSize(292, 34)];
    [view setString:@"example.invalid"];
    [manager ensureLayoutForTextContainer:container];
    NSRect wide = [manager usedRectForTextContainer:container];
    if (wide.size.height <= 0 || wide.size.height > 34) return 1;
    if ([container containerSize].width != 284 || [container size].width != 284) return 2;

    [view setFrameSize:NSMakeSize(44, 34)];
    [manager ensureLayoutForTextContainer:container];
    if ([manager usedRectForTextContainer:container].size.height <= wide.size.height) return 3;
    [container setWidthTracksTextView:NO];
    if ([container size].width != 36) return 4;
    [container setContainerSize:NSMakeSize(284, 1000)];
    [view setFrameSize:NSMakeSize(54, 34)];
    [manager ensureLayoutForTextContainer:container];
    if ([container size].width != 284) return 5;
    if ([manager usedRectForTextContainer:container].size.height != wide.size.height) return 6;
    return 0;
}
