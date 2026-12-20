#import <AppKit/AppKit.h>
#include <stdio.h>

int main(void) {
    @autoreleasepool {
        for (NSColorSpace *space in @[NSColorSpace.sRGBColorSpace, NSColorSpace.adobeRGB1998ColorSpace,
                                     NSColorSpace.deviceGrayColorSpace, NSColorSpace.genericCMYKColorSpace,
                                     NSColorSpace.extendedGenericGamma22GrayColorSpace]) {
            printf("%s %ld %ld\n", space.localizedName.UTF8String, (long)space.colorSpaceModel, (long)space.numberOfColorComponents);
        }
        NSColor *red = [NSColor colorWithHue:0 saturation:1 brightness:1 alpha:1];
        printf("red %.1f %.1f %.1f %.1f\n", red.redComponent, red.greenComponent, red.blueComponent, red.hueComponent);
        NSColor *extended = [NSColor colorWithHue:0.2 saturation:-1 brightness:1 alpha:1];
        printf("extended %.1f %.1f %.1f\n", extended.redComponent, extended.greenComponent, extended.blueComponent);
        NSColor *outside = [NSColor colorWithHue:1.2 saturation:0 brightness:0.4 alpha:1];
        printf("outside %.1f %.1f %.1f\n", outside.redComponent, outside.greenComponent, outside.blueComponent);
        NSData *data = NSColorSpace.sRGBColorSpace.ICCProfileData;
        NSColorSpace *parsed = [[NSColorSpace alloc] initWithICCProfileData:data];
        printf("profile %d %ld %ld\n", data != nil, (long)parsed.colorSpaceModel, (long)parsed.numberOfColorComponents);
    }
    return 0;
}
