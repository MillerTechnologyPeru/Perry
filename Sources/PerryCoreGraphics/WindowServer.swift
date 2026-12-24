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
private var windowServerConnection: Int32 { connection }

@c(_CGSMainConnectionID) public func CGSMainConnectionID() -> Int32 { connection }
@c(__CGSDefaultConnection) public func _CGSDefaultConnection() -> Int32 { connection }

/// Perry does not provide a window-server screen watcher.
@c(_SLSIsScreenWatcherPresent)
public func SLSIsScreenWatcherPresent() -> Bool { false }

@c(_CGSInputModifierKeyState)
public func CGSInputModifierKeyState(_ connection: Int32, _ modifier: UInt32) -> Bool {
    guard modifier < 16 else { return false }
    #if arch(arm)
    // No CGEvent here, as there are no displays: iOS apps only (Displays.swift).
    return false
    #else
    return CGEventSourceFlagsState(1) & (UInt64(1) << (16 + modifier)) != 0
    #endif
}

/// CGSNewConnection(attributes, &connection): another connection is this
/// process's one.
@c(_CGSNewConnection)
public func CGSNewConnection(_ attributes: UnsafeRawPointer?, _ connection: UnsafeMutablePointer<Int32>?) -> Int32 {
    connection?.pointee = windowServerConnection
    return 0
}

/// CGSGetEventPort(connection, &port): the Mach port the window server sends
/// the connection's events to. Events come through SDL here, so it's a
/// receive right of the process's own that nothing is sent to.
/// kCGErrorFailure when
/// no port can be made.
@c(_CGSGetEventPort)
public func CGSGetEventPort(_ connection: Int32, _ port: UnsafeMutablePointer<UInt32>?) -> Int32 {
    guard let made = EventPort.port else {
        port?.pointee = 0
        return 1000
    }
    port?.pointee = made
    return 0
}

private enum EventPort {
    typealias Allocate = @convention(c) (UInt32, Int32, UnsafeMutablePointer<UInt32>?) -> Int32

    /// One receive right, made the first time it's asked for.
    nonisolated(unsafe) static let port: UInt32? = {
        let libSystem = "/usr/lib/libSystem.B.dylib"
        guard let allocate = providerSymbolLookup?(libSystem, "_mach_port_allocate").map({ unsafeBitCast($0, to: Allocate.self) }),
              let task = providerSymbolLookup?(libSystem, "_mach_task_self_")?.load(as: UInt32.self) else { return nil }
        var name: UInt32 = 0
        // MACH_PORT_RIGHT_RECEIVE
        return allocate(task, 1, &name) == 0 && name != 0 ? name : nil
    }()
}

/// CGSRegisterConnectionNotifyProc(connection, function, type, context):
/// taken; the window server sends none of these notifications here.
@c(_CGSRegisterConnectionNotifyProc)
public func CGSRegisterConnectionNotifyProc(_ connection: Int32, _ function: UnsafeRawPointer?, _ type: UInt32,
                                            _ context: UnsafeMutableRawPointer?) -> Int32 { 0 }

/// SkyLight's process-wide window-server notifications use the same
/// unsupported event source as the connection notifications above.
@c(_SLSRegisterNotifyProc)
public func SLSRegisterNotifyProc(_ function: UnsafeRawPointer?, _ type: UInt32,
                                  _ context: UnsafeMutableRawPointer?) -> Int32 { 0 }

@c(_SLSRemoveNotifyProc)
public func SLSRemoveNotifyProc(_ function: UnsafeRawPointer?, _ type: UInt32,
                                _ context: UnsafeMutableRawPointer?) -> Int32 { 0 }

/// CGSMenuBarExists(connection): the desktop has a menu bar.
@c(_CGSMenuBarExists)
public func CGSMenuBarExists(_ connection: Int32) -> Bool { true }

/// CGSSetSymbolicHotKeyWithExclusion(hot key, exclusion): taken; the
/// desktop's own shortcuts are its own.
@c(_CGSSetSymbolicHotKeyWithExclusion)
public func CGSSetSymbolicHotKeyWithExclusion(_ hotKey: Int32, _ exclusion: Int32) -> Int32 { 0 }

/// CoreDockRegisterDocklingUIServer(callback): a callback for the
/// Dock's items; taken, and it's never called.
@c(_CoreDockRegisterDocklingUIServer)
public func CoreDockRegisterDocklingUIServer(_ callback: UnsafeRawPointer?) -> Int32 { 0 }

