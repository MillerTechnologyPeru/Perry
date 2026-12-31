// Intel macOS, link AppKit. Change the columns after loading a row.
#import <AppKit/AppKit.h>

static NSInteger counts;
static NSView *titleView, *durationView;
static NSTableColumn *titleColumn;

@interface ColumnSource : NSObject <NSTableViewDataSource, NSTableViewDelegate>
@end
@implementation ColumnSource
- (NSInteger)numberOfRowsInTableView:(NSTableView *)table { ++counts; return 1; }
- (NSView *)tableView:(NSTableView *)table viewForTableColumn:(NSTableColumn *)column row:(NSInteger)row {
    return column == titleColumn ? titleView : durationView;
}
@end

static NSView *cell(NSTableView *table, NSInteger index) {
    return [table viewAtColumn:index row:0 makeIfNecessary:YES];
}

int main(void) {
    [NSApplication sharedApplication];
    NSTableView *table = [[NSTableView alloc] initWithFrame:NSMakeRect(0, 0, 300, 120)];
    ColumnSource *source = [ColumnSource new];
    titleColumn = [[NSTableColumn alloc] initWithIdentifier:@"Title"];
    NSTableColumn *duration = [[NSTableColumn alloc] initWithIdentifier:@"Duration"];
    titleView = [NSView new];
    durationView = [NSView new];
    [table setDataSource:source];
    [table setDelegate:source];
    [table reloadData];
    if (![table rowViewAtRow:0 makeIfNecessary:YES]) return 1;
    NSInteger before = counts;
    [table addTableColumn:titleColumn];
    if (cell(table, 0) != titleView) return 2;
    [table addTableColumn:duration];
    if (cell(table, 1) != durationView) return 3;
    [table moveColumn:1 toColumn:0];
    if (cell(table, 0) != durationView || cell(table, 1) != titleView) return 4;
    [duration setHidden:YES];
    if (cell(table, 0) != titleView) return 5;
    [duration setHidden:NO];
    if (cell(table, 0) != durationView || cell(table, 1) != titleView) return 6;
    [table removeTableColumn:duration];
    if (cell(table, 0) != titleView || [duration tableView]) return 7;
    if (counts != before) return 8;
    return 0;
}
