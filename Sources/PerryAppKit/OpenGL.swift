import CPerryGeometry
import Glibc
import PerryObjCInterop
import Synchronization
import SDL3Swift
import CSDL3

// NSOpenGLPixelFormat, NSOpenGLContext and NSOpenGLView, over SDL's OpenGL
// contexts. A window showing an NSOpenGLView has no SDL renderer: the
// program's OpenGL drawing is the window's picture, as a full-window view's
// is on a Mac. The context is OpenGL's compatibility profile, which has the
// fixed-function pipeline older Mac programs use.

/// NSOpenGLPixelFormatAttribute's values that are followed by a number.
private let attributesWithValues: Set<UInt32> = [7, 8, 11, 12, 13, 14, 55, 56, 70, 84, 96, 99, 128]

@ObjCClass("NSOpenGLPixelFormat")
open class NSOpenGLPixelFormat: NSObject {
    /// Perry's CGL entry points use the pixel format object as their handle.
    @ObjCMethod("CGLPixelFormatObj")
    func cglPixelFormatObject() -> UnsafeMutableRawPointer { originalFormat?.objcObject ?? objcObject }

    var attributes: [UInt32: UInt32] = [:]

    public required override init() { super.init() }

    /// CGL shares AppKit’s format objects. Keep the original handle alive
    /// even if the caller releases its reference after initialization.
    private var originalFormat: NSOpenGLPixelFormat?

    @ObjCMethod("initWithCGLPixelFormatObj:")
    public required init(cglPixelFormat: UnsafeMutableRawPointer?) {
        super.init()
        guard let cglPixelFormat else { return }
        let format = NSOpenGLPixelFormat.objCInstance(cglPixelFormat, ownership: .retain)
        originalFormat = format
        attributes = format.attributes
    }

    @ObjCMethod("initWithAttributes:")
    public required init(attributes list: UnsafePointer<UInt32>?) {
        super.init()
        guard var next = list else { return }
        while next.pointee != 0 {
            let name = next.pointee
            next += 1
            if attributesWithValues.contains(name) {
                attributes[name] = next.pointee
                next += 1
            } else {
                attributes[name] = 1
            }
        }
        selectMultisampling()
    }

    /// A requested sample count is not necessarily a usable window format.
    /// Chess checks the selected count before committing to a drawable.
    private func selectMultisampling() {
        guard let samples = value(56), samples > 0, (value(55) ?? 0) > 0,
              Dispatch.isMainThread, SDLSession.start() else { return }
        GLAttributes.lock()
        defer { GLAttributes.unlock() }

        guard SDL_GL_LoadLibrary(nil) else { return }
        defer { SDL_GL_UnloadLibrary() }
        guard let display = SDL_EGL_GetCurrentDisplay(),
              let symbol = SDL_EGL_GetProcAddress("eglChooseConfig") else { return }
        typealias Choose = @convention(c) (UnsafeMutableRawPointer, UnsafePointer<Int32>,
                                          UnsafeMutableRawPointer?, Int32, UnsafeMutablePointer<Int32>) -> UInt32
        let choose = unsafeBitCast(symbol, to: Choose.self)
        // Query only. Creating trial windows here can disturb the app's
        // current drawable. Leave non-EGL drivers and failed queries alone.
        var count = samples
        while count > 0 {
            let request: [Int32] = [
                0x3033, 4,  // EGL_SURFACE_TYPE, EGL_WINDOW_BIT
                0x3040, 8,  // EGL_RENDERABLE_TYPE, EGL_OPENGL_BIT
                0x3021, value(11) ?? 0,  // EGL_ALPHA_SIZE
                0x3025, value(12) ?? 16, // EGL_DEPTH_SIZE
                0x3026, value(13) ?? 0,  // EGL_STENCIL_SIZE
                0x3032, 1,  // EGL_SAMPLE_BUFFERS
                0x3031, count, // EGL_SAMPLES
                0x3038, // EGL_NONE
            ]
            var matches: Int32 = 0
            guard choose(display, request, nil, 0, &matches) != 0 else { return }
            if matches > 0 { break }
            count /= 2
        }
        attributes[56] = UInt32(count)
        if count == 0 { attributes[55] = 0 }
    }

    func value(_ attribute: UInt32) -> Int32? { attributes[attribute].map { Int32(bitPattern: $0) } }

    @ObjCMethod("numberOfVirtualScreens") func numberOfVirtualScreens() -> Int { 1 }

    @ObjCMethod("getValues:forAttribute:forVirtualScreen:")
    func getValues(_ values: UnsafeMutablePointer<Int32>?, attribute: UInt32, screen: Int) {
        // kCGLPFAVirtualScreenCount is a property of the selected format.
        values?.pointee = attribute == 128 ? Int32(numberOfVirtualScreens()) : value(attribute) ?? 0
    }

    /// What of the format makes the surface: windows made for formats of
    /// the same kind take each other's contexts.
    var surfaceKind: [Int32] {
        [attributes[5] != nil ? 1 : 0, value(12) ?? 16, value(13) ?? 0, value(11) ?? 0, value(55) ?? 0, value(56) ?? 0]
    }

