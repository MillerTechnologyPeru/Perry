// ASTC files (.astc): a 16-byte header, then the image's blocks.

#include "CPerryImageIO.h"
#include "CPerryASTC.h"

#include <stdlib.h>
#include <string.h>

int perry_astc_decode(const uint8_t *data, size_t size, perry_decoded *out) {
    memset(out, 0, sizeof(*out));
    if (size < 16 || data[0] != 0x13 || data[1] != 0xab || data[2] != 0xa1 || data[3] != 0x5c) return 0;
    int bw = data[4], bh = data[5];
    uint32_t width = data[7] | data[8] << 8 | (uint32_t)data[9] << 16;
    uint32_t height = data[10] | data[11] << 8 | (uint32_t)data[12] << 16;
    uint32_t depth = data[13] | data[14] << 8 | (uint32_t)data[15] << 16;
    if (data[6] != 1 || depth != 1 || width == 0 || height == 0 || !perry_astc_footprint_is_valid(bw, bh)) return 0;
    if (width > 16384 || height > 16384) return 0;
    uint64_t blocks_x = (width + bw - 1) / bw, blocks_y = (height + bh - 1) / bh;
    if ((size - 16) / 16 < blocks_x * blocks_y) return 0;
    uint8_t *rgba = malloc((size_t)width * height * 4);
    if (!rgba) return 0;
    int has_alpha = 0;
    for (uint32_t by = 0; by < blocks_y; by++)
        for (uint32_t bx = 0; bx < blocks_x; bx++) {
            uint16_t texels[12 * 12 * 4];
            perry_astc_decode_block(data + 16 + (by * blocks_x + bx) * 16, bw, bh, texels);
            for (int y = 0; y < bh && by * bh + y < height; y++)
                for (int x = 0; x < bw && bx * bw + x < width; x++) {
                    uint8_t *pixel = rgba + ((size_t)(by * bh + y) * width + bx * bw + x) * 4;
                    for (int c = 0; c < 4; c++) pixel[c] = (uint8_t)((texels[(y * bw + x) * 4 + c] * 255u + 32767u) / 65535u);
                    if (pixel[3] != 255) has_alpha = 1;
                }
        }
    out->has_alpha = has_alpha;
    out->components = 3;
    out->depth = 8;
    out->dpi_x = out->dpi_y = 72;
    out->frames = calloc(1, sizeof(perry_frame));
    if (!out->frames) { free(rgba); return 0; }
    out->frames[0] = (perry_frame){rgba, (int)width, (int)height, 0};
    out->count = 1;
    out->orientation = 1;
    out->loop_count = -1;
    return 1;
}
