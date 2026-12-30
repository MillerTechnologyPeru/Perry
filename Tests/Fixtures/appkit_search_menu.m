// Attaching a template reserves room for the menu indicator without
// moving the cancel button or replacing the query.
#import <AppKit/AppKit.h>

static int selections;

@interface SearchTarget : NSObject
@end
@implementation SearchTarget
- (void)choose:(NSMenuItem *)sender { selections += [sender tag]; }
@end

static void postKey(NSWindow *window, NSString *text, unsigned short code) {
    NSEvent *key = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
                               modifierFlags:0 timestamp:0 windowNumber:[window windowNumber]
                                     context:nil characters:text charactersIgnoringModifiers:text
                                   isARepeat:NO keyCode:code];
    [[NSApplication sharedApplication] postEvent:key atStart:NO];
}

int main(void) {
    [NSApplication sharedApplication];
    NSSearchField *field = [[NSSearchField alloc] initWithFrame:NSMakeRect(0, 0, 180, 22)];
    [field setStringValue:@"probe"];
    NSRect button = [field searchButtonBounds];
    NSRect text = [field searchTextBounds];
    NSRect cancel = [field cancelButtonBounds];
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@"Search"];
    NSMenuItem *item = [menu addItemWithTitle:@"Case Sensitive" action:NULL keyEquivalent:@""];
    // Sloth binds search option checkmarks to numeric preferences.
    NSMenuItem *model = [NSMenuItem new];
    [model setTag:1];
    [item bind:@"value" toObject:model withKeyPath:@"tag" options:nil];
    if ([item state] != 1) return 8;
    [model setTag:-1];
    if ([item state] != -1) return 9;
    [model setTag:0];
    if ([item state] != 0) return 10;
    [item unbind:@"value"];
    [model setTag:1];
    if ([item state] != 0) return 11;
    [field setSearchMenuTemplate:menu];
    NSRect expanded = [field searchButtonBounds];
    NSRect inset = [field searchTextBounds];
    if (expanded.size.width <= button.size.width || inset.origin.x <= text.origin.x) return 1;
    if (NSMaxX(expanded) > inset.origin.x || NSMaxX(inset) > cancel.origin.x) return 2;
    if ([field cancelButtonBounds].origin.x != cancel.origin.x) return 3;
    // As in Sloth's nib, connect the item after assigning the template.
    SearchTarget *target = [SearchTarget new];
    [item setAction:@selector(choose:)];
    [item setTag:3];
    [item setTarget:target];
    [[field cell] awakeFromNib];
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 300, 200)
                                                  styleMask:0 backing:NSBackingStoreBuffered defer:NO];
    [[window contentView] addSubview:field];
    [window makeKeyAndOrderFront:nil];
    NSEvent *click = [NSEvent mouseEventWithType:NSEventTypeLeftMouseDown location:NSMakePoint(12, 11)
                                   modifierFlags:0 timestamp:0 windowNumber:[window windowNumber]
                                         context:nil eventNumber:1 clickCount:1 pressure:1];
    postKey(window, @"\uF701", 125);
    postKey(window, @"\r", 36);
    [field mouseDown:click];
    if (selections != 3) return 4;
    [field setSearchMenuTemplate:nil];
    if ([field searchButtonBounds].size.width != button.size.width) return 5;
    if ([field searchTextBounds].origin.x != text.origin.x) return 6;
    return [[field stringValue] isEqualToString:@"probe"] ? 0 : 7;
}
