// A bridge should only see draggingEnded: on destinations that implement it.
#import <AppKit/AppKit.h>
#import <objc/runtime.h>

static int ended;
@interface DragDestination : NSView
@end

@implementation DragDestination
- (void)draggingEnded:(id<NSDraggingInfo>)sender {
    ended++;
}
@end

int main(void) {
    [NSApplication sharedApplication];
    SEL finish = @selector(draggingEnded:);
    if (class_getInstanceMethod([NSView class], finish)) return 1;
    if (!class_getInstanceMethod([NSView class], @selector(concludeDragOperation:))) return 2;
    if (!class_getInstanceMethod([DragDestination class], finish)) return 3;
    DragDestination *destination = [[DragDestination alloc] initWithFrame:NSMakeRect(0, 0, 40, 40)];
    [destination draggingEnded:nil];
    return ended == 1 ? 0 : 4;
}
