// Core Text's fonts, descriptors, collections and font manager, over fonts
// of the fixture's own (Scripts/make-typecase-fonts.py), so that what they
// answer doesn't depend on the fonts a system has. iOS lacks some of the
// functions, so it leaves out the lines that begin with "macOS".
#import <CoreText/CoreText.h>
#import <Foundation/Foundation.h>

// -0 prints as 0.
static NSString *number(double value) {
    value = round(value * 1000) / 1000;
    return [NSString stringWithFormat:@"%g", value == 0 ? 0 : value];
}

// To a tenth, for what Core Text is a unit off in: the widest glyph's box in
// a font with axes, and advances down the page.
static NSString *tenths(double value) { return number(round(value * 10) / 10); }

// A value on one line, dictionaries by key.
static NSString *show(id value) {
    if (!value) return @"none";
    if ([value isKindOfClass:NSString.class]) return value;
    if ([value isKindOfClass:NSURL.class]) return [value lastPathComponent];
    if ([value isKindOfClass:NSNumber.class]) return number([value doubleValue]);
    NSMutableArray *parts = [NSMutableArray array];
    if ([value isKindOfClass:NSDictionary.class]) {
        NSArray *keys = [[value allKeys] sortedArrayUsingComparator:^(id a, id b) { return [show(a) compare:show(b)]; }];
        for (id key in keys) [parts addObject:[NSString stringWithFormat:@"%@: %@", show(key), show(value[key])]];
        return [NSString stringWithFormat:@"{%@}", [parts componentsJoinedByString:@", "]];
    }
    if ([value isKindOfClass:NSArray.class]) {
        for (id item in value) [parts addObject:show(item)];
        return [NSString stringWithFormat:@"[%@]", [parts componentsJoinedByString:@", "]];
    }
    if ([value isKindOfClass:NSCharacterSet.class]) {
        for (uint32_t c = 0; c < 0x10000; c++)
            if ([value longCharacterIsMember:c]) [parts addObject:[NSString stringWithFormat:@"%X", c]];
        return [NSString stringWithFormat:@"<%@>", [parts componentsJoinedByString:@" "]];
    }
    if (CFGetTypeID((__bridge CFTypeRef)value) == CTFontDescriptorGetTypeID())
        return [NSString stringWithFormat:@"descriptor of %@", show(CFBridgingRelease(CTFontDescriptorCopyAttribute((__bridge CTFontDescriptorRef)value, kCTFontNameAttribute)))];
    return @"object";
}

static void print(NSString *title, id value) { printf("%s: %s\n", title.UTF8String, show(value).UTF8String); }

static NSURL *file(NSString *name) {
    return [NSBundle.mainBundle URLForResource:name.stringByDeletingPathExtension withExtension:name.pathExtension];
}

// Descriptors' names, in order.
static NSArray *names(CFArrayRef descriptors) {
    if (!descriptors) return nil;
    NSMutableArray *names = [NSMutableArray array];
    for (id descriptor in (__bridge NSArray *)descriptors)
        [names addObject:CFBridgingRelease(CTFontDescriptorCopyAttribute((__bridge CTFontDescriptorRef)descriptor, kCTFontNameAttribute)) ?: @"none"];
    return [names sortedArrayUsingSelector:@selector(compare:)];
}

static NSString *fontName(CTFontRef font) {
    if (!font) return @"none";
    return [NSString stringWithFormat:@"%@ at %@", CFBridgingRelease(CTFontCopyPostScriptName(font)), number(CTFontGetSize(font))];
}

static NSString *rect(CGRect r) {
    return [NSString stringWithFormat:@"%@,%@ %@x%@", number(r.origin.x), number(r.origin.y), number(r.size.width), number(r.size.height)];
}

static CGRect tenthsOf(CGRect r) {
    return CGRectMake(round(r.origin.x * 10) / 10, round(r.origin.y * 10) / 10, round(r.size.width * 10) / 10, round(r.size.height * 10) / 10);
}

static NSString *error(CFErrorRef error) {
    if (!error) return @"no error";
    NSError *e = CFBridgingRelease(error);
    return [NSString stringWithFormat:@"%@ %ld about %@", e.domain, (long)e.code, show(e.userInfo[(id)kCTFontManagerErrorFontURLsKey])];
}

