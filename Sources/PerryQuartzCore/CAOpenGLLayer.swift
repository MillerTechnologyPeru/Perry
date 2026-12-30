import CPerryGeometry
import CSDL3
import PerryObjCInterop

typealias CGLRef = UnsafeMutableRawPointer

enum LayerOpenGL {
    nonisolated(unsafe) static var lookup: ((String) -> CGLRef?)?

    static func cgl<T>(_ name: String, as type: T.Type) -> T? {
        lookup?(name).map { unsafeBitCast($0, to: type) }
    }

    static func gl<T>(_ name: String, as type: T.Type) -> T? {
        SDL_GL_GetProcAddress(name).map { unsafeBitCast($0, to: type) }
    }

    typealias Current = @convention(c) () -> CGLRef?
    typealias SetCurrent = @convention(c) (CGLRef?) -> Int32
    typealias Choose = @convention(c) (UnsafePointer<Int32>, UnsafeMutablePointer<CGLRef?>, UnsafeMutablePointer<Int32>) -> Int32
    typealias Create = @convention(c) (CGLRef, CGLRef?, UnsafeMutablePointer<CGLRef?>) -> Int32
    typealias Release = @convention(c) (CGLRef) -> Int32

    typealias Names = @convention(c) (Int32, UnsafeMutablePointer<UInt32>) -> Void
    typealias Bind = @convention(c) (UInt32, UInt32) -> Void
    typealias Storage = @convention(c) (UInt32, UInt32, Int32, Int32) -> Void
    typealias Attach = @convention(c) (UInt32, UInt32, UInt32, UInt32) -> Void
    typealias Status = @convention(c) (UInt32) -> UInt32
    typealias Viewport = @convention(c) (Int32, Int32, Int32, Int32) -> Void
    typealias Read = @convention(c) (Int32, Int32, Int32, Int32, UInt32, UInt32, UnsafeMutableRawPointer) -> Void
    typealias PixelPosition = @convention(c) (Float, Float) -> Void
    typealias DrawPixels = @convention(c) (Int32, Int32, UInt32, UInt32, UnsafeRawPointer) -> Void

    static func render(width: Int32, height: Int32, draw: () -> Void) -> [UInt8]? {
        guard let genFramebuffer = gl("glGenFramebuffers", as: Names.self),
              let genRenderbuffer = gl("glGenRenderbuffers", as: Names.self),
              let bindFramebuffer = gl("glBindFramebuffer", as: Bind.self),
              let bindRenderbuffer = gl("glBindRenderbuffer", as: Bind.self),
              let storage = gl("glRenderbufferStorage", as: Storage.self),
              let attach = gl("glFramebufferRenderbuffer", as: Attach.self),
              let status = gl("glCheckFramebufferStatus", as: Status.self),
              let viewport = gl("glViewport", as: Viewport.self),
              let read = gl("glReadPixels", as: Read.self),
              let deleteFramebuffer = gl("glDeleteFramebuffers", as: Names.self),
              let deleteRenderbuffer = gl("glDeleteRenderbuffers", as: Names.self) else {
            if DisplayTrace.enabled { quartzWarning("OpenGL layer framebuffer functions are unavailable") }
            return nil
        }
        let framebufferTarget: UInt32 = 0x8D40
        let renderbufferTarget: UInt32 = 0x8D41
        var framebuffer: UInt32 = 0, renderbuffer: UInt32 = 0
        genFramebuffer(1, &framebuffer)
        genRenderbuffer(1, &renderbuffer)
        defer {
            bindFramebuffer(framebufferTarget, 0)
            deleteFramebuffer(1, &framebuffer)
            deleteRenderbuffer(1, &renderbuffer)
        }
        guard framebuffer != 0, renderbuffer != 0 else { return nil }
        bindFramebuffer(framebufferTarget, framebuffer)
        bindRenderbuffer(renderbufferTarget, renderbuffer)
        storage(renderbufferTarget, 0x8058, width, height) // GL_RGBA8
        attach(framebufferTarget, 0x8CE0, renderbufferTarget, renderbuffer)
        let result = status(framebufferTarget)
        guard result == 0x8CD5 else { // GL_FRAMEBUFFER_COMPLETE
            if DisplayTrace.enabled { quartzWarning("OpenGL layer framebuffer status \(String(result, radix: 16))") }
            return nil
        }
        viewport(0, 0, width, height)
        if DisplayTrace.enabled { quartzWarning("OpenGL layer draw \(width)×\(height)") }
        draw()
        if DisplayTrace.enabled { quartzWarning("OpenGL layer readback") }
        bindFramebuffer(framebufferTarget, framebuffer)
        var pixels = [UInt8](repeating: 0, count: Int(width) * Int(height) * 4)
        pixels.withUnsafeMutableBytes {
            read(0, 0, width, height, 0x1908, 0x1401, $0.baseAddress!) // RGBA, unsigned byte
        }
        if DisplayTrace.enabled { quartzWarning("OpenGL layer readback complete") }
        return pixels
    }
}

