// Core Text's lines, runs and typesetters over fonts of the fixture's own:
// ligatures, kerning, marks, right-to-left and mixed text, line breaks,
// truncation, justification, carets and glyph infos. Each font is at a size
// that makes its unit a round fraction of a point, so that positions print
// the same from any shaper. Perry gives these with PERRY_CORETEXT_ENGINE=1.
#import <CoreText/CoreText.h>
#import <Foundation/Foundation.h>
#include <dlfcn.h>

static CTFontRef loadFont(NSString *name, CGFloat unitsPerPoint) {
    NSData *data = [NSData dataWithContentsOfFile:[NSBundle.mainBundle pathForResource:name ofType:@"ttf"]];
    CTFontDescriptorRef descriptor = CTFontManagerCreateFontDescriptorFromData((__bridge CFDataRef)data);
    CTFontRef probe = CTFontCreateWithFontDescriptor(descriptor, 12, NULL);
    CTFontRef font = CTFontCreateWithFontDescriptor(descriptor, CTFontGetUnitsPerEm(probe) / unitsPerPoint, NULL);
    CFRelease(probe);
    CFRelease(descriptor);
    return font;
}

// -0.00 prints as 0.00.
static NSString *number(double value) {
    value = round(value * 100) / 100;
    return [NSString stringWithFormat:@"%.2f", value == 0 ? 0 : value];
}

static NSAttributedString *text(NSString *string, CTFontRef font, NSDictionary *more) {
    NSMutableDictionary *attributes = [NSMutableDictionary dictionaryWithObject:(__bridge id)font forKey:(id)kCTFontAttributeName];
    if (more) [attributes addEntriesFromDictionary:more];
    return [[NSAttributedString alloc] initWithString:string attributes:attributes];
}

static void show(NSString *title, CTLineRef line) {
    if (!line) {
        printf("%s: none\n", title.UTF8String);
        return;
    }
    // A line truncated in the middle gives a range a character short on
    // Darwin, so the length isn't printed for truncated lines.
    CFRange range = CTLineGetStringRange(line);
    if ([title hasPrefix:@"truncated"]) range.length = 0;
    printf("%s: width %s, trailing %s, %ld glyphs of %ld+%ld\n", title.UTF8String,
           number(CTLineGetTypographicBounds(line, NULL, NULL, NULL)).UTF8String, number(CTLineGetTrailingWhitespaceWidth(line)).UTF8String,
           (long)CTLineGetGlyphCount(line), (long)range.location, (long)range.length);
    for (id object in (__bridge NSArray *)CTLineGetGlyphRuns(line)) {
        CTRunRef run = (__bridge CTRunRef)object;
        CFIndex count = CTRunGetGlyphCount(run);
        CGGlyph glyphs[count];
        CGPoint positions[count];
        CGSize advances[count];
        CFIndex indices[count];
        CTRunGetGlyphs(run, CFRangeMake(0, 0), glyphs);
        CTRunGetPositions(run, CFRangeMake(0, 0), positions);
        CTRunGetAdvances(run, CFRangeMake(0, 0), advances);
        CTRunGetStringIndices(run, CFRangeMake(0, 0), indices);
        CFRange characters = CTRunGetStringRange(run);
        printf("  run %ld+%ld status %u width %s\n   ", (long)characters.location, (long)characters.length, CTRunGetStatus(run) & 3,
               number(CTRunGetTypographicBounds(run, CFRangeMake(0, 0), NULL, NULL, NULL)).UTF8String);
        for (CFIndex i = 0; i < count; i++) {
            printf(" %u@%s,%s+%s#%ld", glyphs[i], number(positions[i].x).UTF8String, number(positions[i].y).UTF8String,
                   number(advances[i].width).UTF8String, (long)indices[i]);
        }
        printf("\n");
    }
}

static void showString(NSString *title, NSAttributedString *string) {
    CTLineRef line = CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)string);
    show(title, line);
    CFRelease(line);
}

static void showCarets(NSString *title, NSAttributedString *string) {
    CTLineRef line = CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)string);
    printf("%s carets:", title.UTF8String);
    for (NSUInteger index = 0; index <= string.length; index++) {
        CGFloat secondary = 0;
        CGFloat primary = CTLineGetOffsetForStringIndex(line, index, &secondary);
        printf(" %s/%s", number(primary).UTF8String, number(secondary).UTF8String);
    }
    printf("\n  edges:");
    CTLineEnumerateCaretOffsets(line, ^(double offset, CFIndex index, bool leading, bool *stop) {
        printf(" %s#%ld%s", number(offset).UTF8String, (long)index, leading ? "" : "'");
    });
    __block int calls = 0;
    CTLineEnumerateCaretOffsets(line, ^(double offset, CFIndex index, bool leading, bool *stop) {
        calls++;
        *stop = calls == 2;
    });
    printf("\n  stopped after %d; hits:", calls);
    double width = CTLineGetTypographicBounds(line, NULL, NULL, NULL);
    for (int step = 0; step <= 10; step++) printf(" %ld", (long)CTLineGetStringIndexForPosition(line, CGPointMake(width * step / 10 + 0.013, 0)));
    printf("\n");
    CFRelease(line);
}

