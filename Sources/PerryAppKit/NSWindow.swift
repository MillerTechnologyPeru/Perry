import CPerryGeometry
import Glibc
import PerryObjCInterop
import SDL3Swift
import CSDL3

// Legacy AppKit lets custom window frames round their top and bottom
// independently. SDL owns the native window's shape and hit region.
@c(__NSShapeRoundedWindow)
public func NSShapeRoundedWindow(_ number: Int32, _ frame: UnsafePointer<CGRect>?,
                                 _ top: CGSize, _ bottom: CGSize, _ roundTop: Int8, _ roundBottom: Int8) {
    Dispatch.onMainAndWait {
        Windows.numbered(Int(number))?.setRoundedShape(top: roundTop == 0 ? .zero : top,
                                                      bottom: roundBottom == 0 ? .zero : bottom)
    }
}

// NSWindow: a window on the screen, shown as an SDL window once it is
// ordered front, whose content view's layer tree QuartzCore composites
// into the window's renderer each frame something changed. A window's
// frame is its content rectangle: the desktop draws the title bar outside
// it. Events reach views as AppKit sends them: clicks to the view under
// the mouse (and its drags and release to the same view), keys to the
// first responder, motion to tracking areas' owners and, when the window
// accepts mouse-moved events, the first responder.

/// NSWindowStyleMask.
enum StyleMask {
    static let titled: UInt = 1 << 0
    static let closable: UInt = 1 << 1
    static let miniaturizable: UInt = 1 << 2
    static let resizable: UInt = 1 << 3
    static let fullScreen: UInt = 1 << 14
    static let fullSizeContentView: UInt = 1 << 15
}

/// The windows, and drawing them.
enum Windows {
    nonisolated(unsafe) static var all: [NSWindow] = []
    nonisolated(unsafe) static var key: NSWindow?
    nonisolated(unsafe) static var main: NSWindow?
    nonisolated(unsafe) static var lastNumber = 100
    nonisolated(unsafe) private static var dirty = true
    nonisolated(unsafe) private static var lastDraw = 0.0

    static func numbered(_ number: Int) -> NSWindow? { all.first { $0.windowNumber == number } }
    static func shown(sdl id: UInt32) -> NSWindow? { all.first { $0.sdlID == id && $0.sdlWindow != nil } }

    static func layersChanged() { dirty = true }

    /// Draws the windows when their layers changed or animate, at most a
    /// display refresh apart, and twice a second regardless.
    static func drawIfNeeded() {
        for window in all { window.touchScrolling.flush() }
        let now = Clock.now
        if QuartzCore.needsDisplay?() == true { dirty = true }
        guard dirty || now - lastDraw > 0.5, now - lastDraw >= 1 / Screens.display.refreshRate * 0.9 else { return }
        dirty = false
        lastDraw = now
        ObjCRuntime.autoreleasepool {
            GLCurrent.preserving {
                for window in all where window.sdlWindow != nil && window.visible && window.shouldDisplay {
                    window.draw()
                }
            }
            Snapshot.windowsDrew()
            #if os(Android)
            // Native views of the activity go where their views are.
            for window in all { AndroidViewProbe.update(window) }
            AndroidViewHosts.syncAll()
            #endif
        }
    }
}

/// A window has a tab even when it belongs to no tab group. Keep its
/// presentation properties separate from the window's own title.
@ObjCClass("NSWindowTab")
open class NSWindowTab: NSObject {
    weak var window: NSWindow?
    private var title: String?
    private var attributedTitle: NSObject?
    private var toolTip: String?
    private var accessory: NSView?

    @ObjCMethod("title") func tabTitle() -> String { title ?? window?.title ?? "" }
    @ObjCMethod("setTitle:") func setTitle(_ value: String?) {
        title = value
        attributedTitle = nil
        window?.tabTitleChanged()
    }
    @ObjCMethod("attributedTitle") func tabAttributedTitle() -> NSObject? { attributedTitle }
    @ObjCMethod("setAttributedTitle:") func setAttributedTitle(_ value: NSObject?) {
        attributedTitle = value
        window?.tabTitleChanged()
        title = value.flatMap { Send.object($0.objcObject, "string") }.map { String(objCArgument: $0) }
    }
    @ObjCMethod("toolTip") func tabToolTip() -> String? { toolTip ?? tabTitle() }
    @ObjCMethod("setToolTip:") func setToolTip(_ value: String?) { toolTip = value }
    @ObjCMethod("accessoryView") func accessoryView() -> NSView? { accessory }
    @ObjCMethod("setAccessoryView:") func setAccessoryView(_ value: NSView?) { accessory = value }
}

// Each tab keeps its own SDL window and first responder. Only the selected
// window is on screen. The tabs refer back to their windows weakly.
@ObjCClass("NSWindowTabGroup")
open class NSWindowTabGroup: NSObject {
    private var tabs: [NSWindowTab] = []
    weak var selected: NSWindow?
    var members: [NSWindow] { tabs.compactMap { $0.window } }

    func start(with window: NSWindow) {
        tabs = [window.tab()]
        selected = window
        window.group = self
    }

    @ObjCMethod("windows") func windows() -> NSObject { NSMutableArray.of(members) }
    @ObjCMethod("selectedWindow") func selectedWindow() -> NSWindow? { selected }
    @ObjCMethod("setSelectedWindow:")
    func select(_ window: NSWindow?) {
        guard let window, window.group === self, window !== selected else { return }
        window.makeKeyAndOrderFront(nil)
    }
    private var showSingleTab = false
    var hasMultipleTabs: Bool { tabs.count > 1 }
    @ObjCMethod("isTabBarVisible") func isTabBarVisible() -> Bool { hasMultipleTabs || showSingleTab }
    // The tab strip does not present a separate tab overview. Apps query
    // this while validating menu items even with a single window.
    @ObjCMethod("isOverviewVisible") final func isOverviewVisible() -> Bool { false }

    func toggleBar() {
        guard !hasMultipleTabs else { return }
        showSingleTab.toggle()
        selected?.chromeChanged()
    }

    func insert(_ window: NSWindow, beside anchor: NSWindow, above: Bool) {
        guard window !== anchor else { return }
        if window.group !== self { window.group?.remove(window) }
        tabs.removeAll { $0.window == nil || $0.window === window }
        guard let index = tabs.firstIndex(where: { $0.window === anchor }) else { return }
        tabs.insert(window.tab(), at: index + (above ? 1 : 0))
        window.group = self
        selected?.chromeChanged()
        if above, selected?.visible == true {
            select(window)
        } else if window !== selected {
            window.orderOut(nil)
        }
    }

    @ObjCMethod("removeWindow:")
    func remove(_ window: NSWindow?) {
        guard let window, let index = tabs.firstIndex(where: { $0.window === window }) else { return }
        tabs.remove(at: index)
        window.group = nil
        if selected === window, tabs.isEmpty {
            selected = nil
        } else if selected === window {
            let next = tabs[min(index, tabs.count - 1)].window
            if window.visible { select(next) } else { selected = next }
        }
        window.chromeChanged()
        selected?.chromeChanged()
    }

    func move(_ window: NSWindow, to index: Int) {
        tabs.removeAll { $0.window == nil }
        guard tabs.indices.contains(index), let source = tabs.firstIndex(where: { $0.window === window }) else { return }
        let tab = tabs.remove(at: source)
        tabs.insert(tab, at: index)
    }

    func step(_ offset: Int) {
        guard selected?.visible == true else { return }
        let windows = members
        guard let index = windows.firstIndex(where: { $0 === selected }) else { return }
        select(windows[(index + offset + windows.count) % windows.count])
    }
}

@ObjCClass("_PerryWindowTabBar")
open class WindowTabBar: NSView {
    static let height: CGFloat = 28
    nonisolated(unsafe) private static let font = NSFont.system(size: 13)

    public required init() { super.init() }
    @ObjCMethod("initWithFrame:") public required init(frame: CGRect) { super.init(frame: frame) }
    @ObjCMethod("initWithCoder:") public required init(coder: NSObject?) { super.init(coder: coder) }

    @ObjCMethod("drawRect:")
    override func draw(_ rect: CGRect) {
        guard let group = window?.group, let context = NSGraphicsContext.currentCG else { return }
        let windows = group.members
        guard !windows.isEmpty else { return }
        let width = bounds.width / CGFloat(windows.count)
        CG.saveGState(context)
        CG.setFill(context, NSColor.windowBackgroundColor())
        CG.fillRect(context, bounds)
        for (index, item) in windows.enumerated() {
            let x = CGFloat(index) * width
            if item === group.selected {
                CG.fill(CG.roundedRect(CGRect(x: x + 2, y: 2, width: max(0, width - 4), height: bounds.height - 4), radius: 5),
                        NSColor.labelColor().withAlphaComponent(0.12), in: context)
            }
            var style = TextStyle()
            style.alignment = 1
            style.maximumLines = 1
            let height = Text.lineHeight(Self.font)
            let area = CGRect(x: x + 5, y: bounds.midY - height / 2, width: max(0, width - 10), height: height)
            let title = item.tab().tabTitle()
            Text.draw([TextRun(text: title.isEmpty ? "Tab \(index + 1)" : title, font: Self.font, color: NSColor.labelColor())],
                      in: area, style: style)
        }
        CG.restoreGState(context)
    }

    // Each tab has its own native window. Keep the source window visible
    // through mouse-up so it receives the whole drag, even for a background tab.
    private weak var pressedTab: NSWindow?

    private func tabIndex(_ eventObject: NSObject?, count: Int) -> Int? {
        guard let event = eventObject?.as(NSEvent.self), bounds.width > 0, count > 0 else { return nil }
        let point = convert(event.locationInWindow, from: nil)
        guard bounds.contains(point) else { return nil }
        return min(count - 1, Int((point.x - bounds.minX) / bounds.width * CGFloat(count)))
    }

    @ObjCMethod("mouseDown:")
    override func mouseDown(_ eventObject: NSObject?) {
        let tabs = window?.group?.members ?? []
        pressedTab = tabIndex(eventObject, count: tabs.count).map { tabs[$0] }
    }

    @ObjCMethod("mouseDragged:")
    override func mouseDragged(_ eventObject: NSObject?) {
        guard let group = window?.group, let pressedTab, pressedTab.group === group else { return }
        let tabs = group.members
        guard let index = tabIndex(eventObject, count: tabs.count), tabs[index] !== pressedTab else { return }
        group.move(pressedTab, to: index)
        setNeedsDisplay(true)
    }

    @ObjCMethod("mouseUp:")
    override func mouseUp(_ eventObject: NSObject?) {
        defer { pressedTab = nil }
        guard let group = window?.group, let pressedTab, pressedTab.group === group else { return }
        group.select(pressedTab)
    }
}

@ObjCClass("NSWindow")
open class NSWindow: NSResponder {
    // Catalyst owns the desktop window. Use its bounds to position AppKit
    // sheets without ordering a second copy of the host window onscreen.
    nonisolated(unsafe) static var catalystHost: NSWindow?
    @ObjCClassMethod("_perryAttachCatalystWindow:")
    static func attachCatalystWindow(_ bounds: CGRect) {
        guard catalystHost == nil, Windows.main == nil,
              NSApplication.sharedApplication(NSApplication.objCClass) != nil else { return }
        let host = NSWindow(contentRect: bounds, styleMask: StyleMask.titled, backing: 2, defer: true)
        catalystHost = host
        Windows.main = host
    }

    @ObjCClassMethod("_perryPumpCatalystSheets")
    static func pumpCatalystSheets() {
        guard catalystHost != nil, let app = App.shared, Windows.all.contains(where: { $0.visible }) else { return }
        Events.pump()
        let events = app.queue
        app.queue.removeAll(keepingCapacity: true)
        for event in events {
            app.currentEvent = event
            Send.void(app.objcObject, "sendEvent:", event.objcObject)
        }
        if !events.isEmpty { Send.void(app.objcObject, "updateWindows") }
        Windows.drawIfNeeded()
    }

    // AppKit's private methods that Xcode 4's Interface Builder swizzles,
    // so they must be here.
    /// A view to redraw with the default button's pulse, which doesn't run.
    @ObjCMethod("_addHeartBeatClientView:") func addHeartBeatClientView(_ view: NSObject?) {}
    @ObjCMethod("_defaultButtonPaused") final func defaultButtonPaused() -> Bool { false }
    /// SwiftUI asks before moving the key view itself; nothing turns that off.
    @ObjCMethod("_keyViewRedirectionDisabled") final func keyViewRedirectionDisabled() -> Bool { false }
    /// The default button's cell: the button Return presses is its view's.
    @ObjCMethod("setDefaultButtonCell:") func setDefaultButtonCell(_ cell: NSObject?) {}

    /// AppKit's instance variables that Interface Builder reads and writes
    /// itself: the dragged types registered and the views last hit by the
    /// mouse buttons. The window keeps none of these in them; they are
    /// there to be nil rather than another variable's memory. Perry also
    /// keeps its separator styles and modal termination policy here.
    override public class var objCInstanceVariables: [ObjCInstanceVariable] {
        [ObjCInstanceVariable("_dragTypes", types: "@"),
         ObjCInstanceVariable("_lastLeftHit", types: "@"),
         ObjCInstanceVariable("_lastRightHit", types: "@"),
         ObjCInstanceVariable("_perryTitlebarSeparatorStyles", size: 1, alignment: 0, types: "C"),
         ObjCInstanceVariable("_perryAllowsTerminationWhenModal", size: 1, alignment: 0, types: "c")]
    }

    private var draggedTypes: NSObject?

    @ObjCMethod("registerForDraggedTypes:")
    func registerForDraggedTypes(_ types: NSObject?) { draggedTypes = types }

    @ObjCMethod("unregisterDraggedTypes")
    func unregisterDraggedTypes() { draggedTypes = nil }

    @ObjCMethod("registeredDraggedTypes")
    func registeredDraggedTypes() -> NSObject { draggedTypes ?? NSMutableArray.empty() }

    /// The content rectangle, in screen coordinates.
    var frame = CGRect(x: 0, y: 0, width: 640, height: 480)
    var styleMask: UInt = StyleMask.titled
    var title = ""
    private var miniTitle: String?
    private var bottomCornerRounded = true
    @ObjCMethod("setMiniwindowTitle:") func setMiniwindowTitle(_ title: String?) { miniTitle = title }
    @ObjCMethod("miniwindowTitle") func miniwindowTitle() -> String { miniTitle ?? title }
    @ObjCMethod("setBottomCornerRounded:") func setBottomCornerRounded(_ value: Bool) { bottomCornerRounded = value }
    @ObjCMethod("isBottomCornerRounded") func isBottomCornerRounded() -> Bool { bottomCornerRounded }
    @ObjCMethod("_hasActiveAppearanceIgnoringKeyFocus") func activeAppearance() -> Bool { isMainWindow() || isKeyWindow() }
    @ObjCMethod("_inLiveResize") func windowInLiveResize() -> Bool { inLiveResize() }
    /// Shown under the title in a unified toolbar on macOS; kept.
    var subtitle = ""
    var identifier: String?
    /// The class that restores the window at launch: kept, as windows aren't restored.
    var restorationClass: UnsafeMutableRawPointer?
    var representedFilename = ""
    var representedURL: NSObject?
    var tabbingIdentifier = ""
    var tabbingMode = 0
    var titlebarAccessories: [NSViewController] = []
    /// Not retained.
    var delegateObject: UnsafeMutableRawPointer?
    var contentView: NSView?
    var visible = false
    private var autodisplay = true
    private var displayRequested = false
    var shouldDisplay: Bool { autodisplay || displayRequested }
    var windowNumber = 0
    var level = 0
    // A view can disappear while it is first responder, as when VLC replaces
    // its video output. The window resumes handling events in that case.
    private let firstResponderReference = WeakObject()
    var firstResponderObject: UnsafeMutableRawPointer? {
        get { firstResponderReference.object ?? objcObject }
        set { firstResponderReference.object = newValue == objcObject ? nil : newValue }
    }
    var initialFirstResponder: NSObject?
    private var automaticallyRecalculatesKeyViewLoop = false
    nonisolated(unsafe) private static var selectionDirections: [Int: Int] = [:]
    var flushDisabled = 0
    var acceptsMouseMovedEvents = false
    private var oneShot = false
    private var mouseConfinementRect = CGRect.zero
    var ignoresMouseEvents = false
    var collectionBehavior: UInt = 0
    var releasedWhenClosed = true
    var minSize = CGSize.zero
    var maxSize = CGSize(width: 100_000, height: 100_000)
    var backgroundColor: NSObject?
    var alphaValue: CGFloat = 1
    var opaque = true
    var hasShadow = true
    var shadowStyle: UInt = 0
    var miniaturized = false
    var appearance: NSObject?
    private let appearanceSourceReference = WeakObject()
    /// Not retained.
    var windowControllerObject: UnsafeMutableRawPointer?
    var sdlWindow: SDLWindow?
    var sdlID: UInt32 = 0
    var renderer: SDLRenderer?
    private var roundedTop = CGSize.zero
    private var roundedBottom = CGSize.zero
    /// The pixels a point has on the display, which the window is drawn at.
    var displayScale: CGFloat = 1
    /// What apps are told it is: see SDLSession.Display.backingScale.
    var backingScale: CGFloat { min(displayScale, 2) }
    /// The view that took the last mouse-down, which gets its drags and up.
    var mouseDownView: NSView?
    var excludedFromWindowsMenu = false
    var contentViewControllerObject: NSViewController?
    var frameAutosaveName = ""
    var toolbar: NSToolbar?
    /// The pill at the title bar's right that shows or hides the toolbar:
    /// kept, as the window's chrome is drawn by the desktop.
    var showsToolbarButton = true
    var dumpedViews = false
    /// The background color the root layer has.
    var drawnBackground: NSColor?
    /// With a toolbar, the view holding it above the content view; a
    /// popover's, which draws its shape around the content view.
    var frameView: NSView?
    /// What a popover's frame view leaves on every side of the content view.
    var popoverMargin: CGFloat { 0 }
    /// The window a popover belongs to, which its SDL window is a popup of.
    var popoverParent: NSWindow? { nil }
    /// Whether the SDL window is a popup, placed from its parent's corner.
    private(set) var isPopup = false
    var toolbarView: ToolbarView?
    /// With the main menu shown in the window: the strip over the toolbar's.
    var menuBarView: MenuBarView?
    private var tabBarView: WindowTabBar?
    var group: NSWindowTabGroup?

