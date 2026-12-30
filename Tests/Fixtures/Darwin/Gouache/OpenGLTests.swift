import AppKit
import Dispatch
import Foundation
import OpenGL

// Pixel formats, contexts and views over Core OpenGL, and the option
// functions. Values were read back from the system's own AppKit on
// macOS 27.0.1 with the same calls.

// The option functions are not offered to Swift by the system's headers, so
// they are looked up by name.
private typealias OpenGLSetOption = @convention(c) (UInt32, GLint) -> Void
private typealias OpenGLGetOption = @convention(c) (UInt32, UnsafeMutablePointer<GLint>) -> Void
private typealias OpenGLGetVersion = @convention(c) (UnsafeMutablePointer<GLint>?, UnsafeMutablePointer<GLint>?) -> Void

private func openGLFunction<T>(_ name: String, as type: T.Type) -> T? {
    dlsym(UnsafeMutableRawPointer(bitPattern: -2), name).map { unsafeBitCast($0, to: type) }
}

func runOpenGLTests() {
    guard let NSOpenGLGetVersion = openGLFunction("NSOpenGLGetVersion", as: OpenGLGetVersion.self),
          let NSOpenGLGetOption = openGLFunction("NSOpenGLGetOption", as: OpenGLGetOption.self),
          let NSOpenGLSetOption = openGLFunction("NSOpenGLSetOption", as: OpenGLSetOption.self) else { return check(false, "the option functions") }
    var major: GLint = 0, minor: GLint = 0
    NSOpenGLGetVersion(&major, &minor)
    check(major == 1 && minor == 2, "the interface version: \(major).\(minor)")
    var option: GLint = -1
    NSOpenGLGetOption(501, &option)
    check(option == 5, "the format cache size starts at 5: \(option)")
    // Setting an option is not tried: the system's call waited forever on a lock in the test process.
    var unknown: GLint = 77
    NSOpenGLGetOption(9999, &unknown)
    check(unknown == 77, "a name that is not an option leaves the value")
    _ = NSOpenGLSetOption

    let attributes: [NSOpenGLPixelFormatAttribute] = [UInt32(NSOpenGLPFADoubleBuffer), UInt32(NSOpenGLPFADepthSize), 24, 0]
    guard let format = NSOpenGLPixelFormat(attributes: attributes) else { return check(false, "a double-buffered format") }
    check(format.cglPixelFormatObj != nil && format.numberOfVirtualScreens >= 1, "the format has a CGL format and screens")
    var double: GLint = 0
    format.getValues(&double, forAttribute: UInt32(NSOpenGLPFADoubleBuffer), forVirtualScreen: 0)
    check(double == 1, "the format is double-buffered")
    if let cgl = format.cglPixelFormatObj, let copy = NSOpenGLPixelFormat(cglPixelFormatObj: cgl) {
        check(copy.cglPixelFormatObj == cgl, "a format over a CGL format keeps it")
    } else {
        check(false, "a format over a CGL format")
    }
    let impossible: [NSOpenGLPixelFormatAttribute] = [UInt32(NSOpenGLPFARendererID), 0x7fff_ffff, 0]
    check(NSOpenGLPixelFormat(attributes: impossible) == nil, "no format for an unknown renderer")

    guard let context = NSOpenGLContext(format: format, share: nil) else { return check(false, "a context") }
    check(context.pixelFormat === format && context.cglContextObj != nil, "the context keeps its format")
    check(context.view == nil, "no view yet")
    NSOpenGLContext.clearCurrentContext()
    check(NSOpenGLContext.current == nil, "nothing current")
    context.makeCurrentContext()
    check(NSOpenGLContext.current === context && CGLGetCurrentContext() == context.cglContextObj, "the context is current")
    var interval: GLint = 1
    context.setValues(&interval, for: .swapInterval)
    var read: GLint = -1
    context.getValues(&read, for: .swapInterval)
    check(read == 1, "the swap interval is kept: \(read)")
    check(context.currentVirtualScreen == 0, "virtual screen 0")
    context.flushBuffer()
    NSOpenGLContext.clearCurrentContext()
    check(NSOpenGLContext.current == nil, "nothing current after clearing")

    // A serial queue can change worker threads between video frames.
    // Leave the context current in the worker, then reuse it on main.
    if let handle = context.cglContextObj {
        let address = UInt(bitPattern: handle)
        let queue = DispatchQueue(label: "Gouache.OpenGL")
        let ready = DispatchSemaphore(value: 0)
        queue.async {
            let gl = CGLContextObj(bitPattern: address)!
            CGLLockContext(gl)
            CGLSetCurrentContext(gl)
            CGLLockContext(gl)
            CGLUnlockContext(gl)
            CGLUnlockContext(gl)
            if CGLGetCurrentContext() == gl { ready.signal() }
        }
        check(ready.wait(timeout: .now() + 5) == .success, "unlock keeps the context current in the worker")
        queue.sync {} // Wait for the entire work item to return.
        context.makeCurrentContext()
        check(CGLGetCurrentContext() == handle, "main can acquire the worker's offscreen context")
        NSOpenGLContext.clearCurrentContext()
    }

    let view = NSOpenGLView(frame: NSRect(x: 0, y: 0, width: 40, height: 30), pixelFormat: format)
    check(view?.pixelFormat === format, "the view keeps its format")
    let viewContext = view?.openGLContext
    check(viewContext != nil, "the view has a context")
    check(viewContext?.view == nil, "the view's context does not report the view")
    check(viewContext?.pixelFormat === format, "the view's context has its format")
    check(view?.openGLContext === viewContext, "the view's context is made once")
    view?.clearGLContext()
    check(view?.openGLContext !== viewContext, "a new context after clearing")
    check(NSOpenGLView.defaultPixelFormat().cglPixelFormatObj != nil, "a default format")
}
