// Intel macOS, link AppKit. Text edits follow the insertion point.
#import <AppKit/AppKit.h>

static void press(NSTextField *field, NSString *key) {
    [field keyDown:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
        modifierFlags:0 timestamp:0 windowNumber:0 context:nil characters:key
        charactersIgnoringModifiers:key isARepeat:NO keyCode:0]];
}

int main(void) {
    [NSApplication sharedApplication];
    NSWindow *window = [NSWindow new];
    NSTextField *field = [NSTextField new];
    [field setEditable:YES];
    [field setStringValue:@"sample"];
    [[window contentView] addSubview:field];
    if (![window makeFirstResponder:field]) return 1;
    press(field, @"\uF702"); // Left
    press(field, @"\uF702");
    press(field, @"x");
    if (![[field stringValue] isEqualToString:@"sampxle"]) return 2;
    press(field, @"\x7f");
    press(field, @"\uF703"); // Right
    press(field, @"\uF728"); // Forward delete
    press(field, @"\uF728");
    if (![[field stringValue] isEqualToString:@"sampl"]) return 3;
    press(field, @"\uF729"); // Home
    press(field, @"\x7f");
    press(field, @"A");
    press(field, @"\uF72B"); // End
    press(field, @"B");
    if (![[field stringValue] isEqualToString:@"AsamplB"]) return 4;
    [field setStringValue:@"a\U0001F600e\u0301b"];
    press(field, @"\uF702");
    press(field, @"\x7f");
    press(field, @"\x7f");
    press(field, @"x");
    return [[field stringValue] isEqualToString:@"axb"] ? 0 : 5;
}