    func tabTitleChanged() { group?.selected?.tabBarView?.setNeedsDisplay(true) }
    /// The height of the strips above the content view: the window is that
    /// much taller than the content view, which keeps its size.
    var appliedChrome: CGFloat = 0
    private(set) var toolbarOverlay: CGFloat = 0
    /// The part of it that is the menu strip.
    private var appliedMenuStrip: CGFloat = 0
    /// The view -enterFullScreenMode:withOptions: put in full screen.
    var fullScreenView: NSView?
    /// The outer frame, including any menu strip, before entering full screen.
    private var windowedFrame: CGRect?
    nonisolated(unsafe) private static var framesBeforeZoom: [Int: CGRect] = [:]

    /// The view at the root of the window's views.
    var rootView: NSView? { frameView ?? contentView }
    var toolbarHeight: CGFloat { appliedChrome }

    @ObjCMethod("init")
    public required init() {
        super.init()
        setUp(contentRect: frame, styleMask: StyleMask.titled)
    }

    @ObjCMethod("initWithContentRect:styleMask:backing:defer:")
    public required init(contentRect: CGRect, styleMask: UInt, backing: UInt, defer: Bool) {
        super.init()
        setUp(contentRect: contentRect, styleMask: styleMask)
    }

    @ObjCMethod("initWithContentRect:styleMask:backing:defer:screen:")
    public required init(contentRect: CGRect, styleMask: UInt, backing: UInt, defer: Bool, screen: NSObject?) {
        super.init()
        setUp(contentRect: contentRect, styleMask: styleMask)
    }

    private func setUp(contentRect: CGRect, styleMask: UInt) {
        frame = contentRect
        self.styleMask = styleMask
        Windows.lastNumber += 1
        windowNumber = Windows.lastNumber
        displayScale = Screens.display.density
        firstResponderObject = objcObject
        let view = NSView(frame: CGRect(origin: .zero, size: contentRect.size))
        view.autoresizingMask = 2 | 16
        // Sent, as on a Mac, so a subclass that overrides -setContentView:
        // gets the first view: Itsycal's window puts its own frame view in
        // as the content view there, and the view given inside it.
        Send.void(objcObject, "setContentView:", view.objcObject)
        // Electron inspects the content view's parent before ordering
        // the window on screen, when the menu and toolbar are still absent.
        if styleMask & StyleMask.titled != 0, !(self is NSPanel), frameView == nil {
            installFrameView(NSView(frame: CGRect(origin: .zero, size: frame.size)))
        }
        Windows.all.append(self)
        Trace.log("window \(windowNumber) made, \(contentRect), style \(styleMask)")
    }

    deinit {
        Self.framesBeforeZoom[windowNumber] = nil
        destroySDLWindow()
    }

    static func wrap(_ object: UnsafeMutableRawPointer) -> NSWindow { NSWindow.objCInstance(object, ownership: .retain) }

    // MARK: Content

    @ObjCMethod("contentView") func windowContentView() -> NSView? { contentView }
    @ObjCMethod("_borderView") func borderView() -> NSView? { frameView }

    @ObjCMethod("setContentView:")
    func setContentView(_ view: NSView?) {
        if let old = contentView, old !== view, let frameView, old.superview === frameView {
            // Out of the frame view too, where it would go on lying over the
            // new one and taking its clicks.
            old.removeFromSuperview()
            old.nextResponderObject = nil
        } else if let old = contentView, old !== view {
            old.willMoveToWindowTree(nil)
            old.layer.map { CALayer(objcObject: $0.objcObject, ownership: .retain).removeFromSuperlayer() }
            old.setWindowTree(nil)
            old.nextResponderObject = nil
            old.didMoveToWindowTree()
        }
        guard let view else {
            contentView = nil
            return
        }
        installContentView(view)
    }

    private func installContentView(_ view: NSView) {
        view.removeFromSuperview()
        if let frameView {
            // Under the toolbar, in the frame view.
            contentView = view
            frameView.addSubview(view, positioned: -1, relativeTo: nil)
            view.autoresizingMask = 2 | 16
            Send.void(view.objcObject, "setFrame:", rect: CGRect(x: 0, y: 0, width: frame.width, height: frame.height - toolbarHeight)
                .insetBy(dx: popoverMargin, dy: popoverMargin))
            view.nextResponderObject = objcObject
            Windows.layersChanged()
            return
        }
        view.willMoveToWindowTree(objcObject)
        contentView = view
        view.nextResponderObject = objcObject
        view.setWindowTree(objcObject)
        view.ensureLayer()
        Send.void(view.objcObject, "setFrame:", rect: CGRect(origin: .zero, size: frame.size))
        view.updateLayerGeometry()
        view.didMoveToWindowTree()
        Windows.layersChanged()
    }

    // MARK: Toolbar

    @ObjCMethod("toolbar") func windowToolbar() -> NSToolbar? { toolbar }

    @ObjCMethod("setToolbar:")
    func setToolbar(_ value: NSToolbar?) {
        toolbar?.setOwningWindow(nil)
        toolbar = value
        value?.setOwningWindow(self)
        toolbarChanged()
    }

    @ObjCMethod("showsToolbarButton") func windowShowsToolbarButton() -> Bool { showsToolbarButton }
    @ObjCMethod("setShowsToolbarButton:") func setShowsToolbarButton(_ value: Bool) { showsToolbarButton = value }

    @ObjCMethod("toggleToolbarShown:")
    func toggleToolbarShown(_ sender: NSObject?) {
        guard let toolbar else { return }
        toolbar.visible.toggle()
        toolbarChanged()
    }

    @ObjCMethod("runToolbarCustomizationPalette:") func runToolbarCustomizationPalette(_ sender: NSObject?) {}
    @ObjCMethod("toolbarStyle") func toolbarStyle() -> Int { 0 }
    @ObjCMethod("setToolbarStyle:") func setToolbarStyle(_ style: Int) {}

    @ObjCMethod("windowTitlebarLayoutDirection")
    func windowTitlebarLayoutDirection() -> Int {
        let app = NSApplication.sharedApplication(NSApplication.objCClass)
        return Send.integer(app?.objcObject, "userInterfaceLayoutDirection")
    }

    enum TitlebarSeparatorStyle: Int {
        case automatic, none, line, shadow
    }

    private static let titlebarSeparatorOffset = ObjCRuntime.ivarOffset(NSWindow.objCClass, "_perryTitlebarSeparatorStyles")!

    private final var titlebarSeparatorStyles: UInt8 {
        get { objcObject.load(fromByteOffset: Self.titlebarSeparatorOffset, as: UInt8.self) }
        set { objcObject.storeBytes(of: newValue, toByteOffset: Self.titlebarSeparatorOffset, as: UInt8.self) }
    }

    @ObjCMethod("titlebarSeparatorStyle")
    final func titlebarSeparatorStyle() -> Int { Int(titlebarSeparatorStyles & 3) }

    @ObjCMethod("setTitlebarSeparatorStyle:")
    final func setTitlebarSeparatorStyle(_ style: Int) {
        setSeparatorStyle(style, shift: 0)
    }

    @ObjCMethod("contentTitlebarSeparatorStyle")
    final func contentTitlebarSeparatorStyle() -> Int { Int(titlebarSeparatorStyles >> 2 & 3) }

    @ObjCMethod("setContentTitlebarSeparatorStyle:")
    final func setContentTitlebarSeparatorStyle(_ style: Int) {
        setSeparatorStyle(style, shift: 2)
    }

    private final func setSeparatorStyle(_ style: Int, shift: Int) {
        let mask = UInt8(3) << shift
        let value = (titlebarSeparatorStyles & ~mask) | (UInt8(style & 3) << shift)
        guard value != titlebarSeparatorStyles else { return }
        titlebarSeparatorStyles = value
        toolbarView?.setNeedsDisplay(true)
    }

    func toolbarChanged() { chromeChanged() }

    /// A full-size content view extends under the toolbar. Installing it
    /// changes the layout rect without resizing the window or its content.
    func chromeChanged(preservingFrame: Bool = false) {
        guard popoverMargin == 0 else { return }
        // The desktop menu first takes space at orderFront. Adding a toolbar
        // while loading a hidden window must not trigger a menu resize.
        let wantsMenu = (visible || menuBarView != nil) && MenuBar.shows(in: self)
        let wantsToolbar = toolbar?.visible == true
        let wantsTabs = group?.isTabBarVisible() == true
        if wantsMenu || wantsToolbar || wantsTabs, frameView == nil, contentView != nil {
            installFrameView(NSView(frame: CGRect(origin: .zero, size: frame.size)))
        }
        guard let root = frameView else { return }
        let toolbarHeight = ToolbarView.height(for: toolbar)
        if wantsToolbar, toolbarView == nil {
            let bar = ToolbarView(frame: CGRect(x: 0, y: frame.height, width: frame.width, height: toolbarHeight))
            bar.autoresizingMask = 2 | 8
            toolbarView = bar
            root.addSubview(bar)
        }
        if wantsMenu, menuBarView == nil {
            let bar = MenuBarView(frame: CGRect(x: 0, y: frame.height, width: frame.width, height: MenuBarView.height))
            bar.autoresizingMask = 2 | 8
            menuBarView = bar
            root.addSubview(bar)
        }
        if wantsTabs, tabBarView == nil {
            let bar = WindowTabBar(frame: CGRect(x: 0, y: frame.height, width: frame.width, height: WindowTabBar.height))
            bar.autoresizingMask = 2 | 8
            tabBarView = bar
            root.addSubview(bar)
        }
        tabBarView?.setHidden(!wantsTabs)
        toolbarView?.setHidden(!wantsToolbar)
        menuBarView?.setHidden(!wantsMenu)
        let toolbarStrip = wantsToolbar ? toolbarHeight : 0
        let menuStrip = wantsMenu ? MenuBarView.height : 0
        let tabStrip = wantsTabs ? WindowTabBar.height : 0
        let previousOverlay = toolbarOverlay
        toolbarOverlay = styleMask & StyleMask.fullSizeContentView != 0 ? toolbarStrip : 0
        let delta = toolbarStrip - toolbarOverlay + menuStrip + tabStrip - appliedChrome
        if delta != 0 {
            appliedChrome += delta
            // The strips take their room downward, the window's top edge
            // staying. Where a program isn't told its windows' places
            // (Wayland), the menu strip takes its room upward instead, as a
            // title bar does: the content stays at the origin the program
            // gave the window, which it goes on counting from.
            let lowered = PointerWindow.placesUnknown ? delta - (menuStrip - appliedMenuStrip) : delta
            appliedMenuStrip = menuStrip
            // SDL owns the outer frame during a full-screen transition.
            // Hiding the menu gives its strip to the content inside that frame.
            if !preservingFrame {
                // The content view doesn't grow with the window even for the
                // moment: a delegate that lays it out in -windowDidResize: reads
                // its height (NetNewsWire's Subscribe window).
                let content = contentView
                let mask = content?.autoresizingMask ?? 0
                content?.autoresizingMask = 0
                place(CGRect(x: frame.minX, y: frame.minY - lowered, width: frame.width, height: frame.height + delta))
                content?.autoresizingMask = mask
            }
        }
        let contentHeight = frame.height - appliedChrome
        contentView?.setFrame(CGRect(x: 0, y: 0, width: frame.width, height: contentHeight))
        // A full-size content view keeps its frame when the toolbar
        // appears or disappears, so the scroll views get no resize.
        if previousOverlay != toolbarOverlay, let contentView {
            func updateInsets(_ view: NSView) {
                if let scroll = view.as(NSScrollView.self) {
                    scroll.updateToolbarInset()
                } else {
                    for child in view.subviews { updateInsets(child) }
                }
            }
            updateInsets(contentView)
        }
        let toolbarY = contentHeight - toolbarOverlay
        toolbarView?.setFrame(CGRect(x: 0, y: toolbarY, width: frame.width, height: toolbarHeight))
        tabBarView?.setFrame(CGRect(x: 0, y: toolbarY + toolbarStrip, width: frame.width, height: WindowTabBar.height))
        tabBarView?.setNeedsDisplay(true)
        menuBarView?.setFrame(CGRect(x: 0, y: toolbarY + toolbarStrip + tabStrip, width: frame.width, height: MenuBarView.height))
        toolbarView?.toolbarObject = toolbar?.objcObject
        toolbarView?.arrange()
        menuBarView?.setNeedsDisplay(true)
        root.setNeedsDisplay(true)
        Windows.layersChanged()
    }

    /// Whether a point in the window is in the menu bar it carries: Carbon's
    /// FindWindow has that in the menu bar, not in the window.
    @ObjCMethod("_perryMenuBarContainsPoint:")
    final func menuBarContains(_ point: CGPoint) -> Bool {
        guard let menuBarView, !menuBarView.hidden else { return false }
        return menuBarView.frame.contains(point)
    }

    /// Puts the content view in a view of the window's own.
    func installFrameView(_ root: NSView) {
        guard let content = contentView else { return }
        root.autoresizingMask = 2 | 16
        // The content view leaves the root for the frame view.
        content.layer.map { CALayer(objcObject: $0.objcObject, ownership: .retain).removeFromSuperlayer() }
        content.setWindowTree(nil)
        frameView = root
        root.nextResponderObject = objcObject
        root.setWindowTree(objcObject)
        root.ensureLayer()
        root.updateLayerGeometry()
        root.addSubview(content, positioned: -1, relativeTo: nil)
        content.autoresizingMask = 2 | 16
        content.setFrame(root.bounds.insetBy(dx: popoverMargin, dy: popoverMargin))
        content.nextResponderObject = objcObject
        root.didMoveToWindowTree()
    }

    @ObjCMethod("contentViewController") func contentViewController() -> NSViewController? { contentViewControllerObject }

