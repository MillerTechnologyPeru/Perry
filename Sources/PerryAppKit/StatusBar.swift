#if canImport(DBus) && !os(Android)
import CacaoDBusMenu
import PerryDesktopMenus
import PerryDesktopStatusItems
#endif
import AppKitPrivate
import CPerryGeometry
import Glibc
import PerryObjCInterop
import SDL3Swift

// The system status bar's items on the desktop: each NSStatusItem is at the
// right of the desktop's menu bar, one of Cacao's menu bar's own status
// items there and a StatusNotifierItem in other desktops' panels. The item
// shows its button's image, or its custom view, as the app draws it, with
// its title and tool tip, and its menu, which a click opens. A click on an
// item with no menu, or one its -sendActionOn: asks for, is the app's: the
// button's action is sent, or the custom view hears the mouse, with the
// button's window where the item is on the screen, so what the app shows
// against it opens under it. Cacao's compositor puts a window with no title
// bar shown right after such a click under the item, and tells it when the
// user clicks somewhere else, which it hears as losing the keyboard.
// -popUpStatusItemMenu: opens a menu under the item in Cacao's menu bar. An
// item that isn't visible is passive, which the bar hides.
//
// PERRY_APPKIT_STATUS_ITEMS=0 shows none.

enum StatusItems {
    static var enabled: Bool { getenv("PERRY_APPKIT_STATUS_ITEMS").map { String(cString: $0) != "0" } ?? true }

    /// How long the bar's AboutToShow waits for the main thread.
    static let validationWait = 1.0

    /// The item a key names, while it's in the status bar.
    static func item(_ key: UInt) -> NSStatusItem? {
        NSStatusBar.system.items.first { UInt(bitPattern: $0.objcObject) == key }
    }

    /// The item whose window a view is in: its button, the button's
    /// superview or its custom view.
    static func item(showing view: NSView?) -> NSStatusItem? {
        guard let window = view?.window else { return nil }
        return NSStatusBar.system.items.first { $0.itemWindow === window }
    }

    /// The system status bar's height, and an item's.
    static let thickness = CGFloat(StatusItemLayout.systemThickness)

    /// The pixels per point items are drawn at: enough for any screen.
    static let scale: CGFloat = 2

#if canImport(DBus) && !os(Android)
    // MARK: Windows under items

    /// How long after a click on an item a window that shows is taken to be
    /// the item's.
    static let clickWindow = 0.5

    /// The last click on an item: where the item is on the screen, in
    /// points from its top left, and when.
    nonisolated(unsafe) static var lastClick: (frame: DesktopStatusItem.Click.Frame, time: Double)?

    /// The window a press outside it last dismissed, and when.
    nonisolated(unsafe) private static var lastDismissal: (window: UInt, time: Double)?

    /// Whether a click on an item is the one whose press just closed the
    /// item's window: the press dismisses the window, as a press anywhere
    /// outside it does, and the app, told a click came, would open it
    /// again. A window that stayed open is the app's to close.
    static func clickClosedWindow() -> Bool {
        guard let dismissal = lastDismissal, Clock.now - dismissal.time <= clickWindow else { return false }
        lastDismissal = nil
        let window = Windows.all.first { UInt(bitPattern: $0.objcObject) == dismissal.window }
        return window.map { !$0.isVisible() } ?? true
    }

    /// The compositor's status item windows, once asked for.
    nonisolated(unsafe) private static var windows: DesktopStatusItemWindows?
    nonisolated(unsafe) private static var askedCompositor = false

    /// The windows placed under items, by window. Not retained.
    nonisolated(unsafe) private static var placed: [UnsafeMutableRawPointer: DesktopStatusItemWindows.Window] = [:]

