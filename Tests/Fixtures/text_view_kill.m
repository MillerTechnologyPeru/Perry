// Intel macOS, link AppKit.
#import <AppKit/AppKit.h>

int main(void) {
    [NSApplication sharedApplication];
    NSTextView *view = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 60, 120)];
    [view insertText:@"a👩‍💻 long paragraph\r\nb\u2029c"];
    [view setSelectedRange:NSMakeRange(1, 0)];
    [view deleteToEndOfParagraph:nil];
    if (![[view string] isEqualToString:@"a\r\nb\u2029c"]) return 1;
    [view deleteToEndOfParagraph:nil];
    if (![[view string] isEqualToString:@"ab\u2029c"]) return 2;
    [view yank:nil];
    if (![[view string] isEqualToString:@"a👩‍💻 long paragraph\r\nb\u2029c"]) return 3;

    // Moving the caret starts a new sequence. The ring is shared across views.
    [view setSelectedRange:NSMakeRange(1, 5)];
    [view deleteToEndOfParagraph:nil];
    [view moveRight:nil];
    [view deleteToEndOfParagraph:nil];
    NSTextView *other = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 100, 80)];
    [other yank:nil];
    if (![[other string] isEqualToString:@"long paragraph"]) return 4;
    [other deleteToEndOfParagraph:nil];
    [other setSelectedRange:NSMakeRange(0, 4)];
    [other yank:nil];
    if (![[other string] isEqualToString:@"long paragraph paragraph"]) return 5;

    [view setEditable:NO];
    [view setSelectedRange:NSMakeRange(0, 1)];
    [view deleteToEndOfParagraph:nil];
    [view yank:nil];
    if (![[view string] isEqualToString:@"a \r\nb\u2029c"]) return 6;
    // The read-only view must not replace the shared entry.
    [other setSelectedRange:NSMakeRange(0, 24)];
    [other yank:nil];
    if (![[other string] isEqualToString:@"long paragraph"]) return 7;
    return 0;
}
