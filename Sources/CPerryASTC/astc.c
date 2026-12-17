// A decoder for 2D LDR ASTC blocks, written from the Khronos ASTC
// specification's data format section.

#include "CPerryASTC.h"

#include <stdbool.h>
#include <string.h>

// MARK: - Bit access

static unsigned get_bits(const uint8_t *block, int start, int count) {
    unsigned value = 0;
    for (int i = 0; i < count; i++) {
        int position = start + i;
        if (position < 0 || position > 127) continue;
        value |= (unsigned)((block[position >> 3] >> (position & 7)) & 1) << i;
    }
    return value;
}

/// `count` bits of the sequence starting at `start`: from the front of the block, or (for weights) counted
/// from its end, the first bit of the sequence being the block's last.
static unsigned field(const uint8_t *block, bool reverse, int start, int count) {
    if (!reverse) return get_bits(block, start, count);
    unsigned value = 0;
    for (int i = 0; i < count; i++) value |= get_bits(block, 127 - (start + i), 1) << i;
    return value;
}

// MARK: - Integer sequence encoding

typedef struct { uint8_t trits, quints, bits; uint16_t range; } Quant;

/// The ranges ASTC defines, smallest first.
static const Quant quants[] = {
    {0, 0, 1, 2}, {1, 0, 0, 3}, {0, 0, 2, 4}, {0, 1, 0, 5}, {1, 0, 1, 6}, {0, 0, 3, 8}, {0, 1, 1, 10}, {1, 0, 2, 12},
    {0, 0, 4, 16}, {0, 1, 2, 20}, {1, 0, 3, 24}, {0, 0, 5, 32}, {0, 1, 3, 40}, {1, 0, 4, 48}, {0, 0, 6, 64},
    {0, 1, 4, 80}, {1, 0, 5, 96}, {0, 0, 7, 128}, {0, 1, 5, 160}, {1, 0, 6, 192}, {0, 0, 8, 256},
};
#define QUANT_COUNT ((int)(sizeof quants / sizeof quants[0]))

/// Bits taken by `count` values of this range.
static int sequence_bits(const Quant *q, int count) {
    return count * q->bits + (q->trits ? (8 * count + 4) / 5 : 0) + (q->quints ? (7 * count + 2) / 3 : 0);
}

/// Decodes a trit block's five trits from its 8 bits.
static void decode_trits(unsigned t, int out[5]) {
    unsigned c;
    int t4, t3;
    if (((t >> 2) & 7) == 7) {
        c = (((t >> 5) & 7) << 2) | (t & 3);
        t4 = 2;
        t3 = 2;
    } else {
        c = t & 31;
        if (((t >> 5) & 3) == 3) {
            t4 = 2;
            t3 = (t >> 7) & 1;
        } else {
            t4 = (t >> 7) & 1;
            t3 = (t >> 5) & 3;
        }
    }
    int t2, t1, t0;
    if ((c & 3) == 3) {
        t2 = 2;
        t1 = (c >> 4) & 1;
        t0 = (((c >> 3) & 1) << 1) | (((c >> 2) & 1) & ~((c >> 3) & 1) & 1);
    } else if (((c >> 2) & 3) == 3) {
        t2 = 2;
        t1 = 2;
        t0 = c & 3;
    } else {
        t2 = (c >> 4) & 1;
        t1 = (c >> 2) & 3;
        t0 = (((c >> 1) & 1) << 1) | ((c & 1) & ~((c >> 1) & 1) & 1);
    }
    out[0] = t0; out[1] = t1; out[2] = t2; out[3] = t3; out[4] = t4;
}