    /// A window's SDL window was made, or is shown again: with no title bar
    /// and right after a click on an item, it opens under the item, where
    /// the compositor places such windows. On SDL's thread.
    static func windowShowing(_ window: NSWindow) {
        guard enabled, window.styleMask & StyleMask.titled == 0, let click = lastClick, Clock.now - click.time <= clickWindow,
              let sdlWindow = window.sdlWindow else { return }
        if !askedCompositor {
            askedCompositor = true
            if SDL.currentVideoDriver == "wayland", let display = SDL.globalProperties.pointer("SDL.video.wayland.wl_display") {
                windows = DesktopStatusItemWindows(display: display)
                Trace.log("compositor \(windows == nil ? "doesn't place" : "places") status items' windows")
            }
        }
        let frame = click.frame
        if let existing = placed[window.objcObject] {
            existing.setAnchor(x: frame.x, y: frame.y, width: frame.width, height: frame.height)
            return
        }
        guard let windows, let surface = sdlWindow.properties.pointer("SDL.window.wayland.surface") else { return }
        let key = UInt(bitPattern: window.objcObject)
        placed[window.objcObject] = windows.place(surface: surface, x: frame.x, y: frame.y, width: frame.width, height: frame.height) {
            // A click somewhere else: the window is no longer the key
            // window, which is when a Mac app closes such a window.
            lastDismissal = (key, Clock.now)
            guard let window = Windows.all.first(where: { UInt(bitPattern: $0.objcObject) == key }) else { return }
            if Windows.key === window {
                window.sdlFocus(false)
            } else {
                // It never got the keyboard, as a window shown while the
                // pointer is elsewhere may not: it hears it all the same.
                Send.void(window.objcObject, "resignKeyWindow")
                NSPopover.windowLostFocus(window)
            }
        }
    }

    /// Before SDL destroys a window's surface.
    static func windowGoing(_ window: NSWindow) {
        placed.removeValue(forKey: window.objcObject)?.destroy()
    }
#else
    // No D-Bus (Android): no status bar, so no windows under items.
    static func windowShowing(_ window: NSWindow) {}
    static func windowGoing(_ window: NSWindow) {}
#endif
}

@ObjCClass("NSStatusBar")
open class NSStatusBar: NSObject {
    /// The system status bar, the only one shown.
    nonisolated(unsafe) static let system = NSStatusBar()

    /// The items, from first made to last, until they're removed.
    var items: [NSStatusItem] = []

    public required override init() { super.init() }

    @ObjCClassMethod("systemStatusBar") static func systemStatusBar() -> NSObject { system }

    @ObjCMethod("statusItemWithLength:") func statusItem(withLength length: CGFloat) -> NSObject {
        let item = NSStatusItem()
        item.statusBar = self
        item.length = length
        items.append(item)
        item.show()
        return item
    }

    /// Private: an item placed by priority, highest at the right. The
    /// desktop orders its own status
    /// items, so the priority isn't kept.
    @ObjCMethod("_statusItemWithLength:withPriority:") func statusItem(withLength length: CGFloat, priority: Int) -> NSObject {
        statusItem(withLength: length)
    }

    @ObjCMethod("removeStatusItem:") func removeStatusItem(_ object: NSObject?) {
        guard let object, let item = items.first(where: { $0.objcObject == object.objcObject }) else { return }
        items.removeAll { $0 === item }
        item.hide()
    }

    /// The system bar's thickness, or a thinner one for a bar an app made.
    @ObjCMethod("thickness") func thickness() -> CGFloat {
        self === NSStatusBar.system ? StatusItems.thickness : CGFloat(StatusItemLayout.otherThickness)
    }

    /// Private, before 10.10: a status item's background, which the
    /// desktop's bar draws itself under each item, so nothing is drawn.
    @ObjCMethod("drawBackgroundInRect:inView:highlight:")
    func drawBackground(in rect: CGRect, in view: UnsafeMutableRawPointer?, highlight: Bool) {}
    /// Private: how what's drawn on the bar's background should look:
    /// NSBackgroundStyleDark under a highlight, else light.
    @ObjCMethod("backgroundStyleForHighlight:") func backgroundStyle(forHighlight highlight: Bool) -> Int { highlight ? 1 : 0 }
    @ObjCMethod("isVertical") func isVertical() -> Bool { false }
}

@ObjCClass("NSStatusItem")
open class NSStatusItem: NSObject {
    weak var statusBar: NSStatusBar?
    var length = CGFloat(StatusItemLayout.variableLength)
    var visible = true
    var behavior: UInt = 0
    var autosaveName: String?
    /// How many items were made before this one, which names it until the app does.
    let serial = NSStatusItem.nextSerial()
    nonisolated(unsafe) private static var made = 0
    private static func nextSerial() -> Int {
        defer { made += 1 }
        return made
    }
    var menu: NSMenu?
    /// A menu -popUpStatusItemMenu: opened, served until another is.
    var poppedMenu: NSMenu?
    /// A custom view, before 10.10, drawn in place of the button.
    var customView: NSView?
    var highlightMode = false
    var actionMask: UInt = 0

