// Intel macOS, link AppKit. An unmatched shortcut must not edit the field.
#import <AppKit/AppKit.h>

static void press(NSTextField *field, NSEventModifierFlags flags, NSString *text) {
    [field keyDown:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
        modifierFlags:flags timestamp:0 windowNumber:0 context:nil characters:text
        charactersIgnoringModifiers:@"f" isARepeat:NO keyCode:3]];
}

int main(void) {
    [NSApplication sharedApplication];
    NSTextField *field = [NSTextField new];
    [field setEditable:YES];
    [field setStringValue:@"sample"];
    if (![field becomeFirstResponder]) return 1;
    press(field, NSEventModifierFlagControl, @"f");
    if (![[field stringValue] isEqualToString:@"sample"]) return 2;
    press(field, NSEventModifierFlagControl | NSEventModifierFlagCommand, @"f");
    if (![[field stringValue] isEqualToString:@"sample"]) return 3;
    press(field, 0, @"f");
    if (![[field stringValue] isEqualToString:@"samplef"]) return 4;
    press(field, NSEventModifierFlagOption, @"ƒ");
    return [[field stringValue] isEqualToString:@"samplefƒ"] ? 0 : 5;
}
