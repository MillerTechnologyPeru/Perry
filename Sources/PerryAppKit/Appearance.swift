#if canImport(CacaoDBus) && !os(Android)
import CacaoDBus
#endif
import AppKitPrivate
import Glibc
import PerryDesktopAppearance
import PerryObjCInterop
import SDL3Swift

@c(_CopyThemeIdentifier)
public func CopyThemeIdentifier(_ identifier: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let identifier else { return -50 }
    let theme = Appearances.desktop.controlTint == 6
        ? "com.apple.theme.appearance.aqua.graphite"
        : "com.apple.theme.appearance.aqua.blue"
    identifier.pointee = theme.objCOwnedReturnValue()
    return identifier.pointee == nil ? -108 : 0
}

// NSAppearance: Aqua or Dark Aqua, as the desktop prefers, followed live.
// The system's is the freedesktop settings portal's org.freedesktop.appearance
// keys, read over D-Bus with Cacao's portal client: color-scheme, the
// accent-color NSColor's controlAccentColor takes, and contrast, which
// Increase Contrast's high-contrast appearances follow. Without a portal it
// is GNOME's org.gnome.desktop.interface color-scheme setting, else light.
// PERRY_APPKIT_APPEARANCE=dark or light fixes light or dark whatever the
// desktop says.
//
// When the desktop's appearance changes, the app hears it as on macOS: KVO
// of NSApp's and the windows' effectiveAppearance, views'
// -viewDidChangeEffectiveAppearance, NSSystemColorsDidChangeNotification,
// and the distributed AppleInterfaceThemeChangedNotification, and every
// window draws again. NSGlobalDomain's AppleInterfaceStyle is "Dark" while
// it is dark.
//
// As on macOS, a program built with an SDK before 10.14's, which predates
// Dark Aqua and draws for light only, or whose Info.plist sets
// NSRequiresAquaSystemAppearance, is always in Aqua.

enum Appearances {
    static let aqua = DesktopAppearance.aqua
    static let darkAqua = DesktopAppearance.darkAqua

    /// How long the first look at the appearance waits for the portal's
    /// answer, which follow() asked for as AppKit started. One later than
    /// that is taken as a change.
    static let firstReadWait = 1.5

    /// The portal's appearance and its changes.
    #if canImport(CacaoDBus) && !os(Android)
    nonisolated(unsafe) private static var monitor: DesktopAppearanceMonitor?
    #endif
    /// The desktop's appearance, once something asked for it.
    nonisolated(unsafe) private static var resolved: DesktopAppearance?
    /// Counts the desktop's changes, so colors resolved before one resolve
    /// again.
    nonisolated(unsafe) private(set) static var generation = 0

    /// Starts reading the portal as AppKit starts, so its answer is there
    /// by the time anything is drawn, and hearing its changes.
    static func follow() {
        #if canImport(CacaoDBus) && !os(Android)
        guard monitor == nil else { return }
        monitor = DesktopAppearanceMonitor.start { portal in
            Dispatch.onMain { Appearances.portalChanged(portal) }
        }
        #endif
    }

    /// The desktop's appearance: read when first asked for, then kept as
    /// the portal changes it.
    static var desktop: DesktopAppearance {
        if let resolved { return resolved }
        #if canImport(CacaoDBus) && !os(Android)
        let portal = monitor?.current(waitingAtMost: firstReadWait)
        let desktop = resolve(portal)
        let portalNote = portal == nil ? ", no portal" : ""
        #else
        // SDL knows the theme once its video has started (Android's uiMode); before, it is light, and not kept.
        guard SDLSession.started == true else { return resolve() }
        let desktop = resolve()
        let portalNote = ", from SDL"
        #endif
        resolved = desktop
        publishInterfaceStyle(desktop)
        Trace.log("appearance: \(desktop.appearanceName), accent \(desktop.accent.map { "\($0.red) \($0.green) \($0.blue)" } ?? "none")" + portalNote)
        return desktop
    }

    /// Whether the desktop prefers dark.
    static var systemIsDark: Bool { desktop.dark }

