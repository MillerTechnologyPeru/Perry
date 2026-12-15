import CPerryGeometry
import Glibc
import PerryObjCInterop

// What the window server would answer an app that has no screen recording
// and no accessibility permission, which is all an app here can be told:
// other processes' windows, the screen's pixels and other apps' events are
// not to be had on Linux. So there is no screen capture (no display
// streams, no images of displays or windows, the preflight says no), the
// window list has no windows, and an event tap isn't made. The private
// connection calls answer as macOS does for windows it doesn't know: they
// succeed and change nothing. Displays' color space is sRGB, and fonts are
// drawn without smoothing, as macOS now draws them.

/// The connection to the window server: one, of this process.
private let connection: Int32 = 0x1_0F03

@c(_CGSMainConnectionID) public func CGSMainConnectionID() -> Int32 { connection }
@c(__CGSDefaultConnection) public func _CGSDefaultConnection() -> Int32 { connection }

/// kCGErrorSuccess: a sandboxed process may be denied what it never had.
@c(_CGSSetDenyWindowServerConnections) public func CGSSetDenyWindowServerConnections(_ deny: Bool) -> Int32 { 0 }

@c(_CGSSetWindowAlpha)
public func CGSSetWindowAlpha(_ connection: Int32, _ window: UInt32, _ alpha: Float) -> Int32 { 0 }

// The host compositor controls window shadows.
@c(_CGSSetWindowShadowParameters)
public func CGSSetWindowShadowParameters(_ connection: Int32, _ window: UInt32, _ radius: CGFloat,
                                         _ density: CGFloat, _ offsetX: Int32, _ offsetY: Int32) -> Int32 {
    1006  // kCGErrorNotImplemented
}

@c(_CGSSetWindowTransform)
public func CGSSetWindowTransform(_ connection: Int32, _ window: UInt32, _ transform: CGAffineTransform) -> Int32 { 0 }

/// (connection, window, width, height, mesh of CGPointWarps).
@c(_CGSSetWindowWarp)
public func CGSSetWindowWarp(_ connection: Int32, _ window: UInt32, _ width: Int32, _ height: Int32, _ mesh: UnsafeRawPointer?) -> Int32 { 0 }

// MARK: - Windows

/// No windows are listed: an empty array (+1).
@c(_CGWindowListCopyWindowInfo)
public func CGWindowListCopyWindowInfo(_ option: UInt32, _ relativeToWindow: UInt32) -> Ref? {
    NSMutableArray.of([]).objCOwnedReturnValue()
}

/// The descriptions of the windows of the array: none is known, an empty
/// array (+1).
@c(_CGWindowListCreateDescriptionFromArray)
public func CGWindowListCreateDescriptionFromArray(_ windowArray: Ref?) -> Ref? {
    guard windowArray != nil else { return nil }
    return NSMutableArray.of([]).objCOwnedReturnValue()
}

@DarwinC("_CGWindowListCreateImage")
public func CGWindowListCreateImage(_ bounds: CGRect, _ option: UInt32, _ window: UInt32, _ imageOption: UInt32) -> Ref? { nil }

@DarwinC("_CGWindowListCreateImageFromArray")
public func CGWindowListCreateImageFromArray(_ bounds: CGRect, _ windowArray: Ref?, _ imageOption: UInt32) -> Ref? { nil }

@ObjCConstants
enum WindowListKeys {
    static let kCGWindowNumber = "kCGWindowNumber"
    static let kCGWindowStoreType = "kCGWindowStoreType"
    static let kCGWindowLayer = "kCGWindowLayer"
    static let kCGWindowBounds = "kCGWindowBounds"
    static let kCGWindowSharingState = "kCGWindowSharingState"
    static let kCGWindowAlpha = "kCGWindowAlpha"
    static let kCGWindowOwnerPID = "kCGWindowOwnerPID"
    static let kCGWindowMemoryUsage = "kCGWindowMemoryUsage"
    static let kCGWindowOwnerName = "kCGWindowOwnerName"
    static let kCGWindowName = "kCGWindowName"
    static let kCGWindowIsOnscreen = "kCGWindowIsOnscreen"
    static let kCGWindowBackingLocationVideoMemory = "kCGWindowBackingLocationVideoMemory"
}

