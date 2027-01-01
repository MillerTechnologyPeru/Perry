// A command buffer's handlers, and a drawable presented from one. Handlers
// may be added while an encoder is open. A drawable told to present from
// the scheduled handler, as Unity does, is shown once the work that draws
// it is done. Nothing here depends on which GPU it is.

#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <QuartzCore/QuartzCore.h>
#include <stdatomic.h>
#include <stdio.h>

static void say(NSString *line) {
    printf("%s\n", line.UTF8String);
    fflush(stdout);
}

static NSString *yes(BOOL value) { return value ? @"yes" : @"no"; }

int main(void) {
    @autoreleasepool {
        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        say([NSString stringWithFormat:@"device: %@", yes(device != nil)]);
        if (!device) return 1;
        id<MTLCommandQueue> queue = [device newCommandQueue];

        CAMetalLayer *layer = [CAMetalLayer layer];
        layer.device = device;
        layer.pixelFormat = MTLPixelFormatBGRA8Unorm;
        layer.framebufferOnly = NO;
        layer.drawableSize = CGSizeMake(64, 32);

        // More frames than the layer has drawables: each must come back.
        int handlers = 0, ordered = 0, drawn = 0, drawables = 0;
        for (int frame = 0; frame < 6; frame++) {
            @autoreleasepool {
                id<CAMetalDrawable> drawable = [layer nextDrawable];
                if (!drawable) continue;
                drawables++;
                MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
                pass.colorAttachments[0].texture = drawable.texture;
                pass.colorAttachments[0].loadAction = MTLLoadActionClear;
                pass.colorAttachments[0].storeAction = MTLStoreActionStore;
                pass.colorAttachments[0].clearColor = MTLClearColorMake(1, 0, 0, 1);

                id<MTLBuffer> pixels = [device newBufferWithLength:64 * 32 * 4 options:MTLResourceStorageModeShared];
                id<MTLCommandBuffer> buffer = [queue commandBuffer];
                __block atomic_int scheduled = 0, completed = 0, first = 0;
                dispatch_semaphore_t done = dispatch_semaphore_create(0);
                [buffer addScheduledHandler:^(id<MTLCommandBuffer> which) {
                    if (!atomic_load(&completed)) atomic_store(&first, 1);
                    [drawable present];
                    atomic_fetch_add(&scheduled, 1);
                }];
                id<MTLRenderCommandEncoder> encoder = [buffer renderCommandEncoderWithDescriptor:pass];
                [buffer addCompletedHandler:^(id<MTLCommandBuffer> which) {
                    atomic_fetch_add(&completed, 1);
                    dispatch_semaphore_signal(done);
                }];
                [encoder endEncoding];
                id<MTLBlitCommandEncoder> blit = [buffer blitCommandEncoder];
                [blit copyFromTexture:drawable.texture sourceSlice:0 sourceLevel:0 sourceOrigin:MTLOriginMake(0, 0, 0)
                           sourceSize:MTLSizeMake(64, 32, 1) toBuffer:pixels destinationOffset:0
                    destinationBytesPerRow:64 * 4 destinationBytesPerImage:64 * 32 * 4];
                [blit endEncoding];
                [buffer commit];
                long late = dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC));
                if (!late && atomic_load(&scheduled) == 1 && atomic_load(&completed) == 1) handlers++;
                ordered += atomic_load(&first);
                const unsigned char *pixel = pixels.contents;
                if (pixel[0] == 0 && pixel[1] == 0 && pixel[2] == 255 && pixel[3] == 255) drawn++;
            }
        }
        say([NSString stringWithFormat:@"drawables: %d", drawables]);
        say([NSString stringWithFormat:@"both handlers called once: %d", handlers]);
        say([NSString stringWithFormat:@"scheduled before completed: %d", ordered]);
        say([NSString stringWithFormat:@"frames drawn: %d", drawn]);
    }
    return 0;
}
