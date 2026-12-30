// Intel macOS, link IOSurface and Foundation. Run under ulimit -n 56.
#import <Foundation/Foundation.h>
#import <IOSurface/IOSurface.h>
#import <mach/mach.h>

int main(void) {
    NSDictionary *properties = @{(id)kIOSurfaceWidth: @64, (id)kIOSurfaceHeight: @40,
                                 (id)kIOSurfaceBytesPerElement: @4, (id)kIOSurfaceBytesPerRow: @256};
    IOSurfaceRef first = IOSurfaceCreate((CFDictionaryRef)properties);
    if (!first) return 1;
    *(unsigned *)IOSurfaceGetBaseAddress(first) = 42;
    mach_port_t live = IOSurfaceCreateMachPort(first);
    [(id)first release];
    if (!live) return 2;

    for (int i = 0; i < 256; i++) {
        IOSurfaceRef frame = IOSurfaceCreate((CFDictionaryRef)properties);
        if (!frame) return 3;
        mach_port_t port = IOSurfaceCreateMachPort(frame);
        [(id)frame release];
        if (!port || mach_port_deallocate(mach_task_self(), port)) return 4;
        if (IOSurfaceLookupFromMachPort(port)) return 5;
    }

    IOSurfaceRef found = IOSurfaceLookupFromMachPort(live);
    if (!found || mach_port_deallocate(mach_task_self(), live)) return 6;
    if (*(unsigned *)IOSurfaceGetBaseAddress(found) != 42) return 7;
    [(id)found release];
    return 0;
}
