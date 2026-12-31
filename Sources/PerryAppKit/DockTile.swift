#if canImport(DBus) && !os(Android)
import CacaoDBusMenu
import PerryDesktopDock
import PerryDesktopMenus
#endif
import CPerryGeometry
import Glibc
import PerryObjCInterop

// The app's tile in the desktop's dock: NSDockTile's badge as the count on
// the app's icon, NSApplication's requests for attention as its urgent
// flag, and the menu its delegate gives -applicationDockMenu: as the icon's
// menu, sent as com.canonical.Unity.LauncherEntry updates for the app's
// desktop entry, named by its app_id (its bundle identifier), which Cacao's
// dock and KDE's read. A badge that isn't a count, such as "New", is shown
// by Cacao's dock alone, and so is the tile's content view, which -display
// draws as a picture for the dock to show in place of the app's icon.
//
// The delegate is asked for the menu once the app has launched, and again
// each time the dock is about to open it, as on a Mac; choosing an item
// sends its action as choosing it in the app does. A delegate may make the
// menu anew each time it is asked, so an item is known to the dock by its
// place in the menu, not by its object: an item chosen from the menu the
// dock read before it asked is the one at that place in the newer menu.
//
// The app's entry is sent once it has launched, and lasts as long as the
// app: Cacao's dock keeps the icon of an app whose windows are all closed
// by it, as a Mac's does, and a click on that icon asks the app to come
// forward, which is -applicationShouldHandleReopen:hasVisibleWindows: for
// its delegate. So on Cacao's desktop closing the last window doesn't end
// the app; on others, where nothing would show it, it does. An app that
// goes on running is one app: launched again, it asks the one running to
// come forward, as that click does, or to open the files it was given,
// and ends.
//
// PERRY_APPKIT_DOCK_TILE=0 sends nothing. PERRY_APPKIT_KEEP_RUNNING=1 or 0
// keeps the app running with no window, or doesn't, whatever the desktop.

enum DockTile {
    /// The Dock Menu outlet connected by the shared application’s main nib.
    nonisolated(unsafe) static var applicationMenu: NSObject?

    static var enabled: Bool { getenv("PERRY_APPKIT_DOCK_TILE").map { String(cString: $0) != "0" } ?? true }

    /// Whether the app goes on running with every window closed: where
    /// the desktop's dock goes on showing it, which Cacao's does.
    static let keepsRunning: Bool = {
        if let asked = getenv("PERRY_APPKIT_KEEP_RUNNING").map({ String(cString: $0) }) { return asked != "0" }
        guard enabled, let desktop = getenv("XDG_CURRENT_DESKTOP").map({ String(cString: $0) }) else { return false }
        return desktop.split(separator: ":").contains { $0.lowercased() == "cacao" }
    }()

    /// True where the app is already running and has been asked to come
    /// forward, or to open the files this launch was given, so this launch
    /// should end: asked once, before the app's windows load.
    static let handsOver: Bool = {
        #if canImport(DBus) && !os(Android)
        guard keepsRunning, enabled, let appID = SDLSession.appID else { return false }
        return DesktopLauncherEntry.handOverAndWait(appID: appID, opening: NSDocumentController.launchPaths)
        #else
        return false
        #endif
    }()

    /// The desktop, or a second launch of the app, gave the app files to
    /// open: they are opened, and the app comes forward.
    static func open(_ paths: [String]) {
        guard let app = App.shared else { return }
        NSDocumentController.open(paths: paths, delegate: app.delegateObject)
        Send.void(app.objcObject, "activateIgnoringOtherApps:", bool: true)
    }

    /// The app's tile.
    nonisolated(unsafe) static let tile = NSDockTile()

#if canImport(DBus) && !os(Android)
    nonisolated(unsafe) private static var entry: DesktopLauncherEntry?
    nonisolated(unsafe) private static var state = DesktopLauncherEntry.State()
#endif
    /// The request for attention open, if any.
    nonisolated(unsafe) private static var attentionRequest = 0

    /// The count a badge label shows: a whole number, or none.
    static func count(forBadge label: String?) -> Int64? {
        guard let label else { return nil }
        return Int64(String(label.filter { !$0.isWhitespace }))
    }

