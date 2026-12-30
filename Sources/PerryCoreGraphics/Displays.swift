import CPerryGeometry
import Glibc
import PerryObjCInterop
import CSDL3
import SDL3Swift

// Mac apps' alone: iOS has no display services or CGEvent, so armv7, which
// runs only iOS apps, has none of this.
#if !arch(arm)
// Quartz Display Services and the cursor, as games ask about the screen:
// one display, the primary one SDL3 reports, with its desktop mode and the full-screen modes
// SDL lists. Points are SDL's window coordinates (over the desktop's scale
// on X11, as AppKit's are), global coordinates have
// their origin at the display's top left, as Quartz's do. Without SDL or a
// display it is 1920 by 1080 at 60 Hz. Gamma tables are the identity and
// can't be changed; events made with CGEvent aren't posted anywhere.

/// The main display's CGDirectDisplayID.
private let mainDisplay: UInt32 = 1
/// kCGErrorSuccess, kCGErrorIllegalArgument.
private let success: Int32 = 0
private let illegalArgument: Int32 = 1001

/// A display mode: its size in points and pixels and its refresh rate.
final class DisplayModeState {
    let width: Int, height: Int, pixelWidth: Int, pixelHeight: Int
    let refreshRate: Double

    // All modes are valid and safe. Only the virtual desktop is default and native.
    let ioFlags: UInt32

    init(width: Int, height: Int, density: Double, refreshRate: Double, isDesktop: Bool = false) {
        ioFlags = isDesktop ? 0x0200_0007 : 0x3
        (self.width, self.height) = (width, height)
        pixelWidth = Int((Double(width) * density).rounded())
        pixelHeight = Int((Double(height) * density).rounded())
        self.refreshRate = refreshRate
    }
}

@ObjCClass("CGDisplayMode")
public final class CGDisplayModeObject: NSObject {
    static let states = StateTable<DisplayModeState>()

    @ObjCMethod("dealloc")
    func dealloc() {
        CGDisplayModeObject.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: CGDisplayModeObject.objCClass.pointer)
    }
}

enum Displays {
    /// SDL3, started for its displays; nil without a display or when SDL can't start.
    nonisolated(unsafe) private static let display: SDLVideoDisplay? = {
        guard getenv("DISPLAY") != nil || getenv("WAYLAND_DISPLAY") != nil else { return nil }
        guard (try? SDL.initialize(subSystems: [.video])) != nil else { return nil }
        let primary = SDLVideoDisplay.primary
        return primary.rawValue == 0 ? nil : primary
    }()

    static var name: String {
        guard let display, let name = SDL_GetDisplayName(display.rawValue), name.pointee != 0 else { return "Perry Display" }
        return String(cString: name)
    }

    private static func mode(_ found: SDLDisplayMode, isDesktop: Bool = false) -> DisplayModeState {
        let density = found.pixelDensity, rate = found.refreshRate
        return DisplayModeState(width: found.width, height: found.height, density: density > 0 ? density : 1, refreshRate: rate > 0 ? rate : 60, isDesktop: isDesktop)
    }

    /// SDL's coordinates per point. SDL's X11 driver gives the screen in
    /// pixels and the desktop's scale (Xft.dpi) as the display's content
    /// scale, which AppKit takes as the screen's points: global coordinates
    /// here are those points too, as on a Mac, so that a place the program
    /// warps the mouse to is the one AppKit reports it at.
    static let scale: CGFloat = {
        guard let display, let driver = SDL_GetCurrentVideoDriver(), String(cString: driver) == "x11" else { return 1 }
        return CGFloat(max(display.contentScale, 1))
    }()

    static var bounds: CGRect {
        let fallback = CGRect(origin: CGPoint(x: 0, y: 0), size: CGSize(width: 1920, height: 1080))
        guard let display, let rect = try? display.bounds else { return fallback }
        return CGRect(origin: CGPoint(x: CGFloat(rect.x) / scale, y: CGFloat(rect.y) / scale),
                      size: CGSize(width: CGFloat(rect.width) / scale, height: CGFloat(rect.height) / scale))
    }

    static var current: DisplayModeState {
        if let display, let desktop = try? SDLDisplayMode(display: display) { return mode(desktop, isDesktop: true) }
        return DisplayModeState(width: Int(bounds.size.width), height: Int(bounds.size.height), density: 1, refreshRate: 60, isDesktop: true)
    }

    /// Sizes a Mac's display had modes of, which programs ask for by size.
    private static let usualSizes = [(640, 480), (800, 600), (1024, 768), (1152, 864), (1280, 720), (1280, 960), (1280, 1024),
                                     (1600, 900), (1600, 1200), (1920, 1080)]

    /// The full-screen modes, the desktop's first: SDL's, and the usual
    /// sizes that fit the desktop's where SDL has none of them. A display
    /// needn't have a mode for a program to be shown in it: AppKit scales a
    /// window of a mode's size to the screen (and a panel turned on its
    /// side has SDL listing its modes turned, none of a size asked for).
    static var all: [DisplayModeState] {
        let desktop = current
        var modes = [desktop]
        for found in (try? display?.modes()) ?? [] {
            let state = mode(found)
            if !modes.contains(where: { $0.width == state.width && $0.height == state.height && $0.refreshRate == state.refreshRate }) {
                modes.append(state)
            }
        }
        for (width, height) in usualSizes where width <= desktop.width && height <= desktop.height {
            if !modes.contains(where: { $0.width == width && $0.height == height }) {
                modes.append(DisplayModeState(width: width, height: height, density: 1, refreshRate: desktop.refreshRate))
            }
        }
        return modes
    }

    static func object(_ state: DisplayModeState) -> Ref { makeObject(CGDisplayModeObject.objCClass, CGDisplayModeObject.states, state) }

