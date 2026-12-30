// Intel macOS, link AppKit. The second row is clickable but never selected.
#import <AppKit/AppKit.h>

static NSInteger single, twice;
@interface TableHandler : NSObject <NSTableViewDataSource, NSTableViewDelegate>
@end
@implementation TableHandler
- (NSInteger)numberOfRowsInTableView:(NSTableView *)table { return 2; }
- (BOOL)tableView:(NSTableView *)table shouldSelectRow:(NSInteger)row { return row == 0; }
- (void)open:(NSTableView *)table { if ([table clickedRow] == 1) ++single; }
- (void)expand:(NSTableView *)table { if ([table clickedRow] == 1) ++twice; }
@end

static void click(NSTableView *table, NSInteger row, NSInteger count) {
    NSRect rect = [table rectOfRow:row];
    NSPoint point = [table convertPoint:NSMakePoint(5, rect.origin.y + 2) toView:nil];
    [table mouseDown:[NSEvent mouseEventWithType:NSEventTypeLeftMouseDown location:point
        modifierFlags:0 timestamp:0 windowNumber:0 context:nil eventNumber:1 clickCount:count pressure:1]];
}

int main(void) {
    [NSApplication sharedApplication];
    NSTableView *table = [[NSTableView alloc] initWithFrame:NSMakeRect(0, 0, 160, 90)];
    TableHandler *handler = [TableHandler new];
    [table setDataSource:handler];
    [table setDelegate:handler];
    [table setTarget:handler];
    [table setAction:@selector(open:)];
    [table setDoubleAction:@selector(expand:)];
    [table reloadData];
    click(table, 0, 1);
    if ([table selectedRow] != 0) return 1;
    click(table, 1, 1);
    if ([table selectedRow] != 0 || single != 1 || twice) return 2;
    click(table, 1, 2);
    if ([table selectedRow] != 0 || single != 1 || twice != 1) return 3;
    return 0;
}
