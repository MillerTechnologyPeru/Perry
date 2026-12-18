#ifndef CPERRYASTC_H
#define CPERRYASTC_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

/// Decodes one 128-bit LDR ASTC block of 2D texels `width` by `height`
/// (each from 4 to 12, in the footprints ASTC defines) to RGBA, each channel
/// a 16-bit unorm value, row by row into `out` (width * height * 4 values).
/// Returns 0; -1 if the block is not a valid encoding; or -2 if it needs the
/// HDR block formats. `out` then holds the error colour, opaque magenta.
int perry_astc_decode_block(const uint8_t block[16], int width, int height, uint16_t *out);

/// The same for the sRGB variant of the format: colour endpoints expand with 0x80 below them rather than a
/// copy of their top byte, and `out` keeps the sRGB-encoded values.
int perry_astc_decode_block_srgb(const uint8_t block[16], int width, int height, int srgb, uint16_t *out);

/// Whether width by height is one of ASTC's 2D block footprints.
int perry_astc_footprint_is_valid(int width, int height);


/// Encodes width x height texels (8-bit RGBA, row-major, at most 12 x 12) to one valid LDR block.
void perry_astc_encode_block(const uint8_t *rgba, int width, int height, uint8_t block[16]);

// MARK: - Apple Texture Encoder (libate)

/// at_size_t, at_texel_region_t and at_block_buffer_t, as AppleTextureEncoder.h lays them out.
typedef struct perry_ate_size { uint32_t x, y, z; } perry_ate_size;
typedef struct perry_ate_texel_region {
    void *texels;
    perry_ate_size valid_size;
    size_t row_bytes;
    size_t slice_bytes;
} perry_ate_texel_region;
typedef struct perry_ate_block_buffer {
    void *blocks;
    size_t row_bytes;
    size_t slice_bytes;
} perry_ate_block_buffer;

/// The texel formats, alpha types and block formats of AppleTextureEncoder.h, by value.
enum { PERRY_ATE_TEXEL_FORMAT_COUNT = 11, PERRY_ATE_BLOCK_FORMAT_COUNT = 43 };

/// A block format's footprint in texels, for the ASTC LDR formats (1...14); 0 for any other format.
int perry_ate_block_footprint(unsigned long block_format, int *width, int *height);

/// at_encoder_decompress_texels for an encoder with these formats: 0, or an at_error_t.
long perry_ate_decompress(unsigned long texel_format, unsigned long texel_alpha, unsigned long block_format,
                          unsigned long block_alpha, uint64_t flags, const perry_ate_block_buffer *src,
                          const perry_ate_texel_region *dest);


/// at_encoder_compress_texels: 0, or an at_error_t in `*error`. Returns the mean square error per texel.
float perry_ate_compress(unsigned long texel_format, unsigned long texel_alpha, unsigned long block_format,
                         unsigned long block_alpha, uint64_t flags, const perry_ate_texel_region *src,
                         const perry_ate_block_buffer *dest, long *error);


/// The provider's registry of encoder objects, by address.
int perry_ate_valid(uint32_t texel_format, uint32_t texel_alpha, uint32_t block_format, uint32_t block_alpha);
void perry_ate_register(const void *object, uint32_t texel_format, uint32_t texel_alpha, uint32_t block_format,
                        uint32_t block_alpha);
void perry_ate_unregister(const void *object);

#endif
