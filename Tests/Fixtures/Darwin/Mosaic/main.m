// vImage's packed and sub-byte conversions: ARGB1555 and RGB565 in both
// directions, and 1-, 2- and 4-bit planar widened to 8 bits. Prints a
// checksum of every result over all channel values, and a few pixels.
#import <Foundation/Foundation.h>
#import <Accelerate/Accelerate.h>

static void report(const char *name, const uint8_t *bytes, size_t length, size_t shown) {
    uint32_t hash = 2166136261u;
    for (size_t i = 0; i < length; i++) hash = (hash ^ bytes[i]) * 16777619u;
    printf("%s %08x", name, hash);
    for (size_t i = 0; i < shown && i < length; i++) printf(" %02x", bytes[i]);
    printf("\n");
}

// Every 16-bit word, so each 5- and 6-bit field takes every value.
static void words(void) {
    static uint16_t source[65536];
    for (int i = 0; i < 65536; i++) source[i] = (uint16_t)i;
    vImage_Buffer src = {source, 1, 65536, 131072};

    static uint8_t out[65536 * 4];
    vImage_Buffer dest = {out, 1, 65536, 65536 * 4};
    vImage_Error error = vImageConvert_ARGB1555toARGB8888(&src, &dest, kvImageNoFlags);
    printf("1555 to 8888 error %ld\n", (long)error);
    report("1555 to 8888", out, sizeof out, 16);

    error = vImageConvert_RGB565toARGB8888(0x7f, &src, &dest, kvImageNoFlags);
    printf("565 to ARGB error %ld\n", (long)error);
    report("565 to ARGB", out, sizeof out, 16);
    error = vImageConvert_RGB565toRGBA8888(0x7f, &src, &dest, kvImageNoFlags);
    report("565 to RGBA", out, sizeof out, 16);
    error = vImageConvert_RGB565toBGRA8888(0x7f, &src, &dest, kvImageNoFlags);
    report("565 to BGRA", out, sizeof out, 16);
}

// Every value of each channel in turn, and a mix.
static void channels(void) {
    enum { count = 256 * 4 };
    static uint8_t source[count * 4];
    for (int i = 0; i < count; i++) {
        int value = i % 256, channel = i / 256;
        for (int c = 0; c < 4; c++) source[i * 4 + c] = c == channel ? value : (uint8_t)(value * 7 + c * 31);
    }
    vImage_Buffer src = {source, 1, count, sizeof source};

    static uint16_t out[count];
    vImage_Buffer dest = {out, 1, count, sizeof out};
    vImage_Error error = vImageConvert_ARGB8888toARGB1555(&src, &dest, kvImageNoFlags);
    printf("8888 to 1555 error %ld\n", (long)error);
    report("8888 to 1555", (uint8_t *)out, sizeof out, 16);
    error = vImageConvert_ARGB8888toRGB565(&src, &dest, kvImageNoFlags);
    report("ARGB to 565", (uint8_t *)out, sizeof out, 16);
    error = vImageConvert_RGBA8888toRGB565(&src, &dest, kvImageNoFlags);
    report("RGBA to 565", (uint8_t *)out, sizeof out, 16);
    error = vImageConvert_BGRA8888toRGB565(&src, &dest, kvImageNoFlags);
    report("BGRA to 565", (uint8_t *)out, sizeof out, 16);
}

static void planar(void) {
    // Three rows of 13 pixels, so a row ends mid-byte (unused bits set).
    static uint8_t source[3 * 8];
    for (int i = 0; i < 24; i++) source[i] = (uint8_t)(i * 37 + 11);
    vImage_Buffer src = {source, 3, 13, 8};
    static uint8_t out[3 * 16];
    vImage_Buffer dest = {out, 3, 13, 16};
    memset(out, 0xee, sizeof out);
    vImage_Error error = vImageConvert_Planar4toPlanar8(&src, &dest, kvImageNoFlags);
    printf("4 to 8 error %ld\n", (long)error);
    report("4 to 8", out, sizeof out, 16);
    memset(out, 0xee, sizeof out);
    error = vImageConvert_Planar2toPlanar8(&src, &dest, kvImageNoFlags);
    report("2 to 8", out, sizeof out, 16);
    memset(out, 0xee, sizeof out);
    error = vImageConvert_Planar1toPlanar8(&src, &dest, kvImageNoFlags);
    report("1 to 8", out, sizeof out, 16);

    vImage_Buffer wide = {out, 1, 100, 100};
    error = vImageConvert_Planar4toPlanar8(&src, &wide, kvImageNoFlags);
    printf("destination wider than source error %ld\n", (long)error);
}

int main(int argc, char **argv) {
    @autoreleasepool {
        words();
        channels();
        planar();
    }
    return 0;
}
