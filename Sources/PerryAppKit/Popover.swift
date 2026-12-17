import CPerryGeometry
import PerryObjCInterop

// NSPopover: a view controller's view shown beside a rectangle of another
// view. It shows in a window of its own with round corners and an arrow to
// the rectangle, against the edge it prefers or, where the screen has no
// room there, another, and with no animation. The window is a popup of the
// view's, so that it moves with it and a Wayland compositor puts it where
// it belongs. It closes when told to (or when its delegate agrees to
// -performClose:). A transient or semitransient one also closes when its
// window stops being the key window, or the mouse is pressed in the
// window it belongs to.

@ObjCConstants
enum PopoverNames {
    static let NSPopoverWillShowNotification = "NSPopoverWillShowNotification"
    static let NSPopoverDidShowNotification = "NSPopoverDidShowNotification"
    static let NSPopoverWillCloseNotification = "NSPopoverWillCloseNotification"
    static let NSPopoverDidCloseNotification = "NSPopoverDidCloseNotification"
    static let NSPopoverCloseReasonKey = "NSPopoverCloseReasonKey"
    static let NSPopoverCloseReasonStandard = "NSPopoverCloseReasonStandard"
    static let NSPopoverCloseReasonDetachToWindow = "NSPopoverCloseReasonDetachToWindow"
}

/// A popover's window: the content view, with AppKit's margin around it for
/// the arrow and the shadow.
@ObjCClass("_NSPopoverWindow")
final class PopoverWindow: NSWindow {
    static let margin: CGFloat = 13

    private let parentReference = WeakObject()
    /// Not retained: the popover showing it.
    var popover: UnsafeMutableRawPointer?

    override var popoverMargin: CGFloat { Self.margin }
    override var popoverParent: NSWindow? { parentReference.object.map { NSWindow.objCInstance($0, ownership: .retain) } }

    var shownPopover: NSPopover? { popover.map { NSPopover.objCInstance($0, ownership: .retain) } }

    func belong(to window: NSWindow) { parentReference.object = window.objcObject }

    @ObjCMethod("canBecomeMainWindow") override func canBecomeMainWindow() -> Bool { false }

    /// The desktop closes it as its popover would.
    @ObjCMethod("performClose:") override func performClose(_ sender: NSObject?) {
        if let shownPopover { shownPopover.performClose(sender) } else { super.performClose(sender) }
    }

    /// It stays against what it points at.
    override func sizedByConstraints(to size: CGSize) {
        super.sizedByConstraints(to: size)
        shownPopover?.placeWindow(content: CGSize(width: size.width - 2 * Self.margin, height: size.height - 2 * Self.margin))
    }
}

/// What a popover is drawn on: its shape, the arrow on one side.
@ObjCClass("NSPopoverFrame")
final class PopoverFrameView: NSView {
    static let radius: CGFloat = 10
    /// Half the arrow's width where it leaves the side.
    static let arrow: CGFloat = 13

    /// The side the arrow is on, an NSRectEdge, and its tip's place along it.
    var side = 0
    var tip: CGFloat = 0

    public required init() { super.init() }
    @ObjCMethod("initWithFrame:") public required init(frame: CGRect) { super.init(frame: frame) }
    @ObjCMethod("initWithCoder:") public required init(coder: NSObject?) { super.init(coder: coder) }

    func point(side: Int, tip: CGFloat) {
        guard side != self.side || tip != self.tip else { return }
        (self.side, self.tip) = (side, tip)
        setNeedsDisplay(true)
    }

