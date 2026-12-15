import CPerryGeometry
import Glibc
import PerryObjCInterop

// The windows a program makes straight from the window server, as Mac OS X
// 10.5's Dock makes its own, and their surfaces: what each is (its frame in
// the screen's coordinates, from the top left, its level, alpha and tags,
// and whether it's ordered in) and what each surface shows. A surface bound
// to a Core Animation context shows the context's layers; QuartzCore draws
// those into a window of the desktop's of the surface's size and place,
// which it finds here (perry_cgs_surface_count and perry_cgs_surface_at).
// Windows no surface is bound for aren't shown: their content would be
// drawn through a window context, which there isn't yet.

final class ServerWindow {
    var frame: CGRect
    var level: Int32 = 0
    var alpha: Float = 1
    var isOrderedIn = false
    var tags: UInt64 = 0
    var surfaces: [UInt32: ServerSurface] = [:]
    var properties: [String: Ref] = [:]

    init(frame: CGRect) { self.frame = frame }

    deinit { for value in properties.values { ObjCRuntime.release(value) } }
}

final class ServerSurface {
    /// Where the surface is in its window.
    var bounds: CGRect = .zero
    var isOrderedIn = false
    var isOpaque = true
    /// The Core Animation context whose layers it shows, by its id.
    var contextID: UInt32 = 0
}

enum ServerWindows {
    static let lock = Lock()
    nonisolated(unsafe) static var windows: [UInt32: ServerWindow] = [:]
    nonisolated(unsafe) private static var nextWindow: UInt32 = 0x100
    nonisolated(unsafe) private static var nextSurface: UInt32 = 1

    static func add(_ window: ServerWindow) -> UInt32 {
        lock.withLock {
            nextWindow += 1
            windows[nextWindow] = window
            return nextWindow
        }
    }

    static func newSurfaceID() -> UInt32 {
        lock.withLock {
            nextSurface += 1
            return nextSurface
        }
    }

    /// Runs `body` with the window, under the lock: kCGErrorIllegalArgument
    /// (1001) when there's no such window.
    static func with(_ id: UInt32, _ body: (ServerWindow) -> Void) -> Int32 {
        lock.withLock {
            guard let window = windows[id] else { return 1001 }
            body(window)
            return 0
        }
    }

    /// The surfaces to show, in order: each bound to a context, in a window
    /// that's ordered in, by the window's level and then its number.
    static func shown() -> [(window: UInt32, surface: UInt32, context: UInt32, frame: CGRect, level: Int32, alpha: Float)] {
        lock.withLock {
            var shown: [(UInt32, UInt32, UInt32, CGRect, Int32, Float)] = []
            for (id, window) in windows where window.isOrderedIn {
                for (surfaceID, surface) in window.surfaces where surface.isOrderedIn && surface.contextID != 0 {
                    let frame = surface.bounds.offsetBy(dx: window.frame.minX, dy: window.frame.minY)
                    shown.append((id, surfaceID, surface.contextID, frame, window.level, window.alpha))
                }
            }
            return shown.sorted { ($0.4, $0.0, $0.1) < ($1.4, $1.0, $1.1) }
        }
    }
}

// MARK: - Geometry

/// The rectangle arithmetic the window server's calls need, over this
/// module's CGRect functions.
extension CGRect {
    static var zero: CGRect { CGRect(origin: CGPoint(x: 0, y: 0), size: CGSize(width: 0, height: 0)) }
    static var null: CGRect { CGRect(origin: CGPoint(x: .infinity, y: .infinity), size: CGSize(width: 0, height: 0)) }
    init(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) {
        self.init(origin: CGPoint(x: x, y: y), size: CGSize(width: width, height: height))
    }
    var minX: CGFloat { CGRectStandardize(self).origin.x }
    var minY: CGFloat { CGRectStandardize(self).origin.y }
    var width: CGFloat { abs(size.width) }
    var height: CGFloat { abs(size.height) }
    var isNull: Bool { CGRectIsNull(self) }
    var isEmpty: Bool { CGRectIsEmpty(self) }
    var standardized: CGRect { CGRectStandardize(self) }
    func offsetBy(dx: CGFloat, dy: CGFloat) -> CGRect { CGRectOffset(self, dx, dy) }
    func insetBy(dx: CGFloat, dy: CGFloat) -> CGRect { CGRectInset(self, dx, dy) }
    func union(_ other: CGRect) -> CGRect { CGRectUnion(self, other) }
    func intersection(_ other: CGRect) -> CGRect { CGRectIntersection(self, other) }
    func contains(_ point: CGPoint) -> Bool { CGRectContainsPoint(self, point) }
}

