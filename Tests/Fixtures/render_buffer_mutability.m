// A buffer slot's mutability belongs to its shader stage and pipeline.
#import <Metal/Metal.h>

int main(void) {
    MTLRenderPipelineDescriptor *pipeline = [MTLRenderPipelineDescriptor new];
    if (!pipeline.vertexBuffers || !pipeline.fragmentBuffers) return 1;
    pipeline.vertexBuffers[3].mutability = MTLMutabilityImmutable;
    if (pipeline.vertexBuffers[3].mutability != MTLMutabilityImmutable) return 2;
    if (pipeline.fragmentBuffers[3].mutability != MTLMutabilityDefault) return 3;
    pipeline.fragmentBuffers[3].mutability = MTLMutabilityMutable;
    MTLRenderPipelineDescriptor *copy = [pipeline copy];
    copy.vertexBuffers[3].mutability = MTLMutabilityMutable;
    if (pipeline.vertexBuffers[3].mutability != MTLMutabilityImmutable) return 4;
    [pipeline reset];
    if (pipeline.vertexBuffers[3].mutability != MTLMutabilityDefault ||
        pipeline.fragmentBuffers[3].mutability != MTLMutabilityDefault) return 5;
    if (copy.fragmentBuffers[3].mutability != MTLMutabilityMutable) return 6;
    return 0;
}