static void showFont(NSString *title, CTFontRef font) {
    printf("== %s\n", title.UTF8String);
    print(@"font", fontName(font));
    print(@"family", CFBridgingRelease(CTFontCopyFamilyName(font)));
    print(@"full name", CFBridgingRelease(CTFontCopyFullName(font)));
    print(@"display name", CFBridgingRelease(CTFontCopyDisplayName(font)));
    NSArray *keys = @[(id)kCTFontCopyrightNameKey, (id)kCTFontFamilyNameKey, (id)kCTFontSubFamilyNameKey, (id)kCTFontStyleNameKey,
                      (id)kCTFontUniqueNameKey, (id)kCTFontFullNameKey, (id)kCTFontVersionNameKey, (id)kCTFontPostScriptNameKey,
                      (id)kCTFontTrademarkNameKey, (id)kCTFontManufacturerNameKey, (id)kCTFontDesignerNameKey, (id)kCTFontDescriptionNameKey,
                      (id)kCTFontVendorURLNameKey, (id)kCTFontDesignerURLNameKey, (id)kCTFontLicenseNameKey, (id)kCTFontLicenseURLNameKey,
                      (id)kCTFontSampleTextNameKey, (id)kCTFontPostScriptCIDNameKey];
    for (id key in keys) {
        CFStringRef language = NULL;
        NSString *localized = CFBridgingRelease(CTFontCopyLocalizedName(font, (__bridge CFStringRef)key, &language));
        printf("%s: %s, localized %s in %s\n", [key UTF8String], show(CFBridgingRelease(CTFontCopyName(font, (__bridge CFStringRef)key))).UTF8String,
               show(localized).UTF8String, show((__bridge id)language).UTF8String);
    }
    printf("metrics: %s\n", [@[number(CTFontGetAscent(font)), number(CTFontGetDescent(font)), number(CTFontGetLeading(font)), number(CTFontGetXHeight(font)),
                               number(CTFontGetCapHeight(font)), number(CTFontGetSlantAngle(font)), number(CTFontGetUnderlinePosition(font)),
                               number(CTFontGetUnderlineThickness(font)), rect(tenthsOf(CTFontGetBoundingBox(font)))] componentsJoinedByString:@" "].UTF8String);
    printf("units %u, %ld glyphs, traits %x, encoding %x, UI type %d\n", CTFontGetUnitsPerEm(font), CTFontGetGlyphCount(font),
           CTFontGetSymbolicTraits(font), CTFontGetStringEncoding(font), (int)CTFontGetUIFontType(font));
    print(@"traits", CFBridgingRelease(CTFontCopyTraits(font)));
    print(@"variation", CFBridgingRelease(CTFontCopyVariation(font)));
    print(@"axes", CFBridgingRelease(CTFontCopyVariationAxes(font)));
    for (id feature in CFBridgingRelease(CTFontCopyFeatures(font)) ?: @[]) print(@"feature", feature);
    print(@"feature settings", CFBridgingRelease(CTFontCopyFeatureSettings(font)));
    print(@"characters", CFBridgingRelease(CTFontCopyCharacterSet(font)));
    CGAffineTransform m = CTFontGetMatrix(font);
    print(@"matrix", @[@(m.a), @(m.b), @(m.c), @(m.d), @(m.tx), @(m.ty)]);
}

static void showTables(CTFontRef font) {
    NSArray *tables = CFBridgingRelease(CTFontCopyAvailableTables(font, kCTFontTableOptionNoOptions));
    NSMutableArray *tags = [NSMutableArray array];
    for (CFIndex i = 0; i < CFArrayGetCount((__bridge CFArrayRef)tables); i++) {
        uint32_t tag = CFSwapInt32HostToBig((uint32_t)(uintptr_t)CFArrayGetValueAtIndex((__bridge CFArrayRef)tables, i));
        [tags addObject:[[NSString alloc] initWithBytes:&tag length:4 encoding:NSASCIIStringEncoding]];
    }
    print(@"tables", [tags sortedArrayUsingSelector:@selector(compare:)]);
    NSData *head = CFBridgingRelease(CTFontCopyTable(font, kCTFontTableHead, kCTFontTableOptionNoOptions));
    printf("head %lu bytes, kern %d, has cmap %d\n", head.length, CTFontCopyTable(font, kCTFontTableKern, kCTFontTableOptionNoOptions) != NULL,
           CTFontHasTable(font, kCTFontTableCmap));
}

static void showAttributes(CTFontRef font) {
    NSArray *keys = @[(id)kCTFontNameAttribute, (id)kCTFontDisplayNameAttribute, (id)kCTFontFamilyNameAttribute, (id)kCTFontStyleNameAttribute,
                      (id)kCTFontTraitsAttribute, (id)kCTFontVariationAttribute, (id)kCTFontVariationAxesAttribute, (id)kCTFontSizeAttribute,
                      (id)kCTFontMatrixAttribute, (id)kCTFontCascadeListAttribute, (id)kCTFontCharacterSetAttribute,
                      (id)kCTFontBaselineAdjustAttribute, (id)kCTFontMacintoshEncodingsAttribute, (id)kCTFontFeatureSettingsAttribute,
                      (id)kCTFontFixedAdvanceAttribute, (id)kCTFontOrientationAttribute, (id)kCTFontFormatAttribute,
                      (id)kCTFontRegistrationScopeAttribute, (id)kCTFontPriorityAttribute, (id)kCTFontEnabledAttribute, (id)kCTFontURLAttribute];
    CTFontDescriptorRef descriptor = CTFontCopyFontDescriptor(font);
    for (id key in keys) {
        printf("%s: %s; the descriptor's %s\n", [key UTF8String], show(CFBridgingRelease(CTFontCopyAttribute(font, (__bridge CFStringRef)key))).UTF8String,
               show(CFBridgingRelease(CTFontDescriptorCopyAttribute(descriptor, (__bridge CFStringRef)key))).UTF8String);
    }
    print(@"the descriptor's attributes", CFBridgingRelease(CTFontDescriptorCopyAttributes(descriptor)));
    CFRelease(descriptor);
}

