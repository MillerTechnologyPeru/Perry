// Intel macOS. Control-K and Control-Y share text across ordinary fields.
#import <AppKit/AppKit.h>

static void control(NSTextField *field, NSString *key, unsigned short code) {
    [field keyDown:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
        modifierFlags:NSEventModifierFlagControl timestamp:0 windowNumber:0 context:nil
        characters:key charactersIgnoringModifiers:key isARepeat:NO keyCode:code]];
}

int main(void) {
    [NSApplication sharedApplication];
    NSWindow *window = [NSWindow new];
    NSTextField *field = [NSTextField new];
    NSSecureTextField *secret = [NSSecureTextField new];
    [field setEditable:YES];
    [secret setEditable:YES];
    [[window contentView] addSubview:field];
    [[window contentView] addSubview:secret];
    if (![window makeFirstResponder:field]) return 1;
    [field setStringValue:@"abc😀"];
    control(field, @"b", 0x0b);
    control(field, @"k", 0x28);
    if (![[field stringValue] isEqualToString:@"abc"]) return 2;
    control(field, @"k", 0x28); // Nothing left to delete.
    control(field, @"y", 0x10);
    if (![[field stringValue] isEqualToString:@"abc😀"]) return 3;

    [field selectText:nil];
    control(field, @"k", 0x28);
    if (![[field stringValue] isEqualToString:@""]) return 4;
    if (![window makeFirstResponder:secret]) return 5;
    [secret setStringValue:@"private"];
    [secret selectText:nil];
    control(secret, @"k", 0x28);
    if (![[secret stringValue] isEqualToString:@""]) return 6;
    if (![window makeFirstResponder:field]) return 7;
    [field setStringValue:@"replace"];
    [field selectText:nil];
    control(field, @"y", 0x10);
    if (![[field stringValue] isEqualToString:@"abc😀"]) return 8;
    return 0;
}