/// Decodes a quint block's three quints from its 7 bits.
static void decode_quints(unsigned q, int out[3]) {
    int q2, q1, q0;
    if (((q >> 1) & 3) == 3 && ((q >> 5) & 3) == 0) {
        q2 = (int)(((q & 1) << 2) | ((((q >> 4) & 1) & ~(q & 1) & 1) << 1) | (((q >> 3) & 1) & ~(q & 1) & 1));
        q1 = 4;
        q0 = 4;
    } else {
        unsigned c;
        if (((q >> 1) & 3) == 3) {
            q2 = 4;
            c = (((q >> 3) & 3) << 3) | (((~(q >> 5)) & 3) << 1) | (q & 1);
        } else {
            q2 = (int)((q >> 5) & 3);
            c = q & 31;
        }
        if ((c & 7) == 5) {
            q1 = 4;
            q0 = (int)((c >> 3) & 3);
        } else {
            q1 = (int)((c >> 3) & 3);
            q0 = (int)(c & 7);
        }
    }
    out[0] = q0; out[1] = q1; out[2] = q2;
}

/// A value of an integer sequence: its trit or quint, its plain bits, and both together (the index into the range).
typedef struct { int value; int high; int low; } Item;

/// Reads `count` values of range `q`, going forward from `start` (for colours) or from the end of the block (for weights).

static void read_sequence(const uint8_t *block, bool reverse, int start, const Quant *q, int count, Item *out) {
    int m = q->bits, position = start;
    if (q->trits) {
        for (int base = 0; base < count; base += 5) {
            int n = count - base < 5 ? count - base : 5;
            unsigned low[5] = {0};
            unsigned t = 0;
            // m bits of each value, with the trit bits between: T[1:0], T[3:2], T[4], T[6:5], T[7].
            static const int tbits[5] = {2, 2, 1, 2, 1}, tshift[5] = {0, 2, 4, 5, 7};
            // A final partial block has only the bits of the values it holds.
            for (int i = 0; i < n; i++) {
                low[i] = field(block, reverse, position, m);
                position += m;
                t |= field(block, reverse, position, tbits[i]) << tshift[i];
                position += tbits[i];
            }
            // A partial block's missing trit bits are zero; bits beyond the data were read as zero too.
            int trits[5];
            decode_trits(t, trits);
            for (int i = 0; i < n; i++) {
                out[base + i].high = trits[i];
                out[base + i].low = (int)low[i];
                out[base + i].value = (trits[i] << m) | (int)low[i];
            }
        }
    } else if (q->quints) {
        for (int base = 0; base < count; base += 3) {
            int n = count - base < 3 ? count - base : 3;
            unsigned low[3] = {0};
            unsigned qq = 0;
            static const int qbits[3] = {3, 2, 2}, qshift[3] = {0, 3, 5};
            for (int i = 0; i < n; i++) {
                low[i] = field(block, reverse, position, m);
                position += m;
                qq |= field(block, reverse, position, qbits[i]) << qshift[i];
                position += qbits[i];
            }
            int quints[3];
            decode_quints(qq, quints);
            for (int i = 0; i < n; i++) {
                out[base + i].high = quints[i];
                out[base + i].low = (int)low[i];
                out[base + i].value = (quints[i] << m) | (int)low[i];
            }
        }
    } else {
        for (int i = 0; i < count; i++) {
            out[i].low = (int)field(block, reverse, position, m);
            out[i].high = 0;
            out[i].value = out[i].low;
            position += m;
        }
    }
}

// MARK: - Unquantization

static int replicate_bits(int value, int from, int to) {
    int result = 0;
    for (int shift = to - from; shift > -from; shift -= from) result |= shift >= 0 ? value << shift : value >> -shift;
    return result;
}