/// MSHCreateMIGServerSource(allocator, order, subsystem, flags, port, info):
/// a run loop source serving a MIG subsystem on a Mach port, for other
/// processes to call. There are no Mach messages among processes here, so
/// there is none: NULL.
@c(_MSHCreateMIGServerSource)
public func MSHCreateMIGServerSource(_ allocator: UnsafeRawPointer?, _ order: Int, _ subsystem: UnsafeRawPointer?,
                                     _ flags: UInt, _ port: UInt32, _ info: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? { nil }

/// MSHCreateMachServerSource(allocator, flags, callback, context, port,
/// info): a run loop source calling back with each message on a Mach port,
/// such as the window server's event port. No messages come here, so it's
/// a source that is never signaled.
@c(_MSHCreateMachServerSource)
public func MSHCreateMachServerSource(_ allocator: UnsafeRawPointer?, _ flags: UInt, _ callback: UnsafeRawPointer?,
                                      _ context: UnsafeRawPointer?, _ port: UInt32,
                                      _ info: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    typealias Create = @convention(c) (UnsafeRawPointer?, Int, UnsafeRawPointer?) -> UnsafeMutableRawPointer?
    guard let create = providerSymbolLookup?("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation",
                                             "_CFRunLoopSourceCreate") else { return nil }
    // CFRunLoopSourceContext, version 0: version, info, retain, release,
    // copyDescription, equal, hash, schedule, cancel, perform.
    var sourceContext = [UnsafeRawPointer?](repeating: nil, count: 10)
    sourceContext[9] = unsafeBitCast(neverPerformed, to: UnsafeRawPointer.self)
    return sourceContext.withUnsafeBufferPointer { unsafeBitCast(create, to: Create.self)(allocator, 0, $0.baseAddress) }
}

private let neverPerformed: @convention(c) (UnsafeMutableRawPointer?) -> Void = { _ in }

// MARK: - Windows of the window server's own

// Windows made straight from the window server rather than with AppKit are
// ServerWindows.swift's.
// What's set on an AppKit window, by its number, is taken.

/// CGWindowContextCreate(connection, window, options): no such window.
@c(_CGWindowContextCreate)
public func CGWindowContextCreate(_ connection: Int32, _ window: UInt32, _ options: Ref?) -> Ref? { nil }

/// CGSDisableUpdate and CGSReenableUpdate(connection): hold the screen's
/// updates while windows change, and let them go. Each window is drawn as
/// it changes here.
@c(_CGSDisableUpdate)
public func CGSDisableUpdate(_ connection: Int32) -> Int32 { 0 }
@c(_CGSReenableUpdate)
public func CGSReenableUpdate(_ connection: Int32) -> Int32 { 0 }

/// CGSSetSystemStatusBarWindowSubitemOffsets(connection, window, …): where
/// in a menu bar item's window its subitems are, for the window server to
/// tell clicks apart. Taken: the desktop's bar takes the clicks.
@c(_CGSSetSystemStatusBarWindowSubitemOffsets)
public func CGSSetSystemStatusBarWindowSubitemOffsets(_ connection: Int32, _ window: UInt32, _ a: Int32, _ b: Int32) -> Int32 { 0 }

/// The events a window gets when no app's window is in front: taken.
@c(_CGSSetBackgroundEventMask)
public func CGSSetBackgroundEventMask(_ connection: Int32, _ mask: UInt32) -> Int32 { 0 }

@c(_CGSSetBackgroundEventMaskAndShape)
public func CGSSetBackgroundEventMaskAndShape(_ connection: Int32, _ mask: UInt32, _ shape: Ref?) -> Int32 { 0 }

/// The connection that owns the desktop and other processes' windows:
/// taken, as there are no others here to own.
@c(_CGSSetUniversalOwner)
public func CGSSetUniversalOwner(_ connection: Int32) -> Int32 { 0 }

@c(_CGSSetOtherUniversalConnection)
public func CGSSetOtherUniversalConnection(_ connection: Int32, _ other: Int32) -> Int32 { 0 }

/// CGSSetConnectionProperty(connection, target, key, value): a property the
/// window server keeps for a connection. Taken and not kept.
@c(_CGSSetConnectionProperty)
public func CGSSetConnectionProperty(_ connection: Int32, _ target: Int32, _ key: Ref?, _ value: Ref?) -> Int32 { 0 }

/// CGSGetActiveDisplayList: CGGetActiveDisplayList's private form.
@c(_CGSGetActiveDisplayList)
public func CGSGetActiveDisplayList(_ capacity: UInt32, _ displays: UnsafeMutablePointer<UInt32>?,
                                    _ count: UnsafeMutablePointer<UInt32>?) -> Int32 {
    #if arch(arm)
    count?.pointee = 0
    return 0
    #else
    return CGGetActiveDisplayList(capacity, displays, count)
    #endif
}

/// CGSSetWindowType(connection, window, type): the kind of window the
/// window server treats it as. Taken.
@c(_CGSSetWindowType)
public func CGSSetWindowType(_ connection: Int32, _ window: UInt32, _ type: Int32) -> Int32 { 0 }

/// CGSGetSystemBackgroundWindow(connection, display, &window): the window
/// the window server draws the desktop's color in. There is none here.
@c(_CGSGetSystemBackgroundWindow)
public func CGSGetSystemBackgroundWindow(_ connection: Int32, _ display: UInt32, _ window: UnsafeMutablePointer<UInt32>?) -> Int32 {
    window?.pointee = 0
    return 0
}

/// CGSGetDisplayBounds(display, &bounds): CGDisplayBounds's private form.
@c(_CGSGetDisplayBounds)
public func CGSGetDisplayBounds(_ display: UInt32, _ bounds: UnsafeMutablePointer<CGRect>?) -> Int32 {
    #if arch(arm)
    bounds?.pointee = CGRect()
    #else
    bounds?.pointee = CGDisplayBounds(display)
    #endif
    return 0
}

/// CGSGetDisplayDepth(display, &depth): bits a pixel, 32 as every mode here.
@c(_CGSGetDisplayDepth)
public func CGSGetDisplayDepth(_ display: UInt32, _ depth: UnsafeMutablePointer<Int32>?) -> Int32 {
    depth?.pointee = 32
    return 0
}

/// The desktop picture's settings: DesktopPictureCopyDisplay(display, …) is a display's, and
/// DesktopPictureCopyValue(settings, key) one of them. None are kept here.
@c(_DesktopPictureCopyDisplay)
public func DesktopPictureCopyDisplay(_ display: UInt32, _ options: UnsafeRawPointer?) -> Ref? { nil }

@c(_DesktopPictureCopyValue)
public func DesktopPictureCopyValue(_ settings: Ref?, _ key: Ref?) -> Ref? { nil }

/// CGSServerOperationState(operation): whether the window server is in the
/// midst of an operation, as a switch of users. It never is here.
@c(_CGSServerOperationState)
public func CGSServerOperationState(_ operation: Int32) -> Bool { false }

// Drags between processes, through the window server. Taken; none come.

@c(_CoreDragRegisterClient)
public func CoreDragRegisterClient(_ connection: Int32, _ window: Int32, _ client: UnsafeMutableRawPointer?) -> Int32 { 0 }

@c(_CoreDragInstallTrackingHandlerOnConnection)
public func CoreDragInstallTrackingHandlerOnConnection(_ connection: Int32, _ handler: UnsafeRawPointer?,
                                                       _ context: UnsafeMutableRawPointer?, _ a: Int32, _ b: Int32) -> Int32 { 0 }

@c(_CoreDragInstallReceiveHandlerOnConnection)
public func CoreDragInstallReceiveHandlerOnConnection(_ connection: Int32, _ handler: UnsafeRawPointer?,
                                                      _ context: UnsafeMutableRawPointer?, _ a: Int32, _ b: Int32) -> Int32 { 0 }

/// kCGErrorSuccess: a sandboxed process may be denied what it never had.
@c(_CGSSetDenyWindowServerConnections) public func CGSSetDenyWindowServerConnections(_ deny: Bool) -> Int32 { 0 }


// AppKit updates the SDL title directly.
@c(_CGSSetWindowTitle)
public func CGSSetWindowTitle(_ connection: Int32, _ window: UInt32, _ title: Ref?) -> Int32 { 0 }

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

/// A region: its rectangles, of which the window server's calls here keep
/// the union's bounds where they combine regions.
final class WindowRegion {
    let rects: [CGRect]
    init(_ rects: [CGRect]) { self.rects = rects }

    var bounds: CGRect { rects.reduce(CGRect.null) { $0.union($1) }.standardizedOrZero }

    static func region(_ object: Ref?) -> WindowRegion? {
        object.map { Unmanaged<WindowRegion>.fromOpaque($0).takeUnretainedValue() }
    }

    /// A region's bounds, or none's: zero.
    static func bounds(_ object: Ref?) -> CGRect { region(object)?.bounds ?? .zero }

    /// A new region (+1) into `result`.
    static func store(_ rects: [CGRect], _ result: UnsafeMutablePointer<Ref?>?) -> Int32 {
        guard let result else { return 1001 }
        result.pointee = Unmanaged.passRetained(WindowRegion(rects.filter { !$0.isEmpty })).toOpaque()
        return 0
    }
}

private extension CGRect {
    var standardizedOrZero: CGRect { isNull ? .zero : standardized }
}

@c(_CGSGetRegionBounds)
public func CGSGetRegionBounds(_ region: Ref?, _ bounds: UnsafeMutablePointer<CGRect>?) -> Int32 {
    guard let region = WindowRegion.region(region) else { return 1001 }
    bounds?.pointee = region.bounds
    return 0
}

@c(_CGSNewRegionWithRectList)
public func CGSNewRegionWithRectList(_ rects: UnsafePointer<CGRect>?, _ count: UInt32, _ result: UnsafeMutablePointer<Ref?>?) -> Int32 {
    WindowRegion.store(rects.map { Array(UnsafeBufferPointer(start: $0, count: Int(count))) } ?? [], result)
}

@c(_CGSCopyRegion)
public func CGSCopyRegion(_ region: Ref?, _ result: UnsafeMutablePointer<Ref?>?) -> Int32 {
    WindowRegion.store(WindowRegion.region(region)?.rects ?? [], result)
}

@c(_CGSOffsetRegion)
public func CGSOffsetRegion(_ region: Ref?, _ dx: CGFloat, _ dy: CGFloat, _ result: UnsafeMutablePointer<Ref?>?) -> Int32 {
    WindowRegion.store((WindowRegion.region(region)?.rects ?? []).map { $0.offsetBy(dx: dx, dy: dy) }, result)
}

@c(_CGSInsetRegion)
public func CGSInsetRegion(_ region: Ref?, _ dx: CGFloat, _ dy: CGFloat, _ result: UnsafeMutablePointer<Ref?>?) -> Int32 {
    WindowRegion.store((WindowRegion.region(region)?.rects ?? []).map { $0.insetBy(dx: dx, dy: dy) }, result)
}

@c(_CGSIntersectRegionWithRect)
public func CGSIntersectRegionWithRect(_ region: Ref?, _ rect: UnsafePointer<CGRect>?, _ result: UnsafeMutablePointer<Ref?>?) -> Int32 {
    guard let rect = rect?.pointee else { return 1001 }
    return WindowRegion.store((WindowRegion.region(region)?.rects ?? []).map { $0.intersection(rect) }.filter { !$0.isNull }, result)
}

@c(_CGSIntersectRegion)
public func CGSIntersectRegion(_ first: Ref?, _ second: Ref?, _ result: UnsafeMutablePointer<Ref?>?) -> Int32 {
    let a = WindowRegion.region(first)?.rects ?? [], b = WindowRegion.region(second)?.rects ?? []
    return WindowRegion.store(a.flatMap { r in b.map { r.intersection($0) } }.filter { !$0.isNull }, result)
}

/// The exclusive or, as the union: the same for regions that don't
/// overlap.
@c(_CGSXorRegion)
public func CGSXorRegion(_ first: Ref?, _ second: Ref?, _ result: UnsafeMutablePointer<Ref?>?) -> Int32 {
    WindowRegion.store((WindowRegion.region(first)?.rects ?? []) + (WindowRegion.region(second)?.rects ?? []), result)
}

@c(_CGSRegionIsRectangular)
public func CGSRegionIsRectangular(_ region: Ref?) -> Bool { (WindowRegion.region(region)?.rects.count ?? 0) <= 1 }

@c(_CGSPointInRegion)
public func CGSPointInRegion(_ region: Ref?, _ point: UnsafePointer<CGPoint>?) -> Bool {
    guard let point = point?.pointee else { return false }
    return WindowRegion.region(region)?.rects.contains { $0.contains(point) } ?? false
}

/// CGSQuadrangleToRegion(quadrangle, options, &region): the quadrangle,
/// its four corners passed by value, as its corners' bounds.
@c(_CGSQuadrangleToRegion)
public func CGSQuadrangleToRegion(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat,
                                  _ x2: CGFloat, _ y2: CGFloat, _ x3: CGFloat, _ y3: CGFloat,
                                  _ options: Int32, _ result: UnsafeMutablePointer<Ref?>?) -> Int32 {
    let xs = [x0, x1, x2, x3], ys = [y0, y1, y2, y3]
    return WindowRegion.store([CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)], result)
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

@c(_CGSNewEmptyRegion)
public func CGSNewEmptyRegion(_ result: UnsafeMutablePointer<Ref?>?) -> Int32 {
    guard let result else { return 1001 }
    result.pointee = Unmanaged.passRetained(WindowRegion([])).toOpaque()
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