    /// SDL's attributes for the next context and window to have this format.
    func applyToSDL() {
        let double: Int32 = attributes[5] != nil ? 1 : 0
        try? SDL.glSetAttribute(.doubleBuffer, double)
        try? SDL.glSetAttribute(.depthSize, value(12) ?? 16)
        try? SDL.glSetAttribute(.stencilSize, value(13) ?? 0)
        try? SDL.glSetAttribute(.alphaSize, value(11) ?? 0)
        try? SDL.glSetAttribute(.multisampleBuffers, value(55) ?? 0)
        try? SDL.glSetAttribute(.multisampleSamples, value(56) ?? 0)
        // Whatever the format asks of the version, these programs draw with
        // the fixed-function pipeline.
        try? SDL.glSetAttribute(.contextMajorVersion, 2)
        try? SDL.glSetAttribute(.contextMinorVersion, 1)
        try? SDL.glSetAttribute(.contextProfileMask, GLAttribute.Profile.compatibility.rawValue)
        // Letting go of a context doesn't submit what was drawn with it, as
        // a Mac's doesn't: games that make theirs current around every
        // batch of drawing would otherwise have each batch submitted alone.
        try? SDL.glSetAttribute(.contextReleaseBehavior, GLAttribute.ReleaseBehavior.none.rawValue)
    }
}

@ObjCClass("NSOpenGLContext")
open class NSOpenGLContext: NSObject {
    /// Each thread's current context and the SDL window it draws to: as
    /// with EGL's, a context and a window's surface are current on one
    /// thread at a time.
    private struct Binding {
        let context: NSOpenGLContext
        /// None when the context is current without a surface.
        let window: OpaquePointer?
    }
    private static var bindings: [pthread_t: Binding] {
        unsafeAddress { UnsafePointer(Storage.bindings) }
        unsafeMutableAddress { Storage.bindings }
    }
    /// Contexts their threads have let go of that EGL still has bound to
    /// them. Games that make their context current around every batch of
    /// drawing (a Mac's CGLSetCurrentContext is cheap) would otherwise
    /// have Mesa submit what they drew each time it's let go of, many
    /// hundreds of times a frame; making the same context current again
    /// takes it back as it was. Only a thread that has made the same
    /// context current again many times running keeps it so: one that
    /// does it a few times and then waits for another thread would keep
    /// the context from it. A thread lets go of it in EGL before it blocks
    /// (libSystem's and libdispatch's waits run BlockingRelease's hook),
    /// when another thread asks for it, at its next letting go, and when it
    /// ends; the main thread lets go at once.
    private static var parked: [pthread_t: Binding] {
        unsafeAddress { UnsafePointer(Storage.parked) }
        unsafeMutableAddress { Storage.parked }
    }
    private static var releaseRequested: Set<pthread_t> {
        unsafeAddress { UnsafePointer(Storage.releaseRequested) }
        unsafeMutableAddress { Storage.releaseRequested }
    }
    /// Each thread's context last made current, and how many times running
    /// it has been made current again after being let go of.
    private static var streaks: [pthread_t: (context: ObjectIdentifier, count: Int)] {
        unsafeAddress { UnsafePointer(Storage.streaks) }
        unsafeMutableAddress { Storage.streaks }
    }

    /// The variables above, kept behind pointers and guarded by
    /// bindingsLock: Swift checks each access to a static variable at run
    /// time (through a thread-local lookup), which for threads that make a
    /// context current thousands of times a frame costs more than the rest.
    private enum Storage {
        nonisolated(unsafe) static let bindings = make([pthread_t: Binding]())
        nonisolated(unsafe) static let parked = make([pthread_t: Binding]())
        nonisolated(unsafe) static let releaseRequested = make(Set<pthread_t>())
        nonisolated(unsafe) static let streaks = make([pthread_t: (context: ObjectIdentifier, count: Int)]())

        static func make<T>(_ value: T) -> UnsafeMutablePointer<T> {
            let storage = UnsafeMutablePointer<T>.allocate(capacity: 1)
            storage.initialize(to: value)
            return storage
        }
    }
    private static let parkingStreak = 64
    nonisolated(unsafe) private static let parkedKey: pthread_key_t = {
        var key = pthread_key_t()
        // The value is only a marker: the thread's own EGL binding is what
        // goes, at its end, so that no context stays bound to a thread
        // that's gone.
        pthread_key_create(&key) { _ in
            let thread = pthread_self()
            let wasParked = NSOpenGLContext.withBindings { _ in
                NSOpenGLContext.releaseRequested.remove(thread)
                NSOpenGLContext.streaks[thread] = nil
                return NSOpenGLContext.parked.removeValue(forKey: thread) != nil
            }
            if wasParked { try? SDLGLContext.clearCurrent() }
        }
        return key
    }()
    nonisolated(unsafe) private static let bindingsLock: UnsafeMutablePointer<pthread_mutex_t> = {
        let lock = UnsafeMutablePointer<pthread_mutex_t>.allocate(capacity: 1)
        pthread_mutex_init(lock, nil)
        return lock
    }()

    private static func withBindings<T>(_ body: (inout [pthread_t: Binding]) -> T) -> T {
        pthread_mutex_lock(bindingsLock)
        defer { pthread_mutex_unlock(bindingsLock) }
        return body(&bindings)
    }

    /// This thread's current context.
    static var current: NSOpenGLContext? { withBindings { $0[pthread_self()]?.context } }

