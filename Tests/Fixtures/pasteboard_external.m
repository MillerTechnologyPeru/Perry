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
    NSPasteboardItem *snapshot = [[board pasteboardItems] firstObject];
    if (![[snapshot stringForType:text] isEqualToString:@"first"]) return 12;
    if (![[snapshot dataForType:@"test.bytes"] isEqualToData:data]) return 13;
    char signal;
    if (write(1, "ready\n", 6) != 6 || read(0, &signal, 1) != 1) return 6;
    if ([board changeCount] != previous + 1) return 7;
    if ([board stringForType:@"test.private"] || [board dataForType:@"test.bytes"]) return 8;
    if (![[board stringForType:text] isEqualToString:@"Tokyo 東京"]) return 9;
    if ([board changeCount] != previous + 1) return 10;
    if ([other changeCount] != named || ![[other stringForType:text] isEqualToString:@"keep"]) return 11;
    NSPasteboardItem *current = [[board pasteboardItems] firstObject];
    if (![[current stringForType:text] isEqualToString:@"Tokyo 東京"]) return 14;
    if ([current dataForType:@"test.bytes"] || [current stringForType:@"test.private"]) return 15;
    if (![[snapshot stringForType:text] isEqualToString:@"first"]) return 16;

    // Ghostty writes text as bytes and reads it through pasteboard items.
    [board clearContents];
    if ([[board pasteboardItems] firstObject]) return 17;
    NSData *utf8 = [@"Café 42" dataUsingEncoding:NSUTF8StringEncoding];
    if (![board setData:utf8 forType:text]) return 18;
    if (![[board stringForType:text] isEqualToString:@"Café 42"]) return 19;
    if (![[board dataForType:text] isEqualToData:utf8]) return 20;
    if (![[[[board pasteboardItems] firstObject] stringForType:text] isEqualToString:@"Café 42"]) return 21;
    const unsigned char invalid[] = {0xff, 0x80};
    NSData *raw = [NSData dataWithBytes:invalid length:sizeof invalid];
    if (![other setData:raw forType:text] || ![[other dataForType:text] isEqualToData:raw]) return 22;
    if ([other stringForType:text]) return 23;
    return 0;
}
