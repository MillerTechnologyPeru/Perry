// Intel macOS, link AppKit. Return in a field with no action reaches the default button.
#import <AppKit/AppKit.h>

static int submissions, fieldActions;
@interface Recipient : NSObject
@end
@implementation Recipient
- (void)submit:(id)sender { ++submissions; }
- (void)accept:(id)sender { ++fieldActions; }
@end

int main(void) {
    [NSApplication sharedApplication];
    NSWindow *window = [NSWindow new];
    NSTextField *field = [NSTextField new];
    NSButton *button = [NSButton new];
    Recipient *target = [Recipient new];
    [field setEditable:YES];
    [field setStringValue:@"Feed"];
    [button setTarget:target];
    [button setAction:@selector(submit:)];
    [button setKeyEquivalent:@"\r"];
    [[window contentView] addSubview:field];
    [[window contentView] addSubview:button];
    NSEvent *enter = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
        modifierFlags:0 timestamp:0 windowNumber:0 context:nil characters:@"\r"
        charactersIgnoringModifiers:@"\r" isARepeat:NO keyCode:36];
    [button setEnabled:NO];
    if (![window makeFirstResponder:field]) return 1;
    [field keyDown:enter];
    if (submissions) return 2;
    [button setEnabled:YES];
    if (![window makeFirstResponder:field]) return 3;
    [field keyDown:enter];
    if (submissions != 1) return 4;
    [field setTarget:target];
    [field setAction:@selector(accept:)];
    if (![window makeFirstResponder:field]) return 5;
    [field keyDown:enter];
    if (fieldActions != 1 || submissions != 1) return 6;
    return [[field stringValue] isEqualToString:@"Feed"] ? 0 : 7;
}
