// Intel macOS. Link CoreText and CoreGraphics. Requires fonts-noto-cjk
// and fonts-noto-color-emoji in the host FontConfig configuration.
#import <CoreText/CoreText.h>

static int checkFace(CFStringRef name) {
    CGFontRef font = CGFontCreateWithFontName(name);
    if (!font) return 1;
    CTFontRef text = CTFontCreateWithGraphicsFont(font, 14, NULL, NULL);
    if (!text) return 2;
    const UniChar tokyo[] = { 0x6771, 0x4EAC };
    CGGlyph glyphs[2] = {0};
    if (!CTFontGetGlyphsForCharacters(text, tokyo, glyphs, 2)) return 3;
    if (!glyphs[0] || !glyphs[1] || glyphs[0] == glyphs[1]) return 4;
    int widths[2] = {0};
    CGRect boxes[2] = {0};
    if (!CGFontGetGlyphAdvances(font, glyphs, 2, widths)) return 5;
    if (!CGFontGetGlyphBBoxes(font, glyphs, 2, boxes)) return 6;
    for (int i = 0; i < 2; i++) {
        if (widths[i] <= 0 || widths[i] != CGFontGetUnitsPerEm(font)) return 7;
        if (boxes[i].size.width <= 0 || boxes[i].size.height <= 0) return 8;
    }
    return 0;
}

int main(void) {
    int result = checkFace(CFSTR("NotoSansCJKjp-Regular"));
    if (result) return result;
    result = checkFace(CFSTR("NotoSansCJKkr-Regular"));
    return result ? 10 + result : 0;
}