    /// The outline, around the corners counterclockwise from the bottom
    /// left's end, with the arrow in its side.
    private func outline() -> CG.Ref {
        guard CG.ready, let path = CG.pathCreateMutable() else { return nil }
        let margin = PopoverWindow.margin, radius = Self.radius, half = Self.arrow
        let body = bounds.insetBy(dx: margin, dy: margin)
        func line(_ x: CGFloat, _ y: CGFloat) { CG.pathAddLineToPoint(path, nil, x, y) }
        func curve(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat, _ x: CGFloat, _ y: CGFloat) {
            CG.pathAddCurveToPoint(path, nil, x1, y1, x2, y2, x, y)
        }
        func corner(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat) {
            CG.pathAddArcToPoint(path, nil, x1, y1, x2, y2, radius)
        }
        /// The arrow: `along` is the way the outline goes, `out` the way
        /// the arrow points, from where its tip is over the side.
        func arrow(_ x: CGFloat, _ y: CGFloat, along: (CGFloat, CGFloat), out: (CGFloat, CGFloat)) {
            func place(_ a: CGFloat, _ o: CGFloat) -> (CGFloat, CGFloat) { (x + along.0 * a + out.0 * o, y + along.1 * a + out.1 * o) }
            let start = place(-half, 0), up = place(-half * 0.55, 0), near = place(-half * 0.35, margin - 1), top = place(0, margin - 1)
            let far = place(half * 0.35, margin - 1), down = place(half * 0.55, 0), end = place(half, 0)
            line(start.0, start.1)
            curve(up.0, up.1, near.0, near.1, top.0, top.1)
            curve(far.0, far.1, down.0, down.1, end.0, end.1)
        }
        CG.pathMoveToPoint(path, nil, body.minX + radius, body.minY)
        if side == 1 { arrow(tip, body.minY, along: (1, 0), out: (0, -1)) }
        corner(body.maxX, body.minY, body.maxX, body.maxY)
        if side == 2 { arrow(body.maxX, tip, along: (0, 1), out: (1, 0)) }
        corner(body.maxX, body.maxY, body.minX, body.maxY)
        if side == 3 { arrow(tip, body.maxY, along: (-1, 0), out: (0, 1)) }
        corner(body.minX, body.maxY, body.minX, body.minY)
        if side == 0 { arrow(body.minX, tip, along: (0, -1), out: (-1, 0)) }
        corner(body.minX, body.minY, body.maxX, body.minY)
        CG.pathCloseSubpath(path)
        return path
    }

    @ObjCMethod("drawRect:")
    override func draw(_ rect: CGRect) {
        guard let context = NSGraphicsContext.currentCG else { return }
        let dark = Appearances.currentIsDark
        let shadow = NSColor(white: 0, alpha: dark ? 0.5 : 0.3)
        CG.saveGState(context)
        withExtendedLifetime(shadow) { CG.setShadowWithColor(context, CGSize(width: 0, height: -2), 8, shadow.cgColorRef) }
        CG.fill(outline(), NSColor.windowBackgroundColor(), in: context)
        CG.restoreGState(context)
        CG.stroke(outline(), NSColor(white: dark ? 1 : 0, alpha: dark ? 0.25 : 0.15), in: context)
    }
}

@ObjCClass("NSPopover")
open class NSPopover: NSResponder {
    var contentViewController: NSViewController?
    var contentSize = CGSize.zero
    /// NSPopoverBehavior: application-defined 0, transient 1, semitransient 2.
    var behavior = 0
    var animates = true
    var appearance: NSObject?
    /// Not retained.
    var delegateObject: UnsafeMutableRawPointer?
    var positioningRect = CGRect.zero
    var popoverWindow: PopoverWindow?
    private let positioningView = WeakObject()
    private var preferredEdge = 1

    @ObjCMethod("contentViewController") func popoverContentViewController() -> NSViewController? { contentViewController }
    @ObjCMethod("setContentViewController:") func setContentViewController(_ value: NSViewController?) { contentViewController = value }

    /// The size set or, once it has been shown without one, the one its
    /// content view had then.
    @ObjCMethod("contentSize") func popoverContentSize() -> CGSize { contentSize }

    @ObjCMethod("setContentSize:")
    func setContentSize(_ value: CGSize) {
        contentSize = value
        placeWindow(content: value)
    }