/// The legacy thumbnail API draws this process's own window into a context.
@DarwinC("_CGContextCopyWindowContentsToRect")
public func CGContextCopyWindowContentsToRect(_ context: Ref?, _ destination: CGRect,
                                              _ owner: Int32, _ window: UInt32, _ source: CGRect) -> Int32 {
    guard let context, owner == connection else { return 1001 }
    typealias DrawWindow = @convention(c) (Ref, CGRect, UInt32, CGRect) -> Bool
    let appKit = "/System/Library/Frameworks/AppKit.framework/AppKit"
    let symbol = appKit.withCString { library in
        "perry_appkit_draw_window_contents".withCString { providerSymbolLookup?(library, $0) }
    }
    guard let symbol else { return 1006 }
    return unsafeBitCast(symbol, to: DrawWindow.self)(context, destination, window, source) ? 0 : 1001
}

// MARK: - Screen capture

@c(_CGPreflightScreenCaptureAccess) public func CGPreflightScreenCaptureAccess() -> Bool { false }
@c(_CGRequestScreenCaptureAccess) public func CGRequestScreenCaptureAccess() -> Bool { false }

@c(_CGDisplayCreateImage) public func CGDisplayCreateImage(_ display: UInt32) -> Ref? { nil }

@DarwinC("_CGDisplayCreateImageForRect")
public func CGDisplayCreateImageForRect(_ display: UInt32, _ rect: CGRect) -> Ref? { nil }

/// (display, width, height, pixel format, properties, handler): no stream.
@c(_CGDisplayStreamCreate)
public func CGDisplayStreamCreate(_ display: UInt32, _ width: Int, _ height: Int, _ pixelFormat: Int32, _ properties: Ref?,
                                  _ handler: Ref?) -> Ref? { nil }

@c(_CGDisplayStreamCreateWithDispatchQueue)
public func CGDisplayStreamCreateWithDispatchQueue(_ display: UInt32, _ width: Int, _ height: Int, _ pixelFormat: Int32,
                                                   _ properties: Ref?, _ queue: Ref?, _ handler: Ref?) -> Ref? { nil }

/// kCGErrorIllegalArgument: there is no stream to start or stop.
@c(_CGDisplayStreamStart) public func CGDisplayStreamStart(_ stream: Ref?) -> Int32 { 1001 }
@c(_CGDisplayStreamStop) public func CGDisplayStreamStop(_ stream: Ref?) -> Int32 { 1001 }
@c(_CGDisplayStreamGetRunLoopSource) public func CGDisplayStreamGetRunLoopSource(_ stream: Ref?) -> Ref? { nil }

@c(_CGDisplayStreamUpdateGetRects)
public func CGDisplayStreamUpdateGetRects(_ update: Ref?, _ rectType: Int32, _ count: UnsafeMutablePointer<Int>?) -> UnsafeRawPointer? {
    count?.pointee = 0
    return nil
}

@ObjCConstants
enum DisplayStreamKeys {
    static let kCGDisplayStreamSourceRect = "kCGDisplayStreamSourceRect"
    static let kCGDisplayStreamDestinationRect = "kCGDisplayStreamDestinationRect"
    static let kCGDisplayStreamPreserveAspectRatio = "kCGDisplayStreamPreserveAspectRatio"
    static let kCGDisplayStreamColorSpace = "kCGDisplayStreamColorSpace"
    static let kCGDisplayStreamMinimumFrameTime = "kCGDisplayStreamMinimumFrameTime"
    static let kCGDisplayStreamShowCursor = "kCGDisplayStreamShowCursor"
    static let kCGDisplayStreamQueueDepth = "kCGDisplayStreamQueueDepth"
    static let kCGDisplayStreamYCbCrMatrix = "kCGDisplayStreamYCbCrMatrix"
}

