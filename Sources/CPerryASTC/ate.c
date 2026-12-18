// The decoding half of Apple's texture encoder: ASTC blocks to texels in the
// formats AppleTextureEncoder.h lists.

#include "CPerryASTC.h"

#include <math.h>
#include <string.h>

enum {
    texel_l8 = 1, texel_l16, texel_la8, texel_la16, texel_rgba8, texel_bgra8, texel_rgba16, texel_l16f, texel_la16f,
    texel_rgba16f,
};
enum { alpha_not_premultiplied = 0, alpha_opaque = 1, alpha_premultiplied = 2 };
enum { flag_skip_checking = 1, flag_debug = 2, flag_single_thread = 4, flag_skip_error = 8, flag_flip = 16, flag_srgb = 32, flag_equal_weights = 64 };
enum { error_invalid_parameter = -1, error_unsupported = -2, error_invalid_source = -3, error_invalid_flag = -4, error_hdr_required = -5 };

static const int footprints[14][2] = {{4, 4}, {5, 4}, {5, 5}, {6, 5}, {6, 6}, {8, 5}, {8, 6}, {8, 8}, {10, 5}, {10, 6},
                                      {10, 8}, {10, 10}, {12, 10}, {12, 12}};

int perry_ate_block_footprint(unsigned long format, int *width, int *height) {
    if (format < 1 || format > 14) return 0;
    *width = footprints[format - 1][0];
    *height = footprints[format - 1][1];
    return 1;
}

static int bytes_per_texel(unsigned long format) {
    switch (format) {
    case texel_l8: return 1;
    case texel_l16: case texel_la8: case texel_l16f: return 2;
    case texel_la16: case texel_rgba8: case texel_bgra8: case texel_la16f: return 4;
    case texel_rgba16: case texel_rgba16f: return 8;
    default: return 0;
    }
}

/// A float to a half, rounding toward zero as the encoder does.
static uint16_t to_half(float f) {
    uint32_t bits;
    memcpy(&bits, &f, 4);
    uint32_t sign = (bits >> 16) & 0x8000, magnitude = bits & 0x7fffffff;
    if (magnitude >= 0x477ff000) return (uint16_t)(sign | 0x7bff);
    if (magnitude < 0x38800000) {
        if (magnitude < 0x33000000) return (uint16_t)sign;
        uint32_t mantissa = (magnitude & 0x7fffff) | 0x800000;
        return (uint16_t)(sign | (mantissa >> (126 - (magnitude >> 23))));
    }
    return (uint16_t)(sign | ((magnitude >> 13) - (112u << 10)));
}

static uint16_t srgb_to_linear16(uint16_t v) {
    double c = ((v * 255u + 32767u) / 65535u) / 255.0, l = c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4);
    return (uint16_t)lrint(l * 65535.0);
}

static uint8_t to8(uint16_t v) { return (uint8_t)((v * 255u + 32767u) / 65535u); }

static void store(unsigned long format, const uint16_t p[4], uint8_t *out) {
    uint16_t y = (uint16_t)((13933u * p[0] + 46871u * p[1] + 4732u * p[2] + 32768u) >> 16);
    switch (format) {
    case texel_l8: out[0] = to8(y); break;
    case texel_l16: memcpy(out, &y, 2); break;
    case texel_la8: out[0] = to8(y); out[1] = to8(p[3]); break;
    case texel_la16: memcpy(out, &y, 2); memcpy(out + 2, p + 3, 2); break;
    case texel_rgba8: for (int c = 0; c < 4; c++) out[c] = to8(p[c]); break;
    case texel_bgra8: out[0] = to8(p[2]); out[1] = to8(p[1]); out[2] = to8(p[0]); out[3] = to8(p[3]); break;
    case texel_rgba16: memcpy(out, p, 8); break;
    case texel_l16f: { uint16_t h = to_half(y / 65535.0f); memcpy(out, &h, 2); break; }
    case texel_la16f: { uint16_t h[2] = {to_half(y / 65535.0f), to_half(p[3] / 65535.0f)}; memcpy(out, h, 4); break; }
    default: { uint16_t h[4]; for (int c = 0; c < 4; c++) h[c] = to_half(p[c] / 65535.0f); memcpy(out, h, 8); break; }
    }
}