    static func setBadge(_ label: String?) {
        #if canImport(DBus) && !os(Android)
        state.count = count(forBadge: label)
        state.label = state.count == nil ? label : nil
        send()
        #endif
    }

    /// The picture shown in place of the app's icon, a PNG, or nil for the
    /// icon itself. A picture the dock already has isn't sent again.
    static func setIcon(_ png: [UInt8]?) {
        #if canImport(DBus) && !os(Android)
        guard state.icon != png else { return }
        state.icon = png
        send()
        #endif
    }

    /// NSApplication's requestUserAttention: its request's number.
    static func requestAttention() -> Int {
        attentionRequest += 1
        #if canImport(DBus) && !os(Android)
        state.urgent = true
        send()
        #endif
        return attentionRequest
    }

    static func cancelAttention(_ request: Int) {
        guard request == attentionRequest || request == 0 else { return }
        #if canImport(DBus) && !os(Android)
        state.urgent = false
        send()
        #endif
    }

    private static func send() {
        #if canImport(DBus) && !os(Android)
        started?.update(state)
        #endif
    }

    /// Tells the dock the app is running, once it has launched, whether or
    /// not it has anything to show on its icon.
    static func announce() {
        send()
        loadPlugIn()
    }

    // Cacao accepts tile pixels from the application. Keep its plug-in
    // alive on the AppKit run loop for as long as the app owns this tile.
    nonisolated(unsafe) private static var plugIn: NSObject?
    nonisolated(unsafe) private static var checkedPlugIn = false
    static func loadPlugIn() {
        guard enabled, !checkedPlugIn else { return }
        checkedPlugIn = true
        let main = NSBundle.main()
        guard let name = main.infoObject(forKey: "NSDockTilePlugIn")?.stringValue,
              name.hasSuffix(".docktileplugin"), !name.contains("/"),
              let directory = Send.object(main.objcObject, "builtInPlugInsPath") else { return }
        let path = String(objCArgument: directory) + "/" + name
        guard let bundle = Send.object(NSBundle.objCClass.pointer, "bundleWithPath:", path.objCArgument()),
              let principal = Send.object(bundle, "principalClass") else { return }
        let instance = ObjCClass(principal).object.allocated().initialized()
        guard instance.responds(to: "setDockTile:") else { return }
        plugIn = instance
        Send.void(instance.objcObject, "setDockTile:", tile.objcObject)
    }

    /// The desktop asked the app to come forward: a click on its icon in
    /// the dock. The delegate is asked, as on a Mac; unless it says no, a
    /// window in the dock is brought back when none is on screen, or an
    /// app with documents and none open is given an untitled one.
    static func reopen() {
        guard let app = App.shared else { return }
        let hasVisibleWindows = Windows.all.contains { $0.visible }
        var handles = true
        if Send.responds(app.delegateObject, "applicationShouldHandleReopen:hasVisibleWindows:") {
            handles = Send.bool(app.delegateObject, "applicationShouldHandleReopen:hasVisibleWindows:", app.objcObject, bool: hasVisibleWindows)
        }
        Trace.log("reopen: visible windows \(hasVisibleWindows), handled here \(handles)")
        if handles, !hasVisibleWindows {
            if let window = Windows.all.first(where: { $0.miniaturized }) {
                Send.void(window.objcObject, "deminiaturize:", nil)
            } else {
                // An app with documents and nothing open gets an untitled one.
                NSDocumentController.openUntitled(delegate: app.delegateObject, whateverItsDocuments: true)
            }
        }
        Send.void(app.objcObject, "activateIgnoringOtherApps:", bool: true)
    }

#if canImport(DBus) && !os(Android)
    /// The app's entry, made when there is first something to show.
    private static var started: DesktopLauncherEntry? {
        guard enabled, let appID = SDLSession.appID else { return nil }
        if entry == nil {
            entry = DesktopLauncherEntry(appID: appID) { id in
                Dispatch.onMain { DockTile.choose(id) }
            } onMenuAboutToShow: { id in
                _ = await DesktopMenuService.result(within: menuWait, scheduling: { work in Dispatch.onMain(work) }) {
                    DockTile.aboutToShow(id)
                }
            } onActivate: {
                Dispatch.onMain { DockTile.reopen() }
            } onOpen: { paths in
                Dispatch.onMain { DockTile.open(paths) }
            }
        }
        return entry
    }

