// The private functions SwiftUI's date text and paths call, found as
// SwiftUI finds them: a date format's fields and literal text, the calendar
// units it shows and its skeleton; a path's element and point counts, and
// applying a block that stops partway; HLG color spaces and image headroom.

#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <stdio.h>

static void say(NSString *line) {
    printf("%s\n", line.UTF8String);
    fflush(stdout);
}

typedef CFOptionFlags (*UnitsFunction)(CFStringRef);
typedef CFStringRef (*SkeletonFunction)(CFStringRef, CFLocaleRef, CFOptionFlags);
typedef size_t (*CountFunction)(CGPathRef);
typedef void (*ApplyFunction)(CGPathRef, void (^)(const CGPathElement *, bool *));
typedef bool (*HeadroomFunction)(CGImageRef, float *);

int main(void) {
    @autoreleasepool {
        UnitsFunction units = (UnitsFunction)dlsym(RTLD_DEFAULT, "_CFCalendarGetUnitsFromDateFormat");
        SkeletonFunction skeleton = (SkeletonFunction)dlsym(RTLD_DEFAULT, "_CFDateFormatterCreateSkeletonFromTemplate");
        NSString *literalKey = (__bridge NSString *)*(void **)dlsym(RTLD_DEFAULT, "NSDateFormatterPatternLiteralKey");
        NSString *stringKey = (__bridge NSString *)*(void **)dlsym(RTLD_DEFAULT, "NSDateFormatterPatternStringKey");
        say([NSString stringWithFormat:@"keys: %@ %@", literalKey, stringKey]);
        NSLocale *locale = [NSLocale localeWithLocaleIdentifier:@"en_US"];
        for (NSString *format in @[@"h:mm a", @"yyyy-MM-dd 'at' HH:mm", @"MMMM d, y", @"'it''s' h 'o''clock'",
                                    @"G y QQQ w W D F E c a K k S z Y L e", @"jmm", @""]) {
            CFStringRef made = skeleton((__bridge CFStringRef)format, (__bridge CFLocaleRef)locale, 0);
            say([NSString stringWithFormat:@"[%@] units 0x%lx skeleton %@", format, (unsigned long)units((__bridge CFStringRef)format),
                 made ? (__bridge NSString *)made : @"(null)"]);
            if (made) CFRelease(made);
            NSArray *components = [NSDateFormatter performSelector:@selector(_componentsFromFormatString:) withObject:format];
            for (NSDictionary *component in components) {
                NSRange range = [component[@"kCFDateFormatterPatternRangeKey"] rangeValue];
                say([NSString stringWithFormat:@"  %@ '%@' %lu+%lu", [component[literalKey] boolValue] ? @"literal" : @"field",
                     component[stringKey], (unsigned long)range.location, (unsigned long)range.length]);
            }
        }

        CGMutablePathRef path = CGPathCreateMutable();
        CGPathMoveToPoint(path, NULL, 0, 0);
        CGPathAddLineToPoint(path, NULL, 10, 0);
        CGPathAddQuadCurveToPoint(path, NULL, 15, 5, 10, 10);
        CGPathAddCurveToPoint(path, NULL, 5, 15, 0, 15, 0, 10);
        CGPathCloseSubpath(path);
        CountFunction elements = (CountFunction)dlsym(RTLD_DEFAULT, "CGPathGetNumberOfElements");
        CountFunction points = (CountFunction)dlsym(RTLD_DEFAULT, "CGPathGetNumberOfPoints");
        say([NSString stringWithFormat:@"path: %zu elements, %zu points", elements(path), points(path)]);
        ApplyFunction apply = (ApplyFunction)dlsym(RTLD_DEFAULT, "CGPathApplyWithBlock2");
        __block int seen = 0;
        apply(path, ^(const CGPathElement *element, bool *stop) {
            say([NSString stringWithFormat:@"  element %d type %d first point %g,%g", seen, element->type,
                 element->type == kCGPathElementCloseSubpath ? 0.0 : element->points[0].x,
                 element->type == kCGPathElementCloseSubpath ? 0.0 : element->points[0].y]);
            seen += 1;
            if (seen == 3) *stop = true;
        });
        say([NSString stringWithFormat:@"applied %d before stopping", seen]);
        CGPathRelease(path);

        CGColorSpaceRef srgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        CGColorSpaceRef hlg = CGColorSpaceCreateWithName(kCGColorSpaceITUR_2100_HLG);
        say([NSString stringWithFormat:@"HLG: sRGB %d, BT.2100 HLG %d", CGColorSpaceIsHLGBased(srgb), CGColorSpaceIsHLGBased(hlg)]);
        CGContextRef context = CGBitmapContextCreate(NULL, 4, 4, 8, 16, srgb, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
        CGImageRef image = CGBitmapContextCreateImage(context);
        float headroom = -1;
        HeadroomFunction getHeadroom = (HeadroomFunction)dlsym(RTLD_DEFAULT, "CGImageGetHeadroom");
        bool has = getHeadroom(image, &headroom);
        say([NSString stringWithFormat:@"SDR image headroom: %d %g", has, headroom]);
        CGImageRelease(image);
        CGContextRelease(context);
        CGColorSpaceRelease(srgb);
        CGColorSpaceRelease(hlg);
    }
    return 0;
}
