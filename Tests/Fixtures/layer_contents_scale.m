// Build with clang -arch x86_64 -framework Foundation -framework QuartzCore.
#import <QuartzCore/QuartzCore.h>

@interface ScaleObserver : NSObject
@end

static unsigned count;
static double observed[2];

@implementation ScaleObserver
- (void)observeValueForKeyPath:(NSString *)key ofObject:(id)object
                        change:(NSDictionary *)change context:(void *)context {
    id scale = [change objectForKey:NSKeyValueChangeNewKey];
    if (count < 2 && [scale isKindOfClass:[NSNumber class]]) {
        observed[count] = [scale doubleValue];
    }
    count++;
}
@end

int main(void) {
    CALayer *layer = [CALayer new];
    ScaleObserver *observer = [ScaleObserver new];
    [layer addObserver:observer forKeyPath:@"contentsScale"
               options:NSKeyValueObservingOptionInitial | NSKeyValueObservingOptionNew context:NULL];
    [layer setContentsScale:2.0];
    [layer removeObserver:observer forKeyPath:@"contentsScale"];
    if (count != 2 || observed[0] != 1.0 || observed[1] != 2.0) return 1;

    [layer setValue:[NSNumber numberWithDouble:1.5] forKey:@"contentsScale"];
    if ([layer contentsScale] != 1.5) return 2;
    if ([[layer valueForKeyPath:@"contentsScale"] doubleValue] != 1.5) return 3;
    return 0;
}
