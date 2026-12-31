// Intel macOS, link AppKit and OpenGL. Run on a private display.
// A layer may move its offscreen context from main to a serial worker.
#import <AppKit/AppKit.h>
#import <OpenGL/gl.h>
#import <OpenGL/OpenGL.h>
#import <dispatch/dispatch.h>
#include <stdatomic.h>

static _Atomic int result;

static void draw(void *pointer) {
    CGLContextObj context = pointer;
    int ok = CGLSetCurrentContext(context) == kCGLNoError &&
             CGLGetCurrentContext() == context && glGetString(GL_VERSION);
    CGLSetCurrentContext(NULL);
    result = ok ? 1 : -1;
}

int main(void) {
    [NSApplication sharedApplication];
    CGLPixelFormatAttribute attrs[] = { kCGLPFAColorSize, 24, kCGLPFAAlphaSize, 8, 0 };
    CGLPixelFormatObj format = NULL;
    GLint count = 0;
    CGLContextObj context = NULL;
    if (CGLChoosePixelFormat(attrs, &format, &count) || !format) return 1;
    if (CGLCreateContext(format, NULL, &context) || !context) return 2;
    dispatch_queue_t queue = dispatch_queue_create("handoff", DISPATCH_QUEUE_SERIAL);
    for (int cycle = 0; cycle < 3; cycle++) {
        if (CGLSetCurrentContext(context) || CGLGetCurrentContext() != context) return 3;
        result = 0;
        dispatch_async_f(queue, context, draw);
        for (int i = 0; i < 300 && !result; i++) {
            [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
        }
        if (result != 1) return 4;
    }
    CGLReleaseContext(context);
    CGLReleasePixelFormat(format);
    return 0;
}
