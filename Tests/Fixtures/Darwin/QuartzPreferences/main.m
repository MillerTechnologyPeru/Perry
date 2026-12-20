#import <QuartzCore/QuartzCore.h>
#include <stdio.h>

int main(void) {
    @autoreleasepool {
        CAMediaTimingFunction *curve = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        float values[2];
        [curve getControlPointAtIndex:1 values:values];
        printf("curve %.2f %.2f\n", values[0], values[1]);
        CASpringAnimation *spring = [CASpringAnimation animation];
        spring.mass = 1;
        spring.stiffness = 100;
        spring.damping = 10;
        printf("spring %.5f\n", spring.settlingDuration);
        spring.allowsOverdamping = YES;
        printf("overdamping %d\n", spring.allowsOverdamping);
        if (@available(macOS 26, iOS 26, *)) {
            CALayer *layer = [CALayer layer];
            printf("%s %s %.1f\n", layer.preferredDynamicRange.UTF8String, layer.toneMapMode.UTF8String, layer.contentsHeadroom);
            layer.preferredDynamicRange = CADynamicRangeConstrainedHigh;
            layer.toneMapMode = CAToneMapModeNever;
            layer.contentsHeadroom = -1;
            printf("%s %s %.1f\n", layer.preferredDynamicRange.UTF8String, layer.toneMapMode.UTF8String, layer.contentsHeadroom);
        }
    }
    return 0;
}
