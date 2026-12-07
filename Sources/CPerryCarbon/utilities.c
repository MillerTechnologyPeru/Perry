// QuickDraw's utility calls that need no port: angles and slopes, StuffHex,
// SmallFract, and the Color Picker's conversions between color models. The
// slopes, the rounding and the odd corners are what Mac OS 9.2.2 gave, as
// PerryCarbon's Swift has them over Graphite.

#include "PerryCarbon.h"

#include <stdint.h>

#ifndef PERRY_CARBON_SWIFT  // PerryCarbon's Swift exports these

// MARK: Angles and slopes

/// SlopeFromAngle's magnitudes for 0 to 89 degrees, in 16.16 fixed point; the
/// larger angles are not quite the tangents.
static const int64_t slopes[90] = {
        0, 1144, 2289, 3435, 4583, 5734, 6888, 8047,
        9210, 10380, 11556, 12739, 13930, 15130, 16340, 17560,
        18792, 20036, 21294, 22566, 23853, 25157, 26478, 27818,
        29179, 30560, 31964, 33392, 34846, 36327, 37837, 39378,
        40951, 42560, 44205, 45889, 47615, 49385, 51202, 53070,
        54991, 56970, 59009, 61113, 63287, 65536, 67865, 70279,
        72785, 75391, 78103, 80930, 83882, 86969, 90203, 93595,
        97161, 100917, 104879, 109070, 113512, 118230, 123255, 128622,
        134369, 140542, 147196, 154393, 162207, 170727, 180059, 190330,
        201699, 214358, 228551, 244584, 262850, 283867, 308322, 337153,
        371673, 413777, 466312, 533747, 623533, 749079, 937205, 1250493,
        1876695, 3754544,
};

/// AngleFromSlope stays with a degree until the slope is this much past its.
#define SLOPE_MARGIN 501

static int degrees_for_magnitude(int64_t magnitude) {
    for (int degrees = 0; degrees < 90; degrees++)
        if (magnitude < slopes[degrees] + SLOPE_MARGIN) return degrees;
    return 90;
}

static int64_t magnitude(int64_t value) { return value < 0 ? -value : value; }

/// void PtToAngle(const Rect *r, Point pt, short *angle).
void carbon_PtToAngle(const Rect *rect, Point point, int16_t *angle) CARBON_SYMBOL(PtToAngle);
void carbon_PtToAngle(const Rect *rect, Point point, int16_t *angle) {
    if (!rect || !angle) return;
    int dv = point.v - ((rect->top + rect->bottom) >> 1);
    int dh = point.h - ((rect->left + rect->right) >> 1);
    if (dh == 0) {
        *angle = dv > 0 ? 180 : 0;
        return;
    }
    int height = rect->bottom - rect->top, width = rect->right - rect->left;
    int half;                                  // as if the point were right of the center
    if (width == 0) {
        half = 90;
    } else if (height == 0) {
        half = 180;
    } else if (dv == 0) {
        half = 90;
    } else {
        int64_t across = (int64_t)dh * height, down = (int64_t)dv * width;
        int64_t slope = (magnitude(across) << 16) / magnitude(down);
        if (slope > INT32_MAX) slope = INT32_MAX;
        int degrees = degrees_for_magnitude(slope);
        half = (across < 0) != (down < 0) ? degrees : 180 - degrees;
    }
    *angle = (int16_t)(dh < 0 ? (half + 180) % 360 : half);
}

/// Fixed SlopeFromAngle(short angle): the negative of the table's slope for 1
/// to 89, the largest for 90, the supplementary angle's for 91 to 180, and 0
/// for the rest.
int32_t carbon_SlopeFromAngle(int16_t angle) CARBON_SYMBOL(SlopeFromAngle);
int32_t carbon_SlopeFromAngle(int16_t angle) {
    if (angle >= 1 && angle < 90) return (int32_t)-slopes[angle];
    if (angle == 90) return INT32_MAX;
    if (angle >= 91 && angle <= 180) return (int32_t)slopes[180 - angle];
    return 0;
}