    #if canImport(CacaoDBus) && !os(Android)
    private static func resolve(_ portal: PortalAppearance?) -> DesktopAppearance {
        DesktopAppearance(portal: portal, override: getenv("PERRY_APPKIT_APPEARANCE").map { String(cString: $0) },
                          requiresAqua: requiresAqua,
                          gnomeColorScheme: { run((userHome.map { "HOME='\($0)' " } ?? "") + "gsettings get org.gnome.desktop.interface color-scheme") })
    }
    #else
    // Android has no portal or gsettings: the override, else SDL's system theme (the activity's night mode), else light.
    private static func resolve() -> DesktopAppearance {
        DesktopAppearance(override: getenv("PERRY_APPKIT_APPEARANCE").map { String(cString: $0) }, requiresAqua: requiresAqua,
                          gnomeColorScheme: { SDL.systemTheme == .dark ? "prefer-dark" : nil })
    }

    /// SDL said the system switched between light and dark: on the main thread.
    static func systemThemeChanged() {
        guard let old = resolved else { return }
        let new = resolve()
        guard new != old else { return }
        changed(from: old, to: new)
    }
    #endif

    /// The user's home, from the password database: HOME is the app's
    /// container here, where dconf finds none of the user's settings.
    nonisolated(unsafe) private static let userHome: String? = {
        guard let entry = getpwuid(getuid()), let directory = entry.pointee.pw_dir else { return nil }
        let home = String(cString: directory)
        return home.isEmpty || home.contains("'") ? nil : home
    }()

    /// Whether the program is held to Aqua: built with an SDK before macOS
    /// 10.14 (or before SDKs were recorded, 0), or asking for it in its
    /// Info.plist.
    nonisolated(unsafe) static let requiresAqua: Bool = {
        if let value = NSBundle.main().infoObject(forKey: "NSRequiresAquaSystemAppearance") {
            let asked = Send.bool(value.objcObject, "boolValue")
            if asked { return true }
        }
        guard let system = dlopen("libPerrySystem.so", RTLD_NOW | RTLD_NOLOAD),
              let symbol = dlsym(system, "_dyld_get_program_sdk_version") else { return false }
        let sdk = unsafeBitCast(symbol, to: (@convention(c) () -> UInt32).self)()
        return sdk < 0x000A_0E00   // 10.14
    }()

    /// A command's output, or "" when it can't run.
    private static func run(_ command: String) -> String {
        guard let pipe = popen(command + " 2>/dev/null", "r") else { return "" }
        defer { pclose(pipe) }
        var output = ""
        var buffer = [CChar](repeating: 0, count: 256)
        while fgets(&buffer, Int32(buffer.count), pipe) != nil { output += String(cString: buffer) }
        return output
    }

    /// The appearance drawing happens in: the current one, else the system's.
    static var currentIsDark: Bool {
        if let current = NSAppearance.current { return current.name == darkAqua || current.name.contains("Dark") }
        return systemIsDark
    }

    // MARK: Changes

    #if canImport(CacaoDBus) && !os(Android)
    /// The portal said something new: on the main thread.
    private static func portalChanged(_ portal: PortalAppearance) {
        // Not asked for yet: the first look takes the portal's latest.
        guard let old = resolved else { return }
        let new = resolve(portal)
        guard new != old else { return }
        changed(from: old, to: new)
    }
    #endif

