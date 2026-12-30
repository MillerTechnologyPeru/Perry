// Window plugins hide the title bar by walking up from the close button.
#import <AppKit/AppKit.h>

static NSWindow *makeWindow(unsigned long style) {
    return [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 320, 200)
                                      styleMask:style
                                        backing:NSBackingStoreBuffered
                                          defer:NO];
}

int main(void) {
    [NSApplication sharedApplication];
    NSWindow *window = makeWindow(NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                                  NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable);
    NSButton *close = [window standardWindowButton:NSWindowCloseButton];
    NSButton *mini = [window standardWindowButton:NSWindowMiniaturizeButton];
    NSButton *zoom = [window standardWindowButton:NSWindowZoomButton];
    if (!close || !mini || !zoom || close == mini || mini == zoom || close == zoom) return 1;
    if (close.window != window || close.target != window || !close.enabled) return 2;
    NSView *container = close.superview.superview;
    if (!container || mini.superview != close.superview || zoom.superview != close.superview) return 3;
    container.hidden = YES;
    close.hidden = YES;
    if (![window standardWindowButton:NSWindowCloseButton].hidden || mini.hidden) return 4;
    if ([window.contentView isHiddenOrHasHiddenAncestor]) return 5;
    NSWindow *other = makeWindow(NSWindowStyleMaskTitled);
    NSButton *disabled = [other standardWindowButton:NSWindowCloseButton];
    if (!disabled || disabled == close || disabled.enabled) return 6;
    if ([makeWindow(0) standardWindowButton:NSWindowCloseButton]) return 7;
    return 0;
}
