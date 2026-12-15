import CPerryGeometry
import CSDL3
import Glibc
import PerryObjCInterop
import SDL3Swift

// The surfaces of windows a program made straight from the window server,
// bound to a Core Animation context (CAContext's +contextWithCGSConnection:options:): each is shown in a
// borderless window of the desktop's, at the surface's place on the screen,
// with the context's layers composited into it about sixty times a second.
// CoreGraphics keeps the windows and surfaces (ServerWindows.swift there);
// this asks it which to show each time.
//
// On X11 each window says it's a dock, kept above other windows and on every
// workspace (EWMH), so window managers leave it be. Wayland has no such windows without a layer shell, which isn't done.

enum ServerSurfaces {
    typealias Count = @convention(c) () -> Int
    typealias Read = @convention(c) (Int, UnsafeMutablePointer<UInt32>?, UnsafeMutablePointer<UInt32>?, UnsafeMutablePointer<UInt32>?,
                                     UnsafeMutablePointer<CGRect>?, UnsafeMutablePointer<Int32>?, UnsafeMutablePointer<Float>?) -> Bool

    nonisolated(unsafe) static var lookup: ((String, String) -> UnsafeMutableRawPointer?)?
    private static let coreGraphics = "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics"

    private struct Key: Hashable { var window: UInt32, surface: UInt32 }

    private final class Shown {
        let window: SDLWindow
        let renderer: SDLRenderer
        var frame: CGRect
        init(window: SDLWindow, renderer: SDLRenderer, frame: CGRect) {
            self.window = window
            self.renderer = renderer
            self.frame = frame
        }
    }

    nonisolated(unsafe) private static var shown: [Key: Shown] = [:]
    nonisolated(unsafe) private static var started = false
    /// Surfaces no window could be made for, which aren't tried again.
    nonisolated(unsafe) private static var failed = Set<Key>()

    /// PERRY_CA_SURFACE_TRACE set: each surface's layers, to standard error,
    /// when its root's sublayers change in number or it moves, for seeing what a program put in its window.
    nonisolated(unsafe) private static let traceLayers = getenv("PERRY_CA_SURFACE_TRACE") != nil
    nonisolated(unsafe) private static var traced: [Key: String] = [:]

    private static func className(_ object: UnsafeMutableRawPointer) -> String {
        typealias Get = @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer?) -> UnsafeMutableRawPointer?
        let send = unsafeBitCast(ObjCRuntime.msgSend, to: Get.self)
        guard let cls = send(object, ObjCRuntime.selector("class")),
              let text = send(cls, ObjCRuntime.selector("description")) else { return "?" }
        return String(objCArgument: text)
    }

    private static func trace(_ layer: CALayer, depth: Int, surface: UInt32) {
        let state = layer.state
        let presented = Presentation.presented(layer).state
        let animations = state.animations.map {
            "\($0.key) begin \($0.animation.state.beginTime) added \($0.animation.state.added) duration \($0.animation.state.duration)"
        }
        quartzWarning("surface \(surface) at \(Clock.now): \(String(repeating: "  ", count: depth))\(className(layer.objcObject)) "
                      + "size \(state.bounds.size.width)x\(state.bounds.size.height) "
                      + "model \(state.position.x),\(state.position.y) presented \(presented.position.x),\(presented.position.y)"
                      + "\(state.hidden ? " hidden" : "")\(state.contents == nil ? "" : " contents") opacity \(state.opacity)"
                      + "\(animations.isEmpty ? "" : " animations \(animations)")")
        guard depth < 1 else { return }
        for sublayer in state.sublayers.prefix(60) { trace(sublayer, depth: depth + 1, surface: surface) }
    }

    /// Starts showing surfaces, once, when a context is first made for one.
    static func start() {
        guard !started else { return }
        started = true
        Dispatch.onMain { tick() }
    }

    private static func tick() {
        ObjCRuntime.autoreleasepool { present() }
        Dispatch.onMain(after: 1.0 / 60) { tick() }
    }

    /// Shows each surface to show with its context's layers, and closes the
    /// windows of those no longer shown.
    private static func present() {
        guard let lookup, let countSymbol = lookup(coreGraphics, "perry_cgs_surface_count"),
              let readSymbol = lookup(coreGraphics, "perry_cgs_surface_at") else { return }
        let count = unsafeBitCast(countSymbol, to: Count.self)(), read = unsafeBitCast(readSymbol, to: Read.self)
        SDL_PumpEvents()
        var seen = Set<Key>()
        for index in 0..<count {
            var window: UInt32 = 0, surface: UInt32 = 0, contextID: UInt32 = 0, level: Int32 = 0, alpha: Float = 1
            var frame = CGRect.zero
            guard read(index, &window, &surface, &contextID, &frame, &level, &alpha), frame.width >= 1, frame.height >= 1,
                  let found = ContextRegistry.shared.context(contextID) else { continue }
            defer { ObjCRuntime.release(found) }
            let key = Key(window: window, surface: surface)
            seen.insert(key)
            guard let layer = CAContext.objCInstance(found, ownership: .retain).layer(), let shown = show(key, frame: frame) else { continue }
            layer.layoutIfNeeded()
            let summary = layer.state.sublayers.map { "\($0.state.position) \($0.state.animations.count)" }.joined(separator: ";")
            if traceLayers, traced[key] != summary {
                traced[key] = summary
                trace(layer, depth: 0, surface: surface)
            }
            Compositor.display(layer)
            let pointer = UnsafeMutableRawPointer(shown.renderer.unsafePointer)
            DisplayListCompositor.shared(pointer, scale: CGFloat(shown.window.pixelDensity)).draw([layer], size: frame.size, upward: true)
            Compositor.finishFrame(shown.renderer)
        }
        for key in shown.keys where !seen.contains(key) {
            if let gone = shown.removeValue(forKey: key) {
                PerryCARendererGone(UnsafeMutableRawPointer(gone.renderer.unsafePointer))
            }
        }
    }

    /// The window a surface is shown in, made or moved to its frame.
    private static func show(_ key: Key, frame: CGRect) -> Shown? {
        if let existing = shown[key] {
            if existing.frame != frame {
                existing.frame = frame
                SDL_SetWindowPosition(existing.window.unsafePointer, Int32(frame.minX), Int32(frame.minY))
                SDL_SetWindowSize(existing.window.unsafePointer, Int32(frame.width), Int32(frame.height))
            }
            return existing
        }
        guard !failed.contains(key) else { return nil }
        guard (try? SDL.initialize(subSystems: [.video])) != nil else {
            failed.insert(key)
            return nil
        }
        let window: SDLWindow, renderer: SDLRenderer
        do {
            window = try SDLWindow { properties throws(SDLError) in
                try properties.setString("SDL.window.create.title", "Surface")
                try properties.setNumber("SDL.window.create.x", Int64(frame.minX))
                try properties.setNumber("SDL.window.create.y", Int64(frame.minY))
                try properties.setNumber("SDL.window.create.width", Int64(frame.width))
                try properties.setNumber("SDL.window.create.height", Int64(frame.height))
                try properties.setBoolean("SDL.window.create.borderless", true)
                try properties.setBoolean("SDL.window.create.transparent", true)
                try properties.setBoolean("SDL.window.create.hidden", true)
            }
            // OpenGL ES where there is a GPU, and otherwise what SDL has.
            if let gles = SDLRenderer.Driver(name: "opengles2"), let made = try? SDLRenderer(window: window, driver: gles) {
                renderer = made
            } else {
                renderer = try SDLRenderer(window: window, driver: .default)
            }
        } catch {
            quartzWarning("a window for the window server's surface \(key.surface) could not be made: \(error)")
            failed.insert(key)
            return nil
        }
        X11Docks.describe(window)
        SDL_ShowWindow(window.unsafePointer)
        SDL_SetWindowPosition(window.unsafePointer, Int32(frame.minX), Int32(frame.minY))
        let made = Shown(window: window, renderer: renderer, frame: frame)
        shown[key] = made
        return made
    }
}