    /// Shows the desktop's new appearance and tells the app, as macOS does.
    static func changed(from old: DesktopAppearance, to new: DesktopAppearance) {
        let changes = new.changes(from: old)
        Trace.log("appearance changed to \(new.appearanceName), accent \(new.accent.map { "\($0.red) \($0.green) \($0.blue)" } ?? "none")")
        // The application's and the windows' effective appearance, where
        // they take the system's.
        let appTakesSystem = App.shared?.appearance == nil
        var observed: [NSObject] = appTakesSystem ? Windows.all.filter { $0.appearance == nil } : []
        if appTakesSystem, let app = App.shared { observed.insert(app, at: 0) }
        let key = "effectiveAppearance"
        for object in observed { Send.void(object.objcObject, "willChangeValueForKey:", key.objCArgument()) }
        resolved = new
        generation += 1
        if changes.contains(.colorScheme) { publishInterfaceStyle(new) }
        for object in observed { Send.void(object.objcObject, "didChangeValueForKey:", key.objCArgument()) }
        for window in Windows.all { window.systemAppearanceChanged() }
        Windows.layersChanged()

        post(Constants.NSSystemColorsDidChangeNotification, object: nil)
        if new.controlTint != old.controlTint { post("NSControlTintDidChangeNotification", object: nil) }
        if changes.contains(.colorScheme) { postDistributed("AppleInterfaceThemeChangedNotification") }
        if changes.contains(.accent) { postDistributed("AppleColorPreferencesChangedNotification") }
        if changes.contains(.contrast), let workspace = NSWorkspace.shared, let center = workspace.notificationCenter {
            Send.void(center.objcObject, "postNotificationName:object:",
                      "NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification".objCArgument(), workspace.objcObject)
        }
    }

    /// NSGlobalDomain's AppleInterfaceStyle, which apps read to tell dark
    /// from light: "Dark" while windows are dark, absent when they are
    /// light, as macOS keeps it. An app held to Aqua never sees "Dark", as
    /// it draws light whatever the desktop is. Set through Foundation's
    /// perry_foundation_set_global_default, where Foundation has it.
    private static func publishInterfaceStyle(_ desktop: DesktopAppearance) {
        typealias SetDefault = @convention(c) (UnsafePointer<CChar>?, UnsafePointer<CChar>?) -> Void
        let foundation = "/System/Library/Frameworks/Foundation.framework/Versions/C/Foundation"
        guard let symbol = Symbols.symbol(foundation, "perry_foundation_set_global_default") else { return }
        unsafeBitCast(symbol, to: SetDefault.self)("AppleInterfaceStyle", desktop.dark ? "Dark" : nil)
    }

    /// Posts to CoreFoundation's distributed center, whose observers are
    /// this process's: there are no other Mac apps to hear it.
    private static func postDistributed(_ name: String) {
        typealias Center = @convention(c) () -> UnsafeMutableRawPointer?
        typealias Post = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?,
                                         UnsafeMutableRawPointer?, UInt8) -> Void
        let coreFoundation = "/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation"
        guard let center = Symbols.symbol(coreFoundation, "_CFNotificationCenterGetDistributedCenter"),
              let post = Symbols.symbol(coreFoundation, "_CFNotificationCenterPostNotification") else { return }
        unsafeBitCast(post, to: Post.self)(unsafeBitCast(center, to: Center.self)(), name.objCArgument(), nil, nil, 1)
    }
}

/// Each drawing thread has an independent current appearance.
private final class DrawingAppearanceState {
    var appearance: NSAppearance?

    private static let key: pthread_key_t = {
        var key: pthread_key_t = 0
        precondition(pthread_key_create(&key) { pointer in
            if let pointer { Unmanaged<DrawingAppearanceState>.fromOpaque(pointer).release() }
        } == 0)
        return key
    }()

    static var current: DrawingAppearanceState {
        if let pointer = pthread_getspecific(key) {
            return Unmanaged<DrawingAppearanceState>.fromOpaque(pointer).takeUnretainedValue()
        }
        let state = DrawingAppearanceState()
        precondition(pthread_setspecific(key, Unmanaged.passRetained(state).toOpaque()) == 0)
        return state
    }
}

@ObjCClass("NSAppearance")
open class NSAppearance: NSObject {
    static var current: NSAppearance? {
        get { DrawingAppearanceState.current.appearance }
        set { DrawingAppearanceState.current.appearance = newValue }
    }
    nonisolated(unsafe) static var named: [String: NSAppearance] = [:]
    var name = Appearances.aqua

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("initWithAppearanceNamed:bundle:")
    public init?(appearanceNamed name: String?, bundle: NSObject?) {
        super.init()
        guard let name, bundle == nil, !NSBundle.main().bundlePath().hasSuffix(".app") else { return nil }
        self.name = name
    }