    @ObjCMethod("behavior") func popoverBehavior() -> Int { behavior }
    @ObjCMethod("setBehavior:") func setBehavior(_ value: Int) { behavior = value }
    @ObjCMethod("animates") func popoverAnimates() -> Bool { animates }
    @ObjCMethod("setAnimates:") func setAnimates(_ value: Bool) { animates = value }
    @ObjCMethod("appearance") func popoverAppearance() -> NSObject? { appearance }
    @ObjCMethod("setAppearance:") func setAppearance(_ value: NSObject?) { appearance = value }
    @ObjCMethod("effectiveAppearance") func effectiveAppearance() -> NSObject { appearance ?? NSAppearance.currentAppearance() }
    @ObjCMethod("delegate") func popoverDelegate() -> NSObject? { delegateObject.map(NSObject.init) }
    @ObjCMethod("setDelegate:") func setDelegate(_ value: NSObject?) { delegateObject = value?.objcObject }
    @ObjCMethod("isShown") func isShown() -> Bool { popoverWindow != nil }
    @ObjCMethod("isDetached") func isDetached() -> Bool { false }
    @ObjCMethod("positioningRect") func popoverPositioningRect() -> CGRect { positioningRect }
    @ObjCMethod("setPositioningRect:") func setPositioningRect(_ value: CGRect) { positioningRect = value }

    /// Shows the content against `rect` of `view` (its bounds when empty),
    /// on the preferred NSRectEdge (min x 0, min y 1, max x 2, max y 3, in
    /// the view's coordinates), centered along it.
    @ObjCMethod("showRelativeToRect:ofView:preferredEdge:")
    func show(relativeTo rect: CGRect, of view: NSView?, preferredEdge: UInt) {
        guard let controller = contentViewController, let view, let window = view.window, controller.view() != nil else { return }
        if popoverWindow != nil { close() }
        positioningRect = rect == .zero ? view.bounds : rect
        positioningView.object = view.objcObject
        self.preferredEdge = Int(preferredEdge)
        notify("popoverWillShow:", PopoverNames.NSPopoverWillShowNotification)
        // A size with nothing in one direction is none.
        if contentSize.width == 0 || contentSize.height == 0 {
            contentSize = controller.view()?.frame.size ?? .zero
            if contentSize.width <= 0 || contentSize.height <= 0 { contentSize = CGSize(width: 320, height: 320) }
        }
        let size = CGSize(width: max(contentSize.width, 1), height: max(contentSize.height, 1))
        let shown = PopoverWindow(contentRect: CGRect(origin: .zero, size: size).insetBy(dx: -PopoverWindow.margin, dy: -PopoverWindow.margin),
                                  styleMask: 0, backing: 2, defer: false)
        shown.releasedWhenClosed = false
        shown.belong(to: window)
        shown.popover = objcObject
        shown.setOpaque(false)
        shown.setBackgroundColor(NSColor.clearColor())
        shown.setAppearance(appearance ?? window.windowAppearance())
        shown.installFrameView(PopoverFrameView(frame: CGRect(origin: .zero, size: shown.frame.size)))
        shown.setContentViewController(controller)
        popoverWindow = shown
        placeWindow(content: size)
        Self.showing.append(objcObject)
        shown.makeKeyAndOrderFront(nil)
        notify("popoverDidShow:", PopoverNames.NSPopoverDidShowNotification)
    }