static void showGlyphs(CTFontRef font) {
    const char *glyphNames[] = {"A", "a.alt", "f_i", "uni4E00", "none", ".notdef"};
    CGGlyph glyphs[12];
    for (int i = 0; i < 12; i++) glyphs[i] = i;
    for (int i = 0; i < 6; i++) printf("%s is glyph %d\n", glyphNames[i], CTFontGetGlyphWithName(font, (__bridge CFStringRef)@(glyphNames[i])));
    NSMutableArray *list = [NSMutableArray array];
    for (int i = 0; i < 14; i++) [list addObject:CFBridgingRelease(CTFontCopyNameForGlyph(font, i)) ?: @"none"];
    print(@"glyph names", list);
    const CTFontOrientation orientations[] = {kCTFontOrientationDefault, kCTFontOrientationHorizontal, kCTFontOrientationVertical};
    BOOL emptyVertical[12] = {NO};
    for (int o = 0; o < 3; o++) {
        CGSize advances[12];
        CGRect boxes[12], optical[12];
        double total = CTFontGetAdvancesForGlyphs(font, orientations[o], glyphs, advances, 12);
        CGRect all = CTFontGetBoundingRectsForGlyphs(font, orientations[o], glyphs, boxes, 12);
        CGRect allOptical = CTFontGetOpticalBoundsForGlyphs(font, glyphs, optical, 12, 0);
        printf("orientation %d: total %s, all %s, optical %s\n", orientations[o], tenths(total).UTF8String, rect(all).UTF8String, rect(allOptical).UTF8String);
        for (int i = 0; i < 12; i++) {
            CGRect box = boxes[i];
            if (orientations[o] == kCTFontOrientationVertical && box.size.width == 0 && box.size.height == 0) {
                // macOS 26 and 27 put an empty vertical box at different origins.
                emptyVertical[i] = YES;
                box.origin = CGPointZero;
            }
            printf("  %d: advance %s,%s box %s optical %s\n", i, tenths(advances[i].width).UTF8String, number(advances[i].height).UTF8String,
                   rect(box).UTF8String, rect(optical[i]).UTF8String);
        }
    }
    CGSize translations[12];
    CTFontGetVerticalTranslationsForGlyphs(font, glyphs, translations, 12);
    for (int i = 0; i < 12; i++) {
        NSString *origin = emptyVertical[i] ? @"empty" : [NSString stringWithFormat:@"%@,%@", number(translations[i].width), number(translations[i].height)];
        list[i] = origin;
    }
    print(@"vertical translations", [list subarrayWithRange:NSMakeRange(0, 12)]);
    for (int glyph = 6; glyph < 8; glyph++) {
        CGFloat carets[3] = {-1, -1, -1};
        CFIndex count = CTFontGetLigatureCaretPositions(font, glyph, carets, 3);
        printf("glyph %d: %ld carets, %s %s; counted %ld\n", glyph, count, number(carets[0]).UTF8String, number(carets[1]).UTF8String,
               CTFontGetLigatureCaretPositions(font, glyph, NULL, 0));
    }
    UniChar characters[] = {'A', 'f', 'z', 0x4E00};
    CGGlyph found[4];
    bool every = CTFontGetGlyphsForCharacters(font, characters, found, 4);
    printf("glyphs for characters: %d: %d %d %d %d\n", every, found[0], found[1], found[2], found[3]);
}

