// Intel macOS, link CoreFoundation, ApplicationServices and AppKit.
// Import CTLine through ApplicationServices to test the AppKit provider.
typedef void *Ref;
typedef struct { long location, length; } Range;
extern Ref CFStringCreateWithCString(Ref, const char *, unsigned);
extern Ref CFAttributedStringCreate(Ref, Ref, Ref);
extern void CFRelease(Ref);
extern Ref CTLineCreateWithAttributedString(Ref);
extern Range CTLineGetStringRange(Ref);
extern double CTLineGetTypographicBounds(Ref, double *, double *, double *);

int main(void) {
    const char *strings[] = { "code", "code\n", "code\r\n", "code\u2028", "code\u2029" };
    const long lengths[] = { 4, 5, 6, 5, 5 };
    double width = 0;
    for (int i = 0; i < 5; ++i) {
        Ref text = CFStringCreateWithCString(0, strings[i], 0x08000100);
        Ref attributed = CFAttributedStringCreate(0, text, 0);
        Ref line = CTLineCreateWithAttributedString(attributed);
        if (!line) return 1;
        Range range = CTLineGetStringRange(line);
        if (range.location || range.length != lengths[i]) return 2;
        double measured = CTLineGetTypographicBounds(line, 0, 0, 0);
        if (i == 0) width = measured;
        if (width <= 0 || width != measured) return 3;
        CFRelease(line);
        CFRelease(attributed);
        CFRelease(text);
    }
    return 0;
}
