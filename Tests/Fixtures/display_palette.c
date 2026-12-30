// Exercise the legacy ApplicationServices and Carbon ABI from an Intel Mac client.
typedef struct { float r, g, b; } Color;
extern void *CGPaletteCreateDefaultColorPalette(void);
extern unsigned CGPaletteGetNumberOfSamples(void *);
extern Color CGPaletteGetColorAtIndex(void *, unsigned);
extern void CGPaletteSetColorAtIndex(void *, Color, unsigned);
extern void CGPaletteRelease(void *);
extern unsigned CGDisplayCanSetPalette(unsigned);
extern unsigned CGMainDisplayID(void);
extern long GetScriptManagerVariable(short);
extern unsigned KeyTranslate(const void *, unsigned short, unsigned *);

int main(void) {
    void *a = CGPaletteCreateDefaultColorPalette();
    void *b = CGPaletteCreateDefaultColorPalette();
    if (!a || !b || a == b || CGPaletteGetNumberOfSamples(a) != 256) return 1;
    Color black = CGPaletteGetColorAtIndex(a, 255);
    if (black.r || black.g || black.b) return 2;
    CGPaletteSetColorAtIndex(a, (Color){.25f, .5f, .75f}, 0);
    CGPaletteSetColorAtIndex(a, black, 256);
    Color c = CGPaletteGetColorAtIndex(a, 0);
    if (c.r != .25f || c.g != .5f || c.b != .75f) return 3;
    Color white = CGPaletteGetColorAtIndex(b, 0);
    if (white.r != 1 || white.g != 1 || white.b != 1) return 4;
    CGPaletteRelease(a);
    CGPaletteRelease(b);
    CGPaletteRelease(0);
    if (CGDisplayCanSetPalette(CGMainDisplayID())) return 5;

    const void *table = (const void *)GetScriptManagerVariable(38);
    unsigned state = 0;
    if (!table || KeyTranslate(table, 0, &state) != 'a' || state) return 6;
    if (KeyTranslate(table, 0x200, &state) != 'A' || state) return 7;
    return 0;
}
