// Core Text's lines, runs and typesetters over fonts of the fixture's own:
// ligatures, kerning, marks, right-to-left and mixed text, line breaks,
// truncation, justification, carets and glyph infos; and its frames, with
// paragraph styles, tabs, shapes and run delegates. Each font is at a size
// that makes its unit a round fraction of a point, so that positions print
// the same from any shaper. Perry gives these with PERRY_CORETEXT_ENGINE=1.
#import <CoreText/CoreText.h>
#import <Foundation/Foundation.h>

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

// A frame's lines are its typesetter's.
static void showFrame(NSAttributedString *string, double width) {
    CTFramesetterRef framesetter = CTFramesetterCreateWithAttributedString((__bridge CFAttributedStringRef)string);
    CGPathRef path = CGPathCreateWithRect(CGRectMake(0, 0, width, 1000), NULL);
    CTFrameRef frame = CTFramesetterCreateFrame(framesetter, CFRangeMake(0, 0), path, NULL);
    CTTypesetterRef typesetter = CTTypesetterCreateWithAttributedString((__bridge CFAttributedStringRef)string);
    BOOL same = YES;
    CFIndex start = 0;
    for (id object in (__bridge NSArray *)CTFrameGetLines(frame)) {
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
    printf("frame lines are the typesetter's: %s\n", same ? "yes" : "no");
}

// The lines of a frame in a path, which is released, and the size suggested
// for its box. Positions have three decimals: the font has 200 units a point.
static void showLines(NSString *title, NSAttributedString *string, CGPathRef path, NSDictionary *attributes) {
    CTFramesetterRef framesetter = CTFramesetterCreateWithAttributedString((__bridge CFAttributedStringRef)string);
    CTFrameRef frame = CTFramesetterCreateFrame(framesetter, CFRangeMake(0, 0), path, (__bridge CFDictionaryRef)attributes);
    NSArray *lines = (__bridge NSArray *)CTFrameGetLines(frame);
    CGPoint origins[lines.count + 1];
    CTFrameGetLineOrigins(frame, CFRangeMake(0, 0), origins);
    CFRange visible = CTFrameGetVisibleStringRange(frame), all = CTFrameGetStringRange(frame);
    printf("frame, %s: %ld of %ld,", title.UTF8String, (long)visible.length, (long)all.length);
    for (NSUInteger i = 0; i < lines.count; i++) {
        CFRange range = CTLineGetStringRange((__bridge CTLineRef)lines[i]);
        // 0 for a rounded -0.
        printf(" %ld+%ld@%.3f,%.3f", (long)range.location, (long)range.length, round(origins[i].x * 1000) / 1000 + 0.0,
               round(origins[i].y * 1000) / 1000 + 0.0);
    }
    CGRect box;
    if (CGPathIsRect(path, &box) && !attributes) {
        CFRange fit;
        CGSize size = CTFramesetterSuggestFrameSizeWithConstraints(framesetter, CFRangeMake(0, 0), NULL, CGSizeMake(box.size.width, 0), &fit);
        printf("; size %.3fx%.3f for %ld", size.width, size.height, (long)fit.length);
    }
    printf("\n");
    CFRelease(frame);
    CFRelease(framesetter);
    CGPathRelease(path);
}

static CGPathRef box(double width, double height) { return CGPathCreateWithRect(CGRectMake(10, 20, width, height), NULL); }

static void showStyled(NSString *title, NSString *string, CTFontRef font, const CTParagraphStyleSetting *settings, size_t count) {
    CTParagraphStyleRef style = CTParagraphStyleCreate(settings, count);
    showLines(title, text(string, font, @{(id)kCTParagraphStyleAttributeName: (__bridge id)style}), box(150, 150), nil);
    CFRelease(style);
}

static void showParagraphs(CTFontRef font) {
    NSString *two = @"The office to the AVATAR office and then to the end.\nThen the office.";
    for (uint8_t alignment = 0; alignment <= 4; alignment++) {
        CTParagraphStyleSetting setting = {kCTParagraphStyleSpecifierAlignment, 1, &alignment};
        showStyled([NSString stringWithFormat:@"alignment %d", alignment], two, font, &setting, 1);
    }
    for (uint8_t mode = kCTLineBreakByWordWrapping; mode <= kCTLineBreakByClipping; mode++) {
        CTParagraphStyleSetting setting = {kCTParagraphStyleSpecifierLineBreakMode, 1, &mode};
        showStyled([NSString stringWithFormat:@"break mode %d", mode], two, font, &setting, 1);
    }
    struct { const char *name; CTParagraphStyleSpecifier specifier; CGFloat value; } numbers[] = {
        {"first line indent", kCTParagraphStyleSpecifierFirstLineHeadIndent, 20},
        {"head indent", kCTParagraphStyleSpecifierHeadIndent, 15},
        {"tail indent", kCTParagraphStyleSpecifierTailIndent, 100},
        {"negative tail indent", kCTParagraphStyleSpecifierTailIndent, -30},
        {"line height multiple", kCTParagraphStyleSpecifierLineHeightMultiple, 1.5},
        {"maximum line height", kCTParagraphStyleSpecifierMaximumLineHeight, 9},
        {"minimum line height", kCTParagraphStyleSpecifierMinimumLineHeight, 21},
        {"paragraph spacing", kCTParagraphStyleSpecifierParagraphSpacing, 7},
        {"paragraph spacing before", kCTParagraphStyleSpecifierParagraphSpacingBefore, 6},
        {"maximum line spacing", kCTParagraphStyleSpecifierMaximumLineSpacing, -2},
        {"minimum line spacing", kCTParagraphStyleSpecifierMinimumLineSpacing, 3},
        {"line spacing adjustment", kCTParagraphStyleSpecifierLineSpacingAdjustment, 2.5},
        {"negative line spacing", kCTParagraphStyleSpecifierLineSpacingAdjustment, -2},
    };
    for (size_t i = 0; i < sizeof numbers / sizeof *numbers; i++) {
        CTParagraphStyleSetting setting = {numbers[i].specifier, sizeof(CGFloat), &numbers[i].value};
        showStyled(@(numbers[i].name), two, font, &setting, 1);
    }
    int8_t direction = kCTWritingDirectionRightToLeft;
    CGFloat first = 12, rest = 4;
    CTParagraphStyleSetting mirrored[] = {{kCTParagraphStyleSpecifierBaseWritingDirection, 1, &direction},
                                          {kCTParagraphStyleSpecifierFirstLineHeadIndent, sizeof first, &first},
                                          {kCTParagraphStyleSpecifierHeadIndent, sizeof rest, &rest}};
    showStyled(@"right to left", two, font, mirrored, 3);

    NSString *columns = @"a\tto\tthe\tend\n1.5\t12.25\t3";
    CTTextTabRef right = CTTextTabCreate(kCTTextAlignmentRight, 60, NULL), center = CTTextTabCreate(kCTTextAlignmentCenter, 90, NULL);
    CTTextTabRef decimal = CTTextTabCreate(kCTTextAlignmentRight, 40, (__bridge CFDictionaryRef)@{
        (id)kCTTabColumnTerminatorsAttributeName: [NSCharacterSet characterSetWithCharactersInString:@"."]});
    CFArrayRef tabs = CFBridgingRetain(@[(__bridge id)right, (__bridge id)center]), decimals = CFBridgingRetain(@[(__bridge id)decimal]);
    CGFloat interval = 33;
    CTParagraphStyleSetting stops[] = {{kCTParagraphStyleSpecifierTabStops, sizeof tabs, &tabs},
                                       {kCTParagraphStyleSpecifierDefaultTabInterval, sizeof interval, &interval}};
    CTParagraphStyleSetting points = {kCTParagraphStyleSpecifierTabStops, sizeof decimals, &decimals};
    CTParagraphStyleRef styles[] = {CTParagraphStyleCreate(stops, 2), CTParagraphStyleCreate(&points, 1), CTParagraphStyleCreate(NULL, 0)};
    const char *names[] = {"tabs", "decimal tabs", "default tabs"};
    for (int i = 0; i < 3; i++) {
        NSAttributedString *string = text(columns, font, @{(id)kCTParagraphStyleAttributeName: (__bridge id)styles[i]});
        showLines(@(names[i]), string, box(200, 60), nil);
        showString(@(names[i]), [string attributedSubstringFromRange:NSMakeRange(0, 8)]);
    }
    printf("tab: alignment %d at %s, options %s; %d at %s\n", CTTextTabGetAlignment(decimal), number(CTTextTabGetLocation(decimal)).UTF8String,
           CTTextTabGetOptions(decimal) ? "yes" : "no", CTTextTabGetAlignment(center), number(CTTextTabGetLocation(center)).UTF8String);

    // Every setting comes back, from a copy too.
    for (int i = 0; i < 3; i += 2) {
        CTParagraphStyleRef copy = CTParagraphStyleCreateCopy(styles[i]);
        printf("style:");
        for (uint32_t specifier = 0; specifier <= kCTParagraphStyleSpecifierCount; specifier++) {
            uint8_t small = 0xAA;
            CGFloat large = -7;
            CFArrayRef array = NULL;
            if (specifier == kCTParagraphStyleSpecifierTabStops) {
                CTParagraphStyleGetValueForSpecifier(copy, specifier, sizeof array, &array);
                printf(" %ld tabs", (long)CFArrayGetCount(array));
            } else if (specifier == kCTParagraphStyleSpecifierAlignment || specifier == kCTParagraphStyleSpecifierLineBreakMode
                       || specifier == kCTParagraphStyleSpecifierBaseWritingDirection) {
                bool known = CTParagraphStyleGetValueForSpecifier(copy, specifier, 1, &small);
                printf(" %d(%d)", (int8_t)small, known);
            } else if (specifier != kCTParagraphStyleSpecifierLineBoundsOptions) {
                // Core Text's copies lose the default tab interval.
                CTParagraphStyleRef style = specifier == kCTParagraphStyleSpecifierDefaultTabInterval ? styles[i] : copy;
                bool known = CTParagraphStyleGetValueForSpecifier(style, specifier, sizeof large, &large);
                printf(" %g(%d)", large, known);
            }
        }
        uint8_t tooSmall[4];
        printf(" %d\n", CTParagraphStyleGetValueForSpecifier(copy, kCTParagraphStyleSpecifierHeadIndent, 2, tooSmall));
        CFRelease(copy);
    }
    printf("types: %d %d\n", CFGetTypeID(styles[0]) == CTParagraphStyleGetTypeID(), CFGetTypeID(right) == CTTextTabGetTypeID());
    for (int i = 0; i < 3; i++) CFRelease(styles[i]);
    CFRelease(decimals);
    CFRelease(tabs);
    CFRelease(decimal);
    CFRelease(center);
    CFRelease(right);
}

static CGPathRef polygon(const CGPoint *points, size_t count) {
    CGMutablePathRef path = CGPathCreateMutable();
    CGPathAddLines(path, NULL, points, count);
    CGPathCloseSubpath(path);
    return path;
}

static void showShapes(CTFontRef font) {
    NSAttributedString *long_ = text([@"" stringByPaddingToLength:400 withString:@"The office to the AVATAR office and then to the end. " startingAtIndex:0], font, nil);
    showLines(@"too low a box", long_, box(120, 40), nil);
    showLines(@"ellipse", long_, CGPathCreateWithEllipseInRect(CGRectMake(5, 5, 160, 120), NULL), nil);
    CGPoint corners[] = {{0, 0}, {160, 0}, {160, 120}};
    showLines(@"triangle", long_, polygon(corners, 3), nil);
    CGMutablePathRef nested = CGPathCreateMutable();
    CGPathAddRect(nested, NULL, CGRectMake(0, 0, 160, 100));
    CGPathAddRect(nested, NULL, CGRectMake(60, 30, 40, 40));
    showLines(@"even-odd", long_, CGPathCreateCopy(nested), nil);
    showLines(@"winding", long_, nested, @{(id)kCTFramePathFillRuleAttributeName: @(kCTFramePathFillWindingNumber)});
    showLines(@"path width", long_, box(160, 80), @{(id)kCTFramePathWidthAttributeName: @12});
    CGPathRef hole = CGPathCreateWithRect(CGRectMake(70, 50, 40, 30), NULL);
    showLines(@"clipping path", long_, box(160, 80), @{(id)kCTFrameClippingPathsAttributeName: @[(__bridge id)hole]});
    showLines(@"clipping dictionary", long_, box(160, 80), @{(id)kCTFrameClippingPathsAttributeName: @[
        @{(id)kCTFramePathClippingPathAttributeName: (__bridge id)hole, (id)kCTFramePathWidthAttributeName: @8}]});
    CGPathRelease(hole);
    showLines(@"right to left lines", long_, box(60, 140), @{(id)kCTFrameProgressionAttributeName: @(kCTFrameProgressionRightToLeft)});
    showLines(@"left to right lines", long_, box(60, 140), @{(id)kCTFrameProgressionAttributeName: @(kCTFrameProgressionLeftToRight)});

    // A part of the text, and what a frame remembers.
    CTFramesetterRef framesetter = CTFramesetterCreateWithAttributedString((__bridge CFAttributedStringRef)long_);
    CGPathRef path = box(120, 40);
    NSDictionary *attributes = @{(id)kCTFrameProgressionAttributeName: @0};
    CTFrameRef frame = CTFramesetterCreateFrame(framesetter, CFRangeMake(4, 300), path, (__bridge CFDictionaryRef)attributes);
    CFRange range = CTFrameGetStringRange(frame), visible = CTFrameGetVisibleStringRange(frame);
    CGPoint origins[4] = {{-1, -1}, {-1, -1}, {-1, -1}, {-1, -1}};
    CTFrameGetLineOrigins(frame, CFRangeMake(1, 2), origins);
    printf("part: %ld+%ld, visible %ld+%ld, path %d, attributes %d, origins %.3f %.3f %.0f\n", (long)range.location, (long)range.length,
           (long)visible.location, (long)visible.length, CGPathEqualToPath(CTFrameGetPath(frame), path),
           [(__bridge id)CTFrameGetFrameAttributes(frame) isEqual:attributes], origins[0].y, origins[1].y, origins[2].y);
    CFRange fit;
    CGSize size = CTFramesetterSuggestFrameSizeWithConstraints(framesetter, CFRangeMake(4, 300), NULL, CGSizeMake(120, 40), &fit);
    printf("part: size %.3fx%.3f for %ld+%ld\n", size.width, size.height, (long)fit.location, (long)fit.length);
    CTTypesetterRef typesetter = CTTypesetterCreateWithAttributedString((__bridge CFAttributedStringRef)long_);
    CTFramesetterRef other = CTFramesetterCreateWithTypesetter(typesetter);
    CTFrameRef same = CTFramesetterCreateFrame(other, CFRangeMake(4, 300), path, NULL);
    printf("by a typesetter: %d, %ld lines; types: %d %d %d\n", CTFramesetterGetTypesetter(other) == typesetter,
           (long)CFArrayGetCount(CTFrameGetLines(same)), CFGetTypeID(other) == CTFramesetterGetTypeID(), CFGetTypeID(frame) == CTFrameGetTypeID(),
           CFGetTypeID(typesetter) == CTTypesetterGetTypeID());
    CFRelease(same);
    CFRelease(other);
    CFRelease(typesetter);
    CFRelease(frame);
    CGPathRelease(path);
    CFRelease(framesetter);
}

static int delegatesGone;
static void delegateGone(void *size) { delegatesGone += size != NULL; }
static CGFloat delegateAscent(void *size) { return ((CGSize *)size)->height; }
static CGFloat delegateDescent(void *size) { return 2; }
static CGFloat delegateWidth(void *size) { return ((CGSize *)size)->width; }

static void showDelegate(CTFontRef font) {
    static CGSize size = {30, 18};
    @autoreleasepool {
        CTRunDelegateCallbacks callbacks = {kCTRunDelegateCurrentVersion, delegateGone, delegateAscent, delegateDescent, delegateWidth};
        CTRunDelegateRef delegate = CTRunDelegateCreate(&callbacks, &size);
        NSMutableAttributedString *string = [text(@"to the ", font, nil) mutableCopy];
        [string appendAttributedString:text(@"\uFFFC", font, @{(id)kCTRunDelegateAttributeName: (__bridge id)delegate})];
        [string appendAttributedString:text(@" office and the end", font, nil)];
        CTLineRef line = CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)string);
        CGFloat ascent, descent;
        double width = CTLineGetTypographicBounds(line, &ascent, &descent, NULL);
        printf("delegate: context %d, type %d, line %.3f wide, %.3f high\n", CTRunDelegateGetRefCon(delegate) == &size,
               CFGetTypeID(delegate) == CTRunDelegateGetTypeID(), width, ascent);
        CFRelease(line);
        showLines(@"delegate", string, box(90, 90), nil);
        CFRelease(delegate);
    }
    printf("delegates gone: %d\n", delegatesGone);
}