    /// The controller's view becomes the content view; the window takes
    /// the view's size.
    @ObjCMethod("setContentViewController:")
    func setContentViewController(_ controller: NSViewController?) {
        contentViewControllerObject = controller
        guard let controller, let view = controller.view() else { return }
        var size = view.frame.size
        if size.width > 0, size.height > 0 { size = CGSize(width: size.width + 2 * popoverMargin, height: size.height + 2 * popoverMargin) }
        if size.width > 0, size.height > 0, size != frame.size {
            place(CGRect(x: frame.minX, y: frame.maxY - size.height, width: size.width, height: size.height))
        }
        Send.void(objcObject, "setContentView:", view.objcObject)
        view.nextResponderObject = controller.objcObject
        controller.nextResponderObject = objcObject
        if visible {
            Send.void(controller.objcObject, "viewWillAppear")
            Send.void(controller.objcObject, "viewDidAppear")
        }
    }
    /// A titled, closable, miniaturizable and resizable window of the
    /// receiving class, the size of the controller's view, with the
    /// controller as its content view controller and its title.
    @ObjCClassMethod("windowWithContentViewController:")
    static func window(_ cls: ObjCClass, contentViewController controller: NSViewController?) -> NSObject? {
        guard let allocated = Send.object(cls.pointer, "alloc") else { return nil }
        let size = controller?.view()?.frame.size ?? .zero
        typealias Init = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, CGRect, UInt, UInt, Bool) -> UnsafeMutableRawPointer?
        guard let made = unsafeBitCast(ObjCRuntime.msgSend, to: Init.self)(allocated, ObjCRuntime.selector("initWithContentRect:styleMask:backing:defer:"),
                                                                           CGRect(origin: .zero, size: size), 15, 2, false) else { return nil }
        let window = NSObject(objcObject: made, ownership: .adopt)
        Send.void(made, "setContentViewController:", controller?.objcObject)
        if let title = Send.object(controller?.objcObject, "title") { Send.void(made, "setTitle:", title) }
        return window
    }

    private var localUndoManager: NSObject?

    @ObjCMethod("undoManager")
    override func undoManager() -> NSObject? {
        if Send.responds(delegateObject, "windowWillReturnUndoManager:"),
           let manager = Send.object(delegateObject, "windowWillReturnUndoManager:", objcObject) {
            return NSObject(manager)
        }
        if let document = windowDocument(), Send.responds(document.objcObject, "undoManager") {
            return Send.object(document.objcObject, "undoManager").map(NSObject.init)
        }
        if localUndoManager == nil,
           let manager = Send.object(Send.object(ObjCRuntime.classObject("NSUndoManager"), "alloc"), "init") {
            localUndoManager = NSObject(objcObject: manager, ownership: .adopt)
        }
        return localUndoManager
    }

    /// A utility window may have no controller or one without a document.
    @ObjCMethod("document")
    func windowDocument() -> NSObject? {
        guard Send.responds(windowControllerObject, "document") else { return nil }
        return Send.object(windowControllerObject, "document").map(NSObject.init)
    }

    @ObjCMethod("windowController") func windowController() -> NSObject? { windowControllerObject.map(NSObject.init) }
    @ObjCMethod("setWindowController:") func setWindowController(_ controller: NSObject?) { windowControllerObject = controller?.objcObject }

    // MARK: Geometry

    @ObjCMethod("frame") func windowFrame() -> CGRect { frame }
    @ObjCMethod("contentLayoutRect")
    func contentLayoutRect() -> CGRect { CGRect(x: 0, y: 0, width: frame.width, height: max(0, frame.height - appliedChrome - toolbarOverlay)) }
    // The menu bar and toolbar are part of the frame, above the content;
    // the title bar is the desktop's, outside it.
    @ObjCMethod("contentRectForFrameRect:")
    func contentRect(forFrameRect rect: CGRect) -> CGRect {
        CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height - appliedChrome)
    }
    @ObjCMethod("frameRectForContentRect:")
    func frameRect(forContentRect rect: CGRect) -> CGRect {
        CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height + appliedChrome)
    }
    @ObjCClassMethod("contentRectForFrameRect:styleMask:")
    static func contentRect(forFrameRect rect: CGRect, styleMask: UInt) -> CGRect { rect }
    @ObjCClassMethod("frameRectForContentRect:styleMask:")
    static func frameRect(forContentRect rect: CGRect, styleMask: UInt) -> CGRect { rect }
    @ObjCClassMethod("minFrameWidthWithTitle:styleMask:")
    static func minFrameWidth(title: NSObject?, styleMask: UInt) -> CGFloat { 100 }

    @ObjCMethod("setFrame:display:") func setFrame(_ rect: CGRect, display: Bool) { place(rect) }
    @ObjCMethod("setFrame:display:animate:") func setFrame(_ rect: CGRect, display: Bool, animate: Bool) { place(rect) }
    @ObjCMethod("setFrameOrigin:") func setFrameOrigin(_ origin: CGPoint) { place(CGRect(origin: origin, size: frame.size)) }
    @ObjCMethod("setFrameTopLeftPoint:")
    func setFrameTopLeftPoint(_ point: CGPoint) { place(CGRect(x: point.x, y: point.y - frame.height, width: frame.width, height: frame.height)) }
    @ObjCMethod("setContentSize:")
    func setContentSize(_ size: CGSize) {
        let height = size.height + appliedChrome
        place(CGRect(x: frame.minX, y: frame.maxY - height, width: size.width, height: height))
    }

    @ObjCMethod("postEvent:atStart:")
    func postEvent(_ event: NSEvent?, atStart: Bool) { App.shared?.postEvent(event, atStart: atStart) }
    @ObjCMethod("cascadeTopLeftFromPoint:")
    func cascadeTopLeft(from point: CGPoint) -> CGPoint {
        var origin = point
        if point == .zero {
            let visible = screen()?.visibleFrame() ?? Screens.flip(Screens.display.usable)
            origin = CGPoint(x: visible.minX, y: visible.maxY)
        }
        setFrameTopLeftPoint(origin)
        // Callers may iterate over occupied positions before placing the next window.
        return CGPoint(x: origin.x + 29, y: origin.y - 29)
    }

    @ObjCMethod("constrainFrameRect:toScreen:")
    func constrainFrame(_ rect: CGRect, to screen: NSScreen?) -> CGRect {
        let visible = screen?.visibleFrame() ?? Screens.flip(Screens.display.usable)
        var constrained = rect
        if styleMask & StyleMask.resizable != 0 {
            constrained.size.height = min(rect.height, visible.height)
        }
        let top = min(max(rect.maxY, visible.minY + constrained.height), visible.maxY)
        constrained.origin.y = top - constrained.height
        return constrained
    }

    private func frameForScreen(_ rect: CGRect) -> CGRect {
        guard styleMask & StyleMask.titled != 0, styleMask & StyleMask.fullScreen == 0 else { return rect }
        typealias Constrain = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, CGRect, UnsafeMutableRawPointer?) -> CGRect
        return unsafeBitCast(ObjCRuntime.msgSend(returning: CGRect.self), to: Constrain.self)(
            objcObject, ObjCRuntime.selector("constrainFrameRect:toScreen:"), rect, NSScreen.mainScreen()?.objcObject)
    }

    /// Centered a little above the middle of the screen, as AppKit puts it.
    @ObjCMethod("center")
    func center() {
        let screen = Screens.flip(Screens.display.usable)
        place(CGRect(x: (screen.minX + (screen.width - frame.width) / 2).rounded(),
                     y: (screen.minY + (screen.height - frame.height) * 2 / 3).rounded(), width: frame.width, height: frame.height))
    }

    /// Moves and resizes the window, its SDL window and its content view.
    func place(_ proposed: CGRect) {
        let old = frame
        let rect = sdlWindow != nil && proposed.size != old.size ? frameForScreen(proposed) : proposed
        frame = rect
        if let sdlWindow {
            let coordinates = SDLSession.coordinateScale
            if rect.size != old.size { sdlWindow.size = (Int((rect.width * coordinates).rounded()), Int((rect.height * coordinates).rounded())) }
            if rect.origin != old.origin {
                let top = sdlPlace(rect)
                try? sdlWindow.setPosition(x: Int32((top.minX * coordinates).rounded()), y: Int32((top.minY * coordinates).rounded()))
            }
        }
        if rect.size != old.size { contentResized() }
        if rect.origin != old.origin { notify("windowDidMove:", Constants.NSWindowDidMoveNotification) }
    }

    /// Where SDL has a window: from the screen's top left, or from its
    /// parent's for a popup, which Wayland places by nothing else.
    private func sdlPlace(_ rect: CGRect) -> CGRect {
        let top = Screens.flip(rect)
        guard isPopup, let parent = popoverParent else { return top }
        let origin = Screens.flip(parent.frame).origin
        return CGRect(x: top.minX - origin.x, y: top.minY - origin.y, width: top.width, height: top.height)
    }

    /// The content view takes the frame's size.
    func contentResized() {
        if mouseConfinementRect != .zero { applyMouseConfinement() }
        if let root = rootView { Send.void(root.objcObject, "setFrameSize:", size: frame.size) }
        if hasRoundedShape { Dispatch.onMainAndWait { self.applyRoundedShape() } }
        notify("windowDidResize:", Constants.NSWindowDidResizeNotification)
        Windows.layersChanged()
    }

    @ObjCMethod("minSize") func windowMinSize() -> CGSize { minSize }
    @ObjCMethod("setMinSize:") func setMinSize(_ size: CGSize) { minSize = size }
    @ObjCMethod("maxSize") func windowMaxSize() -> CGSize { maxSize }
    @ObjCMethod("setMaxSize:") func setMaxSize(_ size: CGSize) { maxSize = size }
    @ObjCMethod("setContentMinSize:") func setContentMinSize(_ size: CGSize) {
        minSize = size
        if let sdlWindow {
            let coordinates = SDLSession.coordinateScale
            sdlWindow.setMinimumSize(width: Int32(size.width * coordinates), height: Int32(size.height * coordinates))
        }
    }
    @ObjCMethod("setContentMaxSize:") func setContentMaxSize(_ size: CGSize) { maxSize = size }
    @ObjCMethod("contentMinSize") func contentMinSize() -> CGSize { minSize }
    @ObjCMethod("contentMaxSize") func contentMaxSize() -> CGSize { maxSize }
    @ObjCMethod("setContentAspectRatio:") func setContentAspectRatio(_ ratio: CGSize) {}
    @ObjCMethod("setAspectRatio:") func setAspectRatio(_ ratio: CGSize) {}
    @ObjCMethod("setResizeIncrements:") func setResizeIncrements(_ increments: CGSize) {}

    @ObjCMethod("screen") func screen() -> NSScreen? { NSScreen.mainScreen() }
    @ObjCMethod("deepestScreen") func deepestScreen() -> NSScreen? { NSScreen.mainScreen() }
    // Modern AppKit always uses NSBackingStoreBuffered, including when
    // a client requests one of the deprecated backing store types.
    @ObjCMethod("backingType") func backingType() -> UInt { 2 }
    @ObjCMethod("setBackingType:") func setBackingType(_ type: UInt) {}
    @ObjCMethod("backingScaleFactor") func backingScaleFactor() -> CGFloat { backingScale }
    /// Mac OS X 10.4 to 10.6's resolution independence, which no release
    /// turned on: points are pixels. Chess scales its OpenGL viewport by it.
    @ObjCMethod("userSpaceScaleFactor") func userSpaceScaleFactor() -> CGFloat { 1 }
    // Perry tracks only its own windows, all on a single desktop.
    // Follow NSApplication.orderedWindows, omitting ordered-out windows.
    @ObjCClassMethod("windowNumbersWithOptions:")
    static func windowNumbers(withOptions options: UInt) -> NSObject {
        NSMutableArray.of(Windows.all.reversed().filter { $0.isVisible() }.map { NSNumber.make(integer: $0.windowNumber) })
    }

    @ObjCClassMethod("windowNumberAtPoint:belowWindowWithWindowNumber:")
    static func windowNumber(at point: CGPoint, below number: Int) -> Int {
        let windows = Windows.all[...]
        let limit = number > 0 ? windows.firstIndex { $0.windowNumber == number && $0.isVisible() } : nil
        return windows[..<(limit ?? windows.endIndex)].reversed().first {
            $0.isVisible() && $0.frame.contains(point)
        }?.windowNumber ?? 0
    }

    @ObjCMethod("windowNumber") func windowWindowNumber() -> Int { windowNumber }
    @ObjCMethod("deviceDescription") func deviceDescription() -> NSObject { NSScreen.mainScreen()?.deviceDescription() ?? NSMutableDictionary.empty() }

    // MARK: Conversion

    @ObjCMethod("convertPointFromScreen:")
    func convertPoint(fromScreen point: CGPoint) -> CGPoint { CGPoint(x: point.x - frame.minX, y: point.y - frame.minY) }
    @ObjCMethod("convertPointToScreen:")
    func convertPoint(toScreen point: CGPoint) -> CGPoint { CGPoint(x: point.x + frame.minX, y: point.y + frame.minY) }
    @ObjCMethod("convertBaseToScreen:")
    func convertBase(toScreen point: CGPoint) -> CGPoint { convertPoint(toScreen: point) }
    @ObjCMethod("convertScreenToBase:")
    func convertScreen(toBase point: CGPoint) -> CGPoint { convertPoint(fromScreen: point) }
    @ObjCMethod("convertRectFromScreen:")
    func convertRect(fromScreen rect: CGRect) -> CGRect { CGRect(origin: convertPoint(fromScreen: rect.origin), size: rect.size) }
    @ObjCMethod("convertRectToScreen:")
    func convertRect(toScreen rect: CGRect) -> CGRect { CGRect(origin: convertPoint(toScreen: rect.origin), size: rect.size) }
    @ObjCMethod("convertRectToBacking:") func convertRectToBacking(_ rect: CGRect) -> CGRect { Backing.scale(rect, by: backingScale) }
    @ObjCMethod("convertRectFromBacking:") func convertRectFromBacking(_ rect: CGRect) -> CGRect { Backing.scale(rect, by: 1 / backingScale) }
    @ObjCMethod("convertPointToBacking:") func convertPointToBacking(_ point: CGPoint) -> CGPoint { Backing.scale(point, by: backingScale) }
    @ObjCMethod("convertPointFromBacking:") func convertPointFromBacking(_ point: CGPoint) -> CGPoint { Backing.scale(point, by: 1 / backingScale) }
    @ObjCMethod("backingAlignedRect:options:")
    func backingAlignedRect(_ rect: CGRect, options: UInt64) -> CGRect { Backing.aligned(rect, scale: backingScale) }

    /// The mouse in the window's base coordinates.
    /// The event the application is handling, which a window gives too.
    @ObjCMethod("currentEvent") func windowCurrentEvent() -> NSEvent? { App.shared?.currentEvent }

    @ObjCMethod("mouseLocationOutsideOfEventStream")
    func mouseLocationOutsideOfEventStream() -> CGPoint { convertPoint(fromScreen: NSEvent.mouseLocation()) }

    // MARK: Appearance

    @ObjCMethod("title") func windowTitle() -> String { title }
    @ObjCMethod("setTitle:")
    func setTitle(_ title: String?) {
        self.title = title ?? ""
        tabTitleChanged()
        if let sdlWindow { sdlWindow.title = self.title }
    }
    @ObjCMethod("setTitleWithRepresentedFilename:") func setTitle(representedFilename name: String?) { setTitle(name) }
    @ObjCMethod("subtitle") func windowSubtitle() -> String { subtitle }
    @ObjCMethod("setSubtitle:") func setSubtitle(_ subtitle: String?) { self.subtitle = subtitle ?? "" }
    @ObjCMethod("identifier") func windowIdentifier() -> String? { identifier }
    @ObjCMethod("setIdentifier:") func setIdentifier(_ identifier: String?) { self.identifier = identifier }
    @ObjCMethod("styleMask") func windowStyleMask() -> UInt { styleMask }
    @ObjCMethod("isResizable") final func isResizable() -> Bool { styleMask & StyleMask.resizable != 0 }
    @ObjCMethod("isClosable") final func isClosable() -> Bool { styleMask & StyleMask.closable != 0 }
    @ObjCMethod("isMiniaturizable") final func isMiniaturizable() -> Bool { styleMask & StyleMask.miniaturizable != 0 }
    @ObjCMethod("setStyleMask:")
    func setStyleMask(_ mask: UInt) {
        let changed = styleMask ^ mask
        styleMask = mask
        if changed & StyleMask.fullSizeContentView != 0, toolbar != nil { chromeChanged() }
        if let sdlWindow { try? sdlWindow.setResizable(mask & StyleMask.resizable != 0) }
    }
    @ObjCMethod("level") func windowLevel() -> Int { level }
    @ObjCMethod("setLevel:") func setLevel(_ level: Int) { self.level = level }
    @ObjCMethod("isOpaque") func isOpaque() -> Bool { opaque }
    @ObjCMethod("setOpaque:") func setOpaque(_ opaque: Bool) {
        self.opaque = opaque
        seeThroughChanged()
    }
    /// The color set, or the one a window has until then: never nil, and a
    /// view that fills itself with it (Xcode's coloured boxes) sets it.
    @ObjCMethod("backgroundColor") func windowBackgroundColor() -> NSObject? { backgroundColor ?? NSColor.windowBackgroundColor() }
    @ObjCMethod("setBackgroundColor:") func setBackgroundColor(_ color: NSObject?) {
        backgroundColor = color
        seeThroughChanged()
    }
    @ObjCMethod("alphaValue") func windowAlphaValue() -> CGFloat { alphaValue }
    /// A window at alpha 0 is ordered in but not seen, as AppKit's is:
    /// VLC's fullscreen controls wait so for their fade in. Above 0 its SDL
    /// window is shown, at the alpha as its opacity.
    @ObjCMethod("setAlphaValue:")
    func setAlphaValue(_ alpha: CGFloat) {
        let wasSeen = alphaValue > 0
        alphaValue = alpha
        guard visible else { return }
        if alpha > 0 {
            if !wasSeen { show() }
            if let sdlWindow { _ = SDL_SetWindowOpacity(sdlWindow.unsafePointer, Float(min(alpha, 1))) }
        } else if wasSeen, let sdlWindow {
            try? sdlWindow.hide()
        }
    }
    @ObjCMethod("hasShadow") func windowHasShadow() -> Bool { hasShadow }
    @ObjCMethod("setHasShadow:") func setHasShadow(_ value: Bool) { hasShadow = value }
    /// Private, but iTunes sets it on its main window, and gives the window up
    /// if that raises. It keeps any value and leaves hasShadow alone.
    @ObjCMethod("shadowStyle") func windowShadowStyle() -> UInt { shadowStyle }
    @ObjCMethod("setShadowStyle:") func setShadowStyle(_ value: UInt) { shadowStyle = value }
    /// SDL has no separate content shadow. Leave the window shadow intact.
    @ObjCMethod("_setContentHasShadow:") final func setContentHasShadow(_ value: Bool) { invalidateShadow() }
    @ObjCMethod("invalidateShadow") func invalidateShadow() { Windows.layersChanged() }
    @ObjCMethod("appearance") func windowAppearance() -> NSObject? { appearance }
    /// Its views that take the window's appearance hear that it changed,
    /// and everything draws again.
    @ObjCMethod("setAppearance:")
    func setAppearance(_ appearance: NSObject?) {
        guard appearance !== self.appearance else { return }
        self.appearance = appearance
        drawnBackground = nil
        rootView?.systemAppearanceChanged(inherited: true)
    }
    @ObjCMethod("appearanceSource") func appearanceSource() -> NSObject? {
        appearanceSourceReference.object.map(NSObject.init) ?? App.shared
    }

    @ObjCMethod("setAppearanceSource:")
    func setAppearanceSource(_ source: NSObject?) {
        let address = source?.objcObject == objcObject ? nil : source?.objcObject
        guard appearanceSourceReference.object != address else { return }
        appearanceSourceReference.object = address
        drawnBackground = nil
        rootView?.systemAppearanceChanged(inherited: appearance == nil)
    }

    @ObjCMethod("effectiveAppearance") func effectiveAppearance() -> NSObject? {
        if let appearance { return appearance }
        if let source = appearanceSourceReference.object {
            if let resolved = Send.object(source, "effectiveAppearance") { return NSObject(resolved) }
        }
        return App.shared?.effectiveAppearance() ?? NSAppearance.system
    }

    /// The desktop's appearance changed: the window's views that take it
    /// hear so, and every view and the background draw again, as the
    /// accent shows in every appearance.
    func systemAppearanceChanged() {
        drawnBackground = nil
        rootView?.systemAppearanceChanged(inherited: appearance == nil && App.shared?.appearance == nil)
    }
    @ObjCMethod("collectionBehavior") func windowCollectionBehavior() -> UInt { collectionBehavior }
    @ObjCMethod("setCollectionBehavior:") func setCollectionBehavior(_ behavior: UInt) { collectionBehavior = behavior }
    @ObjCMethod("isReleasedWhenClosed") func isReleasedWhenClosed() -> Bool { releasedWhenClosed }
    @ObjCMethod("setReleasedWhenClosed:") func setReleasedWhenClosed(_ value: Bool) { releasedWhenClosed = value }
    @ObjCMethod("isOneShot") func isOneShot() -> Bool { oneShot }
    @ObjCMethod("setOneShot:") func setOneShot(_ value: Bool) { oneShot = value }
    @ObjCMethod("mouseConfinementRect") func windowMouseConfinementRect() -> CGRect { mouseConfinementRect }
    @ObjCMethod("setMouseConfinementRect:")
    func setMouseConfinementRect(_ rect: CGRect) {
        mouseConfinementRect = rect
        applyMouseConfinement()
    }

    private func applyMouseConfinement() {
        guard let sdlWindow else { return }
        let rect = mouseConfinementRect
        let left = max(0, rect.minX), right = min(frame.width, rect.maxX)
        let bottom = max(0, rect.minY), top = min(frame.height, rect.maxY)
        guard right > left, top > bottom else {
            _ = SDL_SetWindowMouseRect(sdlWindow.unsafePointer, nil)
            return
        }
        // SDL counts down from the top of the window in native coordinates.
        let scale = SDLSession.coordinateScale
        var area = SDL_Rect(x: Int32((left * scale).rounded()), y: Int32(((frame.height - top) * scale).rounded()),
                            w: max(1, Int32(((right - left) * scale).rounded())), h: max(1, Int32(((top - bottom) * scale).rounded())))
        _ = SDL_SetWindowMouseRect(sdlWindow.unsafePointer, &area)
    }

    @ObjCMethod("acceptsMouseMovedEvents") func windowAcceptsMouseMovedEvents() -> Bool { acceptsMouseMovedEvents }
    @ObjCMethod("setAcceptsMouseMovedEvents:") func setAcceptsMouseMovedEvents(_ value: Bool) { acceptsMouseMovedEvents = value }
    @ObjCMethod("ignoresMouseEvents") func windowIgnoresMouseEvents() -> Bool { ignoresMouseEvents }
    @ObjCMethod("setIgnoresMouseEvents:") func setIgnoresMouseEvents(_ value: Bool) { ignoresMouseEvents = value }
    @ObjCMethod("isExcludedFromWindowsMenu") func isExcludedFromWindowsMenu() -> Bool { excludedFromWindowsMenu }
    @ObjCMethod("setExcludedFromWindowsMenu:") func setExcludedFromWindowsMenu(_ value: Bool) { excludedFromWindowsMenu = value }
    @ObjCClassMethod("standardWindowButton:forStyleMask:")
    static func standardWindowButton(_ button: UInt, styleMask: UInt) -> NSButton? {
        let titles = ["×", "−", "+", "≡", "▤", "⤢"]
        guard button < titles.count else { return nil }
        let control = NSButton(frame: CGRect(x: 0, y: 0, width: 16, height: 16))
        Send.void(control.objcObject, "setTitle:", titles[Int(button)].objCArgument())
        return control
    }
    // SDL draws the native decorations outside the content area. Keep the
    // title bar hierarchy separate so hiding it never hides the content.
    private var titleBarContainer: NSView?
    private var titleBarButtons: [UInt: NSButton] = [:]

    @ObjCMethod("standardWindowButton:")
    func standardWindowButton(_ button: UInt) -> NSButton? {
        guard styleMask & StyleMask.titled != 0, button <= 2 else { return nil }
        if let control = titleBarButtons[button] { return control }
        let bounds = CGRect(x: 0, y: 0, width: frame.width, height: 24)
        if titleBarContainer == nil {
            let container = NSView(frame: bounds)
            container.setWindowTree(objcObject)
            container.addSubview(NSView(frame: bounds))
            titleBarContainer = container
        }
        guard let bar = titleBarContainer?.subviews.first,
              let control = NSWindow.standardWindowButton(button, styleMask: styleMask) else { return nil }
        let index = Int(button)
        control.setFrame(CGRect(x: 6 + 20 * CGFloat(index), y: 4, width: 16, height: 16))
        control.setTarget(self)
        control.setAction(ObjCSelector(["performClose:", "miniaturize:", "zoom:"][index]))
        control.setEnabled(styleMask & [StyleMask.closable, StyleMask.miniaturizable, StyleMask.resizable][index] != 0)
        bar.addSubview(control)
        titleBarButtons[button] = control
        return control
    }
    /// NSWindowOcclusionState: visible 2.
    @ObjCMethod("occlusionState") func occlusionState() -> UInt { visible && !miniaturized ? 2 : 0 }
    @ObjCMethod("isOnActiveSpace") func isOnActiveSpace() -> Bool { true }
    @ObjCMethod("canHide") func canHide() -> Bool { true }
    @ObjCMethod("setCanHide:") func setCanHide(_ value: Bool) {}
    @ObjCMethod("hidesOnDeactivate") func hidesOnDeactivate() -> Bool { false }
    @ObjCMethod("setHidesOnDeactivate:") func setHidesOnDeactivate(_ value: Bool) {}
    @ObjCMethod("setMovable:") func setMovable(_ value: Bool) {}
    @ObjCMethod("setMovableByWindowBackground:") func setMovableByWindowBackground(_ value: Bool) {}
    @ObjCMethod("setRestorable:") func setRestorable(_ value: Bool) {}
    @ObjCMethod("isRestorable") func isRestorable() -> Bool { false }
    @ObjCMethod("restorationClass") func windowRestorationClass() -> UnsafeMutableRawPointer? { restorationClass }
    @ObjCMethod("setRestorationClass:") func setRestorationClass(_ cls: UnsafeMutableRawPointer?) { restorationClass = cls }
    @ObjCMethod("autorecalculatesKeyViewLoop")
    func autorecalculatesKeyViewLoop() -> Bool { automaticallyRecalculatesKeyViewLoop }

    @ObjCMethod("setAutorecalculatesKeyViewLoop:")
    func setAutorecalculatesKeyViewLoop(_ value: Bool) { automaticallyRecalculatesKeyViewLoop = value }

    /// Key traversal computes the key view loop from the current view tree.
    @ObjCMethod("recalculateKeyViewLoop") func recalculateKeyViewLoop() {}
    @ObjCMethod("tabbingMode") func tabbingModeValue() -> Int { tabbingMode }
    @ObjCMethod("setTabbingMode:") func setTabbingMode(_ mode: Int) { tabbingMode = mode }
    @ObjCMethod("tabbingIdentifier") func tabbingIdentifierValue() -> String { tabbingIdentifier }
    @ObjCMethod("setTabbingIdentifier:") func setTabbingIdentifier(_ value: String?) { tabbingIdentifier = value ?? "" }
    private lazy var windowTab: NSWindowTab = {
        let tab = NSWindowTab()
        tab.window = self
        return tab
    }()
    @ObjCMethod("tab") func tab() -> NSWindowTab { windowTab }

    /// Only explicit tab groups are supported.
    @ObjCClassMethod("allowsAutomaticWindowTabbing") static func allowsAutomaticWindowTabbing() -> Bool { false }
    @ObjCClassMethod("setAllowsAutomaticWindowTabbing:") static func setAllowsAutomaticWindowTabbing(_ value: Bool) {}
    @ObjCClassMethod("userTabbingPreference") static func userTabbingPreference() -> Int { 2 }
    @ObjCMethod("tabbedWindows") func tabbedWindows() -> NSObject? { group?.hasMultipleTabs == true ? group?.windows() : nil }
    @ObjCMethod("tabGroup") func tabGroup() -> NSWindowTabGroup {
        if let group { return group }
        let created = NSWindowTabGroup()
        created.start(with: self)
        return created
    }
    @ObjCMethod("toggleTabBar:") func toggleTabBar(_ sender: NSObject?) { tabGroup().toggleBar() }
    @ObjCMethod("moveTabToNewWindow:")
    func moveTabToNewWindow(_ sender: NSObject?) {
        guard let group, group.hasMultipleTabs else { return }
        let shown = group.selected?.visible == true
        group.remove(self)
        if shown { makeKeyAndOrderFront(nil) }
    }
    @ObjCMethod("addTabbedWindow:ordered:")
    func addTabbedWindow(_ other: NSWindow?, ordered ordering: Int) {
        guard let other, ordering != 0 else { return }
        tabGroup().insert(other, beside: self, above: ordering > 0)
    }
    @ObjCMethod("selectNextTab:") func selectNextTab(_ sender: NSObject?) { group?.step(1) }
    @ObjCMethod("selectPreviousTab:") func selectPreviousTab(_ sender: NSObject?) { group?.step(-1) }

    /// The file the window shows: its name is the title.
    @ObjCMethod("representedFilename") func representedFilenameValue() -> String { representedFilename }
    @ObjCMethod("setRepresentedFilename:") func setRepresentedFilename(_ value: String?) { representedFilename = value ?? "" }
    @ObjCMethod("representedURL") func representedURLValue() -> NSObject? { representedURL }
    @ObjCMethod("setRepresentedURL:") func setRepresentedURL(_ value: NSObject?) { representedURL = value }

    /// Views a controller adds to the titlebar; they show nowhere yet.
    @ObjCMethod("titlebarAccessoryViewControllers")
    func titlebarAccessoryViewControllers() -> NSObject? {
        NSMutableArray.of(titlebarAccessories)
    }
    @ObjCMethod("addTitlebarAccessoryViewController:")
    func addTitlebarAccessoryViewController(_ controller: NSViewController?) {
        guard let controller, !titlebarAccessories.contains(where: { $0 === controller }) else { return }
        titlebarAccessories.append(controller)
    }
    @ObjCMethod("insertTitlebarAccessoryViewController:atIndex:")
    func insertTitlebarAccessoryViewController(_ controller: NSViewController?, at index: Int) {
        guard let controller else { return }
        titlebarAccessories.insert(controller, at: max(0, min(index, titlebarAccessories.count)))
    }
    @ObjCMethod("removeTitlebarAccessoryViewControllerAtIndex:")
    func removeTitlebarAccessoryViewController(at index: Int) {
        if titlebarAccessories.indices.contains(index) { titlebarAccessories.remove(at: index) }
    }
    @ObjCMethod("setFrameAutosaveName:") func setFrameAutosaveName(_ name: String?) -> Bool { frameAutosaveName = name ?? ""; return true }
    @ObjCMethod("frameAutosaveName") func windowFrameAutosaveName() -> String { frameAutosaveName }
    @ObjCMethod("setFrameUsingName:") func setFrameUsingName(_ name: NSObject?) -> Bool { false }
    @ObjCMethod("setFrameUsingName:force:")
    func setFrameUsingName(_ name: NSObject?, force: Bool) -> Bool { setFrameUsingName(name) }
    @ObjCMethod("saveFrameUsingName:") func saveFrameUsingName(_ name: NSObject?) {}

    /// The frame as AppKit saves it: the window's origin and size, then the
    /// visible frame of its screen. The toolbar's height isn't in it, so a
    /// frame saved with the toolbar shown suits the window with it hidden.
    @ObjCMethod("stringWithSavedFrame")
    func stringWithSavedFrame() -> String {
        let screen = NSScreen.mainScreen()?.visibleFrame() ?? .zero
        return [frame.minX, frame.minY + appliedChrome, frame.width, frame.height - appliedChrome + savedTitleBar,
                screen.minX, screen.minY, screen.width, screen.height]
            .map { String(Int($0.rounded())) }.joined(separator: " ")
    }

    /// The title bar a saved frame counts, as a Mac's window frame has
    /// one; the frame here is the content's, the desktop drawing the title.
    private var savedTitleBar: CGFloat { styleMask & StyleMask.titled != 0 ? 22 : 0 }

    /// A frame from -stringWithSavedFrame; strings that aren't one change
    /// nothing. The window is taller than the saved frame by its toolbar,
    /// which the content view keeps clear of: Xcode 2 lays its project
    /// window's views out for the saved frame.
    @ObjCMethod("setFrameFromString:")
    func setFrame(from string: String?) {
        let numbers = (string ?? "").split(separator: " ").compactMap { Double($0).map { CGFloat($0) } }
        guard numbers.count >= 4, numbers[2] > 0, numbers[3] > 0 else { return }
        let height = max(1, numbers[3] - savedTitleBar)
        place(CGRect(x: numbers[0], y: numbers[1] - appliedChrome, width: numbers[2], height: height + appliedChrome))
    }
    @ObjCMethod("setTitleVisibility:") func setTitleVisibility(_ visibility: Int) {}
    @ObjCMethod("setTitlebarAppearsTransparent:") func setTitlebarAppearsTransparent(_ value: Bool) {}

    private var contentBorderThicknessByEdge: [UInt: CGFloat] = [:]
    private var manualContentBorderEdges: Set<UInt> = []
    private var hiddenContentSeparatorEdges: Set<UInt> = []

    @ObjCMethod("setContentBorderThickness:forEdge:")
    func setContentBorderThickness(_ thickness: CGFloat, forEdge edge: UInt) {
        contentBorderThicknessByEdge[edge] = max(0, thickness)
    }

    @ObjCMethod("contentBorderThicknessForEdge:")
    func contentBorderThickness(forEdge edge: UInt) -> CGFloat { contentBorderThicknessByEdge[edge] ?? 0 }

    @ObjCMethod("setAutorecalculatesContentBorderThickness:forEdge:")
    func setAutorecalculatesContentBorderThickness(_ value: Bool, forEdge edge: UInt) {
        if value { manualContentBorderEdges.remove(edge) } else { manualContentBorderEdges.insert(edge) }
    }

    @ObjCMethod("autorecalculatesContentBorderThicknessForEdge:")
    func autorecalculatesContentBorderThickness(forEdge edge: UInt) -> Bool { !manualContentBorderEdges.contains(edge) }

    @ObjCMethod("setShowsContentSeparator:forEdge:")
    func setShowsContentSeparator(_ value: Bool, forEdge edge: UInt) {
        if value { hiddenContentSeparatorEdges.remove(edge) } else { hiddenContentSeparatorEdges.insert(edge) }
    }

    @ObjCMethod("showsContentSeparatorForEdge:")
    func showsContentSeparator(forEdge edge: UInt) -> Bool { !hiddenContentSeparatorEdges.contains(edge) }

    @ObjCClassMethod("standardContentBorderThicknessForEdge:borderSize:styleMask:")
    static func standardContentBorderThickness(forEdge edge: UInt, borderSize: CGFloat, styleMask: UInt) -> CGFloat {
        max(0, borderSize)
    }

    // The desktop window manager handles resizing outside the content.
    @ObjCMethod("_growBoxRect") final func growBoxRect() -> CGRect { .zero }
    @ObjCMethod("showsResizeIndicator") final func showsResizeIndicator() -> Bool { false }
    @ObjCMethod("setShowsResizeIndicator:") func setShowsResizeIndicator(_ value: Bool) {}
    @ObjCMethod("setPreservesContentDuringLiveResize:") func setPreservesContentDuringLiveResize(_ value: Bool) {}
    private var toolTipsWhenInactive = false
    @ObjCMethod("allowsToolTipsWhenApplicationIsInactive")
    func allowsToolTipsWhenApplicationIsInactive() -> Bool { toolTipsWhenInactive }
    @ObjCMethod("setAllowsToolTipsWhenApplicationIsInactive:")
    func setAllowsToolTipsWhenApplicationIsInactive(_ value: Bool) { toolTipsWhenInactive = value }
    private var liveResizing = false
    @ObjCMethod("inLiveResize") func inLiveResize() -> Bool { liveResizing }

    /// Private: a program that sizes a window in steps itself (Xcode's
    /// preferences, as it changes pane) says so around them, and the
    /// window's views hear it as they do when a user drags its edge.
    @ObjCMethod("_startLiveResize")
    func startLiveResize() {
        guard !liveResizing else { return }
        liveResizing = true
        contentView?.startLiveResizeAsTopLevel()
    }

    @ObjCMethod("_endLiveResize")
    func endLiveResize() {
        guard liveResizing else { return }
        liveResizing = false
        contentView?.endLiveResizeAsTopLevel()
    }
    @ObjCMethod("setAnimationBehavior:") func setAnimationBehavior(_ behavior: Int) {}
    @ObjCMethod("setSharingType:") func setSharingType(_ type: UInt) {}
    @ObjCMethod("setColorSpace:") func setColorSpace(_ space: NSObject?) {}
    @ObjCMethod("colorSpace") func colorSpace() -> NSObject? { nil }
    private var documentEdited = false
    @ObjCMethod("isDocumentEdited") func isDocumentEdited() -> Bool { documentEdited }
    @ObjCMethod("setDocumentEdited:") func setDocumentEdited(_ value: Bool) { documentEdited = value }
    @ObjCMethod("setDepthLimit:") func setDepthLimit(_ limit: Int32) {}
    @ObjCMethod("setDisplaysWhenScreenProfileChanges:") func setDisplaysWhenScreenProfileChanges(_ value: Bool) {}
    @ObjCMethod("invalidateCursorRectsForView:") func invalidateCursorRects(for view: NSObject?) {}
    @ObjCMethod("resetCursorRects") func resetCursorRects() {}
    @ObjCMethod("disableCursorRects") func disableCursorRects() {}
    @ObjCMethod("enableCursorRects") func enableCursorRects() {}
    @ObjCMethod("attachedSheet") func attachedSheet() -> NSWindow? { Sheets.attached(to: self) }
    @ObjCMethod("_runningDocModal") func runningDocumentModal() -> Bool { attachedSheet() != nil }
    @ObjCMethod("sheets") func sheets() -> NSObject { NSMutableArray.of(Sheets.attached(to: self).map { [$0] } ?? []) }
    @ObjCMethod("sheetParent") func sheetParent() -> NSWindow? { Sheets.parent(of: self) }
    @ObjCMethod("isSheet") func isSheet() -> Bool { Sheets.parent(of: self) != nil }

    private static let allowsTerminationWhenModalOffset = ObjCRuntime.ivarOffset(NSWindow.objCClass, "_perryAllowsTerminationWhenModal")!

    @ObjCMethod("preventsApplicationTerminationWhenModal")
    final func preventsApplicationTerminationWhenModal() -> Bool {
        objcObject.load(fromByteOffset: Self.allowsTerminationWhenModalOffset, as: UInt8.self) == 0
    }

    @ObjCMethod("setPreventsApplicationTerminationWhenModal:")
    final func setPreventsApplicationTerminationWhenModal(_ prevents: Bool) {
        objcObject.storeBytes(of: UInt8(prevents ? 0 : 1), toByteOffset: Self.allowsTerminationWhenModalOffset, as: UInt8.self)
    }
    @ObjCMethod("parentWindow") func parentWindow() -> NSObject? { popoverParent }
    // A drawer keeps its parent window. Keep the reverse links weak.
    var attachedDrawers: [WeakObject] = []

    @ObjCMethod("drawers")
    func drawers() -> NSObject {
        attachedDrawers.removeAll { $0.object == nil }
        return NSMutableArray.of(attachedDrawers.compactMap { $0.object.map(NSObject.init) })
    }

    @ObjCMethod("childWindows") func childWindows() -> NSObject { NSMutableArray.empty() }
    @ObjCMethod("addChildWindow:ordered:") func addChildWindow(_ window: NSObject?, ordered: Int) {}
    @ObjCMethod("removeChildWindow:") func removeChildWindow(_ window: NSObject?) {}
    @ObjCMethod("graphicsContext") func graphicsContext() -> NSObject? { threadContext() }
    @ObjCMethod("_threadContext")
    func threadContext() -> NSGraphicsContext? { NSGraphicsContext.windowContext(for: self) }
    @ObjCMethod("_setWindowContextForCurrentThread:")
    func setWindowContextForCurrentThread(_ context: NSGraphicsContext?) {
        NSGraphicsContext.setWindowContext(context, for: self)
    }
    /// The Carbon window of this one, which a program draws into with AGL;
    /// nil without Carbon loaded.
    @ObjCMethod("windowRef")
    func windowRef() -> UnsafeMutableRawPointer? {
        typealias Make = @convention(c) (UnsafeMutableRawPointer, Int32, Int32, Int32, Int32, UInt8) -> UnsafeMutableRawPointer?
        let library = "/System/Library/Frameworks/Carbon.framework/Versions/A/Carbon"
        guard let symbol = Symbols.symbol(library, "_PerryCarbonWindowForNSWindow") else { return nil }
        let content = contentView?.frame.size ?? frame.size
        return unsafeBitCast(symbol, to: Make.self)(objcObject, Int32(frame.minX), Int32(frame.minY),
                                                   Int32(content.width), Int32(content.height), isVisible() ? 1 : 0)
    }

    /// A sheet is shown as a window of its own, over the top of this one;
    /// its handler hears it ended when it does, after it is put away.
    @ObjCMethod("beginSheet:completionHandler:")
    func beginSheet(_ sheet: NSWindow?, completionHandler: ObjCBlock?) {
        guard let sheet else { return }
        Sheets.begin(sheet, on: self, ending: .handler(completionHandler))
    }
    @ObjCMethod("beginCriticalSheet:completionHandler:")
    func beginCriticalSheet(_ sheet: NSWindow?, completionHandler: ObjCBlock?) { beginSheet(sheet, completionHandler: completionHandler) }
    @ObjCMethod("endSheet:") func endSheet(_ sheet: NSWindow?) { endSheet(sheet, returnCode: 0) }   // NSModalResponseStop
    @ObjCMethod("endSheet:returnCode:") func endSheet(_ sheet: NSWindow?, returnCode: Int) { sheet.map { Sheets.end($0, returnCode: returnCode) } }

    // MARK: Delegate and notifications

    @ObjCMethod("delegate") func windowDelegate() -> NSObject? { delegateObject.map(NSObject.init) }
    @ObjCMethod("setDelegate:") func setDelegate(_ delegate: NSObject?) { delegateObject = delegate?.objcObject }

    /// Tells the delegate, then posts the notification.
    func notify(_ selector: String, _ name: String) {
        let notification = NSNotification.make(name: name, object: self)
        if Send.responds(delegateObject, selector) { Send.void(delegateObject, selector, notification.objcObject) }
        NSNotificationCenter.defaultCenter().post(notification)
    }

    // MARK: Ordering and key status

    /// Changes are made at once: there's no animation to go through.
    private var animationOverrides: NSObject?

    @ObjCMethod("animations")
    func animations() -> NSObject { animationOverrides ?? NSMutableDictionary.empty() }

    @ObjCMethod("setAnimations:")
    func setAnimations(_ animations: NSObject?) {
        animationOverrides = animations.flatMap { Send.object($0.objcObject, "copy") }
            .map { NSObject(objcObject: $0, ownership: .adopt) }
    }

    @ObjCMethod("animationForKey:")
    func animation(forKey key: String) -> NSObject? {
        animationOverrides?.as(NSDictionary.self)?.object(forKey: key)
    }

    @ObjCMethod("animator") func animator() -> NSWindow { self }
    @ObjCMethod("isVisible") func isVisible() -> Bool { visible }
    @ObjCMethod("setIsVisible:") func setIsVisible(_ value: Bool) { value ? orderFront(nil) : orderOut(nil) }
    @ObjCMethod("isKeyWindow") func isKeyWindow() -> Bool { Windows.key === self }
    /// An editor may supply its own history before the responder chain
    /// reaches the window. Validate and perform against the same history.
    private var editingUndoManager: NSObject? {
        if let first = firstResponderObject, first != objcObject, Send.responds(first, "undoManager"),
           let manager = Send.object(first, "undoManager") { return NSObject(manager) }
        return Send.object(objcObject, "undoManager").map(NSObject.init)
    }

    @ObjCMethod("undo:")
    func undo(_ sender: NSObject?) {
        if let manager = editingUndoManager, Send.bool(manager.objcObject, "canUndo") {
            Send.void(manager.objcObject, "undo")
        }
    }

    @ObjCMethod("redo:")
    func redo(_ sender: NSObject?) {
        if let manager = editingUndoManager, Send.bool(manager.objcObject, "canRedo") {
            Send.void(manager.objcObject, "redo")
        }
    }

    @ObjCMethod("validateMenuItem:")
    func validateMenuItem(_ item: NSObject?) -> Bool {
        guard let menuItem = item?.as(NSMenuItem.self), let action = menuItem.action?.name,
              action == "undo:" || action == "redo:" else { return true }
        let manager = editingUndoManager
        let undoing = action == "undo:"
        if let title = Send.object(manager?.objcObject, undoing ? "undoMenuItemTitle" : "redoMenuItemTitle") {
            menuItem.setTitle(String(objCArgument: title))
        }
        return Send.bool(manager?.objcObject, undoing ? "canUndo" : "canRedo")
    }
    @ObjCMethod("_hasActiveControls") final func hasActiveControls() -> Bool { activeAppearance() }
    @ObjCMethod("_hasMainAppearance") func hasMainAppearance() -> Bool { isMainWindow() }
    @ObjCMethod("_hasKeyAppearance") func hasKeyAppearance() -> Bool { isKeyWindow() }
    /// An app that isn't active has no main window, so the window that
    /// would be its main one isn't until the app is active again.
    @ObjCMethod("isMainWindow") func isMainWindow() -> Bool { Windows.main === self && App.shared?.active != false }
    @ObjCMethod("canBecomeKeyWindow") func canBecomeKeyWindow() -> Bool { true }
    @ObjCMethod("canBecomeMainWindow") func canBecomeMainWindow() -> Bool { styleMask & StyleMask.titled != 0 || true }

    /// Raising an already visible document must not cover the modal
    /// window waiting for input. Panels can opt into working during it.
    private var blockedByModalWindow: Bool {
        guard visible, let modal = App.shared?.modalWindow, modal !== self,
              modal.visible, level <= modal.level, popoverParent == nil else { return false }
        return !responds(to: "worksWhenModal") || !Send.bool(objcObject, "worksWhenModal")
    }

    @ObjCMethod("makeKeyAndOrderFront:")
    func makeKeyAndOrderFront(_ sender: NSObject?) {
        guard !blockedByModalWindow else { return }
        orderFront(sender)
        Send.void(objcObject, "makeKeyWindow")
        if Send.bool(objcObject, "canBecomeMainWindow") { Send.void(objcObject, "makeMainWindow") }
    }

    // A window can host controller views without having a content controller
    // of its own. Keep the same recipients across each appearance transition.
    private func appearingControllers() -> [NSViewController] {
        var controllers: [NSViewController] = []
        if let controller = contentViewControllerObject { controllers.append(controller) }
        func visit(_ view: NSView) {
            guard !view.hidden else { return }
            if let owner = view.owningController, owner !== contentViewControllerObject {
                controllers.append(owner)
            }
            for child in view.subviews { visit(child) }
        }
        if let contentView { visit(contentView) }
        return controllers
    }

    // A client can start its display link when the window becomes visible.
    // Deliver after ordering returns, so the client has finished configuring
    // its window. Coalesce changes that cancel out in one run loop turn.
    private var reportedOcclusion: UInt = 0
    private func scheduleOcclusionChange() {
        Dispatch.onMain { [weak self] in
            App.shared?.updateOcclusionState()
            guard let self else { return }
            let state = self.occlusionState()
            guard state != self.reportedOcclusion else { return }
            self.reportedOcclusion = state
            self.notify("windowDidChangeOcclusionState:", Constants.NSWindowDidChangeOcclusionStateNotification)
        }
    }

    @ObjCMethod("orderFront:")
    func orderFront(_ sender: NSObject?) {
        guard !blockedByModalWindow else { return }
        if let group, group.selected !== self {
            let previous = group.selected
            group.selected = self
            chromeChanged()
            if let previous {
                // Keep the content size and top edge when the last tab
                // closes and the strip disappears.
                let delta = appliedChrome - previous.appliedChrome
                var rect = previous.frame
                rect.origin.y -= delta
                rect.size.height += delta
                place(rect)
                previous.orderOut(nil)
            }
        }
        if !visible {
            let controllers = appearingControllers()
            for controller in controllers { Send.void(controller.objcObject, "viewWillAppear") }
            visible = true
            scheduleOcclusionChange()
            chromeChanged()
            show()
            for controller in controllers { Send.void(controller.objcObject, "viewDidAppear") }
        } else if let sdlWindow {
            sdlWindow.raise()
        }
        // In front of the others; a window that was closed, which left
        // them, is among them again.
        Windows.all.removeAll { $0 === self }
        Windows.all.append(self)
    }

    @ObjCMethod("orderFrontRegardless") func orderFrontRegardless() { orderFront(nil) }
    @ObjCMethod("orderBack:") func orderBack(_ sender: NSObject?) { orderFront(sender) }
    /// NSWindowOrderingMode: out 0, above 1, below -1.
    @ObjCMethod("orderWindow:relativeTo:") func order(_ place: Int, relativeTo other: Int) { place == 0 ? orderOut(nil) : orderFront(nil) }

    @ObjCMethod("orderOut:")
    func orderOut(_ sender: NSObject?) {
        guard visible else { return }
        visible = false
        scheduleOcclusionChange()
        NSPopover.parentGoing(self)
        if let sdlWindow { try? sdlWindow.hide() }
        let wasKey = Windows.key === self, wasMain = Windows.main === self
        if wasKey { Send.void(objcObject, "resignKeyWindow") }
        if wasMain { Send.void(objcObject, "resignMainWindow") }
        handOff(key: wasKey, main: wasMain)
        if oneShot && !visible { destroySDLWindow() }
    }

    /// As AppKit's, the frontmost window left that can be key or main
    /// window takes over as it. The desktop needn't tell it that it has the
    /// focus again: iTunes's window was left with none, its buttons off,
    /// once an alert in front of it closed. Only a window with a
    /// title or resize bar is one, as AppKit's own windows that can become
    /// key: not a borderless overlay, popup or popover.
    private func handOff(key: Bool, main: Bool) {
        guard key || main, App.shared?.hidden != true else { return }
        let candidates = Windows.all.reversed().filter {
            $0 !== self && $0.visible && !$0.miniaturized && !$0.isPopup && $0.popoverParent == nil
                && $0.styleMask & (StyleMask.titled | StyleMask.resizable) != 0
        }
        if main, Windows.main == nil, let next = candidates.first(where: { Send.bool($0.objcObject, "canBecomeMainWindow") }) {
            Send.void(next.objcObject, "makeMainWindow")
        }
        guard key, Windows.key == nil, let next = candidates.first(where: { Send.bool($0.objcObject, "canBecomeKeyWindow") }) else { return }
        // A window's sheet is the one that takes the keyboard.
        let taker = Sheets.attached(to: next).flatMap { $0.visible ? $0 : nil } ?? next
        Send.void(taker.objcObject, "makeKeyWindow")
        taker.updateTextInput()
        if Windows.key === taker, let window = taker.sdlWindow, SDL.currentVideoDriver == "x11" {
            XlibQueue.shared?.restoreFocusIfUnassigned(window)
        }
    }

    @ObjCMethod("makeKeyWindow")
    func makeKeyWindow() {
        guard Windows.key !== self else { return }
        if let old = Windows.key { Send.void(old.objcObject, "resignKeyWindow") }
        Windows.key = self
        Send.void(objcObject, "becomeKeyWindow")
    }

    @ObjCMethod("makeMainWindow")
    func makeMainWindow() {
        guard Windows.main !== self, Send.bool(objcObject, "canBecomeMainWindow") else { return }
        if let old = Windows.main { Send.void(old.objcObject, "resignMainWindow") }
        Windows.main = self
        Send.void(objcObject, "becomeMainWindow")
    }

    /// Turns the window's text input on while something takes text, which
    /// also shows an on-screen keyboard.
    @ObjCMethod("_perryUpdateTextInput")
    final func updateTextInput() {
        guard let window = sdlWindow else { return }
        #if os(Android)
        // A native view that has the keyboard keeps it: Perry's text input resumes when it loses it.
        if AndroidViewHosts.nativeHasFocus { return }
        #endif
        guard let responder = firstResponderObject, responder != objcObject, Self.takesText(responder) else {
            if window.isTextInputActive { try? window.stopTextInput() }
            return
        }
        // Started again for each field, as a keyboard put away comes back.
        if window.isTextInputActive { try? window.stopTextInput() }
        try? window.startTextInput()
    }

    private static func takesText(_ responder: UnsafeMutableRawPointer) -> Bool {
        let object = NSObject(responder)
        if let field = object.as(NSTextField.self) { return field.editing }
        if let text = object.as(NSTextView.self) { return text.editable }
        if Send.responds(responder, "insertText:replacementRange:") || Send.responds(responder, "insertText:") { return true }
        // Another view of the program's own may read what's typed from its
        // key events, where only text input gives what the layout types.
        return object.as(NSControl.self) == nil
    }

    @ObjCMethod("becomeKeyWindow")
    func becomeKeyWindow() {
        if firstResponderObject == objcObject {
            // With no initial responder, as AppKit's first key view: the
            // text view a window opens to edit in, or its first text field
            // that can be typed in.
            if let responder = initialFirstResponder ?? rootView.flatMap(NSWindow.firstTextView) ?? firstEditableField() { _ = makeFirstResponder(responder) }
        }
        NSTableView.refreshEmphasis(around: firstResponderObject)
        notify("windowDidBecomeKey:", Constants.NSWindowDidBecomeKeyNotification)
    }

    private func firstEditableField() -> NSObject? {
        keyViews().first { view in
            view.as(NSTextField.self) != nil && Send.bool(view.objcObject, "isEditable") && Send.bool(view.objcObject, "isEnabled")
        }
    }

    private static func firstTextView(in view: NSView) -> NSObject? {
        if view.as(NSTextView.self) != nil, Send.bool(view.objcObject, "acceptsFirstResponder") { return view }
        for subview in view.subviews {
            if let found = firstTextView(in: subview) { return found }
        }
        return nil
    }

    @ObjCMethod("disableFlushWindow") func disableFlushWindow() { flushDisabled += 1 }
    @ObjCMethod("enableFlushWindow") func enableFlushWindow() { flushDisabled = max(0, flushDisabled - 1) }
    @ObjCMethod("isFlushWindowDisabled") func isFlushWindowDisabled() -> Bool { flushDisabled > 0 }

    @ObjCMethod("resignKeyWindow")
    func resignKeyWindow() {
        if Windows.key === self { Windows.key = nil }
        NSTableView.refreshEmphasis(around: firstResponderObject)
        notify("windowDidResignKey:", Constants.NSWindowDidResignKeyNotification)
    }

    @ObjCMethod("becomeMainWindow") func becomeMainWindow() { notify("windowDidBecomeMain:", Constants.NSWindowDidBecomeMainNotification) }

    @ObjCMethod("resignMainWindow")
    func resignMainWindow() {
        if Windows.main === self { Windows.main = nil }
        notify("windowDidResignMain:", Constants.NSWindowDidResignMainNotification)
    }

    /// Asks the delegate, then closes.
    @ObjCMethod("performClose:")
    func performClose(_ sender: NSObject?) {
        if Send.responds(delegateObject, "windowShouldClose:"), !Send.bool(delegateObject, "windowShouldClose:", objcObject) { return }
        Send.void(objcObject, "close")
    }

    @ObjCMethod("close")
    func close() {
        notify("windowWillClose:", Constants.NSWindowWillCloseNotification)
        group?.remove(self)
        orderOut(nil)
        destroySDLWindow()
        withExtendedLifetime(self) { Windows.all.removeAll { $0 === self } }
        // The last window closed may end the app, as its delegate asks.
        if Windows.all.allSatisfy({ !$0.visible }), let app = App.shared,
           Send.responds(app.delegateObject, "applicationShouldTerminateAfterLastWindowClosed:"),
           Send.bool(app.delegateObject, "applicationShouldTerminateAfterLastWindowClosed:", app.objcObject) {
            Dispatch.onMain { Send.void(app.objcObject, "terminate:", nil) }
        }
    }

    @ObjCMethod("miniaturize:")
    func miniaturize(_ sender: NSObject?) {
        if let sdlWindow { try? sdlWindow.minimize() }
    }
    @ObjCMethod("deminiaturize:") func deminiaturize(_ sender: NSObject?) { orderFront(nil) }
    @ObjCMethod("isMiniaturized") func isMiniaturized() -> Bool { miniaturized }
    @ObjCMethod("performZoom:")
    final func performZoom(_ sender: NSObject?) {
        guard styleMask & StyleMask.resizable != 0 else { return }
        Send.void(objcObject, "zoom:", sender?.objcObject)
    }

    private final var zoomFrame: CGRect? {
        guard var rect = screen()?.visibleFrame(), rect.width > 0, rect.height > 0 else { return nil }
        let top = rect.maxY
        rect.size.width = max(minSize.width, min(maxSize.width, rect.width))
        rect.size.height = max(minSize.height, min(maxSize.height, rect.height))
        rect.origin.y = top - rect.height
        return rect
    }

    @ObjCMethod("zoom:")
    func zoom(_ sender: NSObject?) {
        guard let target = zoomFrame else { return }
        if frame == target {
            guard let previous = Self.framesBeforeZoom[windowNumber] else { return }
            Self.framesBeforeZoom[windowNumber] = nil
            place(previous)
        } else {
            Self.framesBeforeZoom[windowNumber] = frame
            place(target)
        }
    }

    @ObjCMethod("isZoomed") func isZoomed() -> Bool { frame == zoomFrame }

    /// Full screen: the SDL window fills the display, and the delegate and
    /// observers hear of it on the way in and out, as from AppKit's
    /// animation.
    @ObjCMethod("toggleFullScreen:")
    func toggleFullScreen(_ sender: NSObject?) { setFullScreen(styleMask & StyleMask.fullScreen == 0) }

    /// The size of the display mode the window covers a display in: the one
    /// a program switched to, or the screen's own. The screen is to show
    /// the window alone, at that resolution, as a Mac's did for a program
    /// that captured the display (Carbon sends this for a window that is a
    /// mode's size, and zeros once it no longer is).
    private var displayModeSize: (width: Int, height: Int)?

    /// Whether the window is shown in that mode by scaling: the display has
    /// no such mode, so the SDL window is the screen's size, the program
    /// goes on drawing at the mode's (OpenGL scales what it drew as the
    /// buffers swap), and the window's own size and the mouse's place stay
    /// in the mode's coordinates.
    private(set) var displayModeScaled = false

    /// The mode's size where the window is scaled to the screen from it,
    /// for OpenGL.
    var presentationSize: (width: Int, height: Int)? { displayModeScaled ? displayModeSize : nil }

    /// A place in the SDL window, from its top left, as one in the window
    /// at the size the program gave it: the same place unless the window
    /// is scaled to the screen, where the picture is centered and as large
    /// as fits.
    func contentPoint(sdlX x: CGFloat, sdlY y: CGFloat) -> CGPoint {
        let coordinates = SDLSession.coordinateScale
        guard displayModeScaled, let size = displayModeSize, let sdlWindow else { return CGPoint(x: x / coordinates, y: y / coordinates) }
        let shown = sdlWindow.size
        let (wide, high) = (CGFloat(shown.width), CGFloat(shown.height))
        guard wide > 0, high > 0 else { return CGPoint(x: x, y: y) }
        let scale = min(wide / CGFloat(size.width), high / CGFloat(size.height))
        let left = (wide - CGFloat(size.width) * scale) / 2, top = (high - CGFloat(size.height) * scale) / 2
        return CGPoint(x: (x - left) / scale, y: (y - top) / scale)
    }

    /// The other way: where in the SDL window a place in the window as the
    /// program sized it is shown.
    func sdlPoint(contentX x: CGFloat, contentY y: CGFloat) -> CGPoint {
        let coordinates = SDLSession.coordinateScale
        guard displayModeScaled, let size = displayModeSize, let sdlWindow else { return CGPoint(x: x * coordinates, y: y * coordinates) }
        let shown = sdlWindow.size
        let (wide, high) = (CGFloat(shown.width), CGFloat(shown.height))
        guard wide > 0, high > 0 else { return CGPoint(x: x, y: y) }
        let scale = min(wide / CGFloat(size.width), high / CGFloat(size.height))
        let left = (wide - CGFloat(size.width) * scale) / 2, top = (high - CGFloat(size.height) * scale) / 2
        return CGPoint(x: left + x * scale, y: top + y * scale)
    }

    @ObjCMethod("_perryShowInDisplayModeOfWidth:height:")
    func showInDisplayMode(width: Int, height: Int) {
        guard width > 0, height > 0 else {
            guard displayModeSize != nil else { return }
            displayModeSize = nil
            displayModeScaled = false
            Dispatch.onMainAndWait {
                guard let sdlWindow = self.sdlWindow else { return }
                _ = SDL_SetWindowFullscreen(sdlWindow.unsafePointer, false)
                Trace.log("window \(self.windowNumber) no longer full screen in a display mode")
            }
            return
        }
        guard displayModeSize?.width != width || displayModeSize?.height != height else { return }
        displayModeSize = (width, height)
        Dispatch.onMainAndWait { self.enterDisplayMode() }
    }

    /// Full screen in SDL's mode of that size, if the display has one: the
    /// screen keeps its own resolution where modes are only emulated, and
    /// the window is scaled to it. With no such mode the window is the
    /// screen's size and the scaling is done here (displayModeScaled).
    private func enterDisplayMode() {
        guard let size = displayModeSize, let sdlWindow else { return }
        let window = sdlWindow.unsafePointer
        var mode = SDL_DisplayMode()
        let exact = SDL_GetClosestFullscreenDisplayMode(SDL_GetDisplayForWindow(window), Int32(size.width), Int32(size.height), 0, false, &mode)
            && mode.w == Int32(size.width) && mode.h == Int32(size.height)
        displayModeScaled = !exact
        guard exact ? SDL_SetWindowFullscreenMode(window, &mode) : SDL_SetWindowFullscreenMode(window, nil),
              SDL_SetWindowFullscreen(window, true) else {
            displayModeScaled = false
            appKitWarning("window \(windowNumber) could not be shown full screen at \(size.width)×\(size.height): \(String(cString: SDL_GetError()))")
            return
        }
        Trace.log("window \(windowNumber) full screen at \(size.width)×\(size.height), \(exact ? "in the display's mode" : "scaled to the screen")")
    }

    func setFullScreen(_ on: Bool) {
        guard (styleMask & StyleMask.fullScreen != 0) != on else { return }
        if on {
            notify("windowWillEnterFullScreen:", Constants.NSWindowWillEnterFullScreenNotification)
            windowedFrame = frame
            styleMask |= StyleMask.fullScreen
            if menuBarView != nil { chromeChanged(preservingFrame: true) }
            if let sdlWindow { try? sdlWindow.setFullscreen(true) }
            else { frame = Screens.flip(Screens.display.bounds); contentResized() }
            notify("windowDidEnterFullScreen:", Constants.NSWindowDidEnterFullScreenNotification)
        } else {
            notify("windowWillExitFullScreen:", Constants.NSWindowWillExitFullScreenNotification)
            styleMask &= ~StyleMask.fullScreen
            if let sdlWindow { try? sdlWindow.setFullscreen(false) }
            // X11 can restore the native window without SDL reporting a
            // resize. Lay out the windowed content before notifying delegates.
            if let saved = windowedFrame {
                windowedFrame = nil
                let previous = sdlWindow?.size
                place(saved)
                // If X11 already restored the window, setting the same size
                // can leave SDL and its renderer at the full-screen size.
                if let previous, let window = sdlWindow, renderer != nil, SDL.currentVideoDriver == "x11" {
                    try? window.sync()
                    let size = window.size
                    let scale = SDLSession.coordinateScale
                    if size == previous && (size.width != Int((frame.width * scale).rounded()) ||
                                            size.height != Int((frame.height * scale).rounded())) {
                        Dispatch.onMainAndWait {
                            self.destroySDLWindowOnMain()
                            self.makeSDLWindowOnMain(hidden: !self.visible)
                        }
                        Windows.layersChanged()
                    }
                }
            }
            if menuBarView != nil { chromeChanged(preservingFrame: true) }
            notify("windowDidExitFullScreen:", Constants.NSWindowDidExitFullScreenNotification)
        }
    }

    // MARK: Display

    @ObjCMethod("isAutodisplay") func isAutodisplay() -> Bool { autodisplay }
    @ObjCMethod("setAutodisplay:")
    func setAutodisplay(_ value: Bool) {
        autodisplay = value
        if value { Windows.layersChanged() }
    }

    @ObjCMethod("display")
    func display() {
        displayRequested = true
        Windows.layersChanged()
    }

    @ObjCMethod("displayIfNeeded") func displayIfNeeded() {
        if !autodisplay { display() }
        Windows.drawIfNeeded()
    }

    @ObjCMethod("layoutIfNeeded")
    final func layoutIfNeeded() { layOutContent() }

    @ObjCMethod("setViewsNeedDisplay:") func setViewsNeedDisplay(_ value: Bool) { if value { Windows.layersChanged() } }
    @ObjCMethod("viewsNeedDisplay") func viewsNeedDisplay() -> Bool { false }
    /// After each event: the toolbar's items are validated, and the window
    /// posts NSWindowDidUpdateNotification (Xcode's editors finish opening a
    /// file when their window has updated).
    @ObjCMethod("update")
    func update() {
        toolbar?.validateVisibleItems()
        notify("windowDidUpdate:", Constants.NSWindowDidUpdateNotification)
    }
    @ObjCMethod("disableScreenUpdatesUntilFlush") func disableScreenUpdatesUntilFlush() {}
    @ObjCMethod("flushWindow") func flushWindow() { Windows.layersChanged() }
    /// What's drawn is shown as it's drawn, so there's nothing held to flush.
    @ObjCMethod("flushWindowIfNeeded") func flushWindowIfNeeded() { flushWindow() }
    @ObjCMethod("useOptimizedDrawing:") func useOptimizedDrawing(_ value: Bool) {}

    /// The SDL window and its renderer, made when the window is first shown.
    private func show() {
        // A transparent ordered window can still draw. A view may raise
        // the window's alpha from its first display pass.
        guard alphaValue > 0 else {
            if sdlWindow == nil { makeSDLWindow(hidden: true) }
            Windows.layersChanged()
            return
        }
        if let sdlWindow {
            if !isPopup { StatusItems.windowShowing(self) }
            if bordersWhileShown { _ = SDL_SetWindowBordered(sdlWindow.unsafePointer, true) }
            let shown = (try? sdlWindow.show()) != nil
            if bordersWhileShown { Self.removeBorder(sdlWindow) }
            guard shown else { return }
        } else {
            makeSDLWindow(hidden: false)
            guard sdlWindow != nil else { return }
        }
        NSNotificationCenter.defaultCenter().post(name: Constants.NSWindowDidOrderOnScreenNotification, object: self)
        NSNotificationCenter.defaultCenter().post(name: Constants._NSWindowDidBecomeVisible, object: self)
    }

    /// A window without a border that X11 shows with one, which it loses
    /// once it's shown: mutter maps a window without a border never, and
    /// SDL waits for the map forever.
    private var bordersWhileShown = false

    /// Takes an X11 window's border off. Mutter then unmaps the window,
    /// takes it out of its frame and maps it again, after SDL is done: SDL
    /// would see that map later, after a hide, as the window shown again,
    /// and show it, waiting for a map that doesn't come. The map (and its
    /// unmap) are taken from the queue as they come, as SDL's own border
    /// change takes the ones it makes.
    private static func removeBorder(_ window: SDLWindow) {
        _ = SDL_SetWindowBordered(window.unsafePointer, false)
        let properties = SDL_GetWindowProperties(window.unsafePointer)
        let xid = UInt(truncatingIfNeeded: SDL_GetNumberProperty(properties, "SDL.window.x11.window", 0))
        guard let display = SDL_GetPointerProperty(properties, "SDL.window.x11.display", nil), xid != 0,
              let xlib = XlibQueue.shared else { return }
        var event = [Int](repeating: 0, count: 64)   // an XEvent, with room
        var waited = 0
        while waited < 250 {
            xlib.sync(display, 0)
            if xlib.checkTypedWindowEvent(display, xid, 19, &event) != 0 {   // MapNotify
                _ = xlib.checkTypedWindowEvent(display, xid, 18, &event)    // UnmapNotify
                return
            }
            usleep(2000)
            waited += 2
        }
    }

    /// Whether an NSOpenGLContext draws to one of the window's views.
    private var drawsWithOpenGL = false
    /// The pixel format of the context that draws to it, which its SDL
    /// window is made for.
    private var openGLFormat: NSOpenGLPixelFormat?

    // Only a drawable filling the content area can take over the SDL
    // swap chain. An embedded preview must leave the AppKit compositor
    // in charge of the surrounding controls and other panes.
    final func canPresentOpenGL(_ view: NSView) -> Bool {
        guard let contentView, !view.isHiddenOrHasHiddenAncestor() else { return false }
        var current = view
        while current.objcObject != contentView.objcObject {
            guard let parent = current.superview, current.frame == parent.bounds,
                  current.frame.width > 0, current.frame.height > 0 else { return false }
            current = parent
        }
        return true
    }

    var openGLView: NSOpenGLView? {
        rootView?.allViews.lazy.compactMap { $0 as? NSOpenGLView }.first { self.canPresentOpenGL($0) }
    }

    /// Makes the SDL window able to take an OpenGL context: without a
    /// renderer, and made again if it has one already.
    func prepareForOpenGL(_ format: NSOpenGLPixelFormat?) {
        // A context drawing to any of its views, not only an NSOpenGLView.
        drawsWithOpenGL = true
        if sdlWindow != nil && renderer == nil { return }
        destroySDLWindow()
        openGLFormat = format
        makeSDLWindow(hidden: !visible)
    }

    /// A context that may have drawn to the whole window draws to part of it
    /// now: the window has a renderer again, unless it is OpenGL's still.
    func openGLLeft() {
        guard drawsWithOpenGL, openGLView == nil else { return }
        drawsWithOpenGL = false
        guard sdlWindow != nil, renderer == nil else { return }
        destroySDLWindow()
        makeSDLWindow(hidden: !visible)
        Windows.layersChanged()
    }

    /// SDL's X11 windows wait for their map events, which only the main
    /// thread's event pump sees: windows are made and destroyed there.
    private func makeSDLWindow(hidden: Bool) {
        Dispatch.onMainAndWait { self.makeSDLWindowOnMain(hidden: hidden) }
    }

    private var hasRoundedShape: Bool { roundedTop != .zero || roundedBottom != .zero }
    /// The background behind the window's views.
    var background: NSColor { backgroundColor?.as(NSColor.self) ?? NSColor.windowBackgroundColor() }
    /// A window that isn't opaque shows what is behind it where its views
    /// leave it clear. AppKit draws its background into the content view,
    /// so a content view that clears (iTunes 12's menus and popovers, with
    /// room around them for a shadow) clears that too.
    var drawsBackgroundInContentView: Bool {
        guard !opaque, let contentView, contentView.draws else { return false }
        return rootView === contentView
    }
    private var isSeeThrough: Bool {
        !opaque && (drawsBackgroundInContentView || background.alphaComponent() < 1)
    }
    private var needsTransparentSDLWindow: Bool { hasRoundedShape || popoverMargin > 0 || isSeeThrough }
    /// SDL takes transparency only when it makes a window: one made already
    /// is made again.
    private func seeThroughChanged() {
        contentView?.setNeedsDisplay(true)
        guard let window = sdlWindow, renderer != nil,
              needsTransparentSDLWindow != (SDL_GetWindowFlags(window.unsafePointer) & Self.sdlTransparentFlag != 0) else { return }
        Dispatch.onMainAndWait {
            self.destroySDLWindowOnMain()
            self.makeSDLWindowOnMain(hidden: !self.visible)
        }
        Windows.layersChanged()
    }
    // SDL_WINDOW_TRANSPARENT uses a C integer macro unavailable in Swift.
    private static let sdlTransparentFlag: UInt64 = 0x4000_0000

    fileprivate func setRoundedShape(top: CGSize, bottom: CGSize) {
        func valid(_ radius: CGSize) -> CGSize {
            radius.width.isFinite && radius.height.isFinite && radius.width > 0 && radius.height > 0 ? radius : .zero
        }
        let top = valid(top), bottom = valid(bottom)
        guard top != roundedTop || bottom != roundedBottom else { return }
        roundedTop = top
        roundedBottom = bottom
        guard let window = sdlWindow else { return }
        if hasRoundedShape && SDL_GetWindowFlags(window.unsafePointer) & Self.sdlTransparentFlag == 0 {
            destroySDLWindowOnMain()
            makeSDLWindowOnMain(hidden: !visible)
        } else {
            applyRoundedShape()
        }
    }

    private func applyRoundedShape() {
        guard let window = sdlWindow else { return }
        guard hasRoundedShape else {
            _ = SDL_SetWindowShape(window.unsafePointer, nil)
            return
        }
        var width: Int32 = 0, height: Int32 = 0
        guard SDL_GetWindowSize(window.unsafePointer, &width, &height),
              let shape = SDL_CreateSurface(width, height, SDL_PIXELFORMAT_RGBA32) else { return }
        defer { SDL_DestroySurface(shape) }
        guard SDL_FillSurfaceRect(shape, nil, UInt32.max), SDL_LockSurface(shape) else { return }
        if let pixels = shape.pointee.pixels {
            let stride = Int(shape.pointee.pitch)
            for (radius, atBottom) in [(roundedTop, false), (roundedBottom, true)] where radius != .zero {
                let rx = min(radius.width, CGFloat(width) / 2)
                let ry = min(radius.height, CGFloat(height) / 2)
                for y in 0..<Int(ry.rounded(.up)) {
                    let vertical = max(0, 1 - (CGFloat(y) + 0.5) / ry)
                    let inset = Int((rx * (1 - sqrt(1 - vertical * vertical))).rounded())
                    let rowIndex = atBottom ? Int(height) - 1 - y : y
                    let row = pixels.advanced(by: rowIndex * stride).assumingMemoryBound(to: UInt32.self)
                    for x in 0..<inset {
                        row[x] = 0
                        row[Int(width) - 1 - x] = 0
                    }
                }
            }
        }
        SDL_UnlockSurface(shape)
        _ = SDL_SetWindowShape(window.unsafePointer, shape)
    }

    private func makeSDLWindowOnMain(hidden: Bool) {
        guard SDLSession.start() else { return }
        // The window and its renderer are made with SDL's OpenGL
        // attributes, which a game's thread may be setting for a context.
        GLAttributes.lock()
        defer { GLAttributes.unlock() }
        let usesOpenGL = drawsWithOpenGL || openGLView != nil
        if usesOpenGL {
            // Layout can expand an embedded view to fill the window before
            // its context has asked to present directly. Match the surface
            // to the view even when no explicit format was installed yet.
            (openGLFormat ?? openGLView?.pixelFormat())?.applyToSDL()
        }
        var flags: BitMaskOptionSet<SDLWindow.Option> = usesOpenGL ? [.opengl] : [.highPixelDensity]
        if hidden { flags.insert(.hidden) }
        if styleMask & StyleMask.resizable != 0 { flags.insert(.resizable) }
        let parent = popoverParent.flatMap { $0.visible ? $0.sdlWindow : nil }
        let borderLater = styleMask == 0 && parent == nil && SDL.currentVideoDriver == "x11"
        if styleMask == 0 && !borderLater { flags.insert(.borderless) }
        if styleMask & StyleMask.fullScreen != 0 { flags.insert(.fullscreen) }
        if needsTransparentSDLWindow { flags = .init(rawValue: flags.rawValue | Self.sdlTransparentFlag) }
        let name = title.isEmpty ? (NSBundle.main().infoObject(forKey: "CFBundleName")?.stringValue ?? "") : title
        Send.void(rootView?.objcObject, "updateConstraintsForSubtreeIfNeeded")
        sizeToConstraints()
        // A frame an app computed from nothing has no size SDL can make.
        if !frame.width.isFinite || !frame.height.isFinite || frame.width < 1 || frame.height < 1 {
            appKitWarning("window \(windowNumber) has no usable size (\(frame.width)×\(frame.height)); making it 640×480")
            frame.size = CGSize(width: 640, height: 480)
        }
        let previousSize = frame.size
        frame = frameForScreen(frame)
        if frame.size != previousSize { contentResized() }
        var popup: SDLWindow?
        if let parent { popup = makePopup(of: parent, flags: flags) }
        isPopup = popup != nil
        let window: SDLWindow
        if let popup {
            window = popup
        } else { do {
            let coordinates = SDLSession.coordinateScale
            window = try SDLWindow(title: name, width: Int((frame.width * coordinates).rounded()), height: Int((frame.height * coordinates).rounded()), options: flags)
        } catch {
            appKitWarning("SDL could not make a window: \(error)")
            return
        } }
        sdlWindow = window
        if mouseConfinementRect != .zero { applyMouseConfinement() }
        sdlID = UInt32(window.id)
        DesktopMenus.windowMade(self)
        // Once the renderer's made: making it can make the X window again,
        // which would be made without a border, and wait for a map. It can
        // make the Wayland surface again too, and a status item's window is
        // placed by its surface.
        defer {
            if isPopup { if !hidden { try? window.show() } } else { StatusItems.windowShowing(self) }
            bordersWhileShown = borderLater
            if borderLater && !hidden { Self.removeBorder(window) }
            if hasRoundedShape { applyRoundedShape() }
            if !hidden { enterDisplayMode() }
        }
        let top = sdlPlace(frame)
        let coordinates = SDLSession.coordinateScale
        if !isPopup { try? window.setPosition(x: Int32((top.minX * coordinates).rounded()), y: Int32((top.minY * coordinates).rounded())) }
        #if os(Android)
        // An activity's window is the screen's: the frame is what SDL made.
        // After this window is made, which holds the GL attribute lock.
        Dispatch.onMain { [weak self] in self?.sdlWindowChanged() }
        #endif
        updateTextInput()
        // Wayland takes text input only from a window with the focus, which
        // a new one has a little later, and which SDL tells of only where
        // there are keys.
        NSApplication.schedule("_perryUpdateTextInput", on: objcObject, after: 0.5)
        if minSize.width > 0 || minSize.height > 0 {
            window.setMinimumSize(width: Int32(minSize.width * coordinates), height: Int32(minSize.height * coordinates))
        }
        if usesOpenGL {
            // The program's OpenGL drawing is the window's picture.
            renderer = nil
            updateBackingScale()
            return
        }
        // Honor an explicit SDL driver preference before the usual fallback order.
        let preferredDrivers = getenv("SDL_RENDER_DRIVER").map {
            String(cString: $0).lowercased().split(separator: ",").map(String.init)
        } ?? []
        let driverNames = preferredDrivers + ["opengles2", "opengl", "software"].filter {
            !preferredDrivers.contains($0)
        }
        for driverName in driverNames {
            guard let driver = SDLRenderer.Driver(name: driverName) else {
                appKitWarning("SDL renderer \(driverName) is unavailable")
                continue
            }
            // SDL 3.2 blends its software framebuffer texture over the
            // previous frame, leaving stale pixels in transparent windows.
            // X11 can present the surface directly. SDL chooses this path
            // once for all software windows, even if the first is opaque.
            if driverName == "software", SDL.currentVideoDriver == "x11",
               SDL_GetVersion() < 3_004_000, SDL_GetHint(SDL_HINT_FRAMEBUFFER_ACCELERATION) == nil {
                _ = SDL_SetHintWithPriority(SDL_HINT_FRAMEBUFFER_ACCELERATION, "0", SDL_HINT_DEFAULT)
            }
            // SDL's OpenGL attributes are everyone's, and a program's last
            // pixel format stays in them: a renderer made after a format
            // with one buffer (MacSoft's Halo asks for one to find out what
            // card it has) would get a window with one too, and nothing it
            // presents is seen. Its own come from SDL's defaults.
            // (The attributes' lock is held here already.)
            SDL_GL_ResetAttributes()
            do {
                let made = try GLCurrent.preserving {
                    try SDLRenderer(window: window, driver: driver)
                }
                renderer = made
                if driverName != driverNames.first {
                    appKitWarning("window \(windowNumber) draws with SDL's \(made.name) renderer after a fallback")
                }
                Trace.log("window \(windowNumber) shown with SDL's \(made.name) renderer")
                break
            } catch {
                appKitWarning("SDL could not make its \(driverName) renderer: \(error)")
            }
        }
        updateBackingScale()
        Windows.layersChanged()
    }

    /// A popup of `parent`'s window, which moves with it and which a Wayland
    /// compositor puts where it's asked to, unlike any other window. Nil
    /// where SDL has none: the window is then one like the others.
    private func makePopup(of parent: SDLWindow, flags: BitMaskOptionSet<SDLWindow.Option>) -> SDLWindow? {
        isPopup = true
        let place = sdlPlace(frame), coordinates = SDLSession.coordinateScale
        // Shown once its renderer is made: making it can make the window
        // again, which would give the keyboard back to the parent's, and
        // a popover closes when it loses it.
        let options = (flags.rawValue | SDLWindow.Option.hidden.rawValue) & ~SDLWindow.Option.borderless.rawValue | SDLWindow.Option.popupMenu.rawValue
        do {
            return try SDLWindow { properties throws(SDLError) in
                try properties.setPointer("SDL.window.create.parent", UnsafeMutableRawPointer(parent.unsafePointer))
                try properties.setNumber("SDL.window.create.flags", Int64(bitPattern: UInt64(options)))
                try properties.setNumber("SDL.window.create.x", Int64((place.minX * coordinates).rounded()))
                try properties.setNumber("SDL.window.create.y", Int64((place.minY * coordinates).rounded()))
                try properties.setNumber("SDL.window.create.width", Int64((frame.width * coordinates).rounded()))
                try properties.setNumber("SDL.window.create.height", Int64((frame.height * coordinates).rounded()))
            }
        } catch {
            Trace.log("window \(windowNumber) isn't a popup: \(error)")
            return nil
        }
    }

    /// The SDL window's pixels per point; views and the delegate hear when
    /// it changes.
    func updateBackingScale() {
        guard let sdlWindow else { return }
        // Android's and X11's SDL windows are pixels at density 1: the
        // screen's scale draws them.
        let density = SDLSession.pixelCoordinates ? Screens.display.density : CGFloat(sdlWindow.pixelDensity)
        guard density > 0, density != displayScale else { return }
        let told = backingScale
        displayScale = density
        for view in rootView?.allViews ?? [] { view.updateLayerScale() }
        guard told != backingScale else { return }
        for view in rootView?.allViews ?? [] {
            Send.void(view.objcObject, "viewDidChangeBackingProperties")
        }
        notify("windowDidChangeBackingProperties:", Constants.NSWindowDidChangeBackingPropertiesNotification)
    }

    private func destroySDLWindow() {
        Dispatch.onMainAndWait { self.destroySDLWindowOnMain() }
    }

    private func destroySDLWindowOnMain() {
        // SDL destroys a window's popups with it.
        for window in Windows.all where window !== self && window.isPopup && window.popoverParent === self {
            window.destroySDLWindowOnMain()
        }
        // The renderer goes before its window; SDL makes its context
        // current to destroy it.
        if let renderer { QuartzCore.rendererGone?(UnsafeMutableRawPointer(renderer.unsafePointer)) }
        GLCurrent.preservingProgram { renderer = nil }
        DesktopMenus.windowGoing(self)
        StatusItems.windowGoing(self)
        sdlWindow = nil
        sdlID = 0
    }

    /// Updates the content view's constraints and lays it out, telling its
    /// controller before and after when it needed layout.
    private func layOutContent() {
        guard let contentView, let root = rootView else { return }
        let controller = contentViewControllerObject
        Send.void(root.objcObject, "updateConstraintsForSubtreeIfNeeded")
        if contentView.needsLayout { sizeToConstraints() }
        let laidOut = contentView.needsLayout
        if laidOut, let controller { Send.void(controller.objcObject, "viewWillLayout") }
        root.layoutSubtreeIfNeeded()
        if laidOut, let controller { Send.void(controller.objcObject, "viewDidLayout") }
    }

    /// A window the user can't resize takes the size its content's required
    /// constraints need, as on a Mac, where the window's size holds only at
    /// NSLayoutPriorityWindowSizeStayPut: Itsycal's window has no size but
    /// its calendar's, and grows and shrinks with its agenda. Its top left
    /// stays where it is.
    private func sizeToConstraints() {
        guard styleMask & StyleMask.resizable == 0, let root = rootView,
              let size = Layout.sizeFromConstraints(root), size.width >= 1, size.height >= 1 else { return }
        Trace.log("window \(windowNumber) sized by its constraints to \(size)")
        sizedByConstraints(to: size)
    }

    func sizedByConstraints(to size: CGSize) {
        place(CGRect(x: frame.minX, y: frame.maxY - size.height, width: size.width, height: size.height))
    }

    /// Composites the content view's layers into the window.
    func draw() {
        displayRequested = false
        // An OpenGL view's window is laid out all the same: its controller
        // hears of it, and may start drawing there (Apple's OpenGL sample
        // starts its display link in -viewDidLayout).
        if let openGLView {
            layOutContent()
            openGLView.displayOpenGL()
            return
        }
        guard let renderer, contentView != nil, let root = rootView, let layer = root.layer else { return }
        layOutContent()
        // OpenGL views that are only part of it draw their layers' contents.
        for view in root.allViews {
            if let part = view as? NSOpenGLView, !part.isHiddenOrHasHiddenAncestor() { part.displayOpenGL() }
        }
        // The window's background shows behind its views.
        // Set only when it changes: a layer change asks for another frame.
        let background = drawsBackgroundInContentView ? NSColor.clearColor() : self.background
        if !(drawnBackground?.isEqual(background) ?? false) {
            drawnBackground = background
            CALayer(objcObject: layer.objcObject, ownership: .retain).setBackgroundColor(background.cgColorRef)
        }
        QuartzCore.draw(CALayer(objcObject: layer.objcObject, ownership: .retain), renderer: UnsafeMutableRawPointer(renderer.unsafePointer), scale: displayScale)
        if Trace.enabled, !dumpedViews {
            dumpedViews = true
            Trace.log("window \(windowNumber) views:\n" + Trace.describe(root))
        }
    }

    // MARK: SDL's window events

    /// The SDL window moved or was resized by the desktop.
    func sdlWindowChanged() {
        // Scaled to the screen, the window is still the size and where the
        // program put it.
        guard let sdlWindow, !displayModeScaled else { return }
        let size = sdlWindow.size
        let (x, y) = (try? sdlWindow.position) ?? (0, 0)
        let coordinates = SDLSession.coordinateScale
        let rect = Screens.flip(CGRect(x: CGFloat(x) / coordinates, y: CGFloat(y) / coordinates,
                                       width: CGFloat(size.width) / coordinates, height: CGFloat(size.height) / coordinates))
        let old = frame
        // A popup is placed from its parent, and goes with it. Wayland
        // doesn't tell a program where its windows are, and SDL then gives
        // the screen's corner: there a window keeps the origin the program
        // gave it, which is the place the program goes on counting from.
        if isPopup {
            frame = CGRect(x: old.minX, y: old.maxY - rect.height, width: rect.width, height: rect.height)
        } else {
            frame = PointerWindow.placesUnknown ? CGRect(origin: old.origin, size: rect.size) : rect
        }
        if rect.size != old.size { contentResized() }
        if frame.origin != old.origin { notify("windowDidMove:", Constants.NSWindowDidMoveNotification) }
    }

    func sdlFocus(_ gained: Bool) {
        Trace.log("window \(windowNumber) \(gained ? "gained" : "lost") focus")
        if gained, let sheet = Sheets.attached(to: self), sheet.visible {
            // A window's sheet is the one that takes the keyboard.
            sheet.makeKeyWindow()
            App.shared?.activate(true)
        } else if gained {
            makeKeyWindow()
            if Send.bool(objcObject, "canBecomeMainWindow") { makeMainWindow() }
            App.shared?.activate(true)
            updateTextInput()
        } else if Windows.key === self {
            Send.void(objcObject, "resignKeyWindow")
            NSPopover.windowLostFocus(self)
            if Windows.all.allSatisfy({ Windows.key !== $0 }) { App.shared?.activate(false) }
        }
    }

    func sdlMinimized(_ minimized: Bool) {
        guard miniaturized != minimized else { return }
        miniaturized = minimized
        if minimized {
            notify("windowWillMiniaturize:", "NSWindowWillMiniaturizeNotification")
            notify("windowDidMiniaturize:", Constants.NSWindowDidMiniaturizeNotification)
        } else {
            notify("windowDidDeminiaturize:", Constants.NSWindowDidDeminiaturizeNotification)
        }
        scheduleOcclusionChange()
    }

    // MARK: First responder and events

    @ObjCMethod("firstResponder") func firstResponder() -> NSObject? { firstResponderObject.map(NSObject.init) }

    private var sharedFieldEditor: NSTextView?

    @ObjCMethod("fieldEditor:forObject:")
    func fieldEditor(_ create: Bool, for object: NSObject?) -> NSTextView? {
        if sharedFieldEditor == nil, create {
            let editor = NSTextView(frame: .zero)
            editor.fieldEditor = true
            sharedFieldEditor = editor
        }
        return sharedFieldEditor
    }

    @ObjCMethod("endEditingFor:")
    func endEditing(for object: NSObject?) {
        if let editor = sharedFieldEditor, firstResponderObject == editor.objcObject {
            _ = makeFirstResponder(nil)
        }
    }
    @ObjCMethod("initialFirstResponder") func windowInitialFirstResponder() -> NSObject? { initialFirstResponder }
    @ObjCMethod("setInitialFirstResponder:") func setInitialFirstResponder(_ responder: NSObject?) { initialFirstResponder = responder }

    @ObjCMethod("makeFirstResponder:")
    func makeFirstResponder(_ responder: NSObject?) -> Bool {
        let new = responder?.objcObject ?? objcObject
        guard new != firstResponderObject else { return true }
        let old = firstResponderObject
        if let current = old, current != objcObject, !Send.bool(current, "resignFirstResponder") { return false }
        firstResponderObject = objcObject
        defer { updateTextInput() }
        if old != objcObject { NSTableView.refreshEmphasis(around: old) }
        guard new != objcObject else { return true }
        // Mouse and key-view selection consult acceptsFirstResponder. An
        // explicit request lets the responder decide in becomeFirstResponder.
        if Send.bool(new, "becomeFirstResponder") {
            firstResponderObject = new
            Trace.log("window \(windowNumber): first responder \(NSObject(new).describedByObject() ?? "?")")
            NSTableView.refreshEmphasis(around: new)
            return true
        }
        Trace.log("window \(windowNumber): \(NSObject(new).describedByObject() ?? "?") refused to be first responder")
        return responder == nil
    }

    /// Touch scrolling's state for this window.
    let touchScrolling = TouchScrolling()

    @ObjCMethod("nextEventMatchingMask:")
    func nextEvent(matching mask: UInt) -> NSEvent? {
        nextEvent(matching: mask, until: NSDate.distantFuture(),
                  inMode: NSObject.string(Constants.NSEventTrackingRunLoopMode), dequeue: true)
    }

    @ObjCMethod("nextEventMatchingMask:untilDate:inMode:dequeue:")
    func nextEvent(matching mask: UInt, until date: NSObject?, inMode mode: NSObject?, dequeue: Bool) -> NSEvent? {
        guard let app = App.shared else { return nil }
        return Send.nextEvent(app.objcObject, mask: NSEvent.mask(fromWord: mask), until: date?.objcObject,
                              mode: mode?.objcObject, dequeue: dequeue)
            .map { NSEvent.objCInstance($0, ownership: .retain) }
    }

    /// A mouse down to the view under it, which becomes the first
    /// responder if it takes it.
    func dispatchMouseDown(_ event: NSEvent) {
        guard !ignoresMouseEvents else { return }
        NSPopover.parentClicked(self)
        #if os(Android)
        // A touch Perry got is not one a native view took: the keyboard is Perry's again.
        AndroidViewHosts.reclaimFocus()
        #endif
        let view = viewAt(event.locationInWindow)
        mouseDownView = view
        Trace.log("window \(windowNumber): mouse down at \(event.locationInWindow) on \(view.map { NSObject($0.objcObject).describedByObject() ?? "?" } ?? "the window")")
        if event.type == .leftMouseDown, let view, view.objcObject != firstResponderObject,
           Send.bool(view.objcObject, "acceptsFirstResponder") {
            _ = makeFirstResponder(view)
        }
        let selector = event.type == .leftMouseDown ? "mouseDown:" : event.type == .rightMouseDown ? "rightMouseDown:" : "otherMouseDown:"
        Send.void(view?.objcObject ?? objcObject, selector, event.objcObject)
    }

    /// Dispatches an event the application sent the window.
    @ObjCMethod("sendEvent:")
    func sendEvent(_ eventObject: NSObject?) {
        guard let event = eventObject?.as(NSEvent.self) else { return }
        // A touch over a scroll view scrolls it, or waits to be a click.
        if event.subtype == 3, !ignoresMouseEvents, touchScrolling.handle(event, in: self) { return }
        switch event.type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            dispatchMouseDown(event)
        case .leftMouseUp, .rightMouseUp, .otherMouseUp:
            let view = mouseDownView ?? viewAt(event.locationInWindow)
            if MouseButtons.pressed == 0 { mouseDownView = nil }
            let selector = event.type == .leftMouseUp ? "mouseUp:" : event.type == .rightMouseUp ? "rightMouseUp:" : "otherMouseUp:"
            Send.void(view?.objcObject ?? objcObject, selector, event.objcObject)
        case .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
            let view = mouseDownView ?? viewAt(event.locationInWindow)
            let selector = event.type == .leftMouseDragged ? "mouseDragged:"
                : event.type == .rightMouseDragged ? "rightMouseDragged:" : "otherMouseDragged:"
            Send.void(view?.objcObject ?? objcObject, selector, event.objcObject)
            track(event, moved: false)
        case .mouseMoved:
            track(event, moved: true)
            if acceptsMouseMovedEvents, let responder = firstResponderObject { Send.void(responder, "mouseMoved:", event.objcObject) }
        case .mouseEntered:
            if let owner = event.trackingArea?.as(NSTrackingArea.self)?.owner { Send.void(owner, "mouseEntered:", event.objcObject) }
        case .mouseExited:
            if let owner = event.trackingArea?.as(NSTrackingArea.self)?.owner { Send.void(owner, "mouseExited:", event.objcObject) }
        case .scrollWheel:
            guard !ignoresMouseEvents else { return }
            Send.void(viewAt(event.locationInWindow)?.objcObject ?? objcObject, "scrollWheel:", event.objcObject)
        case .keyDown:
            let responder = firstResponderObject ?? objcObject
            Trace.log("window \(windowNumber): key \(event.keyCode) down to \(NSObject(responder).describedByObject() ?? "?")")
            if event.modifierFlags & ModifierFlags.command != 0,
               contentView.map({ Send.bool($0.objcObject, "performKeyEquivalent:", event.objcObject) }) == true { return }
            if event.modifierFlags & (ModifierFlags.command | ModifierFlags.control) != 0, MenuBar.performKeyEquivalent(event) { return }
            Send.void(responder, "keyDown:", event.objcObject)
        case .keyUp:
            Send.void(firstResponderObject ?? objcObject, "keyUp:", event.objcObject)
        case .flagsChanged:
            Send.void(firstResponderObject ?? objcObject, "flagsChanged:", event.objcObject)
        default:
            break
        }
    }

    /// The deepest view at a point in the window's base coordinates.
    func viewAt(_ point: CGPoint) -> NSView? {
        guard let root = rootView, let hit = Send.hitTest(root.objcObject, point) else { return nil }
        return NSView.wrap(hit)
    }

    /// Tracking areas' owners hear the mouse move, enter and leave.
    func track(_ event: NSEvent, moved: Bool) {
        guard let root = rootView else { return }
        for view in root.allViews where view.windowObject == objcObject {
            for area in view.trackingAreas {
                let rect = area.options & 0x200 != 0 ? view.visibleRect() : area.rect
                let inside = !view.isHiddenOrHasHiddenAncestor() && rect.contains(view.fromWindow(event.locationInWindow))
                if inside != area.inside {
                    area.inside = inside
                    if area.options & 0x01 != 0, let owner = area.owner {
                        let crossing = NSEvent(inside ? .mouseEntered : .mouseExited, window: self, location: event.locationInWindow)
                        crossing.trackingArea = area
                        Send.void(owner, inside ? "mouseEntered:" : "mouseExited:", crossing.objcObject)
                    }
                }
                if moved, inside, area.options & 0x02 != 0, let owner = area.owner, owner != firstResponderObject || !acceptsMouseMovedEvents {
                    Send.void(owner, "mouseMoved:", event.objcObject)
                }
            }
        }
    }

    /// The window's own -mouseDown: and the like end the responder chain.
    /// A key no view took is a key equivalent of a view's, as AppKit's
    /// window has it (a button's digit in Calculator, without Command); a
    /// Tab otherwise moves the keyboard to the next key view (Shift-Tab to
    /// the one before).
    @ObjCMethod("keyDown:")
    override func keyDown(_ eventObject: NSObject?) {
        if let contentView, Send.bool(contentView.objcObject, "performKeyEquivalent:", eventObject?.objcObject) { return }
        guard let event = eventObject?.as(NSEvent.self),
              event.keyCode == 0x30 || event.charactersIgnoringModifiers == "\t" || event.charactersIgnoringModifiers == "\u{19}",
              event.modifierFlags & (ModifierFlags.command | ModifierFlags.option) == 0 else { return }
        selectKeyView(forward: event.modifierFlags & ModifierFlags.shift == 0)
    }

    // MARK: Key view loop

    // Outside keyboard traversal AppKit reports NSDirectSelection.
    @ObjCMethod("keyViewSelectionDirection") func keyViewSelectionDirection() -> Int { Self.selectionDirections[windowNumber] ?? 0 }
    @ObjCMethod("selectNextKeyView:") func selectNextKeyView(_ sender: NSObject?) { selectKeyView(forward: true) }
    @ObjCMethod("selectPreviousKeyView:") func selectPreviousKeyView(_ sender: NSObject?) { selectKeyView(forward: false) }
    @ObjCMethod("selectKeyViewFollowingView:")
    func selectKeyView(following view: NSView?) { selectKeyView(forward: true, from: view) }
    @ObjCMethod("selectKeyViewPrecedingView:")
    func selectKeyView(preceding view: NSView?) { selectKeyView(forward: false, from: view) }

    /// The keyboard to the key view after (or before) `start`, the first
    /// responder's view by default, round the loop.
    func selectKeyView(forward: Bool, from start: NSView? = nil) {
        // A window or responder can inspect the direction while focus changes.
        // Nested traversal must restore the direction of the outer request.
        let previous = Self.selectionDirections[windowNumber]
        Self.selectionDirections[windowNumber] = forward ? 1 : 2 // NSSelectingNext, NSSelectingPrevious
        defer { Self.selectionDirections[windowNumber] = previous }

        let responder = start ?? firstResponderObject.flatMap { NSObject($0).as(NSView.self) }
        if let responder, let linked = Send.object(responder.objcObject, forward ? "nextValidKeyView" : "previousValidKeyView"),
           let target = NSObject(linked).as(NSView.self), target.windowObject == objcObject,
           Send.bool(objcObject, "makeFirstResponder:", target.objcObject) { return }

        let views = keyViews()
        if Trace.enabled { Trace.log("window \(windowNumber): key views \(views.map { $0.describedByObject() ?? "?" })") }
        guard !views.isEmpty else { return }
        // The view that has the keyboard, or the one holding its responder
        // (a field editor in a text field).
        var current = responder
        var index: Int?
        while let view = current, index == nil {
            index = views.firstIndex { $0.objcObject == view.objcObject }
            current = view.superview
        }
        let next: NSView
        if let index {
            next = views[(index + (forward ? 1 : views.count - 1)) % views.count]
        } else {
            next = forward ? views[0] : views[views.count - 1]
        }
        Trace.log("window \(windowNumber): key view \(next.describedByObject() ?? "?")")
        _ = Send.bool(objcObject, "makeFirstResponder:", next.objcObject)
    }

    /// The views Tab goes through, as with macOS's default keyboard
    /// navigation: those that take typing or a selection (text fields and
    /// views, tables and outlines, web views), not buttons and other
    /// controls; shown and
    /// on screen; in reading order: rows from the top, and side by side
    /// from the left where they share their height (a window's columns).
    func keyViews() -> [NSView] {
        guard let root = rootView else { return [] }
        var found: [(view: NSView, frame: CGRect)] = []
        func visit(_ view: NSView) {
            guard !view.hidden else { return }
            if Send.bool(view.objcObject, "canBecomeKeyView"),
               view.as(NSControl.self) == nil || view.as(NSTextField.self) != nil || view.as(NSTableView.self) != nil {
                // What shows of it: a table scrolled in its clip view by
                // its visible rows, not its whole height.
                let frame = view.convert(view.visibleRect(), to: nil)
                if frame.width > 0, frame.height > 0 { found.append((view, frame)) }
            }
            for subview in view.subviews { visit(subview) }
        }
        visit(root)
        // Base coordinates: a larger y is higher in the window.
        return found.sorted { a, b in
            let overlap = min(a.frame.maxY, b.frame.maxY) - max(a.frame.minY, b.frame.minY)
            if overlap > min(a.frame.height, b.frame.height) / 2 { return a.frame.minX < b.frame.minX }
            return a.frame.maxY > b.frame.maxY
        }.map(\.view)
    }
}