    /// The button the bar shows the item with.
    lazy var button: NSStatusBarButton = {
        let button = NSStatusBarButton(frame: CGRect(x: 0, y: 0, width: StatusItems.thickness, height: StatusItems.thickness))
        // Untitled, as on a Mac, rather than a new button's "Button".
        button.title = ""
        button.statusItem = self
        return button
    }()

    /// The window the button or the custom view is in, as on a Mac, where
    /// each item has a window in the menu bar: never shown, and kept where
    /// the item is on the screen, so the app can place its own against it.
    lazy var itemWindow: NSWindow = {
        let display = Screens.flip(Screens.display.usable)
        let size = CGSize(width: StatusItems.thickness, height: StatusItems.thickness)
        let window = NSWindow(contentRect: CGRect(x: display.maxX - 2 * size.width, y: display.maxY, width: size.width, height: size.height),
                              styleMask: 0, backing: 2, defer: true)
        window.releasedWhenClosed = false
        return window
    }()

    #if canImport(DBus) && !os(Android)
    /// The item on the desktop, while it's shown.
    private var desktopItem: DesktopStatusItem?
    private var shownProperties: DesktopStatusItem.Properties?
    private var mapping = DesktopMenuMapping(commandKey: DesktopMenus.commandKey)
    /// The menu last served.
    private var served: DBusMenuItem?
    #endif

    public required override init() { super.init() }

    /// Private: the initializer behind -_statusItemWithLength:withPriority:,
    /// for a subclass to call on itself. The
    /// item joins the bar and shows, as one -statusItemWithLength: makes.
    @ObjCMethod("_initInStatusBar:withLength:withPriority:")
    func initInStatusBar(_ bar: NSObject?, length: CGFloat, priority: Int) -> NSObject {
        let bar = bar?.as(NSStatusBar.self) ?? NSStatusBar.system
        statusBar = bar
        self.length = length
        if !bar.items.contains(where: { $0 === self }) { bar.items.append(self) }
        show()
        return self
    }
    /// Private: the item's window.
    @ObjCMethod("_window") func window() -> NSObject? { itemWindow }
    /// Private: hides or shows the item, as -setVisible: does.
    @ObjCMethod("_setHidden:") func setHidden(_ hidden: Bool) { setVisible(!hidden) }

    @ObjCMethod("statusBar") func itemStatusBar() -> NSObject? { statusBar }
    @ObjCMethod("button") func itemButton() -> NSObject? { button }
    @ObjCMethod("menu") func itemMenu() -> NSObject? { menu }
    @ObjCMethod("setMenu:") func setMenu(_ menu: NSObject?) {
        self.menu = menu?.as(NSMenu.self)
        changed()
        publishMenu()
    }
    @ObjCMethod("length") func itemLength() -> CGFloat { length }
    @ObjCMethod("setLength:") func setLength(_ length: CGFloat) {
        self.length = length
        changed()
    }
    @ObjCMethod("isVisible") func isVisible() -> Bool { visible }
    @ObjCMethod("setVisible:") func setVisible(_ visible: Bool) {
        self.visible = visible
        changed()
    }
    @ObjCMethod("behavior") func itemBehavior() -> UInt { behavior }
    @ObjCMethod("setBehavior:") func setBehavior(_ behavior: UInt) { self.behavior = behavior }
    @ObjCMethod("autosaveName") func itemAutosaveName() -> String? { autosaveName ?? StatusItemLayout.defaultAutosaveName(serial: serial) }
    @ObjCMethod("setAutosaveName:") func setAutosaveName(_ name: String?) { autosaveName = name }

