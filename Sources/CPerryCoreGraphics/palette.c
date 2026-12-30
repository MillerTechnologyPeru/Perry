// Legacy SDL creates an indexed palette even for a true-color OpenGL window.
#include <stdint.h>
#include <stdlib.h>

typedef struct { float red, green, blue; } DeviceColor;
typedef struct { DeviceColor colors[256]; } Palette;

__attribute__((visibility("default")))
Palette *_CGPaletteCreateDefaultColorPalette(void) {
    Palette *p = malloc(sizeof(*p));
    if (!p) return NULL;

    // The Mac 8-bit system palette starts at white. Reserve the last
    // entry for black, with intermediate primary and gray ramps before it.
    for (int i = 0; i < 215; i++) {
        p->colors[i] = (DeviceColor){(5 - i / 36) / 5.f, (5 - i / 6 % 6) / 5.f, (5 - i % 6) / 5.f};
    }
    for (int i = 0; i < 10; i++) {
        float v = (14 - i - i / 2) / 15.f;
        p->colors[215 + i] = (DeviceColor){v, 0, 0};
        p->colors[225 + i] = (DeviceColor){0, v, 0};
        p->colors[235 + i] = (DeviceColor){0, 0, v};
        p->colors[245 + i] = (DeviceColor){v, v, v};
    }
    p->colors[255] = (DeviceColor){0};
    return p;
}

__attribute__((visibility("default")))
void _CGPaletteRelease(Palette *p) { free(p); }

__attribute__((visibility("default")))
uint32_t _CGPaletteGetNumberOfSamples(const Palette *p) { return p ? 256 : 0; }

__attribute__((visibility("default")))
DeviceColor _CGPaletteGetColorAtIndex(const Palette *p, uint32_t index) {
    return p && index < 256 ? p->colors[index] : (DeviceColor){0};
}

__attribute__((visibility("default")))
void _CGPaletteSetColorAtIndex(Palette *p, DeviceColor color, uint32_t index) {
    if (p && index < 256) p->colors[index] = color;
}

// Perry's displays have direct RGB pixels, with no hardware color table.
__attribute__((visibility("default")))
uint32_t _CGDisplayCanSetPalette(uint32_t display) { return 0; }

__attribute__((visibility("default")))
int32_t _CGDisplaySetPalette(uint32_t display, const Palette *p) {
    return 1006; // kCGErrorNotImplemented
}
