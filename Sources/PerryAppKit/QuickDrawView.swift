import CPerryGeometry
import PerryObjCInterop

#if arch(i386) || arch(powerpc)
@ObjCClass("NSQuickDrawView")
open class NSQuickDrawView: NSView {
    private typealias Port = UnsafeMutableRawPointer
    private typealias ViewPort = @convention(c) (UnsafeMutableRawPointer, Port?, Int32, Int32) -> Port?
    private typealias GetWorld = @convention(c) (UnsafeMutablePointer<Port?>, UnsafeMutablePointer<Port?>) -> Void
    private typealias SetWorld = @convention(c) (Port?, Port?) -> Void
    private typealias Flush = @convention(c) (Port, UnsafeMutableRawPointer?) -> Void

    private var port: Port?
    private var previousWorlds: [(Port?, Port?)] = []

    deinit {
        typealias Dispose = @convention(c) (Port) -> Void
        if let port { Self.function("_DisposeGWorld", as: Dispose.self)?(port) }
    }

    private static func function<T>(_ name: String, as type: T.Type) -> T? {
        let carbon = "/System/Library/Frameworks/Carbon.framework/Versions/A/Carbon"
        return Symbols.symbol(carbon, name).map { unsafeBitCast($0, to: type) }
    }

    @ObjCMethod("qdPort")
    func quickDrawPort() -> UnsafeMutableRawPointer? {
        let size = bounds.size
        guard size.width > 0, size.width <= 4092, size.height > 0, size.height <= 32767,
              let updated = Self.function("_PerryQuickDrawViewPort", as: ViewPort.self)?(
                objcObject, port, Int32(size.width.rounded(.up)), Int32(size.height.rounded(.up))
              ) else { return nil }
        port = updated
        return updated
    }

    private func focus(_ port: Port?) {
        var oldPort: Port?
        var oldDevice: Port?
        Self.function("_GetGWorld", as: GetWorld.self)?(&oldPort, &oldDevice)
        previousWorlds.append((oldPort, oldDevice))
        if let port { Self.function("_SetGWorld", as: SetWorld.self)?(port, nil) }
    }

    private func restoreWorld() {
        if let (oldPort, oldDevice) = previousWorlds.popLast() {
            Self.function("_SetGWorld", as: SetWorld.self)?(oldPort, oldDevice)
        }
    }

    @ObjCMethod("lockFocus")
    override func lockFocus() {
        super.lockFocus()
        focus(quickDrawPort())
    }

    @ObjCMethod("lockFocusIfCanDraw")
    override func lockFocusIfCanDraw() -> Bool {
        guard window != nil, !hidden, quickDrawPort() != nil else { return false }
        lockFocus()
        return true
    }

    @ObjCMethod("unlockFocus")
    override func unlockFocus() {
        restoreWorld()
        super.unlockFocus()
        if let port { Self.function("_QDFlushPortBuffer", as: Flush.self)?(port, nil) }
    }

    @ObjCMethod("drawLayer:inContext:")
    override func draw(_ layer: NSObject?, in context: UnsafeMutableRawPointer?) {
        focus(quickDrawPort())
        defer { restoreWorld() }
        super.draw(layer, in: context)
    }
}
#endif
