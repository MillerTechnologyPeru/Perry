// Intel macOS. RoboFont uses this factory for its glyph insertion marker.
#import <AppKit/AppKit.h>
#import <objc/runtime.h>

@interface NSShadow (Factory)
+ (instancetype)shadow;
@end

@interface MarkerShadow : NSShadow
@end
@implementation MarkerShadow
@end

int main(void) {
    [NSApplication sharedApplication];
    if (!class_getClassMethod([NSShadow class], @selector(shadow))) return 1;
    NSShadow *a = [NSShadow shadow];
    NSShadow *b = [NSShadow shadow];
    if (!a || !b || a == b || ![b shadowColor]) return 2;
    [a setShadowOffset:NSMakeSize(3, -2)];
    [a setShadowBlurRadius:4.5];
    [a setShadowColor:nil];
    NSSize offset = [a shadowOffset];
    if (offset.width != 3 || offset.height != -2 || [a shadowBlurRadius] != 4.5 || [a shadowColor]) return 3;
    NSSize original = [b shadowOffset];
    if (original.width || original.height || [b shadowBlurRadius] || ![b shadowColor]) return 4;
    if (![[MarkerShadow shadow] isKindOfClass:[MarkerShadow class]]) return 5;
    return 0;
}
