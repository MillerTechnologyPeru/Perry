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

    // Control-P and Control-N use the same movement and selection paths.
    unsigned long control = NSEventModifierFlagControl;
    key(field, @"\020", 0x23, control);
    key(field, @"\016", 0x2D, control | NSEventModifierFlagShift);
    key(field, @"a😀b", 0, 0);
    if (![[field stringValue] isEqualToString:@"a😀b"]) return 6;

    key(field, @"\020", 0x23, control);
    key(field, @"\016", 0x2D, control);
    key(field, @"\020", 0x23, control | NSEventModifierFlagShift);
    key(field, @"c", 0x08, 0);
    if (![[field stringValue] isEqualToString:@"c"]) return 7;
    return 0;
}
