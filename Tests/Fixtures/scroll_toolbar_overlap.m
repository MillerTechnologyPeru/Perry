// Intel macOS, link AppKit. Check the usable clip frame with an overlay toolbar.
#import <AppKit/AppKit.h>

static int fits(NSScrollView *scroll, CGFloat top) {
    NSRect clip = [[scroll contentView] frame];
    return clip.origin.y == top && clip.size.height == 120 - top;
}

int main(void) {
    [NSApplication sharedApplication];
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 400, 300)
        styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskFullSizeContentView
        backing:NSBackingStoreBuffered defer:NO];
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 180, 200, 120)];
    [[window contentView] addSubview:scroll];
    if (!fits(scroll, 0)) return 1;
    NSToolbar *bar = [[NSToolbar alloc] initWithIdentifier:@"Overlay"];
    [window setToolbar:bar];
    [bar setVisible:YES];
    CGFloat overlap = 300 - [window contentLayoutRect].size.height;
    if (overlap <= 10 || !fits(scroll, overlap)) return 2;
    // Switching to icons with labels must reserve an extra band and
    // immediately update the inset of the existing scroll view.
    [bar setDisplayMode:NSToolbarDisplayModeIconOnly];
    CGFloat icons = 300 - [window contentLayoutRect].size.height;
    [bar setDisplayMode:NSToolbarDisplayModeIconAndLabel];
    CGFloat labeled = 300 - [window contentLayoutRect].size.height;
    if (labeled <= icons || !fits(scroll, labeled)) return 11;
    [bar setDisplayMode:NSToolbarDisplayModeDefault];
    if (!fits(scroll, overlap)) return 12;
    [scroll setFrameOrigin:NSMakePoint(0, 170)];
    if (!fits(scroll, overlap - 10)) return 3;
    [scroll setAutomaticallyAdjustsContentInsets:NO];
    if (!fits(scroll, 0)) return 4;
    [scroll setAutomaticallyAdjustsContentInsets:YES];
    if (!fits(scroll, overlap - 10)) return 5;
    [bar setVisible:NO];
    if (!fits(scroll, 0)) return 6;
    [scroll setFrameOrigin:NSMakePoint(0, 0)];
    [bar setVisible:YES];
    if (!fits(scroll, 0)) return 7;
    // A scroll view added after the toolbar must also see the overlap.
    NSScrollView *late = [[NSScrollView alloc] initWithFrame:NSMakeRect(200, 180, 200, 120)];
    [[window contentView] addSubview:late];
    if (!fits(late, overlap)) return 8;
    [window setToolbar:nil];
    if (!fits(late, 0)) return 9;

    NSWindow *ordinary = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 400, 300)
        styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    [[ordinary contentView] addSubview:late];
    [ordinary setToolbar:bar];
    if (!fits(late, 0)) return 10;
    return 0;
}
