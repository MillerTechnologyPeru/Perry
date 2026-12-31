// Intel macOS, link Metal and Foundation. No Metal device needed.
#import <Metal/Metal.h>

@interface MTLTextureDescriptor (TextureUsage)
- (void)setTextureUsage:(MTLTextureUsage)usage;
- (MTLTextureUsage)textureUsage;
@end

int main(void) {
    MTLTextureDescriptor *descriptor = [MTLTextureDescriptor new];
    MTLTextureUsage flags = MTLTextureUsageShaderRead | MTLTextureUsageRenderTarget;
    [descriptor setTextureUsage:flags];
    if (descriptor.usage != flags) return 1;
    MTLTextureDescriptor *copy = [descriptor copy];
    descriptor.usage = MTLTextureUsageShaderWrite;
    if ([descriptor textureUsage] != MTLTextureUsageShaderWrite) return 2;
    if ([copy textureUsage] != flags) return 3;
    [copy setTextureUsage:MTLTextureUsageUnknown];
    if (copy.usage != MTLTextureUsageUnknown || descriptor.usage != MTLTextureUsageShaderWrite) return 4;
    return 0;
}