    /// AppKit moves the mouse where it shows a window scaled to the screen
    /// from a display mode's size: the place is in that window's terms.
    private static func appKitWarps(to point: CGPoint) -> Bool {
        guard let event = ObjCRuntime.registeredClassPair("NSEvent")?.cls else { return false }
        typealias Warp = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, Int, Int) -> Bool
        return unsafeBitCast(ObjCRuntime.msgSend, to: Warp.self)(event, ObjCRuntime.selector("_perryWarpMouseToX:y:"),
                                                                Int(point.x.rounded()), Int(point.y.rounded()))
    }

    static func warp(to point: CGPoint) {
        guard display != nil, !appKitWarps(to: point) else { return }
        try? SDL.warpMouse(toGlobal: (Float(point.x * scale), Float(point.y * scale)))
    }

    /// The mouse as AppKit places it, where SDL's place isn't the screen's.
    private static var appKitMouse: CGPoint? {
        guard let event = ObjCRuntime.registeredClassPair("NSEvent")?.cls else { return nil }
        typealias Locate = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer) -> Bool
        var place = (0.0, 0.0)
        let known = withUnsafeMutablePointer(to: &place) {
            unsafeBitCast(ObjCRuntime.msgSend, to: Locate.self)(event, ObjCRuntime.selector("_perryMouseLocation:"), UnsafeMutableRawPointer($0))
        }
        return known ? CGPoint(x: CGFloat(place.0), y: CGFloat(place.1)) : nil
    }

    static var mouse: CGPoint {
        guard display != nil else { return CGPoint(x: 0, y: 0) }
        if let place = appKitMouse { return place }
        let state = SDL.globalMouseState
        return CGPoint(x: CGFloat(state.x) / scale, y: CGFloat(state.y) / scale)
    }

    /// Where the mouse was when CGGetLastMouseDelta last asked.
    nonisolated(unsafe) private static var lastMouse: CGPoint?
    private static let mouseLock = Lock()

    /// The mouse's movement since the last time this was asked; none the
    /// first time.
    static func mouseDelta() -> (x: Int32, y: Int32) {
        let now = mouse
        return mouseLock.withLock {
            defer { lastMouse = now }
            guard let last = lastMouse else { return (0, 0) }
            let dx = Double(now.x - last.x).rounded(), dy = Double(now.y - last.y).rounded()
            return (Int32(clamping: Int(max(-2e9, min(2e9, dx)))), Int32(clamping: Int(max(-2e9, min(2e9, dy)))))
        }
    }
}

// MARK: - Displays

@c(_CoreDisplay_DisplayCreateInfoDictionary)
public func CoreDisplay_DisplayCreateInfoDictionary(_ display: UInt32) -> Ref? {
    guard display == mainDisplay else { return nil }
    let names = NSMutableDictionary.of([("en_US", .string(Displays.name))])
    return NSMutableDictionary.of([
        ("DisplayProductName", names), ("kCGDisplayIsVirtualDevice", .number(1))
    ]).objCOwnedReturnValue()
}

@c(_CGMainDisplayID) public func CGMainDisplayID() -> UInt32 { mainDisplay }

/// Perry exposes a single virtual display. Its identity is independent of
/// SDL's transient display number, resolution and the host's hardware.
@c(_CGDisplayCreateUUIDFromDisplayID)
public func CGDisplayCreateUUIDFromDisplayID(_ display: UInt32) -> UnsafeMutableRawPointer? {
    guard display == mainDisplay, let lookup = providerSymbolLookup else { return nil }
    typealias Create = @convention(c) (UnsafeRawPointer?, UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?
    let foundation = "/System/Library/Frameworks/CoreFoundation.framework/Versions/A/CoreFoundation"
    guard let create = foundation.withCString({ library in
        "_CFUUIDCreateFromString".withCString { lookup(library, $0) }
    }) else { return nil }
    let name = NSObject.string("83BF9030-750A-4CDF-AD0E-142C26331225")
    return unsafeBitCast(create, to: Create.self)(nil, name.objcObject)
}

@c(_CGDisplayGetDisplayIDFromUUID)
public func CGDisplayGetDisplayIDFromUUID(_ uuid: UnsafeMutableRawPointer?) -> UInt32 {
    guard let uuid, let current = CGDisplayCreateUUIDFromDisplayID(mainDisplay) else { return 0 }
    let display = NSObject(objcObject: current, ownership: .adopt)
    typealias Equal = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer) -> Bool
    let equal = unsafeBitCast(ObjCRuntime.msgSend, to: Equal.self)
    return equal(display.objcObject, ObjCRuntime.selector("isEqual:"), uuid) ? mainDisplay : 0
}

@ObjCConstants
enum DeviceProfileKeys {
    static let kColorSyncDeviceClass = "DeviceClass"
    static let kColorSyncDisplayDeviceClass = "mntr"
    static let kColorSyncDeviceID = "DeviceID"
    static let kColorSyncDeviceDescription = "DeviceDescription"
    static let kColorSyncDeviceProfileID = "DeviceProfileID"
    static let kColorSyncDeviceProfileIsCurrent = "DeviceProfileIsCurrent"
    static let kColorSyncDeviceProfileIsDefault = "DeviceProfileIsDefault"
    static let kColorSyncDeviceProfileIsFactory = "DeviceProfileIsFactory"
    static let kColorSyncDeviceProfileURL = "DeviceProfileURL"
}

public typealias ColorSyncDeviceProfileIterator = @convention(c) (Ref, Ref?) -> Bool

extension NSURL {
    @ObjCClassMethod("fileURLWithPath:") static func profileURL(path: String) -> NSURL?
}

/// Enumerate a file-backed sRGB profile for the virtual display when
/// installed. A built-in color space alone has no profile URL to visit.
@c(_ColorSyncIterateDeviceProfiles)
public func ColorSyncIterateDeviceProfiles(_ callback: ColorSyncDeviceProfileIterator?, _ context: Ref?) {
    let profiles = ["/usr/share/color/icc/sRGB.icc", "/usr/share/color/icc/colord/sRGB.icc",
                    "/usr/share/color/icc/ghostscript/srgb.icc"]
    guard let callback, let path = profiles.first(where: { access($0, R_OK) == 0 }),
          let url = NSURL.profileURL(path: path),
          let uuid = CGDisplayCreateUUIDFromDisplayID(mainDisplay) else { return }
    let device = NSObject(objcObject: uuid, ownership: .adopt)
    let yes = NSNumber.make(bool: true)
    let profile = NSMutableDictionary.of([
        ("DeviceProfileURL", url), ("DeviceClass", .string("mntr")), ("DeviceID", device),
        ("DeviceDescription", .string(Displays.name)), ("DeviceProfileID", .string("sRGB")),
        ("DeviceProfileIsCurrent", yes), ("DeviceProfileIsDefault", yes), ("DeviceProfileIsFactory", yes)
    ])
    withExtendedLifetime(profile) { _ = callback(profile.objcObject, context) }
}

private func list(_ capacity: UInt32, _ displays: UnsafeMutablePointer<UInt32>?, _ count: UnsafeMutablePointer<UInt32>?) -> Int32 {
    if let displays, capacity > 0 { displays[0] = mainDisplay }
    count?.pointee = displays == nil ? 1 : min(capacity, 1)
    return success
}

