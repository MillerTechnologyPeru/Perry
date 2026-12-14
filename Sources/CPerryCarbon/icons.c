// Icon Services' parts that are Objective-C's: the .icns file a file's icon
// is in, from its bundle, and PlotIconRefInContext, which draws an IconRef's
// family (IconRefs.swift keeps IconRefs) through Core Graphics.

#include "PerryCarbon.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>

enum { invalidIconRefErr = -2580, noSuchIconErr = -2581 };

#if __SIZEOF_POINTER__ == 4
typedef float icon_coord;
#else
typedef double icon_coord;
#endif
typedef struct { icon_coord x, y, width, height; } icon_rect;

OSStatus carbon_PlotIconRefInContext(void *context, const icon_rect *rect, int16_t align, int16_t transform,
                                      const void *label, uint32_t flags, void *icon) CARBON_SYMBOL(PlotIconRefInContext);
OSStatus carbon_PlotIconRefInContext(void *context, const icon_rect *rect, int16_t align, int16_t transform,
                                      const void *label, uint32_t flags, void *icon) {
    (void)align;
    (void)transform;
    (void)label;
    (void)flags;
    uint8_t *bytes = NULL;
    size_t size = 0;
    if (!carbon_icon_ref_icns(icon, &bytes, &size)) return invalidIconRefErr;
    if (!context || !rect) {
        free(bytes);
        return paramErr;
    }
    const char *graphics = "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics";
    void *(*source_from_data)(void *, void *) = carbon_function(graphics, "_CGImageSourceCreateWithData");
    void *(*image_at_index)(void *, size_t, void *) = carbon_function(graphics, "_CGImageSourceCreateImageAtIndex");
    void (*draw_image)(void *, icon_rect, void *) = carbon_function(graphics, "_CGContextDrawImage");
    if (!source_from_data || !image_at_index || !draw_image) {
        free(bytes);
        return unimpErr;
    }
    id data = ((id (*)(id, SEL, const void *, size_t))objc_send)(CLASS("NSData"), SELECTOR("dataWithBytes:length:"), bytes, size);
    free(bytes);
    void *source = data ? source_from_data(data, NULL) : NULL;
    if (!source) return noSuchIconErr;
    void *image = image_at_index(source, 0, NULL);
    ((void (*)(id, SEL))objc_send)(source, SELECTOR("release"));
    if (!image) return noSuchIconErr;
    draw_image(context, *rect, image);
    ((void (*)(id, SEL))objc_send)(image, SELECTOR("release"));
    return noErr;
}

/// The .icns file a file's icon is in: itself, or its bundle's icon file.
bool carbon_icon_path(const char *path, char *out, size_t size) {
    size_t length = strlen(path);
    if (length > 5 && strcmp(path + length - 5, ".icns") == 0) return snprintf(out, size, "%s", path) < (int)size;
    struct stat info;
    if (stat(path, &info) != 0 || !S_ISDIR(info.st_mode)) return false;
    id url = SEND1(CLASS("NSURL"), "fileURLWithPath:", carbon_string(path));
    id bundle = url ? SEND1(CLASS("NSBundle"), "bundleWithURL:", url) : NULL;
    id name = bundle ? SEND1(bundle, "objectForInfoDictionaryKey:", carbon_string("CFBundleIconFile")) : NULL;
    if (!name) return false;
    const char *file = ((const char *(*)(id, SEL))objc_send)(name, SELECTOR("UTF8String"));
    if (!file || !*file) return false;
    bool has_extension = strlen(file) > 5 && strcmp(file + strlen(file) - 5, ".icns") == 0;
    return snprintf(out, size, "%s/Contents/Resources/%s%s", path, file, has_extension ? "" : ".icns") < (int)size;
}