extension NSObject {
    @ObjCMethod("copyCGLPixelFormatForDisplayMask:") func copyLayerPixelFormat(mask: UInt32) -> CGLRef?
    @ObjCMethod("releaseCGLPixelFormat:") func releaseLayerPixelFormat(_ format: CGLRef?)
    @ObjCMethod("copyCGLContextForPixelFormat:") func copyLayerContext(format: CGLRef?) -> CGLRef?
    @ObjCMethod("releaseCGLContext:") func releaseLayerContext(_ context: CGLRef?)
    @ObjCMethod("canDrawInCGLContext:pixelFormat:forLayerTime:displayTime:")
    func canDrawLayer(_ context: CGLRef?, format: CGLRef?, time: Double, timestamp: UnsafeRawPointer?) -> Bool
    @ObjCMethod("drawInCGLContext:pixelFormat:forLayerTime:displayTime:")
    func drawLayer(_ context: CGLRef?, format: CGLRef?, time: Double, timestamp: UnsafeRawPointer?)
}

@ObjCClass("CAOpenGLLayer")
open class CAOpenGLLayer: CALayer {
    private var asynchronous = false
    private var colorSpace: NSObject?
    private var displayScheduled = false
    private var drawable: (format: CGLRef, context: CGLRef)?

    /// Keep one pair for the layer's display mask. Subclasses can return
    /// their existing renderer, whose GL resources must survive each draw.
    private func drawingResources() -> (format: CGLRef, context: CGLRef)? {
        if let drawable { return drawable }
        guard let format = copyLayerPixelFormat(mask: 1) else { return nil }
        guard let context = copyLayerContext(format: format) else {
            releaseLayerPixelFormat(format)
            return nil
        }
        drawable = (format, context)
        return drawable
    }

    deinit {
        if let drawable {
            releaseLayerContext(drawable.context)
            releaseLayerPixelFormat(drawable.format)
        }
    }

    @ObjCMethod("init")
    public required override init() {
        super.init()
        state.needsDisplayOnBoundsChange = true
        state.needsDisplay = true
    }

    @ObjCMethod("initWithLayer:")
    public required init(layer: CALayer) {
        super.init(layer: layer)
        colorSpace = (layer as? CAOpenGLLayer)?.colorSpace
    }

    @ObjCMethod("colorspace") func layerColorSpace() -> NSObject? { colorSpace }

    @ObjCMethod("setColorspace:")
    func setLayerColorSpace(_ space: NSObject?) {
        guard colorSpace?.objcObject != space?.objcObject else { return }
        colorSpace = space
        setNeedsDisplay()
    }

    @ObjCMethod("isAsynchronous") func layerIsAsynchronous() -> Bool { asynchronous }
    @ObjCMethod("setAsynchronous:")
    func setLayerAsynchronous(_ enabled: Bool) {
        asynchronous = enabled
        setNeedsDisplay()
    }

    @ObjCMethod("copyCGLPixelFormatForDisplayMask:")
    func choosePixelFormat(_ mask: UInt32) -> CGLRef? {
        guard let choose = LayerOpenGL.cgl("_CGLChoosePixelFormat", as: LayerOpenGL.Choose.self) else { return nil }
        var format: CGLRef?, count: Int32 = 0
        let attributes: [Int32] = [8, 24, 11, 8, 0]
        return choose(attributes, &format, &count) == 0 ? format : nil
    }