@c(_CGGetOnlineDisplayList)
public func CGGetOnlineDisplayList(_ capacity: UInt32, _ displays: UnsafeMutablePointer<UInt32>?, _ count: UnsafeMutablePointer<UInt32>?) -> Int32 {
    list(capacity, displays, count)
}

@c(_CGGetActiveDisplayList)
public func CGGetActiveDisplayList(_ capacity: UInt32, _ displays: UnsafeMutablePointer<UInt32>?, _ count: UnsafeMutablePointer<UInt32>?) -> Int32 {
    list(capacity, displays, count)
}

@DarwinC("_CGGetDisplaysWithPoint")
public func CGGetDisplaysWithPoint(_ point: CGPoint, _ capacity: UInt32, _ displays: UnsafeMutablePointer<UInt32>?,
                                   _ count: UnsafeMutablePointer<UInt32>?) -> Int32 {
    list(capacity, displays, count)
}

@DarwinC("_CGGetDisplaysWithRect")
public func CGGetDisplaysWithRect(_ rect: CGRect, _ capacity: UInt32, _ displays: UnsafeMutablePointer<UInt32>?,
                                  _ count: UnsafeMutablePointer<UInt32>?) -> Int32 {
    guard CGRectIntersectsRect(CGRectStandardize(rect), Displays.bounds) else {
        count?.pointee = 0
        return success
    }
    return list(capacity, displays, count)
}

@c(_CGDisplayBounds) public func CGDisplayBounds(_ display: UInt32) -> CGRect { Displays.bounds }
@c(_CGDisplayPixelsWide) public func CGDisplayPixelsWide(_ display: UInt32) -> Int { Int(Displays.bounds.size.width) }
@c(_CGDisplayPixelsHigh) public func CGDisplayPixelsHigh(_ display: UInt32) -> Int { Int(Displays.bounds.size.height) }

/// The display's size in millimeters, as if 96 points an inch.
@c(_CGDisplayScreenSize)
public func CGDisplayScreenSize(_ display: UInt32) -> CGSize {
    let bounds = Displays.bounds
    return CGSize(width: bounds.size.width / 96 * 25.4, height: bounds.size.height / 96 * 25.4)
}

@c(_CGDisplayIsMain) public func CGDisplayIsMain(_ display: UInt32) -> UInt32 { display == mainDisplay ? 1 : 0 }
@c(_CGDisplayIsActive) public func CGDisplayIsActive(_ display: UInt32) -> UInt32 { display == mainDisplay ? 1 : 0 }
@c(_CGDisplayIsOnline) public func CGDisplayIsOnline(_ display: UInt32) -> UInt32 { display == mainDisplay ? 1 : 0 }
/// The host window system composites Perry's windows.
@c(_CGDisplayUsesOpenGLAcceleration)
public func CGDisplayUsesOpenGLAcceleration(_ display: UInt32) -> UInt32 { 0 }

@c(_CGDisplayIsBuiltin) public func CGDisplayIsBuiltin(_ display: UInt32) -> UInt32 { 0 }
@c(_CGDisplayIsInMirrorSet) public func CGDisplayIsInMirrorSet(_ display: UInt32) -> UInt32 { 0 }
@c(_CGDisplayIsAsleep) public func CGDisplayIsAsleep(_ display: UInt32) -> UInt32 { 0 }
@c(_CGDisplayMirrorsDisplay) public func CGDisplayMirrorsDisplay(_ display: UInt32) -> UInt32 { 0 }
@c(_CGDisplayPrimaryDisplay) public func CGDisplayPrimaryDisplay(_ display: UInt32) -> UInt32 { mainDisplay }
@c(_CGDisplayUnitNumber) public func CGDisplayUnitNumber(_ display: UInt32) -> UInt32 { 0 }
@c(_CGDisplayVendorNumber) public func CGDisplayVendorNumber(_ display: UInt32) -> UInt32 { 0 }
@c(_CGDisplayModelNumber) public func CGDisplayModelNumber(_ display: UInt32) -> UInt32 { 0 }
@c(_CGDisplaySerialNumber) public func CGDisplaySerialNumber(_ display: UInt32) -> UInt32 { 0 }
@c(_CGDisplayRotation) public func CGDisplayRotation(_ display: UInt32) -> Double { 0 }

/// CGWindowLevel CGWindowLevelForKey(CGWindowLevelKey): the levels of
/// windows, as macOS has them, by key (kCGBaseWindowLevelKey 0 to
/// kCGAssistiveTechHighWindowLevelKey 20).
private let windowLevels: [Int32] = [
    Int32.min, Int32.min + 1, Int32.min + 20, -20, 0, 3, 3, 20, 24, 25, 8, 101, 500, 1000,
    Int32.max - 16, 102, 200, 19, Int32.min + 40, Int32.max - 17, 1500,
]

@c(_CGWindowLevelForKey)
public func CGWindowLevelForKey(_ key: Int32) -> Int32 { key >= 0 && Int(key) < windowLevels.count ? windowLevels[Int(key)] : 0 }

/// The level shielding windows (a captured display's) are at.
@c(_CGShieldingWindowLevel) public func CGShieldingWindowLevel() -> Int32 { Int32.max - 1 - 16 }

/// The OpenGL display mask of a display: the one display is the first bit.
@c(_CGDisplayIDToOpenGLDisplayMask)
public func CGDisplayIDToOpenGLDisplayMask(_ display: UInt32) -> UInt32 { display == mainDisplay ? 1 : 0 }

@c(_CGOpenGLDisplayMaskToDisplayID)
public func CGOpenGLDisplayMaskToDisplayID(_ mask: UInt32) -> UInt32 { mask & 1 != 0 ? mainDisplay : 0 }

/// The display's IOKit service: there is no IOKit registry entry for it here.
@c(_CGDisplayIOServicePort) public func CGDisplayIOServicePort(_ display: UInt32) -> UInt32 { 0 }

/// How long local events are held back after the cursor is moved by the
/// program: they never are here.
@DarwinC("_CGSetLocalEventsSuppressionInterval") public func CGSetLocalEventsSuppressionInterval(_ seconds: Double) -> Int32 { 0 }

/// Displays aren't reconfigured here: the callback is never called.
@c(_CGDisplayRegisterReconfigurationCallback)
public func CGDisplayRegisterReconfigurationCallback(_ callback: UnsafeRawPointer?, _ info: UnsafeMutableRawPointer?) -> Int32 { success }