/// A colour endpoint value to 0...255.
static int unquantize_color(const Quant *q, const Item *item) {
    int m = q->bits;
    if (!q->trits && !q->quints) {
        if (m == 8) return item->low;
        return replicate_bits(item->low, m, 8);
    }
    int d = item->high, a = (item->low & 1) ? 0x1ff : 0, b = 0, c = 0;
    int bit1 = (item->low >> 1) & 1, bit2 = (item->low >> 2) & 1, bit3 = (item->low >> 3) & 1, bit4 = (item->low >> 4) & 1,
        bit5 = (item->low >> 5) & 1;
    if (q->trits) {
        static const int cs[] = {204, 93, 44, 22, 11, 5};
        c = cs[m - 1];
        switch (m) {
        case 1: b = 0; break;
        case 2: b = (bit1 << 8) | (bit1 << 4) | (bit1 << 2) | (bit1 << 1); break;
        case 3: b = (bit2 << 8) | (bit1 << 7) | (bit2 << 3) | (bit1 << 2) | (bit2 << 1) | bit1; break;
        case 4: b = (bit3 << 8) | (bit2 << 7) | (bit1 << 6) | (bit3 << 2) | (bit2 << 1) | bit1; break;
        case 5: b = (bit4 << 8) | (bit3 << 7) | (bit2 << 6) | (bit1 << 5) | (bit4 << 1) | bit3; break;
        default: b = (bit5 << 8) | (bit4 << 7) | (bit3 << 6) | (bit2 << 5) | (bit1 << 4) | bit5; break;
        }
    } else {
        static const int cs[] = {113, 54, 26, 13, 6};
        c = cs[m - 1];
        switch (m) {
        case 1: b = 0; break;
        case 2: b = (bit1 << 8) | (bit1 << 3) | (bit1 << 2); break;
        case 3: b = (bit2 << 8) | (bit1 << 7) | (bit2 << 2) | (bit1 << 1) | bit2; break;
        case 4: b = (bit3 << 8) | (bit2 << 7) | (bit1 << 6) | (bit3 << 1) | bit2; break;
        default: b = (bit4 << 8) | (bit3 << 7) | (bit2 << 6) | (bit1 << 5) | bit4; break;
        }
    }
    int t = d * c + b;
    t ^= a;
    return (a & 0x80) | (t >> 2);
}

/// A weight to 0...64: the specification's levels, in order of a value's trit or quint and then its bits.
static int unquantize_weight(const Quant *q, const Item *item) {
    static const uint8_t r3[] = {0, 32, 64};
    static const uint8_t r5[] = {0, 16, 32, 48, 64};
    static const uint8_t r6[] = {0, 64, 12, 52, 25, 39};
    static const uint8_t r10[] = {0, 64, 7, 57, 14, 50, 21, 43, 28, 36};
    static const uint8_t r12[] = {0, 64, 17, 47, 5, 59, 23, 41, 11, 53, 28, 36};
    static const uint8_t r20[] = {0, 64, 16, 48, 3, 61, 19, 45, 6, 58, 23, 41, 9, 55, 26, 38, 13, 51, 29, 35};
    static const uint8_t r24[] = {0, 64, 8, 56, 16, 48, 24, 40, 2, 62, 11, 53, 19, 45, 27, 37, 5, 59, 13, 51, 22, 42, 30, 34};
    switch (q->range) {
    case 3: return r3[item->value];
    case 5: return r5[item->value];
    case 6: return r6[item->value];
    case 10: return r10[item->value];
    case 12: return r12[item->value];
    case 20: return r20[item->value];
    case 24: return r24[item->value];
    default: {
        int result = replicate_bits(item->low, q->bits, 6);
        return result > 32 ? result + 1 : result;
    }
    }
}

// MARK: - Partitions

static uint32_t hash52(uint32_t p) {
    p ^= p >> 15; p -= p << 17; p += p << 7; p += p << 4;
    p ^= p >> 5; p += p << 16; p ^= p >> 7; p ^= p >> 3;
    p ^= p << 6; p ^= p >> 17;
    return p;
}