// Whether what is drawn at 20,30 in a bitmap has ink of a color in a box.
static void showInk(NSString *title, NSAttributedString *string, NSArray<NSArray *> *places) {
    enum { width = 160, height = 80 };
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    uint8_t *pixels = calloc(width * height, 4);
    CGContextRef context = CGBitmapContextCreate(pixels, width, height, 8, width * 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CTLineRef line = CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)string);
    CGContextSetRGBFillColor(context, 1, 0, 0, 1);
    CGContextSetRGBStrokeColor(context, 0, 1, 0, 1);
    CGContextSetTextPosition(context, 20, 30);
    CTLineDraw(line, context);
    printf("%s:", title.UTF8String);
    for (NSArray *place in places) {
        int x0 = [place[1] intValue], y0 = [place[2] intValue], x1 = [place[3] intValue], y1 = [place[4] intValue], count[4] = {0};
        for (int y = y0; y < y1; y++) {
            for (int x = x0; x < x1; x++) {
                const uint8_t *pixel = pixels + ((height - 1 - y) * width + x) * 4;
                if (pixel[3] < 100) continue;
                int most = MAX(pixel[0], MAX(pixel[1], pixel[2]));
                count[most < 100 ? 3 : most == pixel[0] ? 0 : most == pixel[1] ? 1 : 2]++;
            }
        }
        printf(" %s%s%s%s%s%s;", [place[0] UTF8String], count[0] ? " red" : "", count[1] ? " green" : "", count[2] ? " blue" : "",
               count[3] ? " black" : "", count[0] + count[1] + count[2] + count[3] ? "" : " nothing");
    }
    printf("\n");
    CFRelease(line);
    CGContextRelease(context);
    CGColorSpaceRelease(space);
    free(pixels);
}

