// Intel macOS, link AppKit. The delegate measures text at the current table width.
#import <AppKit/AppKit.h>

static NSInteger measurements;
@interface WidthHandler : NSObject <NSTableViewDataSource, NSTableViewDelegate>
@end
@implementation WidthHandler
- (NSInteger)numberOfRowsInTableView:(NSTableView *)table { return 2; }
- (CGFloat)tableView:(NSTableView *)table heightOfRow:(NSInteger)row {
    ++measurements;
    return row == 0 && [table frame].size.width < 160 ? 218 : 23;
}
@end

int main(void) {
    [NSApplication sharedApplication];
    NSTableView *table = [[NSTableView alloc] initWithFrame:NSMakeRect(0, 0, 80, 260)];
    WidthHandler *handler = [WidthHandler new];
    [table setDataSource:handler];
    [table setDelegate:handler];
    [table reloadData];
    if ([table rectOfRow:1].origin.y < 218) return 1;
    [table setFrameSize:NSMakeSize(243, 260)];
    NSRect second = [table rectOfRow:1];
    if (second.origin.y < 23 || second.origin.y > 30) return 2;
    NSInteger previous = measurements;
    [table setFrameSize:NSMakeSize(243, 300)];
    if (measurements != previous) return 3;
    [table setFrameSize:NSMakeSize(80, 300)];
    if ([table rectOfRow:1].origin.y < 218) return 4;
    return 0;
}
