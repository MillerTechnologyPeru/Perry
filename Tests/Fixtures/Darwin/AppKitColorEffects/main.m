#import <AppKit/AppKit.h>
#import <CoreGraphics/CoreGraphics.h>
#include <assert.h>
#include <math.h>
#include <stdio.h>

static void near(CGFloat component, CGFloat expected, CGFloat tolerance) {
    assert(fabs(component - expected) <= tolerance);
}

static void checkColor(NSColor *color, CGFloat r, CGFloat g, CGFloat b, CGFloat a, CGFloat tolerance) {
    assert(color && color.type == NSColorTypeComponentBased);
    near(color.redComponent, r, tolerance);
    near(color.greenComponent, g, tolerance);
    near(color.blueComponent, b, tolerance);
    near(color.alphaComponent, a, tolerance);
}

int main(void) {
    @autoreleasepool {
        NSColor *base = [NSColor colorWithRed:0.2 green:0.4 blue:0.8 alpha:0.6];
        NSColor *calibrated = [NSColor colorWithCalibratedRed:0.2 green:0.4 blue:0.8 alpha:0.6];
        NSColor *other = [NSColor colorWithCalibratedRed:0.8 green:0.2 blue:0.1 alpha:0.2];
        NSColor *dynamic = [NSColor colorWithName:@"sample" dynamicProvider:^NSColor *(NSAppearance *appearance) {
            return [appearance.name isEqualToString:NSAppearanceNameDarkAqua] ? NSColor.blueColor : NSColor.redColor;
        }];
        assert(dynamic.type == NSColorTypeCatalog);
        assert([dynamic.colorNameComponent isEqualToString:@"sample"]);

        NSColor *pressed = [base colorWithSystemEffect:NSColorSystemEffectPressed];
        NSColor *disabled = [base colorWithSystemEffect:NSColorSystemEffectDisabled];
        assert(pressed.type == NSColorTypeCatalog && disabled.type == NSColorTypeCatalog);
        [[NSAppearance appearanceNamed:NSAppearanceNameAqua] performAsCurrentDrawingAppearance:^{
            checkColor([dynamic colorUsingType:NSColorTypeComponentBased], 1, 0, 0, 1, 0.0001);
            checkColor([disabled colorUsingType:NSColorTypeComponentBased], 0.2, 0.4, 0.8, 0.21, 0.0001);
            checkColor([pressed colorUsingType:NSColorTypeComponentBased], 29.0/255, 56.0/255, 112.0/255, 181.0/255, 2.0/255);
            NSColor *highlight = [calibrated highlightWithLevel:0.5];
            assert([highlight.colorSpaceName isEqualToString:NSCalibratedRGBColorSpace]);
            checkColor(highlight, 0.6, 0.7, 0.9, 0.8, 0.001);
        }];
        [[NSAppearance appearanceNamed:NSAppearanceNameDarkAqua] performAsCurrentDrawingAppearance:^{
            checkColor([dynamic colorUsingType:NSColorTypeComponentBased], 0, 0, 1, 1, 0.0001);
            checkColor([disabled colorUsingType:NSColorTypeComponentBased], 0.2, 0.4, 0.8, 0.3, 0.0001);
            checkColor([pressed colorUsingType:NSColorTypeComponentBased], 77.0/255, 107.0/255, 168.0/255, 199.0/255, 2.0/255);
        }];

        NSColor *blend = [calibrated blendedColorWithFraction:0.5 ofColor:other];
        assert([blend.colorSpaceName isEqualToString:NSCalibratedRGBColorSpace]);
        checkColor(blend, 0.5, 0.3, 0.45, 0.4, 0.001);
        NSColor *tint = [NSColor colorForControlTint:NSGraphiteControlTint];
        assert([tint.catalogNameComponent isEqualToString:@"System"]);
        assert([tint.localizedCatalogNameComponent isEqualToString:@"Developer"]);
        checkColor([tint colorUsingType:NSColorTypeComponentBased], 186.0/255, 193.0/255, 204.0/255, 1, 0.0001);
        assert([NSSystemColorsDidChangeNotification isEqualToString:@"NSSystemColorsDidChangeNotification"]);
        BOOL original = NSColor.ignoresAlpha;
        NSColor.ignoresAlpha = !original;
        assert(NSColor.ignoresAlpha == !original);
        NSColor.ignoresAlpha = original;

        if (@available(macOS 26.0, *)) {
            NSColor *hdr = [NSColor colorWithRed:0.2 green:0.4 blue:0.8 alpha:0.6 exposure:2];
            checkColor(hdr, 0.399358, 0.755718, 1.468437, 0.6, 0.00001);
            near(hdr.linearExposure, 4, 0.0001);
            near(CGColorGetContentHeadroom(hdr.CGColor), 4, 0.0001);
            checkColor(hdr.standardDynamicRangeColor, 0.2, 0.4, 0.8, 0.6, 0.00001);
            NSColor *reinterpreted = [hdr colorByApplyingContentHeadroom:2];
            near(reinterpreted.linearExposure, 2, 0.0001);
            near(reinterpreted.blueComponent, hdr.blueComponent, 0.0001);
            checkColor(reinterpreted.standardDynamicRangeColor, 0.285384, 0.552352, 1, 0.6, 0.00001);
        }
        puts("AppKit color effects ABI passed");
    }
}
