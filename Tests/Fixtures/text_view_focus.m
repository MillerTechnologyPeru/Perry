// Intel macOS, link AppKit. Leaving an editor must erase its insertion point.
#import <AppKit/AppKit.h>

int main(void) {
    [NSApplication sharedApplication];
    NSWindow *window = [NSWindow new];
    NSTextView *server = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 40, 300, 40)];
    NSTextView *port = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 300, 40)];
    [[window contentView] addSubview:server];
    [[window contentView] addSubview:port];
    if (![window makeFirstResponder:server]) return 1;
    [server insertText:@"example.invalid"];
    [server setNeedsDisplay:NO];
    [port setNeedsDisplay:NO];
    if (![window makeFirstResponder:port]) return 2;
    if (![server needsDisplay] || ![port needsDisplay]) return 3;
    if (![[server string] isEqualToString:@"example.invalid"]) return 4;
    [port insertText:@"8080"];
    [port setNeedsDisplay:NO];
    if (![window makeFirstResponder:nil]) return 5;
    if (![port needsDisplay]) return 6;
    return 0;
}