static void showDecorations(CTFontRef font) {
    CTFontRef large = CTFontCreateCopyWithAttributes(font, 40, NULL, NULL);
    const CGFloat components[] = {0, 0, 1, 1};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    id blue = CFBridgingRelease(CGColorCreate(space, components)), yes = @YES;
    // T's stem, and beside it under its bar; then what is under the letters,
    // and under the spaces after them.
    NSArray *places = @[@[@"stem", @31, @35, @34, @50], @[@"under", @22, @20, @40, @29], @[@"spaces", @52, @20, @70, @29]];
    NSString *string = @"T  ";
    showInk(@"plain", text(string, large, nil), places);
    showInk(@"underlined", text(string, large, @{(id)kCTUnderlineStyleAttributeName: @1}), places);
    showInk(@"underlined in blue", text(string, large, @{(id)kCTUnderlineStyleAttributeName: @2, (id)kCTUnderlineColorAttributeName: blue}), places);
    showInk(@"underlined, text blue", text(string, large, @{(id)kCTUnderlineStyleAttributeName: @9, (id)kCTForegroundColorAttributeName: blue}), places);
    showInk(@"underlined, context's color", text(string, large, @{(id)kCTUnderlineStyleAttributeName: @1,
                                                                 (id)kCTForegroundColorFromContextAttributeName: yes}), places);
    showInk(@"outlined in blue", text(string, large, @{(id)kCTStrokeWidthAttributeName: @2, (id)kCTStrokeColorAttributeName: blue}), places);
    showInk(@"filled, outlined in blue", text(string, large, @{(id)kCTStrokeWidthAttributeName: @-2, (id)kCTStrokeColorAttributeName: blue}), places);
    CGColorSpaceRelease(space);
    CFRelease(large);
}