static int select_partition(int seed, int x, int y, int count, bool small) {
    if (small) { x <<= 1; y <<= 1; }
    seed += (count - 1) * 1024;
    uint32_t rnum = hash52((uint32_t)seed);
    int s1 = rnum & 15, s2 = (rnum >> 4) & 15, s3 = (rnum >> 8) & 15, s4 = (rnum >> 12) & 15, s5 = (rnum >> 16) & 15,
        s6 = (rnum >> 20) & 15, s7 = (rnum >> 24) & 15, s8 = (rnum >> 28) & 15;
    s1 *= s1; s2 *= s2; s3 *= s3; s4 *= s4; s5 *= s5; s6 *= s6; s7 *= s7; s8 *= s8;
    int sh1, sh2;
    if (seed & 1) {
        sh1 = (seed & 2) ? 4 : 5;
        sh2 = count == 3 ? 6 : 5;
    } else {
        sh1 = count == 3 ? 6 : 5;
        sh2 = (seed & 2) ? 4 : 5;
    }
    s1 >>= sh1; s2 >>= sh2; s3 >>= sh1; s4 >>= sh2; s5 >>= sh1; s6 >>= sh2; s7 >>= sh1; s8 >>= sh2;
    int a = (s1 * x + s2 * y + (int)(rnum >> 14)) & 63;
    int b = (s3 * x + s4 * y + (int)(rnum >> 10)) & 63;
    int c = (s5 * x + s6 * y + (int)(rnum >> 6)) & 63;
    int d = (s7 * x + s8 * y + (int)(rnum >> 2)) & 63;
    if (count < 4) d = 0;
    if (count < 3) c = 0;
    if (a >= b && a >= c && a >= d) return 0;
    if (b >= c && b >= d) return 1;
    if (c >= d) return 2;
    return 3;
}

// MARK: - Colour endpoints

typedef struct { int r, g, b, a; } Color;

static int clamp255(int v) { return v < 0 ? 0 : v > 255 ? 255 : v; }

static Color blue_contract(int r, int g, int b, int a) { return (Color){(r + b) >> 1, (g + b) >> 1, b, a}; }

/// bit_transfer_signed: `a` (the offset) and `b` (the base) exchange a bit.
static void bit_transfer(int *a, int *b) {
    *b = (*b >> 1) | (*a & 0x80);
    *a = (*a >> 1) & 0x3f;
    if (*a & 0x20) *a -= 0x40;
}