/// The EWMH properties that keep a window where it is on X11, as a dock:
/// from libX11, opened when SDL uses X11.
private enum X11Docks {
    typealias InternAtom = @convention(c) (UnsafeMutableRawPointer?, UnsafePointer<CChar>?, Int32) -> UInt
    typealias ChangeProperty = @convention(c) (UnsafeMutableRawPointer?, UInt, UInt, UInt, Int32, Int32,
                                               UnsafePointer<UInt8>?, Int32) -> Int32
    typealias Flush = @convention(c) (UnsafeMutableRawPointer?) -> Int32

    nonisolated(unsafe) private static let xlib: (InternAtom, ChangeProperty, Flush)? = {
        guard let library = dlopen("libX11.so.6", RTLD_NOW | RTLD_GLOBAL),
              let intern = dlsym(library, "XInternAtom"), let change = dlsym(library, "XChangeProperty"),
              let flush = dlsym(library, "XFlush") else { return nil }
        return (unsafeBitCast(intern, to: InternAtom.self), unsafeBitCast(change, to: ChangeProperty.self),
                unsafeBitCast(flush, to: Flush.self))
    }()

    static func describe(_ window: SDLWindow) {
        guard SDL_GetCurrentVideoDriver().map({ String(cString: $0) }) == "x11", let (intern, change, flush) = xlib else { return }
        let properties = SDL_GetWindowProperties(window.unsafePointer)
        guard let display = SDL_GetPointerProperty(properties, "SDL.window.x11.display", nil) else { return }
        let xWindow = UInt(SDL_GetNumberProperty(properties, "SDL.window.x11.window", 0))
        guard xWindow != 0 else { return }
        func atom(_ name: String) -> UInt { intern(display, name, 0) }
        func set(_ property: String, _ values: [UInt]) {
            values.withUnsafeBufferPointer { buffer in
                buffer.baseAddress!.withMemoryRebound(to: UInt8.self, capacity: values.count * MemoryLayout<UInt>.size) {
                    _ = change(display, xWindow, atom(property), 4 /* XA_ATOM */, 32, 0, $0, Int32(values.count))
                }
            }
        }
        set("_NET_WM_WINDOW_TYPE", [atom("_NET_WM_WINDOW_TYPE_DOCK")])
        set("_NET_WM_STATE", ["_NET_WM_STATE_ABOVE", "_NET_WM_STATE_STICKY", "_NET_WM_STATE_SKIP_TASKBAR",
                              "_NET_WM_STATE_SKIP_PAGER"].map(atom))
        _ = flush(display)
    }
}
