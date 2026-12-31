// Run under Xvfb with Mesa llvmpipe and SDL's EGL backend.
#import <AppKit/AppKit.h>
#import <OpenGL/gl.h>

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        for (int requested = 8; requested >= 4; requested /= 2) {
            NSOpenGLPixelFormatAttribute attributes[] = {
                NSOpenGLPFADoubleBuffer, NSOpenGLPFAAlphaSize, 8,
                NSOpenGLPFADepthSize, 16, NSOpenGLPFAStencilSize, 1,
                NSOpenGLPFAMultisample, NSOpenGLPFASampleBuffers, 1,
                NSOpenGLPFASamples, requested, 0
            };
            NSOpenGLPixelFormat *format = [[NSOpenGLPixelFormat alloc] initWithAttributes:attributes];
            GLint selected = 0;
            [format getValues:&selected forAttribute:NSOpenGLPFASamples forVirtualScreen:0];
            if (selected != 4) return 1;
            NSOpenGLContext *context = [[NSOpenGLContext alloc] initWithFormat:format shareContext:nil];
            [context makeCurrentContext];
            if (!context || [NSOpenGLContext currentContext] != context || !glGetString(GL_VERSION)) return 2;
            GLint actual = 0;
            glGetIntegerv(GL_SAMPLES, &actual);
            if (actual != selected) return 3;
            [NSOpenGLContext clearCurrentContext];
        }
    }
    return 0;
}