    /// Whether `context` is a program's that this thread has current, or
    /// keeps bound after letting go of it.
    static func holds(_ context: OpaquePointer) -> Bool {
        let thread = pthread_self()
        return withBindings { bindings in
            [bindings[thread], parked[thread]].contains { $0?.context.context?.unsafePointer == context }
        }
    }

    /// Whether another thread draws to `window`, as games that render on
    /// their own threads do.
    static func isBoundOnAnotherThread(_ window: OpaquePointer) -> Bool {
        let thread = pthread_self()
        return withBindings {
            $0.contains { pthread_equal($0.key, thread) == 0 && $0.value.window == window }
                || parked.contains { pthread_equal($0.key, thread) == 0 && $0.value.window == window }
        }
    }

    /// Asks the threads that keep `context` (or `window`) bound after
    /// letting go of them to let go of them in EGL, at their next letting
    /// go: those threads.
    @discardableResult
    private static func requestRelease(of context: OpaquePointer, _ window: OpaquePointer?) -> [pthread_t] {
        let thread = pthread_self()
        return withBindings { _ in
            var threads: [pthread_t] = []
            for (other, binding) in parked where pthread_equal(other, thread) == 0
                && (binding.context.context?.unsafePointer == context || window != nil && binding.window == window) {
                releaseRequested.insert(other)
                threads.append(other)
            }
            return threads
        }
    }

    /// For a thread that waits for `window` while the main thread has it:
    /// a Mac's context stays current on the main thread, as the program
    /// left it, while another thread draws with it (Apple's OpenGL sample
    /// makes its context current in -viewDidLoad and draws on a display
    /// link's thread). At its next turn the main thread lets go of the
    /// window's surface. It keeps its context current without a surface
    /// unless the worker needs that very context for offscreen drawing.
    private static func handOverFromMain(_ window: OpaquePointer, to requested: SDLGLContext) {
        Dispatch.onMain {
            let thread = pthread_self()
            guard let binding = withBindings({ $0[thread] }), let context = binding.context.context else { return }
            // EGL keeps a surfaceless context bound to its thread. When
            // another thread needs this same offscreen context, release
            // the context itself so the layer can draw on that thread.
            if context.unsafePointer == requested.unsafePointer,
               binding.context.holdingWindow?.unsafePointer == window,
               binding.context.viewObject == nil, binding.context.panel == nil {
                clearCurrentContext()
                Trace.log("OpenGL: the main thread released a shared offscreen context")
                return
            }
            guard binding.window == window, (try? context.makeCurrentWithoutSurface()) != nil else { return }
            withBindings { $0[thread] = Binding(context: binding.context, window: nil) }
            Trace.log("OpenGL: the main thread let go of window \(window) for another thread")
        }
    }

    /// For the main thread, which doesn't wait for windows: a context
    /// another thread keeps is asked for, and waited for a little (that
    /// thread lets go of it within a batch of drawing).
    private static func reclaim(_ context: OpaquePointer) {
        let threads = requestRelease(of: context, nil)
        guard !threads.isEmpty else { return }
        for _ in 0..<100 {
            if withBindings({ _ in !threads.contains { releaseRequested.contains($0) } }) { return }
            usleep(1000)
        }
    }
    /// SDL chooses the EGL config when making the window. Reusing an
    /// earlier surface after creating a window of another format can
    /// leave a new context with an incompatible EGL config.
    private var holdingWindow: SDLWindow?
    /// Earlier ones, of other sizes, which the context may be current on
    /// still.
    private var retiredWindows: [SDLWindow] = []
    private var holdingSize = (width: 0, height: 0)

    var format: NSOpenGLPixelFormat?
    var shared: NSOpenGLContext?
    private var pixelBuffer: NSOpenGLPixelBuffer?
    /// Not retained.
    var viewObject: UnsafeMutableRawPointer?
    var context: SDLGLContext?
    /// A context of the same share group that is never left current: EGL
    /// shares objects with the context current on the thread making a new
    /// one, and the context a new one is asked to share with is often
    /// current on another thread (a game's loading thread makes its context
    /// while the main thread draws with the one it shares with), where it
    /// can't be made current too. Shared by every context of the group.
    var shareRoot: SDLGLContext?
    var swapInterval: Int32 = 0
    /// The interval the window's surface has, nil while one asked for is
    /// still to be given it. EGL's swap interval is the surface's of the
    /// context current on the calling thread, and a program sets its
    /// context's whichever context is current then (MacSoft's Halo sets it
    /// with another of its contexts current, and its window went on swapping
    /// unsynchronized): it's given when this context is next current on its
    /// window.
    var appliedInterval: Int32?

    /// Gives the window's surface the swap interval asked for, with this
    /// context current on it.
    private func applySwapInterval() {
        guard appliedInterval != swapInterval else { return }
        if (try? SDL.glSetSwapInterval(swapInterval)) != nil { appliedInterval = swapInterval }
    }

    public required override init() { super.init() }

    @ObjCMethod("initWithFormat:shareContext:")
    public required init(format: NSObject?, shareContext: NSObject?) {
        super.init()
        self.format = format?.as(NSOpenGLPixelFormat.self)
        shared = shareContext?.as(NSOpenGLContext.self)
    }