@c(_CGDisplayRemoveReconfigurationCallback)
public func CGDisplayRemoveReconfigurationCallback(_ callback: UnsafeRawPointer?, _ info: UnsafeMutableRawPointer?) -> Int32 { success }

/// The display's Metal device: none, as MTLCreateSystemDefaultDevice
/// answers here.
@c(_CGDirectDisplayCopyCurrentMetalDevice)
public func CGDirectDisplayCopyCurrentMetalDevice(_ display: UInt32) -> Ref? { nil }

// MARK: - Display modes

/// Window Server mode indices follow the same desktop-first order as
/// CGDisplayCopyAllDisplayModes.
@c(_CGSGetCurrentDisplayMode)
public func CGSGetCurrentDisplayMode(_ display: UInt32, _ index: UnsafeMutablePointer<Int32>?) -> Int32 {
    guard display == mainDisplay, let index else { return illegalArgument }
    index.pointee = 0
    return success
}

@c(_CGSGetNumberOfDisplayModes)
public func CGSGetNumberOfDisplayModes(_ display: UInt32, _ count: UnsafeMutablePointer<Int32>?) -> Int32 {
    guard display == mainDisplay, let count else { return illegalArgument }
    count.pointee = Int32(Displays.all.count)
    return success
}

/// The legacy 212-byte descriptor ends with a float backing scale, even
/// in 64-bit programs. The CGFloat variant has room for a double.
@c(_CGSGetDisplayModeDescriptionOfLength)
public func CGSGetDisplayModeDescriptionOfLength(_ display: UInt32, _ index: Int32,
                                                 _ buffer: UnsafeMutableRawPointer?, _ length: Int32) -> Int32 {
    guard display == mainDisplay, let buffer, length >= 212 else { return illegalArgument }
    let modes = Displays.all
    guard modes.indices.contains(Int(index)) else { return illegalArgument }
    let state = modes[Int(index)]
    memset(buffer, 0, 208)
    buffer.storeBytes(of: index, as: Int32.self)
    buffer.storeBytes(of: state.ioFlags, toByteOffset: 4, as: UInt32.self)
    buffer.storeBytes(of: UInt32(state.width), toByteOffset: 8, as: UInt32.self)
    buffer.storeBytes(of: UInt32(state.height), toByteOffset: 12, as: UInt32.self)
    buffer.storeBytes(of: UInt32(32), toByteOffset: 16, as: UInt32.self)
    buffer.storeBytes(of: UInt16(clamping: Int(state.refreshRate.rounded())), toByteOffset: 190, as: UInt16.self)
    let scale = Double(state.pixelWidth) / Double(max(state.width, 1))
    if length >= 216 {
        buffer.storeBytes(of: scale, toByteOffset: 208, as: Double.self)
    } else {
        buffer.storeBytes(of: Float(scale), toByteOffset: 208, as: Float.self)
    }
    return success
}

@c(_CGDisplayCopyDisplayMode) public func CGDisplayCopyDisplayMode(_ display: UInt32) -> Ref? { Displays.object(Displays.current) }

@c(_CGDisplayCopyAllDisplayModes)
public func CGDisplayCopyAllDisplayModes(_ display: UInt32, _ options: Ref?) -> Ref? {
    let modes = Displays.all.map { state -> NSObject in
        let object = Displays.object(state)
        defer { ObjCRuntime.release(object) }
        return NSObject(object)
    }
    return NSMutableArray.of(modes).objCOwnedReturnValue()
}

/// Modes can't be changed: the current one stays.
@c(_CGDisplaySetDisplayMode)
public func CGDisplaySetDisplayMode(_ display: UInt32, _ mode: Ref?, _ options: Ref?) -> Int32 { success }

private func mode(_ object: Ref?) -> DisplayModeState? { CGDisplayModeObject.states[object] }

@c(_CGDisplayModeGetWidth) public func CGDisplayModeGetWidth(_ object: Ref?) -> Int { mode(object)?.width ?? 0 }
@c(_CGDisplayModeGetHeight) public func CGDisplayModeGetHeight(_ object: Ref?) -> Int { mode(object)?.height ?? 0 }
@c(_CGDisplayModeGetPixelWidth) public func CGDisplayModeGetPixelWidth(_ object: Ref?) -> Int { mode(object)?.pixelWidth ?? 0 }
@c(_CGDisplayModeGetPixelHeight) public func CGDisplayModeGetPixelHeight(_ object: Ref?) -> Int { mode(object)?.pixelHeight ?? 0 }
@c(_CGDisplayModeGetRefreshRate) public func CGDisplayModeGetRefreshRate(_ object: Ref?) -> Double { mode(object)?.refreshRate ?? 0 }
@c(_CGDisplayModeGetIOFlags) public func CGDisplayModeGetIOFlags(_ object: Ref?) -> UInt32 { mode(object)?.ioFlags ?? 0 }
@c(_CGDisplayModeGetIODisplayModeID) public func CGDisplayModeGetIODisplayModeID(_ object: Ref?) -> Int32 { 0 }
@c(_CGDisplayModeIsUsableForDesktopGUI) public func CGDisplayModeIsUsableForDesktopGUI(_ object: Ref?) -> Bool { mode(object) != nil }
@c(_CGDisplayModeRetain) public func CGDisplayModeRetain(_ object: Ref?) -> Ref? { ObjCRuntime.retain(object) }
@c(_CGDisplayModeRelease) public func CGDisplayModeRelease(_ object: Ref?) { ObjCRuntime.release(object) }
@c(_CGDisplayModeGetTypeID) public func CGDisplayModeGetTypeID() -> UInt { 0x10a }

/// A mode's pixel encoding, IOKit's string for 32-bit pixels (IO32BitDirectPixels),
/// as every mode here is.
@c(_CGDisplayModeCopyPixelEncoding)
public func CGDisplayModeCopyPixelEncoding(_ object: Ref?) -> Ref? {
    guard mode(object) != nil else { return nil }
    return NSObject.string("--------RRRRRRRRGGGGGGGGBBBBBBBB").objCOwnedReturnValue()
}

// MARK: - Display modes as dictionaries