long perry_ate_decompress(unsigned long texel_format, unsigned long texel_alpha, unsigned long block_format,
                          unsigned long block_alpha, uint64_t flags, const perry_ate_block_buffer *src,
                          const perry_ate_texel_region *dest) {
    int bw, bh;
    if (!(flags & flag_skip_checking)) {
        if (flags & ~(uint64_t)127) return error_invalid_flag;
        if (!src || !dest || !src->blocks || !dest->texels) return error_invalid_parameter;
    }
    if (!perry_ate_block_footprint(block_format, &bw, &bh)) return block_format < PERRY_ATE_BLOCK_FORMAT_COUNT ? error_unsupported : error_invalid_parameter;
    int bytes = bytes_per_texel(texel_format);
    if (!bytes) return error_invalid_parameter;
    unsigned width = dest->valid_size.x, height = dest->valid_size.y;
    if (width == 0 || height == 0) return error_invalid_parameter;
    unsigned blocks_x = (width + bw - 1) / bw, blocks_y = (height + bh - 1) / bh;
    long result = 0;
    for (unsigned by = 0; by < blocks_y; by++)
        for (unsigned bx = 0; bx < blocks_x; bx++) {
            const uint8_t *block = (const uint8_t *)src->blocks + by * src->row_bytes + bx * 16;
            uint16_t decoded[12 * 12 * 4];
            int status = perry_astc_decode_block_srgb(block, bw, bh, (flags & flag_srgb) != 0, decoded);
            if (status && !result) result = status == -2 ? error_hdr_required : error_invalid_source;
            for (int y = 0; y < bh; y++) {
                unsigned ty = by * bh + y;
                if (ty >= height) break;
                unsigned row = (flags & flag_flip) ? height - 1 - ty : ty;
                for (int x = 0; x < bw; x++) {
                    unsigned tx = bx * bw + x;
                    if (tx >= width) break;
                    uint16_t p[4];
                    memcpy(p, decoded + (y * bw + x) * 4, 8);
                    if (flags & flag_srgb) for (int c = 0; c < 3; c++) p[c] = srgb_to_linear16(p[c]);
                    if (texel_alpha == alpha_opaque) p[3] = 65535;
                    else if (texel_alpha == alpha_premultiplied && block_alpha != alpha_premultiplied)
                        for (int c = 0; c < 3; c++) p[c] = (uint16_t)((p[c] * (uint32_t)p[3] + 32767u) / 65535u);
                    store(texel_format, p, (uint8_t *)dest->texels + row * dest->row_bytes + (size_t)tx * bytes);
                }
            }
        }
    return result;
}

static uint16_t from_half(uint16_t h) {
    float f;
    uint32_t sign = (uint32_t)(h & 0x8000) << 16, exponent = (h >> 10) & 31, mantissa = h & 0x3ff, bits;
    if (exponent == 0) {
        float value = (float)mantissa * (1.0f / 16777216.0f);
        f = sign ? -value : value;
    } else {
        bits = exponent == 31 ? sign | 0x7f800000 | (mantissa << 13) : sign | ((exponent + 112) << 23) | (mantissa << 13);
        memcpy(&f, &bits, 4);
    }
    if (!(f > 0)) return 0;
    if (f >= 1) return 65535;
    return (uint16_t)lrintf(f * 65535.0f);
}