/// NSPanel: a window for auxiliary content.
@ObjCClass("NSPanel")
open class NSPanel: NSWindow {
    @ObjCMethod("obscure") func obscure() { orderOut(nil) }

    @ObjCMethod("canBecomeMainWindow")
    override func canBecomeMainWindow() -> Bool { false }

    @ObjCMethod("setFloatingPanel:") func setFloatingPanel(_ value: Bool) {}
    @ObjCMethod("setBecomesKeyOnlyIfNeeded:") func setBecomesKeyOnlyIfNeeded(_ value: Bool) {}
    @ObjCMethod("setWorksWhenModal:") func setWorksWhenModal(_ value: Bool) {}
}


/// NSWindowController: owns a window, loaded from its nib (or a
/// storyboard's), and shows it.
@ObjCClass("NSWindowController")
open class NSWindowController: NSResponder {
    var window: NSWindow?
    var windowNibName: String?
    /// The nib's full path, when the controller was made with one.
    var windowNibFile: String?
    /// Not retained: File's Owner of the window's nib, when it isn't the controller.
    var windowNibOwner: UnsafeMutableRawPointer?
    var document: NSObject?
    var storyboard: NSStoryboard?
    var loadingWindow = false
    /// The nib has been loaded: once, even when it has no window (Xcode's
    /// modules' nibs give their views).
    var windowNibLoaded = false
    var shouldCascadeWindows = true
    var windowFrameAutosaveName = ""
    var pendingContentViewController: NSViewController?

