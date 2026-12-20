#include <CoreGraphics/CoreGraphics.h>
#include <CoreFoundation/CoreFoundation.h>
#include <assert.h>
#include <math.h>
#include <stdio.h>

static void checkColor(CGColorRef color, CFStringRef name, const CGFloat *values, size_t count) {
    assert(color && CFGetTypeID(color) == CGColorGetTypeID());
    assert(CGColorGetNumberOfComponents(color) == count);
    assert(CGColorGetAlpha(color) == values[count - 1]);
    CFStringRef actualName = CGColorSpaceCopyName(CGColorGetColorSpace(color));
    assert(actualName && CFEqual(actualName, name));
    CFRelease(actualName);
    const CGFloat *components = CGColorGetComponents(color);
    assert(components && components == CGColorGetComponents(color));
    for (size_t i = 0; i < count; i++) assert(fabs(components[i] - values[i]) < 1e-6);
}

static void drawCell(void *info, CGContextRef context) { }
static void releaseCell(void *info) { (*(int *)info)++; }

int main(void) {
    assert(CGColorGetTypeID() != CGColorSpaceGetTypeID());
    assert(CGColorEqualToColor(NULL, NULL));
    CGColorRef rgb = CGColorCreateGenericRGB(-0.2, 1.2, 0.4, 1.8);
    CGFloat clipped[] = {0, 1, 0.4, 1};
    checkColor(rgb, kCGColorSpaceGenericRGB, clipped, 4);
    CGColorRef srgb = CGColorCreateSRGB(-0.2, 1.2, 0.4, 1.8);
    checkColor(srgb, kCGColorSpaceSRGB, clipped, 4);
    assert(!CGColorEqualToColor(rgb, srgb));
    CGColorRef duplicate = CGColorCreateCopy(srgb);
    assert(CGColorEqualToColor(duplicate, srgb));
    CGColorRelease(duplicate);
    CGColorRef transparent = CGColorCreateCopyWithAlpha(srgb, -0.3);
    CGFloat transparentValues[] = {0, 1, 0.4, -0.3};
    checkColor(transparent, kCGColorSpaceSRGB, transparentValues, 4);
    CGColorRelease(transparent);
    CGColorRef gray = CGColorCreateGenericGray(0.3, 0.5);
    CGFloat grayValues[] = {0.3, 0.5};
    checkColor(gray, kCGColorSpaceGenericGray, grayValues, 2);
    CGColorRelease(gray);
    CGColorRef gamma = CGColorCreateGenericGrayGamma2_2(0.3, 0.5);
    checkColor(gamma, kCGColorSpaceGenericGrayGamma2_2, grayValues, 2);
    CGColorRelease(gamma);
    CGColorRef cmyk = CGColorCreateGenericCMYK(0.1, 1.2, 0.3, -1, 0.5);
    CGFloat cmykValues[] = {0.1, 1, 0.3, 0, 0.5};
    checkColor(cmyk, kCGColorSpaceGenericCMYK, cmykValues, 5);
    CGColorRelease(cmyk);
    const CGFloat whiteValues[] = {1, 1};
    checkColor(CGColorGetConstantColor(kCGColorWhite), kCGColorSpaceGenericGrayGamma2_2, whiteValues, 2);
    const CGFloat clearValues[] = {0, 0};
    checkColor(CGColorGetConstantColor(kCGColorClear), kCGColorSpaceGenericGrayGamma2_2, clearValues, 2);
    assert(CGColorGetConstantColor(CFSTR("unknown")) == NULL);

    CGColorSpaceRef extended = CGColorSpaceCreateWithName(kCGColorSpaceExtendedSRGB);
    CGFloat extendedValues[] = {-0.2, 1.2, 0.4, 0.5};
    CGColorRef extendedColor = CGColorCreate(extended, extendedValues);
    checkColor(extendedColor, kCGColorSpaceExtendedSRGB, extendedValues, 4);
    if (__builtin_available(macOS 26.0, iOS 26.0, *)) {
        assert(CGColorGetContentHeadroom(extendedColor) == 0);
        CGColorRef hdr = CGColorCreateWithContentHeadroom(3, extended, 0.1, 0.2, 2, 0.5);
        assert(hdr && CGColorGetContentHeadroom(hdr) == 3);
        CGColorRef changed = CGColorCreateCopyWithAlpha(hdr, 0.25);
        assert(CGColorGetContentHeadroom(changed) == 3);
        CGColorRelease(changed); CGColorRelease(hdr);
        assert(CGColorCreateWithContentHeadroom(2, CGColorGetColorSpace(srgb), 0, 0, 0, 1) == NULL);
    }
    CGColorRelease(extendedColor); CGColorSpaceRelease(extended);
    CGColorRef matched = CGColorCreateCopyByMatchingToColorSpace(CGColorGetColorSpace(srgb), kCGRenderingIntentDefault, srgb, NULL);
    assert(matched && CGColorEqualToColor(matched, srgb));
    CGColorRelease(matched);

    int released = 0;
    CGPatternCallbacks callbacks = {0, drawCell, releaseCell};
    CGPatternRef pattern = CGPatternCreate(&released, CGRectMake(0, 0, 10, 10), CGAffineTransformIdentity,
                                          10, 10, kCGPatternTilingNoDistortion, true, &callbacks);
    assert(pattern && CGPatternGetTypeID() == CFGetTypeID(pattern));
    CGColorSpaceRef patternSpace = CGColorSpaceCreatePattern(NULL);
    CGFloat patternAlpha = 0.5;
    assert(CGColorCreate(patternSpace, &patternAlpha) == NULL);
    CGColorRef patterned = CGColorCreateWithPattern(patternSpace, pattern, &patternAlpha);
    assert(patterned && CGColorGetPattern(patterned) == pattern);
    assert(CGColorGetAlpha(patterned) == patternAlpha);
    CGPatternRelease(pattern);
    CGColorSpaceRelease(patternSpace);
    assert(released == 0);
    CGColorRelease(patterned);
    assert(released == 1);
    // Large cells can be described without allocating a rendering buffer.
    CGPatternRef largePattern = CGPatternCreate(&released, CGRectMake(0, 0, 10, 10), CGAffineTransformIdentity,
                                               10000, 10000, kCGPatternTilingNoDistortion, true, &callbacks);
    assert(largePattern);
    CGPatternRelease(largePattern);
    assert(released == 2);

    CGColorSpaceRef device = CGColorSpaceCreateDeviceRGB();
    unsigned char bytes[8] = {0};
    CGContextRef ctx = CGBitmapContextCreate(bytes, 2, 1, 8, 8, device, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    assert(ctx);
    CGColorRef red = CGColorCreate(device, (CGFloat[]){1,0,0,1});
    CGContextSetFillColorWithColor(ctx, red);
    CGColorRelease(red);
    CGContextSaveGState(ctx);
    CGContextSetGrayFillColor(ctx, 1, 1);
    CGContextFillRect(ctx, CGRectMake(0,0,1,1));
    CGContextRestoreGState(ctx);
    CGContextSetFillColor(ctx, (CGFloat[]){0,1,0,1});
    CGContextFillRect(ctx, CGRectMake(1,0,1,1));
    assert(bytes[0] == 255 && bytes[1] == 255 && bytes[2] == 255 && bytes[3] == 255);
    assert(bytes[4] == 0 && bytes[5] == 255 && bytes[6] == 0 && bytes[7] == 255);
    CGContextRelease(ctx); CGColorSpaceRelease(device);
    CGColorRelease(rgb); CGColorRelease(srgb);
    puts("CoreGraphics color and pattern ABI passed");
    return 0;
}
