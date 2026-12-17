// ImageIO reading an ASTC file: its type, size and pixels, for several
// footprints and for sizes that end in part of a block.
#import <Foundation/Foundation.h>
#import <ImageIO/ImageIO.h>
#import <CoreGraphics/CoreGraphics.h>
#import <AppleTextureEncoder.h>

static uint64_t seed = 0x2545f4914f6cdd1dull;
static uint32_t next(void) {
    seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17;
    return (uint32_t)(seed >> 16);
}

int main(int argc, char **argv) {
    @autoreleasepool {
        static const int footprint[][2] = {{4, 4}, {6, 6}, {8, 5}, {10, 8}, {12, 12}};
        static const unsigned sizes[][2] = {{16, 8}, {13, 9}, {30, 11}, {21, 17}, {25, 26}};
        for (int f = 0; f < 5; f++) {
            int bw = footprint[f][0], bh = footprint[f][1];
            unsigned w = sizes[f][0], h = sizes[f][1], bx = (w + bw - 1) / bw, by = (h + bh - 1) / bh;
            at_block_format_t format = bw == 4 ? at_block_format_astc_4x4_ldr : bw == 6 ? at_block_format_astc_6x6_ldr :
                bw == 8 ? at_block_format_astc_8x5_ldr : bw == 10 ? at_block_format_astc_10x8_ldr : at_block_format_astc_12x12_ldr;
            at_encoder_t decoder = at_encoder_create(at_texel_format_rgba8_unorm, at_alpha_not_premultiplied, format,
                                                     at_alpha_not_premultiplied, NULL);
            NSMutableData *file = [NSMutableData data];
            uint8_t header[16] = {0x13, 0xab, 0xa1, 0x5c, (uint8_t)bw, (uint8_t)bh, 1, (uint8_t)w, 0, 0, (uint8_t)h, 0, 0, 1, 0, 0};
            [file appendBytes:header length:16];
            for (unsigned i = 0; i < bx * by; i++) {
                uint8_t block[16], out[12 * 12 * 4];
                do {
                    for (int k = 0; k < 16; k++) block[k] = (uint8_t)next();
                    block[0] = (block[0] & ~3) | 2; block[1] &= 0x1f;
                    at_block_buffer_t source = {block, 16, 16};
                    at_texel_region_t destination = {out, {(uint32_t)bw, (uint32_t)bh, 1}, (size_t)bw * 4, (size_t)bw * bh * 4};
                    if (at_encoder_decompress_texels(decoder, &source, &destination, at_flags_default) == 0) break;
                } while (1);
                [file appendBytes:block length:16];
            }
            CGImageSourceRef source = CGImageSourceCreateWithData((__bridge CFDataRef)file, NULL);
            printf("astc %dx%d: type %s count %zu\n", bw, bh, source ? [(__bridge NSString *)CGImageSourceGetType(source) UTF8String] : "none",
                   source ? CGImageSourceGetCount(source) : 0);
            CGImageRef image = source ? CGImageSourceCreateImageAtIndex(source, 0, NULL) : NULL;
            if (!image) { printf("  no image\n"); continue; }
            printf("  %zux%zu\n", CGImageGetWidth(image), CGImageGetHeight(image));
            // The pixels, drawn into a known layout.
            size_t rowBytes = w * 4;
            uint8_t *pixels = calloc(rowBytes * h, 1);
            CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
            CGContextRef context = CGBitmapContextCreate(pixels, w, h, 8, rowBytes, space,
                                                         (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
            CGContextDrawImage(context, CGRectMake(0, 0, w, h), image);
            uint64_t hash = 1469598103934665603ull;
            for (size_t i = 0; i < rowBytes * h; i++) hash = (hash ^ pixels[i]) * 1099511628211ull;
            printf("  pixels %016llx\n", (unsigned long long)hash);
            CGContextRelease(context);
            CGColorSpaceRelease(space);
            CGImageRelease(image);
            free(pixels);
            CFRelease(source);
        }
        // Not an ASTC file: the right magic, an unknown footprint.
        uint8_t bad[32] = {0x13, 0xab, 0xa1, 0x5c, 7, 7, 1, 8, 0, 0, 8, 0, 0, 1, 0, 0};
        NSData *data = [NSData dataWithBytes:bad length:32];
        CGImageSourceRef source = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
        CGImageRef image = source ? CGImageSourceCreateImageAtIndex(source, 0, NULL) : NULL;
        printf("bad footprint: image %d\n", image != NULL);
    }
    return 0;
}