    public required init() { super.init() }

    @ObjCMethod("initWithWindow:")
    public required init(window: NSWindow?) {
        super.init()
        self.window = window
        window?.windowControllerObject = objcObject
    }

    // The other initializers send -initWithWindow:, as AppKit's do, so a
    // subclass's designated initializer (a Swift class's property
    // defaults) runs.

    @ObjCMethod("init")
    func initialize() -> NSObject { initializeWindowController(window: nil) }

    @ObjCMethod("initWithWindowNibName:")
    func initialize(windowNibName: String?) -> NSObject { initialize(windowNibName: windowNibName, owner: nil) }

    @ObjCMethod("initWithWindowNibName:owner:")
    func initialize(windowNibName: String?, owner: NSObject?) -> NSObject {
        let initialized = initializeWindowController(window: nil)
        if let controller = initialized.as(NSWindowController.self) {
            controller.windowNibName = windowNibName
            controller.windowNibOwner = owner?.objcObject
        }
        return initialized
    }

    @ObjCMethod("windowNibName") func storedWindowNibName() -> String? { windowNibName }

    @ObjCMethod("initWithWindowNibPath:owner:")
    func initialize(windowNibPath: String?, owner: NSObject?) -> NSObject {
        let file = windowNibPath.map { String($0.split(separator: "/").last ?? "") } ?? ""
        let initialized = initialize(windowNibName: file.hasSuffix(".nib") ? String(file.dropLast(4)) : file, owner: owner)
        initialized.as(NSWindowController.self)?.windowNibFile = windowNibPath
        return initialized
    }

