// Intel macOS, link AppKit. Direct key events bypass application menu shortcuts.
#import <AppKit/AppKit.h>

static void control(NSTextView *view, NSString *text, unsigned short code, BOOL shift) {
    unsigned long flags = NSEventModifierFlagControl | (shift ? NSEventModifierFlagShift : 0);
    [view keyDown:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
        modifierFlags:flags timestamp:0 windowNumber:0 context:nil
        characters:text charactersIgnoringModifiers:text isARepeat:NO keyCode:code]];
}

int main(void) {
    [NSApplication sharedApplication];
    NSWindow *window = [NSWindow new];
    NSTextView *view = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 320, 120)];
    [[window contentView] addSubview:view];
    if (![window makeFirstResponder:view]) return 1;
    [view insertText:@"a😀e\u0301x"];
    control(view, @"\002", 0x0B, NO); // Control-B
    if ([view selectedRange].location != 5) return 2;
    control(view, @"\004", 0x02, NO); // Control-D
    if (![[view string] isEqualToString:@"a😀e\u0301"]) return 3;
    control(view, @"b", 0x0B, YES);
    NSRange selection = [view selectedRange];
    if (selection.location != 3 || selection.length != 2) return 4;
    control(view, @"f", 0x03, YES);
    selection = [view selectedRange];
    if (selection.location != 5 || selection.length != 0) return 5;
    control(view, @"b", 0x0B, NO);
    control(view, @"b", 0x0B, NO);
    control(view, @"f", 0x03, NO);
    if ([view selectedRange].location != 3) return 6;
    return 0;
}