/// The display modes of Mac OS X before 10.6: dictionaries with their size,
/// depth and refresh rate, each mode at 32 bits a pixel. They are made once
/// and kept, as Quartz's were: the program doesn't own them.
enum DictionaryModes {
    nonisolated(unsafe) static let all: [NSObject] = Displays.all.enumerated().map { index, state in
        dictionary(state, number: index)
    }
    nonisolated(unsafe) static let array: NSObject = NSMutableArray.of(all)

    private static func dictionary(_ state: DisplayModeState, number: Int) -> NSObject {
        NSMutableDictionary.of([
            ("Width", .number(state.width)), ("Height", .number(state.height)),
            ("Mode", .number(number)), ("RefreshRate", .number(state.refreshRate)),
            ("BitsPerPixel", .number(32)), ("BitsPerSample", .number(8)), ("SamplesPerPixel", .number(3)),
            ("kCGDisplayBytesPerRow", .number(state.pixelWidth * 4)),
            ("IOFlags", .number(Int(state.ioFlags))), ("UsableForDesktopGUI", NSNumber.make(bool: true)),
            ("kCGDisplayModeIsSafeForHardware", NSNumber.make(bool: true)),
            ("kCGDisplayModeIsStretched", NSNumber.make(bool: false)),
            ("kCGDisplayModeIsInterlaced", NSNumber.make(bool: false)),
            ("kCGDisplayModeIsTelevisionOutput", NSNumber.make(bool: false)),
        ])
    }

    /// The mode a program switched to (CGDisplaySwitchToMode), which it
    /// sees as the display's until it releases the display; the screen
    /// itself keeps its own, and a full-screen port is made at this size.
    nonisolated(unsafe) static var switched: Int?

    /// The mode closest in size to the one asked for (the smallest that
    /// holds it, else the largest), and whether it is that size and depth.
    static func best(width: Int, height: Int, depth: Int, refreshRate: Double?) -> (Ref, Bool) {
        let states = Displays.all
        let exact = states.indices.filter { states[$0].width == width && states[$0].height == height }
        let holding = states.indices.filter { states[$0].width >= width && states[$0].height >= height }
            .sorted { states[$0].width * states[$0].height < states[$1].width * states[$1].height }
        let largest = states.indices.max { states[$0].width * states[$0].height < states[$1].width * states[$1].height } ?? 0
        let candidates = exact.isEmpty ? (holding.isEmpty ? [largest] : [holding[0]]) : exact
        let chosen = refreshRate.flatMap { rate in candidates.min { abs(states[$0].refreshRate - rate) < abs(states[$1].refreshRate - rate) } }
            ?? candidates[0]
        return (all[chosen].objcObject, !exact.isEmpty && depth == 32)
    }
}

@c(_CGDisplayAvailableModes) public func CGDisplayAvailableModes(_ display: UInt32) -> Ref? { DictionaryModes.array.objcObject }

/// The mode the display is in: the one switched to, else the desktop's,
/// which is always first.
@c(_CGDisplayCurrentMode) public func CGDisplayCurrentMode(_ display: UInt32) -> Ref? {
    DictionaryModes.all.isEmpty ? nil : DictionaryModes.all[DictionaryModes.switched ?? 0].objcObject
}

/// For Carbon's full-screen ports: the size of the mode switched to, or
/// zeros when there's none.
@c(_PerryCGDisplaySwitchedSize)
public func PerryCGDisplaySwitchedSize(_ width: UnsafeMutablePointer<Int32>?, _ height: UnsafeMutablePointer<Int32>?) {
    let state = DictionaryModes.switched.map { Displays.all[$0] }
    width?.pointee = Int32(state?.width ?? 0)
    height?.pointee = Int32(state?.height ?? 0)
}

@c(_CGDisplayBestModeForParameters)
public func CGDisplayBestModeForParameters(_ display: UInt32, _ depth: Int, _ width: Int, _ height: Int,
                                           _ exactMatch: UnsafeMutablePointer<UInt32>?) -> Ref? {
    let (mode, exact) = DictionaryModes.best(width: width, height: height, depth: depth, refreshRate: nil)
    exactMatch?.pointee = exact ? 1 : 0
    return mode
}

/// The property a mode must have (safe for the hardware, say) every mode
/// here has.
@DarwinC("_CGDisplayBestModeForParametersAndRefreshRateWithProperty")
public func CGDisplayBestModeForParametersAndRefreshRateWithProperty(_ display: UInt32, _ depth: Int, _ width: Int, _ height: Int,
                                                                     _ refreshRate: Double, _ property: Ref?,
                                                                     _ exactMatch: UnsafeMutablePointer<UInt32>?) -> Ref? {
    CGDisplayBestModeForParametersAndRefreshRate(display, depth, width, height, refreshRate, exactMatch)
}

@DarwinC("_CGDisplayBestModeForParametersAndRefreshRate")
public func CGDisplayBestModeForParametersAndRefreshRate(_ display: UInt32, _ depth: Int, _ width: Int, _ height: Int, _ refreshRate: Double,
                                                         _ exactMatch: UnsafeMutablePointer<UInt32>?) -> Ref? {
    let (mode, exact) = DictionaryModes.best(width: width, height: height, depth: depth, refreshRate: refreshRate)
    exactMatch?.pointee = exact ? 1 : 0
    return mode
}

/// Modes can't be changed: the screen keeps its own, as with
/// CGDisplaySetDisplayMode, but the program sees the one it chose.
@c(_CGDisplaySwitchToMode) public func CGDisplaySwitchToMode(_ display: UInt32, _ mode: Ref?) -> Int32 {
    if let mode, let index = DictionaryModes.all.firstIndex(where: { $0.objcObject == mode }) {
        DictionaryModes.switched = index == 0 ? nil : index
    }
    return success
}

@c(_CGDisplayBitsPerPixel) public func CGDisplayBitsPerPixel(_ display: UInt32) -> Int { 32 }
@c(_CGDisplayBitsPerSample) public func CGDisplayBitsPerSample(_ display: UInt32) -> Int { 8 }
@c(_CGDisplaySamplesPerPixel) public func CGDisplaySamplesPerPixel(_ display: UInt32) -> Int { 3 }
@c(_CGDisplayBytesPerRow) public func CGDisplayBytesPerRow(_ display: UInt32) -> Int { Displays.current.pixelWidth * 4 }

// MARK: - Gamma

@c(_CGDisplayGammaTableCapacity) public func CGDisplayGammaTableCapacity(_ display: UInt32) -> UInt32 { 256 }