    public convenience init(windowNibName: String?, owner: NSObject? = nil) {
        self.init(window: nil)
        self.windowNibName = windowNibName
        windowNibOwner = owner?.objcObject
    }

    /// A storyboard's window controller: its window (a template) and the
    /// window's content view controller.
    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) {
        super.init()
        guard let coder else { return }
        let decoded = Coder(coder: coder)
        if let window = decoded.object("IBWindowTemplate")?.as(NSWindow.self) {
            self.window = window
            window.windowControllerObject = objcObject
        }
        pendingContentViewController = decoded.object("IBWindowTemplateContentViewController")?.as(NSViewController.self)
        windowFrameAutosaveName = decoded.string("NSWindowFrameAutosaveName") ?? ""
    }

    @ObjCMethod("window")
    func controllerWindow() -> NSWindow? {
        let hadWindow = window != nil
        loadWindowIfNeeded()
        if !hadWindow, window != nil { Send.void(objcObject, "synchronizeWindowTitleWithDocumentName") }
        return window
    }
    @ObjCMethod("setWindow:")
    func setWindow(_ window: NSWindow?) {
        self.window = window
        window?.windowControllerObject = objcObject
        if window != nil { Send.void(objcObject, "synchronizeWindowTitleWithDocumentName") }
    }
    @ObjCMethod("windowNibName") func controllerWindowNibName() -> String? { windowNibName }
    @ObjCMethod("windowNibPath") func windowNibPath() -> String? { windowNibFile }
    @ObjCMethod("isWindowLoaded") func isWindowLoaded() -> Bool { window != nil || windowNibLoaded }
    @ObjCMethod("loadWindow") func loadWindow() { loadWindowNib() }
    @ObjCMethod("setDocumentEdited:") func setDocumentEdited(_ edited: Bool) { window?.setDocumentEdited(edited) }
    @ObjCMethod("windowDidLoad") func windowDidLoad() {}
    @ObjCMethod("windowWillLoad") func windowWillLoad() {}

    @ObjCMethod("showWindow:")
    func showWindow(_ sender: NSObject?) {
        guard let window = controllerWindow() else { return }
        if let pending = pendingContentViewController, window.contentViewControllerObject == nil {
            window.setContentViewController(pending)
        }
        pendingContentViewController = nil
        Send.void(objcObject, "synchronizeWindowTitleWithDocumentName")
        Send.void(window.objcObject, "makeKeyAndOrderFront:", sender?.objcObject)
    }
    @ObjCMethod("close") func close() { window.map { Send.void($0.objcObject, "close") } }
    @ObjCMethod("document") func controllerDocument() -> NSObject? { document }
    @ObjCMethod("setDocument:")
    func setDocument(_ document: NSObject?) {
        self.document = document
        if document == nil {
            window?.setRepresentedURL(nil)
        } else if window != nil {
            Send.void(objcObject, "synchronizeWindowTitleWithDocumentName")
        }
    }
    @ObjCMethod("owner") func owner() -> NSObject? { windowNibOwner.map(NSObject.init) ?? self }
    @ObjCMethod("storyboard") func controllerStoryboard() -> NSStoryboard? { storyboard }
    @ObjCMethod("setStoryboard:") func setStoryboard(_ value: NSStoryboard?) { storyboard = value }
    @ObjCMethod("contentViewController")
    func contentViewController() -> NSViewController? { window?.contentViewControllerObject ?? pendingContentViewController }
    @ObjCMethod("setContentViewController:")
    func setContentViewController(_ controller: NSViewController?) {
        if let window = controllerWindow() { window.setContentViewController(controller) } else { pendingContentViewController = controller }
    }
    @ObjCMethod("shouldCascadeWindows") func controllerShouldCascadeWindows() -> Bool { shouldCascadeWindows }
    @ObjCMethod("setShouldCascadeWindows:") func setShouldCascadeWindows(_ value: Bool) { shouldCascadeWindows = value }
    @ObjCMethod("windowFrameAutosaveName") func controllerWindowFrameAutosaveName() -> String { windowFrameAutosaveName }
    @ObjCMethod("setWindowFrameAutosaveName:") func setWindowFrameAutosaveName(_ name: String?) { windowFrameAutosaveName = name ?? "" }
    @ObjCMethod("shouldCloseDocument") func shouldCloseDocument() -> Bool { false }
    @ObjCMethod("setShouldCloseDocument:") func setShouldCloseDocument(_ value: Bool) {}
    @ObjCMethod("synchronizeWindowTitleWithDocumentName")
    func synchronizeWindowTitleWithDocumentName() {
        guard let window, let document = document?.as(NSDocument.self) else { return }
        let name = document.sendDisplayName()
        let title = Send.object(objcObject, "windowTitleForDocumentDisplayName:", name.objCArgument())
        Send.void(window.objcObject, "setTitle:", title)
        Send.void(window.objcObject, "setRepresentedURL:", Send.object(document.objcObject, "fileURL"))
    }
    @ObjCMethod("windowTitleForDocumentDisplayName:") func windowTitle(forDocumentDisplayName name: String?) -> String? { name }
    @ObjCMethod("dismissController:") func dismissController(_ sender: NSObject?) { close() }
}