// Where a frame is drawn: whether its ink is where its lines' glyphs are.
static void showFrameDrawing(CTFontRef font, CTFrameProgression progression) {
    enum { width = 120, height = 120 };
    CTFramesetterRef framesetter = CTFramesetterCreateWithAttributedString(
        (__bridge CFAttributedStringRef)text(@"The office to the AVATAR end", font, @{(id)kCTForegroundColorFromContextAttributeName: @YES}));
    CGPathRef path = CGPathCreateWithRect(CGRectMake(15, 25, 70, 70), NULL);
    CTFrameRef frame = CTFramesetterCreateFrame(framesetter, CFRangeMake(0, 0), path,
                                                (__bridge CFDictionaryRef)@{(id)kCTFrameProgressionAttributeName: @(progression)});
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    uint8_t *pixels = calloc(width * height, 4);
    CGContextRef context = CGBitmapContextCreate(pixels, width, height, 8, width * 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    NSArray *lines = (__bridge NSArray *)CTFrameGetLines(frame);
    CGPoint origins[lines.count + 1];
    CTFrameGetLineOrigins(frame, CFRangeMake(0, 0), origins);
    CGRect bounds = CGRectNull;
    for (NSUInteger i = 0; i < lines.count; i++) {
        CGRect line = CTLineGetBoundsWithOptions((__bridge CTLineRef)lines[i], kCTLineBoundsUseGlyphPathBounds);
        // A quarter clockwise, x goes down and y goes right.
        if (progression) line = CGRectMake(line.origin.y, -CGRectGetMaxX(line), line.size.height, line.size.width);
        bounds = CGRectUnion(bounds, CGRectOffset(line, 15 + origins[i].x, 25 + origins[i].y));
    }
    CGContextSetRGBFillColor(context, 1, 0, 0, 1);
    CTFrameDraw(frame, context);
    CGRect drawn = ink(pixels, width, height);
    BOOL fills = fabs(CGRectGetMinX(drawn) - CGRectGetMinX(bounds)) < 2 && fabs(CGRectGetMaxX(drawn) - CGRectGetMaxX(bounds)) < 2
        && fabs(CGRectGetMinY(drawn) - CGRectGetMinY(bounds)) < 2 && fabs(CGRectGetMaxY(drawn) - CGRectGetMaxY(bounds)) < 2;
    printf("frame drawn, progression %u: %lu lines, where they are %s\n", progression, (unsigned long)lines.count, fills ? "yes" : "no");
    CGContextRelease(context);
    CGColorSpaceRelease(space);
    free(pixels);
    CFRelease(frame);
    CGPathRelease(path);
    CFRelease(framesetter);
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

        // At this size the font's ascent and descent are 10 and 2 points, in
        // Perry's UIKit too, which rounds to the same.
        CTFontRef body = loadFont(@"Inter-Regular-Shaping", 200);
        showParagraphs(body);
        showShapes(body);
        showDelegate(body);
        showDecorations(body);
        for (CTFrameProgression progression = 0; progression <= 2; progression++) showFrameDrawing(body, progression);
        CFRelease(body);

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
