// Intel macOS, link AppKit. Escape should reach the dialog's Cancel button.
#import <AppKit/AppKit.h>

static int cancellations;
@interface Recipient : NSObject
@end
@implementation Recipient
- (void)cancel:(id)sender { ++cancellations; }
@end

int main(void) {
    [NSApplication sharedApplication];
    NSWindow *window = [NSWindow new];
    NSTextField *field = [NSTextField new];
    NSButton *cancel = [NSButton new];
    Recipient *target = [Recipient new];
    [field setEditable:YES];
    [field setStringValue:@"sample"];
    [cancel setTarget:target];
    [cancel setAction:@selector(cancel:)];
    [cancel setKeyEquivalent:@"\033"];
    [[window contentView] addSubview:field];
    [[window contentView] addSubview:cancel];
    if (![window makeFirstResponder:field]) return 1;
    NSEvent *escape = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
        modifierFlags:0 timestamp:0 windowNumber:0 context:nil characters:@"\033"
        charactersIgnoringModifiers:@"\033" isARepeat:NO keyCode:53];
    [cancel setEnabled:NO];
    [field keyDown:escape];
    if (cancellations) return 2;
    [cancel setEnabled:YES];
    [field keyDown:escape];
    if (cancellations != 1) return 3;
    return [[field stringValue] isEqualToString:@"sample"] ? 0 : 4;
}