static void showCopies(CTFontRef font) {
    print(@"copied smaller", fontName(CTFontCreateCopyWithAttributes(font, 5, NULL, NULL)));
    CGAffineTransform slant = CGAffineTransformMake(1, 0, 0.25, 1, 0, 0);
    CTFontRef slanted = CTFontCreateCopyWithAttributes(font, 0, &slant, NULL);
    CGAffineTransform m = CTFontGetMatrix(slanted);
    CGGlyph glyph = 2;
    CGRect box;
    CTFontGetBoundingRectsForGlyphs(slanted, kCTFontOrientationDefault, &glyph, &box, 1);
    CGPathRef path = CTFontCreatePathForGlyph(slanted, glyph, NULL);
    printf("slanted: %s, matrix %s, ascent %s, box %s, outline %s, descriptor's matrix %s\n", fontName(slanted).UTF8String,
           show(@[@(m.a), @(m.b), @(m.c), @(m.d)]).UTF8String, number(CTFontGetAscent(slanted)).UTF8String, rect(box).UTF8String,
           rect(CGPathGetBoundingBox(path)).UTF8String, CTFontCopyAttribute(slanted, kCTFontMatrixAttribute) ? "there" : "none");
    const CTFontSymbolicTraits traits[] = {kCTFontTraitBold, kCTFontTraitItalic, kCTFontTraitCondensed, 0};
    for (int i = 0; i < 4; i++) {
        CTFontRef copy = CTFontCreateCopyWithSymbolicTraits(font, 0, NULL, traits[i], traits[i] ?: kCTFontTraitBold);
        printf("with traits %x: %s\n", traits[i], fontName(copy).UTF8String);
    }
    print(@"in another family", fontName(CTFontCreateCopyWithFamily(font, 0, NULL, CFSTR("Perry Pair"))));
    print(@"in no family", fontName(CTFontCreateCopyWithFamily(font, 0, NULL, CFSTR("No Such Family"))));
    print(@"for a string", fontName(CTFontCreateForString(font, CFSTR("Aa"), CFRangeMake(0, 2))));
    print(@"for a string in a language", fontName(CTFontCreateForStringWithLanguage(font, CFSTR("Aa"), CFRangeMake(0, 2), CFSTR("fr"))));
    print(@"by name and options", fontName(CTFontCreateWithNameAndOptions(CFSTR("PerryTypecase-Bold"), 9, NULL, kCTFontOptionsDefault)));
    CGFontRef graphics = CTFontCopyGraphicsFont(font, NULL);
    print(@"graphics font", CFBridgingRelease(CGFontCopyPostScriptName(graphics)));
    print(@"from a graphics font", fontName(CTFontCreateWithGraphicsFont(graphics, 8, NULL, NULL)));
    CTFontDescriptorRef sized = CTFontDescriptorCreateWithAttributes((__bridge CFDictionaryRef)@{(id)kCTFontSizeAttribute: @7});
    print(@"from a graphics font and a descriptor", fontName(CTFontCreateWithGraphicsFont(graphics, 0, NULL, sized)));
}

static void showVariations(CTFontDescriptorRef descriptor) {
    NSNumber *weight = @(0x77676874);
    const CGFloat weights[] = {650, 900, 2000, 400};
    CGGlyph glyph = 2;
    for (int i = 0; i < 4; i++) {
        CTFontDescriptorRef heavy = CTFontDescriptorCreateCopyWithVariation(descriptor, (__bridge CFNumberRef)weight, weights[i]);
        CTFontRef font = CTFontCreateWithFontDescriptor(heavy, 10, NULL);
        CGPathRef path = CTFontCreatePathForGlyph(font, glyph, NULL);
        CTFontRef again = CTFontCreateCopyWithAttributes(font, 20, NULL, NULL);
        printf("weight %s: %s, advance %s, outline %s, variation %s, its copy's %s, traits %s\n", number(weights[i]).UTF8String, fontName(font).UTF8String,
               number(CTFontGetAdvancesForGlyphs(font, kCTFontOrientationDefault, &glyph, NULL, 1)).UTF8String,
               rect(CGPathGetBoundingBox(path)).UTF8String, show(CFBridgingRelease(CTFontCopyVariation(font))).UTF8String,
               show(CFBridgingRelease(CTFontCopyVariation(again))).UTF8String, show(CFBridgingRelease(CTFontCopyTraits(font))).UTF8String);
        NSAttributedString *text = [[NSAttributedString alloc] initWithString:@"AB" attributes:@{(id)kCTFontAttributeName: (__bridge id)font}];
        CTLineRef line = CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)text);
        print(@"  its line's width", @(CTLineGetTypographicBounds(line, NULL, NULL, NULL)));
    }
}

// The glyphs "afi" makes.
static NSString *shaped(CTFontRef font) {
    NSAttributedString *text = [[NSAttributedString alloc] initWithString:@"afi" attributes:@{(id)kCTFontAttributeName: (__bridge id)font}];
    CTLineRef line = CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)text);
    NSMutableArray *glyphs = [NSMutableArray array];
    for (id run in (__bridge NSArray *)CTLineGetGlyphRuns(line)) {
        CGGlyph buffer[8];
        CFIndex count = CTRunGetGlyphCount((__bridge CTRunRef)run);
        CTRunGetGlyphs((__bridge CTRunRef)run, CFRangeMake(0, count), buffer);
        for (CFIndex i = 0; i < count; i++) [glyphs addObject:@(buffer[i])];
    }
    return show(glyphs);
}

