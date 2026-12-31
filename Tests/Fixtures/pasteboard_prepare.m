// Intel macOS, link AppKit. Use named boards to leave the clipboard alone.
#import <AppKit/AppKit.h>

int main(void) {
    [NSApplication sharedApplication];
    NSPasteboard *board = [NSPasteboard pasteboardWithName:@"test.prepare"];
    NSPasteboard *other = [NSPasteboard pasteboardWithName:@"test.other"];
    NSString *type = @"public.utf8-plain-text";
    if (![other setString:@"keep" forType:type]) return 1;
    for (unsigned long options = 0; options <= 1; options++) {
        if (![board setString:@"Café" forType:type]) return 2;
        if (![board setString:@"old" forType:@"test.private"]) return 3;
        long previous = [board changeCount];
        long count = [board prepareForNewContentsWithOptions:options];
        if (count != previous + 1 || count != [board changeCount]) return 4;
        if ([board stringForType:type] || [board stringForType:@"test.private"]) return 5;
        if (![[other stringForType:type] isEqualToString:@"keep"]) return 6;
        if (![board setString:@"Draft" forType:type]) return 7;
        if (![[board stringForType:type] isEqualToString:@"Draft"]) return 8;
    }
    return 0;
}
