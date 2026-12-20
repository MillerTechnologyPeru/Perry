#import <AppKit/AppKit.h>
#include <assert.h>

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"

int main(void) {
    @autoreleasepool {
        NSAppearance *light = [NSAppearance appearanceNamed:NSAppearanceNameAqua];
        NSAppearance *dark = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
        NSAppearance *vibrant = [NSAppearance appearanceNamed:NSAppearanceNameVibrantDark];
        assert(light && dark && vibrant);
        assert([light.name isEqualToString:NSAppearanceNameAqua]);
        assert([dark.name isEqualToString:NSAppearanceNameDarkAqua]);
        assert(!light.allowsVibrancy && vibrant.allowsVibrancy);
        assert(([[vibrant bestMatchFromAppearancesWithNames:@[NSAppearanceNameAqua, NSAppearanceNameDarkAqua]] isEqualToString:NSAppearanceNameDarkAqua]));
        assert([light bestMatchFromAppearancesWithNames:@[NSAppearanceNameDarkAqua]] == nil);
        assert([[NSAppearance appearanceNamed:NSAppearanceNameLightContent].name isEqualToString:NSAppearanceNameAqua]);
        NSAppearance *explicit = [[NSAppearance alloc] initWithAppearanceNamed:NSAppearanceNameAccessibilityHighContrastDarkAqua bundle:nil];
        assert(explicit == nil && [NSAppearance appearanceNamed:@"MissingAppearance"] == nil);

        NSAppearance.currentAppearance = light;
        [dark performAsCurrentDrawingAppearance:^{
            assert([NSAppearance.currentDrawingAppearance.name isEqualToString:NSAppearanceNameDarkAqua]);
            [vibrant performAsCurrentDrawingAppearance:^{
                assert([NSAppearance.currentDrawingAppearance.name isEqualToString:NSAppearanceNameVibrantDark]);
            }];
            assert([NSAppearance.currentDrawingAppearance.name isEqualToString:NSAppearanceNameDarkAqua]);
        }];
        assert([NSAppearance.currentDrawingAppearance.name isEqualToString:NSAppearanceNameAqua]);
        NSAppearance.currentAppearance = nil;

        NSApplication *application = NSApplication.sharedApplication;
        application.appearance = light;
        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 100, 100)
                                                     styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:YES];
        window.appearance = dark;
        NSView *parent = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
        NSView *child = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 20, 20)];
        window.contentView = parent;
        [parent addSubview:child];
        assert([child.effectiveAppearance.name isEqualToString:NSAppearanceNameDarkAqua]);
        parent.appearance = light;
        assert([child.effectiveAppearance.name isEqualToString:NSAppearanceNameAqua]);
        child.appearance = vibrant;
        assert([child.effectiveAppearance.name isEqualToString:NSAppearanceNameVibrantDark]);
        child.appearance = nil;
        assert([child.effectiveAppearance.name isEqualToString:NSAppearanceNameAqua]);
        NSView *source = [[NSView alloc] initWithFrame:NSZeroRect];
        source.appearance = vibrant;
        window.appearance = nil;
        window.appearanceSource = source;
        parent.appearance = nil;
        assert([child.effectiveAppearance.name isEqualToString:NSAppearanceNameVibrantDark]);
        source.appearance = dark;
        assert([child.effectiveAppearance.name isEqualToString:NSAppearanceNameDarkAqua]);
        window.appearanceSource = nil;
        assert([child.effectiveAppearance.name isEqualToString:NSAppearanceNameAqua]);

        NSError *error = nil;
        NSData *archive = [NSKeyedArchiver archivedDataWithRootObject:dark requiringSecureCoding:YES error:&error];
        assert(archive && !error);
        NSAppearance *decoded = [NSKeyedUnarchiver unarchivedObjectOfClass:NSAppearance.class fromData:archive error:&error];
        assert(decoded && [decoded.name isEqualToString:dark.name] && !error);
        puts("AppKit NSAppearance ABI passed");
    }
}
#pragma clang diagnostic pop