/// NSWindowController's messages, sent so subclasses' overrides run.
extension NSObject {
    @ObjCMethod("initWithWindow:")
    func initializeWindowController(window: NSWindow?) -> NSObject
}

/// The Xlib SDL draws X11 windows with, for what SDL doesn't do.
private struct XlibQueue {
    let sync: @convention(c) (UnsafeMutableRawPointer, Int32) -> Int32
    let checkTypedWindowEvent: @convention(c) (UnsafeMutableRawPointer, UInt, Int32, UnsafeMutablePointer<Int>) -> Int32

    // Without a window manager, hiding a focused dialog can leave X11
    // focus at None even after SDL raises the new key window. Respect
    // PointerRoot and any focus already assigned by the desktop.
    func restoreFocusIfUnassigned(_ window: SDLWindow) {
        let properties = SDL_GetWindowProperties(window.unsafePointer)
        let xid = UInt(truncatingIfNeeded: SDL_GetNumberProperty(properties, "SDL.window.x11.window", 0))
        guard let display = SDL_GetPointerProperty(properties, "SDL.window.x11.display", nil), xid != 0 else { return }
        var focused: UInt = 0
        var revert: Int32 = 0
        guard getInputFocus(display, &focused, &revert) != 0, focused == 0 else { return }
        _ = setInputFocus(display, xid, 2, 0) // RevertToParent, CurrentTime
        _ = sync(display, 0)
    }