static void showFeatures(CTFontDescriptorRef descriptor) {
    const int settings[][2] = {{1, 3}, {1, 2}, {35, 2}, {37, 1}, {37, 0}, {37, 9}, {99, 1}};
    for (int i = 0; i < 7; i++) {
        CTFontDescriptorRef with = CTFontDescriptorCreateCopyWithFeature(descriptor, (__bridge CFNumberRef)@(settings[i][0]), (__bridge CFNumberRef)@(settings[i][1]));
        CTFontRef font = CTFontCreateWithFontDescriptor(with, 10, NULL);
        printf("feature %d, %d: glyphs %s, font's %s, descriptor's %s\n", settings[i][0], settings[i][1], shaped(font).UTF8String,
               show(CFBridgingRelease(CTFontCopyFeatureSettings(font))).UTF8String,
               show(CFBridgingRelease(CTFontDescriptorCopyAttribute(with, kCTFontFeatureSettingsAttribute))).UTF8String);
    }
    NSArray *tagged = @[@[@{(id)kCTFontOpenTypeFeatureTag: @"ss01", (id)kCTFontOpenTypeFeatureValue: @1}],
                        @[@{(id)kCTFontOpenTypeFeatureTag: @"liga", (id)kCTFontOpenTypeFeatureValue: @0}], @[@"smcp", @"-liga"],
                        @[@{(id)kCTFontFeatureTypeIdentifierKey: @35, (id)kCTFontFeatureSelectorIdentifierKey: @2},
                          @{(id)kCTFontFeatureTypeIdentifierKey: @1, (id)kCTFontFeatureSelectorIdentifierKey: @3}]];
    for (NSArray *list in tagged) {
        CTFontDescriptorRef with = CTFontDescriptorCreateCopyWithAttributes(descriptor, (__bridge CFDictionaryRef)@{(id)kCTFontFeatureSettingsAttribute: list});
        CTFontRef font = CTFontCreateWithFontDescriptor(with, 10, NULL);
        printf("features %s: glyphs %s, font's %s\n", show(list).UTF8String, shaped(font).UTF8String, show(CFBridgingRelease(CTFontCopyFeatureSettings(font))).UTF8String);
    }
}

static void showMatching(CTFontDescriptorRef descriptor) {
    print(@"descriptor in another family", (__bridge id)CTFontDescriptorCreateCopyWithFamily(descriptor, CFSTR("Perry Pair")));
    print(@"descriptor in no family", (__bridge id)CTFontDescriptorCreateCopyWithFamily(descriptor, CFSTR("No Such Family")));
    print(@"bold descriptor", (__bridge id)CTFontDescriptorCreateCopyWithSymbolicTraits(descriptor, kCTFontTraitBold, kCTFontTraitBold));
    print(@"italic descriptor", (__bridge id)CTFontDescriptorCreateCopyWithSymbolicTraits(descriptor, kCTFontTraitItalic, kCTFontTraitItalic));
    NSArray *wanted = @[@{(id)kCTFontNameAttribute: @"PerryTypecase-Bold"}, @{(id)kCTFontFamilyNameAttribute: @"Perry Typecase"},
                        @{(id)kCTFontFamilyNameAttribute: @"Perry Pair", (id)kCTFontStyleNameAttribute: @"Italic"},
                        @{(id)kCTFontFamilyNameAttribute: @"Perry Pair", (id)kCTFontTraitsAttribute: @{(id)kCTFontSymbolicTrait: @(kCTFontTraitCondensed)}},
                        @{(id)kCTFontFamilyNameAttribute: @"No Such Family"}];
    for (NSDictionary *attributes in wanted) {
        CTFontDescriptorRef want = CTFontDescriptorCreateWithAttributes((__bridge CFDictionaryRef)attributes);
        NSSet *mandatory = [NSSet setWithArray:attributes.allKeys];
        CTFontDescriptorRef match = CTFontDescriptorCreateMatchingFontDescriptor(want, (__bridge CFSetRef)mandatory);
        NSArray *matches = names(CTFontDescriptorCreateMatchingFontDescriptors(want, (__bridge CFSetRef)mandatory));
        printf("matching %s: %s, all %s\n", show(attributes).UTF8String, show((__bridge id)match).UTF8String, show(matches).UTF8String);
    }
    CFStringRef language = NULL;
    NSString *style = CFBridgingRelease(CTFontDescriptorCopyLocalizedAttribute(descriptor, kCTFontStyleNameAttribute, &language));
    printf("localized style: %s in %s\n", show(style).UTF8String, show((__bridge id)language).UTF8String);
    CTFontDescriptorRef want = CTFontDescriptorCreateWithAttributes((__bridge CFDictionaryRef)wanted[0]);
    __block NSMutableArray *states = [NSMutableArray array];
    dispatch_semaphore_t finished = dispatch_semaphore_create(0);
    bool began = CTFontDescriptorMatchFontDescriptorsWithProgressHandler((__bridge CFArrayRef)@[(__bridge id)want], NULL,
        ^bool(CTFontDescriptorMatchingState state, CFDictionaryRef parameters) {
            [states addObject:@(state)];
            if (state == kCTFontDescriptorMatchingDidFinish) dispatch_semaphore_signal(finished);
            return true;
        });
    dispatch_semaphore_wait(finished, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC));
    printf("matching with progress: %d, states %s\n", began, show(states).UTF8String);
}

static CFComparisonResult backwards(CTFontDescriptorRef a, CTFontDescriptorRef b, void *context) {
    ++*(int *)context;
    NSString *first = CFBridgingRelease(CTFontDescriptorCopyAttribute(a, kCTFontNameAttribute));
    NSString *second = CFBridgingRelease(CTFontDescriptorCopyAttribute(b, kCTFontNameAttribute));
    return (CFComparisonResult)[second compare:first];
}

