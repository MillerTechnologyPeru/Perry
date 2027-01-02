// Intel macOS, link AppKit. Check the standard About panel: what it shows
// for the options it is given, and that a second request replaces it.
#import <AppKit/AppKit.h>

static BOOL shows(NSView *view, NSString *text) {
    if ([view isKindOfClass:[NSTextField class]] && [[(NSTextField *)view stringValue] isEqualToString:text]) return YES;
    if ([view isKindOfClass:[NSTextView class]] && [[(NSTextView *)view string] isEqualToString:text]) return YES;
    for (NSView *child in [view subviews]) if (shows(child, text)) return YES;
    return NO;
}

static NSWindow *panel(void) {
    NSWindow *found = nil;
    for (NSWindow *window in [NSApp windows]) {
        if (![window isVisible] || ![window isKindOfClass:[NSPanel class]]) continue;
        if (found) return nil;
        found = window;
    }
    return found;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp orderFrontStandardAboutPanelWithOptions:@{@"ApplicationName": @"Probe", @"ApplicationVersion": @"1.2",
                                                         @"Version": @"34", @"Copyright": @"Copyright X"}];
        NSWindow *first = panel();
        if (!first) return 1;
        if ([[first contentView] frame].size.width != 284 || [[first title] length] != 0) return 2;
        if ([first styleMask] != (NSWindowStyleMaskTitled | NSWindowStyleMaskClosable)) return 3;
        NSView *content = [first contentView];
        if (!shows(content, @"Probe") || !shows(content, @"Version 1.2 (34)") || !shows(content, @"Copyright X")) return 4;

        NSAttributedString *credits = [[NSAttributedString alloc] initWithString:@"Some credits"];
        [NSApp orderFrontStandardAboutPanelWithOptions:@{@"ApplicationName": @"Probe", @"ApplicationVersion": @"1.2",
                                                         @"Version": @"", @"Credits": credits}];
        NSWindow *second = panel();
        if (!second) return 5;
        content = [second contentView];
        if (!shows(content, @"Version 1.2") || !shows(content, @"Some credits") || shows(content, @"Copyright X")) return 6;
        return 0;
    }
}