    /// The SDL window this context draws to: its view's window's, or one
    /// kept hidden until the view has a window.
    private func drawable() -> SDLWindow? {
        guard SDLSession.start() else { return nil }
        if let pixelBuffer {
            GLAttributes.lock()
            defer { GLAttributes.unlock() }
            if let surface = pixelBuffer.surface { return surface }
            format?.applyToSDL()
            pixelBuffer.surface = try? SDLWindow(title: "", width: Int(pixelBuffer.width), height: Int(pixelBuffer.height), options: [.opengl, .hidden])
            return pixelBuffer.surface
        }
        let view = surfaceView
        if let view, let window = view.window, window.canPresentOpenGL(view) {
            window.prepareForOpenGL(format)
            if let sdlWindow = window.sdlWindow { return sdlWindow }
        }
        GLAttributes.lock()
        defer { GLAttributes.unlock() }
        let size = view?.bounds.size ?? .zero
        let width = size.width > 0 && size.width <= 16384 ? max(1, Int(size.width.rounded())) : 16
        let height = size.height > 0 && size.height <= 16384 ? max(1, Int(size.height.rounded())) : 16
        if let holdingWindow, holdingSize == (width, height) { return holdingWindow }
        // Another for another size: a resized window's buffers become so
        // only when they are swapped, which a hidden one's aren't.
        format?.applyToSDL()
        do {
            let window = try SDLWindow(title: "", width: width, height: height, options: [.opengl, .hidden])
            if let holdingWindow { retiredWindows.append(holdingWindow) }
            holdingWindow = window
            holdingSize = (width, height)
            return window
        } catch {
            appKitWarning("SDL could not make a window for OpenGL: \(error)")
            return nil
        }
    }

    // A serial dispatch queue can move between Linux workers. A hidden
    // drawable left current on an idle worker cannot be bound by the next.
    private typealias OnReturn = @convention(c) (@convention(c) () -> Void) -> Void
    private static let onReturn = Symbols.symbol("/usr/lib/system/libdispatch.dylib", "perry_dispatch_release_drawable_on_return")
        .map { unsafeBitCast($0, to: OnReturn.self) }

    private static func finishDrawing() {
        let thread = pthread_self()
        guard let binding = withBindings({ $0[thread] ?? parked[thread] }),
              let window = binding.context.holdingWindow,
              binding.window == window.unsafePointer,
              binding.context.viewObject == nil, binding.context.panel == nil else { return }
        clearCurrentContext()
        // Explicit clears can leave EGL bound as a per-thread optimization.
        releaseParked()
    }

    @ObjCMethod("makeCurrentContext")
    func makeCurrentContext() {
        guard let window = drawable() else { return }
        if window === holdingWindow, viewObject == nil, panel == nil, !Dispatch.isMainThread {
            Self.onReturn?({ NSOpenGLContext.finishDrawing() })
        }
        let thread = pthread_self()
        // The context this thread let go of last, still bound to the same
        // window: taken back as it is.
        let resumed = Self.withBindings {
            guard let binding = Self.parked.removeValue(forKey: thread) else { return false }
            guard binding.context === self, binding.window == window.unsafePointer else { return false }
            $0[thread] = binding
            return true
        }
        if resumed {
            applySwapInterval()
            return
        }
        if context == nil {
            GLAttributes.lock()
            defer { GLAttributes.unlock() }
            format?.applyToSDL()
            var sharing = false
            if let root = shared?.shareRoot {
                sharing = (try? root.makeCurrentWithoutSurface()) != nil
            } else if let other = shared?.context {
                sharing = Self.bind(other, to: window) != nil
            }
            try? SDL.glSetAttribute(.shareWithCurrentContext, sharing ? 1 : 0)
            do {
                let made = try SDLGLContext(window: window)
                context = made
                // The group's idle context: made from this one, which
                // SDL has just made current.
                if sharing, let root = shared?.shareRoot {
                    shareRoot = root
                } else {
                    try? SDL.glSetAttribute(.shareWithCurrentContext, 1)
                    shareRoot = try? SDLGLContext(window: window)
                    try? made.makeCurrent(in: window)
                }
                Trace.log("OpenGL: context \(context.map { String(describing: $0.unsafePointer) } ?? "nil") of \(Unmanaged.passUnretained(self).toOpaque()) for window \(window.id) on thread \(pthread_self()), surface \(format?.surfaceKind ?? []), sharing with \(shared.map { String(describing: Unmanaged.passUnretained($0).toOpaque()) } ?? "none") (\(shared?.context.map { String(describing: $0.unsafePointer) } ?? "no context"))")
            } catch {
                appKitWarning("SDL could not make an OpenGL context for window \(window.id), surface \(format?.surfaceKind ?? []), sharing: \(sharing): \(error)")
            }
        }
        guard let context else { return }
        guard let bound = Self.bind(context, to: window) else {
            appKitWarning("SDL could not make the OpenGL context current")
            return
        }
        if bound != nil {
            applySwapInterval()
            retiredWindows.removeAll()
        }
        let identifier = ObjectIdentifier(self)
        Self.withBindings {
            $0[thread] = Binding(context: self, window: bound)
            if let streak = Self.streaks[thread], streak.context == identifier {
                Self.streaks[thread] = (identifier, streak.count + 1)
            } else {
                Self.streaks[thread] = (identifier, 0)
            }
        }
    }