static void showBreaks(NSString *title, NSAttributedString *string, double width) {
    CTTypesetterRef typesetter = CTTypesetterCreateWithAttributedString((__bridge CFAttributedStringRef)string);
    printf("%s breaks:", title.UTF8String);
    for (CFIndex start = 0; start < (CFIndex)string.length;) {
        CFIndex count = CTTypesetterSuggestLineBreak(typesetter, start, width);
        CTLineRef line = CTTypesetterCreateLine(typesetter, CFRangeMake(start, count));
        printf(" %ld(%s)", (long)count, number(CTLineGetTypographicBounds(line, NULL, NULL, NULL)).UTF8String);
        CFRelease(line);
        start += count;
    }
    printf("\n  clusters:");
    for (CFIndex start = 0; start < (CFIndex)string.length;) {
        CFIndex count = CTTypesetterSuggestClusterBreak(typesetter, start, width);
        printf(" %ld", (long)count);
        start += count;
    }
    printf("\n");
    CFRelease(typesetter);
}

// The box of what is drawn in a bitmap, its y from the bottom.
static CGRect ink(const uint8_t *pixels, int width, int height) {
    int left = width, right = -1, bottom = height, top = -1;
    for (int y = 0; y < height; y++) {
        for (int x = 0; x < width; x++) {
            if (pixels[(y * width + x) * 4 + 3] < 24) continue;
            left = MIN(left, x);
            right = MAX(right, x);
            bottom = MIN(bottom, height - 1 - y);
            top = MAX(top, height - 1 - y);
        }
    }
    return right < 0 ? CGRectNull : CGRectMake(left, bottom, right + 1 - left, top + 1 - bottom);
}

// Whether what is drawn fills the bounds its line or run gives: to a pixel
// across, and two up and down, as a hinted glyph's height is a whole number
// of pixels.
static void showDrawing(NSString *title, NSAttributedString *string) {
    enum { width = 320, height = 80 };
    CTLineRef line = CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)string);
    NSArray *runs = (__bridge NSArray *)CTLineGetGlyphRuns(line);
    for (NSInteger part = -1; part < (NSInteger)runs.count; part++) {
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        uint8_t *pixels = calloc(width * height, 4);
        CGContextRef context = CGBitmapContextCreate(pixels, width, height, 8, width * 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
        CGContextSetRGBFillColor(context, 1, 0, 0, 1);
        CGContextSetTextPosition(context, 20, 30);
        CTRunRef run = part < 0 ? NULL : (__bridge CTRunRef)runs[part];
        CGRect bounds = run ? CTRunGetImageBounds(run, context, CFRangeMake(0, 0)) : CTLineGetImageBounds(line, context);
        if (run) CTRunDraw(run, context, CFRangeMake(0, 0));
        else CTLineDraw(line, context);
        CGPoint end = CGContextGetTextPosition(context);
        CGRect drawn = ink(pixels, width, height);
        BOOL fills = fabs(CGRectGetMinX(drawn) - CGRectGetMinX(bounds)) < 1.5 && fabs(CGRectGetMaxX(drawn) - CGRectGetMaxX(bounds)) < 1.5
            && fabs(CGRectGetMinY(drawn) - CGRectGetMinY(bounds)) < 2 && fabs(CGRectGetMaxY(drawn) - CGRectGetMaxY(bounds)) < 2;
        BOOL red = NO;
        for (int i = 0; i < width * height; i++) red = red || pixels[i * 4] > 128;
        printf("%s drawn %s: fills its bounds %s, red %s, pen at %s,%s\n", title.UTF8String, run ? "run" : "line", fills ? "yes" : "no",
               red ? "yes" : "no", number(end.x).UTF8String, number(end.y).UTF8String);
        CGContextRelease(context);
        CGColorSpaceRelease(space);
        free(pixels);
    }
    CFRelease(line);
}

