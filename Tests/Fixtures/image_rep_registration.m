// Intel macOS, link AppKit and OpenCL.
#import <AppKit/AppKit.h>
#import <OpenCL/opencl.h>

@interface TestImageRep : NSImageRep
@end
@implementation TestImageRep
@end

int main(void) {
    [NSApplication sharedApplication];
    cl_uint platforms = 1;
    if (clGetPlatformIDs(0, NULL, &platforms) == CL_SUCCESS || platforms != 0) return 1;
    if (!NSTextKit1ListMarkerFormatDocumentOption) return 2;
    NSArray *windows = [NSWindow windowNumbersWithOptions:0];
    if (!windows || [windows count] != 0) return 3;
    Class rep = [TestImageRep class];
    NSArray *before = [NSImageRep registeredImageRepClasses];
    if (![before containsObject:[NSBitmapImageRep class]] || [before containsObject:rep]) return 4;
    [NSImageRep registerImageRepClass:rep];
    [NSImageRep registerImageRepClass:rep];
    NSArray *during = [NSImageRep registeredImageRepClasses];
    if ([during count] != [before count] + 1 || ![during containsObject:rep]) return 5;
    [NSImageRep unregisterImageRepClass:rep];
    if ([[NSImageRep registeredImageRepClasses] containsObject:rep]) return 6;
    if (![during containsObject:rep] || [before containsObject:rep]) return 7;
    return 0;
}
