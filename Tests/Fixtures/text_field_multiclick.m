// Intel macOS. Replace selections through the field editor.
#import <AppKit/AppKit.h>

static void click(NSTextField *field, double x, int count) {
    NSPoint point = [field convertPoint:NSMakePoint(x, 12) toView:nil];
    [field mouseDown:[NSEvent mouseEventWithType:NSEventTypeLeftMouseDown location:point
        modifierFlags:0 timestamp:0 windowNumber:0
        context:nil eventNumber:1 clickCount:count pressure:1]];
}

static void drag(NSTextField *field, double x) {
    NSPoint point = [field convertPoint:NSMakePoint(x, 12) toView:nil];
    [field mouseDragged:[NSEvent mouseEventWithType:NSEventTypeLeftMouseDragged location:point
        modifierFlags:0 timestamp:0 windowNumber:0
        context:nil eventNumber:2 clickCount:0 pressure:1]];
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
    drag(field, 12);
    typeX(field);
    if (![[field stringValue] isEqualToString:@"x"]) return 5;

    // Reverse direction across the initial word, then return to it.
    [field setStringValue:@"one two three"];
    click(field, 38, 2);
    drag(field, 8);
    typeX(field);
    if (![[field stringValue] isEqualToString:@"x three"]) return 8;

    [field setStringValue:@"one two three"];
    click(field, 38, 2);
    drag(field, 8);
    drag(field, 70);
    typeX(field);
    if (![[field stringValue] isEqualToString:@"one x"]) return 9;

    [field setStringValue:@"one two three"];
    click(field, 38, 2);
    drag(field, 70);
    drag(field, 42);
    typeX(field);
    if (![[field stringValue] isEqualToString:@"one x three"]) return 10;

    [field setStringValue:@"😀 next"];
    click(field, 4, 2);
    drag(field, 30);
    typeX(field);
    if (![[field stringValue] isEqualToString:@"x"]) return 11;

    NSSecureTextField *secure = [[NSSecureTextField alloc] initWithFrame:NSMakeRect(80, 40, 200, 24)];
    [secure setEditable:YES];
    [[window contentView] addSubview:secure];
    if (![window makeFirstResponder:secure]) return 6;
    [secure setStringValue:@"one two"];
    click(secure, 4, 2);
    drag(secure, 12);
    typeX(secure);
    return [[secure stringValue] isEqualToString:@"x"] ? 0 : 7;
}
