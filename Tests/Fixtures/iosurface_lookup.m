#import <Foundation/Foundation.h>
#import <IOSurface/IOSurface.h>

int main(void) {
    NSDictionary *properties = @{(id)kIOSurfaceWidth: @64, (id)kIOSurfaceHeight: @40,
                                 (id)kIOSurfaceBytesPerElement: @4};
    IOSurfaceRef source = IOSurfaceCreate((CFDictionaryRef)properties);
    if (!source || IOSurfaceLookup(0)) return 1;
    IOSurfaceID identifier = IOSurfaceGetID(source);
    IOSurfaceRef copy = IOSurfaceLookup(identifier);
    if (!copy || IOSurfaceGetID(copy) != identifier) return 2;
    unsigned char *bytes = IOSurfaceGetBaseAddress(source);
    if (!bytes || bytes != IOSurfaceGetBaseAddress(copy)) return 3;
    bytes[0] = 42;
    CFRelease(source);
    if (*(unsigned char *)IOSurfaceGetBaseAddress(copy) != 42) return 4;
    CFRelease(copy);
    return 0;
}