    @ObjCMethod("copyCGLContextForPixelFormat:")
    func createContext(_ format: CGLRef?) -> CGLRef? {
        guard let format, let create = LayerOpenGL.cgl("_CGLCreateContext", as: LayerOpenGL.Create.self) else { return nil }
        var context: CGLRef?
        return create(format, nil, &context) == 0 ? context : nil
    }

    /// A subclass may call super from a release hook during teardown,
    /// when the Swift peer has already been detached. The base hooks only
    /// need the CGL handle, so do not create a new peer for their receiver.
    static func installReleaseHooks() {
        typealias Hook = @convention(c) (CGLRef, UnsafeRawPointer, CGLRef?) -> Void
        let releaseFormat: Hook = { _, _, format in
            if let format { _ = LayerOpenGL.cgl("_CGLReleasePixelFormat", as: LayerOpenGL.Release.self)?(format) }
        }
        let releaseContext: Hook = { _, _, context in
            if let context { _ = LayerOpenGL.cgl("_CGLReleaseContext", as: LayerOpenGL.Release.self)?(context) }
        }
        objCClass.addMethod("releaseCGLPixelFormat:", types: "v@:^v",
                            implementation: unsafeBitCast(releaseFormat, to: UnsafeRawPointer.self), isClassMethod: false)
        objCClass.addMethod("releaseCGLContext:", types: "v@:^v",
                            implementation: unsafeBitCast(releaseContext, to: UnsafeRawPointer.self), isClassMethod: false)
    }

    @ObjCMethod("canDrawInCGLContext:pixelFormat:forLayerTime:displayTime:")
    func shouldDraw(_ context: CGLRef?, format: CGLRef?, time: Double, timestamp: UnsafeRawPointer?) -> Bool { true }

    @ObjCMethod("drawInCGLContext:pixelFormat:forLayerTime:displayTime:")
    func drawGL(_ context: CGLRef?, format: CGLRef?, time: Double, timestamp: UnsafeRawPointer?) {}

    private func scheduleNextDisplay() {
        guard asynchronous, state.superlayer != nil, !displayScheduled else { return }
        displayScheduled = true
        Dispatch.onMain(after: 1.0 / 30) { [weak self] in
            guard let self else { return }
            self.displayScheduled = false
            if self.asynchronous, self.state.superlayer != nil { self.setNeedsDisplay() }
        }
    }

    @ObjCMethod("display")
    override func display() {
        state.needsDisplay = false
        defer { scheduleNextDisplay() }
        let w = (state.bounds.width * state.contentsScale).rounded(.up)
        let h = (state.bounds.height * state.contentsScale).rounded(.up)
        if DisplayTrace.enabled { quartzWarning("OpenGL layer display \(w)×\(h)") }
        guard w >= 1, h >= 1, w <= 8192, h <= 8192,
              let current = LayerOpenGL.cgl("_CGLGetCurrentContext", as: LayerOpenGL.Current.self),
              let setCurrent = LayerOpenGL.cgl("_CGLSetCurrentContext", as: LayerOpenGL.SetCurrent.self),
              let (format, context) = drawingResources() else { return }
        let previous = current()
        let previousWindow = SDL_GL_GetCurrentWindow()
        let previousSDLContext = SDL_GL_GetCurrentContext()
        defer {
            _ = setCurrent(previous)
            if SDL_GL_GetCurrentContext() != previousSDLContext {
                _ = SDL_GL_MakeCurrent(previousWindow, previousSDLContext)
            }
        }
        guard setCurrent(context) == 0, current() == context, SDL_GL_GetCurrentContext() != nil else {
            if DisplayTrace.enabled { quartzWarning("OpenGL layer context is unavailable") }
            return
        }
        let time = Clock.now
        guard canDrawLayer(context, format: format, time: time, timestamp: nil),
              let pixels = LayerOpenGL.render(width: Int32(w), height: Int32(h), draw: {
                  self.drawLayer(context, format: format, time: time, timestamp: nil)
              }) else {
            if DisplayTrace.enabled { quartzWarning("OpenGL layer has no drawable frame") }
            return
        }
        if DisplayTrace.enabled { quartzWarning("OpenGL layer publish") }
        pixels.withUnsafeBytes { setPixels($0.baseAddress, width: Int(w), height: Int(h), opaque: false, layout: 0) }
    }
}