    // Before 10.10, the item had these itself: they're the button's.
    @ObjCMethod("isEnabled") func isEnabled() -> Bool { button.isEnabled() }
    @ObjCMethod("setEnabled:") func setEnabled(_ enabled: Bool) { button.setEnabled(enabled) }
    @ObjCMethod("title") func itemTitle() -> String { button.title }
    @ObjCMethod("setTitle:") func setTitle(_ title: String?) { button.setTitle(title) }
    @ObjCMethod("image") func itemImage() -> NSObject? { button.image }
    @ObjCMethod("setImage:") func setImage(_ image: NSObject?) { button.setImage(image) }
    @ObjCMethod("toolTip") func itemToolTip() -> String? { button.toolTip }
    @ObjCMethod("setToolTip:") func setToolTip(_ toolTip: String?) { button.setToolTip(toolTip) }
    @ObjCMethod("target") func itemTarget() -> NSObject? { button.controlTarget() }
    @ObjCMethod("setTarget:") func setTarget(_ target: NSObject?) { button.setTarget(target) }
    @ObjCMethod("action") func itemAction() -> ObjCSelector? { button.controlAction() }
    @ObjCMethod("setAction:") func setAction(_ action: ObjCSelector?) { button.setAction(action) }
    @ObjCMethod("highlightMode") func itemHighlightMode() -> Bool { highlightMode }
    @ObjCMethod("setHighlightMode:") func setHighlightMode(_ mode: Bool) { highlightMode = mode }
    @ObjCMethod("view") func itemView() -> NSObject? { customView }
    @ObjCMethod("setView:") func setView(_ view: NSObject?) {
        customView = view?.as(NSView.self)
        installContent()
        changed()
    }
    /// Sets the events that send the action; returns those set before, the left mouse up until the app sets any.
    @ObjCMethod("sendActionOn:") func sendAction(on mask: UInt) -> Int {
        defer { actionMask = mask }
        return Int(actionMask != 0 ? actionMask : UInt(StatusItemLayout.defaultActionMask))
    }
    /// Draws the item again: a custom view that changed what it shows.
    @ObjCMethod("drawStatusBarBackgroundInRect:withHighlight:") func drawBackground(in rect: CGRect, highlight: Bool) {}
    /// Opens a menu under the item, in the desktop's menu bar: one the item
    /// doesn't open with every click, as from the action of a right click.
    @ObjCMethod("popUpStatusItemMenu:") func popUpMenu(_ menu: NSObject?) {
        guard let menu = menu?.as(NSMenu.self) else { return }
        poppedMenu = menu
        MenuTracking.prepare(menu)
        changed()
        publishMenu()
        #if canImport(DBus) && !os(Android)
        desktopItem?.showMenu()
        #endif
    }

    // MARK: On the desktop

    /// The menu served: the item's own, or else the last one popped up.
    private var servedMenu: NSMenu? { isEnabled() ? (menu ?? poppedMenu) : nil }

    fileprivate func enabledChanged() {
        changed()
        publishMenu()
    }

    #if canImport(DBus) && !os(Android)
    /// What the bar shows of the item.
    var properties: DesktopStatusItem.Properties {
        DesktopStatusItem.Properties(id: DesktopMenus.appName, title: customView == nil ? button.title : "", toolTip: button.toolTip ?? "",
                                     status: visible ? .active : .passive, hasMenu: servedMenu != nil,
                                     opensMenu: isEnabled() && menu != nil && customView == nil, image: drawing())
    }
    #endif

    // MARK: Drawing

    /// The button or the custom view is the item's window's content.
    private func installContent() {
        let content: NSView = customView ?? button
        if itemWindow.contentView !== content { itemWindow.setContentView(content) }
    }

#if canImport(DBus) && !os(Android)
    /// The size the item's content is drawn at: a custom view's own, and
    /// the button's image's, no taller than the bar; nil with neither.
    private var drawingSize: CGSize? {
        if let customView {
            let size = customView.frame.size
            return size.width >= 1 && size.height >= 1 ? size : nil
        }
        guard let image = button.image?.as(NSImage.self) else { return nil }
        let size = Send.size(image.objcObject, "size")
        guard size.width >= 1, size.height >= 1 else { return nil }
        let fit = min(1, StatusItems.thickness / size.height)
        return CGSize(width: (size.width * fit).rounded(.up), height: (size.height * fit).rounded(.up))
    }