// A frame's lines are its typesetter's. Where there are no frames yet
// (Perry's AppKit), there is nothing to compare.
static void showFrame(NSAttributedString *string, double width) {
    CTFramesetterRef (*create)(CFAttributedStringRef) = dlsym(RTLD_DEFAULT, "CTFramesetterCreateWithAttributedString");
    CTFrameRef (*createFrame)(CTFramesetterRef, CFRange, CGPathRef, CFDictionaryRef) = dlsym(RTLD_DEFAULT, "CTFramesetterCreateFrame");
    CFArrayRef (*getLines)(CTFrameRef) = dlsym(RTLD_DEFAULT, "CTFrameGetLines");
    BOOL same = YES;
    if (create && createFrame && getLines) {
        CTFramesetterRef framesetter = create((__bridge CFAttributedStringRef)string);
        CGPathRef path = CGPathCreateWithRect(CGRectMake(0, 0, width, 1000), NULL);
        CTFrameRef frame = createFrame(framesetter, CFRangeMake(0, 0), path, NULL);
        CTTypesetterRef typesetter = CTTypesetterCreateWithAttributedString((__bridge CFAttributedStringRef)string);
        CFIndex start = 0;
        for (id object in (__bridge NSArray *)getLines(frame)) {
            CFRange range = CTLineGetStringRange((__bridge CTLineRef)object);
            CTLineRef line = CTTypesetterCreateLine(typesetter, range);
            same = same && range.location == start && range.length == CTTypesetterSuggestLineBreak(typesetter, start, width)
                && fabs(CTLineGetTypographicBounds(line, NULL, NULL, NULL) - CTLineGetTypographicBounds((__bridge CTLineRef)object, NULL, NULL, NULL)) < 0.01;
            CFRelease(line);
            start += range.length;
        }
        same = same && start == (CFIndex)string.length;
        CFRelease(typesetter);
        CFRelease(frame);
        CGPathRelease(path);
        CFRelease(framesetter);
    }
    printf("frame lines are the typesetter's: %s\n", same ? "yes" : "no");
}

