// Intel macOS, link AppKit with -fblocks. Exercise the local key monitor
// used by the SwiftUI exit command through the AppKit event queue.
#import <AppKit/AppKit.h>

static int calls;

static NSEvent *key(unsigned short code, unsigned long flags) {
    return [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
                       modifierFlags:flags timestamp:1 windowNumber:0 context:nil
                          characters:@"\x1b" charactersIgnoringModifiers:@"\x1b"
                           isARepeat:NO keyCode:code];
}

static NSEvent *nextKey(NSApplication *app) {
    return [app nextEventMatchingMask:NSEventMaskKeyDown untilDate:nil
                               inMode:@"NSDefaultRunLoopMode" dequeue:YES];
}

int main(void) {
    NSApplication *app = [NSApplication sharedApplication];
    id monitor = [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskKeyDown
        handler:^NSEvent *(NSEvent *event) {
            if ([event keyCode] != 53 || [event modifierFlags]) return event;
            ++calls;
            return nil;
        }];
    if (!monitor) return 1;
    NSEvent *escape = key(53, 0);
    NSEvent *shortcut = key(53, NSEventModifierFlagCommand);
    NSEvent *other = key(36, 0);
    [app postEvent:other atStart:YES];
    [app postEvent:shortcut atStart:YES];
    [app postEvent:escape atStart:YES];
    if (nextKey(app) != shortcut || calls != 1) return 2;
    if (nextKey(app) != other || calls != 1) return 3;
    [NSEvent removeMonitor:monitor];
    [app postEvent:escape atStart:YES];
    return nextKey(app) == escape && calls == 1 ? 0 : 4;
}