    // MARK: The dock menu

    /// How long the dock's AboutToShow waits for the main thread.
    static let menuWait = 1.0

    nonisolated(unsafe) private static var mapping = DesktopMenuMapping(commandKey: DesktopMenus.commandKey)
    /// The last menu supplied by the delegate or the application nib.
    nonisolated(unsafe) private static var menu: NSMenu?
    /// The menu last served.
    nonisolated(unsafe) private static var served: DBusMenuItem?

    /// Asks the delegate for the dock menu, and serves it if it changed.
    static func refreshMenu() {
        guard enabled, let app = App.shared else { return }
        if Send.responds(app.delegateObject, "applicationDockMenu:") {
            menu = Send.object(app.delegateObject, "applicationDockMenu:", app.objcObject).flatMap { NSObject($0).as(NSMenu.self) }
        } else {
            menu = applicationMenu?.as(NSMenu.self)
        }
        if let menu { MenuTracking.prepare(menu) }
        publishMenu()
    }

    private static func publishMenu() {
        let root = menu.map { mapping.menu(forItems: entries(of: $0)) }
        guard root != served else { return }
        // No entry is made only to say there is no menu.
        guard root != nil || entry != nil else { return }
        served = root
        started?.publish(menu: root)
    }

    /// The dock is about to open the menu, or one of its submenus.
    private static func aboutToShow(_ id: Int32) {
        if id == DBusMenuItem.rootID {
            refreshMenu()
        } else {
            if let submenu = item(withID: id)?.submenu { MenuTracking.prepare(submenu) }
            publishMenu()
        }
    }

    /// The dock's click on one of the menu's items: its action is sent, if
    /// it's still enabled once validated.
    private static func choose(_ id: Int32) {
        guard let item = item(withID: id), item.submenu == nil, !item.separator else { return }
        if let owner = item.menu.map({ NSMenu.objCInstance($0, ownership: .retain) }) { MenuTracking.prepare(owner) }
        guard item.enabled else { return }
        MenuTracking.perform(item)
        publishMenu()
    }

    /// How deep the menu is served, and how many of a menu's items: a
    /// place is a byte for each menu on the way to the item.
    private static let depthLimit = MemoryLayout<UInt>.size
    private static let countLimit = 255

    /// The key of the item at an index of the menu whose item has `parent`.
    private static func key(_ index: Int, under parent: UInt) -> UInt { parent << 8 | UInt(index + 1) }

    /// A menu's items as the desktop reads them, with their submenus, each
    /// known by its place.
    private static func entries(of menu: NSMenu, under parent: UInt = 0, depth: Int = 0) -> [DesktopMenuEntry] {
        guard depth < depthLimit else { return [] }
        return menu.items.prefix(countLimit).enumerated().map { index, item in
            let key = key(index, under: parent)
            return DesktopMenuEntry(key: key, title: item.title, isSeparator: item.separator,
                                    isHidden: item.hidden, isEnabled: item.enabled, state: item.state, keyEquivalent: item.keyEquivalent,
                                    keyEquivalentModifierMask: item.keyEquivalentModifierMask,
                                    submenu: item.submenu.map { entries(of: $0, under: key, depth: depth + 1) },
                                    submenuTitle: item.submenu?.title ?? "")
        }
    }

    /// The item at the place an identifier was given to, if the menu still
    /// has one there.
    private static func item(withID id: Int32) -> NSMenuItem? {
        guard let wanted = mapping.key(for: id), let menu else { return nil }
        func find(_ menu: NSMenu, under parent: UInt, depth: Int) -> NSMenuItem? {
            guard depth < depthLimit else { return nil }
            for (index, item) in menu.items.prefix(countLimit).enumerated() {
                let key = key(index, under: parent)
                if key == wanted { return item }
                if let submenu = item.submenu, let found = find(submenu, under: key, depth: depth + 1) { return found }
            }
            return nil
        }
        return find(menu, under: 0, depth: 0)
    }
#else
    /// No dock menu without D-Bus.
    static func refreshMenu() {}
#endif
}

