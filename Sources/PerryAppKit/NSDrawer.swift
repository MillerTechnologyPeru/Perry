import CPerryGeometry
import PerryObjCInterop

// NSDrawer: a panel that slides out of a window's edge. A window of Perry's
// can't have a window attached to it (a desktop's compositor places those),
// so an open drawer is its content view laid over its parent's content, at
// the edge it opens on, as wide (or tall) as its content size says.

/// NSDrawerState: closed 0, closing 1, open 2, opening 3. NSRectEdge:
/// minX 0, minY 1, maxX 2, maxY 3.
@ObjCClass("NSDrawer")
open class NSDrawer: NSResponder {
    var parentWindow: NSWindow?
    var drawerContentView: NSView?
    /// Not retained, as AppKit's.
    var delegateObject: UnsafeMutableRawPointer?
    var contentSize = CGSize(width: 200, height: 200)
    var minContentSize = CGSize.zero
    var maxContentSize = CGSize(width: 1_000_000, height: 1_000_000)
    var preferredEdge = 2
    var openEdge = 2
    var leadingOffset: CGFloat = 0
    var trailingOffset: CGFloat = 0
    var state = 0

    public required override init() { super.init() }

    @ObjCMethod("initWithContentSize:preferredEdge:")
    public required init(contentSize: CGSize, preferredEdge: Int) {
        super.init()
        self.contentSize = contentSize
        self.preferredEdge = preferredEdge
        openEdge = preferredEdge
    }

    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) {
        super.init()
        guard let coder else { return }
        let decoded = Coder(coder: coder)
        if decoded.has("NSContentSize") { contentSize = decoded.size("NSContentSize") }
        if decoded.has("NSMinContentSize") { minContentSize = decoded.size("NSMinContentSize") }
        if decoded.has("NSMaxContentSize") { maxContentSize = decoded.size("NSMaxContentSize") }
        preferredEdge = decoded.integer("NSPreferredEdge")
        openEdge = preferredEdge
        leadingOffset = decoded.double("NSLeadingOffset")
        trailingOffset = decoded.double("NSTrailingOffset")
        setParentWindow(decoded.object("NSParentWindow")?.as(NSWindow.self))
        delegateObject = decoded.object("NSDelegate")?.objcObject
    }

    @ObjCMethod("parentWindow") func drawerParentWindow() -> NSWindow? { parentWindow }
    @ObjCMethod("setParentWindow:")
    func setParentWindow(_ window: NSWindow?) {
        guard window?.objcObject != parentWindow?.objcObject else { return }
        if state != 0 { closeNow() }
        parentWindow?.attachedDrawers.removeAll { $0.object == nil || $0.object == objcObject }
        parentWindow = window
        window?.attachedDrawers.append(WeakObject(objcObject))
    }
    @ObjCMethod("contentView") func contentView() -> NSView? { drawerContentView }
    @ObjCMethod("setContentView:")
    func setContentView(_ view: NSView?) {
        let wasOpen = state == 2
        if wasOpen { closeNow() }
        drawerContentView = view
        if wasOpen { openNow() }
    }
    @ObjCMethod("delegate") func drawerDelegate() -> NSObject? { delegateObject.map(NSObject.init) }
    @ObjCMethod("setDelegate:") func setDelegate(_ value: NSObject?) { delegateObject = value?.objcObject }

    @ObjCMethod("contentSize") func drawerContentSize() -> CGSize { contentSize }
    @ObjCMethod("setContentSize:")
    func setContentSize(_ size: CGSize) {
        contentSize = size
        if state == 2 { layout() }
    }
    @ObjCMethod("minContentSize") func drawerMinContentSize() -> CGSize { minContentSize }
    @ObjCMethod("setMinContentSize:") func setMinContentSize(_ size: CGSize) { minContentSize = size }
    @ObjCMethod("maxContentSize") func drawerMaxContentSize() -> CGSize { maxContentSize }
    @ObjCMethod("setMaxContentSize:") func setMaxContentSize(_ size: CGSize) { maxContentSize = size }
    @ObjCMethod("leadingOffset") func drawerLeadingOffset() -> CGFloat { leadingOffset }
    @ObjCMethod("setLeadingOffset:") func setLeadingOffset(_ offset: CGFloat) { leadingOffset = offset }
    @ObjCMethod("trailingOffset") func drawerTrailingOffset() -> CGFloat { trailingOffset }
    @ObjCMethod("setTrailingOffset:") func setTrailingOffset(_ offset: CGFloat) { trailingOffset = offset }
    @ObjCMethod("preferredEdge") func drawerPreferredEdge() -> Int { preferredEdge }
    @ObjCMethod("setPreferredEdge:") func setPreferredEdge(_ edge: Int) { preferredEdge = edge }
    /// The edge it is open on, the preferred one when it is closed.
    @ObjCMethod("edge") func drawerEdge() -> Int { state == 0 ? preferredEdge : openEdge }
    @ObjCMethod("state") func drawerState() -> Int { state }

    @ObjCMethod("open") func open() { openOnEdge(preferredEdge) }
    @ObjCMethod("open:") func open(_ sender: NSObject?) { open() }
    @ObjCMethod("openOnEdge:") func openOnEdge(_ edge: Int) {
        guard state != 2, state != 3, parentWindow?.contentView != nil, drawerContentView != nil else { return }
        if Send.responds(delegateObject, "drawerShouldOpen:"), !Send.bool(delegateObject, "drawerShouldOpen:", objcObject) { return }
        openEdge = edge
        notify("NSDrawerWillOpenNotification", "drawerWillOpen:")
        openNow()
        notify("NSDrawerDidOpenNotification", "drawerDidOpen:")
    }
    @ObjCMethod("close") func close() {
        guard state == 2 || state == 3 else { return }
        if Send.responds(delegateObject, "drawerShouldClose:"), !Send.bool(delegateObject, "drawerShouldClose:", objcObject) { return }
        notify("NSDrawerWillCloseNotification", "drawerWillClose:")
        closeNow()
        notify(AppKitNames.NSDrawerDidCloseNotification, "drawerDidClose:")
    }
    @ObjCMethod("close:") func close(_ sender: NSObject?) { close() }
    @ObjCMethod("toggle:") func toggle(_ sender: NSObject?) {
        if state == 2 || state == 3 { close() } else { open() }
    }

    /// Posts `name` and tells the delegate, which `selector` is for.
    private func notify(_ name: String, _ selector: String) {
        let notification = NSNotification.make(name: name, object: self)
        NSNotificationCenter.defaultCenter().post(notification)
        if Send.responds(delegateObject, selector) { Send.void(delegateObject, selector, notification.objcObject) }
    }

    /// The content view put over the parent's content, at the open edge.
    private func openNow() {
        guard let host = parentWindow?.contentView, let view = drawerContentView else { return }
        view.removeFromSuperview()
        host.addSubview(view)
        state = 2
        layout()
    }

    private func closeNow() {
        drawerContentView?.removeFromSuperview()
        state = 0
    }

    /// The content view's frame in the parent's content: a strip along the
    /// edge, its length less the offsets along it.
    private func layout() {
        guard let host = parentWindow?.contentView, let view = drawerContentView else { return }
        let bounds = CGRect(origin: .zero, size: host.frame.size)
        let width = min(max(contentSize.width, minContentSize.width), maxContentSize.width)
        let height = min(max(contentSize.height, minContentSize.height), maxContentSize.height)
        let along = max(0, (openEdge == 0 || openEdge == 2 ? bounds.height : bounds.width) - leadingOffset - trailingOffset)
        switch openEdge {
        case 0:
            view.setFrame(CGRect(x: bounds.minX, y: bounds.minY + trailingOffset, width: min(width, bounds.width), height: along))
            view.autoresizingMask = 16 | 4
        case 1:
            view.setFrame(CGRect(x: bounds.minX + leadingOffset, y: bounds.minY, width: along, height: min(height, bounds.height)))
            view.autoresizingMask = 2 | 32
        case 3:
            view.setFrame(CGRect(x: bounds.minX + leadingOffset, y: bounds.maxY - min(height, bounds.height), width: along, height: min(height, bounds.height)))
            view.autoresizingMask = 2 | 8
        default:
            let strip = min(width, bounds.width)
            view.setFrame(CGRect(x: bounds.maxX - strip, y: bounds.minY + trailingOffset, width: strip, height: along))
            view.autoresizingMask = 16 | 1
        }
    }
}
