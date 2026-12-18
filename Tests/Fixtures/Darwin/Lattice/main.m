// libate: the texture encoder's decoding of ASTC's LDR blocks, in each texel
// format and footprint, its encoders' properties, and a round trip through
// its encoder.
#import <Foundation/Foundation.h>
#import <AppleTextureEncoder.h>

static uint64_t seed = 0x9e3779b97f4a7c15ull;
static uint32_t next(void) {
    seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17;
    return (uint32_t)(seed >> 16);
}

static uint64_t hash(const uint8_t *bytes, size_t length) {
    uint64_t h = 1469598103934665603ull;
    for (size_t i = 0; i < length; i++) h = (h ^ bytes[i]) * 1099511628211ull;
    return h;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        static const int footprint[14][2] = {{4,4},{5,4},{5,5},{6,5},{6,6},{8,5},{8,6},{8,8},{10,5},{10,6},{10,8},{10,10},{12,10},{12,12}};
        static const struct { at_texel_format_t format; int bytes; const char *name; } texels[] = {
            {at_texel_format_rgba8_unorm, 4, "rgba8"}, {at_texel_format_bgra8_unorm, 4, "bgra8"}, {at_texel_format_l8_unorm, 1, "l8"},
            {at_texel_format_la8_unorm, 2, "la8"}, {at_texel_format_l16_unorm, 2, "l16"}, {at_texel_format_rgba16_unorm, 8, "rgba16"},
            {at_texel_format_rgba16_float, 8, "rgba16f"}, {at_texel_format_l16_float, 2, "l16f"},
        };
        for (int f = 0; f < 14; f++) {
            int bw = footprint[f][0], bh = footprint[f][1];
            at_encoder_t probe = at_encoder_create(at_texel_format_rgba8_unorm, at_alpha_not_premultiplied,
                                                   (at_block_format_t)(f + 1), at_alpha_not_premultiplied, NULL);
            at_size_t dims = at_encoder_get_block_dimensions(probe);
            at_size_t counts = at_encoder_get_block_counts(probe, (at_size_t){100, 37, 1});
            printf("astc %dx%d: dims %ux%u counts %ux%u block %zu monolithic %d/%d\n", bw, bh, dims.x, dims.y, counts.x, counts.y,
                   at_encoder_get_block_size(probe), at_encoder_is_compression_monolithic(probe, 0),
                   at_encoder_is_decompression_monolithic(probe, 0));

            // Valid blocks: those the decoder takes.
            enum { count = 24 };
            uint8_t blocks[count][16];
            int made = 0;
            at_encoder_t decoder = at_encoder_create(at_texel_format_rgba8_unorm, at_alpha_not_premultiplied,
                                                     (at_block_format_t)(f + 1), at_alpha_not_premultiplied, NULL);
            while (made < count) {
                uint8_t block[16];
                for (int i = 0; i < 16; i++) block[i] = (uint8_t)next();
                block[0] = (block[0] & ~3) | 2; block[1] &= 0x1f;
                uint8_t out[12 * 12 * 4];
                at_block_buffer_t source = {block, 16, 16};
                at_texel_region_t destination = {out, {(uint32_t)bw, (uint32_t)bh, 1}, (size_t)bw * 4, (size_t)bw * bh * 4};
                if (at_encoder_decompress_texels(decoder, &source, &destination, at_flags_default) == 0) memcpy(blocks[made++], block, 16);
            }
            for (size_t t = 0; t < sizeof texels / sizeof *texels; t++) {
                at_encoder_t enc = at_encoder_create(texels[t].format, at_alpha_not_premultiplied, (at_block_format_t)(f + 1),
                                                     at_alpha_not_premultiplied, NULL);
                size_t row = (size_t)bw * texels[t].bytes;
                uint8_t out[12 * 12 * 8];
                memset(out, 0, sizeof out);
                at_block_buffer_t source = {blocks, 16, 16 * count};
                int errors = 0;
                uint64_t h = 1469598103934665603ull;
                for (int i = 0; i < count; i++) {
                    at_block_buffer_t one = {blocks[i], 16, 16};
                    at_texel_region_t destination = {out, {(uint32_t)bw, (uint32_t)bh, 1}, row, row * bh};
                    errors += at_encoder_decompress_texels(enc, &one, &destination, at_flags_default) != 0;
                    h ^= hash(out, row * bh) + 0x9e3779b97f4a7c15ull + (h << 6) + (h >> 2);
                }
                (void)source;
                printf("  %-8s errors %d hash %016llx\n", texels[t].name, errors, (unsigned long long)h);
            }
        }

        // Void extent blocks and an invalid one.
        at_encoder_t enc = at_encoder_create(at_texel_format_rgba8_unorm, at_alpha_not_premultiplied, at_block_format_astc_4x4_ldr,
                                             at_alpha_not_premultiplied, NULL);
        uint8_t void_block[16] = {0xfc, 0xfd, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0x00, 0x40, 0x00, 0x80, 0x00, 0xc0, 0xff, 0xff};
        uint8_t out[64];
        at_block_buffer_t source = {void_block, 16, 16};
        at_texel_region_t destination = {out, {4, 4, 1}, 16, 64};
        printf("void %d: %02x %02x %02x %02x\n", (int)at_encoder_decompress_texels(enc, &source, &destination, at_flags_default),
               out[0], out[1], out[2], out[3]);
        uint8_t reserved[16] = {0};
        source.blocks = reserved;
        printf("reserved %d\n", (int)at_encoder_decompress_texels(enc, &source, &destination, at_flags_default));

        // Formats the library has no encoder for.
        printf("create %d %d %d %d %d\n", at_encoder_create(0, 0, 1, 0, NULL) != NULL, at_encoder_create(11, 0, 1, 0, NULL) != NULL,
               at_encoder_create(at_texel_format_rgba8_unorm, 0, 0, 0, NULL) != NULL,
               at_encoder_create(at_texel_format_rgba8_unorm, 3, 1, 0, NULL) != NULL,
               at_encoder_create(at_texel_format_rgba8_unorm, 0, 1, 3, NULL) != NULL);

        // A gradient through the encoder and back: the same shape, not the same blocks.
        for (int footprint_index = 0; footprint_index < 3; footprint_index++) {
            at_block_format_t format = footprint_index == 0 ? at_block_format_astc_4x4_ldr : footprint_index == 1 ? at_block_format_astc_8x8_ldr : at_block_format_astc_6x6_ldr;
            at_encoder_t codec = at_encoder_create(at_texel_format_rgba8_unorm, at_alpha_not_premultiplied, format,
                                                   at_alpha_not_premultiplied, NULL);
            enum { width = 30, height = 21 };
            static uint8_t image[width * height * 4] __attribute__((aligned(16))), back[width * height * 4] __attribute__((aligned(16))), packed[8 * 6 * 16] __attribute__((aligned(16)));
            for (int y = 0; y < height; y++)
                for (int x = 0; x < width; x++) {
                    uint8_t *p = image + (y * width + x) * 4;
                    p[0] = x * 255 / width; p[1] = y * 255 / height; p[2] = (x + y) * 255 / (width + height); p[3] = 255;
                }
            at_size_t counts = at_encoder_get_block_counts(codec, (at_size_t){width, height, 1});
            at_texel_region_t texelRegion = {image, {width, height, 1}, width * 4, width * height * 4};
            at_block_buffer_t blockRegion = {packed, counts.x * 16, counts.x * counts.y * 16};
            float result = at_encoder_compress_texels(codec, &texelRegion, &blockRegion, 1.0f, at_flags_default);
            at_texel_region_t backRegion = {back, {width, height, 1}, width * 4, width * height * 4};
            int status = result < 0 ? 0 : at_encoder_decompress_texels(codec, &blockRegion, &backRegion, at_flags_default);
            double error = 0;
            for (int i = 0; i < width * height * 4; i++) error += ((double)back[i] - image[i]) * ((double)back[i] - image[i]);
            error /= width * height * 4;
            printf("round trip %d: compress %s status %d close %d\n", footprint_index, result < 0 ? "refused" : "ok", status, error < 400);
        }
    }
    return 0;
}
