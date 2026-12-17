// Layers whose geometry is flipped: where their sublayers are, what is hit at
// a point and how they draw, under plain layers and each other.
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>

static CALayer *layer(NSString *name, CGRect frame, BOOL flipped, CALayer *superlayer) {
    CALayer *layer = [CALayer layer];
    layer.name = name;
    layer.frame = frame;
    layer.geometryFlipped = flipped;
    [superlayer addSublayer:layer];
    return layer;
}

static void fill(CALayer *layer, CGFloat red, CGFloat green, CGFloat blue) {
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGColorRef color = CGColorCreate(space, (CGFloat[]){red, green, blue, 1});
    layer.backgroundColor = color;
    CGColorRelease(color);
    CGColorSpaceRelease(space);
}

static void point(CALayer *from, CGPoint point, CALayer *to) {
    CGPoint there = [from convertPoint:point toLayer:to], back = [from convertPoint:there fromLayer:to];
    printf("%s (%g, %g) in %s: (%g, %g), back (%g, %g)\n", from.name.UTF8String, point.x, point.y, to.name.UTF8String,
           there.x, there.y, back.x, back.y);
}

static void rect(CALayer *from, CGRect rect, CALayer *to) {
    CGRect there = [from convertRect:rect toLayer:to];
    printf("%s rect in %s: (%g, %g, %g, %g)\n", from.name.UTF8String, to.name.UTF8String,
           there.origin.x, there.origin.y, there.size.width, there.size.height);
}

// One letter for each ten points of the layer, by its color, from the top.
static void draw(CALayer *layer) {
    size_t width = layer.bounds.size.width, height = layer.bounds.size.height;
    unsigned char *pixels = calloc(width * height, 4);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixels, width, height, 8, width * 4, space,
                                                 (CGBitmapInfo)kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    [layer renderInContext:context];
    printf("%s drawn:\n", layer.name.UTF8String);
    for (size_t y = 5; y < height; y += 10) {
        for (size_t x = 5; x < width; x += 10) {
            const unsigned char *pixel = pixels + (y * width + x) * 4;
            int bits = (pixel[0] > 127) | (pixel[1] > 127) << 1 | (pixel[2] > 127) << 2;
            putchar(pixel[3] < 128 ? '.' : "krgybmcw"[bits]);
        }
        putchar('\n');
    }
    CGContextRelease(context);
    CGColorSpaceRelease(space);
    free(pixels);
}

int main(void) {
    @autoreleasepool {
        [CATransaction setDisableActions:YES];
        CALayer *root = layer(@"root", CGRectMake(0, 0, 100, 100), NO, nil);
        CALayer *flipped = layer(@"flipped", CGRectMake(10, 20, 80, 60), YES, root);
        CALayer *inner = layer(@"inner", CGRectMake(10, 10, 40, 20), NO, flipped);
        CALayer *twice = layer(@"twice", CGRectMake(0, 10, 30, 10), YES, inner);
        CALayer *deepest = layer(@"deepest", CGRectMake(0, 0, 10, 10), NO, twice);
        printf("flags %d %d %d %d\n", root.geometryFlipped, flipped.geometryFlipped, inner.geometryFlipped, twice.geometryFlipped);

        for (CALayer *from in @[ flipped, inner, twice, deepest ]) {
            point(from, CGPointMake(3, 4), root);
            rect(from, CGRectMake(1, 2, 3, 4), root);
        }
        point(deepest, CGPointMake(3, 4), inner);
        point(inner, CGPointMake(3, 4), flipped);
        point(twice, CGPointMake(3, 4), flipped);

        for (int y = 5; y < 100; y += 10) printf("at (25, %d): %s\n", y, [root hitTest:CGPointMake(25, y)].name.UTF8String);

        fill(flipped, 1, 1, 1);
        fill(inner, 1, 0, 0);
        fill(twice, 0, 1, 0);
        fill(deepest, 0, 0, 1);
        draw(root);

        // Bounds that don't start at zero, and a layer turned around.
        flipped.bounds = CGRectMake(5, 10, 80, 60);
        point(inner, CGPointMake(3, 4), root);
        draw(root);
        flipped.bounds = CGRectMake(0, 0, 80, 60);
        flipped.affineTransform = CGAffineTransformMakeScale(1, -1);
        point(inner, CGPointMake(3, 4), root);
        draw(root);

        // Turned off, it is as if never set.
        flipped.affineTransform = CGAffineTransformIdentity;
        flipped.geometryFlipped = NO;
        twice.geometryFlipped = NO;
        point(deepest, CGPointMake(3, 4), root);
        draw(root);
    }
    return 0;
}