/// short AngleFromSlope(Fixed slope).
int16_t carbon_AngleFromSlope(int32_t slope) CARBON_SYMBOL(AngleFromSlope);
int16_t carbon_AngleFromSlope(int32_t slope) {
    int degrees = degrees_for_magnitude(magnitude(slope));
    return (int16_t)(slope < 0 ? degrees : 180 - degrees);
}

// MARK: StuffHex and SmallFract

static uint8_t hex_digit(uint8_t character) {
    return ((int8_t)character <= 0x39 ? character : (uint8_t)(character + 9)) & 0x0F;
}

/// void StuffHex(void *thingPtr, ConstStr255Param s): the bytes of the
/// string's hexadecimal digits, stored at the pointer. A last character
/// without a pair is left out; nothing is refused.
void carbon_StuffHex(void *destination, const uint8_t *string) CARBON_SYMBOL(StuffHex);
void carbon_StuffHex(void *destination, const uint8_t *string) {
    if (!destination || !string) return;
    uint8_t *bytes = destination;
    for (int index = 0; index + 1 < string[0]; index += 2)
        *bytes++ = (uint8_t)(hex_digit(string[1 + index]) << 4 | hex_digit(string[2 + index]));
}

/// SmallFract Fix2SmallFract(Fixed f): one and above is the largest fraction;
/// a negative number keeps its low 16 bits.
uint16_t carbon_Fix2SmallFract(int32_t value) CARBON_SYMBOL(Fix2SmallFract);
uint16_t carbon_Fix2SmallFract(int32_t value) { return value >= 0x10000 ? 0xFFFF : (uint16_t)value; }

/// Fixed SmallFract2Fix(SmallFract s).
int32_t carbon_SmallFract2Fix(uint16_t value) CARBON_SYMBOL(SmallFract2Fix);
int32_t carbon_SmallFract2Fix(uint16_t value) { return value; }

// MARK: Color models

/// Three unsigned words, the way an RGBColor, CMYColor, HSLColor or HSVColor
/// holds its parts.
typedef struct { uint16_t first, second, third; } Parts;

#define ONE 0x10000

/// A product of fractions, to the nearest.
static int64_t times(int64_t a, int64_t b) { return (a * b + 0x8000) >> 16; }

/// A quotient as a fraction, to the nearest.
static int64_t over(int64_t a, int64_t b) { return ((a << 16) + b / 2) / b; }

static uint16_t clamped(int64_t value) { return value < 0 ? 0 : value > 0xFFFF ? 0xFFFF : (uint16_t)value; }

static int64_t largest(Parts c) {
    int64_t m = c.first > c.second ? c.first : c.second;
    return m > c.third ? m : c.third;
}

static int64_t smallest(Parts c) {
    int64_t m = c.first < c.second ? c.first : c.second;
    return m < c.third ? m : c.third;
}

/// The hue as a fraction of the circle from red.
static uint16_t hue_of(Parts rgb) {
    int64_t delta = largest(rgb) - smallest(rgb);
    if (delta == 0) return 0;
    int sixth;
    int64_t difference;
    if (largest(rgb) == rgb.first) { sixth = 0; difference = (int64_t)rgb.second - rgb.third; }
    else if (largest(rgb) == rgb.second) { sixth = 2; difference = (int64_t)rgb.third - rgb.first; }
    else { sixth = 4; difference = (int64_t)rgb.first - rgb.second; }
    int64_t part = difference * ONE;
    int64_t floored = part >= 0 ? part / delta : -((-part + delta - 1) / delta);
    return (uint16_t)((sixth * ONE + floored) / 6);
}

static Parts load(const void *record) {
    const uint16_t *words = record;
    Parts parts = { words[0], words[1], words[2] };
    return parts;
}

static void store(Parts parts, void *record) {
    uint16_t *words = record;
    words[0] = parts.first;
    words[1] = parts.second;
    words[2] = parts.third;
}

/// void RGB2CMY(const RGBColor *rColor, CMYColor *cColor).
void carbon_RGB2CMY(const void *from, void *to) CARBON_SYMBOL(RGB2CMY);
void carbon_RGB2CMY(const void *from, void *to) {
    if (!from || !to) return;
    Parts c = load(from);
    Parts out = { (uint16_t)~c.first, (uint16_t)~c.second, (uint16_t)~c.third };
    store(out, to);
}