// MARK: - Displays and fonts

/// sRGB (+1).
@c(_CGDisplayCopyColorSpace)
public func CGDisplayCopyColorSpace(_ display: UInt32) -> Ref? {
    let name = "kCGColorSpaceSRGB".objCOwnedReturnValue()
    defer { ObjCRuntime.release(name) }
    return CGColorSpaceCreateWithName(name)
}

@c(_CGDisplayUsesForceToGray) public func CGDisplayUsesForceToGray() -> Bool { false }

@c(_CGFontRenderingGetFontSmoothingDisabled) public func CGFontRenderingGetFontSmoothingDisabled() -> Bool { true }

// MARK: - Events

/// No tap is made: an app needs accessibility permission for one.
@c(_CGEventTapCreate)
public func CGEventTapCreate(_ tap: UInt32, _ place: UInt32, _ options: UInt32, _ eventsOfInterest: UInt64,
                             _ callback: UnsafeRawPointer?, _ userInfo: UnsafeMutableRawPointer?) -> Ref? { nil }

@c(_CGEventTapCreateForPid)
public func CGEventTapCreateForPid(_ pid: Int32, _ place: UInt32, _ options: UInt32, _ eventsOfInterest: UInt64,
                                   _ callback: UnsafeRawPointer?, _ userInfo: UnsafeMutableRawPointer?) -> Ref? { nil }

@c(_CGEventTapEnable) public func CGEventTapEnable(_ tap: Ref?, _ enable: Bool) {}
@c(_CGEventTapIsEnabled) public func CGEventTapIsEnabled(_ tap: Ref?) -> Bool { false }

/// The events of the type there have been: those of other apps aren't
/// seen, so none are counted.
@c(_CGEventSourceCounterForEventType)
public func CGEventSourceCounterForEventType(_ stateID: Int32, _ eventType: UInt32) -> UInt32 { 0 }

// Private style descriptors are versioned by Quartz. A null result lets
// callers draw without the cosmetic effect when that style is unavailable.
@c(_CGStyleCreateShadow) public func CGStyleCreateShadow(_ descriptor: UnsafeRawPointer?) -> Ref? { nil }

private final class WindowRegion {
    let rects: [CGRect]
    init(_ rects: [CGRect]) { self.rects = rects }
}

@c(_CGSNewRegionWithRect)
public func CGSNewRegionWithRect(_ rect: UnsafePointer<CGRect>?, _ result: UnsafeMutablePointer<Ref?>?) -> Int32 {
    guard let result else { return 1001 }
    result.pointee = nil
    guard let rect else { return 1001 }
    result.pointee = Unmanaged.passRetained(WindowRegion([rect.pointee])).toOpaque()
    return 0
}

@c(_CGSUnionRegionWithRect)
public func CGSUnionRegionWithRect(_ region: Ref?, _ rect: UnsafePointer<CGRect>?, _ result: UnsafeMutablePointer<Ref?>?) -> Int32 {
    guard let result else { return 1001 }
    result.pointee = nil
    guard let region, let rect else { return 1001 }
    let rects = Unmanaged<WindowRegion>.fromOpaque(region).takeUnretainedValue().rects
    result.pointee = Unmanaged.passRetained(WindowRegion(rects + [rect.pointee])).toOpaque()
    return 0
}

@c(_CGSReleaseRegion)
public func CGSReleaseRegion(_ region: Ref?) -> Int32 {
    guard let region else { return 1001 }
    Unmanaged<WindowRegion>.fromOpaque(region).release()
    return 0
}

@c(_CGSSetWindowOpaqueShape)
public func CGSSetWindowOpaqueShape(_ connection: Int32, _ window: UInt32, _ region: Ref?) -> Int32 { 0 }
