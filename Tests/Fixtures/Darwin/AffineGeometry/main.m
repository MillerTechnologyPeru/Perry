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
    return 0;
}
