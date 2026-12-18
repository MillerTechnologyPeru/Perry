// A simple encoder for ASTC's LDR blocks. Each block is one partition with a
// single pair of 8-bit endpoints along the block's principal colour axis and
// a 4x4 grid of weights (two bits each with alpha, three without): valid for
// every footprint, not the best encoding of a block.

#include "CPerryASTC.h"

#include <math.h>
#include <stdbool.h>
#include <string.h>

static void put_bits(uint8_t *block, int position, unsigned value, int count) {
    for (int i = 0; i < count; i++, position++)
        if ((value >> i) & 1) block[position >> 3] |= (uint8_t)(1u << (position & 7));
}

/// Writes the grid weight `index` (`bits` wide) the way blocks store weights: counted from the end of the block.
static void put_weight(uint8_t *block, int index, int bits, unsigned value) {
    for (int k = 0; k < bits; k++)
        if ((value >> k) & 1) {
            int position = 127 - (index * bits + k);
            block[position >> 3] |= (uint8_t)(1u << (position & 7));
        }
}

static int clamp8(float v) { return v < 0 ? 0 : v > 255 ? 255 : (int)lrintf(v); }

/// Encodes width x height RGBA texels (8 bits each, row-major, 4 channels) to `block`.
void perry_astc_encode_block(const uint8_t *rgba, int width, int height, uint8_t block[16]) {
    int count = width * height;
    bool opaque = true;
    float mean[4] = {0};
    for (int i = 0; i < count; i++) {
        for (int c = 0; c < 4; c++) mean[c] += rgba[i * 4 + c];
        if (rgba[i * 4 + 3] != 255) opaque = false;
    }
    int channels = opaque ? 3 : 4;
    for (int c = 0; c < 4; c++) mean[c] /= (float)count;

    // The principal axis, by power iteration over the covariance.
    float cov[4][4] = {{0}};
    for (int i = 0; i < count; i++) {
        float d[4];
        for (int c = 0; c < channels; c++) d[c] = rgba[i * 4 + c] - mean[c];
        for (int a = 0; a < channels; a++)
            for (int b = 0; b < channels; b++) cov[a][b] += d[a] * d[b];
    }
    float axis[4] = {1, 1, 1, 1};
    for (int round = 0; round < 8; round++) {
        float next[4] = {0};
        for (int a = 0; a < channels; a++)
            for (int b = 0; b < channels; b++) next[a] += cov[a][b] * axis[b];
        float length = 0;
        for (int a = 0; a < channels; a++) length += next[a] * next[a];
        if (length < 1e-6f) break;
        length = sqrtf(length);
        for (int a = 0; a < channels; a++) axis[a] = next[a] / length;
    }
    // Project; the endpoint with the larger colour sum goes second, as the endpoint mode needs.
    float low = 1e30f, high = -1e30f, projection[144];
    for (int i = 0; i < count; i++) {
        float t = 0;
        for (int c = 0; c < channels; c++) t += (rgba[i * 4 + c] - mean[c]) * axis[c];
        projection[i] = t;
        if (t < low) low = t;
        if (t > high) high = t;
    }
    int e0[4], e1[4];
    for (int c = 0; c < 4; c++) {
        e0[c] = clamp8(mean[c] + axis[c] * low);
        e1[c] = clamp8(mean[c] + axis[c] * high);
    }
    if (opaque) e0[3] = e1[3] = 255;
    if (e0[0] + e0[1] + e0[2] > e1[0] + e1[1] + e1[2]) {
        for (int c = 0; c < 4; c++) { int t = e0[c]; e0[c] = e1[c]; e1[c] = t; }
        float t = low; low = -high; high = -t;
        for (int i = 0; i < count; i++) projection[i] = -projection[i];
    }
    float span = high - low;

    memset(block, 0, 16);
    int weight_bits = opaque ? 3 : 2;
    int levels = 1 << weight_bits;
    // Block mode: a 4x4 grid of 8 (opaque) or 4 levels, one plane.
    put_bits(block, 0, opaque ? 0x53 : 0x42, 11);
    // One partition; colour endpoint mode 8 (RGB) or 12 (RGBA).
    put_bits(block, 13, opaque ? 8 : 12, 4);
    int position = 17;
    if (opaque) {
        for (int c = 0; c < 3; c++) { put_bits(block, position, e0[c], 8); put_bits(block, position + 8, e1[c], 8); position += 16; }
    } else {
        for (int c = 0; c < 4; c++) { put_bits(block, position, e0[c], 8); put_bits(block, position + 8, e1[c], 8); position += 16; }
    }
    // The weights: each grid point takes the nearest texel's position along the axis.
    static const int levels3[8] = {0, 9, 18, 27, 37, 46, 55, 64};
    static const int levels2[4] = {0, 21, 42, 64};
    const int *table = opaque ? levels3 : levels2;
    for (int gy = 0; gy < 4; gy++)
        for (int gx = 0; gx < 4; gx++) {
            int x = (gx * (width - 1) + 1) / 3, y = (gy * (height - 1) + 1) / 3;
            float t = span > 1e-6f ? (projection[y * width + x] - low) / span : 0;
            float wanted = t * 64.0f;
            unsigned best = 0;
            float best_error = 1e30f;
            for (int l = 0; l < levels; l++) {
                float e = fabsf(wanted - (float)table[l]);
                if (e < best_error) { best_error = e; best = (unsigned)l; }
            }
            put_weight(block, gy * 4 + gx, weight_bits, best);
        }
}
