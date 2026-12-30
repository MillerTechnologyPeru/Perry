// Intel macOS, link AppKit. Run on a private display.
#import <AppKit/AppKit.h>

// Opaque grayscale pixels are independent of the red/blue byte order.
static int light(NSBitmapImageRep *rep, int x, int y) {
    int px = (2 * x + 1) * rep.pixelsWide / 40;
    int py = (2 * y + 1) * rep.pixelsHigh / 24;
    unsigned char *pixel = rep.bitmapData + py * rep.bytesPerRow + 4 * px;
    return pixel[1] > 127;
}

static NSBitmapImageRep *render(NSImage *image) {
    NSImage *out = [[NSImage alloc] initWithSize:NSMakeSize(20, 12)];
    [out lockFocus];
    [image drawInRect:NSMakeRect(0, 0, 20, 12)];
    [out unlockFocus];
    return [[NSBitmapImageRep alloc] initWithCGImage:[out CGImageForProposedRect:NULL context:nil hints:nil]];
}

int main(void) {
    [NSApplication sharedApplication];
    NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(8, 8)];
    if (image.resizingMode != NSImageResizingModeStretch || image.capInsets.left != 0) return 1;
    [image lockFocus];
    [[NSColor blackColor] setFill];
    NSRectFill(NSMakeRect(0, 0, 8, 8));
    [[NSColor whiteColor] setFill];
    NSRectFill(NSMakeRect(2, 2, 2, 4));
    NSRectFill(NSMakeRect(0, 6, 2, 2));
    [image unlockFocus];

    image.capInsets = NSEdgeInsetsMake(2, 2, 2, 2);
    if (image.capInsets.right != 2) return 2;
    NSBitmapImageRep *rep = render(image);
    if (!rep.bitmapData || rep.bitsPerPixel != 32) return 3;
    if (!light(rep, 0, 0) || light(rep, 3, 0) || light(rep, 0, 11)) return 4;
    if (light(rep, 0, 5) || !light(rep, 7, 5) || light(rep, 12, 5)) return 5;

    image.resizingMode = NSImageResizingModeTile;
    if (image.resizingMode != NSImageResizingModeTile) return 6;
    rep = render(image);
    if (!rep.bitmapData || rep.bitsPerPixel != 32) return 7;
    for (int x = 0; x < 20; x++) {
        int expected = x >= 2 && x < 18 && (x - 2) % 4 < 2;
        if (light(rep, x, 5) != expected) return 8;
    }
    return 0;
}