extension Send {
    static func bool(_ receiver: Object?, _ selector: String, _ argument: Object?, bool: Bool) -> Bool {
        guard let receiver else { return false }
        typealias F = @convention(c) (Object, Selector, Object?, Bool) -> Bool
        return unsafeBitCast(ObjCRuntime.msgSend, to: F.self)(receiver, ObjCRuntime.selector(selector), argument, bool)
    }
}

@ObjCClass("NSDockTile")
open class NSDockTile: NSObject {
    var usesIconServices = false
    @ObjCMethod("setUsesIconServices:") func setUsesIconServices(_ value: Bool) { usesIconServices = value }
    var resourceBundle: NSBundle? {
        guard let view = contentView else { return nil }
        return NSBundle.bundle(forClass: ObjCRuntime.objectClass(view.objcObject))
    }
    var badgeLabel: String?
    var contentView: NSObject?
    var showsApplicationBadge = true

    public required override init() { super.init() }

    @ObjCMethod("badgeLabel") func tileBadgeLabel() -> String? { badgeLabel }
    @ObjCMethod("setBadgeLabel:") func setBadgeLabel(_ label: String?) {
        badgeLabel = label?.isEmpty == true ? nil : label
        DockTile.setBadge(badgeLabel)
    }
    @ObjCMethod("contentView") func tileContentView() -> NSObject? { contentView }
    @ObjCMethod("setContentView:") func setContentView(_ view: NSObject?) { contentView = view }
    /// Draws the content view for the dock to show in place of the app's
    /// icon; with no content view, the dock shows the icon again.
    @ObjCMethod("display") func display() { DockTile.setIcon(picture()) }

    /// How many pixels wide and high the content view is drawn.
    static let pixels = 128

    /// The content view as a PNG, filling the tile, whatever size it had:
    /// the tile sizes its view, as on a Mac.
    func picture() -> [UInt8]? {
        guard let view = contentView?.as(NSView.self) else { return nil }
        let bounds = CGRect(origin: .zero, size: size())
        view.setFrame(bounds)
        let side = NSDockTile.pixels
        let rep = NSBitmapImageRep(planes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: "NSCalibratedRGBColorSpace", bitmapFormat: 0,
                                   bytesPerRow: side * 4, bitsPerPixel: 32)
        rep.size = bounds.size
        Send.void(view.objcObject, "setNeedsDisplay:", bool: true)
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let data = rep.representation(using: 4, properties: nil),
              let bytes = Send.object(data.objcObject, "bytes") else { return nil }
        let length = Send.integer(data.objcObject, "length")
        guard length > 0 else { return nil }
        return [UInt8](UnsafeRawBufferPointer(start: bytes, count: length))
    }
    @ObjCMethod("size") func size() -> CGSize { CGSize(width: 128, height: 128) }
    @ObjCMethod("showsApplicationBadge") func tileShowsApplicationBadge() -> Bool { showsApplicationBadge }
    @ObjCMethod("setShowsApplicationBadge:") func setShowsApplicationBadge(_ shows: Bool) { showsApplicationBadge = shows }
    @ObjCMethod("owner") func owner() -> NSObject? { App.shared }
}

/// Layered icon services used by modern Dock tile plug-ins.
@c(_NSSolariumEnabled)
public func NSSolariumEnabled() -> Bool { true }

@ObjCClass("IntlUtility")
open class IntlUtility: NSObject {
    @ObjCClassMethod("numberingSystemForLocaleID:")
    static func numbering(_ identifier: String?) -> String {
        let locale = (identifier ?? "").lowercased()
        for key in ["numbers=", "-u-nu-"] {
            if let index = locale.indices.first(where: { locale[$0...].hasPrefix(key) }) {
                let name = locale[index...].dropFirst(key.count).prefix { $0.isLetter }
                if !name.isEmpty { return String(name) }
            }
        }
        return locale.hasPrefix("ar") ? "arab" : "latn"
    }
}

@ObjCClass("IFColor")
open class IFColor: NSObject {
    @ObjCClassMethod("white") static func white() -> NSColor { NSColor.whiteColor() }
}

