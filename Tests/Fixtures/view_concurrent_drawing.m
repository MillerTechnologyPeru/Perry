#import <AppKit/AppKit.h>

int main(void) {
    [NSApplication sharedApplication];
    NSRect frame = NSMakeRect(0, 0, 200, 100);
    NSView *first = [[NSView alloc] initWithFrame:frame];
    NSView *second = [[NSView alloc] initWithFrame:frame];
    if (![first respondsToSelector:@selector(setCanDrawConcurrently:)]) return 1;
    if ([first canDrawConcurrently] || [second canDrawConcurrently]) return 2;
    [first setCanDrawConcurrently:YES];
    if (![first canDrawConcurrently] || [second canDrawConcurrently]) return 3;
    [first setCanDrawConcurrently:NO];
    if ([first canDrawConcurrently]) return 4;
    return 0;
}
