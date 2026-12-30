#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#include <string.h>

int main(void) {
    [NSApplication sharedApplication];
    CGMutablePathRef path = CGPathCreateMutable();
    if (!path || CFGetTypeID(path) != CGPathGetTypeID()) return 1;
    if (CGPathGetTypeID() == CGFontGetTypeID()) return 2;

    // PyObjC needs a typed path pointer for both directions.
    Method getter = class_getInstanceMethod([CAShapeLayer class], @selector(path));
    Method setter = class_getInstanceMethod([CAShapeLayer class], @selector(setPath:));
    if (!getter || !setter) return 3;
    char type[32] = {0};
    method_getReturnType(getter, type, sizeof(type));
    if (strcmp(type, "^{CGPath=}")) return 4;
    method_getArgumentType(setter, 2, type, sizeof(type));
    if (strcmp(type, "^{CGPath=}")) return 5;

    CAShapeLayer *layer = [CAShapeLayer layer];
    CGPathMoveToPoint(path, NULL, 1, 2);
    CGAffineTransform transform = {2, 0, 0, 2, 0, 0};
    CGPathRef scaled = CGPathCreateCopyByTransformingPath(path, &transform);
    CGPathRelease(path);
    if (!scaled || CFGetTypeID(scaled) != CGPathGetTypeID()) return 6;
    [layer setPath:scaled];
    CGPathRelease(scaled);
    if (![layer path] || CGPathIsEmpty([layer path])) return 7;
    CGPoint point = CGPathGetCurrentPoint([layer path]);
    if (point.x != 2 || point.y != 4) return 8;
    [layer setPath:NULL];
    if ([layer path]) return 9;
    return 0;
}
