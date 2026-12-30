#import <Foundation/Foundation.h>

// Python bridges keep numeric values outside Foundation's NSNumber storage.
@interface ScaleNumber : NSNumber
@end
@implementation ScaleNumber
- (const char *)objCType { return @encode(double); }
- (double)doubleValue { return 0.125; }
@end

@interface LimitNumber : NSNumber
@end
@implementation LimitNumber
- (const char *)objCType { return @encode(long long); }
- (long long)longLongValue { return 12000; }
@end

int main(void) {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults registerDefaults:@{@"TestMinimumScale": [ScaleNumber new],
                                 @"TestGlyphLimit": [LimitNumber new]}];
    if ([defaults doubleForKey:@"TestMinimumScale"] != 0.125) return 1;
    if ([defaults integerForKey:@"TestGlyphLimit"] != 12000) return 2;
    return 0;
}