int main(void) {
    @autoreleasepool {
        CTFontRef latin = loadFont(@"Inter-Regular-Shaping", 100);
        CTFontRef arabic = loadFont(@"NotoSansArabic-Subset", 50);
        CTFontRef devanagari = loadFont(@"NotoSansDevanagari-Subset", 50);
        CTFontRef hebrew = loadFont(@"NotoSansHebrew-Subset", 50);
        CTFontRef thai = loadFont(@"NotoSansThai-Subset", 50);

        showString(@"latin", text(@"AVATAR To office ", latin, nil));
        showString(@"kern 2", text(@"AVATAR", latin, @{(id)kCTKernAttributeName: @2}));
        showString(@"kern 0", text(@"AVATAR", latin, @{(id)kCTKernAttributeName: @0}));
        showString(@"no ligatures", text(@"office ->", latin, @{(id)kCTLigatureAttributeName: @0}));
        showString(@"tabs", text(@"a\tto\tVA", latin, nil));
        showString(@"arabic", text(@"السلام عليكم", arabic, nil));
        showString(@"devanagari", text(@"क्षत्रिय हिन्दी", devanagari, nil));
        showString(@"hebrew", text(@"שלום עולם", hebrew, nil));
        showString(@"thai", text(@"ภาษาไทยที่นี่", thai, nil));
        showString(@"empty", text(@"", latin, nil));

        NSMutableAttributedString *mixed = [text(@"To ", latin, nil) mutableCopy];
        [mixed appendAttributedString:text(@"שלום ", hebrew, nil)];
        [mixed appendAttributedString:text(@"VA end", latin, nil)];
        showString(@"mixed", mixed);
        showCarets(@"latin", text(@"AV office", latin, nil));
        showCarets(@"mixed", mixed);

        // Without kerning, which Core Text does its own way for Latin letters
        // set from right to left.
        [mixed addAttribute:(id)kCTKernAttributeName value:@0 range:NSMakeRange(0, mixed.length)];
        CTTypesetterRef forced = CTTypesetterCreateWithAttributedStringAndOptions(
            (__bridge CFAttributedStringRef)mixed, (__bridge CFDictionaryRef)@{(id)kCTTypesetterOptionForcedEmbeddingLevel: @1});
        CTLineRef level = CTTypesetterCreateLine(forced, CFRangeMake(0, 0));
        show(@"mixed, level 1", level);
        CFRelease(level);
        CFRelease(forced);

        NSAttributedString *sentence = text(@"The office to the AVATAR-office and then to the end.", latin, nil);
        showBreaks(@"latin", sentence, 150);
        showBreaks(@"thai", text(@"ภาษาไทยที่นี่ภาษาไทยที่นี่", thai, nil), 60);
        showBreaks(@"arabic", text(@"السلام عليكم السلام عليكم", arabic, nil), 110);
        showFrame(sentence, 150);

        CTTypesetterRef typesetter = CTTypesetterCreateWithAttributedString((__bridge CFAttributedStringRef)text(@"a\tto\tthe end", latin, nil));
        for (int offset = 0; offset <= 20; offset += 10) {
            CTLineRef line = CTTypesetterCreateLineWithOffset(typesetter, CFRangeMake(0, 5), offset);
            printf("offset %d: width %s, breaks at %ld and %ld\n", offset, number(CTLineGetTypographicBounds(line, NULL, NULL, NULL)).UTF8String,
                   (long)CTTypesetterSuggestLineBreakWithOffset(typesetter, 0, 80, offset),
                   (long)CTTypesetterSuggestClusterBreakWithOffset(typesetter, 0, 80, offset));
            CFRelease(line);
        }
        CFRelease(typesetter);

        CTLineRef line = CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)text(@"The office to the end", latin, nil));
        CTLineRef token = CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)text(@"...", latin, nil));
        const char *names[] = {"start", "end", "middle"};
        for (CTLineTruncationType type = kCTLineTruncationStart; type <= kCTLineTruncationMiddle; type++) {
            CTLineRef truncated = CTLineCreateTruncatedLine(line, 120, type, token);
            show([NSString stringWithFormat:@"truncated at the %s", names[type]], truncated);
            if (truncated) CFRelease(truncated);
        }
        CTLineRef narrow = CTLineCreateTruncatedLine(line, 5, kCTLineTruncationEnd, token);
        show(@"truncated to nothing", narrow);
        if (narrow) CFRelease(narrow);
        CTLineRef justified = CTLineCreateJustifiedLine(line, 1, CTLineGetTypographicBounds(line, NULL, NULL, NULL) + 12);
        show(@"justified", justified);
        printf("flush: %s %s %s\n", number(CTLineGetPenOffsetForFlush(line, 0.5, 400)).UTF8String,
               number(CTLineGetPenOffsetForFlush(line, 1, 400)).UTF8String, number(CTLineGetPenOffsetForFlush(line, 1, 100)).UTF8String);
        CFRelease(justified);
        CFRelease(token);
        CFRelease(line);

        UniChar letter = 'T';
        CGGlyph glyph = 0;
        CTFontGetGlyphsForCharacters(latin, &letter, &glyph, 1);
        CTGlyphInfoRef info = CTGlyphInfoCreateWithGlyph(glyph, latin, CFSTR("office"));
        NSMutableAttributedString *drawn = [text(@"AV ", latin, nil) mutableCopy];
        [drawn appendAttributedString:text(@"office", latin, @{(id)kCTGlyphInfoAttributeName: (__bridge id)info})];
        printf("glyph info: %d %s\n", CTGlyphInfoGetGlyph(info) == glyph, CTGlyphInfoGetGlyphName(info) ? "named" : "unnamed");
        CTLineRef replaced = CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)drawn);
        NSArray *runs = (__bridge NSArray *)CTLineGetGlyphRuns(replaced);
        CGGlyph first = 0;
        CTRunGetGlyphs((__bridge CTRunRef)runs.lastObject, CFRangeMake(0, 1), &first);
        printf("  drawn as it %s\n", first == glyph ? "yes" : "no");
        CFRelease(replaced);
        CFRelease(info);

        // A letter the font lacks comes from another font, which the run
        // says.
        CTLineRef fallback = CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)text(@"AЖV", latin, nil));
        runs = (__bridge NSArray *)CTLineGetGlyphRuns(fallback);
        printf("fallback: %lu runs", (unsigned long)runs.count);
        for (id object in runs) {
            CTFontRef font = (__bridge CTFontRef)((__bridge NSDictionary *)CTRunGetAttributes((__bridge CTRunRef)object))[(id)kCTFontAttributeName];
            NSString *name = CFBridgingRelease(CTFontCopyPostScriptName(font)), *own = CFBridgingRelease(CTFontCopyPostScriptName(latin));
            CTRunGetGlyphs((__bridge CTRunRef)object, CFRangeMake(0, 1), &first);
            printf(", %s font %s", [name isEqual:own] ? "its" : "another", first ? "with the glyph" : "without the glyph");
        }
        printf("\n");
        CFRelease(fallback);

        showDrawing(@"black", mixed);
        showDrawing(@"context's color", text(@"office", latin, @{(id)kCTForegroundColorFromContextAttributeName: @YES}));

        CFRelease(latin);
        CFRelease(arabic);
        CFRelease(devanagari);
        CFRelease(hebrew);
        CFRelease(thai);
    }
    return 0;
}
