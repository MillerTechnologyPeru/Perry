// Intel macOS, link AppKit. Vertical arrows in the single-line field editor.
#import <AppKit/AppKit.h>

static void key(NSTextField *field, NSString *text, unsigned short code, unsigned long flags) {
    [field keyDown:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
        modifierFlags:flags timestamp:0 windowNumber:0 context:nil
        characters:text charactersIgnoringModifiers:text isARepeat:NO keyCode:code]];
}

int main(void) {
    [NSApplication sharedApplication];
    NSWindow *window = [NSWindow new];
    NSTextField *field = [NSTextField new];
    [field setEditable:YES];
    [[window contentView] addSubview:field];
    if (![window makeFirstResponder:field]) return 1;
    [field setStringValue:@"ab😀"];
    key(field, @"\uF700", 0x7E, 0);
    key(field, @"x", 0x07, 0);
    if (![[field stringValue] isEqualToString:@"xab😀"]) return 2;

    key(field, @"\uF701", 0x7D, NSEventModifierFlagShift);
    key(field, @"y", 0x10, 0);
    if (![[field stringValue] isEqualToString:@"xy"]) return 3;

    key(field, @"\uF702", 0x7B, 0);
    key(field, @"\uF700", 0x7E, NSEventModifierFlagShift);
    key(field, @"z", 0x06, 0);
    if (![[field stringValue] isEqualToString:@"zy"]) return 4;

    key(field, @"\uF701", 0x7D, 0);
    key(field, @"x", 0x07, 0);
    if (![[field stringValue] isEqualToString:@"zyx"]) return 5;
    return 0;
}
