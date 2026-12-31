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
    NSRect original = [window frame];
    NSRect content = [[window contentView] frame];
    double strip = [window frame].size.height - [[window contentView] frame].size.height;
    if (strip <= 0) return 1;
    for (int pass = 0; pass < 2; ++pass) {
        [window toggleFullScreen:nil];
        if (!([window styleMask] & NSWindowStyleMaskFullScreen)) return 2;
        // Simulate the desktop resizing the full-screen window without
        // sending a matching resize when it restores the native window.
        [window setFrame:NSMakeRect(0, 0, 800, 700) display:NO];
        if ([window frame].size.height != [[window contentView] frame].size.height) return 3;
        [window toggleFullScreen:nil];
        if ([window styleMask] & NSWindowStyleMaskFullScreen) return 4;
        if ([window frame].size.height - [[window contentView] frame].size.height != strip) return 5;
        NSRect restored = [window frame];
        if (restored.size.width != original.size.width || restored.size.height != original.size.height ||
            restored.origin.x != original.origin.x || restored.origin.y != original.origin.y) return 6;
        NSRect view = [[window contentView] frame];
        if (view.size.width != content.size.width || view.size.height != content.size.height) return 7;
    }
    // A titled window shares the parent's menu while attached as a sheet.
    NSWindow *sheet = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 220, 100)
        styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    [window beginSheet:sheet completionHandler:nil];
    if ([sheet sheetParent] != window) return 8;
    if ([sheet frame].size.height != [[sheet contentView] frame].size.height) return 9;
    if ([window frame].size.height - [[window contentView] frame].size.height != strip) return 10;
    [window endSheet:sheet];
    [sheet makeKeyAndOrderFront:nil];
    if ([sheet sheetParent] || [sheet frame].size.height - [[sheet contentView] frame].size.height != strip) return 11;
    return 0;
}
