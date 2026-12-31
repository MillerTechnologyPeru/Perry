// Intel macOS, link Metal and Foundation. Requires a Metal device and source compiler.
#import <Metal/Metal.h>

int main(void) {
    id<MTLDevice> device = MTLCreateSystemDefaultDevice();
    if (!device) return 1;
    NSString *source = @"#include <metal_stdlib>\nusing namespace metal;\n"
                       @"fragment float4 solid() { return float4(1.0); }";
    id<MTLLibrary> library = [device newLibraryWithSource:source options:nil error:NULL];
    if (!library) return 2;
    id<MTLFunction> function = [library newFunctionWithName:@"solid"];
    if (!function) return 3;
    NSDictionary *constants = [function functionConstantsDictionary];
    if (!constants || [constants count] != 0) return 4;
    if ([constants objectForKey:@"missing"]) return 5;
    return 0;
}
