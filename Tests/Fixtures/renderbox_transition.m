// Intel macOS, link AppKit and the SwiftUI overlay containing RenderBox.
// Run with PERRY_NATIVE_FRAMEWORKS=0 and the flat runtime used for the OmniFocus first-run window.
#import <AppKit/AppKit.h>

@interface RBAnimation : NSObject
- (void)addBezierDuration:(double)seconds controlPoint1:(CGPoint)first controlPoint2:(CGPoint)second;
- (double)activeDuration;
@end

@interface RBDisplayListInterpolator : NSObject
+ (instancetype)newInterpolatorWithFrom:(id)from to:(id)to options:(id)options;
- (double)activeDuration;
@end

int main(void) {
    [[NSApplication sharedApplication] finishLaunching];
    RBAnimation *animation = [RBAnimation new];
    if (!animation) return 1;
    [animation addBezierDuration:0.25 controlPoint1:(CGPoint){0.42, 0} controlPoint2:(CGPoint){0.58, 1}];
    if ([animation activeDuration] != 0) return 2;
    RBDisplayListInterpolator *transition =
        [RBDisplayListInterpolator newInterpolatorWithFrom:nil to:nil options:nil];
    if (!transition || [transition activeDuration] != 0) return 3;
    return 0;
}
