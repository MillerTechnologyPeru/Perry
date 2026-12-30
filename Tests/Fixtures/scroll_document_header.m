#import <AppKit/AppKit.h>

int main(void) {
    NSRect frame = NSMakeRect(0, 0, 400, 240);
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:frame];
    NSTableView *table = [[NSTableView alloc] initWithFrame:frame];
    NSView *plain = [[NSView alloc] initWithFrame:frame];
    double full = [[scroll contentView] frame].size.height;
    [scroll setDocumentView:table];
    NSTableHeaderView *header = [table headerView];
    double reduced = [[scroll contentView] frame].size.height;
    if (![header superview] || reduced >= full) return 1;

    [scroll setDocumentView:plain];
    if ([header superview] || [[scroll contentView] frame].size.height != full) return 2;
    [scroll setDocumentView:table];
    if (![header superview] || [[scroll contentView] frame].size.height != reduced) return 3;
    [scroll setDocumentView:nil];
    if ([header superview] || [[scroll contentView] frame].size.height != full) return 4;
    return 0;
}
