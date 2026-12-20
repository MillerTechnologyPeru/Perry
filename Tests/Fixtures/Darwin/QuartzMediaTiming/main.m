#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#import <assert.h>

int main(void) {
    @autoreleasepool {
        id<CAMediaTiming> objects[] = {[CALayer layer], [CAAnimation animation], [CAEmitterCell emitterCell]};
        for (int index = 0; index < 3; ++index) {
            id<CAMediaTiming> timing = objects[index];
            assert([(id)timing conformsToProtocol:@protocol(CAMediaTiming)]);
            timing.beginTime = 1;
            timing.duration = 2;
            timing.speed = 3;
            timing.timeOffset = 4;
            timing.repeatCount = 5;
            timing.repeatDuration = 6;
            timing.autoreverses = YES;
            timing.fillMode = kCAFillModeBoth;
            assert(timing.beginTime == 1 && timing.duration == 2);
            assert(timing.speed == 3 && timing.timeOffset == 4);
            assert(timing.repeatCount == 5 && timing.repeatDuration == 6);
            assert(timing.autoreverses && [timing.fillMode isEqualToString:kCAFillModeBoth]);
        }
        puts("QuartzCore media timing ABI OK");
    }
}
