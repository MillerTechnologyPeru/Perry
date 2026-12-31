// Intel macOS, link AppKit. A nested form row sits outside the visible area.
#import <AppKit/AppKit.h>

static int scrollCount;
static int suppressScroll;
@interface FormClip : NSClipView
@end
@implementation FormClip
- (void)scrollToPoint:(NSPoint)point {
    scrollCount++;
    if (!suppressScroll) [super scrollToPoint:point];
}
@end

int main(void) {
    [NSApplication sharedApplication];
    NSWindow *window = [NSWindow new];
    NSClipView *clip = [[FormClip alloc] initWithFrame:NSMakeRect(0, 0, 200, 100)];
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
    if ([clip bounds].origin.y != 130) return 6;
    if (![document scrollRectToVisible:NSMakeRect(0, 399, 1, 1)]) return 7;
    if ([clip bounds].origin.y != 300) return 8;
    // Already at the document limit. A request beyond it cannot move the clip.
    int before = scrollCount;
    if ([document scrollRectToVisible:NSMakeRect(0, 410, 1, 1)]) return 9;
    if (scrollCount != before) return 10;
    if (before < 4) return 11;
    suppressScroll = 1;
    if ([field scrollRectToVisible:[field bounds]]) return 12;
    return scrollCount == before + 1 && [clip bounds].origin.y == 300 ? 0 : 13;
}
