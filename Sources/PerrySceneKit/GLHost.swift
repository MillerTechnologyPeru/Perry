import Glibc
import PerryObjCInterop

// OpenGL ES, as SceneKit's and SpriteKit's renderers draw with it. Each
// renderer has a context of its own, which it makes current around a frame
// before giving the thread back the context it had, and draws into a
// renderbuffer whose frame it then shows in its view's layer.
//
// In an iOS app a renderer's context is an EAGLContext, OpenGL ES's
// provider's (UIKit's): the gl functions are that provider's, entered
// through the entry points that hand a context from thread to thread as an
// app's own are, and a frame is shown by it, shared with the compositor
// where the host can. A Mac app has no UIKit: there the context is an EGL
// context of this provider's own, on Mesa's surfaceless platform, the gl
// functions are the host's, and a frame is read back into the layer.

private let openGLES = "/System/Library/Frameworks/OpenGLES.framework/OpenGLES"
private let uiKit = "/System/Library/Frameworks/UIKit.framework/UIKit"

enum GLHost {
    /// Set as the provider starts: whether the program is a Mac app, whose
    /// contexts are this provider's.
    nonisolated(unsafe) static var isMacApp = false
    /// The loader's symbol lookup, by install name.
    nonisolated(unsafe) static var lookup: ((String, String) -> UnsafeMutableRawPointer?)?

    /// UIKit's: shows a renderbuffer of an EAGLContext in a layer.
    private typealias Show = @convention(c) (UInt32, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, Bool) -> Bool
    nonisolated(unsafe) private static var uiKitShow: Show?

    /// A renderer's context.
    final class Context {
        /// An iOS app's, retained.
        fileprivate let eagl: UnsafeMutableRawPointer?
        /// A Mac app's.
        fileprivate let egl: UnsafeMutableRawPointer?

        fileprivate init(eagl: UnsafeMutableRawPointer?, egl: UnsafeMutableRawPointer?) { (self.eagl, self.egl) = (eagl, egl) }
    }

    /// What was current on the thread before a renderer's context, to make
    /// current again: an iOS app's context is held until then, as the
    /// thread lets go of it when another is made current.
    struct Saved {
        fileprivate let eagl: NSObject?
        fileprivate let egl: EGL.Saved?
    }

    /// A gl function by its Darwin name, such as "_glBindTexture".
    static func symbol(_ name: String) -> UnsafeMutableRawPointer? {
        if isMacApp { return EGL.load() ? EGL.symbol(name) : nil }
        return lookup?(openGLES, name)
    }

    /// An OpenGL ES 2 context; nil when the host has none.
    static func makeContext() -> Context? {
        if isMacApp {
            guard EGL.load(), let context = EGL.createContext() else { return nil }
            return Context(eagl: nil, egl: context)
        }
        guard ObjCRuntime.registeredClassPair("EAGLContext") != nil, let made = EAGLContextObject.make(api: 2) else { return nil }
        return Context(eagl: made.objcObject, egl: nil)
    }

    /// Makes `context` the thread's current one; nil leaves it with none.
    @discardableResult
    static func makeCurrent(_ context: Context?) -> Bool {
        if isMacApp { return EGL.makeCurrent(context?.egl) }
        guard ObjCRuntime.registeredClassPair("EAGLContext") != nil else { return false }
        return EAGLContextObject.sendSetCurrent(context?.eagl.map { NSObject($0) })
    }

    static func saveCurrent() -> Saved {
        if isMacApp { return Saved(eagl: nil, egl: EGL.save()) }
        guard ObjCRuntime.registeredClassPair("EAGLContext") != nil else { return Saved(eagl: nil, egl: nil) }
        return Saved(eagl: EAGLContextObject.sendCurrent(), egl: nil)
    }

    static func restore(_ saved: Saved) {
        if isMacApp {
            if let egl = saved.egl { egl.restore() } else { _ = EGL.makeCurrent(nil) }
            return
        }
        guard ObjCRuntime.registeredClassPair("EAGLContext") != nil else { return }
        _ = EAGLContextObject.sendSetCurrent(saved.eagl)
    }