@ObjCClass("IFImage")
open class IFImage: NSObject {
    var bitmap: NSImage?
    @ObjCMethod("initWithCGImage:scale:")
    func initialize(_ cgImage: UnsafeMutableRawPointer?, scale: CGFloat) -> IFImage {
        let value = IFImage()
        if let cgImage {
            let image = NSImage(cgImage: cgImage, size: .zero)
            if scale > 0 { image.size = CGSize(width: image.size.width / scale, height: image.size.height / scale) }
            value.bitmap = image
        }
        return value
    }
}

@ObjCClass("ISIconLayerElement")
open class ISIconLayerElement: NSObject {
    var images: [NSImage] = []
    var opacity = 1.0
    var opacities: [Int: Double] = [:]
    var fills: [Int: NSColor] = [:]
    var effects = false
    @ObjCMethod("initWithImages:") func initialize(_ images: NSArray?) -> ISIconLayerElement {
        let element = ISIconLayerElement()
        element.images = images?.elements.compactMap { $0.as(IFImage.self)?.bitmap } ?? []
        return element
    }
    @ObjCMethod("setOpacity:") func setOpacity(_ value: Double) { opacity = value }
    @ObjCMethod("setOpacity:forAppearance:") func setOpacity(_ value: Double, appearance: Int) { opacities[appearance] = value }
    @ObjCMethod("setFillColor:forAppearance:") func fill(_ color: NSColor?, appearance: Int) { fills[appearance] = color }
    @ObjCMethod("setHasEffects:") func setEffects(_ enabled: Bool) { effects = enabled }
}

@ObjCClass("ISIconLayerGroup")
open class ISIconLayerGroup: NSObject {
    @ObjCMethod("init") public required override init() { super.init() }
    var layers: [ISIconLayerElement] = []
    var opacity = 1.0
    var shadow = 0.0
    var shadowStyle = 0
    var specular = false
    var combined = false
    @ObjCMethod("setOpacity:") func setOpacity(_ value: Double) { opacity = value }
    @ObjCMethod("setShadow:") func setShadow(_ value: Double) { shadow = value }
    @ObjCMethod("setShadowStyle:") func setShadowStyle(_ value: Int) { shadowStyle = value }
    @ObjCMethod("setHasSpecular:") func setSpecular(_ value: Bool) { specular = value }
    @ObjCMethod("setHasOverlappingChildSpecularsCombined:") func setCombined(_ value: Bool) { combined = value }
    @ObjCMethod("setLayers:") func setLayers(_ array: NSArray?) {
        layers = array?.elements.compactMap { $0.as(ISIconLayerElement.self) } ?? []
    }
}

@ObjCClass("ISImageDescriptor")
open class ISImageDescriptor: NSObject {
    var imageSize = CGSize(width: 128, height: 128)
    var imageScale: CGFloat = 1

    @ObjCMethod("init") public required override init() { super.init() }

    @ObjCMethod("initWithSize:scale:")
    public required init(size: CGSize, scale: CGFloat) {
        super.init()
        imageSize = size
        imageScale = scale
    }

    @ObjCClassMethod("imageDescriptorNamed:")
    static func named(_ name: String?) -> ISImageDescriptor? {
        let points: CGFloat
        switch name {
        case Constants.kISImageDescriptorHomeScreen: points = 60
        case Constants.kISImageDescriptorTableUIName: points = 28
        case Constants.kISImageDescriptorSpotlight: points = 40
        default: return nil
        }
        return ISImageDescriptor(size: CGSize(width: points, height: points),
                                 scale: NSScreen.mainScreen()?.backingScaleFactor() ?? 1)
    }

    @ObjCMethod("size") func size() -> CGSize { imageSize }
    @ObjCMethod("setSize:") func setSize(_ size: CGSize) { imageSize = size }
    @ObjCMethod("scale") func scale() -> CGFloat { imageScale }
    @ObjCMethod("setScale:") func setScale(_ scale: CGFloat) { imageScale = scale }
}

@ObjCClass("ISIcon")
open class ISIcon: NSObject {
    var identifier = ""
    var groups: [ISIconLayerGroup] = []
    var bundleIdentifier: String?
    @ObjCMethod("initWithTypeIdentifier:layerGroups:")
    func initialize(_ identifier: String?, groups: NSArray?) -> ISIcon {
        let icon = ISIcon()
        icon.identifier = identifier ?? ""
        icon.groups = groups?.elements.compactMap { $0.as(ISIconLayerGroup.self) } ?? []
        return icon
    }

