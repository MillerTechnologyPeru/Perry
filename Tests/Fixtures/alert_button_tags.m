// Intel macOS, link AppKit. Press Return on the first alert and Escape on the second.
#import <AppKit/AppKit.h>

int main(void) {
    [NSApplication sharedApplication];
    NSAlert *alert = [NSAlert new];
    [alert setMessageText:@"Keep the draft with Return."];
    NSButton *replace = [alert addButtonWithTitle:@"Replace"];
    NSButton *keep = [alert addButtonWithTitle:@"Keep draft"];
    [replace setTag:0];
    [keep setTag:1];
    NSWindow *host = [alert window];
    if (!host || host != [alert window] || [host isVisible]) return 1;
    [host setInitialFirstResponder:keep];
    if ([[alert window] initialFirstResponder] != keep) return 2;
    if ([alert runModal] != 1) return 3;

    NSAlert *other = [NSAlert new];
    if ([other window] == host) return 4;
    [other setMessageText:@"Dismiss with Escape."];
    [other addButtonWithTitle:@"OK"];
    NSButton *dismiss = [other addButtonWithTitle:@"Dismiss"];
    [dismiss setTag:0];
    [dismiss setKeyEquivalent:@"\033"];
    if ([other runModal] != 0) return 5;
    return 0;
}
