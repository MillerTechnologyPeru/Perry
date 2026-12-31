// Intel macOS, link AppKit. Use a private display with a disposable clipboard.
#import <AppKit/AppKit.h>

@interface NSTextField (EditingActions)
- (void)copy:(id)sender;
- (void)cut:(id)sender;
- (void)paste:(id)sender;
@end

static void sendCode(NSTextField *field, NSString *key, unsigned long flags, unsigned short code) {
    [field keyDown:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
        modifierFlags:flags timestamp:0 windowNumber:0
        context:nil characters:key charactersIgnoringModifiers:key isARepeat:NO keyCode:code]];
}

static void sendKey(NSTextField *field, NSString *key, unsigned long flags) {
    sendCode(field, key, flags, 0);
}

static void press(NSTextField *field, NSString *key, BOOL shift) {
    sendKey(field, key, shift ? NSEventModifierFlagShift : 0);
}

int main(void) {
    [NSApplication sharedApplication];
    NSWindow *window = [NSWindow new];
    NSTextField *field = [NSTextField new];
    [field setEditable:YES];
    [field setStringValue:@"a😀e\u0301b"];
    [[window contentView] addSubview:field];
    if (![window makeFirstResponder:field]) return 1;
    NSPasteboard *board = [NSPasteboard generalPasteboard];
    NSString *type = @"public.utf8-plain-text";
    [board clearContents];
    NSString *left = @"\uF702", *right = @"\uF703";
    press(field, left, NO);
    press(field, left, YES);
    press(field, left, YES);
    [field copy:nil];
    if (![[board stringForType:type] isEqualToString:@"😀e\u0301"]) return 2;
    press(field, right, YES);
    [field cut:nil];
    if (![[field stringValue] isEqualToString:@"a😀b"]) return 3;
    if (![[board stringForType:type] isEqualToString:@"e\u0301"]) return 4;
    [field paste:nil];
    if (![[field stringValue] isEqualToString:@"a😀e\u0301b"]) return 5;
    press(field, left, YES);
    press(field, left, YES);
    press(field, @"x", NO);
    if (![[field stringValue] isEqualToString:@"axb"]) return 6;
    press(field, left, YES);
    press(field, left, NO); // Collapse at the left edge.
    press(field, right, YES);
    press(field, @"\x7f", NO);
    if (![[field stringValue] isEqualToString:@"ab"]) return 7;
    press(field, right, YES);
    [field paste:nil];
    if (![[field stringValue] isEqualToString:@"ae\u0301"]) return 8;

    unsigned long option = NSEventModifierFlagOption;
    sendKey(field, @"\x7f", option);
    if (![[field stringValue] isEqualToString:@""]) return 12;
    press(field, @"cafe\u0301 😀 42", NO);
    sendKey(field, left, option | NSEventModifierFlagShift);
    [field copy:nil];
    if (![[board stringForType:type] isEqualToString:@"42"]) return 13;
    sendKey(field, @"\x7f", option);
    if (![[field stringValue] isEqualToString:@"cafe\u0301 😀 "]) return 14;
    sendKey(field, left, option);
    sendKey(field, right, option | NSEventModifierFlagShift);
    press(field, @"tea", NO);
    if (![[field stringValue] isEqualToString:@"tea 😀 "]) return 15;
    sendKey(field, @"\uF728", option);
    if (![[field stringValue] isEqualToString:@"tea"]) return 16;

    unsigned long control = NSEventModifierFlagControl;
    sendCode(field, @"a", control, 0x00);
    sendCode(field, @"f", control | NSEventModifierFlagShift, 0x03);
    press(field, @"😀e\u0301", NO);
    if (![[field stringValue] isEqualToString:@"😀e\u0301ea"]) return 18;
    sendCode(field, @"k", control, 0x28);
    if (![[field stringValue] isEqualToString:@"😀e\u0301"]) return 19;
    sendCode(field, @"b", control, 0x0B);
    sendCode(field, @"d", control, 0x02);
    if (![[field stringValue] isEqualToString:@"😀"]) return 20;
    sendCode(field, @"h", control, 0x04);
    if (![[field stringValue] isEqualToString:@""]) return 21;
    press(field, @"sample project", NO);
    sendCode(field, @"a", control, 0x00);
    sendCode(field, @"e", control, 0x0E);
    sendKey(field, left, option);
    sendCode(field, @"\x7f", NSEventModifierFlagCommand, 0x33);
    if (![[field stringValue] isEqualToString:@"project"]) return 22;

    sendCode(field, @"a", control, 0x00);
    sendCode(field, @"k", control, 0x28);
    press(field, @"a😀e\u0301", NO);
    sendCode(field, @"t", control, 0x11);
    if (![[field stringValue] isEqualToString:@"ae\u0301😀"]) return 23;
    sendCode(field, @"a", control, 0x00);
    sendCode(field, @"t", control, 0x11);
    if (![[field stringValue] isEqualToString:@"ae\u0301😀"]) return 24;
    press(field, right, NO);
    sendCode(field, @"t", control, 0x11);
    press(field, @"!", NO);
    if (![[field stringValue] isEqualToString:@"e\u0301a!😀"]) return 25;
    press(field, left, YES);
    sendCode(field, @"t", control, 0x11);
    press(field, @"?", NO);
    if (![[field stringValue] isEqualToString:@"e\u0301a?😀"]) return 26;

    // Internal apostrophes join a word. Quotation marks at its edges do not.
    [field setStringValue:@"team don't"];
    press(field, @"\uF701", NO);
    sendKey(field, left, option | NSEventModifierFlagShift);
    press(field, @"meeting", NO);
    if (![[field stringValue] isEqualToString:@"team meeting"]) return 27;
    [field setStringValue:@"l’e\u0301cole 😀"];
    press(field, @"\uF700", NO);
    sendKey(field, @"\uF728", option);
    if (![[field stringValue] isEqualToString:@" 😀"]) return 28;
    [field setStringValue:@"'can't'"];
    press(field, @"\uF700", NO);
    press(field, right, NO);
    sendKey(field, right, option | NSEventModifierFlagShift);
    press(field, @"can", NO);
    if (![[field stringValue] isEqualToString:@"'can'"]) return 29;
    [field setStringValue:@"😀 'we’re'"];
    press(field, @"\uF701", NO);
    press(field, left, NO);
    sendKey(field, @"\x7f", option);
    if (![[field stringValue] isEqualToString:@"😀 ''"]) return 30;

    NSSecureTextField *secure = [NSSecureTextField new];
    [secure setEditable:YES];
    [secure setStringValue:@"private input"];
    [[window contentView] addSubview:secure];
    if (![window makeFirstResponder:secure]) return 9;
    press(secure, left, YES);
    [secure copy:nil];
    [secure cut:nil];
    if (![[board stringForType:type] isEqualToString:@"42"]) return 10;
    if (![[secure stringValue] isEqualToString:@"private input"]) return 11;
    press(secure, right, NO);
    sendKey(secure, @"\x7f", option);
    if (![[secure stringValue] isEqualToString:@""]) return 17;
    [board clearContents];
    return 0;
}