static NSArray *inOrder(CFArrayRef descriptors) {
    NSMutableArray *list = [NSMutableArray array];
    for (id descriptor in CFBridgingRelease(descriptors))
        [list addObject:CFBridgingRelease(CTFontDescriptorCopyAttribute((__bridge CTFontDescriptorRef)descriptor, kCTFontNameAttribute))];
    return list;
}

static void showCollections(void) {
    CTFontDescriptorRef family = CTFontDescriptorCreateWithAttributes((__bridge CFDictionaryRef)@{(id)kCTFontFamilyNameAttribute: @"Perry Typecase"});
    CTFontDescriptorRef pair = CTFontDescriptorCreateWithAttributes((__bridge CFDictionaryRef)@{(id)kCTFontFamilyNameAttribute: @"Perry Pair"});
    CTFontDescriptorRef bold = CTFontDescriptorCreateWithNameAndSize(CFSTR("PerryTypecase-Bold"), 0);
    CTFontCollectionRef collection = CTFontCollectionCreateWithFontDescriptors((__bridge CFArrayRef)@[(__bridge id)family], NULL);
    print(@"collection", names(CTFontCollectionCreateMatchingFontDescriptors(collection)));
    int calls = 0;
    NSArray *sorted = inOrder(CTFontCollectionCreateMatchingFontDescriptorsSortedWithCallback(collection, backwards, &calls));
    printf("sorted backwards: %s, compared %d\n", show(sorted).UTF8String, calls > 0);
    CTFontCollectionRef both = CTFontCollectionCreateCopyWithFontDescriptors(collection, (__bridge CFArrayRef)@[(__bridge id)pair], NULL);
    print(@"with another family", names(CTFontCollectionCreateMatchingFontDescriptors(both)));
#if !TARGET_OS_IPHONE
    print(@"macOS, of one family", names(CTFontCollectionCreateMatchingFontDescriptorsForFamily(both, CFSTR("Perry Pair"), NULL)));
    print(@"macOS, of no family", names(CTFontCollectionCreateMatchingFontDescriptorsForFamily(both, CFSTR("No Such Family"), NULL)));
#endif
    CTFontCollectionRef twice = CTFontCollectionCreateWithFontDescriptors((__bridge CFArrayRef)@[(__bridge id)bold, (__bridge id)bold], NULL);
    print(@"one twice", names(CTFontCollectionCreateMatchingFontDescriptors(twice)));
    CTFontCollectionRef once = CTFontCollectionCreateWithFontDescriptors((__bridge CFArrayRef)@[(__bridge id)bold, (__bridge id)bold],
                                                                         (__bridge CFDictionaryRef)@{(id)kCTFontCollectionRemoveDuplicatesOption: @YES});
    print(@"one twice, duplicates removed", names(CTFontCollectionCreateMatchingFontDescriptors(once)));
    print(@"with options", names(CTFontCollectionCreateMatchingFontDescriptorsWithOptions(
        twice, (__bridge CFDictionaryRef)@{(id)kCTFontCollectionRemoveDuplicatesOption: @YES})));
#if !TARGET_OS_IPHONE
    CTMutableFontCollectionRef mutable = CTFontCollectionCreateMutableCopy(both);
    print(@"macOS, queries", CFBridgingRelease(CTFontCollectionCopyQueryDescriptors(mutable)) ? @"there" : nil);
    print(@"macOS, exclusions", names(CTFontCollectionCopyExclusionDescriptors(mutable)));
    CTFontCollectionSetExclusionDescriptors(mutable, (__bridge CFArrayRef)@[(__bridge id)bold]);
    print(@"macOS, exclusions set", names(CTFontCollectionCopyExclusionDescriptors(mutable)));
    print(@"macOS, with one left out", names(CTFontCollectionCreateMatchingFontDescriptors(mutable)));
    CTFontCollectionSetQueryDescriptors(mutable, (__bridge CFArrayRef)@[(__bridge id)family]);
    print(@"macOS, with one family asked for", names(CTFontCollectionCreateMatchingFontDescriptors(mutable)));
    print(@"macOS, the copied one", names(CTFontCollectionCreateMatchingFontDescriptors(both)));
#endif
    print(@"its families", [CFBridgingRelease(CTFontCollectionCopyFontAttribute(both, kCTFontFamilyNameAttribute, kCTFontCollectionCopyDefaultOptions))
        sortedArrayUsingSelector:@selector(compare:)]);
    print(@"its families, once", CFBridgingRelease(CTFontCollectionCopyFontAttribute(
        both, kCTFontFamilyNameAttribute, kCTFontCollectionCopyUnique | kCTFontCollectionCopyStandardSort)));
    NSSet *keys = [NSSet setWithObjects:(id)kCTFontNameAttribute, (id)kCTFontStyleNameAttribute, nil];
    NSArray *attributes = CFBridgingRelease(CTFontCollectionCopyFontAttributes(both, (__bridge CFSetRef)keys, kCTFontCollectionCopyStandardSort));
    print(@"its names and styles", [attributes sortedArrayUsingComparator:^(id a, id b) { return [show(a) compare:show(b)]; }]);
    CTFontCollectionRef available = CTFontCollectionCreateFromAvailableFonts(NULL);
    print(@"available", [[names(CTFontCollectionCreateMatchingFontDescriptors(available)) filteredArrayUsingPredicate:
        [NSPredicate predicateWithFormat:@"SELF BEGINSWITH 'Perry'"]] description].length > 4 ? @"has these" : @"has none of these");
    printf("collection's type: %d\n", CFGetTypeID(available) == CTFontCollectionGetTypeID());
}

