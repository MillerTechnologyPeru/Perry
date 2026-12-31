// Intel macOS, link AppKit. Direct key events bypass application menu shortcuts.
#import <AppKit/AppKit.h>

static void key(NSTextView *view, NSString *text, unsigned short code, unsigned long flags) {
    [view keyDown:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
        modifierFlags:flags timestamp:0 windowNumber:0 context:nil
        characters:text charactersIgnoringModifiers:text isARepeat:NO keyCode:code]];
}

static void control(NSTextView *view, NSString *text, unsigned short code, BOOL shift) {
    key(view, text, code, NSEventModifierFlagControl | (shift ? NSEventModifierFlagShift : 0));
}

static BOOL selected(NSTextView *view, unsigned long start, unsigned long length) {
    NSRange range = [view selectedRange];
    return range.location == start && range.length == length;
}

int main(void) {
    [NSApplication sharedApplication];
    NSWindow *window = [NSWindow new];
    NSTextView *view = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 50, 120)];
    [[window contentView] addSubview:view];
    if (![window makeFirstResponder:view]) return 1;
    // The line separator stays inside the paragraph. A CRLF is one break.
    [view insertText:@"x\r\na😀\u2028long word\u2029\n"];
    [view setSelectedRange:NSMakeRange(6, 0)];
    control(view, @"a", 0x00, NO);
    if (!selected(view, 3, 0)) return 2;
    control(view, @"e", 0x0E, NO);
    if (!selected(view, 16, 0)) return 3;
    [view setSelectedRange:NSMakeRange(6, 0)];
    control(view, @"a", 0x00, YES);
    if (!selected(view, 3, 3)) return 4;
    control(view, @"e", 0x0E, YES);
    if (!selected(view, 6, 10)) return 5;
    [view setSelectedRange:NSMakeRange(2, 0)];
    control(view, @"e", 0x0E, NO);
    if (!selected(view, 1, 0)) return 6;
    [view setSelectedRange:NSMakeRange(18, 0)];
    control(view, @"a", 0x00, NO);
    if (!selected(view, 18, 0)) return 7;
    // Option arrows use paragraph boundaries even across wrapped lines.
    unsigned long option = NSEventModifierFlagOption;
    [view setSelectedRange:NSMakeRange(4, 0)];
    key(view, @"\uF701", 0x7D, option | NSEventModifierFlagShift);
    if (!selected(view, 4, 12)) return 9;
    key(view, @"\uF700", 0x7E, option | NSEventModifierFlagShift);
    if (!selected(view, 3, 1)) return 10;
    key(view, @"\uF701", 0x7D, option);
    if (!selected(view, 16, 0)) return 11;
    key(view, @"\uF700", 0x7E, option);
    if (!selected(view, 3, 0)) return 12;
    [view setSelectedRange:NSMakeRange(6, 0)];
    [view deleteToEndOfParagraph:nil];
    if (![[view string] isEqualToString:@"x\r\na😀\u2029\n"]) return 8;
    return 0;
}
