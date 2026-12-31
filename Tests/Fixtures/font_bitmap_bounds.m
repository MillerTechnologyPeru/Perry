// Intel macOS. Link CoreText and CoreGraphics. Requires fonts-noto-color-emoji.
#import <CoreText/CoreText.h>

int main(void) {
    CGFontRef font = CGFontCreateWithFontName(CFSTR("NotoColorEmoji"));
    if (!font) return 1;
    CTFontRef text = CTFontCreateWithGraphicsFont(font, 16, NULL, NULL);
    if (!text) return 2;
    const UniChar penguin[] = {0xD83D, 0xDC27};
    CGGlyph glyphs[2] = {0};
    if (!CTFontGetGlyphsForCharacters(text, penguin, glyphs, 2) || !glyphs[0]) return 3;
    int advance = 0;
    if (!CGFontGetGlyphAdvances(font, glyphs, 1, &advance) || advance <= 0) return 4;
    CGRect box = {0};
    if (!CGFontGetGlyphBBoxes(font, glyphs, 1, &box)) return 5;
    if (box.size.width <= 0 || box.size.height <= 0) return 6;
    int em = CGFontGetUnitsPerEm(font);
    if (em <= 0 || box.size.height < em * 0.8 || box.size.height > em * 1.5) return 7;
    if (box.origin.y >= 0 || box.origin.y + box.size.height <= 0) return 8;
    if (box.size.width < advance * 0.9 || box.size.width > advance * 1.1) return 9;
    if (!(CTFontGetSymbolicTraits(text) & kCTFontTraitColorGlyphs)) return 10;

    // A nonempty rectangle alone does not mean Cairo drew the bitmap.
    unsigned char pixels[48 * 48 * 4] = {0};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixels, 48, 48, 8, 48 * 4, space, kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    if (!context) return 11;
    // Preserve a mark made before switching to the bitmap font.
    CGContextFillRect(context, (CGRect){{0, 0}, {2, 48}});
    CGPoint origin = {10, 20};
    CTFontDrawGlyphs(text, glyphs, &origin, 1, context);
    CGContextFlush(context);
    CGContextRelease(context);
    int painted = 0;
    for (int i = 0; i < 48 * 48; i++) {
        if (i % 48 == 0 && !pixels[4 * i + 3]) return 13;
        if (i % 48 > 3 && pixels[4 * i + 3]) painted++;
    }
    if (painted < 10) return 12;
    return 0;
}