    /// Makes `context` current on this thread, drawing to `window`; the
    /// window it draws to, nil for none, or nil nil when it can't be made
    /// current.
    ///
    /// A Mac's contexts on several threads can draw to one view at once;
    /// EGL binds a window's surface on one thread at a time. A game
    /// drawing on its own thread keeps the window: the main thread's
    /// contexts are made current without a surface while it does, and
    /// another thread waits for the main thread's brief binding to end.
    private static func bind(_ context: SDLGLContext, to window: SDLWindow) -> OpaquePointer?? {
        let onMain = Dispatch.isMainThread
        if onMain { reclaim(context.unsafePointer) }
        for attempt in 0..<2000 {
            if !(onMain && isBoundOnAnotherThread(window.unsafePointer)), (try? context.makeCurrent(in: window)) != nil {
                return .some(window.unsafePointer)
            }
            if onMain { return (try? context.makeCurrentWithoutSurface()) != nil ? .some(nil) : nil }
            if attempt == 0 {
                Trace.log("OpenGL: waiting for another thread to let go of window \(window.unsafePointer)")
                requestRelease(of: context.unsafePointer, window.unsafePointer)
                handOverFromMain(window.unsafePointer, to: context)
            }
            usleep(1000)
        }
        return nil
    }

    /// The size the context's window is scaled to the screen from, when it
    /// is shown in a display mode the display hasn't got, or zero: what
    /// the program draws at, which Perry's OpenGL scales to the window as
    /// the buffers swap.
    @ObjCMethod("_perryPresentationWidth")
    func presentationWidth() -> Int { presentationSize?.width ?? 0 }
    @ObjCMethod("_perryPresentationHeight")
    func presentationHeight() -> Int { presentationSize?.height ?? 0 }

    /// Only for a context whose drawing is the window's: what is drawn in
    /// part of one is scaled with the rest of the window. The surface
    /// backing size the program set, while it is on, else the display
    /// mode's the window is scaled from.
    private var presentationSize: (width: Int, height: Int)? {
        guard let view = surfaceView, let window = view.window, window.canPresentOpenGL(view) else { return nil }
        if surfaceBackingSizeEnabled, let size = surfaceBackingSize { return size }
        return window.presentationSize
    }

    /// CGL's surface backing size (kCGLCPSurfaceBackingSize): the size the
    /// program draws at, which a Mac scales to the view while the option of
    /// that name (kCGLCESurfaceBackingSize) is on. Games draw at the
    /// resolution chosen in their settings this way, filling the screen
    /// without switching its mode.
    private var surfaceBackingSize: (width: Int, height: Int)?
    private var surfaceBackingSizeEnabled = false

    @ObjCMethod("_perrySetSurfaceBackingSizeEnabled:")
    func setSurfaceBackingSizeEnabled(_ on: Bool) {
        guard on != surfaceBackingSizeEnabled else { return }
        surfaceBackingSizeEnabled = on
        Trace.log("OpenGL: context \(Unmanaged.passUnretained(self).toOpaque()) surface backing size \(on ? "on" : "off")")
    }
    @ObjCMethod("_perrySurfaceBackingSizeEnabled") func isSurfaceBackingSizeEnabled() -> Bool { surfaceBackingSizeEnabled }

    @ObjCMethod("flushBuffer")
    func flushBuffer() {
        // What was drawn, at the size it was drawn at, before the view's new
        // size gives the context another window.
        if pixelBuffer == nil, let holdingWindow, SDL_GL_GetCurrentWindow() == holdingWindow.unsafePointer,
           let view = surfaceView, let window = view.window, !window.canPresentOpenGL(view) {
            show(in: view)
            if drawable() !== holdingWindow { makeCurrentContext() }
            return
        }
        guard let window = drawable() else { return }
        // Made current before it had its view, and not since: what it drew is
        // in its hidden window, and what it draws next goes to the view's.
        if let holdingWindow, window !== holdingWindow, Self.current === self,
           SDL_GL_GetCurrentWindow() == holdingWindow.unsafePointer {
            return makeCurrentContext()
        }
        try? window.glSwap()
    }

    // MARK: Part of a window

    /// What the context drew last in a view that is part of a window, until
    /// the main thread shows it.
    private struct Picture: @unchecked Sendable { var image: UnsafeMutableRawPointer? }
    private let picture = Mutex(Picture())
    private var lastShown = 0.0

    private static let readWindow = Symbols.symbol("/System/Library/Frameworks/OpenGL.framework/Versions/A/OpenGL",
                                                   "perry_opengl_read_window")
        .map { unsafeBitCast($0, to: (@convention(c) (UnsafeMutableRawPointer, Int32, Int32) -> Void).self) }

