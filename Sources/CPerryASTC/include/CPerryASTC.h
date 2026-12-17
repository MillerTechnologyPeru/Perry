#ifndef CPERRYASTC_H
#define CPERRYASTC_H

#include <stdint.h>

/// Decodes one 128-bit LDR ASTC block of 2D texels `width` by `height`
/// (each from 4 to 12, in the footprints ASTC defines) to RGBA, each channel
/// a 16-bit unorm value, row by row into `out` (width * height * 4 values).
/// Returns 0; -1 if the block is not a valid encoding; or -2 if it needs the
/// HDR block formats. `out` then holds the error colour, opaque magenta.
int perry_astc_decode_block(const uint8_t block[16], int width, int height, uint16_t *out);

/// Whether width by height is one of ASTC's 2D block footprints.
int perry_astc_footprint_is_valid(int width, int height);

#endif