    /// Puts the window against what it points at, for content of a size: on
    /// the edge preferred, the one across from it or another, the first the
    /// screen has room on.
    func placeWindow(content: CGSize) {
        guard let shown = popoverWindow, let object = positioningView.object else { return }
        let view = NSView.wrap(object)
        guard let window = view.window else { return }
        let anchor = window.convertRect(toScreen: view.convert(positioningRect, to: nil))
        var edge = preferredEdge
        // A flipped view's min y is its top, which is max y on the screen.
        if view.flipped, edge == 1 || edge == 3 { edge = 4 - edge }
        let margin = PopoverWindow.margin
        let size = CGSize(width: content.width + 2 * margin, height: content.height + 2 * margin)
        let screen = NSScreen.mainScreen()?.visibleFrame() ?? window.frame
        func frame(_ edge: Int) -> CGRect {
            switch edge {
            case 0: CGRect(x: anchor.minX - size.width, y: anchor.midY - size.height / 2, width: size.width, height: size.height)
            case 2: CGRect(x: anchor.maxX, y: anchor.midY - size.height / 2, width: size.width, height: size.height)
            case 3: CGRect(x: anchor.midX - size.width / 2, y: anchor.maxY, width: size.width, height: size.height)
            default: CGRect(x: anchor.midX - size.width / 2, y: anchor.minY - size.height, width: size.width, height: size.height)
            }
        }
        /// Along the side it's on, it can move to stay on the screen.
        func fits(_ edge: Int) -> Bool {
            let rect = frame(edge)
            return edge == 0 || edge == 2 ? rect.minX >= screen.minX && rect.maxX <= screen.maxX
                : rect.minY >= screen.minY && rect.maxY <= screen.maxY
        }
        edge = [edge, (edge + 2) % 4, (edge + 1) % 4, (edge + 3) % 4].first(where: fits) ?? edge
        var place = frame(edge)
        place.origin.x = max(screen.minX - margin, min(place.minX, screen.maxX + margin - place.width))
        place.origin.y = max(screen.minY - margin, min(place.minY, screen.maxY + margin - place.height))
        place.origin = CGPoint(x: place.minX.rounded(.down), y: place.minY.rounded(.down))
        shown.setFrame(place, display: true)
        let sideways = edge == 0 || edge == 2
        let length = sideways ? place.height : place.width
        let end = margin + PopoverFrameView.radius + PopoverFrameView.arrow
        let tip = sideways ? anchor.midY - place.minY : anchor.midX - place.minX
        (shown.frameView as? PopoverFrameView)?.point(side: (edge + 2) % 4, tip: max(end, min(tip, length - end)))
    }

    /// The window popovers belong to had the mouse pressed in it, or went:
    /// they close, but for the application's own in the first case.
    static func parentClicked(_ window: NSWindow) {
        for object in showing {
            let popover = NSPopover.objCInstance(object, ownership: .retain)
            if popover.behavior != 0, popover.popoverWindow?.popoverParent === window { popover.performClose(nil) }
        }
    }

    static func parentGoing(_ window: NSWindow) {
        for object in showing {
            let popover = NSPopover.objCInstance(object, ownership: .retain)
            if popover.popoverWindow?.popoverParent === window { popover.close() }
        }
    }

    /// The popovers that are showing. Not retained.
    nonisolated(unsafe) private static var showing: [UnsafeMutableRawPointer] = []

    /// A window lost the keyboard to something that isn't the app's: the
    /// popover it shows closes, unless it's application-defined.
    static func windowLostFocus(_ window: NSWindow) {
        for object in showing {
            let popover = NSPopover.objCInstance(object, ownership: .retain)
            if popover.popoverWindow === window, popover.behavior != 0 { popover.performClose(nil) }
        }
    }

    /// Closes it, if its delegate (-popoverShouldClose:) agrees.
    @ObjCMethod("performClose:")
    func performClose(_ sender: NSObject?) {
        if Send.responds(delegateObject, "popoverShouldClose:"), !Send.bool(delegateObject, "popoverShouldClose:", objcObject) { return }
        close()
    }

    @ObjCMethod("close")
    func close() {
        guard let shown = popoverWindow else { return }
        notify("popoverWillClose:", PopoverNames.NSPopoverWillCloseNotification)
        popoverWindow = nil
        Self.showing.removeAll { $0 == objcObject }
        let wasKey = Windows.key === shown
        shown.popover = nil
        shown.close()
        if wasKey, let parent = shown.popoverParent, parent.visible { parent.makeKeyWindow() }
        notify("popoverDidClose:", PopoverNames.NSPopoverDidCloseNotification)
    }

    /// The notification, to the delegate and then the default center; its
    /// close reason is the standard one.
    private func notify(_ selector: String, _ name: String) {
        var userInfo: NSObject?
        if name == PopoverNames.NSPopoverWillCloseNotification || name == PopoverNames.NSPopoverDidCloseNotification {
            let info = NSMutableDictionary.empty()
            info.set(NSObject(PopoverNames.NSPopoverCloseReasonStandardObject), forKey: PopoverNames.NSPopoverCloseReasonKey)
            userInfo = info
        }
        let notification = NSNotification.make(name: name, object: self, userInfo: userInfo)
        if Send.responds(delegateObject, selector) { Send.void(delegateObject, selector, notification.objcObject) }
        NSNotificationCenter.defaultCenter().post(notification)
    }
}
