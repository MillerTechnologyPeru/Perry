// Intel macOS. Exercise the AppKit viewport used by SwiftUI.ScrollView.
#import <AppKit/AppKit.h>

@interface FlippedDocument : NSView
@end
@implementation FlippedDocument
- (BOOL)isFlipped { return YES; }
@end

int main(void) {
    [NSApplication sharedApplication];
    NSScrollView *view = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 240, 160)];
    [view setDrawsBackground:NO];
    NSView *document = [[FlippedDocument alloc] initWithFrame:NSMakeRect(0, 0, 0, 0)];
    [view setDocumentView:document];
    [view setHasVerticalScroller:YES];
    NSSize viewport = [view contentSize];
    if (viewport.width <= 0 || viewport.height <= 0) return 1;
    [document setFrameSize:NSMakeSize(viewport.width, 480)];
    NSClipView *clip = [view contentView];
    NSRect target = [clip bounds];
    target.origin.x = 50;
    target.origin.y = 120;
    target = [clip constrainBoundsRect:target];
    [clip scrollToPoint:NSMakePoint(target.origin.x, target.origin.y)];
    if ([clip bounds].origin.x != 0 || [clip bounds].origin.y != 120) return 2;

    // Hidden indicators should still allow scrolling on both axes.
    [view setHasVerticalScroller:NO];
    [view setFrameSize:NSMakeSize(300, 200)];
    [document setFrameSize:NSMakeSize(600, 480)];
    [clip scrollToPoint:NSMakePoint(80, 180)];
    if ([clip bounds].origin.x != 80 || [clip bounds].origin.y != 180) return 3;
    [clip scrollToPoint:NSMakePoint(0, 0)];
    return [clip bounds].origin.x == 0 && [clip bounds].origin.y == 0 ? 0 : 4;
}
