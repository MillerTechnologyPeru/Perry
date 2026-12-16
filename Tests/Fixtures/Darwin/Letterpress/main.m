// NSString's and NSAttributedString's drawing in AppKit and UIKit, UILabel
// and the layout manager: how much room text takes, and where it is drawn.
// The font's letters are boxes, and at 20 points each is on whole pixels, so
// that what is drawn is printed as the points it covers. The program is built
// for both kinds of app. Perry gives these with PERRY_CORETEXT_ENGINE=1.
#import <CoreText/CoreText.h>
#import <Foundation/Foundation.h>
#if TARGET_OS_OSX
#import <AppKit/AppKit.h>
#define Font NSFont
#define Color NSColor
#else
#import <UIKit/UIKit.h>
#define Font UIFont
#define Color UIColor
#endif

// Text is placed more finely than on whole points across.
enum { scale = 20, width = 240 * scale, height = 160 };

// What of 240 by 160 points something draws in, rows from the top: each
// stretch of rows that cover the same points across, with those.
static void show(NSString *title, void (^draw)(void)) { @autoreleasepool {
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    uint8_t *pixels = calloc(width * height * scale, 4);
    CGContextRef context = CGBitmapContextCreate(pixels, width, height * scale, 8, width * 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGContextTranslateCTM(context, 0, height * scale);
    CGContextScaleCTM(context, scale, -scale);
#if TARGET_OS_OSX
    NSGraphicsContext *previous = NSGraphicsContext.currentContext;
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithCGContext:context flipped:YES];
    draw();
    NSGraphicsContext.currentContext = previous;
#else
    UIGraphicsPushContext(context);
    draw();
    UIGraphicsPopContext();
#endif
    printf("%s:", title.UTF8String);
    NSString *last = @"";
    int first = 0;
    for (int y = 0; y <= height; y++) {
        NSMutableString *row = [NSMutableString string];
        for (int x = 0, start = -1; y < height && x <= width; x++) {
            BOOL covered = x < width && pixels[((y * scale + scale / 2) * width + x) * 4 + 3] >= 128;
            if (covered && start < 0) start = x;
            if (covered || start < 0) continue;
            [row appendFormat:@" %g-%g", (double)start / scale, (double)x / scale];
            start = -1;
        }
        if ([row isEqualToString:last]) continue;
        if (last.length) printf(" [%d-%d:%s]", first, y, last.UTF8String);
        last = row;
        first = y;
    }
    printf("\n");
    CGContextRelease(context);
    CGColorSpaceRelease(space);
    free(pixels);
} }

static NSString *box(CGRect rect) {
    return [NSString stringWithFormat:@"%.2f,%.2f %.2fx%.2f", rect.origin.x + 0.0, rect.origin.y + 0.0, rect.size.width, rect.size.height];
}

// Sizes of labels are on whole pixels, which devices have in different sizes.
__attribute__((unused)) static NSString *points(CGSize size) { return [NSString stringWithFormat:@"%.0fx%.0f", ceil(size.width), ceil(size.height)]; }

static Font *font(CGFloat size) { return [Font fontWithName:@"PerryLetterpress" size:size]; }

static NSDictionary *attributes(void (^change)(NSMutableParagraphStyle *style)) {
    NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
    if (change) change(style);
    return @{NSFontAttributeName: font(20), NSParagraphStyleAttributeName: style, NSForegroundColorAttributeName: Color.blackColor};
}

static void measure(NSString *title, NSString *text, CGSize size, NSDictionary *attributes) {
    NSStringDrawingOptions lines = NSStringDrawingUsesLineFragmentOrigin, leading = NSStringDrawingUsesFontLeading;
    NSStringDrawingOptions last = NSStringDrawingTruncatesLastVisibleLine;
    printf("%s measures: %s", title.UTF8String, box((CGRect){CGPointZero, [text sizeWithAttributes:attributes]}).UTF8String);
    NSStringDrawingOptions options[] = {0, leading, lines, lines | leading, lines | last, lines | leading | last, last};
    for (int i = 0; i < 7; i++) {
        printf(" | %ld %s", (long)options[i], box([text boundingRectWithSize:size options:options[i] attributes:attributes context:nil]).UTF8String);
    }
    printf("\n");
}

static void showString(NSString *title, NSString *text, CGSize size, NSDictionary *attributes) {
    measure(title, text, size, attributes);
    CGRect rect = {{10, 10}, size};
    show([title stringByAppendingString:@" in a rectangle"], ^{ [text drawInRect:rect withAttributes:attributes]; });
    show([title stringByAppendingString:@" with leading, cut"], ^{
        [text drawWithRect:rect options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingUsesFontLeading | NSStringDrawingTruncatesLastVisibleLine
                attributes:attributes context:nil];
    });
}