    /// The hidden window's back buffer, which the context drew to, as the
    /// contents of the view's layer: AppKit draws the window around it.
    private func show(in view: NSView) {
        guard let read = Self.readWindow else { return }
        let (width, height) = holdingSize
        guard width > 0, height > 0 else { return }
        let stride = width * 4
        let pixels = UnsafeMutableRawPointer.allocate(byteCount: stride * height, alignment: 16)
        defer { pixels.deallocate() }
        read(pixels, Int32(width), Int32(height))
        // OpenGL's rows go up.
        guard let image = Bitmaps.image(pixels + stride * (height - 1), width: width, height: height, stride: -stride, opaque: true) else { return }
        let waiting = picture.withLock { picture in
            let last = picture.image
            picture.image = image
            return Picture(image: last)
        }
        if let replaced = waiting.image {
            Bitmaps.release(replaced)
        } else {
            let target = view.objcObject
            Dispatch.onMain { [self] in
                let latest = picture.withLock { picture in
                    defer { picture.image = nil }
                    return picture
                }
                guard let image = latest.image else { return }
                defer { Bitmaps.release(image) }
                // The view may be gone, or another's, since it was drawn.
                guard let view = surfaceView, view.objcObject == target else { return }
                view.ensureLayer()
                guard let layer = view.layer else { return }
                CATransaction.withoutActions { CALayer(objcObject: layer.objcObject, ownership: .retain).setContents(NSObject(image)) }
                Windows.layersChanged()
            }
        }
        // No swap waits for the display, so a program that counts on it to
        // set its pace waits here.
        guard swapInterval > 0 else { return }
        let next = lastShown + Double(swapInterval) / Screens.display.refreshRate
        let now = Clock.now
        if next > now, next - now < 1 { usleep(UInt32((next - now) * 1_000_000)) }
        lastShown = Clock.now
    }

    /// The view the context draws in: the one it was given, or the part of
    /// it AGL's buffer rectangle is.
    private var surfaceView: NSView? { panel ?? viewObject.map(NSView.wrap) }
    private var panel: NSView?
    private var bufferRect: CGRect?

    /// AGL_BUFFER_RECT's left, bottom, width and height in the view, or nil
    /// for all of it.
    @ObjCMethod("_perrySetBufferRect:")
    func setBufferRect(_ values: UnsafePointer<Int32>?) {
        bufferRect = values.map { CGRect(x: CGFloat($0[0]), y: CGFloat($0[1]), width: CGFloat($0[2]), height: CGFloat($0[3])) }
        placePanel()
    }

    private func placePanel() {
        guard bufferRect != nil || panel != nil else { return }
        let before = panel?.objcObject
        Dispatch.onMainAndWait { [self] in
            guard var rect = bufferRect, let view = viewObject.map(NSView.wrap),
                  rect.width > 0, rect.height > 0, rect != CGRect(origin: .zero, size: view.bounds.size) else {
                panel?.removeFromSuperview()
                panel = nil
                return
            }
            if view.flipped { rect.origin.y = view.bounds.height - rect.maxY }
            if let panel, panel.superviewObject == view.objcObject {
                if panel.frame != rect { panel.setFrame(rect) }
                return
            }
            panel?.removeFromSuperview()
            let made = NSView(frame: rect)
            view.addSubview(made)
            panel = made
        }
        // At once for the context in use, as on a Mac.
        if panel?.objcObject != before, Self.current === self { makeCurrentContext() }
        if panel != nil { viewObject.map(NSView.wrap)?.window?.openGLLeft() }
    }

    @ObjCClassMethod("currentContext") static func currentContext() -> NSOpenGLContext? { current }

    @ObjCClassMethod("clearCurrentContext")
    static func clearCurrentContext() {
        let thread = pthread_self()
        // The main thread's drawing is now and then, and a game's own
        // thread may be waiting for the window: it lets go at once.
        let onMain = Dispatch.isMainThread
        let release = withBindings { bindings -> Bool? in
            guard let binding = bindings.removeValue(forKey: thread) else { return nil }
            if releaseRequested.remove(thread) != nil {
                streaks[thread] = nil
                return true
            }
            if onMain || BlockingRelease.arm == nil || (streaks[thread]?.count ?? 0) < parkingStreak { return true }
            parked[thread] = binding
            return false
        }
        switch release {
        case true?: try? SDLGLContext.clearCurrent()
        case false?:
            if pthread_getspecific(parkedKey) == nil { pthread_setspecific(parkedKey, UnsafeRawPointer(bitPattern: 1)) }
            BlockingRelease.arm?(1)
        case nil: break
        }
    }

    /// Lets go in EGL of the context this thread keeps bound, for libSystem
    /// and libdispatch's waits to run before the thread blocks.
    static func releaseParked() {
        let thread = pthread_self()
        let wasParked = withBindings { _ in
            releaseRequested.remove(thread)
            return parked.removeValue(forKey: thread) != nil
        }
        if wasParked { try? SDLGLContext.clearCurrent() }
    }

    /// The CGL context: this context itself, which OpenGL's provider's CGL
    /// functions send their messages to.
    /// A CGL handle starts with a renderer and the inline GLI dispatch table.
    /// Keep its address stable for callers using CGLMacro.h directly.
    private var cglHandle: UnsafeMutableRawPointer?
    private static let makeHandle = Symbols.symbol("/System/Library/Frameworks/OpenGL.framework/Versions/A/OpenGL",
                                                   "perry_cgl_create_handle")
        .map { unsafeBitCast($0, to: (@convention(c) (UnsafeMutableRawPointer) -> UnsafeMutableRawPointer?).self) }

    /// Perry's CGL handle stores its owning NSOpenGLContext in the renderer
    /// word. Return that context so both APIs share the drawable and bindings.
    @ObjCMethod("initWithCGLContextObj:")
    func initialize(cglContext: UnsafeMutableRawPointer?) -> NSOpenGLContext? {
        guard let owner = cglContext?.load(as: UnsafeMutableRawPointer?.self) else { return nil }
        return NSOpenGLContext.objCInstance(owner, ownership: .retain)
    }

