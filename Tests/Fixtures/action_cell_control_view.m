// Intel macOS, link AppKit. Match the direct ivar access in iTerm 0.11.
#import <AppKit/AppKit.h>

extern int controlViewOffset __asm__("_OBJC_IVAR_$_NSActionCell._controlView");

int main(void) {
    [NSApplication sharedApplication];
    NSActionCell *cell = [NSActionCell new];
    NSView *view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 40, 20)];
    if (controlViewOffset < (int)sizeof(void *)) return 1;
    NSView **slot = (NSView **)((char *)cell + controlViewOffset);
    if (*slot || [cell controlView]) return 2;
    *slot = view;
    if ([cell controlView] != view) return 3;
    [cell setControlView:nil];
    if (*slot) return 4;
    [cell setControlView:view];
    if (*slot != view) return 5;
    *slot = nil;
    if ([cell controlView]) return 6;
    return 0;
}
