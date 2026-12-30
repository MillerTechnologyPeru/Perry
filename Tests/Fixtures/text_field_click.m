// Intel macOS. Clicks use window coordinates, even in an inset text field.
#import <AppKit/AppKit.h>

static void click(NSTextField *field, double x, BOOL extend) {
    NSPoint point = [field convertPoint:NSMakePoint(x, 12) toView:nil];
    [field mouseDown:[NSEvent mouseEventWithType:NSEventTypeLeftMouseDown location:point
        modifierFlags:extend ? NSEventModifierFlagShift : 0 timestamp:0 windowNumber:0
        context:nil eventNumber:1 clickCount:1 pressure:1]];
}

static void drag(NSTextField *field, double x) {
    NSPoint point = [field convertPoint:NSMakePoint(x, 12) toView:nil];
    [field mouseDragged:[NSEvent mouseEventWithType:NSEventTypeLeftMouseDragged location:point
        modifierFlags:0 timestamp:0 windowNumber:0 context:nil eventNumber:1 clickCount:1 pressure:1]];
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
    [field setStringValue:@"a😀e\u0301b"];
    [[window contentView] addSubview:field];
    if (![window makeFirstResponder:field]) return 1;
    click(field, 1, NO);
    typeX(field);
    if (![[field stringValue] isEqualToString:@"xa😀e\u0301b"]) return 2;
    click(field, 199, NO);
    typeX(field);
    if (![[field stringValue] isEqualToString:@"xa😀e\u0301bx"]) return 3;
    click(field, 1, YES);
    typeX(field);
    if (![[field stringValue] isEqualToString:@"x"]) return 4;

    // The two equally wide glyphs put a caret stop near the first W's end.
    [field setStringValue:@"WW"];
    click(field, 16, NO);
    typeX(field);
    if (![[field stringValue] isEqualToString:@"WxW"]) return 5;

    // Extend past the right edge, then reverse across the original click.
    [field setStringValue:@"WW"];
    click(field, 16, NO);
    drag(field, 220);
    drag(field, -10);
    typeX(field);
    if (![[field stringValue] isEqualToString:@"xW"]) return 6;

    // A new click starts a new selection, including composed characters.
    [field setStringValue:@"a😀e\u0301b"];
    click(field, 1, NO);
    drag(field, 199);
    typeX(field);
    return [[field stringValue] isEqualToString:@"x"] ? 0 : 7;
}
