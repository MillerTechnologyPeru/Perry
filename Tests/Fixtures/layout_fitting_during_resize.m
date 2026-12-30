// Intel macOS, link AppKit. A resize callback measures a separate row template.
#import <AppKit/AppKit.h>

static NSView *cell;
static CGFloat measured;
@interface Container : NSView
@end
@implementation Container
- (void)setFrame:(NSRect)frame {
    [super setFrame:frame];
    measured = [cell fittingSize].height;
}
@end

int main(void) {
    [NSApplication sharedApplication];
    cell = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 100, 999)];
    NSView *label = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 80, 20)];
    [label setTranslatesAutoresizingMaskIntoConstraints:NO];
    [cell addSubview:label];
    [[[label topAnchor] constraintEqualToAnchor:[cell topAnchor]] setActive:YES];
    [[[label bottomAnchor] constraintEqualToAnchor:[cell bottomAnchor]] setActive:YES];
    [[[label heightAnchor] constraintEqualToConstant:23] setActive:YES];
    if ([cell fittingSize].height != 23) return 1;

    NSView *parent = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 240, 180)];
    Container *view = [[Container alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)];
    [view setTranslatesAutoresizingMaskIntoConstraints:NO];
    [parent addSubview:view];
    [[[view leadingAnchor] constraintEqualToAnchor:[parent leadingAnchor]] setActive:YES];
    [[[view widthAnchor] constraintEqualToConstant:177] setActive:YES];
    measured = 0;
    [parent setNeedsLayout:YES];
    [parent layoutSubtreeIfNeeded];
    if ([view frame].size.width != 177) return 2;
    if (measured == 0) return 4;
    return measured == 23 ? 0 : 3;
}
