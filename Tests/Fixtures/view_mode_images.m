// Intel macOS. The glyph overview loads its view controls by AppKit name.
#import <AppKit/AppKit.h>

int main(void) {
    [NSApplication sharedApplication];
    if (![NSImageNameIconViewTemplate isEqualToString:@"NSIconViewTemplate"]) return 1;
    if (![NSImageNameListViewTemplate isEqualToString:@"NSListViewTemplate"]) return 2;
    NSImage *icons = [NSImage imageNamed:NSImageNameIconViewTemplate];
    NSImage *list = [NSImage imageNamed:NSImageNameListViewTemplate];
    if (![icons isTemplate] || ![list isTemplate] || icons == list) return 3;
    NSSize a = [icons size], b = [list size];
    if (a.width != 16 || a.height != 16 || b.width != 16 || b.height != 16) return 4;
    return [NSImage imageNamed:NSImageNameIconViewTemplate] == icons ? 0 : 5;
}
