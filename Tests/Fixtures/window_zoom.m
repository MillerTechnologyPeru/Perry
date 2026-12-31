// Intel macOS. Avalonia asks the window to zoom during startup.
#import <AppKit/AppKit.h>

int main(void) {
    [NSApplication sharedApplication];
    NSRect initial = NSMakeRect(20, 30, 300, 200);
    NSWindow *window = [[NSWindow alloc] initWithContentRect:initial styleMask:9 backing:2 defer:1];
    NSRect original = [window frame];
    [window setMaxSize:NSMakeSize(480, 360)];
    if ([window isZoomed]) return 1;
    [window performZoom:nil];
    NSRect zoomed = [window frame];
    if (![window isZoomed] || zoomed.size.width != 480 || zoomed.size.height != 360) return 2;
    [window performZoom:nil];
    NSRect restored = [window frame];
    if ([window isZoomed] || restored.origin.x != original.origin.x || restored.origin.y != original.origin.y ||
        restored.size.width != original.size.width || restored.size.height != original.size.height) return 3;
    NSWindow *fixed = [[NSWindow alloc] initWithContentRect:initial styleMask:1 backing:2 defer:1];
    [fixed performZoom:nil];
    if ([fixed isZoomed] || [fixed frame].size.width != initial.size.width) return 4;
    return 0;
}