    /// Shows the frame in `renderbuffer`, attached to the bound framebuffer
    /// of `context` (current), `width` by `height` pixels, in `layer`.
    static func show(_ renderbuffer: UInt32, width: Int, height: Int, context: Context, layer: CALayer, opaque: Bool) {
        if isMacApp {
            EGL.readBack(width: width, height: height) { layer.setPerryPixels($0, width: width, height: height, opaque: opaque) }
            return
        }
        if uiKitShow == nil {
            uiKitShow = lookup?(uiKit, "_perry_uikit_show_renderbuffer").map { unsafeBitCast($0, to: Show.self) }
        }
        _ = uiKitShow?(renderbuffer, context.eagl, layer.objcObject, opaque)
    }
}

// MARK: - An iOS app's contexts

@ObjCWrapper("EAGLContext")
final class EAGLContextObject: NSObject {
    @ObjCMethod("initWithAPI:") func initialize(api: UInt) -> EAGLContextObject?
    @ObjCClassMethod("setCurrentContext:") static func sendSetCurrent(_ context: NSObject?) -> Bool
    @ObjCClassMethod("currentContext") static func sendCurrent() -> NSObject?

    static func make(api: UInt) -> EAGLContextObject? {
        objCClass.object.allocated().unsafeCast(to: EAGLContextObject.self).initialize(api: api)
    }
}

// MARK: - A Mac app's contexts

/// EGL on Mesa's surfaceless platform, which needs no window and runs on the
/// GPU when there is one and in software otherwise, as UIKit's EAGLContexts
/// are made.
enum EGL {
    typealias Pointer = UnsafeMutableRawPointer

    nonisolated(unsafe) private static var loaded: Bool?
    nonisolated(unsafe) private static var gles: Pointer?
    nonisolated(unsafe) private static var display: Pointer?

    nonisolated(unsafe) private static var getProcAddress: (@convention(c) (UnsafePointer<CChar>) -> Pointer?)?
    nonisolated(unsafe) private static var createContextFunction: (@convention(c) (Pointer?, Pointer?, Pointer?, UnsafePointer<Int32>?) -> Pointer?)?
    nonisolated(unsafe) private static var makeCurrentFunction: (@convention(c) (Pointer?, Pointer?, Pointer?, Pointer?) -> UInt32)?
    nonisolated(unsafe) private static var getCurrentDisplay: (@convention(c) () -> Pointer?)?
    nonisolated(unsafe) private static var getCurrentSurface: (@convention(c) (Int32) -> Pointer?)?
    nonisolated(unsafe) private static var getCurrentContext: (@convention(c) () -> Pointer?)?
    nonisolated(unsafe) private static var bindAPI: (@convention(c) (UInt32) -> UInt32)?
    nonisolated(unsafe) private static var readPixels: (@convention(c) (Int32, Int32, Int32, Int32, UInt32, UInt32, UnsafeMutableRawPointer?) -> Void)?
    nonisolated(unsafe) private static var pixelStorei: (@convention(c) (UInt32, Int32) -> Void)?

    /// Where frames are read back, kept from one to the next.
    nonisolated(unsafe) private static var buffer: (pointer: UnsafeMutableRawPointer, bytes: Int)?

