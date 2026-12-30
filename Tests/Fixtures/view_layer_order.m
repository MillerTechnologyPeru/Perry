// Intel macOS, link AppKit and QuartzCore.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>

int main(void) {
    [NSApplication sharedApplication];
    NSView *row = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 284, 34)];
    [row setWantsLayer:YES];
    CALayer *background = [CALayer layer];
    [[row layer] addSublayer:background];

    NSView *editor = [[NSView alloc] initWithFrame:[row frame]];
    [row addSubview:editor];
    NSArray *layers = [[row layer] sublayers];
    if ([layers count] != 2 || [layers objectAtIndex:0] != background ||
        [layers objectAtIndex:1] != [editor layer]) return 1;

    NSView *placeholder = [[NSView alloc] initWithFrame:[row frame]];
    [row addSubview:placeholder positioned:NSWindowBelow relativeTo:editor];
    layers = [[row layer] sublayers];
    if ([layers count] != 3 || [layers objectAtIndex:0] != background ||
        [layers objectAtIndex:1] != [placeholder layer] ||
        [layers objectAtIndex:2] != [editor layer]) return 2;

    [row addSubview:placeholder];
    layers = [[row layer] sublayers];
    if ([layers count] != 3 || [layers objectAtIndex:0] != background ||
        [layers objectAtIndex:1] != [editor layer] ||
        [layers objectAtIndex:2] != [placeholder layer]) return 3;
    return 0;
}
