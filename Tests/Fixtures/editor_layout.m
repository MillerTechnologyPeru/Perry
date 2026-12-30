// Intel AppKit editing operations used when opening a text document.
// Use PERRY_NATIVE_FRAMEWORKS=0 to exercise Perry’s UTF-16 layout manager.
typedef unsigned long Index;
typedef struct { double width, height; } Size;
typedef struct { Index location, length; } Range;
@interface NSObject
+ (id)alloc;
- (id)init;
@end
@interface NSMutableAttributedString : NSObject
- (id)initWithString:(id)string;
- (void)addAttribute:(id)name value:(id)value range:(Range)range;
- (id)attribute:(id)name atIndex:(Index)index effectiveRange:(Range *)range;
- (void)setFont:(id)font;
@end
@interface NSTextStorage : NSMutableAttributedString
- (id)initWithAttributedString:(id)text;
- (void)addLayoutManager:(id)manager;
@end
@interface NSFont : NSObject
+ (id)systemFontOfSize:(double)size;
- (double)ascender;
- (Size)advancementForCGGlyph:(unsigned short)glyph;
@end
@interface NSLayoutManager : NSObject
- (id)attributedString;
- (void)addTemporaryAttribute:(id)name value:(id)value forCharacterRange:(Range)range;
- (id)temporaryAttribute:(id)name atCharacterIndex:(Index)index
    longestEffectiveRange:(Range *)range inRange:(Range)limit;
- (unsigned int)glyphAtIndex:(Index)index;
- (double)defaultBaselineOffsetForFont:(id)font;
@end

int main(void) {
    NSFont *font = [NSFont systemFontOfSize:14];
    NSMutableAttributedString *text = [[NSMutableAttributedString alloc] initWithString:@"A😀B"];
    [text addAttribute:@"Marker" value:font range:(Range){1, 2}];
    [text setFont:font];
    if (!font || [text attribute:@"NSFont" atIndex:3 effectiveRange:0] != font) return 1;
    if ([text attribute:@"Marker" atIndex:1 effectiveRange:0] != font) return 2;
    [text setFont:0];
    if ([text attribute:@"NSFont" atIndex:0 effectiveRange:0]) return 3;
    if ([text attribute:@"Marker" atIndex:2 effectiveRange:0] != font) return 4;

    NSTextStorage *storage = [[NSTextStorage alloc] initWithAttributedString:text];
    NSLayoutManager *layout = [[NSLayoutManager alloc] init];
    [storage addLayoutManager:layout];
    if ([layout glyphAtIndex:0] != 'A' || [layout glyphAtIndex:3] != 'B') return 5;
    if ([layout glyphAtIndex:1] != 0xd83d || [layout glyphAtIndex:2] != 0xde00) return 6;
    if ([layout defaultBaselineOffsetForFont:font] != [font ascender] || [font ascender] <= 0) return 7;
    if ([layout attributedString] != storage) return 8;
    Size advance = [font advancementForCGGlyph:36];
    if (advance.width <= 0 || advance.height != 0) return 9;

    Range run;
    if ([layout temporaryAttribute:@"Shade" atCharacterIndex:1 longestEffectiveRange:&run inRange:(Range){1, 2}]
        || run.location != 1 || run.length != 2) return 10;
    [layout addTemporaryAttribute:@"Shade" value:font forCharacterRange:(Range){0, 3}];
    [layout addTemporaryAttribute:@"Other" value:font forCharacterRange:(Range){1, 1}];
    if ([layout temporaryAttribute:@"Shade" atCharacterIndex:1 longestEffectiveRange:&run inRange:(Range){1, 3}] != font
        || run.location != 1 || run.length != 2) return 11;
    if ([layout temporaryAttribute:@"Shade" atCharacterIndex:3 longestEffectiveRange:&run inRange:(Range){0, 4}]
        || run.location != 3 || run.length != 1) return 12;
    if ([storage attribute:@"Shade" atIndex:1 effectiveRange:0]) return 13;
    return 0;
}
