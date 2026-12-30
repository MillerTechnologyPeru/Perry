// Intel macOS. Panels use the same drawer list as ordinary windows.
#import <AppKit/AppKit.h>

int main(void) {
    [NSApplication sharedApplication];
    NSPanel *panel = [NSPanel new];
    NSWindow *window = [NSWindow new];
    if (![panel respondsToSelector:@selector(drawers)] || [[panel drawers] count]) return 1;
    NSDrawer *drawer = [[NSDrawer alloc] initWithContentSize:NSMakeSize(140, 80) preferredEdge:NSMaxXEdge];
    [drawer setParentWindow:panel];
    [drawer setParentWindow:panel];
    if ([[panel drawers] count] != 1 || [[panel drawers] objectAtIndex:0] != drawer) return 2;
    [drawer setParentWindow:window];
    if ([[panel drawers] count] || [[window drawers] count] != 1) return 3;
    [drawer setParentWindow:nil];
    return [[window drawers] count] ? 4 : 0;
}