    @ObjCMethod("CGLContextObj")
    func cglContextObj() -> UnsafeMutableRawPointer? {
        GLAttributes.lock()
        defer { GLAttributes.unlock() }
        if cglHandle == nil { cglHandle = Self.makeHandle?(objcObject) }
        return cglHandle
    }

    deinit {
        free(cglHandle)
        Bitmaps.release(picture.withLock { $0.image })
        if let panel { Dispatch.onMain { panel.removeFromSuperview() } }
    }

    @ObjCMethod("view") func view() -> NSView? { viewObject.map(NSView.wrap) }
    @ObjCMethod("setView:") func setView(_ view: NSView?) {
        pixelBuffer = nil
        viewObject = view?.objcObject
        placePanel()
    }
    @ObjCMethod("clearDrawable") func clearDrawable() {
        pixelBuffer = nil
        viewObject = nil
        placePanel()
    }

    @ObjCMethod("setPixelBuffer:cubeMapFace:mipMapLevel:currentVirtualScreen:")
    func setPixelBuffer(_ buffer: NSOpenGLPixelBuffer?, face: UInt32, level: Int32, screen: Int32) {
        viewObject = nil
        placePanel()
        pixelBuffer = buffer
        if Self.currentContext() === self { makeCurrentContext() }
    }
    /// The view moved or changed size.
    @ObjCMethod("update") func update() {
        placePanel()
        // Not yet where it would draw to all of a window, which becomes
        // OpenGL's once drawn to: a program may say next which part it wants.
        guard Self.current === self, let holdingWindow, SDL_GL_GetCurrentWindow() == holdingWindow.unsafePointer,
              let view = surfaceView, let window = view.window, !window.canPresentOpenGL(view) else { return }
        makeCurrentContext()
    }

    /// One renderer drives every display: virtual screen 0, which can't be
    /// changed.
    @ObjCMethod("currentVirtualScreen") func currentVirtualScreen() -> Int32 { 0 }
    @ObjCMethod("setCurrentVirtualScreen:") func setCurrentVirtualScreen(_ screen: Int32) {}
    @ObjCMethod("pixelFormat") func pixelFormat() -> NSOpenGLPixelFormat? { format }

    /// NSOpenGLContextParameter's swap interval, 222, and CGL's surface
    /// backing size, 304, a width and a height; the others have no meaning
    /// here.
    @ObjCMethod("setValues:forParameter:")
    func setValues(_ values: UnsafePointer<Int32>?, parameter: Int) {
        if parameter == 304, let values {
            surfaceBackingSize = values[0] > 0 && values[1] > 0 ? (Int(values[0]), Int(values[1])) : nil
            Trace.log("OpenGL: context \(Unmanaged.passUnretained(self).toOpaque()) surface backing size \(values[0])×\(values[1])")
            return
        }
        guard parameter == 222, let values else { return }
        swapInterval = values.pointee
        // Now, if this context is the one current here on its window.
        let thread = pthread_self()
        if Self.withBindings({ $0[thread].map { $0.context === self && $0.window != nil } ?? false }) { applySwapInterval() }
    }

    @ObjCMethod("getValues:forParameter:")
    func getValues(_ values: UnsafeMutablePointer<Int32>?, parameter: Int) {
        guard let values else { return }
        if parameter == 304 {
            values[0] = Int32(surfaceBackingSize?.width ?? 0)
            values[1] = Int32(surfaceBackingSize?.height ?? 0)
            return
        }
        values.pointee = parameter == 222 ? swapInterval : 0
    }
}

@ObjCClass("NSOpenGLView")
open class NSOpenGLView: NSView {
    var format: NSOpenGLPixelFormat?
    var glContext: NSOpenGLContext?
    private var prepared = false
    private var lastSize = CGSize.zero

    /// Its -drawRect: draws with OpenGL, in displayOpenGL.
    override var draws: Bool { false }

    public required init() { super.init() }