@c(_CGGetDisplayTransferByTable)
public func CGGetDisplayTransferByTable(_ display: UInt32, _ capacity: UInt32, _ red: UnsafeMutablePointer<Float>?,
                                        _ green: UnsafeMutablePointer<Float>?, _ blue: UnsafeMutablePointer<Float>?,
                                        _ count: UnsafeMutablePointer<UInt32>?) -> Int32 {
    let entries = min(capacity, 256)
    for index in 0..<Int(entries) {
        let value = entries > 1 ? Float(index) / Float(entries - 1) : 1
        red?[index] = value
        green?[index] = value
        blue?[index] = value
    }
    count?.pointee = entries
    return success
}

@c(_CGSetDisplayTransferByTable)
public func CGSetDisplayTransferByTable(_ display: UInt32, _ size: UInt32, _ red: UnsafePointer<Float>?, _ green: UnsafePointer<Float>?,
                                        _ blue: UnsafePointer<Float>?) -> Int32 { success }

@DarwinC("_CGSetDisplayTransferByFormula")
public func CGSetDisplayTransferByFormula(_ display: UInt32, _ redMin: Float, _ redMax: Float, _ redGamma: Float, _ greenMin: Float,
                                          _ greenMax: Float, _ greenGamma: Float, _ blueMin: Float, _ blueMax: Float,
                                          _ blueGamma: Float) -> Int32 { success }

@c(_CGDisplayRestoreColorSyncSettings) public func CGDisplayRestoreColorSyncSettings() {}

// MARK: - Capture and the cursor

/// Whether the program has captured the displays, which it asks before
/// drawing to them full screen.
nonisolated(unsafe) private var displaysCaptured = false

@c(_CGDisplayCapture) public func CGDisplayCapture(_ display: UInt32) -> Int32 { displaysCaptured = true; return success }
// Releasing the displays puts back their modes.
@c(_CGDisplayRelease) public func CGDisplayRelease(_ display: UInt32) -> Int32 {
    displaysCaptured = false
    DictionaryModes.switched = nil
    return success
}
@c(_CGCaptureAllDisplays) public func CGCaptureAllDisplays() -> Int32 { displaysCaptured = true; return success }
@c(_CGReleaseAllDisplays) public func CGReleaseAllDisplays() -> Int32 {
    displaysCaptured = false
    DictionaryModes.switched = nil
    return success
}
@c(_CGDisplayIsCaptured) public func CGDisplayIsCaptured(_ display: UInt32) -> UInt32 { displaysCaptured ? 1 : 0 }

// Fades: the screen isn't faded, and a reservation is always had.
@DarwinC("_CGAcquireDisplayFadeReservation")
public func CGAcquireDisplayFadeReservation(_ seconds: Float, _ token: UnsafeMutablePointer<UInt32>?) -> Int32 {
    token?.pointee = 1
    return success
}
@c(_CGReleaseDisplayFadeReservation) public func CGReleaseDisplayFadeReservation(_ token: UInt32) -> Int32 { success }
@DarwinC("_CGDisplayFade")
public func CGDisplayFade(_ token: UInt32, _ seconds: Float, _ start: Float, _ end: Float, _ red: Float, _ green: Float, _ blue: Float,
                          _ synchronous: UInt32) -> Int32 { success }
@c(_CGDisplayHideCursor) public func CGDisplayHideCursor(_ display: UInt32) -> Int32 { success }
@c(_CGDisplayShowCursor) public func CGDisplayShowCursor(_ display: UInt32) -> Int32 { success }
@DarwinC("_CGDisplayMoveCursorToPoint")
public func CGDisplayMoveCursorToPoint(_ display: UInt32, _ point: CGPoint) -> Int32 {
    Displays.warp(to: point)
    return success
}

@DarwinC("_CGWarpMouseCursorPosition")
public func CGWarpMouseCursorPosition(_ point: CGPoint) -> Int32 {
    Displays.warp(to: point)
    return success
}

/// The cursor stays tied to the mouse; apps that untie it for relative
/// motion read SDL's relative deltas through AppKit's events anyway.
@c(_CGAssociateMouseAndMouseCursorPosition)
public func CGAssociateMouseAndMouseCursorPosition(_ connected: UInt32) -> Int32 { success }

/// Quartz supplies the device-independent flags and the side-specific
/// bits. Ordinary keys, including keypad keys, return a nonzero status.
@c(_CGSEventFlagForVirtualKeyCode)
public func CGSEventFlagForVirtualKeyCode(_ code: UInt16, _ keyboard: UInt32, _ flags: UnsafeMutablePointer<UInt32>?) -> Int32 {
    guard let flags else { return illegalArgument }
    switch code {
    case 54, 55: flags.pointee = (1 << 20) | (code == 54 ? 0x10 : 0x08) // Command
    case 56, 60: flags.pointee = (1 << 17) | (code == 56 ? 0x02 : 0x04) // Shift
    case 57: flags.pointee = 1 << 16 // Caps Lock
    case 58, 61: flags.pointee = (1 << 19) | (code == 58 ? 0x20 : 0x40) // Option
    case 59, 62: flags.pointee = (1 << 18) | (code == 59 ? 0x01 : 0x2000) // Control
    case 63: flags.pointee = 1 << 23 // Function
    case 65, 67, 69, 75, 76, 78, 81...89, 91, 92, 123...126:
        flags.pointee = 1 << 21
        return 1
    case 114:
        flags.pointee = 1 << 22 // Help
        return 1
    default:
        flags.pointee = 0
        return 1
    }
    return success
}

// ProKit sets NSCursor (which installs the SDL cursor) before asking
// Window Services for a reusable name and ID on this connection.
private enum CursorRegistry {
    struct Key: Hashable {
        let connection: UInt32
        let name: String
    }
    static let lock = Lock()
    nonisolated(unsafe) static var identifiers: [Key: UInt32] = [:]
    nonisolated(unsafe) static var next: UInt32 = 1
}

@c(_CGSSetRegisteredCursor)
public func CGSSetRegisteredCursor(_ connection: UInt32, _ name: UnsafePointer<CChar>?, _ identifier: UnsafeMutablePointer<UInt32>?) -> Int32 {
    guard let name else { return illegalArgument }
    let key = CursorRegistry.Key(connection: connection, name: String(cString: name))
    guard let number = CursorRegistry.lock.withLock({ CursorRegistry.identifiers[key] }) else { return illegalArgument }
    identifier?.pointee = number
    return success
}