/// Decodes the endpoints of colour endpoint mode `mode` from its values; false for HDR or reserved modes.
static bool decode_endpoints(int mode, const int *v, Color *e0, Color *e1) {
    switch (mode) {
    case 0: *e0 = (Color){v[0], v[0], v[0], 255}; *e1 = (Color){v[1], v[1], v[1], 255}; return true;
    case 1: {
        int l0 = (v[0] >> 2) | (v[1] & 0xc0), l1 = l0 + (v[1] & 0x3f);
        if (l1 > 255) l1 = 255;
        *e0 = (Color){l0, l0, l0, 255};
        *e1 = (Color){l1, l1, l1, 255};
        return true;
    }
    case 4: *e0 = (Color){v[0], v[0], v[0], v[2]}; *e1 = (Color){v[1], v[1], v[1], v[3]}; return true;
    case 5: {
        int a0 = v[0], o0 = v[1], a1 = v[2], o1 = v[3];
        bit_transfer(&o0, &a0);
        bit_transfer(&o1, &a1);
        *e0 = (Color){a0, a0, a0, a1};
        int l = clamp255(a0 + o0), al = clamp255(a1 + o1);
        *e1 = (Color){l, l, l, al};
        e0->r = e0->g = e0->b = clamp255(a0);
        e0->a = clamp255(a1);
        return true;
    }
    case 6: {
        int s = v[3];
        *e0 = (Color){(v[0] * s) >> 8, (v[1] * s) >> 8, (v[2] * s) >> 8, 255};
        *e1 = (Color){v[0], v[1], v[2], 255};
        return true;
    }
    case 8: {
        int s0 = v[0] + v[2] + v[4], s1 = v[1] + v[3] + v[5];
        if (s1 >= s0) { *e0 = (Color){v[0], v[2], v[4], 255}; *e1 = (Color){v[1], v[3], v[5], 255}; }
        else { *e0 = blue_contract(v[1], v[3], v[5], 255); *e1 = blue_contract(v[0], v[2], v[4], 255); }
        return true;
    }
    case 9: {
        int r0 = v[0], g0 = v[2], b0 = v[4], dr = v[1], dg = v[3], db = v[5];
        bit_transfer(&dr, &r0);
        bit_transfer(&dg, &g0);
        bit_transfer(&db, &b0);
        if (dr + dg + db >= 0) {
            *e0 = (Color){r0, g0, b0, 255};
            *e1 = (Color){r0 + dr, g0 + dg, b0 + db, 255};
        } else {
            *e0 = blue_contract(r0 + dr, g0 + dg, b0 + db, 255);
            *e1 = blue_contract(r0, g0, b0, 255);
        }
        goto clamp;
    }
    case 10: {
        int s = v[3];
        *e0 = (Color){(v[0] * s) >> 8, (v[1] * s) >> 8, (v[2] * s) >> 8, v[4]};
        *e1 = (Color){v[0], v[1], v[2], v[5]};
        return true;
    }
    case 12: {
        int s0 = v[0] + v[2] + v[4], s1 = v[1] + v[3] + v[5];
        if (s1 >= s0) { *e0 = (Color){v[0], v[2], v[4], v[6]}; *e1 = (Color){v[1], v[3], v[5], v[7]}; }
        else { *e0 = blue_contract(v[1], v[3], v[5], v[7]); *e1 = blue_contract(v[0], v[2], v[4], v[6]); }
        return true;
    }
    case 13: {
        int r0 = v[0], g0 = v[2], b0 = v[4], a0 = v[6], dr = v[1], dg = v[3], db = v[5], da = v[7];
        bit_transfer(&dr, &r0);
        bit_transfer(&dg, &g0);
        bit_transfer(&db, &b0);
        bit_transfer(&da, &a0);
        if (dr + dg + db >= 0) {
            *e0 = (Color){r0, g0, b0, a0};
            *e1 = (Color){r0 + dr, g0 + dg, b0 + db, a0 + da};
        } else {
            *e0 = blue_contract(r0 + dr, g0 + dg, b0 + db, a0 + da);
            *e1 = blue_contract(r0, g0, b0, a0);
        }
        goto clamp;
    }
    default: return false;
    }
clamp:
    e0->r = clamp255(e0->r); e0->g = clamp255(e0->g); e0->b = clamp255(e0->b); e0->a = clamp255(e0->a);
    e1->r = clamp255(e1->r); e1->g = clamp255(e1->g); e1->b = clamp255(e1->b); e1->a = clamp255(e1->a);
    return true;
}

// MARK: - Blocks

int perry_astc_footprint_is_valid(int w, int h) {
    static const int sizes[][2] = {{4, 4}, {5, 4}, {5, 5}, {6, 5}, {6, 6}, {8, 5}, {8, 6}, {8, 8}, {10, 5}, {10, 6},
                                   {10, 8}, {10, 10}, {12, 10}, {12, 12}};
    for (unsigned i = 0; i < sizeof sizes / sizeof sizes[0]; i++)
        if (sizes[i][0] == w && sizes[i][1] == h) return 1;
    return 0;
}

static void fill(uint16_t *out, int count, uint16_t r, uint16_t g, uint16_t b, uint16_t a) {
    for (int i = 0; i < count; i++) { out[i * 4] = r; out[i * 4 + 1] = g; out[i * 4 + 2] = b; out[i * 4 + 3] = a; }
}

int perry_astc_decode_block(const uint8_t block[16], int bw, int bh, uint16_t *out) {
    return perry_astc_decode_block_srgb(block, bw, bh, 0, out);
}

