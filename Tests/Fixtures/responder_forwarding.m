// Intel macOS, link AppKit. Event forwarding must follow nextResponder
// overrides, including changes made between consecutive events.
#import <AppKit/AppKit.h>

static NSResponder *destination, *received;
static int wheels, clicks;
static NSEvent *receivedKey;

@interface Router : NSResponder
@end
@implementation Router
- (NSResponder *)nextResponder { return destination; }
@end

@interface Sink : NSResponder
@end
@implementation Sink
- (void)scrollWheel:(NSEvent *)event { received = self; wheels++; }
- (void)keyDown:(NSEvent *)event { received = self; receivedKey = event; }
- (void)mouseDown:(NSEvent *)event { received = self; clicks++; }
@end

int main(void) {
    [NSApplication sharedApplication];
    NSResponder *router = [Router new];
    NSResponder *stored = [Sink new];
    NSResponder *alternate = [Sink new];
    [router setNextResponder:stored];
    destination = alternate;
    [router scrollWheel:nil];
    if (received != alternate || wheels != 1) return 1;
    destination = stored;
    [router mouseDown:nil];
    if (received != stored || clicks != 1) return 2;
    destination = nil;
    [router scrollWheel:nil];
    if (wheels != 1) return 3;
    destination = router;
    [router mouseDown:nil];
    if (clicks != 1) return 4;
    NSEvent *key = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSMakePoint(0, 0)
        modifierFlags:0 timestamp:0 windowNumber:0 context:nil characters:@"a"
        charactersIgnoringModifiers:@"a" isARepeat:NO keyCode:0];
    NSResponder *first = [NSResponder new];
    [first setNextResponder:router];
    destination = alternate;
    [first keyDown:key];
    if (!key || receivedKey != key || received != alternate) return 5;
    return 0;
}
