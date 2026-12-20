#import <CoreGraphics/CoreGraphics.h>
#include <stdio.h>
#include <math.h>

static double clean(double value) { return fabs(value) < 0.000001 ? 0 : value; }
static void printMatrix(CGAffineTransform t) {
    printf("%.5f %.5f %.5f %.5f %.5f %.5f\n", clean(t.a), clean(t.b), clean(t.c), clean(t.d), clean(t.tx), clean(t.ty));
}

int main(void) {
    CGAffineTransform t = CGAffineTransformMake(1, 2, 3, 4, 5, 6);
    printMatrix(CGAffineTransformIdentity);
    printMatrix(CGAffineTransformInvert(t));
    printMatrix(CGAffineTransformConcat(t, CGAffineTransformMakeTranslation(2, 3)));
    CGAffineTransformComponents parts = CGAffineTransformDecompose(t);
    printf("%.5f %.5f %.5f %.5f %.5f %.5f\n", clean(parts.scale.width), clean(parts.scale.height),
           clean(parts.horizontalShear), clean(parts.rotation), clean(parts.translation.dx), clean(parts.translation.dy));
    printMatrix(CGAffineTransformMakeWithComponents(parts));
    CGPoint point = CGPointApplyAffineTransform(CGPointMake(2, 3), t);
    printf("%.5f %.5f\n", point.x, point.y);
    CGSize size = CGSizeApplyAffineTransform(CGSizeMake(2, 3), t);
    printf("%.5f %.5f\n", size.width, size.height);
    CGRect rect = CGRectApplyAffineTransform(CGRectMake(2, 3, -5, 7), t);
    printf("%.5f %.5f %.5f %.5f\n", rect.origin.x, rect.origin.y, rect.size.width, rect.size.height);
    CGRect a = CGRectMake(1, 2, 3, 4);
    CGRect touching = CGRectMake(4, 2, 2, 3);
    CGRect overlap = CGRectIntersection(a, touching);
    printf("touch %.1f %.1f %.1f %.1f %d %d\n", overlap.origin.x, overlap.origin.y, overlap.size.width, overlap.size.height,
           CGRectIsNull(overlap), CGRectIntersectsRect(a, touching));
    printf("contains null %d\n", CGRectContainsRect(a, CGRectNull));
    CGRect slice, rest;
    CGRectDivide(a, &slice, &rest, -2, CGRectMaxXEdge);
    printf("divide %.1f %.1f %.1f %.1f\n", slice.origin.x, slice.size.width, rest.origin.x, rest.size.width);
    printf("infinite %d %d\n", CGRectIsInfinite(CGRectInfinite), CGRectIsInfinite(CGRectMake(0,0,CGFLOAT_MAX,CGFLOAT_MAX)));
    return 0;
}
