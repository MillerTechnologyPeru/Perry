// Intel macOS, link AppKit. On a private display, wait for "ready",
// put "Tokyo 東京" on the clipboard from another client, then send a newline.
#import <AppKit/AppKit.h>
extern long read(int, void *, unsigned long);
extern long write(int, const void *, unsigned long);

int main(void) {
    [NSApplication sharedApplication];
    NSPasteboard *board = [NSPasteboard generalPasteboard];
    NSPasteboard *other = [NSPasteboard pasteboardWithName:@"test.external"];
    NSString *text = @"public.utf8-plain-text";
    [board clearContents];
    if (![board setString:@"first" forType:text]) return 1;
    if (![board setString:@"stale" forType:@"test.private"]) return 2;
    NSData *data = [@"old" dataUsingEncoding:NSUTF8StringEncoding];
    if (![board setData:data forType:@"test.bytes"]) return 3;
    if (![other setString:@"keep" forType:text]) return 4;
    long previous = [board changeCount], named = [other changeCount];
    if (![board dataForType:@"test.bytes"] || [board changeCount] != previous) return 5;
    char signal;
    if (write(1, "ready\n", 6) != 6 || read(0, &signal, 1) != 1) return 6;
    if ([board changeCount] != previous + 1) return 7;
    if ([board stringForType:@"test.private"] || [board dataForType:@"test.bytes"]) return 8;
    if (![[board stringForType:text] isEqualToString:@"Tokyo 東京"]) return 9;
    if ([board changeCount] != previous + 1) return 10;
    if ([other changeCount] != named || ![[other stringForType:text] isEqualToString:@"keep"]) return 11;
    return 0;
}