    @ObjCMethod("initWithFrame:")
    public required init(frame: CGRect) { super.init(frame: frame) }

    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) { super.init(coder: coder) }

    @ObjCMethod("initWithFrame:pixelFormat:")
    public required init(frame: CGRect, pixelFormat: NSObject?) {
        super.init(frame: frame)
        format = pixelFormat?.as(NSOpenGLPixelFormat.self)
    }

    @ObjCClassMethod("defaultPixelFormat")
    static func defaultPixelFormat() -> NSOpenGLPixelFormat? {
        var attributes: [UInt32] = [5, 12, 16, 0]
        return attributes.withUnsafeMutableBufferPointer { NSOpenGLPixelFormat(attributes: UnsafePointer($0.baseAddress)) }
    }

    @ObjCMethod("pixelFormat") func pixelFormat() -> NSOpenGLPixelFormat? { format }
    @ObjCMethod("setPixelFormat:") func setPixelFormat(_ format: NSOpenGLPixelFormat?) { self.format = format }

    @ObjCMethod("openGLContext")
    func openGLContext() -> NSOpenGLContext? {
        if let glContext { return glContext }
        let context = NSOpenGLContext(format: format, shareContext: nil)
        context.setView(self)
        glContext = context
        return context
    }

    @ObjCMethod("setOpenGLContext:")
    func setOpenGLContext(_ context: NSOpenGLContext?) {
        glContext = context
        context?.setView(self)
    }

    @ObjCMethod("clearGLContext") func clearGLContext() { glContext = nil }
    @ObjCMethod("prepareOpenGL") func prepareOpenGL() {}
    @ObjCMethod("reshape") func reshape() {}
    @ObjCMethod("update") func update() { glContext?.update() }
    @ObjCMethod("isOpaque") func isOpaqueView() -> Bool { true }

    /// What the window's drawing is for this view: -prepareOpenGL once,
    /// -reshape when the size changes, and -drawRect: when asked for.
    func displayOpenGL() {
        let size = bounds.size
        let current = Send.object(objcObject, "openGLContext").map(NSObject.init)?.as(NSOpenGLContext.self)
        guard let current else { return }
        // The app's own thread draws to the window: it leaves it be.
        if let sdlWindow = window?.sdlWindow, NSOpenGLContext.isBoundOnAnotherThread(sdlWindow.unsafePointer) { return }
        // What this drawing makes current, it lets go of after, so that
        // the app's threads can draw to the window.
        let previous = NSOpenGLContext.current
        defer {
            if let previous { previous.makeCurrentContext() } else { NSOpenGLContext.clearCurrentContext() }
        }
        current.makeCurrentContext()
        var draw = needsDisplay
        if !prepared {
            prepared = true
            draw = true
            Send.void(objcObject, "prepareOpenGL")
        }
        if size != lastSize {
            lastSize = size
            draw = true
            Send.void(objcObject, "reshape")
        }
        guard draw else { return }
        needsDisplay = false
        typealias F = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, CGRect) -> Void
        unsafeBitCast(ObjCRuntime.msgSend, to: F.self)(objcObject, ObjCRuntime.selector("drawRect:"), bounds)
    }
}

/// libSystem's hook for what a thread lets go of before it blocks, which
/// lets AppKit keep a context bound to a thread that has let go of it: a
/// thread that stops drawing and waits lets go of it in EGL then, so that
/// the thread it hands the drawing to can have it. Without the hook,
/// contexts aren't kept.
enum BlockingRelease {
    typealias Set = @convention(c) ((@convention(c) () -> Void)?) -> Void
    typealias Arm = @convention(c) (Int32) -> Void
    nonisolated(unsafe) static var arm: Arm?

    static func load(_ lookup: (String) -> UnsafeMutableRawPointer?) {
        guard let set = lookup("perry_set_release_before_blocking"), let arm = lookup("perry_arm_release_before_blocking") else {
            return
        }
        unsafeBitCast(set, to: Set.self)({ NSOpenGLContext.releaseParked() })
        self.arm = unsafeBitCast(arm, to: Arm.self)
    }
}

/// SDL's OpenGL attributes are the process's: each window, renderer or
/// context is made with them while no other thread sets them, as a game
/// making its context on its own thread while the main thread makes a
/// window's renderer would otherwise have the renderer's.
enum GLAttributes {
    nonisolated(unsafe) private static let mutex: UnsafeMutablePointer<pthread_mutex_t> = {
        let mutex = UnsafeMutablePointer<pthread_mutex_t>.allocate(capacity: 1)
        pthread_mutex_init(mutex, nil)
        return mutex
    }()

    static func lock() { pthread_mutex_lock(mutex) }
    static func unlock() { pthread_mutex_unlock(mutex) }
}

/// The thread's current OpenGL context, which AppKit's own drawing (SDL's
/// renderers, whose contexts SDL makes current) leaves as it found it: a
/// program's context stays current on a Mac until it says otherwise.
enum GLCurrent {
    static func preserving<T>(_ body: () throws -> T) rethrows -> T {
        let context = SDL_GL_GetCurrentContext()
        let window = SDL_GL_GetCurrentWindow()
        defer {
            if SDL_GL_GetCurrentContext() != context { _ = SDL_GL_MakeCurrent(window, context) }
        }
        return try body()
    }

    /// The same for a body that destroys a window's renderer, whose own
    /// context may be the one current: only a program's is taken back. EGL
    /// refuses a context that is gone, but GLX reports it as an X error,
    /// which ends the process.
    static func preservingProgram(_ body: () -> Void) {
        guard let context = SDL_GL_GetCurrentContext(), !NSOpenGLContext.holds(context) else { return preserving(body) }
        body()
    }
}

@ObjCClass("NSOpenGLPixelBuffer")
final class NSOpenGLPixelBuffer: NSObject {
    var surface: SDLWindow?
    var width: Int32 = 0
    var height: Int32 = 0
    var target: UInt32 = 0
    var format: UInt32 = 0
    var level: Int32 = 0

    @ObjCMethod("initWithTextureTarget:textureInternalFormat:textureMaxMipMapLevel:pixelsWide:pixelsHigh:")
    required init(target: UInt32, format: UInt32, level: Int32, width: Int32, height: Int32) {
        super.init()
        self.target = target
        self.format = format
        self.level = level
        self.width = width
        self.height = height
    }

    @ObjCMethod("pixelsWide") func pixelsWide() -> Int32 { width }
    @ObjCMethod("pixelsHigh") func pixelsHigh() -> Int32 { height }
    @ObjCMethod("textureTarget") func textureTarget() -> UInt32 { target }
    @ObjCMethod("textureInternalFormat") func textureInternalFormat() -> UInt32 { format }
    @ObjCMethod("textureMaxMipMapLevel") func textureMaxMipMapLevel() -> Int32 { level }
}
