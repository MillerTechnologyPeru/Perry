// Intel macOS, link AppKit. iTerm aligns a range on the view itself.
#import <AppKit/AppKit.h>

static NSParagraphStyle *style(NSTextStorage *storage, unsigned long index) {
    return [storage attribute:NSParagraphStyleAttributeName atIndex:index effectiveRange:0];
}

int main(void) {
    [NSApplication sharedApplication];
    NSTextView *view = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 320, 140)];
    [view setString:@"A\n😀\nC\nD"];
    NSTextStorage *storage = [view textStorage];
    NSMutableParagraphStyle *original = [NSMutableParagraphStyle new];
    [original setLineSpacing:7];
    [storage addAttribute:NSParagraphStyleAttributeName value:original range:NSMakeRange(0, 5)];

    // The two middle paragraphs span five UTF-16 units and two style runs.
    [view setAlignment:NSTextAlignmentRight range:NSMakeRange(2, 5)];
    if ([style(storage, 2) alignment] != NSTextAlignmentRight) return 1;
    if ([style(storage, 5) alignment] != NSTextAlignmentRight) return 2;
    if ([style(storage, 2) lineSpacing] != 7 || [style(storage, 5) lineSpacing] != 0) return 3;
    if ([style(storage, 0) alignment] == NSTextAlignmentRight || [original alignment] == NSTextAlignmentRight) return 4;
    if ([style(storage, 7) alignment] == NSTextAlignmentRight) return 5;

    [view setAlignment:NSTextAlignmentCenter range:NSMakeRange(5, 2)];
    if ([style(storage, 5) alignment] != NSTextAlignmentCenter) return 6;
    if ([style(storage, 2) alignment] != NSTextAlignmentRight) return 7;
    return 0;
}
