import CPerryGeometry
import Glibc
import PerryObjCInterop

/// With PERRY_APPKIT_SNAPSHOT set to a path, the frontmost window is
/// written there as a PNG every couple of seconds while it draws, with its
/// view tree beside it in <path>.txt: to see what an app shows where the
/// desktop allows no screenshots.
enum Snapshot {
    nonisolated(unsafe) static let path: String? = getenv("PERRY_APPKIT_SNAPSHOT").map { String(cString: $0) }
    nonisolated(unsafe) private static var lastWrite = 0.0

    private typealias CreateWithURL = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, Int, UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?
    private typealias AddImage = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void
    private typealias Finalize = @convention(c) (UnsafeMutableRawPointer?) -> Bool

    private static let coreGraphics = "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics"

    private static func function<T>(_ name: String, as type: T.Type) -> T? {
        guard let symbol = Symbols.symbol(coreGraphics, "perry_native_" + name) ?? Symbols.symbol(coreGraphics, "_" + name) else { return nil }
        return unsafeBitCast(symbol, to: type)
    }

    nonisolated(unsafe) private static var waiting = false

    /// After the windows draw: the frontmost one, two seconds after the
    /// last. A change sooner than that is written when they are up, as the
    /// window may not draw again.
    static func windowsDrew() {
        guard let path else { return }
        guard Clock.now - lastWrite >= 2 else {
            guard !waiting else { return }
            waiting = true
            Dispatch.after(nanoseconds: Int64((2 - (Clock.now - lastWrite)) * 1e9) + 1_000_000) {
                waiting = false
                windowsDrew()
            }
            return
        }
        guard let window = Windows.all.last(where: { $0.visible && $0.sdlWindow != nil }) else { return }
        lastWrite = Clock.now
        write(window, to: path)
    }

    static func write(_ window: NSWindow, to path: String) {
        guard let root = window.rootView, let layer = root.layer,
              let context = CG.makeContext(size: window.frame.size, scale: window.backingScale) else { return }
        defer { CG.release(context) }
        // Layers draw from the top; the bitmap context's y is upwards.
        CG.translateCTM(context, 0, window.frame.height)
        CG.scaleCTM(context, 1, -1)
        Send.void(layer.objcObject, "renderInContext:", context)
        guard let image = CG.bitmapContextCreateImage(context) else { return }
        defer { CG.release(image) }
        guard let create = function("CGImageDestinationCreateWithURL", as: CreateWithURL.self),
              let add = function("CGImageDestinationAddImage", as: AddImage.self),
              let finalize = function("CGImageDestinationFinalize", as: Finalize.self),
              let urlClass = Classes.named("NSURL"),
              let url = Send.object(urlClass.pointer, "fileURLWithPath:", NSObject(objCReturnValue: path.objCReturnValue()).objcObject)
        else { return }
        let type = NSObject(objCReturnValue: "public.png".objCReturnValue())
        guard let destination = create(url, type.objcObject, 1, nil) else { return }
        defer { CG.release(destination) }
        add(destination, image, nil)
        _ = finalize(destination)
        let tree = Trace.describe(root)
        if let file = fopen(path + ".txt", "w") {
            fputs(tree + "\n", file)
            fclose(file)
        }
    }
}


// Render only a window owned by this AppKit instance. The source rectangle
// uses window coordinates and the destination uses the caller's context.
@c(perry_appkit_draw_window_contents)
public func drawWindowContents(_ context: UnsafeMutableRawPointer, _ destination: CGRect,
                               _ number: UInt32, _ source: CGRect) -> Bool {
    guard let window = Windows.numbered(Int(number)), let layer = window.rootView?.layer else { return false }
    let source = source.width == 0 && source.height == 0 ? CGRect(origin: .zero, size: window.frame.size) : source
    guard source.width > 0, source.height > 0, destination.width > 0, destination.height > 0 else { return false }
    CG.saveGState(context)
    defer { CG.restoreGState(context) }
    CG.clipToRect(context, destination)
    CG.translateCTM(context, destination.minX, destination.minY)
    CG.scaleCTM(context, destination.width / source.width, destination.height / source.height)
    CG.translateCTM(context, -source.minX, window.frame.height - source.minY)
    CG.scaleCTM(context, 1, -1)
    Send.void(layer.objcObject, "renderInContext:", context)
    return true
}
