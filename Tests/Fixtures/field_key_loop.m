// Intel macOS. The explicit tab order differs from the order on screen.
#import <AppKit/AppKit.h>

static NSSelectionDirection direction;
static int requests;
static BOOL nest;
static NSSelectionDirection innerDirection, restoredDirection;

@interface LoopWindow : NSWindow
@end

@implementation LoopWindow
- (BOOL)makeFirstResponder:(NSResponder *)responder {
    ++requests;
    direction = self.keyViewSelectionDirection;
    if (nest) {
        nest = NO;
        [self selectKeyViewPrecedingView:(NSView *)responder];
        innerDirection = direction;
        restoredDirection = self.keyViewSelectionDirection;
    }
    return [super makeFirstResponder:responder];
}
@end

static void tab(NSTextField *field, unsigned long flags) {
    NSString *key = flags ? @"\031" : @"\t";
    [field keyDown:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
        modifierFlags:flags timestamp:0 windowNumber:0 context:nil
        characters:key charactersIgnoringModifiers:key isARepeat:NO keyCode:0x30]];
}

int main(void) {
    [NSApplication sharedApplication];
    NSWindow *window = [LoopWindow new];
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
    if (direction != NSDirectSelection) return 12;
    requests = 0;
    tab(first, 0);
    if ([window firstResponder] != last) return 4;
    if (requests != 1 || direction != NSSelectingNext) return 13;
    if (window.keyViewSelectionDirection != NSDirectSelection) return 14;
    tab(last, NSEventModifierFlagShift);
    if ([window firstResponder] != first) return 5;
    if (requests != 2 || direction != NSSelectingPrevious) return 15;
    if (window.keyViewSelectionDirection != NSDirectSelection) return 16;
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
    // Removing the explicit links falls back to the visible order.
    [first setNextKeyView:nil];
    [other setHidden:NO];
    [other setNextKeyView:nil];
    [window selectKeyViewFollowingView:first];
    if ([window firstResponder] != other || direction != NSSelectingNext) return 17;
    [window selectKeyViewPrecedingView:other];
    if ([window firstResponder] != first || direction != NSSelectingPrevious) return 18;
    if (window.keyViewSelectionDirection != NSDirectSelection) return 19;
    nest = YES;
    [window selectKeyViewFollowingView:first];
    if (innerDirection != NSSelectingPrevious || restoredDirection != NSSelectingNext) return 20;
    if (window.keyViewSelectionDirection != NSDirectSelection) return 21;
    return 0;
}