// MARK: - Windows

/// CGSNewWindowWithOpaqueShape(connection, backing, x, y, shape, opaque
/// shape, options, tags, tag size, &window): a window at x, y the size of
/// its shape's bounds.
@c(_CGSNewWindowWithOpaqueShape)
public func CGSNewWindowWithOpaqueShape(_ connection: Int32, _ backing: Int32, _ x: CGFloat, _ y: CGFloat,
                                        _ shape: Ref?, _ opaqueShape: Ref?, _ options: Int32, _ tags: UnsafeRawPointer?,
                                        _ tagSize: Int32, _ window: UnsafeMutablePointer<UInt32>?) -> Int32 {
    guard let window else { return 1001 }
    let bounds = WindowRegion.bounds(shape)
    let made = ServerWindow(frame: CGRect(x: x + bounds.minX, y: y + bounds.minY, width: bounds.width, height: bounds.height))
    if let tags, tagSize >= 32 { made.tags = tags.loadUnaligned(as: UInt64.self) }
    window.pointee = ServerWindows.add(made)
    return 0
}

/// CGSNewWindow(connection, backing, x, y, shape, &window).
@c(_CGSNewWindow)
public func CGSNewWindow(_ connection: Int32, _ backing: Int32, _ x: CGFloat, _ y: CGFloat, _ shape: Ref?,
                         _ window: UnsafeMutablePointer<UInt32>?) -> Int32 {
    CGSNewWindowWithOpaqueShape(connection, backing, x, y, shape, nil, 0, nil, 0, window)
}

@c(_CGSReleaseWindow)
public func CGSReleaseWindow(_ connection: Int32, _ window: UInt32) -> Int32 {
    ServerWindows.lock.withLock { ServerWindows.windows.removeValue(forKey: window) != nil ? 0 : 1001 }
}

/// CGSSetWindowShape(connection, window, x, y, shape): the window moves to
/// x, y and takes its shape's size.
@c(_CGSSetWindowShape)
public func CGSSetWindowShape(_ connection: Int32, _ window: UInt32, _ x: CGFloat, _ y: CGFloat, _ shape: Ref?) -> Int32 {
    let bounds = WindowRegion.bounds(shape)
    return ServerWindows.with(window) {
        $0.frame = CGRect(x: x + bounds.minX, y: y + bounds.minY, width: bounds.width, height: bounds.height)
    }
}

/// CGSSetWindowShapeWithWeighting(connection, window, x, y, shape, …).
@c(_CGSSetWindowShapeWithWeighting)
public func CGSSetWindowShapeWithWeighting(_ connection: Int32, _ window: UInt32, _ x: CGFloat, _ y: CGFloat, _ shape: Ref?,
                                           _ weighting: Int32) -> Int32 {
    CGSSetWindowShape(connection, window, x, y, shape)
}

@c(_CGSMoveWindow)
public func CGSMoveWindow(_ connection: Int32, _ window: UInt32, _ point: UnsafePointer<CGPoint>?) -> Int32 {
    guard let point = point?.pointee else { return 1001 }
    return ServerWindows.with(window) { $0.frame.origin = point }
}

@c(_CGSGetWindowBounds)
public func CGSGetWindowBounds(_ connection: Int32, _ window: UInt32, _ bounds: UnsafeMutablePointer<CGRect>?) -> Int32 {
    ServerWindows.with(window) { bounds?.pointee = $0.frame }
}

@c(_CGSGetScreenRectForWindow)
public func CGSGetScreenRectForWindow(_ connection: Int32, _ window: UInt32, _ bounds: UnsafeMutablePointer<CGRect>?) -> Int32 {
    CGSGetWindowBounds(connection, window, bounds)
}

@c(_CGSSetWindowLevel)
public func CGSSetWindowLevel(_ connection: Int32, _ window: UInt32, _ level: Int32) -> Int32 {
    // Windows the window server doesn't know, as an AppKit window's number
    // is here, are taken as before.
    _ = ServerWindows.with(window) { $0.level = level }
    return 0
}

