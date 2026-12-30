// Intel macOS, link AppKit. Run on a private display with a disposable clipboard.
#import <AppKit/AppKit.h>

@interface NSTextField (EditingActions)
- (void)paste:(id)sender;
@end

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
    [field setStringValue:@"ab"];
    [[window contentView] addSubview:field];
    if (![window makeFirstResponder:field]) return 1;
    NSPasteboard *board = [NSPasteboard generalPasteboard];
    [board clearContents];
    if (![board setString:@"Café" forType:@"public.utf8-plain-text"]) return 2;
    press(field, @"\uF702");
    [field paste:nil];
    if (![[field stringValue] isEqualToString:@"aCaféb"]) return 3;
    press(field, @"!");
    if (![[field stringValue] isEqualToString:@"aCafé!b"]) return 4;
    [field selectAll:nil];
    [field paste:nil];
    if (![[field stringValue] isEqualToString:@"Café"]) return 5;
    [board clearContents];
    [field selectAll:nil];
    [field paste:nil];
    if (![[field stringValue] isEqualToString:@"Café"]) return 6;
    if (![board setString:@"+" forType:@"public.utf8-plain-text"]) return 7;
    [field setEnabled:NO];
    [field paste:nil];
    if (![[field stringValue] isEqualToString:@"Café"]) return 8;
    [board clearContents];
    return 0;
}
