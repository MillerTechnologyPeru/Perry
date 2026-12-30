// Intel macOS, link QuartzCore and Foundation without ARC.
#import <QuartzCore/QuartzCore.h>

int main(void) {
    @autoreleasepool {
        CALayer *parent = [CALayer new];
        CALayer *child = [CALayer new];
        [parent setGeometryFlipped:YES];
        [parent addSublayer:child];
        if ([child superlayer] != parent || ![child contentsAreFlipped]) return 1;
        @autoreleasepool {
            CAKeyframeAnimation *fade = [CAKeyframeAnimation animationWithKeyPath:@"opacity"];
            [fade setDuration:10];
            [parent addAnimation:fade forKey:@"fade"];
            CALayer *snapshot = [parent presentationLayer];
            if (!snapshot || snapshot == parent) return 2;
        }
        if ([child superlayer] != parent || ![child contentsAreFlipped]) return 3;
        [child removeFromSuperlayer];
        if ([child superlayer] || [child contentsAreFlipped]) return 4;
    }
    return 0;
}