    /// The custom view, or the button's image, as the app draws it: what
    /// the bar shows, beside the title. A template image is one.
    private func drawing() -> DesktopStatusItem.Properties.Image? {
        guard CG.ready, let size = drawingSize else { return nil }
        let scale = StatusItems.scale
        let width = Int((size.width * scale).rounded(.up)), height = Int((size.height * scale).rounded(.up))
        guard width > 0, height > 0, width <= 4096, height <= 512 else { return nil }
        let rep = NSBitmapImageRep(planes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: "NSCalibratedRGBColorSpace", bitmapFormat: 0,
                                   bytesPerRow: width * 4, bitsPerPixel: 32)
        rep.size = size
        var isTemplate = false
        if let customView {
            customView.cacheDisplay(in: customView.bounds, to: rep)
        } else {
            guard let image = button.image?.as(NSImage.self), let bitmap = image.bitmap(), let context = rep.makeContext() else { return nil }
            defer { CG.release(context) }
            CG.drawImage(context, CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)), bitmap)
            isTemplate = image.isTemplate()
        }
        guard let pixels = rep.bitmapData(), let data = rep.representation(using: 4, properties: nil),
              let bytes = Send.object(data.objcObject, "bytes") else { return nil }
        let length = Send.integer(data.objcObject, "length")
        guard length > 0 else { return nil }
        let png = [UInt8](UnsafeRawBufferPointer(start: bytes, count: length))
        // The rep's pixels are red, green, blue and alpha, premultiplied; an
        // icon's are alpha, red, green and blue, not.
        let source = pixels.assumingMemoryBound(to: UInt8.self)
        var argb = [UInt8](repeating: 0, count: width * height * 4)
        for index in 0 ..< width * height {
            let alpha = Int(source[index * 4 + 3])
            argb[index * 4] = UInt8(alpha)
            guard alpha > 0 else { continue }
            for channel in 0 ..< 3 {
                argb[index * 4 + 1 + channel] = UInt8(min(255, Int(source[index * 4 + channel]) * 255 / alpha))
            }
        }
        return .init(png: png, argb: argb, width: width, height: height, scale: Double(scale), isTemplate: isTemplate)
    }

    /// Puts the item on the desktop's bar.
    func show() {
        guard StatusItems.enabled, desktopItem == nil else { return }
        let key = UInt(bitPattern: objcObject)
        let properties = properties
        shownProperties = properties
        installContent()
        desktopItem = DesktopStatusItem(properties) {
        } onMenuClick: { id in
            Dispatch.onMain { StatusItems.item(key)?.choose(id) }
        } onMenuAboutToShow: { id in
            _ = await DesktopMenuService.result(within: StatusItems.validationWait, scheduling: { work in Dispatch.onMain(work) }) {
                StatusItems.item(key)?.validate(id)
            }
        } onClick: { click in
            Dispatch.onMain { StatusItems.item(key)?.clicked(click) }
        }
        publishMenu()
    }

    /// Takes the item off the desktop's bar.
    func hide() {
        desktopItem?.remove()
        desktopItem = nil
        shownProperties = nil
        served = nil
    }

    /// Shows what changed of the item.
    func changed() {
        let properties = properties
        guard let desktopItem, properties != shownProperties else { return }
        shownProperties = properties
        desktopItem.update(properties)
    }

    /// Reads the menu again and serves it if it changed.
    private func publishMenu() {
        guard let desktopItem else { return }
        let root = servedMenu.map { mapping.menu(forItems: DesktopMenus.entries(of: $0)) } ?? .root([])
        guard root != served else { return }
        served = root
        desktopItem.publish(root)
    }

    /// The bar's click on the item, where it didn't open the menu: the
    /// item's window is put where the item is, and then the click is the
    /// button's, which sends its action for the events -sendActionOn: asks
    /// for (a left click, unless it says), or the custom view's, which
    /// hears the mouse go down and up. A right click nothing asks for opens
    /// the item's menu.
    private func clicked(_ click: DesktopStatusItem.Click) {
        guard isEnabled() else { return }
        if StatusItems.clickClosedWindow() { return }
        let frame = CGRect(x: CGFloat(click.frame.x), y: CGFloat(click.frame.y),
                           width: CGFloat(max(1, click.frame.width)), height: CGFloat(max(1, click.frame.height)))
        itemWindow.place(Screens.flip(frame))
        let content: NSView = customView ?? button
        Send.void(content.objcObject, "setFrame:", rect: CGRect(origin: .zero, size: frame.size))
        StatusItems.lastClick = (click.frame, Clock.now)
        let (down, up): (EventType, EventType) = switch click.button {
        case .primary: (.leftMouseDown, .leftMouseUp)
        case .secondary: (.rightMouseDown, .rightMouseUp)
        case .middle: (.otherMouseDown, .otherMouseUp)
        }
        let location = CGPoint(x: frame.width / 2, y: frame.height / 2)
        if let customView {
            let selectors: (String, String) = switch click.button {
            case .primary: ("mouseDown:", "mouseUp:")
            case .secondary: ("rightMouseDown:", "rightMouseUp:")
            case .middle: ("otherMouseDown:", "otherMouseUp:")
            }
            for (type, selector) in [(down, selectors.0), (up, selectors.1)] {
                let event = NSEvent(type, window: itemWindow, location: location)
                App.shared?.currentEvent = event
                Send.void(customView.objcObject, selector, event.objcObject)
            }
            return
        }
        // NSEventMaskLeftMouseUp, unless the app says: of the item, as
        // before the button was the app's to reach, or of the button.
        let mask = actionMask != 0 ? actionMask : button.cellObject?.actionEventMask ?? UInt(EventType.leftMouseUp.mask)
        guard let type = [down, up].first(where: { mask & UInt($0.mask) != 0 }) else {
            if click.button == .secondary, let servedMenu {
                popUpMenu(servedMenu)
            }
            return
        }
        App.shared?.currentEvent = NSEvent(type, window: itemWindow, location: location)
        button.clicked()
    }

    /// The bar's click on one of the menu's items: its action is sent, if
    /// it's still enabled once validated.
    private func choose(_ id: Int32) {
        guard let item = item(withID: id), item.submenu == nil, !item.separator else { return }
        if let owner = item.menu.map({ NSMenu.objCInstance($0, ownership: .retain) }) { MenuTracking.prepare(owner) }
        guard item.enabled else { return }
        MenuTracking.perform(item)
        publishMenu()
    }

    /// The menu, or one of its submenus, is about to open: its delegate
    /// fills it and its items are validated, as before it opens on a Mac.
    private func validate(_ id: Int32) {
        if id == DBusMenuItem.rootID {
            if let servedMenu { MenuTracking.prepare(servedMenu) }
        } else if let submenu = item(withID: id)?.submenu {
            MenuTracking.prepare(submenu)
        }
        publishMenu()
    }

    /// The menu's item an identifier was given to, if it's still there.
    private func item(withID id: Int32) -> NSMenuItem? {
        guard let key = mapping.key(for: id), let menu = servedMenu else { return nil }
        func find(_ menu: NSMenu, depth: Int) -> NSMenuItem? {
            guard depth < MenuBarModel.maximumDepth else { return nil }
            for item in menu.items {
                if UInt(bitPattern: item.objcObject) == key { return item }
                if let submenu = item.submenu, let found = find(submenu, depth: depth + 1) { return found }
            }
            return nil
        }
        return find(menu, depth: 0)
    }
    #else
    // No D-Bus (Android): the item has no bar to show in; its content is still made.
    func show() { installContent() }
    func hide() {}
    func changed() {}
    private func publishMenu() {}
    #endif
}

