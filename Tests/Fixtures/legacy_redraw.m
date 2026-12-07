// Views that mark themselves for display while they draw, one with
// -setNeedsDisplay: and one, a button, by taking a new image, as Xcode 2.5's
// toolbar buttons do. macOS draws each once, and again only when something
// else marks it.
#include "darwin.h"

typedef struct objc_class *Class;
typedef struct objc_selector *SEL;
typedef signed char BOOL;
typedef float CGFloat;
typedef struct { CGFloat x, y; } NSPoint;
typedef struct { CGFloat width, height; } NSSize;
typedef struct { NSPoint origin; NSSize size; } NSRect;

void exit(int);

@interface NSObject { Class isa; }
+ (id)alloc;
- (id)init;
- (id)autorelease;
- (void)release;
- (void)performSelector:(SEL)selector withObject:(id)object afterDelay:(double)delay;
@end

@interface NSAutoreleasePool : NSObject
@end

@interface NSImage : NSObject
- (id)initWithSize:(NSSize)size;
@end

@interface NSView : NSObject
- (id)initWithFrame:(NSRect)frame;
- (NSRect)bounds;
- (void)addSubview:(NSView *)view;
- (void)setNeedsDisplay:(BOOL)flag;
- (void)drawRect:(NSRect)rect;
@end

@interface NSButton : NSView
- (void)setImage:(NSImage *)image;
@end

@interface NSWindow : NSObject
- (id)initWithContentRect:(NSRect)rect styleMask:(unsigned)style backing:(unsigned)backing defer:(BOOL)defer;
- (NSView *)contentView;
- (void)makeKeyAndOrderFront:(id)sender;
@end

@interface NSApplication : NSObject
+ (NSApplication *)sharedApplication;
- (void)setDelegate:(id)delegate;
- (void)run;
@end

static int markerDraws, buttonDraws;

@interface SelfMarking : NSView
@end

@implementation SelfMarking
- (void)drawRect:(NSRect)rect {
    markerDraws++;
    [self setNeedsDisplay:1];
}
@end

@interface Pictured : NSButton
@end

@implementation Pictured
- (void)drawRect:(NSRect)rect {
    buttonDraws++;
    [self setImage:[[[NSImage alloc] initWithSize:[self bounds].size] autorelease]];
    [super drawRect:rect];
}
@end

@interface Delegate : NSObject { id window; SelfMarking *marker; Pictured *button; }
@end

@implementation Delegate
- (void)applicationDidFinishLaunching:(id)note {
    NSRect content = { { 40, 50 }, { 200, 100 } };
    NSRect left = { { 0, 0 }, { 60, 32 } }, right = { { 100, 0 }, { 60, 32 } };
    window = [[NSWindow alloc] initWithContentRect:content styleMask:15 backing:2 defer:0];
    marker = [[SelfMarking alloc] initWithFrame:left];
    button = [[Pictured alloc] initWithFrame:right];
    [[window contentView] addSubview:marker];
    [[window contentView] addSubview:button];
    [window makeKeyAndOrderFront:(id)0];
    [self performSelector:@selector(markAgain) withObject:(id)0 afterDelay:1.5];
}
- (void)markAgain {
    printf("drawn %d %d\n", markerDraws, buttonDraws);
    [marker setNeedsDisplay:1];
    [button setNeedsDisplay:1];
    [self performSelector:@selector(finish) withObject:(id)0 afterDelay:1.5];
}
- (void)finish {
    printf("marked again %d %d\n", markerDraws, buttonDraws);
    fflush((void *)0);
    exit(0);
}
@end

int main(void) {
    id pool = [[NSAutoreleasePool alloc] init];
    NSApplication *app = [NSApplication sharedApplication];
    [app setDelegate:[[Delegate alloc] init]];
    [app run];
    printf("run returned\n");
    [pool release];
    return 1;
}
