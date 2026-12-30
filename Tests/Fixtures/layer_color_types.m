#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

static int colorType(Method method, int output) {
    if (!method) return 0;
    char type[40] = {0};
    if (output) method_getReturnType(method, type, sizeof(type));
    else method_getArgumentType(method, 2, type, sizeof(type));
    const char expected[] = "^{CGColor=}";
    for (unsigned i = 0; i < sizeof(expected); ++i)
        if (type[i] != expected[i]) return 0;
    return 1;
}

int main(void) {
    [NSApplication sharedApplication];
    Class classes[] = { [CALayer class], [CALayer class], [CALayer class],
                        [CAShapeLayer class], [CAShapeLayer class], [CATextLayer class] };
    SEL getters[] = { @selector(backgroundColor), @selector(borderColor), @selector(shadowColor),
                      @selector(fillColor), @selector(strokeColor), @selector(foregroundColor) };
    SEL setters[] = { @selector(setBackgroundColor:), @selector(setBorderColor:), @selector(setShadowColor:),
                      @selector(setFillColor:), @selector(setStrokeColor:), @selector(setForegroundColor:) };
    for (int i = 0; i < 6; ++i) {
        if (!colorType(class_getInstanceMethod(classes[i], getters[i]), 1)) return 1;
        if (!colorType(class_getInstanceMethod(classes[i], setters[i]), 0)) return 2;
    }

    CAShapeLayer *shape = [CAShapeLayer layer];
    CATextLayer *text = [CATextLayer layer];
    CGColorRef color = [[NSColor redColor] CGColor];
    if (!color) return 3;
    [shape setBackgroundColor:color];
    [shape setFillColor:color];
    [shape setStrokeColor:color];
    [text setForegroundColor:color];
    if ([shape backgroundColor] != color || [shape fillColor] != color) return 4;
    if ([shape strokeColor] != color || [text foregroundColor] != color) return 5;
    [shape setFillColor:NULL];
    if ([shape fillColor] || [shape strokeColor] != color) return 6;
    return 0;
}
