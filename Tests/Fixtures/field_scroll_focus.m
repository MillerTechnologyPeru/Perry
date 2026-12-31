// Intel macOS, link AppKit. A nested form row sits outside the visible area.
#import <AppKit/AppKit.h>

int main(void) {
    [NSApplication sharedApplication];
    NSWindow *window = [NSWindow new];
    NSClipView *clip = [[NSClipView alloc] initWithFrame:NSMakeRect(0, 0, 200, 100)];
    [[window contentView] addSubview:clip];
    NSView *document = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 200, 400)];
    [clip setDocumentView:document];
    NSView *row = [[NSView alloc] initWithFrame:NSMakeRect(10, 200, 180, 40)];
    [document addSubview:row];
    NSSecureTextField *field = [[NSSecureTextField alloc] initWithFrame:NSMakeRect(5, 10, 150, 20)];
    [field setEditable:YES];
    [row addSubview:field];
    if (![window makeFirstResponder:field]) return 1;
    if ([clip bounds].origin.y != 130) return 2;
    if ([field scrollRectToVisible:[field bounds]]) return 3;
    if (![document scrollRectToVisible:NSMakeRect(0, 0, 1, 1)]) return 4;
    if (![field scrollRectToVisible:[field bounds]]) return 5;
    return [clip bounds].origin.y == 130 ? 0 : 6;
}
