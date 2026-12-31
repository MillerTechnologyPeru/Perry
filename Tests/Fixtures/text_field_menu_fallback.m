// Intel macOS, link AppKit. Run on an isolated display without a desktop menu.
#import <AppKit/AppKit.h>

// Repeat with PERRY_APPKIT_CONTROL_AS_COMMAND=off and one extra argument.
int main(int argc, char **argv) {
    NSApplication *app = [NSApplication sharedApplication];
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@"Main"];
    NSMenu *format = [[NSMenu alloc] initWithTitle:@"Format"];
    [format setAutoenablesItems:NO];
    [[menu addItemWithTitle:@"Format" action:(SEL)0 keyEquivalent:@""] setSubmenu:format];
    NSMenuItem *item = [format addItemWithTitle:@"Bold" action:@selector(addFontTrait:) keyEquivalent:@"b"];
    [app setMainMenu:menu];

    NSWindow *window = [NSWindow new];
    NSTextField *field = [NSTextField new];
    [field setEditable:YES];
    [field setStringValue:@"ab"];
    [[window contentView] addSubview:field];
    if (![window makeFirstResponder:field]) return 1;
    NSEvent *back = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
        modifierFlags:NSEventModifierFlagControl timestamp:0 windowNumber:0 context:nil
        characters:@"b" charactersIgnoringModifiers:@"b" isARepeat:NO keyCode:0x0B];
    NSEvent *text = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
        modifierFlags:0 timestamp:0 windowNumber:0 context:nil
        characters:@"x" charactersIgnoringModifiers:@"x" isARepeat:NO keyCode:0x07];

    // An unhandled Command-B equivalent must leave Control-B for the field.
    [window sendEvent:back];
    [window sendEvent:text];
    if (![[field stringValue] isEqualToString:@"axb"]) return 2;

    // By default, a menu action with a receiver takes precedence.
    [item setTarget:field];
    [item setAction:@selector(selectAll:)];
    [window sendEvent:back];
    [window sendEvent:text];
    if (argc == 2) {
        // With separate modifiers Control-B moves the caret left again.
        if (![[field stringValue] isEqualToString:@"axxb"]) return 4;
        NSEvent *command = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
            modifierFlags:NSEventModifierFlagCommand timestamp:0 windowNumber:0 context:nil
            characters:@"b" charactersIgnoringModifiers:@"b" isARepeat:NO keyCode:0x0B];
        [window sendEvent:command];
        [window sendEvent:text];
    }
    if (![[field stringValue] isEqualToString:@"x"]) return 3;
    return 0;
}
