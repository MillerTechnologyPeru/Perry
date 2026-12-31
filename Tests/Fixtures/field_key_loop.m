// Intel macOS. The explicit tab order differs from the order on screen.
#import <AppKit/AppKit.h>

static void tab(NSTextField *field, unsigned long flags) {
    NSString *key = flags ? @"\031" : @"\t";
    [field keyDown:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
        modifierFlags:flags timestamp:0 windowNumber:0 context:nil
        characters:key charactersIgnoringModifiers:key isARepeat:NO keyCode:0x30]];
}

int main(void) {
    [NSApplication sharedApplication];
    NSWindow *window = [NSWindow new];
    NSTextField *fields[4];
    for (int i = 0; i < 4; ++i) {
        fields[i] = [[NSTextField alloc] initWithFrame:NSMakeRect(10, 200 - i * 30, 160, 24)];
        [fields[i] setEditable:YES];
        [[window contentView] addSubview:fields[i]];
    }
    NSTextField *first = fields[0], *other = fields[1], *skip = fields[2], *last = fields[3];
    [first setNextKeyView:skip];
    [skip setNextKeyView:last];
    [skip setEnabled:NO];
    if ([last previousKeyView] != skip || [skip previousKeyView] != first) return 1;
    if ([first nextValidKeyView] != last || [last previousValidKeyView] != first) return 2;
    if (![window makeFirstResponder:first]) return 3;
    tab(first, 0);
    if ([window firstResponder] != last) return 4;
    tab(last, NSEventModifierFlagShift);
    if ([window firstResponder] != first) return 5;
    [first setNextKeyView:last];
    if ([skip previousKeyView] || [last previousKeyView] != first) return 6;
    [skip setNextKeyView:other];
    if ([last previousKeyView] != first) return 7;
    [other setHidden:YES];
    [other setNextKeyView:skip];
    if ([skip nextValidKeyView] || [skip previousValidKeyView]) return 8;
    [last setNextKeyView:last];
    if ([last nextValidKeyView] != last || [last previousValidKeyView] != last) return 9;
    [first setNextKeyView:last];
    [window selectKeyViewFollowingView:first];
    if ([window firstResponder] != last) return 10;
    [window selectKeyViewPrecedingView:last];
    if ([window firstResponder] != first) return 11;
    return 0;
}