static void showAttributed(NSString *title, NSAttributedString *text, CGSize size) {
    printf("%s measures: %s", title.UTF8String, box((CGRect){CGPointZero, text.size}).UTF8String);
    for (int options = 0; options < 4; options++) {
        printf(" | %d %s", options, box([text boundingRectWithSize:size options:options context:nil]).UTF8String);
    }
    printf("\n");
    CGRect rect = {{10, 10}, size};
    show([title stringByAppendingString:@" at a point"], ^{ [text drawAtPoint:rect.origin]; });
    show([title stringByAppendingString:@" in a rectangle"], ^{ [text drawInRect:rect]; });
    show([title stringByAppendingString:@" from its baseline"], ^{ [text drawWithRect:CGRectMake(10, 60, size.width, size.height) options:0 context:nil]; });
}

static void strings(void) {
    NSDictionary *plain = attributes(nil);
    showString(@"one line", @"AB a", CGSizeMake(200, 100), plain);
    showString(@"wrapped", @"AB aa BA a Aaa", CGSizeMake(60, 100), plain);
    showString(@"too high", @"AB aa BA a Aaa", CGSizeMake(60, 50), plain);
    showString(@"no height", @"AB aa BA a Aaa", CGSizeMake(60, 0), plain);
    showString(@"no width", @"AB aa", CGSizeMake(0, 100), plain);
    showString(@"long word", @"a AAAAAAAA a", CGSizeMake(60, 100), plain);
    showString(@"ligature", @"afia", CGSizeMake(200, 100), plain);
    showString(@"spaces", @"AB   aa   ", CGSizeMake(45, 100), plain);
    showString(@"only spaces", @"   ", CGSizeMake(100, 100), plain);
    showString(@"paragraphs", @"A\nB\n\na", CGSizeMake(100, 140), plain);
    showString(@"last newline", @"A\n", CGSizeMake(100, 100), plain);
    showString(@"returns", @"A\r\nB a A", CGSizeMake(100, 140), plain);
    showString(@"hyphen", @"AB-aa-BA", CGSizeMake(50, 100), plain);
    showString(@"ideographs", @"一一一A", CGSizeMake(50, 100), plain);
    showString(@"hebrew", @"אב ב", CGSizeMake(100, 100), plain);
    showString(@"hebrew in latin", @"A אב a", CGSizeMake(100, 100), plain);
    showString(@"tabs", @"A\tB\ta", CGSizeMake(200, 100), plain);
    showString(@"empty", @"", CGSizeMake(100, 100), plain);
    showString(@"whole point sizes", @"AB aa", CGSizeMake(100, 100), @{NSFontAttributeName: font(13)});
    show(@"at a point", ^{ [@"AB a" drawAtPoint:CGPointMake(10, 10) withAttributes:plain]; });
    show(@"two lines at a point", ^{ [@"AB\na" drawAtPoint:CGPointMake(10, 10) withAttributes:plain]; });
    show(@"from its baseline", ^{ [@"AB aa BA" drawWithRect:CGRectMake(10, 60, 50, 60) options:0 attributes:plain context:nil]; });
    show(@"from its baseline, two lines", ^{ [@"AB\naa" drawWithRect:CGRectMake(10, 60, 50, 60) options:0 attributes:plain context:nil]; });
}

