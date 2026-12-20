#import <Foundation/Foundation.h>
#include <stdio.h>

int main(void) {
    @autoreleasepool {
        NSRange a = NSMakeRange(2, 5), b = NSMakeRange(4, 5);
        printf("union %s\n", NSStringFromRange(NSUnionRange(a, b)).UTF8String);
        printf("intersection %s\n", NSStringFromRange(NSIntersectionRange(a, b)).UTF8String);
        printf("disjoint %s\n", NSStringFromRange(NSIntersectionRange(a, NSMakeRange(7, 1))).UTF8String);
        for (NSString *source in @[@"{3, 5}", @"foo 7 bar 9", @"-12, -3", @"123", @"no range",
                                    @"010, 0x10", @"09, 010", @"x1٢3, 4", @"18446744073709551616, 2"]) {
            printf("%s\n", NSStringFromRange(NSRangeFromString(source)).UTF8String);
        }
    }
    return 0;
}
