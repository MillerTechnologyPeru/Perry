// Intel macOS. A bridge inspects the event handler signature before calling it.
#import <AppKit/AppKit.h>
#import <objc/runtime.h>

@interface NSWindow (DocumentLookup)
- (id)document;
@end

int main(void) {
    [NSApplication sharedApplication];
    Method method = class_getInstanceMethod([NSAppleEventManager class],
        @selector(setEventHandler:andSelector:forEventClass:andEventID:));
    if (!method) return 1;
    char type[16] = {0};
    method_getArgumentType(method, 2, type, sizeof(type));
    if (type[0] != '@') return 2;
    method_getArgumentType(method, 3, type, sizeof(type));
    if (type[0] != ':') return 3;

    NSWindow *window = [NSWindow new];
    if (![window respondsToSelector:@selector(document)] || [window document]) return 4;
    NSWindowController *controller = [[NSWindowController alloc] initWithWindow:window];
    if ([window document]) return 5;
    NSDocument *document = [NSDocument new];
    [controller setDocument:document];
    if ([window document] != document) return 6;
    [controller setDocument:nil];
    return [window document] ? 7 : 0;
}