static void paragraphs(void) {
    NSString *text = @"AB aa BA a Aaa";
    CGSize size = CGSizeMake(67, 110);
    showString(@"left", text, size, attributes(^(NSMutableParagraphStyle *style) { style.alignment = NSTextAlignmentLeft; }));
    showString(@"center", text, size, attributes(^(NSMutableParagraphStyle *style) { style.alignment = NSTextAlignmentCenter; }));
    showString(@"right", text, size, attributes(^(NSMutableParagraphStyle *style) { style.alignment = NSTextAlignmentRight; }));
    showString(@"justified", @"AB aa BA aa Aaa", size, attributes(^(NSMutableParagraphStyle *style) { style.alignment = NSTextAlignmentJustified; }));
    showString(@"right to left", text, size, attributes(^(NSMutableParagraphStyle *style) {
        style.alignment = NSTextAlignmentNatural;
        style.baseWritingDirection = NSWritingDirectionRightToLeft;
    }));
    showString(@"by characters", text, size, attributes(^(NSMutableParagraphStyle *style) { style.lineBreakMode = NSLineBreakByCharWrapping; }));
    showString(@"clipped", text, size, attributes(^(NSMutableParagraphStyle *style) { style.lineBreakMode = NSLineBreakByClipping; }));
    showString(@"cut at the start", text, size, attributes(^(NSMutableParagraphStyle *style) { style.lineBreakMode = NSLineBreakByTruncatingHead; }));
    showString(@"cut at the end", text, size, attributes(^(NSMutableParagraphStyle *style) { style.lineBreakMode = NSLineBreakByTruncatingTail; }));
    showString(@"cut in the middle", text, size, attributes(^(NSMutableParagraphStyle *style) { style.lineBreakMode = NSLineBreakByTruncatingMiddle; }));
    showString(@"cut paragraphs", @"AB aa BA\naaaaaaaa\nA", size, attributes(^(NSMutableParagraphStyle *style) {
        style.lineBreakMode = NSLineBreakByTruncatingTail;
    }));
    showString(@"cut centered", text, size, attributes(^(NSMutableParagraphStyle *style) {
        style.lineBreakMode = NSLineBreakByTruncatingTail;
        style.alignment = NSTextAlignmentCenter;
    }));
    showString(@"indents", text, CGSizeMake(90, 110), attributes(^(NSMutableParagraphStyle *style) {
        style.firstLineHeadIndent = 20;
        style.headIndent = 10;
        style.tailIndent = -5;
    }));
    showString(@"indents to a width", text, CGSizeMake(90, 110), attributes(^(NSMutableParagraphStyle *style) {
        style.headIndent = 10;
        style.tailIndent = 70;
    }));
    showString(@"line spacing", text, size, attributes(^(NSMutableParagraphStyle *style) { style.lineSpacing = 6; }));
    showString(@"paragraph spacing", @"A\nB\na", size, attributes(^(NSMutableParagraphStyle *style) {
        style.paragraphSpacing = 5;
        style.paragraphSpacingBefore = 3;
    }));
    showString(@"tall lines", text, size, attributes(^(NSMutableParagraphStyle *style) { style.minimumLineHeight = 30; }));
    showString(@"low lines", text, size, attributes(^(NSMutableParagraphStyle *style) { style.maximumLineHeight = 16; }));
    showString(@"multiplied lines", text, size, attributes(^(NSMutableParagraphStyle *style) { style.lineHeightMultiple = 1.5; }));
    showString(@"tab stops", @"A\tB\ta", CGSizeMake(200, 100), attributes(^(NSMutableParagraphStyle *style) {
        style.tabStops = @[[[NSTextTab alloc] initWithTextAlignment:NSTextAlignmentLeft location:40 options:@{}],
                           [[NSTextTab alloc] initWithTextAlignment:NSTextAlignmentRight location:100 options:@{}]];
    }));
    showString(@"tab interval", @"A\tB\ta", CGSizeMake(200, 100), attributes(^(NSMutableParagraphStyle *style) {
        style.tabStops = @[];
        style.defaultTabInterval = 50;
    }));
}

static NSMutableAttributedString *attributed(NSString *text, NSDictionary *more) {
    NSMutableDictionary *all = [NSMutableDictionary dictionaryWithDictionary:@{NSFontAttributeName: font(20)}];
    if (more) [all addEntriesFromDictionary:more];
    return [[NSMutableAttributedString alloc] initWithString:text attributes:all];
}

static void attributedStrings(void) {
    CGSize size = CGSizeMake(80, 130);
    showAttributed(@"plain", attributed(@"AB aa BA", nil), size);
    NSMutableAttributedString *sizes = attributed(@"AB aa ", nil);
    [sizes appendAttributedString:attributed(@"B", @{NSFontAttributeName: font(40)})];
    [sizes appendAttributedString:attributed(@" a", nil)];
    showAttributed(@"two sizes", sizes, size);
    showAttributed(@"underlined", attributed(@"AB aa BA", @{NSUnderlineStyleAttributeName: @1}), size);
    showAttributed(@"struck through", attributed(@"AB aa BA", @{NSStrikethroughStyleAttributeName: @1}), size);
    showAttributed(@"background", attributed(@"AB aa BA", @{NSBackgroundColorAttributeName: Color.redColor}), size);
    showAttributed(@"kerned", attributed(@"AB aa BA", @{NSKernAttributeName: @2}), size);
    showAttributed(@"without ligatures", attributed(@"afia", @{NSLigatureAttributeName: @0}), size);
    NSMutableAttributedString *raised = attributed(@"AB", nil);
    [raised appendAttributedString:attributed(@"a", @{NSBaselineOffsetAttributeName: @6})];
    [raised appendAttributedString:attributed(@"A", @{NSBaselineOffsetAttributeName: @-6})];
    showAttributed(@"off the baseline", raised, size);
    NSMutableAttributedString *two = attributed(@"AB aa BA\n", nil);
    NSMutableParagraphStyle *right = [NSMutableParagraphStyle new];
    right.alignment = NSTextAlignmentRight;
    [two appendAttributedString:attributed(@"a B", @{NSParagraphStyleAttributeName: right})];
    showAttributed(@"two styles", two, size);
    showAttributed(@"empty attributed", attributed(@"", nil), size);

    NSStringDrawingContext *context = [NSStringDrawingContext new];
    [attributed(@"AB aa BA", nil) boundingRectWithSize:size options:NSStringDrawingUsesLineFragmentOrigin context:context];
    printf("context: %s scale %.2f\n", box(context.totalBounds).UTF8String, context.actualScaleFactor);
}

