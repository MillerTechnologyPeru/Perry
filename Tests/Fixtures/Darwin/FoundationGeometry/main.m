#import <AppKit/AppKit.h>
#include <stdio.h>

int main(void) {
    @autoreleasepool {
        NSRect rect = NSMakeRect(-0.5, -0.5, 3, 3);
        printf("nearest %s\n", NSStringFromRect(NSIntegralRectWithOptions(rect, NSAlignAllEdgesNearest)).UTF8String);
        printf("flipped %s\n", NSStringFromRect(NSIntegralRectWithOptions(rect, NSAlignAllEdgesNearest | NSAlignRectFlipped)).UTF8String);
        NSRect slice, remainder;
        NSDivideRect(rect, &slice, &remainder, -2, NSRectEdgeMaxX);
        printf("divide %s %s\n", NSStringFromRect(slice).UTF8String, NSStringFromRect(remainder).UTF8String);
        printf("parse %s\n", NSStringFromRect(NSRectFromString(@"before 1.2.3, 4, -2")).UTF8String);
        printf("format %s\n", NSStringFromPoint(NSMakePoint(-0.0, 0.2)).UTF8String);
        printf("insets %d %d\n", NSEdgeInsetsEqual(NSEdgeInsetsMake(0, 0, 0, 0), NSEdgeInsetsZero),
               NSEdgeInsetsEqual(NSEdgeInsetsMake(1, 2, 3, 4), NSEdgeInsetsZero));
    }
    return 0;
}
