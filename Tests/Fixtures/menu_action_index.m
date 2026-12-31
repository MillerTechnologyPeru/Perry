// Intel macOS, link AppKit. A programmatic shortcut selects a menu item by index.
#import <AppKit/AppKit.h>

static id received;
static int calls;
static int sequence;
static id expected;

@interface MenuReceiver : NSObject
- (void)choose:(id)sender;
@end

@implementation MenuReceiver
- (void)willSend:(NSNotification *)note {
    if ([[note userInfo] objectForKey:@"MenuItem"] == expected) sequence = sequence * 10 + 1;
}
- (void)didSend:(NSNotification *)note {
    if ([[note userInfo] objectForKey:@"MenuItem"] == expected) sequence = sequence * 10 + 3;
}
- (void)choose:(id)sender {
    sequence = sequence * 10 + 2;
    received = sender;
    ++calls;
}
@end

int main(void) {
    [NSApplication sharedApplication];
    MenuReceiver *target = [MenuReceiver new];
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@"Splits"];
    [menu setAutoenablesItems:NO];
    [menu addItemWithTitle:@"Header" action:(SEL)0 keyEquivalent:@""];
    NSMenuItem *item = [menu addItemWithTitle:@"Split" action:@selector(choose:) keyEquivalent:@"d"];
    [item setTarget:target];
    expected = item;
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    [center addObserver:target selector:@selector(willSend:) name:NSMenuWillSendActionNotification object:menu];
    [center addObserver:target selector:@selector(didSend:) name:NSMenuDidSendActionNotification object:menu];
    [menu performActionForItemAtIndex:1];
    if (calls != 1 || received != item || sequence != 123) return 1;
    [item setEnabled:NO];
    [menu performActionForItemAtIndex:1];
    [menu performActionForItemAtIndex:0];
    [menu performActionForItemAtIndex:-1];
    [menu performActionForItemAtIndex:2];
    if (calls != 1 || sequence != 123) return 2;
    [item setEnabled:YES];
    [menu performActionForItemAtIndex:1];
    [center removeObserver:target];
    return calls == 2 && received == item && sequence == 123123 ? 0 : 3;
}
