// Images for HIView's calls, over Core Graphics and AppKit: drawing one the
// right way up in a view's context, a view's own drawn to an image, and what
// AppKit's controls show of them.

#include "PerryCarbon.h"
#include "PerryCarbonViews.h"

#include <string.h>

#define GRAPHICS "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics"
#define CG(result, name, arguments) ((result (*) arguments)carbon_function(GRAPHICS, "_" name))

void carbon_image_draw(void *context, const carbon_hi_rect *bounds, void *image) {
    void (*save)(void *) = CG(void, "CGContextSaveGState", (void *));
    void (*restore)(void *) = CG(void, "CGContextRestoreGState", (void *));
    void (*translate)(void *, CGFloat, CGFloat) = CG(void, "CGContextTranslateCTM", (void *, CGFloat, CGFloat));
    void (*scale)(void *, CGFloat, CGFloat) = CG(void, "CGContextScaleCTM", (void *, CGFloat, CGFloat));
    void (*draw)(void *, NSRect, void *) = CG(void, "CGContextDrawImage", (void *, NSRect, void *));
    if (!save || !restore || !translate || !scale || !draw) return;
    save(context);
    translate(context, bounds->origin.x, bounds->origin.y + bounds->size.height);
    scale(context, 1, -1);
    draw(context, (NSRect){{0, 0}, {bounds->size.width, bounds->size.height}}, image);
    restore(context);
}

/// A bitmap of 32-bit pixels with alpha, from its bottom left.
static void *bitmap(size_t width, size_t height) {
    void *(*space)(void) = CG(void *, "CGColorSpaceCreateDeviceRGB", (void));
    void (*forget)(void *) = CG(void, "CGColorSpaceRelease", (void *));
    void *(*create)(void *, size_t, size_t, size_t, size_t, void *, uint32_t) =
        CG(void *, "CGBitmapContextCreate", (void *, size_t, size_t, size_t, size_t, void *, uint32_t));
    if (!space || !forget || !create) return NULL;
    void *colors = space(), *context = create(NULL, width, height, 8, width * 4, colors, 1);   // kCGImageAlphaPremultipliedLast
    forget(colors);
    return context;
}

void *carbon_image_context(int width, int height) {
    void *context = bitmap((size_t)width, (size_t)height);
    void (*translate)(void *, CGFloat, CGFloat) = CG(void, "CGContextTranslateCTM", (void *, CGFloat, CGFloat));
    void (*scale)(void *, CGFloat, CGFloat) = CG(void, "CGContextScaleCTM", (void *, CGFloat, CGFloat));
    if (!context || !translate || !scale) return NULL;
    translate(context, 0, height);
    scale(context, 1, -1);
    return context;
}

void *carbon_image_finish(void *context) {
    void *(*image)(void *) = CG(void *, "CGBitmapContextCreateImage", (void *));
    void (*release)(void *) = CG(void, "CGContextRelease", (void *));
    void *made = image ? image(context) : NULL;
    if (release) release(context);
    return made;
}

void *carbon_image_transformed(void *image, bool disabled, bool selected) {
    size_t (*width)(void *) = CG(size_t, "CGImageGetWidth", (void *)), (*height)(void *) = CG(size_t, "CGImageGetHeight", (void *));
    void (*alpha)(void *, CGFloat) = CG(void, "CGContextSetAlpha", (void *, CGFloat));
    void (*blend)(void *, int32_t) = CG(void, "CGContextSetBlendMode", (void *, int32_t));
    void (*color)(void *, CGFloat, CGFloat, CGFloat, CGFloat) = CG(void, "CGContextSetRGBFillColor", (void *, CGFloat, CGFloat, CGFloat, CGFloat));
    void (*fill)(void *, NSRect) = CG(void, "CGContextFillRect", (void *, NSRect));
    void (*draw)(void *, NSRect, void *) = CG(void, "CGContextDrawImage", (void *, NSRect, void *));
    if (!width || !height || !draw) return NULL;
    NSRect all = {{0, 0}, {width(image), height(image)}};
    void *context = bitmap(width(image), height(image));
    if (!context) return NULL;
    if (disabled && alpha) alpha(context, 0.5);
    draw(context, all, image);
    if (selected && blend && color && fill) {
        blend(context, 20);   // kCGBlendModeSourceAtop: only over the image
        color(context, 0, 0, 0, 0.5);
        fill(context, all);
    }
    return carbon_image_finish(context);
}