@c(_CGSGetWindowLevel)
public func CGSGetWindowLevel(_ connection: Int32, _ window: UInt32, _ level: UnsafeMutablePointer<Int32>?) -> Int32 {
    ServerWindows.with(window) { level?.pointee = $0.level }
}

@c(_CGSSetWindowAlpha)
public func CGSSetWindowAlpha(_ connection: Int32, _ window: UInt32, _ alpha: Float) -> Int32 {
    _ = ServerWindows.with(window) { $0.alpha = alpha }
    return 0
}

@c(_CGSGetWindowAlpha)
public func CGSGetWindowAlpha(_ connection: Int32, _ window: UInt32, _ alpha: UnsafeMutablePointer<Float>?) -> Int32 {
    ServerWindows.with(window) { alpha?.pointee = $0.alpha }
}

/// CGSOrderWindow(connection, window, place, relative to): in above or
/// below another (1, -1), or out (0).
@c(_CGSOrderWindow)
public func CGSOrderWindow(_ connection: Int32, _ window: UInt32, _ place: Int32, _ relativeTo: UInt32) -> Int32 {
    _ = ServerWindows.with(window) { $0.isOrderedIn = place != 0 }
    return 0
}

@c(_CGSSetWindowTags)
public func CGSSetWindowTags(_ connection: Int32, _ window: UInt32, _ tags: UnsafeRawPointer?, _ size: Int32) -> Int32 {
    if let tags, size >= 32 { _ = ServerWindows.with(window) { $0.tags |= tags.loadUnaligned(as: UInt64.self) } }
    return 0
}

@c(_CGSClearWindowTags)
public func CGSClearWindowTags(_ connection: Int32, _ window: UInt32, _ tags: UnsafeRawPointer?, _ size: Int32) -> Int32 {
    if let tags, size >= 32 { _ = ServerWindows.with(window) { $0.tags &= ~tags.loadUnaligned(as: UInt64.self) } }
    return 0
}

@c(_CGSGetWindowTags)
public func CGSGetWindowTags(_ connection: Int32, _ window: UInt32, _ tags: UnsafeMutableRawPointer?, _ size: Int32) -> Int32 {
    ServerWindows.with(window) { if let tags, size >= 32 { tags.storeBytes(of: $0.tags, as: UInt64.self) } }
}

/// CGSSetWindowProperty(connection, window, key, value): kept, retained.
@c(_CGSSetWindowProperty)
public func CGSSetWindowProperty(_ connection: Int32, _ window: UInt32, _ key: Ref?, _ value: Ref?) -> Int32 {
    guard let key else { return 1001 }
    let name = String(objCArgument: key)
    return ServerWindows.with(window) {
        if let old = $0.properties[name] { ObjCRuntime.release(old) }
        $0.properties[name] = value.flatMap { ObjCRuntime.retain($0) }
    }
}

/// CGSCopyWindowProperty(connection, window, key, &value) (+1).
@c(_CGSCopyWindowProperty)
public func CGSCopyWindowProperty(_ connection: Int32, _ window: UInt32, _ key: Ref?, _ value: UnsafeMutablePointer<Ref?>?) -> Int32 {
    guard let key else { return 1001 }
    let name = String(objCArgument: key)
    return ServerWindows.with(window) { value?.pointee = $0.properties[name].flatMap { ObjCRuntime.retain($0) } }
}

/// CGSGetWindowOwner(connection, window, &owner): this process's connection.
@c(_CGSGetWindowOwner)
public func CGSGetWindowOwner(_ connection: Int32, _ window: UInt32, _ owner: UnsafeMutablePointer<Int32>?) -> Int32 {
    owner?.pointee = connection
    return ServerWindows.lock.withLock { ServerWindows.windows[window] != nil ? 0 : 1001 }
}

// What's set on a window that changes how it looks or takes events, which
// the desktop's windows don't do: taken.
@c(_CGSSetWindowOpacity)
public func CGSSetWindowOpacity(_ connection: Int32, _ window: UInt32, _ opaque: Bool) -> Int32 { 0 }
@c(_CGSSetWindowEventMask)
public func CGSSetWindowEventMask(_ connection: Int32, _ window: UInt32, _ mask: UInt32) -> Int32 { 0 }
@c(_CGSSetWindowEventShape)
public func CGSSetWindowEventShape(_ connection: Int32, _ window: UInt32, _ shape: Ref?) -> Int32 { 0 }
@c(_CGSSetWindowClipShape)
public func CGSSetWindowClipShape(_ connection: Int32, _ window: UInt32, _ shape: Ref?) -> Int32 { 0 }
@c(_CGSSetWindowShadowParameters)
public func CGSSetWindowShadowParameters(_ connection: Int32, _ window: UInt32, _ standardDeviation: CGFloat, _ density: CGFloat,
                                         _ offsetX: Int32, _ offsetY: Int32) -> Int32 { 0 }
