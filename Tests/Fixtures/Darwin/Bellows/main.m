// A text view from a nib: which of its flags let it grow, and the size it
// grows to as its text does. The nib is an archive made here, with only the
// keys of interest.
#import <AppKit/AppKit.h>

static id reference(NSUInteger index) { return @{@"CF$UID": @(index)}; }

// An archive of a text view, its container, layout manager and text storage.
static NSData *archive(NSNumber *flags) {
    NSMutableDictionary *view = [@{@"$class": reference(2), @"NSFrameSize": reference(3), @"NSMaxSize": reference(4), @"NSTextContainer": reference(5),
                                   @"NSvFlags": @2322} mutableCopy];
    if (flags) view[@"NSTVFlags"] = flags;
    NSArray *objects = @[
        @"$null", view, @{@"$classname": @"NSTextView", @"$classes": @[@"NSTextView", @"NSText", @"NSView", @"NSResponder", @"NSObject"]},
        @"{300, 40}", @"{300, 10000000}",
        @{@"$class": reference(6), @"NSWidth": @300.0, @"NSTCFlags": @1, @"NSTextView": reference(1), @"NSLayoutManager": reference(7)},
        @{@"$classname": @"NSTextContainer", @"$classes": @[@"NSTextContainer", @"NSObject"]},
        @{@"$class": reference(8), @"NSLMFlags": @230, @"NSTextContainers": reference(9), @"NSTextStorage": reference(11)},
        @{@"$classname": @"NSLayoutManager", @"$classes": @[@"NSLayoutManager", @"NSObject"]},
        @{@"$class": reference(10), @"NS.objects": @[reference(5)]},
        @{@"$classname": @"NSMutableArray", @"$classes": @[@"NSMutableArray", @"NSArray", @"NSObject"]},
        @{@"$class": reference(12), @"NSString": reference(13)},
        @{@"$classname": @"NSTextStorage", @"$classes": @[@"NSTextStorage", @"NSMutableAttributedString", @"NSAttributedString", @"NSObject"]},
        @"",
    ];
    NSDictionary *root = @{@"$version": @100000, @"$archiver": @"NSKeyedArchiver", @"$top": @{@"root": reference(1)}, @"$objects": objects};
    return [NSPropertyListSerialization dataWithPropertyList:root format:NSPropertyListXMLFormat_v1_0 options:0 error:NULL];
}

int main(void) { @autoreleasepool {
    [NSApplication sharedApplication];
    for (int flags = -1; flags < 8; flags++) {
        NSKeyedUnarchiver *coder = [[NSKeyedUnarchiver alloc] initForReadingFromData:archive(flags < 0 ? nil : @(flags)) error:NULL];
        coder.requiresSecureCoding = NO;
        NSTextView *view = [coder decodeObjectForKey:@"root"];
        printf("flags %d: %s, sideways %d, down %d", flags, NSStringFromClass(view.class).UTF8String, view.horizontallyResizable, view.verticallyResizable);
        NSDictionary *style = @{NSFontAttributeName: [NSFont fontWithName:@"Helvetica" size:20]};
        NSMutableString *lines = [NSMutableString string];
        for (int i = 0; i < 20; i++) [lines appendFormat:@"line %d\n", i];
        [view.textStorage setAttributedString:[[NSAttributedString alloc] initWithString:lines attributes:style]];
        [view.layoutManager ensureLayoutForTextContainer:view.textContainer];
        [view sizeToFit];
        printf(", %s with twenty lines\n", view.frame.size.height > 400 ? "grew" : view.frame.size.height == 40 ? "as it was" : "other");
    }
    return 0;
} }
