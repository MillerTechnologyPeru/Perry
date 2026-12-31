// Intel macOS, link AppKit. A capital H should sit above the baseline
// regardless of the view orientation or the height of the drawing rect.
#import <AppKit/AppKit.h>

static int check(BOOL flipped, BOOL attributed, int height) {
    NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(48, 48)];
    [image lockFocusFlipped:flipped];
    [[NSColor whiteColor] setFill];
    NSRectFill(NSMakeRect(0, 0, 48, 48));
    NSRect rect = NSMakeRect(4, 24, 0, height);
    if (attributed) {
        NSAttributedString *text = [[NSAttributedString alloc] initWithString:@"H"];
        [text drawWithRect:rect options:0];
    } else {
        [@"H" drawWithRect:rect options:0 attributes:nil];
    }
    [image unlockFocus];
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc]
        initWithCGImage:[image CGImageForProposedRect:NULL context:nil hints:nil]];
    if (!rep.bitmapData || rep.bitsPerPixel != 32) return 1;
    int ink = 0;
    for (int y = 0; y < rep.pixelsHigh; y++) {
        unsigned char *row = rep.bitmapData + y * rep.bytesPerRow;
        for (int x = 0; x < rep.pixelsWide; x++) {
            if (row[4 * x + 1] >= 128) continue;
            if (y < rep.pixelsHigh / 6 || y >= rep.pixelsHigh / 2 + 1) return 2;
            ink++;
        }
    }
    return ink < 5 ? 3 : 0;
}

int main(void) {
    [NSApplication sharedApplication];
    for (int i = 0; i < 8; i++) {
        int error = check(i & 1, (i >> 1) & 1, i & 4 ? 20 : 0);
        if (error) return 10 * i + error;
    }
    return 0;
}
