// What UIKit and AppKit take from a compiled asset catalog, Assets.car,
// where Xcode keeps the file it was given: JPEG and HEIF images and data
// sets; and the dark appearance's images and colors. The program is built
// for both kinds of app, as their catalogs name the appearances differently.
// On a Mac, also the scales NSImage finds in a file.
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

#if TARGET_OS_OSX
// A grey TIFF of one picture at each of the given widths, all `points` wide:
// the files AppKit keeps an image's scales together in.
static NSData *tiff(int points, NSArray<NSNumber *> *widths) {
    NSMutableData *file = [NSMutableData dataWithBytes:"II*\0" length:4];
    uint32_t link = 4;
    [file increaseLengthBy:4];
    for (NSNumber *wide in widths) {
        uint32_t width = wide.unsignedIntValue, pixels = (uint32_t)file.length;
        [file increaseLengthBy:width * width];
        memset((uint8_t *)file.mutableBytes + pixels, 0x80, width * width);
        if (file.length & 1) [file increaseLengthBy:1];
        uint32_t resolution = (uint32_t)file.length, ratio[2] = {72 * width / points, 1};
        [file appendBytes:ratio length:sizeof ratio];
        uint32_t directory = (uint32_t)file.length;
        [file replaceBytesInRange:NSMakeRange(link, 4) withBytes:&directory];
        struct { uint16_t tag, type; uint32_t count, value; } entries[] = {
            {256, 4, 1, width}, {257, 4, 1, width}, {258, 3, 1, 8}, {259, 3, 1, 1}, {262, 3, 1, 1}, {273, 4, 1, pixels},
            {277, 3, 1, 1}, {278, 4, 1, width}, {279, 4, 1, width * width}, {282, 5, 1, resolution}, {283, 5, 1, resolution}, {296, 3, 1, 2},
        };
        uint16_t count = sizeof entries / sizeof *entries;
        [file appendBytes:&count length:2];
        [file appendBytes:entries length:sizeof entries];
        link = (uint32_t)file.length;
        [file increaseLengthBy:4];
    }
    return file;
}

#if TARGET_OS_OSX
/// A table's alternating rows, which each appearance has its own colors for.
static void rows(void) {
    for (NSAppearanceName name in @[NSAppearanceNameAqua, NSAppearanceNameDarkAqua]) {
        [[NSAppearance appearanceNamed:name] performAsCurrentDrawingAppearance:^{
            for (NSColor *color in NSColor.alternatingContentBackgroundColors) {
                NSColor *rgb = [color colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
                printf("%s row: %s, %.2f %.2f\n", name == NSAppearanceNameAqua ? "light" : "dark",
                       color.colorNameComponent.UTF8String, rgb.redComponent, rgb.alphaComponent);
            }
        }];
    }
}
#endif

static void representations(NSString *title, NSImage *image) {
    printf("%s: %g by %g points\n", title.UTF8String, image.size.width, image.size.height);
    for (NSImageRep *each in image.representations) {
        printf("  %g by %g points, %ld by %ld pixels\n", each.size.width, each.size.height, (long)each.pixelsWide, (long)each.pixelsHigh);
    }
}

// An image's representations: its picture at each scale, which apps that
// draw layers themselves pick from.
static void scales(void) {
    representations(@"a TIFF of two scales", [[NSImage alloc] initWithData:tiff(10, @[@10, @20])]);
    representations(@"a TIFF of one", [[NSImage alloc] initWithData:tiff(10, @[@20])]);
    NSString *directory = [NSTemporaryDirectory() stringByAppendingPathComponent:@"org.perry.swatchbook"];
    [NSFileManager.defaultManager createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:NULL];
    NSString *plain = [directory stringByAppendingPathComponent:@"grey.tiff"], *doubled = [directory stringByAppendingPathComponent:@"grey@2x.tiff"];
    [tiff(16, @[@16]) writeToFile:plain atomically:YES];
    [tiff(32, @[@32]) writeToFile:doubled atomically:YES];
    representations(@"a file", [[NSImage alloc] initWithContentsOfFile:plain]);
    representations(@"a @2x file", [[NSImage alloc] initWithContentsOfFile:doubled]);
    [NSFileManager.defaultManager removeItemAtPath:directory error:NULL];
}
#endif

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
#if TARGET_OS_OSX
        scales();
        rows();
#endif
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
