#include <CoreGraphics/CoreGraphics.h>
#include <CoreFoundation/CoreFoundation.h>
#include <assert.h>
#include <stdio.h>
#include <string.h>

typedef struct {
    int calls;
    int releases;
} Record;

static void evaluate(void *info, const CGFloat *input, CGFloat *output) {
    Record *record = info;
    record->calls++;
    output[0] = input[0];
    output[1] = 0;
    output[2] = 1 - input[0];
    output[3] = 1;
}

static void releaseInfo(void *info) { ((Record *)info)->releases++; }

int main(void) {
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGFloat components[] = {1,0,0,1, 0,0,1,1};
    CGGradientRef gradient = CGGradientCreateWithColorComponents(space, components, NULL, 2);
    assert(gradient && CFGetTypeID(gradient) == CGGradientGetTypeID());
    assert(CGGradientCreateWithColorComponents(space, components, NULL, 1) == NULL);
    assert(CGGradientCreateWithColorComponents(NULL, components, NULL, 2) == NULL);
    assert(CGGradientCreateWithColorComponents(space, components, (CGFloat[]){-0.1, 1}, 2) == NULL);

    CGColorRef red = CGColorCreate(space, components);
    CGColorRef blue = CGColorCreate(space, components + 4);
    const void *colors[] = {red, blue};
    CFArrayRef array = CFArrayCreate(NULL, colors, 2, &kCFTypeArrayCallBacks);
    CGGradientRef arrayGradient = CGGradientCreateWithColors(space, array, NULL);
    assert(arrayGradient && CFGetTypeID(arrayGradient) == CGGradientGetTypeID());
    CFRelease(array);
    CGColorRelease(red);
    CGColorRelease(blue);

    if (__builtin_available(macOS 26.0, iOS 26.0, *)) {
        CGColorSpaceRef extended = CGColorSpaceCreateWithName(kCGColorSpaceExtendedSRGB);
        assert(CGGradientGetContentHeadroom(gradient) == 1);
        CGGradientRef hdr = CGGradientCreateWithContentHeadroom(2, extended, components, NULL, 2);
        assert(hdr && CGGradientGetContentHeadroom(hdr) == 2);
        assert(CGGradientCreateWithContentHeadroom(2, space, components, NULL, 2) == NULL);
        CGGradientRelease(hdr);
        CGColorSpaceRelease(extended);
    }

    unsigned char pixels[16] = {0};
    CGContextRef context = CGBitmapContextCreate(pixels, 4, 1, 8, 16, space, kCGImageAlphaPremultipliedLast);
    assert(context);
    CGContextDrawLinearGradient(context, gradient, CGPointMake(1, 0), CGPointMake(3, 0), kCGGradientDrawsAfterEndLocation);
    assert(pixels[3] == 0);
    assert(pixels[4] > pixels[6] && pixels[7] == 255);
    assert(pixels[10] > pixels[8] && pixels[11] == 255);
    assert(memcmp(pixels + 12, (unsigned char[]){0,0,255,255}, 4) == 0);
    CGGradientRelease(gradient);
    CGGradientRelease(arrayGradient);

    Record record = {0};
    CGFunctionCallbacks callbacks = {0, evaluate, releaseInfo};
    CGFunctionRef function = CGFunctionCreate(&record, 1, NULL, 4, NULL, &callbacks);
    assert(function && CFGetTypeID(function) == CGFunctionGetTypeID());
    assert(CGFunctionGetTypeID() != CGGradientGetTypeID());
    assert(record.calls == 0 && record.releases == 0);
    CGShadingRef axial = CGShadingCreateAxial(space, CGPointMake(0, 0), CGPointMake(4, 0), function, false, false);
    assert(axial && CFGetTypeID(axial) == CGShadingGetTypeID());
    assert(CGShadingGetTypeID() != CGFunctionGetTypeID());
    CGShadingRef radial = CGShadingCreateRadial(space, CGPointMake(2, 0), 0, CGPointMake(2, 0), 3, function, true, true);
    assert(radial && record.calls == 0 && record.releases == 0);
    CGFunctionRelease(function);
    assert(record.releases == 0);
    CGContextClearRect(context, CGRectMake(0, 0, 4, 1));
    CGContextDrawShading(context, axial);
    assert(record.calls > 0);
    assert(pixels[2] > pixels[0] && pixels[12] > pixels[14]);
    CGShadingRelease(axial);
    assert(record.releases == 0);
    CGContextDrawShading(context, radial);
    CGShadingRelease(radial);
    assert(record.releases == 1);
    CGContextRelease(context);
    CGColorSpaceRelease(space);
    puts("CGGradient, CGFunction and CGShading ABI checks passed");
    return 0;
}
