// Intel Mac fixture for Perry's in-window menu bar. Run on an isolated
// X11 display without a desktop menu service.
#import <AppKit/AppKit.h>

int main(void) {
    NSApplication *app = [NSApplication sharedApplication];
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@"Main"];
    NSMenuItem *item = [menu addItemWithTitle:@"View" action:NULL keyEquivalent:@""];
    [item setSubmenu:[[NSMenu alloc] initWithTitle:@"View"]];
    [app setMainMenu:menu];
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(60, 60, 380, 300)
        styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskResizable backing:NSBackingStoreBuffered defer:NO];
    [window makeKeyAndOrderFront:nil];
    double strip = [window frame].size.height - [[window contentView] frame].size.height;
    if (strip <= 0) return 1;
    for (int pass = 0; pass < 2; ++pass) {
        [window toggleFullScreen:nil];
        if (!([window styleMask] & NSWindowStyleMaskFullScreen)) return 2;
        if ([window frame].size.height != [[window contentView] frame].size.height) return 3;
        [window toggleFullScreen:nil];
        if ([window styleMask] & NSWindowStyleMaskFullScreen) return 4;
        if ([window frame].size.height - [[window contentView] frame].size.height != strip) return 5;
    }
    return 0;
}
