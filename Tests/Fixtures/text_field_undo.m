// Intel macOS, link AppKit. Run on a private display.
#import <AppKit/AppKit.h>

static void press(NSTextField *field, NSString *key, unsigned long flags) {
    [field keyDown:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
        modifierFlags:flags timestamp:0 windowNumber:0 context:nil
        characters:key charactersIgnoringModifiers:key isARepeat:NO keyCode:0]];
}

int main(void) {
    [NSApplication sharedApplication];
    NSWindow *window = [NSWindow new];
    NSTextField *field = [NSTextField new];
    [field setEditable:YES];
    [field setStringValue:@"a😀e\u0301b"];
    [[window contentView] addSubview:field];
    if (![window makeFirstResponder:field]) return 1;
    NSUndoManager *history = [field undoManager];
    press(field, @"\uF702", 0);
    press(field, @"\uF702", NSEventModifierFlagShift);
    press(field, @"\uF702", NSEventModifierFlagShift);
    press(field, @"x", 0);
    if (![[field stringValue] isEqualToString:@"axb"]) return 2;
    if (![history canUndo]) return 3;
    if ([[window undoManager] canUndo]) return 12;
    [history undo];
    if (![[field stringValue] isEqualToString:@"a😀e\u0301b"] || ![history canRedo]) return 4;
    [history redo];
    if (![[field stringValue] isEqualToString:@"axb"]) return 5;
    [history undo];
    press(field, @"y", 0); // Replace the restored selection.
    if (![[field stringValue] isEqualToString:@"ayb"]) return 6;
    [field setStringValue:@"replacement"];
    if ([history canUndo] || [history canRedo]) return 7;
    press(field, @"!", 0);
    history = [field undoManager];
    if (![history canUndo] || ![window makeFirstResponder:nil]) return 8;
    if ([history canUndo] || [history canRedo]) return 9;

    NSSecureTextField *secure = [NSSecureTextField new];
    [secure setEditable:YES];
    [[window contentView] addSubview:secure];
    if (![window makeFirstResponder:secure]) return 10;
    press(secure, @"x", 0);
    if ([[secure undoManager] canUndo]) return 11;
    NSSearchField *search = [NSSearchField new];
    [search setEditable:YES];
    [[window contentView] addSubview:search];
    if (![window makeFirstResponder:search]) return 13;
    press(search, @"query", 0);
    [[search undoManager] undo];
    if (![[search stringValue] isEqualToString:@""]) return 14;
    [[search undoManager] redo];
    if (![[search stringValue] isEqualToString:@"query"]) return 15;
    [window makeFirstResponder:nil];
    return 0;
}
