// Locations are relative to each line fragment, including container padding.
#import <UIKit/UIKit.h>

int main(void) {
    NSLayoutManager *layout = [NSLayoutManager new];
    NSTextContainer *container = [[NSTextContainer alloc] initWithSize:CGSizeMake(300, 300)];
    [container setLineFragmentPadding:7];
    [layout addTextContainer:container];
    NSTextStorage *storage = [[NSTextStorage alloc] initWithString:@"AB\r\nCD\nEF"];
    [storage addLayoutManager:layout];
    CGPoint first = [layout locationForGlyphAtIndex:0];
    CGPoint second = [layout locationForGlyphAtIndex:1];
    if (first.x != 7 || first.y <= 0 || second.x <= first.x || second.y != first.y) return 1;
    CGPoint next = [layout locationForGlyphAtIndex:4];
    if (next.x != first.x || next.y != first.y) return 2;
    if ([layout locationForGlyphAtIndex:7].x != 7) return 3;

    [storage removeLayoutManager:layout];
    NSTextStorage *words = [[NSTextStorage alloc] initWithString:@"abc abc"];
    [words addLayoutManager:layout];
    [container setSize:CGSizeMake(42, 300)];
    if ([layout locationForGlyphAtIndex:4].x != 7) return 4;
    [container setSize:CGSizeMake(300, 300)];
    if ([layout locationForGlyphAtIndex:4].x <= 7) return 5;
    return 0;
}
