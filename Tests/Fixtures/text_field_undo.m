// Intel macOS, link AppKit. Run on a private display.
#import <AppKit/AppKit.h>

static void press(NSTextField *field, NSString *key, unsigned long flags) {
    [field keyDown:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
        modifierFlags:flags timestamp:0 windowNumber:0 context:nil
        characters:key charactersIgnoringModifiers:key isARepeat:NO
        keyCode:[key isEqualToString:@"k"] ? 0x28 : 0]];
    // Simulate a separate run-loop event for each keystroke.
    NSUndoManager *history = [field undoManager];
    if ([history groupingLevel]) [history endUndoGrouping];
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
    press(field, @"z", 0);
    if (![[field stringValue] isEqualToString:@"ayzb"]) return 16;
    [history undo]; // One undo for both keystrokes over the selection.
    if (![[field stringValue] isEqualToString:@"a😀e\u0301b"]) return 17;
    [history redo];
    if (![[field stringValue] isEqualToString:@"ayzb"]) return 18;
    press(field, @"1", 0);
    press(field, @"2", 0);
    press(field, @"\uF702", 0);
    press(field, @"\uF703", 0); // Returning to the same position starts a new group.
    press(field, @"3", 0);
    [history undo];
    if (![[field stringValue] isEqualToString:@"ayz12b"]) return 19;
    [history undo];
    if (![[field stringValue] isEqualToString:@"ayzb"]) return 20;
    press(field, @"\177", 0);
    press(field, @"4", 0);
    [history undo];
    if (![[field stringValue] isEqualToString:@"ayb"]) return 21;
    [history undo];
    if (![[field stringValue] isEqualToString:@"ayzb"]) return 22;
    // Undo a range deletion with no prior selection. Typing must insert
    // at the original caret, leaving the restored characters intact.
    [field setStringValue:@"team project"];
    press(field, @"\177", NSEventModifierFlagOption);
    if (![[field stringValue] isEqualToString:@"team "]) return 23;
    [[field undoManager] undo];
    press(field, @"s", 0);
    if (![[field stringValue] isEqualToString:@"team projects"]) return 24;
    press(field, @"\uF700", 0);
    press(field, @"\uF728", NSEventModifierFlagOption);
    [[field undoManager] undo];
    press(field, @"A ", 0);
    if (![[field stringValue] isEqualToString:@"A team projects"]) return 25;
    press(field, @"\177", NSEventModifierFlagCommand);
    [[field undoManager] undo];
    press(field, @"new ", 0);
    if (![[field stringValue] isEqualToString:@"A new team projects"]) return 26;
    press(field, @"k", NSEventModifierFlagControl);
    if (![[field stringValue] isEqualToString:@"A new "]) return 27;
    [[field undoManager] undo];
    press(field, @"big ", 0);
    if (![[field stringValue] isEqualToString:@"A new big team projects"]) return 28;
    history = [field undoManager];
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
    press(search, @"que", 0);
    press(search, @"ry", 0);
    [[search undoManager] undo];
    if (![[search stringValue] isEqualToString:@""]) return 14;
    [[search undoManager] redo];
    if (![[search stringValue] isEqualToString:@"query"]) return 15;
    [window makeFirstResponder:nil];
    return 0;
}