@c(_CGSRegisterCursorWithImage)
public func CGSRegisterCursorWithImage(_ connection: UInt32, _ name: UnsafePointer<CChar>?, _ flags: UInt32,
                                       _ frames: UInt32, _ image: Ref?, _ hotSpot: CGPoint, _ width: Float,
                                       _ height: Float, _ set: Bool, _ identifier: UnsafeMutablePointer<UInt32>?) -> Int32 {
    guard let name, image != nil, frames > 0 else { return illegalArgument }
    let key = CursorRegistry.Key(connection: connection, name: String(cString: name))
    CursorRegistry.lock.withLock {
        if CursorRegistry.identifiers[key] == nil {
            CursorRegistry.identifiers[key] = CursorRegistry.next
            CursorRegistry.next &+= 1
        }
        identifier?.pointee = CursorRegistry.identifiers[key]!
    }
    return success
}

@c(_CGSIsCursorRegistered)
public func CGSIsCursorRegistered(_ connection: UInt32, _ name: UnsafePointer<CChar>?, _ registered: UnsafeMutablePointer<Bool>?) -> Int32 {
    guard let name, let registered else { return illegalArgument }
    let key = CursorRegistry.Key(connection: connection, name: String(cString: name))
    registered.pointee = CursorRegistry.lock.withLock { CursorRegistry.identifiers[key] != nil }
    return success
}

@c(_CGSRemoveRegisteredCursor)
public func CGSRemoveRegisteredCursor(_ connection: UInt32, _ name: UnsafePointer<CChar>?, _ flags: UInt32) -> Int32 {
    guard let name else { return illegalArgument }
    let key = CursorRegistry.Key(connection: connection, name: String(cString: name))
    CursorRegistry.lock.withLock { CursorRegistry.identifiers[key] = nil }
    return success
}

@c(_CGCursorIsVisible) public func CGCursorIsVisible() -> UInt32 { 1 }

// MARK: - Events

/// A CGEvent: its type, where it happened, its flags and the integer fields
/// set on it. Events aren't posted.
final class EventState {
    var type: UInt32 = 0
    var location = CGPoint(x: 0, y: 0)
    var flags: UInt64 = 0
    var fields: [UInt32: Int64] = [:]
    /// A keyboard event's characters, as CGEventKeyboardSetUnicodeString
    /// set them: none until then, no keyboard layout being read here.
    var unicodeString: [UInt16] = []
    /// When it happened: nanoseconds since the system started, as
    /// CGEventGetTimestamp counts them. An event made here is of now.
    var timestamp: UInt64 = {
        var time = timespec()
        clock_gettime(CLOCK_MONOTONIC, &time)
        return UInt64(time.tv_sec) * 1_000_000_000 + UInt64(time.tv_nsec)
    }()

    /// The event flattened, as CGEventCreateData gives it: "PCGE", a
    /// version, the type, the flags, the location's coordinates as doubles,
    /// then each field and value; little-endian. Perry's own layout, read
    /// back by CGEventCreateFromData.
    var data: [UInt8] {
        var bytes = Array("PCGE".utf8)
        func append<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { bytes += $0 } }
        append(UInt32(1))
        append(type)
        append(flags)
        append(Double(location.x).bitPattern)
        append(Double(location.y).bitPattern)
        append(UInt32(fields.count))
        for (field, value) in fields.sorted(by: { $0.key < $1.key }) {
            append(field)
            append(value)
        }
        return bytes
    }

    convenience init?(data bytes: [UInt8]) {
        guard bytes.count >= 40, Array(bytes[0..<4]) == Array("PCGE".utf8) else { return nil }
        var offset = 4
        func read<T: FixedWidthInteger>(_: T.Type) -> T? {
            let size = MemoryLayout<T>.size
            guard offset + size <= bytes.count else { return nil }
            var value: T = 0
            withUnsafeMutableBytes(of: &value) { for index in 0..<size { $0[index] = bytes[offset + index] } }
            offset += size
            return T(littleEndian: value)
        }
        guard read(UInt32.self) == 1, let type = read(UInt32.self), let flags = read(UInt64.self),
              let x = read(UInt64.self), let y = read(UInt64.self), let count = read(UInt32.self) else { return nil }
        self.init()
        self.type = type
        self.flags = flags
        location = CGPoint(x: CGFloat(Double(bitPattern: x)), y: CGFloat(Double(bitPattern: y)))
        for _ in 0..<count {
            guard let field = read(UInt32.self), let value = read(Int64.self) else { return nil }
            fields[field] = value
        }
    }
}

@ObjCClass("CGEvent")
public final class CGEventObject: NSObject {
    static let states = StateTable<EventState>()

    @ObjCMethod("dealloc")
    func dealloc() {
        CGEventObject.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: CGEventObject.objCClass.pointer)
    }
}

@ObjCClass("CGEventSource")
public final class CGEventSourceObject: NSObject {}

private func event(at location: CGPoint, type: UInt32 = 0, fields: [UInt32: Int64] = [:]) -> Ref {
    let state = EventState()
    state.location = location
    state.type = type
    state.fields = fields
    return makeObject(CGEventObject.objCClass, CGEventObject.states, state)
}

/// CGEventField numbers the creating functions set.
private enum EventField {
    static let mouseButtonNumber: UInt32 = 3, keyboardKeycode: UInt32 = 9, scrollWheelDeltaAxis1: UInt32 = 11
}

@c(_CGEventSourceCreate)
public func CGEventSourceCreate(_ state: Int32) -> Ref? {
    let source = NSObject(CGEventSourceObject.objCClass.pointer).newInstance()
    return withExtendedLifetime(source) { ObjCRuntime.retain(source.objcObject) }
}
@c(_CGEventSourceKeyState) public func CGEventSourceKeyState(_ state: Int32, _ key: UInt16) -> Bool { false }
@c(_CGEventSourceButtonState) public func CGEventSourceButtonState(_ state: Int32, _ button: UInt32) -> Bool { false }
@c(_CGEventSourceFlagsState) public func CGEventSourceFlagsState(_ state: Int32) -> UInt64 { 0 }
@DarwinC("_CGEventSourceSetLocalEventsSuppressionInterval")
public func CGEventSourceSetLocalEventsSuppressionInterval(_ source: Ref?, _ seconds: Double) {}

/// CFTimeInterval CGEventSourceSecondsSinceLastEventType(stateID, type):
/// since the last event of the type, or of any input (kCGAnyInputEventType,
/// ~0), that AppKit's application handled, as InputEvents saw it.
@DarwinC("_CGEventSourceSecondsSinceLastEventType")
public func CGEventSourceSecondsSinceLastEventType(_ state: Int32, _ type: UInt32) -> Double { InputEvents.secondsSince(type) }