    @ObjCClassMethod("supportsSecureCoding") static func supportsSecureCoding() -> Bool { true }

    @ObjCMethod("initWithCoder:")
    public required init?(coder: NSObject?) {
        super.init()
        guard let coder, let name = Coder(coder: coder).string("NSAppearanceName") else { return nil }
        self.name = name
    }

    @ObjCMethod("encodeWithCoder:")
    func encode(with coder: NSObject?) {
        guard let coder else { return }
        Encoder(coder: coder).string(name, "NSAppearanceName")
    }

    static func appearance(named name: String) -> NSAppearance {
        if let appearance = named[name] { return appearance }
        let appearance = NSAppearance()
        appearance.name = name
        named[name] = appearance
        return appearance
    }

    /// The desktop's appearance.
    static var system: NSAppearance { appearance(named: Appearances.desktop.appearanceName) }

    @ObjCClassMethod("appearanceNamed:")
    static func appearanceNamed(_ name: String?) -> NSAppearance? {
        guard let name else { return nil }
        let descriptor = Appearances.desktop.increasedContrast && name.hasPrefix("NSAppearanceNameAccessibility")
            ? AppearanceDescriptor(name: name) : AppearanceDescriptor(requestedName: name)
        if descriptor.isStandard { return appearance(named: descriptor.name) }
        return NSAppearance(appearanceNamed: name, bundle: nil)
    }

    @ObjCClassMethod("currentAppearance") static func currentAppearance() -> NSAppearance { current ?? system }
    @ObjCClassMethod("setCurrentAppearance:") static func setCurrentAppearance(_ appearance: NSAppearance?) { current = appearance }
    @ObjCClassMethod("currentDrawingAppearance") static func currentDrawingAppearance() -> NSAppearance { current ?? system }

    @ObjCMethod("name") func appearanceName() -> String { name }
    @ObjCMethod("allowsVibrancy") func allowsVibrancy() -> Bool { AppearanceDescriptor(name: name).allowsVibrancy }

    /// The name among `names` that suits this appearance best: its own, or
    /// the dark or light one it is a variant of.
    @ObjCMethod("bestMatchFromAppearancesWithNames:")
    func bestMatch(fromAppearancesWithNames names: NSObject?) -> String? {
        let candidates = names?.as(NSArray.self)?.elements.compactMap { $0.stringValue } ?? []
        if Trace.enabled { Trace.log("appearance \(name): best of \(candidates)") }
        return AppearanceDescriptor(name: name).bestMatch(in: candidates)
    }

    /// Runs the block with this appearance current, as drawing for a view
    /// does.
    @ObjCMethod("performAsCurrentDrawingAppearance:")
    func performAsCurrentDrawingAppearance(_ block: ObjCBlock?) {
        let saved = NSAppearance.current
        NSAppearance.current = self
        defer { NSAppearance.current = saved }
        if let block { Blocks.call(block) }
    }
}

/// AppKit's accent index. With no desktop override, controls use their
/// individual system colors. Map custom desktop accents to the closest swatch.
@c(_NSColorGetUserAccentColor)
public func NSColorGetUserAccentColor() -> Int {
    guard let accent = Appearances.desktop.accent else { return -2 }
    let swatches: [(Double, Double, Double)] = [
        (0.55, 0.55, 0.57), (1, 0.23, 0.19), (1, 0.58, 0), (1, 0.8, 0),
        (0.2, 0.78, 0.35), (0, 0.48, 1), (0.69, 0.32, 0.87), (1, 0.18, 0.33)
    ]
    func distance(_ index: Int) -> Double {
        let (r, g, b) = swatches[index]
        let dr = Double(accent.red) - r
        let dg = Double(accent.green) - g
        let db = Double(accent.blue) - b
        return dr * dr + dg * dg + db * db
    }
    return (swatches.indices.min { distance($0) < distance($1) } ?? 5) - 1
}
