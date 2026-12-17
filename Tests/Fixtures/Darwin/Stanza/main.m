// What ends a line of text in AppKit and UIKit: how many lines strings with
// each ending take, in one style and in two, and in AppKit the characters of
// a text view's lines. The program is built for both kinds of app.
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

static NSDictionary *style(Color *color) { return @{NSFontAttributeName: [Font fontWithName:@"Helvetica" size:20], NSForegroundColorAttributeName: color}; }

static int lines(NSAttributedString *text) {
    NSAttributedString *one = [[NSAttributedString alloc] initWithString:@"ab" attributes:style(Color.redColor)];
    CGSize size = CGSizeMake(1000, 1000);
    return (int)lround([text boundingRectWithSize:size options:NSStringDrawingUsesLineFragmentOrigin context:nil].size.height
                       / [one boundingRectWithSize:size options:NSStringDrawingUsesLineFragmentOrigin context:nil].size.height);
}

// A text's lines, with its characters from `second` on in another color.
static void show(const char *title, NSString *string, NSUInteger second) {
    NSMutableAttributedString *text = [[NSMutableAttributedString alloc] initWithString:string attributes:style(Color.redColor)];
    printf("%s: %d lines", title, lines(text));
    [text setAttributes:style(Color.blueColor) range:NSMakeRange(second, string.length - second)];
    printf(", %d in two colors\n", lines(text));
}

#if TARGET_OS_OSX
static void showView(const char *title, NSString *string) {
    NSTextView *view = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 500, 500)];
    [view.textStorage setAttributedString:[[NSAttributedString alloc] initWithString:string attributes:style(Color.redColor)]];
    NSLayoutManager *manager = view.layoutManager;
    [manager ensureLayoutForTextContainer:view.textContainer];
    printf("%s in a text view:", title);
    CGFloat last = -1;
    for (NSUInteger index = 0; index < string.length;) {
        NSRange range = {0, 0};
        NSRect rect = [manager lineFragmentRectForGlyphAtIndex:index effectiveRange:&range];
        printf(" %d+%d", (int)range.location, (int)range.length);
        if (rect.origin.y <= last) printf(" (not below)");
        last = rect.origin.y;
        index = MAX(NSMaxRange(range), index + 1);
    }
    printf("\n");
}
#endif

int main(void) { @autoreleasepool {
    struct { const char *title; unichar units[2]; int count; } endings[] = {
        {"line feed", {0x0A}, 1}, {"return", {0x0D}, 1}, {"return and line feed", {0x0D, 0x0A}, 2}, {"line feed and return", {0x0A, 0x0D}, 2},
        {"two returns", {0x0D, 0x0D}, 2}, {"form feed", {0x0C}, 1}, {"next line", {0x85}, 1}, {"line separator", {0x2028}, 1},
        {"paragraph separator", {0x2029}, 1},
    };
    for (int i = 0; i < sizeof endings / sizeof *endings; i++) {
        NSString *ending = [NSString stringWithCharacters:endings[i].units length:endings[i].count];
        NSString *text = [NSString stringWithFormat:@"ab%@cd", ending];
        // The color changes after the ending's first character.
        show(endings[i].title, text, 3);
#if TARGET_OS_OSX
        showView(endings[i].title, text);
        showView([[NSString stringWithFormat:@"last %s", endings[i].title] UTF8String], [@"ab" stringByAppendingString:ending]);
#endif
    }
    return 0;
} }