    static func load() -> Bool {
        if let loaded { return loaded }
        loaded = false
        guard let egl = dlopen("libEGL.so.1", RTLD_NOW), let gles = dlopen("libGLESv2.so.2", RTLD_NOW) else { return false }
        func bind<T>(_ name: String) -> T? { dlsym(egl, name).map { unsafeBitCast($0, to: T.self) } }
        getProcAddress = bind("eglGetProcAddress")
        createContextFunction = bind("eglCreateContext")
        makeCurrentFunction = bind("eglMakeCurrent")
        getCurrentDisplay = bind("eglGetCurrentDisplay")
        getCurrentSurface = bind("eglGetCurrentSurface")
        getCurrentContext = bind("eglGetCurrentContext")
        bindAPI = bind("eglBindAPI")
        let getPlatformDisplay: (@convention(c) (UInt32, Pointer?, UnsafePointer<Int>?) -> Pointer?)? = bind("eglGetPlatformDisplay")
        let initialize: (@convention(c) (Pointer?, UnsafeMutablePointer<Int32>?, UnsafeMutablePointer<Int32>?) -> UInt32)? = bind("eglInitialize")
        // EGL_PLATFORM_SURFACELESS_MESA, then EGL_OPENGL_ES_API.
        guard let getPlatformDisplay, let initialize, let bindAPI, createContextFunction != nil, makeCurrentFunction != nil,
              let display = getPlatformDisplay(0x31DD, nil, nil), initialize(display, nil, nil) != 0, bindAPI(0x30A0) != 0
        else { return false }
        self.gles = gles
        self.display = display
        readPixels = symbol("_glReadPixels").map { unsafeBitCast($0, to: (@convention(c) (Int32, Int32, Int32, Int32, UInt32, UInt32, UnsafeMutableRawPointer?) -> Void).self) }
        pixelStorei = symbol("_glPixelStorei").map { unsafeBitCast($0, to: (@convention(c) (UInt32, Int32) -> Void).self) }
        loaded = true
        return true
    }

    /// A gl function by its Darwin name.
    static func symbol(_ name: String) -> Pointer? {
        guard name.hasPrefix("_gl") else { return nil }
        let bare = String(name.dropFirst())
        if let gles, let found = dlsym(gles, bare) { return found }
        return bare.withCString { getProcAddress?($0) }
    }

    /// An OpenGL ES 2 context, with no surface.
    static func createContext() -> Pointer? {
        // A thread that made a desktop OpenGL context current (AppKit's
        // NSOpenGLContext) has EGL's OpenGL API bound.
        _ = bindAPI?(0x30A0)
        // EGL_CONTEXT_MAJOR_VERSION, then the end of the list.
        let attributes: [Int32] = [0x3098, 2, 0x3038]
        return createContextFunction?(display, nil, nil, attributes)
    }

    static func makeCurrent(_ context: Pointer?) -> Bool {
        guard let display, let makeCurrent = makeCurrentFunction else { return false }
        if context != nil { _ = bindAPI?(0x30A0) }
        return makeCurrent(display, nil, nil, context) != 0
    }

    /// Whatever EGL context is current on this thread, with its display and
    /// surfaces: AppKit's OpenGL contexts are EGL's too.
    struct Saved {
        let display, draw, read, context: UnsafeMutableRawPointer?

        func restore() {
            guard let makeCurrent = EGL.makeCurrentFunction else { return }
            if let display {
                _ = makeCurrent(display, draw, read, context)
            } else if let ours = EGL.display {
                _ = makeCurrent(ours, nil, nil, nil)
            }
        }
    }

    static func save() -> Saved? {
        guard let currentDisplay = getCurrentDisplay, let surface = getCurrentSurface, let context = getCurrentContext else { return nil }
        // EGL_DRAW and EGL_READ.
        return Saved(display: currentDisplay(), draw: surface(0x3059), read: surface(0x305A), context: context())
    }

    /// The bound framebuffer's pixels: RGBA, the bottom row first.
    static func readBack(width: Int, height: Int, _ body: (UnsafeRawPointer) -> Void) {
        guard let readPixels, width > 0, height > 0 else { return }
        let bytes = width * height * 4
        if let existing = buffer, existing.bytes < bytes {
            existing.pointer.deallocate()
            buffer = nil
        }
        if buffer == nil { buffer = (UnsafeMutableRawPointer.allocate(byteCount: bytes, alignment: 16), bytes) }
        guard let pointer = buffer?.pointer else { return }
        // GL_PACK_ALIGNMENT, GL_RGBA, GL_UNSIGNED_BYTE.
        pixelStorei?(0x0D05, 4)
        readPixels(0, 0, Int32(width), Int32(height), 0x1908, 0x1401, pointer)
        body(pointer)
    }
}
