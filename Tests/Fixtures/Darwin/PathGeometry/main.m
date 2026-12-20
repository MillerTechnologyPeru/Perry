#import <CoreGraphics/CoreGraphics.h>
#import <CoreFoundation/CoreFoundation.h>
#import <assert.h>
#include <math.h>

static void countElement(void *context, const CGPathElement *element) {
    int *counts = context;
    counts[element->type] += 1;
}

int main(void) {
    CGMutablePathRef path = CGPathCreateMutable();
    assert(path && CGPathGetTypeID() == CFGetTypeID(path));
    assert(CGPathIsEmpty(path));
    assert(CGRectIsNull(CGPathGetBoundingBox(path)));
    CGRect rect = CGRectMake(1, 2, 10, 8);
    CGPathAddRect(path, NULL, rect);
    CGRect detected;
    assert(CGPathIsRect(path, &detected) && CGRectEqualToRect(rect, detected));
    assert(CGRectEqualToRect(CGPathGetPathBoundingBox(path), rect));
    assert(CGPathContainsPoint(path, NULL, CGPointMake(2, 3), false));
    CGAffineTransform offset = CGAffineTransformMakeTranslation(1, 2);
    assert(CGPathContainsPoint(path, &offset, CGPointMake(1, 1), false));
    CGPathRef copy = CGPathCreateCopy(path);
    assert(copy && CGPathEqualToPath(copy, path));
    CGPathRef moved = CGPathCreateCopyByTransformingPath(path, &offset);
    assert(CGRectEqualToRect(CGPathGetBoundingBox(moved), CGRectMake(2, 4, 10, 8)));
    int counts[5] = {0};
    CGPathApply(path, counts, countElement);
    assert(counts[kCGPathElementMoveToPoint] == 1 && counts[kCGPathElementAddLineToPoint] == 3 && counts[kCGPathElementCloseSubpath] == 1);
    __block int total = 0;
    CGPathApplyWithBlock(path, ^(const CGPathElement *element) { total++; });
    assert(total == 5);
    CGMutablePathRef other = CGPathCreateMutableCopy(path);
    CGPathAddRect(other, NULL, CGRectMake(40, 40, 5, 5));
    CFArrayRef components = CGPathCreateSeparateComponents(other, false);
    assert(components && CFArrayGetCount(components) == 2);
    CFRelease(components);
    CGPathRef combined = CGPathCreateCopyByIntersectingPath(path, moved, false);
    assert(combined && CGPathContainsPoint(combined, NULL, CGPointMake(3, 5), false));
    CGPathRef stroke = CGPathCreateCopyByStrokingPath(path, NULL, 2, kCGLineCapButt, kCGLineJoinMiter, 10);
    assert(stroke && !CGPathIsEmpty(stroke));
    CGFloat dashes[] = {1, 1};
    CGPathRef dash = CGPathCreateCopyByDashingPath(path, NULL, 0, dashes, 2);
    assert(dash && !CGPathIsEmpty(dash));
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(NULL, 16, 16, 8, 0, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    assert(context && CGContextIsPathEmpty(context) && CGContextCopyPath(context) == NULL);
    assert(CGRectIsNull(CGContextGetPathBoundingBox(context)));
    CGContextAddPath(context, path);
    assert(!CGContextIsPathEmpty(context) && CGRectEqualToRect(CGContextGetPathBoundingBox(context), rect));
    CGPathRef contextCopy = CGContextCopyPath(context);
    assert(contextCopy && CGPathEqualToPath(contextCopy, path));
    CGPathRelease(contextCopy);
    assert(CGContextPathContainsPoint(context, CGPointMake(2, 3), kCGPathFill));
    assert(!CGContextPathContainsPoint(context, CGPointMake(0, 0), kCGPathFill));
    CGContextSetLineWidth(context, 2);
    assert(CGContextPathContainsPoint(context, CGPointMake(1, 5), kCGPathStroke));
    CGContextSetRGBFillColor(context, 1, 0, 0, 1);
    CGContextDrawPath(context, kCGPathFill);
    assert(CGContextIsPathEmpty(context));
    CGContextMoveToPoint(context, 1, 1);
    CGContextAddQuadCurveToPoint(context, 3, 10, 5, 1);
    assert(CGRectEqualToRect(CGContextGetPathBoundingBox(context), CGRectMake(1, 1, 4, 9)));
    assert(CGPointEqualToPoint(CGContextGetPathCurrentPoint(context), CGPointMake(5, 1)));
    CGContextReplacePathWithStrokedPath(context);
    assert(!CGContextIsPathEmpty(context));
    CGContextRelease(context);
    CGColorSpaceRelease(space);
    CGPathRelease(dash); CGPathRelease(stroke); CGPathRelease(combined); CGPathRelease(other);
    CGPathRelease(moved); CGPathRelease(copy); CGPathRelease(path);
    puts("CGPath ABI checks passed");
}
