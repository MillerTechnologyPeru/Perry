// TextKit objects retain their identity while the view and storage edit the text.
#import <UIKit/UIKit.h>

int main(void) {
    UITextView *view = [UITextView new];
    [view setText:@"ABC"];
    NSLayoutManager *manager = [view layoutManager];
    NSTextStorage *storage = [view textStorage];
    if (!manager || !storage || [manager textStorage] != storage) return 1;
    if ([[manager textContainers] firstObject] != [view textContainer]) return 2;
    if ([manager numberOfGlyphs] != 3 || ![[storage string] isEqualToString:@"ABC"]) return 3;
    [view setText:@"Hello"];
    if ([view layoutManager] != manager || [view textStorage] != storage) return 4;
    if ([manager numberOfGlyphs] != 5 || ![[storage string] isEqualToString:@"Hello"]) return 5;
    [storage replaceCharactersInRange:NSMakeRange(1, 4) withString:@"i"];
    if (![[view text] isEqualToString:@"Hi"] || [manager numberOfGlyphs] != 2) return 6;
    if ([manager locationForGlyphAtIndex:1].x <= [manager locationForGlyphAtIndex:0].x) return 7;
    return 0;
}