static void showScope(NSURL *url) {
#if !TARGET_OS_IPHONE
    printf("macOS, scope: %d\n", CTFontManagerGetScopeForURL((__bridge CFURLRef)url));
#endif
}

static NSArray *ours(CFArrayRef list) {
    NSPredicate *perry = [NSPredicate predicateWithFormat:@"SELF BEGINSWITH 'Perry'"];
    return [[CFBridgingRelease(list) filteredArrayUsingPredicate:perry] sortedArrayUsingSelector:@selector(compare:)];
}

static void showAvailable(NSString *title) {
    printf("%s: names %s, families %s\n", title.UTF8String, show(ours(CTFontManagerCopyAvailablePostScriptNames())).UTF8String,
           show(ours(CTFontManagerCopyAvailableFontFamilyNames())).UTF8String);
#if !TARGET_OS_IPHONE
    NSMutableArray *urls = [NSMutableArray array];
    for (NSURL *url in CFBridgingRelease(CTFontManagerCopyAvailableFontURLs()))
        if ([url.lastPathComponent hasPrefix:@"Typecase"]) [urls addObject:url.lastPathComponent];
    print(@"macOS, its files", [[NSSet setWithArray:urls].allObjects sortedArrayUsingSelector:@selector(compare:)]);
#endif
}

// What a registration's handler hears.
static void registerURLs(NSString *title, NSArray *urls, bool add, CTFontManagerScope scope) {
    dispatch_semaphore_t finished = dispatch_semaphore_create(0);
    NSMutableArray *heard = [NSMutableArray array];
    bool (^handler)(CFArrayRef, bool) = ^bool(CFArrayRef errors, bool done) {
        for (id e in (__bridge NSArray *)errors) [heard addObject:error((__bridge_retained CFErrorRef)e)];
        if (done) dispatch_semaphore_signal(finished);
        return true;
    };
    if (add) CTFontManagerRegisterFontURLs((__bridge CFArrayRef)urls, scope, true, handler);
    else CTFontManagerUnregisterFontURLs((__bridge CFArrayRef)urls, scope, handler);
    long timedOut = dispatch_semaphore_wait(finished, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC));
    printf("%s: %s%s\n", title.UTF8String, show([heard sortedArrayUsingSelector:@selector(compare:)]).UTF8String, timedOut ? ", never done" : "");
}

static void showManager(void) {
    NSURL *one = file(@"TypecaseOne.ttf"), *bold = file(@"TypecaseBold.ttf"), *two = file(@"TypecaseTwo.ttc"), *info = file(@"Notes.txt");
    NSURL *missing = [one.URLByDeletingLastPathComponent URLByAppendingPathComponent:@"Missing.ttf"];
    showAvailable(@"before");
#if !TARGET_OS_IPHONE
    printf("macOS, supported: %d %d %d\n", CTFontManagerIsSupportedFont((__bridge CFURLRef)one), CTFontManagerIsSupportedFont((__bridge CFURLRef)info),
           CTFontManagerIsSupportedFont((__bridge CFURLRef)missing));
#endif
    print(@"descriptors of a file", names(CTFontManagerCreateFontDescriptorsFromURL((__bridge CFURLRef)one)));
    print(@"descriptors of two faces", names(CTFontManagerCreateFontDescriptorsFromURL((__bridge CFURLRef)two)));
    print(@"descriptors of text", names(CTFontManagerCreateFontDescriptorsFromURL((__bridge CFURLRef)info)));
    NSData *data = [NSData dataWithContentsOfURL:two];
    print(@"descriptor of data", (__bridge id)CTFontManagerCreateFontDescriptorFromData((__bridge CFDataRef)data));
    print(@"descriptors of data", names(CTFontManagerCreateFontDescriptorsFromData((__bridge CFDataRef)data)));
    print(@"descriptors of no font", names(CTFontManagerCreateFontDescriptorsFromData((__bridge CFDataRef)[NSData dataWithBytes:"text" length:4])));
    showScope(one);
    showAvailable(@"after descriptors");

    CFErrorRef e = NULL;
    bool done = CTFontManagerRegisterFontsForURL((__bridge CFURLRef)one, kCTFontManagerScopeProcess, &e);
    printf("registered: %d, %s\n", done, error(e).UTF8String);
    showScope(one);
    e = NULL;
    done = CTFontManagerRegisterFontsForURL((__bridge CFURLRef)one, kCTFontManagerScopeProcess, &e);
    printf("registered again: %d, %s\n", done, error(e).UTF8String);
    e = NULL;
    done = CTFontManagerRegisterFontsForURL((__bridge CFURLRef)missing, kCTFontManagerScopeProcess, &e);
    printf("registered a missing one: %d, %s\n", done, error(e).UTF8String);
    e = NULL;
    done = CTFontManagerRegisterFontsForURL((__bridge CFURLRef)info, kCTFontManagerScopeProcess, &e);
    printf("registered text: %d, %s\n", done, error(e).UTF8String);
    e = NULL;
    done = CTFontManagerUnregisterFontsForURL((__bridge CFURLRef)bold, kCTFontManagerScopeProcess, &e);
    printf("unregistered one that wasn't: %d, %s\n", done, error(e).UTF8String);
    showAvailable(@"with one");
    registerURLs(@"registered several", @[one, bold, two, missing], true, kCTFontManagerScopeProcess);
    showAvailable(@"with all");
    print(@"by name", fontName(CTFontCreateWithName(CFSTR("PerryTypecase-Bold"), 10, NULL)));
    print(@"by full name", fontName(CTFontCreateWithName(CFSTR("Perry Typecase Bold"), 10, NULL)));
    print(@"by family and style", fontName(CTFontCreateWithName(CFSTR("Perry Typecase Regular"), 10, NULL)));
    print(@"by family name", fontName(CTFontCreateWithName(CFSTR("Perry Typecase"), 10, NULL)));
}

