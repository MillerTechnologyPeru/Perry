// Draws with Mac OS X's own CoreGraphics into a bitmap, checks pixels whose
// values are exact (opaque, pixel-aligned fills), and writes the bitmap as a
// PNG through ImageIO. For a Mac OS X 10.5 root in native mode
// (PERRY_NATIVE), built against that release's SDK.
//
// usage: native_graphics OUT.png
#include <ApplicationServices/ApplicationServices.h>
#include <stdio.h>
#include <string.h>

enum { WIDTH = 64, HEIGHT = 48 };

static unsigned char pixels[WIDTH * HEIGHT * 4];

static int check_pixel(int x, int y, unsigned r, unsigned g, unsigned b, unsigned a) {
    // Row 0 of the bitmap is the top: CoreGraphics's y runs up from the bottom.
    const unsigned char *p = pixels + ((HEIGHT - 1 - y) * WIDTH + x) * 4;
    if (p[0] == r && p[1] == g && p[2] == b && p[3] == a)
        return 0;
    printf("pixel %d,%d: %u %u %u %u, expected %u %u %u %u\n", x, y, p[0], p[1], p[2], p[3], r, g, b, a);
    return 1;
}

static size_t put_bytes(void *file, const void *bytes, size_t count) {
    return fwrite(bytes, 1, count, file);
}

int main(int argc, char **argv) {
    if (argc != 2) {
        fprintf(stderr, "usage: native_graphics OUT.png\n");
        return 2;
    }
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixels, WIDTH, HEIGHT, 8, WIDTH * 4, space,
                                                 kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    if (!context) {
        printf("no bitmap context\n");
        return 1;
    }
    CGContextSetRGBFillColor(context, 1, 1, 1, 1);
    CGContextFillRect(context, CGRectMake(0, 0, WIDTH, HEIGHT));
    CGContextSetRGBFillColor(context, 1, 0, 0, 1);
    CGContextFillRect(context, CGRectMake(4, 4, 24, 16));
    CGContextSetRGBFillColor(context, 0, 0, 1, 1);
    CGContextFillRect(context, CGRectMake(36, 24, 24, 20));
    // A circle and a diagonal line, whose antialiased edges are only looked at.
    CGContextSetRGBFillColor(context, 0, 0.5, 0, 1);
    CGContextFillEllipseInRect(context, CGRectMake(8, 26, 18, 18));
    CGContextSetRGBStrokeColor(context, 0, 0, 0, 1);
    CGContextSetLineWidth(context, 2);
    CGContextMoveToPoint(context, 30, 2);
    CGContextAddLineToPoint(context, 62, 22);
    CGContextStrokePath(context);
    CGContextFlush(context);

    int failures = 0;
    failures += check_pixel(0, 0, 255, 255, 255, 255);
    failures += check_pixel(63, 47, 255, 255, 255, 255);
    failures += check_pixel(4, 4, 255, 0, 0, 255);
    failures += check_pixel(27, 19, 255, 0, 0, 255);
    failures += check_pixel(28, 19, 255, 255, 255, 255);
    failures += check_pixel(36, 24, 0, 0, 255, 255);
    failures += check_pixel(59, 43, 0, 0, 255, 255);
    failures += check_pixel(17, 35, 0, 128, 0, 255);

    // The PNG goes out through stdio, not a URL: CarbonCore's File Manager,
    // which a URL's file goes through, looks its volume up in IOKit.
    FILE *file = fopen(argv[1], "wb");
    if (!file) {
        printf("cannot write %s\n", argv[1]);
        return 1;
    }
    CGDataConsumerCallbacks callbacks = { put_bytes, NULL };
    CGDataConsumerRef consumer = CGDataConsumerCreate(file, &callbacks);
    CGImageRef image = CGBitmapContextCreateImage(context);
    CGImageDestinationRef destination = CGImageDestinationCreateWithDataConsumer(consumer, CFSTR("public.png"), 1, NULL);
    if (!image || !destination) {
        printf("no image or no PNG destination\n");
        return 1;
    }
    CGImageDestinationAddImage(destination, image, NULL);
    if (!CGImageDestinationFinalize(destination)) {
        printf("the PNG was not written\n");
        return 1;
    }
    unsigned long sum = 0;
    for (size_t i = 0; i < sizeof(pixels); i++)
        sum = sum * 31 + pixels[i];
    printf("%s: %d pixel(s) wrong, bitmap checksum %08lx\n", failures ? "FAIL" : "PASS", failures, sum & 0xffffffff);
    CFRelease(destination);
    CGDataConsumerRelease(consumer);
    fclose(file);
    CGImageRelease(image);
    CGContextRelease(context);
    CGColorSpaceRelease(space);
    return failures != 0;
}