    typealias GetFocus = @convention(c) (UnsafeMutableRawPointer, UnsafeMutablePointer<UInt>, UnsafeMutablePointer<Int32>) -> Int32
    typealias SetFocus = @convention(c) (UnsafeMutableRawPointer, UInt, Int32, UInt) -> Int32
    let getInputFocus: GetFocus
    let setInputFocus: SetFocus

    nonisolated(unsafe) static let shared: XlibQueue? = {
        guard let library = dlopen("libX11.so.6", RTLD_NOW | RTLD_NOLOAD),
              let get = dlsym(library, "XGetInputFocus"), let set = dlsym(library, "XSetInputFocus"),
              let sync = dlsym(library, "XSync"), let check = dlsym(library, "XCheckTypedWindowEvent") else { return nil }
        return XlibQueue(sync: unsafeBitCast(sync, to: (@convention(c) (UnsafeMutableRawPointer, Int32) -> Int32).self),
                         checkTypedWindowEvent: unsafeBitCast(check, to: (@convention(c) (UnsafeMutableRawPointer, UInt, Int32,
                                                                                            UnsafeMutablePointer<Int>) -> Int32).self),
                         getInputFocus: unsafeBitCast(get, to: GetFocus.self),
                         setInputFocus: unsafeBitCast(set, to: SetFocus.self))
    }()
}

/// Sheets and the windows they are attached to. A sheet shows as a window
/// of its own, centered under the top of its parent's. How it ends depends
/// on how it began: NSWindow's completion handler runs after the sheet is
/// put away; NSApplication's modal delegate is sent its did-end selector
/// with the sheet still up, and puts it away itself, as AppKit's did.
enum Sheets {
    enum Ending {
        case handler(ObjCBlock?)
        /// Delegate (not retained), selector, context.
        case delegate(UnsafeMutableRawPointer?, ObjCSelector?, UnsafeMutableRawPointer?)
    }

    struct Sheet {
        let sheet: NSWindow
        /// Nil for a sheet given no window: it is up on its own.
        let parent: NSWindow?
        let ending: Ending
    }

    nonisolated(unsafe) static var sheets: [Sheet] = []

    static func attached(to window: NSWindow) -> NSWindow? { sheets.first { $0.parent === window }?.sheet }
    static func parent(of window: NSWindow) -> NSWindow? { sheets.first { $0.sheet === window }?.parent }

    static func begin(_ sheet: NSWindow, on parent: NSWindow?, ending: Ending) {
        sheets.removeAll { $0.sheet === sheet }
        sheets.append(Sheet(sheet: sheet, parent: parent, ending: ending))
        guard let parent else {
            Send.void(sheet.objcObject, "makeKeyAndOrderFront:", nil)
            return
        }
        let size = sheet.frame.size
        sheet.place(CGRect(x: (parent.frame.midX - size.width / 2).rounded(), y: (parent.frame.maxY - 22 - size.height).rounded(),
                           width: size.width, height: size.height))
        Send.void(sheet.objcObject, "makeKeyAndOrderFront:", nil)
    }

    static func end(_ sheet: NSWindow, returnCode: Int) {
        guard let index = sheets.firstIndex(where: { $0.sheet === sheet }) else {
            sheet.orderOut(nil)
            return
        }
        let ended = sheets.remove(at: index)
        switch ended.ending {
        case .handler(let handler):
            sheet.orderOut(nil)
            if let parent = ended.parent {
                if parent === NSWindow.catalystHost { Windows.main = parent }
                else { Send.void(parent.objcObject, "makeKeyAndOrderFront:", nil) }
            }
            if let handler { Blocks.call(handler, returnCode) }
        case .delegate(let delegate, let selector, let context):
            if let delegate, let selector {
                typealias F = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer, Int, UnsafeMutableRawPointer?) -> Void
                unsafeBitCast(ObjCRuntime.msgSend, to: F.self)(delegate, selector.pointer, sheet.objcObject, returnCode, context)
            }
            if !sheet.visible { if let parent = ended.parent {
                if parent === NSWindow.catalystHost { Windows.main = parent }
                else { Send.void(parent.objcObject, "makeKeyAndOrderFront:", nil) }
            } }
        }
    }
}


@c(___NSHasDisplayScaleFactor)
public func NSHasDisplayScaleFactor() -> Bool { Screens.display.density != 1 }