/// A null event, where the mouse is now.
@c(_CGEventCreate) public func CGEventCreate(_ source: Ref?) -> Ref? { event(at: Displays.mouse) }

@DarwinC("_CGEventCreateMouseEvent")
public func CGEventCreateMouseEvent(_ source: Ref?, _ type: UInt32, _ location: CGPoint, _ button: UInt32) -> Ref? {
    event(at: location, type: type, fields: [EventField.mouseButtonNumber: Int64(button)])
}

/// kCGEventKeyDown 10, kCGEventKeyUp 11.
@c(_CGEventCreateKeyboardEvent)
public func CGEventCreateKeyboardEvent(_ source: Ref?, _ key: UInt16, _ down: Bool) -> Ref? {
    event(at: Displays.mouse, type: down ? 10 : 11, fields: [EventField.keyboardKeycode: Int64(key)])
}

/// Variadic in C: the wheel counts after the first are in registers, unread.
/// kCGEventScrollWheel 22.
@c(_CGEventCreateScrollWheelEvent)
public func CGEventCreateScrollWheelEvent(_ source: Ref?, _ units: UInt32, _ count: UInt32, _ first: Int32) -> Ref? {
    event(at: Displays.mouse, type: 22, fields: count > 0 ? [EventField.scrollWheelDeltaAxis1: Int64(first)] : [:])
}

/// The event flattened into a CFData (+1).
@c(_CGEventCreateData)
public func CGEventCreateData(_ allocator: Ref?, _ object: Ref?) -> Ref? {
    guard let state = CGEventObject.states[object] else { return nil }
    return NSData.of(state.data).objCOwnedReturnValue()
}

/// An event from CGEventCreateData's data.
@c(_CGEventCreateFromData)
public func CGEventCreateFromData(_ allocator: Ref?, _ data: Ref?) -> Ref? {
    guard let data, let state = EventState(data: NSData(objCArgument: data).array) else { return nil }
    return makeObject(CGEventObject.objCClass, CGEventObject.states, state)
}

/// void CGEventKeyboardGetUnicodeString(event, maxStringLength,
/// actualStringLength, unicodeString): as many of the event's characters as
/// fit, and how many it has.
@DarwinC("_CGEventKeyboardGetUnicodeString")
public func CGEventKeyboardGetUnicodeString(_ object: Ref?, _ capacity: UInt, _ length: UnsafeMutablePointer<UInt>?, _ string: UnsafeMutablePointer<UInt16>?) {
    let characters = CGEventObject.states[object]?.unicodeString ?? []
    length?.pointee = UInt(characters.count)
    guard let string else { return }
    for (index, character) in characters.prefix(Int(clamping: capacity)).enumerated() { string[index] = character }
}

@DarwinC("_CGEventKeyboardSetUnicodeString")
public func CGEventKeyboardSetUnicodeString(_ object: Ref?, _ length: UInt, _ string: UnsafePointer<UInt16>?) {
    guard let string else { return }
    CGEventObject.states[object]?.unicodeString = Array(UnsafeBufferPointer(start: string, count: Int(length)))
}

@c(_CGEventGetType) public func CGEventGetType(_ object: Ref?) -> UInt32 { CGEventObject.states[object]?.type ?? 0 }

/// The mouse's movement since the last call, in whole points.
@c(_CGGetLastMouseDelta)
public func CGGetLastMouseDelta(_ deltaX: UnsafeMutablePointer<Int32>?, _ deltaY: UnsafeMutablePointer<Int32>?) {
    let delta = Displays.mouseDelta()
    deltaX?.pointee = delta.x
    deltaY?.pointee = delta.y
}

@c(_CGEventGetLocation) public func CGEventGetLocation(_ object: Ref?) -> CGPoint { CGEventObject.states[object]?.location ?? Displays.mouse }
@DarwinC("_CGEventSetLocation") public func CGEventSetLocation(_ object: Ref?, _ location: CGPoint) { CGEventObject.states[object]?.location = location }
@c(_CGEventGetFlags) public func CGEventGetFlags(_ object: Ref?) -> UInt64 { CGEventObject.states[object]?.flags ?? 0 }
@DarwinC("_CGEventSetFlags") public func CGEventSetFlags(_ object: Ref?, _ flags: UInt64) { CGEventObject.states[object]?.flags = flags }
@DarwinC("_CGEventSetIntegerValueField")
public func CGEventSetIntegerValueField(_ object: Ref?, _ field: UInt32, _ value: Int64) { CGEventObject.states[object]?.fields[field] = value }
@c(_CGEventGetIntegerValueField)
public func CGEventGetIntegerValueField(_ object: Ref?, _ field: UInt32) -> Int64 { CGEventObject.states[object]?.fields[field] ?? 0 }
@c(_CGEventGetTimestamp) public func CGEventGetTimestamp(_ object: Ref?) -> UInt64 { CGEventObject.states[object]?.timestamp ?? 0 }
@c(_CGEventSetTimestamp) public func CGEventSetTimestamp(_ object: Ref?, _ timestamp: UInt64) { CGEventObject.states[object]?.timestamp = timestamp }
@c(_CGEventSetType) public func CGEventSetType(_ object: Ref?, _ type: UInt32) { CGEventObject.states[object]?.type = type }
@c(_CGEventPost) public func CGEventPost(_ tap: UInt32, _ object: Ref?) {}

// MARK: - The session

/// The login session: on the console, as a game in front of its user is,
/// logged in, of the user running the program.
@c(_CGSessionCopyCurrentDictionary)
public func CGSessionCopyCurrentDictionary() -> Ref? {
    var entries: [(String, NSObject)] = [("kCGSSessionOnConsoleKey", NSNumber.make(bool: true)),
                                         ("kCGSessionLoginDoneKey", NSNumber.make(bool: true)),
                                         ("kCGSSessionUserIDKey", NSObject.number(Int(getuid())))]
    if let user = getpwuid(getuid()), let name = user.pointee.pw_name {
        entries.append(("kCGSSessionUserNameKey", NSObject.string(String(cString: name))))
    }
    return NSMutableDictionary.of(entries).objCOwnedReturnValue()
}

/// The private name of the same.
@c(_CGSCopyCurrentSessionDictionary)
public func CGSCopyCurrentSessionDictionary() -> Ref? { CGSessionCopyCurrentDictionary() }

#endif
