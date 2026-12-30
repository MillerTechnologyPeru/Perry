// Intel macOS. Older programs allocate NSText directly for status labels.
#import <AppKit/AppKit.h>

@interface StatusTextView : NSTextView
@end
@implementation StatusTextView
@end

int main(void) {
    [NSApplication sharedApplication];
    NSRect frame = NSMakeRect(10, 20, 360, 24);
    NSText *label = [[NSText alloc] initWithFrame:frame];
    [label setEditable:NO];
    [label setString:@"Checking for updates"];
    if (![[label string] isEqualToString:@"Checking for updates"] || [label isEditable])
        return 1;
    [label setString:@"Update complete"];
    if (![[label string] isEqualToString:@"Update complete"] || [label frame].size.width != 360)
        return 2;
    StatusTextView *custom = [[StatusTextView alloc] initWithFrame:frame];
    if (![custom isKindOfClass:[StatusTextView class]])
        return 3;
    [custom setString:@"Custom"];
    return [[custom string] isEqualToString:@"Custom"] ? 0 : 4;
}