OSStatus carbon_PlotIconRefInContext(void *context, const void *rect, int16_t align, int16_t transform,
                                      const void *label, uint32_t flags, void *icon) CARBON_SYMBOL(PlotIconRefInContext);

void *carbon_image_from_icon(void *icon, int size) {
    void *context = icon && size > 0 ? bitmap((size_t)size, (size_t)size) : NULL;
    if (!context) return NULL;
    carbon_hi_rect all = {{0, 0}, {size, size}};
    carbon_PlotIconRefInContext(context, &all, 0, 0, NULL, 0, icon);
    return carbon_image_finish(context);
}

void *carbon_image_from_nsimage(id image) {
    return ((void *(*)(id, SEL, NSRect *, id, id))objc_send)(image, SELECTOR("CGImageForProposedRect:context:hints:"), NULL, NULL, NULL);
}

void carbon_control_draw_image(ControlRef control, void *context, const Rect *bounds) {
    if (!control->view || control->isRoot || bounds->right <= bounds->left || bounds->bottom <= bounds->top) return;
    NSRect all = {{0, 0}, {bounds->right - bounds->left, bounds->bottom - bounds->top}};
    id picture = ((id (*)(id, SEL, NSRect))objc_send)(control->view, SELECTOR("bitmapImageRepForCachingDisplayInRect:"), all);
    if (!picture) return;
    ((void (*)(id, SEL, NSRect, id))objc_send)(control->view, SELECTOR("cacheDisplayInRect:toBitmapImageRep:"), all, picture);
    void *image = SEND(picture, "CGImage");
    carbon_hi_rect place = {{bounds->left, bounds->top}, {all.size.width, all.size.height}};
    if (image) carbon_image_draw(context, &place, image);
}

// MARK: - What AppKit's controls show

bool carbon_control_set_flush(ControlRef control, int alignment, int truncation) {
    if (!control->view || control->isRoot) return false;
    id cell = ((signed char (*)(id, SEL, SEL))objc_send)(control->view, SELECTOR("respondsToSelector:"), SELECTOR("cell"))
        ? SEND(control->view, "cell") : NULL;
    if (!cell) return false;
    // Leading, center and trailing are NSTextAlignment's left, center (2
    // where Carbon runs) and right (1).
    static const unsigned long alignments[] = {0, 2, 1};
    if (alignment >= 0 && alignment < 3)
        ((void (*)(id, SEL, unsigned long))objc_send)(cell, SELECTOR("setAlignment:"), alignments[alignment]);
    // None, middle, end and default are NSLineBreakMode's clipping, middle,
    // tail and wrapping.
    static const unsigned long breaks[] = {2, 5, 4, 0};
    if (truncation >= 0 && truncation < 4)
        ((void (*)(id, SEL, unsigned long))objc_send)(cell, SELECTOR("setLineBreakMode:"), breaks[truncation]);
    return true;
}

bool carbon_control_set_font(ControlRef control, void *font) {
    if (!font || !control->view || control->isRoot ||
        !((signed char (*)(id, SEL, SEL))objc_send)(control->view, SELECTOR("respondsToSelector:"), SELECTOR("setFont:"))) return false;
    SEND1(control->view, "setFont:", font);   // a CTFont is an NSFont
    return true;
}


bool carbon_control_set_image(ControlRef control, void *image, bool isNSImage) {
    if (!control->view || control->isRoot) return false;
    if (control->kind == 0x696d6167) {   // 'imag'
        carbon_image_view_show(control, isNSImage && image ? carbon_image_from_nsimage(image) : image);
        return true;
    }
    id picture = isNSImage ? image : NULL;
    if (image && !isNSImage) {
        picture = ((id (*)(id, SEL, void *, NSSize))objc_send)(SEND(CLASS("NSImage"), "alloc"), SELECTOR("initWithCGImage:size:"), image, (NSSize){0, 0});
        picture = SEND(picture, "autorelease");
    }
    SEND1(control->view, "setImage:", picture);
    return true;
}