static void showUnregistering(void) {
    NSURL *one = file(@"TypecaseOne.ttf"), *bold = file(@"TypecaseBold.ttf"), *two = file(@"TypecaseTwo.ttc");
    registerURLs(@"unregistered two", @[bold, two], false, kCTFontManagerScopeProcess);
    showAvailable(@"with one left");
    registerURLs(@"unregistered them again", @[bold, two], false, kCTFontManagerScopeProcess);
    CFErrorRef e = NULL;
    bool done = CTFontManagerUnregisterFontsForURL((__bridge CFURLRef)one, kCTFontManagerScopeProcess, &e);
    printf("unregistered: %d, %s\n", done, error(e).UTF8String);
    showAvailable(@"after");

    CGDataProviderRef provider = CGDataProviderCreateWithURL((__bridge CFURLRef)bold);
    CGFontRef graphics = CGFontCreateWithDataProvider(provider);
    e = NULL;
    done = CTFontManagerRegisterGraphicsFont(graphics, &e);
    printf("registered a graphics font: %d, %s\n", done, error(e).UTF8String);
    e = NULL;
    done = CTFontManagerRegisterGraphicsFont(graphics, &e);
    printf("registered it again: %d, %s\n", done, error(e).UTF8String);
    print(@"with it", fontName(CTFontCreateWithName(CFSTR("PerryTypecase-Bold"), 10, NULL)));
    e = NULL;
    done = CTFontManagerUnregisterGraphicsFont(graphics, &e);
    printf("unregistered it: %d, %s\n", done, error(e).UTF8String);
    e = NULL;
    done = CTFontManagerUnregisterGraphicsFont(graphics, &e);
    printf("unregistered it again: %d, %s\n", done, error(e).UTF8String);
    showAvailable(@"at the end");
#if !TARGET_OS_IPHONE
    const char *compared[][2] = {{"Arial", "Helvetica"}, {"Helvetica", "arial"}, {"arial", "Arial"}, {"Arial", "Arial"}, {"Font 10", "Font 9"}};
    for (int i = 0; i < 5; i++)
        printf("macOS, %s and %s: %ld\n", compared[i][0], compared[i][1],
               CTFontManagerCompareFontFamilyNames((__bridge void *)@(compared[i][0]), (__bridge void *)@(compared[i][1]), NULL));
#endif
}

int main(void) {
    @autoreleasepool {
        showManager();
        CTFontRef font = CTFontCreateWithName(CFSTR("PerryTypecase-Regular"), 10, NULL);
        showFont(@"regular", font);
        showTables(font);
        showAttributes(font);
        showGlyphs(font);
        showCopies(font);
        CTFontDescriptorRef descriptor = CTFontCopyFontDescriptor(font);
        showVariations(descriptor);
        showFeatures(descriptor);
        showMatching(descriptor);
        showFont(@"bold", CTFontCreateWithName(CFSTR("PerryTypecase-Bold"), 10, NULL));
        showFont(@"italic", CTFontCreateWithName(CFSTR("PerryPair-Italic"), 10, NULL));
        showFont(@"condensed", CTFontCreateWithName(CFSTR("PerryPair-Condensed"), 10, NULL));
        showCollections();
        showUnregistering();
    }
    return 0;
}
