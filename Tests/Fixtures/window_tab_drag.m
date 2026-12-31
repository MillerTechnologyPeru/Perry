// Intel macOS, link AppKit. Perry's tab strip is above the content view.
#import <AppKit/AppKit.h>

static NSWindow *makeWindow(void) {
    return [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 600, 250)
        styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
}

static void mouse(NSWindow *window, NSEventType type, double x, double y) {
    [window sendEvent:[NSEvent mouseEventWithType:type location:NSMakePoint(x, y)
        modifierFlags:0 timestamp:0 windowNumber:[window windowNumber] context:nil
        eventNumber:1 clickCount:1 pressure:1]];
}

static int order(NSWindow *a, NSWindow *b, NSWindow *c) {
    NSArray *tabs = [a tabbedWindows];
    return [tabs objectAtIndex:0] == a && [tabs objectAtIndex:1] == b && [tabs objectAtIndex:2] == c;
}

int main(void) {
    [NSApplication sharedApplication];
    NSWindow *a = makeWindow(), *b = makeWindow(), *c = makeWindow();
    [a makeKeyAndOrderFront:nil];
    NSWindowTabGroup *single = [a tabGroup];
    if (!single || [single isOverviewVisible] || [single isTabBarVisible]) return 7;
    [a addTabbedWindow:b ordered:NSWindowAbove];
    [b addTabbedWindow:c ordered:NSWindowAbove];
    NSWindowTabGroup *group = [c tabGroup];
    if ([group isOverviewVisible] || ![group isTabBarVisible]) return 8;
    if (!order(a, b, c) || [group selectedWindow] != c) return 1;
    double y = [[c contentView] frame].size.height + 14;
    mouse(c, NSEventTypeLeftMouseDown, 500, y);
    mouse(c, NSEventTypeLeftMouseDragged, 310, y);
    mouse(c, NSEventTypeLeftMouseDragged, 100, y);
    mouse(c, NSEventTypeLeftMouseUp, 100, y);
    if (!order(c, a, b) || [group selectedWindow] != c) return 2;

    // Move a background tab and keep receiving events in the same window.
    mouse(c, NSEventTypeLeftMouseDown, 300, y);
    mouse(c, NSEventTypeLeftMouseDragged, 520, y);
    mouse(c, NSEventTypeLeftMouseUp, 520, y);
    if (!order(c, b, a) || [group selectedWindow] != a) return 3;
    [a selectNextTab:nil];
    if ([group selectedWindow] != c) return 4;

    mouse(c, NSEventTypeLeftMouseDown, 100, y);
    mouse(c, NSEventTypeLeftMouseDragged, 500, y - 80);
    mouse(c, NSEventTypeLeftMouseUp, 500, y - 80);
    if (!order(c, b, a)) return 5;
    mouse(c, NSEventTypeLeftMouseDown, 300, y);
    mouse(c, NSEventTypeLeftMouseUp, 300, y);
    if ([group selectedWindow] != b || !order(c, b, a)) return 6;
    return 0;
}