/// A texel in `format` as RGBA, 8 bits per channel.
static void load(unsigned long format, const uint8_t *in, uint8_t out[4]) {
    uint16_t w[4];
    switch (format) {
    case texel_l8: out[0] = out[1] = out[2] = in[0]; out[3] = 255; return;
    case texel_la8: out[0] = out[1] = out[2] = in[0]; out[3] = in[1]; return;
    case texel_rgba8: memcpy(out, in, 4); return;
    case texel_bgra8: out[0] = in[2]; out[1] = in[1]; out[2] = in[0]; out[3] = in[3]; return;
    case texel_l16: memcpy(w, in, 2); w[1] = w[2] = w[0]; w[3] = 65535; break;
    case texel_la16: memcpy(w, in, 2); w[1] = w[2] = w[0]; memcpy(w + 3, in + 2, 2); break;
    case texel_rgba16: memcpy(w, in, 8); break;
    case texel_l16f: memcpy(w, in, 2); w[0] = from_half(w[0]); w[1] = w[2] = w[0]; w[3] = 65535; break;
    case texel_la16f: { uint16_t h[2]; memcpy(h, in, 4); w[0] = w[1] = w[2] = from_half(h[0]); w[3] = from_half(h[1]); break; }
    default: { uint16_t h[4]; memcpy(h, in, 8); for (int c = 0; c < 4; c++) w[c] = from_half(h[c]); break; }
    }
    for (int c = 0; c < 4; c++) out[c] = to8(w[c]);
}

float perry_ate_compress(unsigned long texel_format, unsigned long texel_alpha, unsigned long block_format,
                         unsigned long block_alpha, uint64_t flags, const perry_ate_texel_region *src,
                         const perry_ate_block_buffer *dest, long *error) {
    (void)block_alpha;
    int bw, bh;
    *error = 0;
    if (!(flags & flag_skip_checking)) {
        if (flags & ~(uint64_t)127) { *error = error_invalid_flag; return 0; }
        if (!src || !dest || !src->texels || !dest->blocks) { *error = error_invalid_parameter; return 0; }
    }
    // The encoder writes the 4x4 and 8x8 footprints, as Apple's does.
    if (block_format != 1 && block_format != 8) {
        *error = block_format < PERRY_ATE_BLOCK_FORMAT_COUNT ? error_unsupported : error_invalid_parameter;
        return 0;
    }
    perry_ate_block_footprint(block_format, &bw, &bh);
    int bytes = bytes_per_texel(texel_format);
    unsigned width = src->valid_size.x, height = src->valid_size.y;
    if (!bytes || width == 0 || height == 0) { *error = error_invalid_parameter; return 0; }
    unsigned blocks_x = (width + bw - 1) / bw, blocks_y = (height + bh - 1) / bh;
    double total = 0;
    for (unsigned by = 0; by < blocks_y; by++)
        for (unsigned bx = 0; bx < blocks_x; bx++) {
            uint8_t texels[12 * 12 * 4];
            for (int y = 0; y < bh; y++) {
                unsigned ty = by * bh + y;
                if (ty >= height) ty = height - 1;
                unsigned row = (flags & flag_flip) ? height - 1 - ty : ty;
                for (int x = 0; x < bw; x++) {
                    unsigned tx = bx * bw + x;
                    if (tx >= width) tx = width - 1;
                    uint8_t *texel = texels + (y * bw + x) * 4;
                    load(texel_format, (const uint8_t *)src->texels + row * src->row_bytes + (size_t)tx * bytes, texel);
                    if (texel_alpha == alpha_opaque) texel[3] = 255;
                    else if (texel_alpha == alpha_premultiplied && texel[3] != 0 && texel[3] != 255)
                        for (int c = 0; c < 3; c++) {
                            unsigned v = (texel[c] * 255u + texel[3] / 2) / texel[3];
                            texel[c] = (uint8_t)(v > 255 ? 255 : v);
                        }
                }
            }
            uint8_t *block = (uint8_t *)dest->blocks + by * dest->row_bytes + bx * 16;
            perry_astc_encode_block(texels, bw, bh, block);
            if (!(flags & flag_skip_error)) {
                uint16_t decoded[12 * 12 * 4];
                perry_astc_decode_block(block, bw, bh, decoded);
                for (int i = 0; i < bw * bh * 4; i++) {
                    double d = (double)to8(decoded[i]) - texels[i];
                    total += d * d;
                }
            }
        }
    // Per channel, in the range 0...1.
    return (float)(total / ((double)blocks_x * bw * blocks_y * bh * 4.0 * 255.0 * 255.0));
}