static void layoutManagers(void) {
    NSTextStorage *storage = [[NSTextStorage alloc] initWithAttributedString:attributed(@"AB fia BA a\nAaa\n", nil)];
    NSLayoutManager *manager = [NSLayoutManager new];
    NSTextContainer *container = [[NSTextContainer alloc] initWithSize:CGSizeMake(80, 1000)];
    [manager addTextContainer:container];
    [storage addLayoutManager:manager];
    [manager ensureLayoutForTextContainer:container];
    printf("layout manager: padding %.2f used %s glyphs %lu\n", container.lineFragmentPadding, box([manager usedRectForTextContainer:container]).UTF8String,
           (unsigned long)manager.numberOfGlyphs);
    show(@"layout manager", ^{ [manager drawGlyphsForGlyphRange:NSMakeRange(0, manager.numberOfGlyphs) atPoint:CGPointMake(10, 10)]; });
}

#if !TARGET_OS_OSX
static void labels(void) {
    NSString *texts[] = {@"AB aa BA a Aaa", @"AB\naa", @"afia"};
    for (int t = 0; t < 3; t++) {
        for (int lines = 0; lines <= 2; lines++) {
            UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, 67, 90)];
            label.text = texts[t];
            label.font = font(20);
            label.numberOfLines = lines;
            NSString *title = [NSString stringWithFormat:@"iOS, label %d of %d lines", t, lines];
            printf("%s: intrinsic %s, fits %s %s, text %s\n", title.UTF8String, points(label.intrinsicContentSize).UTF8String,
                   points([label sizeThatFits:CGSizeMake(67, 0)]).UTF8String,
                   points([label sizeThatFits:CGSizeMake(67, 30)]).UTF8String,
                   points([label textRectForBounds:label.bounds limitedToNumberOfLines:lines].size).UTF8String);
            show(title, ^{ [label drawTextInRect:CGRectMake(10, 10, 67, 90)]; });
        }
    }
    for (NSLineBreakMode mode = NSLineBreakByWordWrapping; mode <= NSLineBreakByTruncatingMiddle; mode++) {
        UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, 67, 90)];
        label.text = @"AB aa BA a Aaa";
        label.font = font(20);
        label.lineBreakMode = mode;
        show([NSString stringWithFormat:@"iOS, label broken by %ld", (long)mode], ^{ [label drawTextInRect:CGRectMake(10, 10, 67, 90)]; });
        label.numberOfLines = 2;
        label.textAlignment = NSTextAlignmentRight;
        show([NSString stringWithFormat:@"iOS, label of two lines broken by %ld", (long)mode], ^{ [label drawTextInRect:CGRectMake(10, 10, 67, 90)]; });
    }
    UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, 60, 50)];
    label.font = font(20);
    label.text = @"AB aa BA a Aaa";
    label.numberOfLines = 0;
    show(@"iOS, label too low", ^{ [label drawTextInRect:CGRectMake(10, 10, 67, 50)]; });
    NSMutableAttributedString *sizes = attributed(@"AB ", nil);
    [sizes appendAttributedString:attributed(@"B", @{NSFontAttributeName: font(40), NSUnderlineStyleAttributeName: @1})];
    label.attributedText = sizes;
    printf("iOS, label attributed: fits %s\n", points([label sizeThatFits:CGSizeMake(200, 0)]).UTF8String);
    show(@"iOS, label attributed", ^{ [label drawTextInRect:CGRectMake(10, 10, 100, 90)]; });
}
#endif

int main(void) {
    @autoreleasepool {
        CFErrorRef error = NULL;
        CTFontManagerRegisterFontsForURL((__bridge CFURLRef)[NSBundle.mainBundle URLForResource:@"Letterpress" withExtension:@"ttf"],
                                         kCTFontManagerScopeProcess, &error);
        Font *sized = font(20);
        printf("font: %s %.2f %.2f %.2f\n", sized.fontName.UTF8String, sized.ascender, sized.descender, sized.leading);
        strings();
        paragraphs();
        attributedStrings();
        layoutManagers();
#if !TARGET_OS_OSX
        labels();
#endif
    }
    return 0;
}
