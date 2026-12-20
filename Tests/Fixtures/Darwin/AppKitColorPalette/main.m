#import <AppKit/AppKit.h>
#import <objc/message.h>
#include <stdio.h>
#include <assert.h>
int main(void) {
    @autoreleasepool {
        NSArray *names = @[@"windowBackgroundColor", @"underPageBackgroundColor", @"controlBackgroundColor", @"controlColor", @"controlTextColor", @"disabledControlTextColor", @"labelColor", @"secondaryLabelColor", @"tertiaryLabelColor", @"quaternaryLabelColor", @"quinaryLabelColor", @"textColor", @"textBackgroundColor", @"textInsertionPointColor", @"placeholderTextColor", @"selectedTextColor", @"selectedTextBackgroundColor", @"selectedControlColor", @"selectedControlTextColor", @"selectedContentBackgroundColor", @"unemphasizedSelectedContentBackgroundColor", @"unemphasizedSelectedTextColor", @"unemphasizedSelectedTextBackgroundColor", @"alternateSelectedControlTextColor", @"selectedMenuItemTextColor", @"headerColor", @"headerTextColor", @"gridColor", @"separatorColor", @"linkColor", @"shadowColor", @"highlightColor", @"keyboardFocusIndicatorColor", @"windowFrameColor", @"windowFrameTextColor", @"scrollBarColor", @"knobColor", @"selectedKnobColor", @"controlShadowColor", @"controlDarkShadowColor", @"controlHighlightColor", @"controlLightHighlightColor", @"findHighlightColor", @"controlAccentColor", @"systemBlueColor", @"systemBrownColor", @"systemGrayColor", @"systemGreenColor", @"systemIndigoColor", @"systemOrangeColor", @"systemPinkColor", @"systemPurpleColor", @"systemRedColor", @"systemTealColor", @"systemYellowColor", @"systemMintColor", @"systemCyanColor", @"systemFillColor", @"secondarySystemFillColor", @"tertiarySystemFillColor", @"quaternarySystemFillColor", @"quinarySystemFillColor", @"secondarySelectedControlColor", @"alternateSelectedControlColor", @"selectedMenuItemColor", @"alternatingContentBackgroundColor", @"controlAlternatingRowColor"];
        for (NSString *appearanceName in @[NSAppearanceNameAqua, NSAppearanceNameDarkAqua, NSAppearanceNameVibrantLight, NSAppearanceNameVibrantDark]) {
            NSAppearance *appearance = [NSAppearance appearanceNamed:appearanceName];
            [appearance performAsCurrentDrawingAppearance:^{
                for (NSString *name in names) {
                    NSColor *color = nil;
                    if ([name isEqualToString:@"alternatingContentBackgroundColor"] || [name isEqualToString:@"controlAlternatingRowColor"]) {
                        color = [NSColor alternatingContentBackgroundColors].lastObject;
                    } else if ([NSColor respondsToSelector:NSSelectorFromString(name)]) {
                        color = ((NSColor *(*)(id,SEL))objc_msgSend)([NSColor class], NSSelectorFromString(name));
                    }
                    NSColor *value = [color colorUsingType:NSColorTypeComponentBased];
                    if (!value || value.colorSpace.colorSpaceModel != NSColorSpaceModelRGB) value = [color colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
                    assert(value && value.colorSpace.colorSpaceModel == NSColorSpaceModelRGB);
                    if (value) {
                        CGFloat r,g,b,a; [value getRed:&r green:&g blue:&b alpha:&a];
                        printf("%s	%s	%d	%d	%d	%d\n", appearanceName.UTF8String, name.UTF8String,
                            (int)round(r*255), (int)round(g*255), (int)round(b*255), (int)round(a*255));
                    }
                }
            }];
        }
    }
}
