// Intel macOS, link AppKit. An editor checks for an image even on text paste.
#import <AppKit/AppKit.h>

int main(void) {
    [NSApplication sharedApplication];
    NSPasteboard *board = [NSPasteboard pasteboardWithName:@"test.image"];
    [board clearContents];
    if ([NSImage canInitWithPasteboard:board]) return 1;
    if (![board setString:@"Café" forType:@"public.utf8-plain-text"]) return 2;
    long before = [board changeCount];
    if ([NSImage canInitWithPasteboard:board] || [[NSImage alloc] initWithPasteboard:board]) return 3;
    if (before != [board changeCount]) return 4;

    // A 2 by 1 grayscale PNG.
    static const unsigned char png[] = {
        137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82,
        0, 0, 0, 2, 0, 0, 0, 1, 8, 0, 0, 0, 0, 209, 73, 32,
        86, 0, 0, 0, 11, 73, 68, 65, 84, 120, 156, 99, 96, 248, 15, 0,
        1, 2, 1, 0, 66, 190, 188, 104, 0, 0, 0, 0, 73, 69, 78, 68,
        174, 66, 96, 130,
    };
    NSData *data = [NSData dataWithBytes:png length:sizeof png];
    if (![board setData:data forType:@"public.png"]) return 5;
    if (![NSImage canInitWithPasteboard:board]) return 6;
    NSImage *image = [[NSImage alloc] initWithPasteboard:board];
    if (!image || [image size].width != 2 || [image size].height != 1) return 7;
    if (![[board stringForType:@"public.utf8-plain-text"] isEqualToString:@"Café"]) return 8;
    [board clearContents];
    if ([NSImage canInitWithPasteboard:board]) return 9;
    return 0;
}
