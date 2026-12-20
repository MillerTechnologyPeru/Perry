#include <CoreGraphics/CoreGraphics.h>
#include <CoreFoundation/CoreFoundation.h>
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

static void releaseBytes(void *info, const void *bytes, size_t count) {
    (*(int *)info)++;
}

static void checkBytes(CGImageRef image, const unsigned char *expected, size_t count) {
    CFDataRef copied = CGDataProviderCopyData(CGImageGetDataProvider(image));
    assert(copied && CFDataGetLength(copied) == count);
    assert(memcmp(CFDataGetBytePtr(copied), expected, count) == 0);
    CFRelease(copied);
}

int main(void) {
    unsigned char bytes[32];
    for (int index = 0; index < sizeof(bytes); index++) bytes[index] = index;
    int released = 0;
    CGDataProviderRef provider = CGDataProviderCreateWithData(&released, bytes, sizeof(bytes), releaseBytes);
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    const CGFloat decode[] = {0,1,0,1,0,1};
    CGImageRef image = CGImageCreate(3, 2, 8, 32, 16, rgb, kCGImageAlphaPremultipliedLast, provider,
                                     decode, true, kCGRenderingIntentRelativeColorimetric);
    assert(image && CFGetTypeID(image) == CGImageGetTypeID());
    assert(CGImageGetWidth(image) == 3 && CGImageGetHeight(image) == 2);
    assert(CGImageGetBitsPerComponent(image) == 8 && CGImageGetBitsPerPixel(image) == 32);
    assert(CGImageGetBytesPerRow(image) == 16 && CGImageGetBitmapInfo(image) == kCGImageAlphaPremultipliedLast);
    assert(CGImageGetDataProvider(image) == provider);
    assert(CGImageGetColorSpace(image) == rgb);
    assert(CGImageGetShouldInterpolate(image) && !CGImageIsMask(image));
    assert(CGImageGetRenderingIntent(image) == kCGRenderingIntentRelativeColorimetric);
    assert(CGImageGetByteOrderInfo(image) == kCGImageByteOrderDefault);
    assert(CGImageGetPixelFormatInfo(image) == kCGImagePixelFormatPacked);
    assert(CGImageGetDecode(image) && CGImageGetDecode(image) == CGImageGetDecode(image));
    assert(memcmp(CGImageGetDecode(image), decode, sizeof(decode)) == 0);
    checkBytes(image, bytes, sizeof(bytes));

    CGImageRef copy = CGImageCreateCopy(image);
    assert(copy && copy != image && CGImageGetDataProvider(copy) == provider);
    CGImageRelease(copy);
    CGImageRef crop = CGImageCreateWithImageInRect(image, CGRectMake(1.1, 0, 0.2, 2));
    assert(crop && CGImageGetWidth(crop) == 1 && CGImageGetHeight(crop) == 2);
    assert(CGImageGetBytesPerRow(crop) == 16);
    checkBytes(crop, bytes + 4, 20);
    CGImageRelease(crop);
    assert(CGImageCreateWithImageInRect(image, CGRectMake(10, 0, 1, 1)) == NULL);

    CGImageRef mask = CGImageMaskCreate(2, 2, 8, 8, 2, provider, NULL, false);
    assert(mask && CGImageIsMask(mask) && !CGImageGetColorSpace(mask));
    assert(CGImageGetAlphaInfo(mask) == 0 && CGImageGetBitmapInfo(mask) == 0);
    CGImageRelease(mask);

    CGColorSpaceRef extended = CGColorSpaceCreateWithName(kCGColorSpaceExtendedSRGB);
    CGImageRef hdr = CGImageCreateWithContentHeadroom(2, 3, 2, 8, 32, 16, extended, 1, provider, NULL, false, 0);
    assert(hdr && CGImageGetContentHeadroom(hdr) == 2 && CGImageShouldToneMap(hdr));
    assert(!CGImageContainsImageSpecificToneMappingMetadata(hdr));
    assert(CGImageGetContentHeadroom(image) == 1 && !CGImageShouldToneMap(image));
    assert(fabsf(kCGDefaultHDRImageContentHeadroom - 1000.0f/203.0f) < 1e-5f);
    assert(CGImageCreateCopyWithContentHeadroom(2, image) == NULL);
    if (__builtin_available(macOS 26.0, iOS 26.0, *)) {
        CGImageRef level = CGImageCreateCopyWithContentAverageLightLevel(image, 0.4);
        assert(level && fabsf(CGImageGetContentAverageLightLevel(level) - 81.0f/203.0f) < 1e-5f);
        CGImageRelease(level);
    }
    CGImageRelease(hdr);
    CGColorSpaceRelease(extended);

    CGContextRef context = CGBitmapContextCreate(bytes, 3, 2, 8, 16, rgb, 1);
    CGImageRef snapshot = CGBitmapContextCreateImage(context);
    assert(snapshot && CGImageGetBytesPerRow(snapshot) == 16);
    checkBytes(snapshot, bytes, sizeof(bytes));
    unsigned char original = bytes[0];
    bytes[0] = 255;
    CFDataRef unchanged = CGDataProviderCopyData(CGImageGetDataProvider(snapshot));
    assert(unchanged && CFDataGetBytePtr(unchanged)[0] == original);
    CFRelease(unchanged);
    CGImageRelease(snapshot);
    CGContextRelease(context);
    bytes[0] = original;

    CGDataProviderRelease(provider);
    assert(released == 0);
    CGImageRelease(image);
    assert(released == 1);
    CGColorSpaceRelease(rgb);

    CGColorSpaceRef drawSpace = CGColorSpaceCreateDeviceRGB();
    const unsigned char rgbPixels[] = {255, 0, 0, 0, 255, 0};
    const unsigned char maskPixels[] = {0, 255};
    CGDataProviderRef rgbSource = CGDataProviderCreateWithData(NULL, rgbPixels, sizeof(rgbPixels), NULL);
    CGDataProviderRef maskSource = CGDataProviderCreateWithData(NULL, maskPixels, sizeof(maskPixels), NULL);
    CGImageRef rgbImage = CGImageCreate(2, 1, 8, 24, 6, drawSpace, 0, rgbSource, NULL, false, 0);
    CGImageRef coverage = CGImageMaskCreate(2, 1, 8, 8, 2, maskSource, NULL, false);
    CGImageRef masked = CGImageCreateWithMask(rgbImage, coverage);
    assert(masked && CGImageGetBitsPerPixel(masked) == 24);
    checkBytes(masked, rgbPixels, sizeof(rgbPixels));
    unsigned char destination[8] = {0};
    CGContextRef canvas = CGBitmapContextCreate(destination, 2, 1, 8, 8, drawSpace, kCGImageAlphaPremultipliedLast);
    CGContextDrawImage(canvas, CGRectMake(0, 0, 2, 1), masked);
    assert(memcmp(destination, (unsigned char[]){255,0,0,255,0,0,0,0}, 8) == 0);
    CGContextClearRect(canvas, CGRectMake(0, 0, 2, 1));
    CGImageRef keyed = CGImageCreateWithMaskingColors(rgbImage, (CGFloat[]){255,255,0,0,0,0});
    assert(keyed);
    CGContextDrawImage(canvas, CGRectMake(0, 0, 2, 1), keyed);
    assert(memcmp(destination, (unsigned char[]){0,0,0,0,0,255,0,255}, 8) == 0);
    CGImageRelease(keyed);
    CGContextRelease(canvas);
    CGImageRelease(masked);
    CGImageRelease(coverage);
    CGImageRelease(rgbImage);
    CGDataProviderRelease(rgbSource);
    CGDataProviderRelease(maskSource);
    CGColorSpaceRelease(drawSpace);

    const unsigned char pngBytes[] = {
        0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x00, 0x00, 0x00, 0x0d,
        0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
        0x08, 0x06, 0x00, 0x00, 0x00, 0x1f, 0x15, 0xc4, 0x89, 0x00, 0x00, 0x00,
        0x0d, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9c, 0x63, 0xf8, 0xcf, 0xc0, 0xd0,
        0x00, 0x00, 0x04, 0x81, 0x01, 0x80, 0x2c, 0x55, 0xce, 0xb0, 0x00, 0x00,
        0x00, 0x00, 0x49, 0x45, 0x4e, 0x44, 0xae, 0x42, 0x60, 0x82,
    };
    CGDataProviderRef pngProvider = CGDataProviderCreateWithData(NULL, pngBytes, sizeof(pngBytes), NULL);
    CGImageRef png = CGImageCreateWithPNGDataProvider(pngProvider, NULL, false, kCGRenderingIntentDefault);
    assert(png && CGImageGetWidth(png) == 1 && CGImageGetHeight(png) == 1);
    assert(CGImageGetBitmapInfo(png) == kCGImageAlphaLast);
    assert(CGImageGetDataProvider(png) != pngProvider && CFEqual(CGImageGetUTType(png), CFSTR("public.png")));
    checkBytes(png, (unsigned char[]){255, 0, 0, 128}, 4);
    CGImageRelease(png);
    CGDataProviderRelease(pngProvider);

    // Three-by-two solid RGB JPEG produced by cjpeg.
    const unsigned char jpegBytes[] = {
        0xff, 0xd8, 0xff, 0xe0, 0x00, 0x10, 0x4a, 0x46, 0x49, 0x46, 0x00, 0x01,
        0x01, 0x00, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00, 0xff, 0xdb, 0x00, 0x43,
        0x00, 0x02, 0x01, 0x01, 0x01, 0x01, 0x01, 0x02, 0x01, 0x01, 0x01, 0x02,
        0x02, 0x02, 0x02, 0x02, 0x04, 0x03, 0x02, 0x02, 0x02, 0x02, 0x05, 0x04,
        0x04, 0x03, 0x04, 0x06, 0x05, 0x06, 0x06, 0x06, 0x05, 0x06, 0x06, 0x06,
        0x07, 0x09, 0x08, 0x06, 0x07, 0x09, 0x07, 0x06, 0x06, 0x08, 0x0b, 0x08,
        0x09, 0x0a, 0x0a, 0x0a, 0x0a, 0x0a, 0x06, 0x08, 0x0b, 0x0c, 0x0b, 0x0a,
        0x0c, 0x09, 0x0a, 0x0a, 0x0a, 0xff, 0xdb, 0x00, 0x43, 0x01, 0x02, 0x02,
        0x02, 0x02, 0x02, 0x02, 0x05, 0x03, 0x03, 0x05, 0x0a, 0x07, 0x06, 0x07,
        0x0a, 0x0a, 0x0a, 0x0a, 0x0a, 0x0a, 0x0a, 0x0a, 0x0a, 0x0a, 0x0a, 0x0a,
        0x0a, 0x0a, 0x0a, 0x0a, 0x0a, 0x0a, 0x0a, 0x0a, 0x0a, 0x0a, 0x0a, 0x0a,
        0x0a, 0x0a, 0x0a, 0x0a, 0x0a, 0x0a, 0x0a, 0x0a, 0x0a, 0x0a, 0x0a, 0x0a,
        0x0a, 0x0a, 0x0a, 0x0a, 0x0a, 0x0a, 0x0a, 0x0a, 0x0a, 0x0a, 0x0a, 0x0a,
        0x0a, 0x0a, 0xff, 0xc0, 0x00, 0x11, 0x08, 0x00, 0x02, 0x00, 0x03, 0x03,
        0x01, 0x22, 0x00, 0x02, 0x11, 0x01, 0x03, 0x11, 0x01, 0xff, 0xc4, 0x00,
        0x15, 0x00, 0x01, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x08, 0xff, 0xc4, 0x00, 0x14,
        0x10, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xff, 0xc4, 0x00, 0x15, 0x01, 0x01,
        0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x08, 0x09, 0xff, 0xc4, 0x00, 0x14, 0x11, 0x01, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0xff, 0xda, 0x00, 0x0c, 0x03, 0x01, 0x00, 0x02, 0x11,
        0x03, 0x11, 0x00, 0x3f, 0x00, 0x9a, 0xc0, 0x17, 0xd4, 0xd1, 0xff, 0xd9,
    };
    CGDataProviderRef jpegProvider = CGDataProviderCreateWithData(NULL, jpegBytes, sizeof(jpegBytes), NULL);
    CGImageRef jpeg = CGImageCreateWithJPEGDataProvider(jpegProvider, NULL, true, kCGRenderingIntentDefault);
    assert(jpeg && CGImageGetWidth(jpeg) == 3 && CGImageGetHeight(jpeg) == 2);
    assert(CGImageGetBitsPerComponent(jpeg) == 8 && CGImageGetBitsPerPixel(jpeg) == 32);
    assert(CGImageGetBytesPerRow(jpeg) == 12 && CGImageGetBitmapInfo(jpeg) == kCGImageAlphaNoneSkipLast);
    assert(CGColorSpaceGetModel(CGImageGetColorSpace(jpeg)) == kCGColorSpaceModelRGB);
    assert(CGImageGetShouldInterpolate(jpeg));
    assert(CFEqual(CGImageGetUTType(jpeg), CFSTR("public.jpeg")));
    checkBytes(jpeg, (unsigned char[]){199, 50, 20, 255, 199, 50, 20, 255, 199, 50, 20, 255,
                                     199, 50, 20, 255, 199, 50, 20, 255, 199, 50, 20, 255}, 24);
    CGImageRelease(jpeg);
    CGDataProviderRelease(jpegProvider);

    puts("CGImage ABI checks passed");
    return 0;
}