@ObjCClass("NSStatusBarButton")
open class NSStatusBarButton: NSButton {
    /// The item the button shows, which hears its changes.
    weak var statusItem: NSStatusItem?
    var appearsDisabled = false

    public required init() { super.init() }
    @ObjCMethod("initWithFrame:")
    public required init(frame: CGRect) { super.init(frame: frame) }
    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) { super.init(coder: coder) }

    @ObjCMethod("setEnabled:") override func setEnabled(_ enabled: Bool) {
        super.setEnabled(enabled)
        statusItem?.enabledChanged()
    }
    @ObjCMethod("setTitle:") override func setTitle(_ title: String?) {
        super.setTitle(title)
        statusItem?.changed()
    }
    @ObjCMethod("setImage:") override func setImage(_ image: NSObject?) {
        super.setImage(image)
        statusItem?.changed()
    }
    @ObjCMethod("setToolTip:") override func setToolTip(_ toolTip: String?) {
        super.setToolTip(toolTip)
        statusItem?.changed()
    }
    /// A click on the button of an item with a menu opens the menu, as a
    /// click on the item does: apps set the menu and click, to open it
    /// from the button's action.
    @ObjCMethod("performClick:") override func performClick(_ sender: NSObject?) {
        guard isEnabled() else { return }
        if let statusItem, let menu = statusItem.itemMenu() {
            statusItem.popUpMenu(menu)
        } else {
            super.performClick(sender)
        }
    }
    @ObjCMethod("appearsDisabled") func buttonAppearsDisabled() -> Bool { appearsDisabled }
    @ObjCMethod("setAppearsDisabled:") func setAppearsDisabled(_ value: Bool) { appearsDisabled = value }
}