@c(_CGSInvalidateWindowShadow)
public func CGSInvalidateWindowShadow(_ connection: Int32, _ window: UInt32) -> Int32 { 0 }
@c(_CGSSetWindowSharingState)
public func CGSSetWindowSharingState(_ connection: Int32, _ window: UInt32, _ state: Int32) -> Int32 { 0 }

// MARK: - Surfaces

@c(_CGSAddSurface)
public func CGSAddSurface(_ connection: Int32, _ window: UInt32, _ surface: UnsafeMutablePointer<UInt32>?) -> Int32 {
    let id = ServerWindows.newSurfaceID()
    let result = ServerWindows.with(window) { $0.surfaces[id] = ServerSurface() }
    surface?.pointee = result == 0 ? id : 0
    return result
}

@c(_CGSRemoveSurface)
public func CGSRemoveSurface(_ connection: Int32, _ window: UInt32, _ surface: UInt32) -> Int32 {
    ServerWindows.with(window) { $0.surfaces[surface] = nil }
}

/// CGSSetSurfaceBounds(connection, window, surface, bounds): where it is in
/// its window.
@c(_CGSSetSurfaceBounds)
public func CGSSetSurfaceBounds(_ connection: Int32, _ window: UInt32, _ surface: UInt32, _ bounds: CGRect) -> Int32 {
    ServerWindows.with(window) { $0.surfaces[surface]?.bounds = bounds }
}

@c(_CGSSetSurfaceOpacity)
public func CGSSetSurfaceOpacity(_ connection: Int32, _ window: UInt32, _ surface: UInt32, _ opaque: Bool) -> Int32 {
    ServerWindows.with(window) { $0.surfaces[surface]?.isOpaque = opaque }
}

/// CGSOrderSurface(connection, window, surface, place, relative to): in
/// (non-zero) or out (0).
@c(_CGSOrderSurface)
public func CGSOrderSurface(_ connection: Int32, _ window: UInt32, _ surface: UInt32, _ place: Int32, _ relativeTo: UInt32) -> Int32 {
    ServerWindows.with(window) { $0.surfaces[surface]?.isOrderedIn = place != 0 }
}

/// CGSBindSurface(connection, window, surface, kind, options, context):
/// what the surface shows; kind 4 is a Core Animation context, by its id.
@c(_CGSBindSurface)
public func CGSBindSurface(_ connection: Int32, _ window: UInt32, _ surface: UInt32, _ kind: Int32, _ options: Int32,
                           _ context: UInt32) -> Int32 {
    ServerWindows.with(window) { $0.surfaces[surface]?.contextID = kind == 4 ? context : 0 }
}

// MARK: - For QuartzCore

/// The number of surfaces to show now; perry_cgs_surface_at reads each.
@c(perry_cgs_surface_count)
public func perry_cgs_surface_count() -> Int { ServerWindows.shown().count }

/// The index'th surface to show, from the back: its window's and its own
/// numbers, its context's id, its frame on the screen, its window's level
/// and alpha. False past the last.
@c(perry_cgs_surface_at)
public func perry_cgs_surface_at(_ index: Int, _ window: UnsafeMutablePointer<UInt32>?, _ surface: UnsafeMutablePointer<UInt32>?,
                                 _ context: UnsafeMutablePointer<UInt32>?, _ frame: UnsafeMutablePointer<CGRect>?,
                                 _ level: UnsafeMutablePointer<Int32>?, _ alpha: UnsafeMutablePointer<Float>?) -> Bool {
    let shown = ServerWindows.shown()
    guard index >= 0, index < shown.count else { return false }
    let item = shown[index]
    window?.pointee = item.window
    surface?.pointee = item.surface
    context?.pointee = item.context
    frame?.pointee = item.frame
    level?.pointee = item.level
    alpha?.pointee = item.alpha
    return true
}