int perry_astc_decode_block_srgb(const uint8_t block[16], int bw, int bh, int srgb, uint16_t *out) {
    int texels = bw * bh;
    unsigned mode = get_bits(block, 0, 11);

    // Void extent: one colour for the whole block.
    if ((mode & 0x1ff) == 0x1fc) {
        if (mode & 0x200) { fill(out, texels, 0xffff, 0, 0xffff, 0xffff); return -2; } // HDR
        unsigned r = get_bits(block, 64, 16), g = get_bits(block, 80, 16), b = get_bits(block, 96, 16), a = get_bits(block, 112, 16);
        fill(out, texels, (uint16_t)r, (uint16_t)g, (uint16_t)b, (uint16_t)a);
        return 0;
    }

    // Block mode.
    int gridx, gridy, base;
    bool high = (mode >> 9) & 1, dual = (mode >> 10) & 1;
    int a = (mode >> 5) & 3;
    base = (mode >> 4) & 1;
    if ((mode & 3) != 0) {
        base |= (mode & 3) << 1;
        int b = (mode >> 7) & 3;
        switch ((mode >> 2) & 3) {
        case 0: gridx = b + 4; gridy = a + 2; break;
        case 1: gridx = b + 8; gridy = a + 2; break;
        case 2: gridx = a + 2; gridy = b + 8; break;
        default:
            b &= 1;
            if (mode & 0x100) { gridx = b + 2; gridy = a + 2; } else { gridx = a + 2; gridy = b + 6; }
            break;
        }
    } else {
        base |= ((mode >> 2) & 3) << 1;
        if (((mode >> 2) & 3) == 0) goto invalid;
        int b = (mode >> 9) & 3;
        switch ((mode >> 7) & 3) {
        case 0: gridx = 12; gridy = a + 2; break;
        case 1: gridx = a + 2; gridy = 12; break;
        case 2: gridx = a + 6; gridy = b + 6; dual = false; high = false; break;
        default:
            if (a == 0) { gridx = 6; gridy = 10; }
            else if (a == 1) { gridx = 10; gridy = 6; }
            else goto invalid;
            break;
        }
    }
    if ((base & 7) < 2) goto invalid;
    // Weight ranges 2,3,4,5,6,8 (low precision) or 10,12,16,20,24,32 (high).
    // Ranges 2, 3, 4, 5, 6 and 8, or with the high-precision bit 10, 12, 16, 20, 24 and 32.
    const Quant *wquant = &quants[(high ? 6 : 0) + (base & 7) - 2];
    if (gridx > bw || gridy > bh) goto invalid;
    int plane_count = dual ? 2 : 1;
    int weight_count = gridx * gridy * plane_count;
    if (weight_count > 64) goto invalid;
    int weight_bits = sequence_bits(wquant, weight_count);
    if (weight_bits < 24 || weight_bits > 96) goto invalid;

    // Partitions and colour endpoint modes.
    int partitions = (int)get_bits(block, 11, 2) + 1;
    if (dual && partitions == 4) goto invalid;
    int cems[4], color_start, extra_bits = 0, seed = 0;
    if (partitions == 1) {
        cems[0] = (int)get_bits(block, 13, 4);
        color_start = 17;
    } else {
        seed = (int)get_bits(block, 13, 10);
        color_start = 29;
        unsigned selector = get_bits(block, 23, 2);
        if (selector == 0) {
            int cem = (int)get_bits(block, 25, 4);
            for (int i = 0; i < partitions; i++) cems[i] = cem;
        } else {
            extra_bits = 3 * partitions - 4;
            int extra_start = 128 - weight_bits - extra_bits;
            unsigned encoded = get_bits(block, 23, 6) | (get_bits(block, extra_start, extra_bits) << 6);
            int class_base = (int)(encoded & 3) - 1, position = 2;
            for (int i = 0; i < partitions; i++) { cems[i] = class_base + (int)((encoded >> position) & 1); position++; }
            for (int i = 0; i < partitions; i++) { cems[i] = (cems[i] << 2) | (int)((encoded >> position) & 3); position += 2; }
        }
    }
    int plane2_component = 0;
    if (dual) {
        plane2_component = (int)get_bits(block, 128 - weight_bits - extra_bits - 2, 2);
        extra_bits += 2;
    }

    // Colour endpoint values: as many as fit between the header and the weights.
    int value_count = 0;
    for (int i = 0; i < partitions; i++) value_count += ((cems[i] >> 2) + 1) * 2;
    if (value_count > 18) goto invalid;
    int available = 128 - weight_bits - extra_bits - color_start;
    int cq = -1;
    for (int i = QUANT_COUNT - 1; i >= 4; i--) {  // ranges 6 and up
        if (sequence_bits(&quants[i], value_count) <= available) { cq = i; break; }
    }
    if (cq < 0) goto invalid;
    const Quant *cquant = &quants[cq];
    Item items[64];
    read_sequence(block, false, color_start, cquant, value_count, items);
    int values[18];
    for (int i = 0; i < value_count; i++) values[i] = unquantize_color(cquant, &items[i]);

    Color endpoints[4][2];
    int next = 0;
    for (int i = 0; i < partitions; i++) {
        if (!decode_endpoints(cems[i], values + next, &endpoints[i][0], &endpoints[i][1])) {
            // Modes 2, 3, 7, 11, 14 and 15 are HDR: a different block format's.
            fill(out, texels, 0xffff, 0, 0xffff, 0xffff);
            return -2;
        }
        next += ((cems[i] >> 2) + 1) * 2;
    }

    // Weights.
    Item witems[128];
    read_sequence(block, true, 0, wquant, weight_count, witems);
    int grid[2][12 * 12];
    for (int i = 0; i < gridx * gridy; i++) {
        grid[0][i] = unquantize_weight(wquant, &witems[i * plane_count]);
        if (dual) grid[1][i] = unquantize_weight(wquant, &witems[i * 2 + 1]);
    }

    // Each texel: infill the weights, find its partition, interpolate.
    int ds = (1024 + bw / 2) / (bw - 1), dt = (1024 + bh / 2) / (bh - 1);
    bool small = texels < 31;
    for (int y = 0; y < bh; y++)
        for (int x = 0; x < bw; x++) {
            int cs = ds * x, ct = dt * y;
            int gs = (cs * (gridx - 1) + 32) >> 6, gt = (ct * (gridy - 1) + 32) >> 6;
            int js = gs >> 4, fs = gs & 15, jt = gt >> 4, ft = gt & 15;
            int w[2] = {0, 0};
            for (int plane = 0; plane < plane_count; plane++) {
                int v0 = js + jt * gridx;
                int p00 = grid[plane][v0];
                int p01 = js + 1 < gridx ? grid[plane][v0 + 1] : 0;
                int p10 = jt + 1 < gridy ? grid[plane][v0 + gridx] : 0;
                int p11 = (js + 1 < gridx && jt + 1 < gridy) ? grid[plane][v0 + gridx + 1] : 0;
                int w11 = (fs * ft + 8) >> 4, w10 = ft - w11, w01 = fs - w11, w00 = 16 - fs - ft + w11;
                w[plane] = (p00 * w00 + p01 * w01 + p10 * w10 + p11 * w11 + 8) >> 4;
            }
            int part = partitions > 1 ? select_partition(seed, x, y, partitions, small) : 0;
            const Color *e0 = &endpoints[part][0], *e1 = &endpoints[part][1];
            int c0[4] = {e0->r, e0->g, e0->b, e0->a}, c1[4] = {e1->r, e1->g, e1->b, e1->a};
            uint16_t *pixel = out + (y * bw + x) * 4;
            for (int c = 0; c < 4; c++) {
                int weight = (dual && c == plane2_component) ? w[1] : w[0];
                int low = srgb && c < 3 ? 0x80 : c0[c], high = srgb && c < 3 ? 0x80 : c1[c];
                int v0 = (c0[c] << 8) | low, v1 = (c1[c] << 8) | high;
                pixel[c] = (uint16_t)((v0 * (64 - weight) + v1 * weight + 32) >> 6);
            }
        }
    return 0;

invalid:
    fill(out, texels, 0xffff, 0, 0xffff, 0xffff);
    return -1;
}

