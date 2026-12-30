#import <AppKit/AppKit.h>

int main(void) {
    [NSApplication sharedApplication];
    NSSegmentedControl *control = [[NSSegmentedControl alloc] initWithFrame:NSMakeRect(0, 0, 80, 24)];
    [control setSegmentCount:2];
    [control setWidth:32 forSegment:0];
    id original = [control cell];
    NSSize size = [control intrinsicContentSize];
    if (!original || size.width <= 0) return 1;

    // A boxed number from a bridge must not receive cell messages.
    [control setCell:(id)@0];
    if ([control cell] != original || [control segmentCount] != 2) return 2;
    if ([control intrinsicContentSize].width != size.width) return 3;

    NSSegmentedCell *replacement = [[NSSegmentedCell alloc] init];
    [control setCell:replacement];
    if ([control cell] != replacement) return 4;
    [control setCell:nil];
    if ([control cell]) return 5;
    return 0;
}
