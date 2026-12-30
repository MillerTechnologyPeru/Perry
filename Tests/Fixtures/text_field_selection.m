// Intel macOS, link AppKit. Use a private display with a disposable clipboard.
#import <AppKit/AppKit.h>

@interface NSTextField (EditingActions)
- (void)copy:(id)sender;
- (void)cut:(id)sender;
- (void)paste:(id)sender;
@end

static void press(NSTextField *field, NSString *key, BOOL shift) {
    [field keyDown:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
        modifierFlags:shift ? NSEventModifierFlagShift : 0 timestamp:0 windowNumber:0
        context:nil characters:key charactersIgnoringModifiers:key isARepeat:NO keyCode:0]];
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

    NSSecureTextField *secure = [NSSecureTextField new];
    [secure setEditable:YES];
    [secure setStringValue:@"private"];
    [[window contentView] addSubview:secure];
    if (![window makeFirstResponder:secure]) return 9;
    press(secure, left, YES);
    [secure copy:nil];
    [secure cut:nil];
    if (![[board stringForType:type] isEqualToString:@"e\u0301"]) return 10;
    if (![[secure stringValue] isEqualToString:@"private"]) return 11;
    [board clearContents];
    return 0;
}
