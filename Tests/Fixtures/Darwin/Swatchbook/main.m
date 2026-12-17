// What UIKit and AppKit take from a compiled asset catalog, Assets.car,
// where Xcode keeps the file it was given: JPEG and HEIF images and data
// sets; and the dark appearance's images and colors. The program is built
// for both kinds of app, as their catalogs name the appearances differently.
#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
#if TARGET_OS_OSX
#import <AppKit/AppKit.h>
#else
#import <UIKit/UIKit.h>
#endif

// A pixel's components to a quarter, as decoders round differently.
static NSString *pixel(CGImageRef image, size_t x, size_t y) {
    uint8_t bytes[4] = {0};
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(bytes, 1, 1, 8, 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    size_t width = CGImageGetWidth(image), height = CGImageGetHeight(image);
    CGContextDrawImage(context, CGRectMake(-(CGFloat)x, -(CGFloat)(height - 1 - y), width, height), image);
    CGContextRelease(context);
    CGColorSpaceRelease(space);
    return [NSString stringWithFormat:@"%g %g %g", round(bytes[0] / 63.75) / 4, round(bytes[1] / 63.75) / 4, round(bytes[2] / 63.75) / 4];
}

static void show(NSString *title, CGSize size, CGImageRef image) {
    if (!image) {
        printf("%s: none\n", title.UTF8String);
        return;
    }
    size_t width = CGImageGetWidth(image), height = CGImageGetHeight(image);
    printf("%s: %g by %g points, %zu by %zu pixels, left %s, right %s\n", title.UTF8String, size.width, size.height, width, height,
           pixel(image, width / 4, height / 2).UTF8String, pixel(image, width * 3 / 4, height / 2).UTF8String);
}

static void image(NSString *name, BOOL dark) {
    NSString *title = [NSString stringWithFormat:@"%@, %@", name, dark ? @"dark" : @"light"];
#if TARGET_OS_OSX
    // The same image each time, which follows the appearance it is drawn in.
    [[NSAppearance appearanceNamed:dark ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua] performAsCurrentDrawingAppearance:^{
        NSImage *image = [NSImage imageNamed:name];
        show(title, image.size, [image CGImageForProposedRect:NULL context:nil hints:nil]);
    }];
#else
    UITraitCollection *traits = [UITraitCollection traitCollectionWithUserInterfaceStyle:dark ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight];
    UIImage *image = [UIImage imageNamed:name inBundle:nil compatibleWithTraitCollection:traits];
    show(title, image.size, image.CGImage);
#endif
}

static void showColor(NSString *title, CGColorRef color) {
    const CGFloat *parts = CGColorGetComponents(color);
    printf("%s: %.2f %.2f %.2f %.2f\n", title.UTF8String, parts[0], parts[1], parts[2], parts[3]);
}

// One color object, asked for in each appearance.
static void colors(void) {
#if TARGET_OS_OSX
    NSColor *paint = [NSColor colorNamed:@"Paint"];
    for (NSAppearanceName name in @[NSAppearanceNameAqua, NSAppearanceNameDarkAqua, NSAppearanceNameAqua]) {
        [[NSAppearance appearanceNamed:name] performAsCurrentDrawingAppearance:^{
            showColor(name == NSAppearanceNameAqua ? @"Paint, light" : @"Paint, dark", paint.CGColor);
        }];
    }
#else
    UIColor *paint = [UIColor colorNamed:@"Paint"];
    for (NSNumber *style in @[@(UIUserInterfaceStyleLight), @(UIUserInterfaceStyleDark), @(UIUserInterfaceStyleLight)]) {
        UITraitCollection *traits = [UITraitCollection traitCollectionWithUserInterfaceStyle:style.integerValue];
        showColor(style.integerValue == UIUserInterfaceStyleLight ? @"Paint, light" : @"Paint, dark", [paint resolvedColorWithTraitCollection:traits].CGColor);
    }
#endif
}

static NSData *data(NSString *name) {
    NSDataAsset *asset = [[NSDataAsset alloc] initWithName:name];
    printf("%s: %s, %s, %lu bytes\n", name.UTF8String, asset ? asset.name.UTF8String : "none", asset.typeIdentifier.UTF8String ?: "no type",
           (unsigned long)asset.data.length);
    return asset.data;
}

int main(void) {
    @autoreleasepool {
        image(@"Photo", NO);
        image(@"Photo", YES);
        image(@"Photo", NO);
        image(@"Portrait", NO);
        colors();
        NSString *note = [[NSString alloc] initWithData:data(@"Note") ?: [NSData data] encoding:NSUTF8StringEncoding];
        printf("%s", note.UTF8String);
        NSArray *list = [NSJSONSerialization JSONObjectWithData:data(@"List") ?: [NSData data] options:0 error:NULL];
        printf("%lu entries, the last %s\n", (unsigned long)list.count, [[list.lastObject valueForKey:@"square"] description].UTF8String ?: "none");
        data(@"Missing");
        NSDataAsset *bundled = [[NSDataAsset alloc] initWithName:@"Note" bundle:NSBundle.mainBundle];
        printf("in the bundle: %lu bytes\n", (unsigned long)bundled.data.length);
    }
    return 0;
}
