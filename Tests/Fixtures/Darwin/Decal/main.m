// MetalKit's texture loader reading PVR files: eight-bit RGBA, from data
// and from a file, with its color space and origin, and PVRTC. The files
// are made here.

#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <MetalKit/MetalKit.h>
#include <stdio.h>

static void say(NSString *line) {
    printf("%s\n", line.UTF8String);
    fflush(stdout);
}

static NSData *pvr(uint64_t format, uint32_t colorSpace, uint32_t width, uint32_t height, const void *bytes, size_t length) {
    uint32_t header[13] = { 0x03525650, 0, (uint32_t)format, (uint32_t)(format >> 32), colorSpace, 0,
                            height, width, 1, 1, 1, 1, 0 };
    NSMutableData *data = [NSMutableData dataWithBytes:header length:sizeof header];
    [data appendBytes:bytes length:length];
    return data;
}

static void report(NSString *name, id<MTLTexture> texture, NSError *error, BOOL pixels) {
    if (!texture) {
        say([NSString stringWithFormat:@"%@: none%@", name, error ? @", with an error" : @""]);
        return;
    }
    NSMutableString *line = [NSMutableString stringWithFormat:@"%@: %lu by %lu", name,
                             (unsigned long)texture.width, (unsigned long)texture.height];
    if (pixels) {
        uint8_t out[4 * 2 * 4] = { 0 };
        [texture getBytes:out bytesPerRow:16 fromRegion:MTLRegionMake2D(0, 0, 4, 2) mipmapLevel:0];
        [line appendFormat:@", format %lu,", (unsigned long)texture.pixelFormat];
        for (int i = 0; i < (int)sizeof out; i++) [line appendFormat:@" %02x", out[i]];
    }
    say(line);
}

int main(void) {
    @autoreleasepool {
        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        MTKTextureLoader *loader = [[MTKTextureLoader alloc] initWithDevice:device];
        uint64_t rgba8888 = 0x0808080861626772ull;
        // Partly transparent colors, which show that nothing is premultiplied.
        uint8_t texels[4 * 2 * 4];
        for (int i = 0; i < (int)sizeof texels; i++) texels[i] = (uint8_t)(i * 7 + 3);
        NSDictionary *shared = @{ MTKTextureLoaderOptionTextureStorageMode: @(MTLStorageModeShared) };
        NSDictionary *flipped = @{ MTKTextureLoaderOptionTextureStorageMode: @(MTLStorageModeShared),
                                   MTKTextureLoaderOptionOrigin: MTKTextureLoaderOriginFlippedVertically };
        NSError *error = nil;
        NSData *linear = pvr(rgba8888, 0, 4, 2, texels, sizeof texels);

        report(@"linear", [loader newTextureWithData:linear options:shared error:&error], error, YES);
        report(@"sRGB", [loader newTextureWithData:pvr(rgba8888, 1, 4, 2, texels, sizeof texels) options:shared error:&error], error, YES);
        report(@"flipped", [loader newTextureWithData:linear options:flipped error:&error], error, YES);

        NSURL *url = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:@"decal.pvr"]];
        [linear writeToURL:url atomically:YES];
        report(@"from a file", [loader newTextureWithContentsOfURL:url options:shared error:&error], error, YES);
        [[NSFileManager defaultManager] removeItemAtURL:url error:nil];

        // PVRTC, four bits a pixel: four blocks, 8 by 8.
        uint32_t blocks[8] = { 0, 0xFFFFFFFF, 0, 0xFFFFFFFF, 0, 0xFFFFFFFF, 0, 0xFFFFFFFF };
        report(@"PVRTC", [loader newTextureWithData:pvr(3, 0, 8, 8, blocks, sizeof blocks) options:shared error:&error], error, NO);
    }
    return 0;
}