/// void CMY2RGB(const CMYColor *cColor, RGBColor *rColor).
void carbon_CMY2RGB(const void *from, void *to) CARBON_SYMBOL(CMY2RGB);
void carbon_CMY2RGB(const void *from, void *to) {
    if (!from || !to) return;
    Parts c = load(from);
    Parts out = { (uint16_t)~c.first, (uint16_t)~c.second, (uint16_t)~c.third };
    store(out, to);
}

/// void RGB2HSV(const RGBColor *rColor, HSVColor *hColor).
void carbon_RGB2HSV(const void *from, void *to) CARBON_SYMBOL(RGB2HSV);
void carbon_RGB2HSV(const void *from, void *to) {
    if (!from || !to) return;
    Parts rgb = load(from);
    int64_t high = largest(rgb);
    int64_t saturation = high == 0 ? 0 : over(high - smallest(rgb), high);
    Parts out = { hue_of(rgb), clamped(saturation), (uint16_t)high };
    store(out, to);
}

/// void HSV2RGB(const HSVColor *hColor, RGBColor *rColor).
void carbon_HSV2RGB(const void *from, void *to) CARBON_SYMBOL(HSV2RGB);
void carbon_HSV2RGB(const void *from, void *to) {
    if (!from || !to) return;
    Parts c = load(from);
    int64_t value = c.third, turn = (int64_t)c.first * 6, part = turn & 0xFFFF;
    int64_t low = value - times(value, c.second);
    int64_t falling = value - times(value - low, part), rising = low + times(value - low, part);
    int64_t r, g, b;
    switch (turn >> 16) {
    case 0: r = value; g = rising; b = low; break;
    case 1: r = falling; g = value; b = low; break;
    case 2: r = low; g = value; b = rising; break;
    case 3: r = low; g = falling; b = value; break;
    case 4: r = rising; g = low; b = value; break;
    default: r = value; g = low; b = falling; break;
    }
    Parts out = { clamped(r), clamped(g), clamped(b) };
    store(out, to);
}

/// void RGB2HSL(const RGBColor *rColor, HSLColor *hColor).
void carbon_RGB2HSL(const void *from, void *to) CARBON_SYMBOL(RGB2HSL);
void carbon_RGB2HSL(const void *from, void *to) {
    if (!from || !to) return;
    Parts rgb = load(from);
    int64_t sum = largest(rgb) + smallest(rgb), delta = largest(rgb) - smallest(rgb);
    int64_t saturation = delta == 0 ? 0 : over(delta, sum <= 0xFFFF ? sum : 2 * ONE - sum);
    Parts out = { hue_of(rgb), clamped(saturation), (uint16_t)(sum / 2) };
    store(out, to);
}

static uint16_t hsl_channel(int64_t hue, int64_t low, int64_t high) {
    int64_t turn = (hue & 0xFFFF) * 6, part = turn & 0xFFFF;
    switch (turn >> 16) {
    case 0: return clamped(low + times(high - low, part));
    case 1: case 2: return clamped(high);
    case 3: return clamped(low + times(high - low, ONE - part));
    default: return clamped(low);
    }
}

/// void HSL2RGB(const HSLColor *hColor, RGBColor *rColor).
void carbon_HSL2RGB(const void *from, void *to) CARBON_SYMBOL(HSL2RGB);
void carbon_HSL2RGB(const void *from, void *to) {
    if (!from || !to) return;
    Parts c = load(from);
    int64_t lightness = c.third, saturation = c.second;
    int64_t high = lightness < 0x8000 ? times(lightness, ONE + saturation)
                                      : lightness + saturation - times(lightness, saturation);
    int64_t low = 2 * lightness - high, hue = c.first, third = 0x5555;
    Parts out = { hsl_channel(hue + third, low, high), hsl_channel(hue, low, high), hsl_channel(hue - third, low, high) };
    store(out, to);
}

#endif
