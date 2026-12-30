// Intel macOS. Compare the modern accessors with the legacy type and content area.
#import <AppKit/AppKit.h>

static int content(NSTabView *tabs, double x, double y, double w, double h) {
    NSRect r = [tabs contentRect];
    return r.origin.x == x && r.origin.y == y && r.size.width == w && r.size.height == h;
}

int main(void) {
    [NSApplication sharedApplication];
    NSTabView *tabs = [[NSTabView alloc] initWithFrame:NSMakeRect(0, 0, 300, 200)];
    if (![tabs respondsToSelector:@selector(setTabPosition:)]) return 1;
    [tabs setTabViewType:NSLeftTabsBezelBorder];
    if ([tabs tabPosition] != NSTabPositionLeft || [tabs tabViewBorderType] != NSTabViewBorderTypeBezel) return 2;
    if (!content(tabs, 32, 7, 258, 180)) return 3;
    [tabs setTabPosition:NSTabPositionNone];
    if ([tabs tabViewType] != NSNoTabsBezelBorder || !content(tabs, 10, 7, 280, 180)) return 4;
    [tabs setTabViewBorderType:NSTabViewBorderTypeLine];
    if ([tabs tabViewType] != NSNoTabsLineBorder || !content(tabs, 1, 1, 298, 198)) return 5;
    [tabs setTabViewType:NSNoTabsNoBorder];
    [tabs setTabPosition:NSTabPositionNone];
    if ([tabs tabViewBorderType] != NSTabViewBorderTypeNone || !content(tabs, 0, 0, 300, 200)) return 6;
    [tabs setTabPosition:NSTabPositionTop];
    [tabs setTabViewBorderType:NSTabViewBorderTypeLine];
    if ([tabs tabViewType] != NSTopTabsBezelBorder || !content(tabs, 10, 33, 280, 154)) return 7;
    return 0;
}
