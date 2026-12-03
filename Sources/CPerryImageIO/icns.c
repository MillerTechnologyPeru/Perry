// Apple's icon files (ICNS): the PNG entries, and the 16 to 128 pixel RGB
// entries with their 8-bit masks. JPEG 2000, ARGB and the indexed entries of
// before Mac OS 8.5 are not read.

#include "CPerryImageIO.h"

#include <stdlib.h>
#include <string.h>

static uint32_t be32(const uint8_t *p) { return (uint32_t)p[0] << 24 | (uint32_t)p[1] << 16 | (uint32_t)p[2] << 8 | p[3]; }

/// The entry of a type, and its length without its header; NULL when there
/// is none.
static const uint8_t *entry(const uint8_t *data, size_t size, const char *type, size_t *length) {
    for (size_t at = 8; size - at >= 8;) {
        uint32_t total = be32(data + at + 4);
        if (total < 8 || total > size - at) break;
        if (!memcmp(data + at, type, 4)) { *length = total - 8; return data + at + 8; }
        at += total;
    }
    return NULL;
}

/// Red, green and blue in turn, each run-length packed: a byte of 128 or more
/// repeats the next one (byte - 125) times, a smaller one has (byte + 1)
/// bytes follow as they are.
static int unpack(const uint8_t *in, size_t size, uint8_t *rgba, size_t pixels) {
    size_t at = 0;
    for (int channel = 0; channel < 3; channel++) {
        for (size_t pixel = 0; pixel < pixels;) {
            if (at >= size) return 0;
            uint8_t code = in[at++];
            size_t run = code & 0x80 ? (size_t)code - 125 : (size_t)code + 1;
            if (run > pixels - pixel || at >= size || (!(code & 0x80) && run > size - at)) return 0;
            for (size_t i = 0; i < run; i++, pixel++) rgba[pixel * 4 + channel] = code & 0x80 ? in[at] : in[at + i];
            at += code & 0x80 ? 1 : run;
        }
    }
    return 1;
}

/// A square RGB entry with its mask, as straight RGBA.
static uint8_t *rgb_icon(const uint8_t *data, size_t size, const char *type, const char *mask_type, int side) {
    size_t length = 0, mask_length = 0, pixels = (size_t)side * side;
    const uint8_t *rgb = entry(data, size, type, &length);
    if (!rgb) return NULL;
    const uint8_t *mask = entry(data, size, mask_type, &mask_length);
    // it32's data follows four zero bytes.
    if (side == 128 && length >= 4) { rgb += 4; length -= 4; }
    uint8_t *rgba = malloc(pixels * 4);
    if (!rgba) return NULL;
    if (length == pixels * 4) {
        // Not packed: a byte unused before each pixel's colors.
        for (size_t i = 0; i < pixels; i++) memcpy(rgba + i * 4, rgb + i * 4 + 1, 3);
    } else if (!unpack(rgb, length, rgba, pixels)) {
        free(rgba);
        return NULL;
    }
    for (size_t i = 0; i < pixels; i++) rgba[i * 4 + 3] = mask && mask_length >= pixels ? mask[i] : 0xff;
    return rgba;
}

/// The frames largest first, so that the first is the best there is.
static int larger_first(const void *a, const void *b) { return ((const perry_frame *)b)->width - ((const perry_frame *)a)->width; }

int perry_icns_decode(const uint8_t *data, size_t size, perry_decoded *out) {
    memset(out, 0, sizeof(*out));
    if (size < 16 || memcmp(data, "icns", 4) != 0) return 0;
    size_t entries = 0;
    for (size_t at = 8; size - at >= 8; entries++) {
        uint32_t total = be32(data + at + 4);
        if (total < 8 || total > size - at) break;
        at += total;
    }
    out->frames = calloc(entries + 4, sizeof(perry_frame));
    if (!out->frames) return 0;

    for (size_t at = 8, i = 0; i < entries; i++) {
        uint32_t total = be32(data + at + 4);
        const uint8_t *image = data + at + 8;
        size_t length = total - 8;
        at += total;
        if (length < 8 || memcmp(image, "\x89PNG\r\n\x1a\n", 8) != 0) continue;
        perry_decoded png;
        if (!perry_png_decode(image, length, &png)) continue;
        out->frames[out->count++] = png.frames[0];
        free(png.frames);
    }

    static const struct { const char *type, *mask; int side; } kinds[] = {
        {"it32", "t8mk", 128}, {"ih32", "h8mk", 48}, {"il32", "l8mk", 32}, {"is32", "s8mk", 16}};
    for (size_t k = 0; k < sizeof(kinds) / sizeof(*kinds); k++) {
        uint8_t *rgba = rgb_icon(data, size, kinds[k].type, kinds[k].mask, kinds[k].side);
        if (rgba) out->frames[out->count++] = (perry_frame){rgba, kinds[k].side, kinds[k].side, 0};
    }

    if (out->count == 0) { free(out->frames); out->frames = NULL; return 0; }
    qsort(out->frames, (size_t)out->count, sizeof(perry_frame), larger_first);
    out->has_alpha = 1;
    out->components = 3;
    out->depth = 8;
    out->orientation = 1;
    out->loop_count = -1;
    out->dpi_x = out->dpi_y = 72;
    return 1;
}