    @ObjCMethod("initWithBundleIdentifier:")
    func initialize(bundleIdentifier: String?) -> ISIcon {
        self.bundleIdentifier = bundleIdentifier
        return self
    }

    private func bundleImage() -> NSImage? {
        guard let identifier = bundleIdentifier else { return nil }
        if identifier == NSBundle.main().bundleIdentifier() { return NSImage.bundleIcon() }
        guard let bundle = NSBundle.iconBundle(identifier: identifier),
              let name = bundle.infoObject(forKey: "CFBundleIconFile")?.stringValue, !name.isEmpty else { return nil }
        return bundle.image(forResource: name.lowercased().hasSuffix(".icns") ? name : name + ".icns")
    }

    /// Produces the icon at the descriptor's pixel size, then calls the
    /// IconServices handler while the CGImage is alive.
    @ObjCMethod("getCGImageForImageDescriptor:completion:")
    func getCGImage(for descriptor: ISImageDescriptor?, completion: ObjCBlock?) {
        guard let completion else { return }
        typealias Invoke = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer?) -> Void
        let invoke = completion.function(as: Invoke.self)
        let size = descriptor?.imageSize ?? DockTile.tile.size()
        let scale = descriptor?.imageScale ?? 1
        let pixelWidth = size.width * scale, pixelHeight = size.height * scale
        guard size.width > 0, size.height > 0, scale > 0,
              pixelWidth.isFinite, pixelHeight.isFinite,
              pixelWidth <= 4096, pixelHeight <= 4096,
              let image = composite(placeholder: false, translucent: true),
              let bitmap = image.bitmap(), let context = CG.makeContext(size: size, scale: scale) else {
            invoke(completion.object, nil)
            return
        }
        defer { CG.release(context) }
        CG.drawImage(context, CGRect(origin: .zero, size: size), bitmap)
        let result = CG.bitmapContextCreateImage(context)
        defer { if let result { CG.release(result) } }
        invoke(completion.object, result)
    }

    func composite(placeholder: Bool, translucent: Bool) -> NSImage? {
        let base: NSImage?
        let clockFace = identifier.hasPrefix("com.apple.application-icon.clock.base")
        if bundleIdentifier != nil {
            base = bundleImage()
        } else if clockFace {
            let name = identifier.hasSuffix(".arab") ? "ClockFace-arab" : identifier.hasSuffix(".deva") ? "ClockFace-deva" : "ClockFace"
            base = DockTile.tile.resourceBundle?.image(forResource: name + ".icns")
        } else {
            base = DockTile.tile.resourceBundle?.image(forResource: identifier)
        }
        guard base != nil || !groups.isEmpty || placeholder else { return nil }
        let size = DockTile.tile.size()
        let rect = CGRect(origin: .zero, size: size)
        let result = NSImage(size: size)
        result.lockFocus()
        base?.draw(in: rect)
        // The bundled ICNS already includes the system icon safe area.
        // IconServices layers use the unpadded design coordinate space.
        let target = clockFace ? rect.insetBy(dx: size.width / 10, dy: size.height / 10) : rect
        let appearance = Appearances.currentIsDark ? 2 : 1
        for group in groups {
            for layer in group.layers {
                let alpha = group.opacity * (layer.opacities[appearance] ?? layer.opacity)
                let image = layer.images.max { $0.size.width < $1.size.width }
                image?.draw(in: target, fraction: CGFloat(alpha), tint: layer.fills[appearance])
            }
        }
        result.unlockFocus()
        return result
    }
}

@ObjCCategory("IconServices")
extension NSImage {
    @ObjCMethod("initWithISIcon:allowingPlaceholder:allowTranslucency:")
    func initializeIcon(_ icon: ISIcon?, placeholder: Bool, translucent: Bool) -> NSImage? {
        icon?.composite(placeholder: placeholder, translucent: translucent)
    }
}


extension NSBundle {
    @ObjCClassMethod("bundleWithIdentifier:")
    static func iconBundle(identifier: String) -> NSBundle?
}
