// Intel macOS, link AppKit. Use a private display with a disposable clipboard.
#import <AppKit/AppKit.h>

@interface NSTextField (EditingActions)
- (void)copy:(id)sender;
- (void)cut:(id)sender;
- (void)paste:(id)sender;
@end

int main(void) {
    [NSApplication sharedApplication];
    NSWindow *window = [NSWindow new];
    NSTextField *field = [NSTextField new];
    [field setEditable:YES];
    [field setStringValue:@"Café"];
    [[window contentView] addSubview:field];
    if (![window makeFirstResponder:field]) return 1;
    NSPasteboard *board = [NSPasteboard generalPasteboard];
    NSString *type = @"public.utf8-plain-text";
    [board clearContents];
    if (![board setString:@"original" forType:type]) return 2;
    [field copy:nil];
    [field cut:nil];
    if (![[board stringForType:type] isEqualToString:@"original"]) return 3;
    if (![[field stringValue] isEqualToString:@"Café"]) return 4;
    [field selectAll:nil];
    [field copy:nil];
    if (![[board stringForType:type] isEqualToString:@"Café"]) return 5;
    if (![[field stringValue] isEqualToString:@"Café"]) return 6;
    [board clearContents];
    [field cut:nil];
    if (![[field stringValue] isEqualToString:@""]) return 7;
    if (![[board stringForType:type] isEqualToString:@"Café"]) return 8;
    [field paste:nil];
    if (![[field stringValue] isEqualToString:@"Café"]) return 9;

    NSSecureTextField *secure = [NSSecureTextField new];
    [secure setEditable:YES];
    [secure setStringValue:@"private"];
    [[window contentView] addSubview:secure];
    if (![window makeFirstResponder:secure]) return 10;
    [secure selectAll:nil];
    [secure copy:nil];
    [secure cut:nil];
    if (![[board stringForType:type] isEqualToString:@"Café"]) return 11;
    if (![[secure stringValue] isEqualToString:@"private"]) return 12;
    [board clearContents];
    return 0;
}
