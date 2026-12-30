// Intel macOS. Replace selections through the field editor.
#import <AppKit/AppKit.h>

static void click(NSTextField *field, double x, int count) {
    NSPoint point = [field convertPoint:NSMakePoint(x, 12) toView:nil];
    [field mouseDown:[NSEvent mouseEventWithType:NSEventTypeLeftMouseDown location:point
        modifierFlags:0 timestamp:0 windowNumber:0
        context:nil eventNumber:1 clickCount:count pressure:1]];
}


static void typeX(NSTextField *field) {
    [field keyDown:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
        modifierFlags:0 timestamp:0 windowNumber:0 context:nil
        characters:@"x" charactersIgnoringModifiers:@"x" isARepeat:NO keyCode:7]];
}

int main(void) {
    [NSApplication sharedApplication];
    NSWindow *window = [NSWindow new];
    NSTextField *field = [[NSTextField alloc] initWithFrame:NSMakeRect(80, 10, 200, 24)];
    [field setEditable:YES];
    [[window contentView] addSubview:field];
    if (![window makeFirstResponder:field]) return 1;

    [field setStringValue:@"+12345"];
    click(field, 23, 2);
    typeX(field);
    if (![[field stringValue] isEqualToString:@"+x"]) return 2;

    [field setStringValue:@"W rest"];
    click(field, 14, 2);
    typeX(field);
    if (![[field stringValue] isEqualToString:@"x rest"]) return 3;

    [field setStringValue:@"😀 next"];
    click(field, 4, 2);
    typeX(field);
    if (![[field stringValue] isEqualToString:@"x next"]) return 4;

    [field setStringValue:@"one two"];
    click(field, 4, 3);
    typeX(field);
    if (![[field stringValue] isEqualToString:@"x"]) return 5;

    NSSecureTextField *secure = [[NSSecureTextField alloc] initWithFrame:NSMakeRect(80, 40, 200, 24)];
    [secure setEditable:YES];
    [[window contentView] addSubview:secure];
    if (![window makeFirstResponder:secure]) return 6;
    [secure setStringValue:@"one two"];
    click(secure, 4, 2);
    typeX(secure);
    return [[secure stringValue] isEqualToString:@"x"] ? 0 : 7;
}
