import CPerryCarbon
import Graphite2D
import GraphiteCore
import GraphiteViews

// The view behind each control: GraphiteViews keeps which is in which, where
// each is and its state, and what is told of a change. The fields of the C
// control are copies of it, brought up to date before a handler is told.

typealias Control = UnsafeMutablePointer<carbon_control>
public typealias ControlRef = UnsafeMutablePointer<carbon_control>
typealias Window = UnsafeMutablePointer<carbon_window>

/// A four-character code's number.
func code(_ text: StaticString) -> UInt32 {
    text.withUTF8Buffer { $0.reduce(0) { $0 << 8 | UInt32($1) } }
}

// MARK: - Events

/// An event to send to a view's handlers.
struct ViewEvent: ~Copyable {
    static let control = code("cntl"), object = code("hiob")
    static let direct = code("----"), part = code("cprt")

    let pointer: UnsafeMutableRawPointer?

    init(_ type: UInt32, _ kind: UInt32) { pointer = carbon_event_make(type, kind) }

    /// A control's, whose direct object it is.
    init(_ kind: UInt32, to control: Control) {
        self.init(Self.control, kind)
        put(Self.direct, code("ctrl"), control)
    }

    deinit { carbon_event_drop(pointer) }

    func put<Value>(_ name: UInt32, _ type: UInt32, _ value: Value) {
        withUnsafeBytes(of: value) { carbon_event_put(pointer, name, type, $0.count, $0.baseAddress) }
    }

    func take<Value>(_ name: UInt32, _ type: UInt32, _ initial: Value) -> Value? {
        var value = initial
        let found = withUnsafeMutableBytes(of: &value) { carbon_event_take(pointer, name, type, $0.count, $0.baseAddress) }
        return found != 0 ? value : nil
    }

    func take(_ name: UInt32) -> ViewPart? { take(name, Self.part, Int16(0)).map(ViewPart.init) }

    @discardableResult
    func send(to control: Control) -> Int32 { carbon_event_send(pointer, control.pointee.target) }
}

// MARK: - The view

final class ControlView: ViewHandler {

    let control: Control
    let view: View
    /// For a window's root view.
    var window: WindowViews?
    var trackingAreas: [TrackingArea] = []
    /// HIViewSetImageContent's: its type, and what it is.
    var image: (type: Int16, content: UnsafeMutableRawPointer)?
    /// What StandardControls.swift keeps for it.
    private(set) lazy var standard = StandardControl()
    var isDisposing = false
    /// While it is taken out of another, which nobody is told hides it.
    var isLeaving = false
    private var lastHilite = ViewPart.none

    init(_ control: Control, _ view: View) {
        self.control = control
        self.view = view
        view.handler = self
        control.pointee.model = Unmanaged.passRetained(self).toOpaque()
    }

    static func of(_ control: Control?) -> ControlView? {
        guard let control, let model = control.pointee.model else { return nil }
        return Unmanaged<ControlView>.fromOpaque(model).takeUnretainedValue()
    }

    static func of(_ view: View?) -> ControlView? { view?.handler as? ControlView }

    /// Whether a program draws it.
    var isCustom: Bool { carbon_control_is_custom(control) }
    private var isIdle: Bool { carbon_target_is_idle(control.pointee.target) }

    var owner: Window? { Self.of(view.tree?.root)?.window?.window }

    // MARK: Copies

    /// Brings the control up to date with its view.
    func copyState() {
        control.pointee.parent = Self.of(view.superview)?.control
        control.pointee.window = owner
        control.pointee.visible = view.isVisibleItself
        control.pointee.enabled = view.isEnabledItself
        control.pointee.active = view.isActiveItself
        control.pointee.value = view.value
        control.pointee.minimum = view.minimum
        control.pointee.maximum = view.maximum
        control.pointee.viewSize = view.viewSize
        control.pointee.hilite = UInt8(truncatingIfNeeded: view.hilite.rawValue)
    }

    /// Where it is in its window's content, or in the outermost view it is in.
    private func copyPlace() {
        var frame = view.frame
        if view.tree?.isCompositing ?? true {
            let content = view.tree?.content
            let delta = (try? View.offset(from: view, to: content)) ?? .zero
            frame.origin = view.bounds.origin + delta - (content?.bounds.origin ?? .zero)
        }
        control.pointee.bounds = Rect(frame.pixels)
        let origin = view.bounds.origin
        control.pointee.origin = Point(v: Int16(clamping: Int(origin.y.rounded(.down))), h: Int16(clamping: Int(origin.x.rounded(.down))))
    }

    /// Those in it move with it.
    func placeAll(redraws: Bool = true) {
        for each in view.descendants {
            guard let other = Self.of(each) else { continue }
            other.copyPlace()
            carbon_control_show_place(other.control)
            if redraws { other.mustDraw() }
        }
    }

    /// All there is of it and those in it, after it has gone somewhere.
    func copyAll() {
        for each in view.descendants {
            guard let other = Self.of(each) else { continue }
            other.copyState()
            other.copyPlace()
        }
    }

    /// Whether AppKit shows them, and lets the user choose them.
    func showState() {
        for each in view.descendants {
            guard let other = Self.of(each), !other.control.pointee.isRoot else { continue }
            let hidden = each.ancestors.contains { !$0.isVisibleItself }
            carbon_control_show_state(other.control, hidden, each.isEnabled && each.isActive)
        }
    }

    /// A program's view in a window that composites is drawn again when it is
    /// idle, without the program saying so.
    func mustDraw() {
        guard isCustom, view.tree?.isCompositing == true, view.isVisible else { return }
        carbon_region_dispose(control.pointee.damage)
        control.pointee.damage = nil
        control.pointee.needsDisplay = true
    }

    // MARK: ViewHandler

    func view(_ view: View, did change: ViewChange) {
        copyState()
        switch change {
        case .bounds(let what, from: let old, to: let new):
            placeAll()
            Self.of(view.superview)?.mustDraw()
            send(154) { event in
                event.put(code("attr"), code("magn"), what.rawValue)
                event.put(code("orct"), code("qdrt"), Rect(old))
                event.put(code("prct"), code("qdrt"), Rect(old))
                event.put(code("crct"), code("qdrt"), Rect(new))
            }
        case .owningWindow(from: let old, to: _):
            let from = Self.of(old?.root)?.window?.window, to = owner
            copyPlace()
            carbon_control_attach(control, to)
            mustDraw()
            guard !isDisposing else { return }
            send(159) { event in
                // Unused, but documented: iTunes fails without it.
                event.put(code("attr"), code("magn"), UInt32(0))
                event.put(code("coow"), code("wind"), from)
                event.put(code("ccow"), code("wind"), to)
            }
        case .addedSubview(let other), .removingSubview(let other):
            let isAdding = change == .addedSubview(other)
            if isAdding, let child = Self.of(other) { child.copyAll() } else { mustDraw() }
            send(isAdding ? 152 : 153) { $0.put(code("csub"), code("ctrl"), Self.of(other)?.control) }
        case .value:
            carbon_control_show_value(control)
            mustDraw()
            send(151)
        case .text:
            mustDraw()
            send(158)
        case .hilite:
            let old = lastHilite
            lastHilite = view.hilite
            carbon_control_show_hilite(control)
            mustDraw()
            send(160) { event in
                event.put(code("copc"), ViewEvent.part, old.rawValue)
                event.put(code("cnpc"), ViewEvent.part, view.hilite.rawValue)
            }
        case .enabled:
            mustDraw()
            send(161)
        case .activated:
            mustDraw()
            send(9)
        case .deactivated:
            mustDraw()
            send(10)
        case .visibility:
            if view.isVisible { mustDraw() } else { Self.of(view.superview)?.mustDraw() }
            guard !view.ancestors.contains(where: { Self.of($0)?.isLeaving == true }) else { return }
            send(157)
        }
    }

    private func send(_ kind: UInt32, _ fill: (borrowing ViewEvent) -> Void = { _ in }) {
        guard !isIdle else { return }
        let event = ViewEvent(kind, to: control)
        fill(event)
        event.send(to: control)
    }

    func view(_ view: View, drawIn area: Graphite2D.Region) {
        guard let owner, !control.pointee.isRoot else { return }
        guard isCustom else {
            carbon_control_redisplay(control)
            return
        }
        carbon_region_dispose(control.pointee.damage)
        control.pointee.damage = nil
        control.pointee.needsDisplay = false
        let damage = Regions.make(area)
        carbon_draw_control_event(owner, control.pointee.target, control, control.pointee.bounds, control.pointee.origin, damage, nil)
        carbon_region_dispose(damage)
    }

    func view(_ view: View, partAt point: ViewPoint) -> ViewPart {
        let isInside = view.bounds.contains(point)
        guard isCustom else {
            guard isInside, !control.pointee.isRoot, let content = contentPoint(point) else { return isInside ? ViewPart(rawValue: 1) : .none }
            return ViewPart(rawValue: carbon_control_part(control, content))
        }
        if !isIdle {
            let event = ViewEvent(3, to: control)
            event.put(code("mloc"), code("hipt"), HIPoint(point))
            if event.send(to: control) == 0, let part = event.take(ViewEvent.part) { return part }
        }
        return isInside ? ViewPart(rawValue: 1) : .none
    }

    func view(_ view: View, regionOf part: ViewPart) -> Graphite2D.Region? {
        guard !isIdle, let region = Regions.make(Graphite2D.Region()) else { return nil }
        defer { carbon_region_dispose(region) }
        let event = ViewEvent(101, to: control)
        event.put(ViewEvent.part, ViewEvent.part, part.rawValue)
        // A region is wanted, not a shape.
        event.put(code("cpsh"), code("bool"), UInt8(0))
        event.put(code("crgn"), code("rgnh"), region)
        return event.send(to: control) == 0 ? Regions.load(region) : nil
    }

    func view(_ view: View, setFocus part: ViewPart) -> ViewPart? {
        guard isCustom else {
            if part == .none {
                if let owner, carbon_control_is_editing(control) { carbon_window_end_editing(owner) }
                return ViewPart.none
            }
            // A field has one part, so there is no next after it.
            if view.tree?.focusPart(of: view) != ViewPart.none, part == .next || part == .previous { return nil }
            return carbon_control_edit(control) ? ViewPart(rawValue: 5) : nil
        }
        guard !isIdle else { return nil }
        let event = ViewEvent(7, to: control)
        event.put(ViewEvent.part, ViewEvent.part, part.rawValue)
        event.put(code("cfev"), code("bool"), UInt8(0))
        guard event.send(to: control) == 0 else { return nil }
        return event.take(ViewEvent.part)
    }

    /// A point of the view's coordinates in its window's content.
    func contentPoint(_ point: ViewPoint) -> Point? {
        let origin = control.pointee.origin, bounds = control.pointee.bounds
        return Point(v: Int16(clamping: Int(point.y.rounded(.down)) + Int(bounds.top) - Int(origin.v)),
                     h: Int16(clamping: Int(point.x.rounded(.down)) + Int(bounds.left) - Int(origin.h)))
    }

    /// And the other way.
    func viewPoint(_ point: Point) -> ViewPoint {
        let origin = control.pointee.origin, bounds = control.pointee.bounds
        return ViewPoint(x: Double(Int(point.h) - Int(bounds.left) + Int(origin.h)), y: Double(Int(point.v) - Int(bounds.top) + Int(origin.v)))
    }
}

private extension carbon_control {
    /// kHIViewWindowContentID's.
    var isContent: Bool { signature == code("wind") && identifier == 1 }
}

extension HIPoint {
    init(_ point: ViewPoint) { self.init(x: CGFloat(point.x), y: CGFloat(point.y)) }
}

extension ViewPoint {
    init(_ point: HIPoint) { self.init(x: Double(point.x), y: Double(point.y)) }
}

extension ViewRect {
    init(_ rect: HIRect) {
        self.init(x: Double(rect.origin.x), y: Double(rect.origin.y), width: Double(rect.size.width), height: Double(rect.size.height))
    }
}

extension HIRect {
    init(_ rect: ViewRect) {
        self.init(origin: HIPoint(rect.origin), size: HISize(width: CGFloat(rect.size.width), height: CGFloat(rect.size.height)))
    }
}

// MARK: - Windows

final class WindowViews {

    let window: Window
    let tree: ViewTree
    /// Its root and content views and those of its frame, which are its own.
    private(set) var own: [ControlView] = []
    /// A program's own frame, if it has one.
    weak var frame: ControlView?

    init?(_ window: Window) {
        let isCompositing = window.pointee.attributes & (1 << 19) != 0
        let place = Self.place(of: window)
        self.window = window
        tree = ViewTree(structure: place.structure, content: place.content, isCompositing: isCompositing)
        guard let root = carbon_control_make_root(window, code("wfrm")) else { return nil }
        own.append(ControlView(root, tree.root))
        own[0].window = self
        window.pointee.rootView = root
        window.pointee.contentView = root
        if let content = tree.content, let control = carbon_control_make_root(window, code("cnvw")) {
            own.append(ControlView(control, content))
            window.pointee.contentView = control
            identify(control, 1)
            addFrame()
        }
        for each in own { each.copyAll() }
        tree.isVisible = window.pointee.visible
    }

    private func identify(_ control: Control, _ number: Int32) {
        control.pointee.signature = code("wind")
        control.pointee.identifier = number
    }

    /// What has the window's contents: the view its frame has for them, when
    /// a program gives the frame. Then nothing is in the one made here.
    var content: ControlView? {
        let given = frame.flatMap { frame in
            frame.view.tree === tree ? frame.view.descendants.lazy.compactMap { ControlView.of($0) }.first { $0.control.pointee.isContent } : nil
        }
        guard let given else { return ControlView.of(tree.content) }
        if let made = tree.content, made.subviews.isEmpty { try? made.changeFeatures(set: .ignoresClicks, clear: []) }
        return given
    }

    /// The title bar's buttons and the grow box, which AppKit draws.
    private func addFrame() {
        let attributes = window.pointee.attributes, size = tree.root.frame.size
        let boxes: [(attribute: UInt32, number: Int32, kind: UInt32, frame: ViewRect)] = [
            (1, 2, code("wbut"), ViewRect(x: 8, y: 4, width: 14, height: 16)),
            (8, 3, code("wbut"), ViewRect(x: 29, y: 4, width: 14, height: 16)),
            (6, 4, code("wbut"), ViewRect(x: 50, y: 4, width: 14, height: 16)),
            (16, 7, code("grow"), ViewRect(x: size.width - 15, y: size.height - 15, width: 15, height: 15)),
        ]
        for box in boxes where attributes & box.attribute != 0 {
            guard let control = carbon_control_make_root(window, box.kind) else { return }
            let view = ControlView(control, View(features: .ignoresClicks))
            view.view.setFrame(box.frame)
            if box.number == 7 {
                var layout = ViewLayout()
                layout.right = SideBinding(.max)
                layout.bottom = SideBinding(.max)
                view.view.setLayout(layout)
            }
            view.view.setVisible(true)
            try? tree.root.addSubview(view.view)
            identify(control, box.number)
            own.append(view)
        }
    }

    static func place(of window: Window) -> (structure: ViewRect, content: ViewRect) {
        func bounds(_ region: UInt16) -> ViewRect {
            var rect = Rect()
            _ = carbon_GetWindowBounds(window, region, &rect)
            return ViewRect(GraphiteCore.Rect(rect))
        }
        return (bounds(32), bounds(33))
    }

    static func of(_ window: Window?) -> WindowViews? {
        guard let window, window.pointee.rootView != nil else { return nil }
        return ControlView.of(window.pointee.rootView)?.window
    }

    /// Makes them if the window has none yet.
    static func made(for window: Window?) -> WindowViews? {
        guard let window, carbon_root_control(window) != nil else { return nil }
        return of(window)
    }

    func update() {
        let place = Self.place(of: window)
        tree.place(structure: place.structure, content: place.content)
        // A program's own frame is as big as the window, and places its content.
        if let frame, frame.view.tree === tree { frame.view.setFrame(tree.root.bounds) }
        let wasVisible = tree.isVisible
        tree.isVisible = window.pointee.visible
        own[0].placeAll(redraws: tree.isVisible && !wasVisible)
    }

    /// Front to back, each after those in it.
    var order: [Control] {
        var found: [Control] = []
        func visit(_ view: View) {
            for each in view.subviews { visit(each) }
            if let control = ControlView.of(view)?.control, !control.pointee.isRoot { found.append(control) }
        }
        visit(tree.root)
        return found
    }

    /// Has AppKit stack its views the same way.
    func stack() {
        let controls = order.reversed().map { Optional($0) }
        controls.withUnsafeBufferPointer { carbon_controls_stack(window, $0.baseAddress, Int32($0.count)) }
    }

    func close() {
        let views = (tree.content?.subviews ?? []) + tree.root.subviews
        for view in views {
            guard let control = ControlView.of(view)?.control, !control.pointee.isRoot else { continue }
            carbon_view_dispose(control, children: false)
        }
        window.pointee.rootView = nil
        window.pointee.contentView = nil
        for each in own.reversed() {
            let control = each.control
            ObjectInfo.forget(UnsafeMutableRawPointer(control))
            each.window = nil
            Unmanaged.passUnretained(each).release()
            control.pointee.model = nil
            carbon_control_free(control)
        }
    }
}

@c @implementation
public func carbon_window_views_make(_ window: WindowRef?) {
    guard let window, window.pointee.rootView == nil else { return }
    _ = WindowViews(window)
}

@c @implementation
public func carbon_window_views_update(_ window: WindowRef?) { WindowViews.of(window)?.update() }

@c @implementation
public func carbon_window_views_close(_ window: WindowRef?) {
    WindowViews.of(window)?.close()
    if let window { ObjectInfo.forget(UnsafeMutableRawPointer(window)) }
}

@c @implementation
public func carbon_window_views_drawn(_ window: WindowRef?) {
    guard let tree = WindowViews.of(window)?.tree else { return }
    for view in tree.root.descendants where view.needsDisplay && ControlView.of(view)?.control.pointee.needsDisplay != true {
        view.setNeedsDisplay(false)
    }
}

@c @implementation
public func carbon_window_view_order(_ window: WindowRef?, _ controls: UnsafeMutablePointer<ControlRef?>?, _ limit: Int32) -> Int32 {
    guard let order = WindowViews.of(window)?.order else { return 0 }
    guard let controls else { return Int32(order.count) }
    let count = min(order.count, Int(limit))
    for index in 0..<count { controls[index] = order[index] }
    return Int32(count)
}

// MARK: - The tree

/// The result code of a change to a view.
func viewStatus(_ body: () throws(ViewError) -> Void) -> Int32 {
    do {
        try body()
        return 0
    } catch {
        return error.rawValue
    }
}

@c @implementation
public func carbon_window_content(_ window: WindowRef?) -> ControlRef? {
    guard let window else { return nil }
    return WindowViews.of(window)?.content?.control ?? window.pointee.contentView
}

@c @implementation
public func carbon_view_make(_ control: ControlRef?, _ visible: Bool) {
    guard let control else { return }
    let view = View(features: ControlClass.of(control).viewFeatures)
    view.setMaximum(control.pointee.maximum)
    _ = ControlView(control, view)
    view.setVisible(visible)
    ControlView.of(control)?.copyState()
}

@c @implementation
public func carbon_view_add(_ parent: ControlRef?, _ child: ControlRef?) -> OSStatus {
    guard let parent = ControlView.of(parent), let child = ControlView.of(child) else { return ViewError.noView.rawValue }
    guard !child.control.pointee.isRoot else { return ViewError.parameter.rawValue }
    guard child.view.superview !== parent.view else { return 0 }
    let result = viewStatus { () throws(ViewError) in try parent.view.addSubview(child.view) }
    guard result == 0 else { return result }
    child.copyAll()
    child.placeAll()
    child.showState()
    // What is new is in front, which is where AppKit has it too unless what
    // it is in isn't.
    if let views = WindowViews.of(child.owner), views.order.first != child.control { views.stack() }
    return 0
}

@c @implementation
public func carbon_view_embed(_ container: ControlRef?, _ control: ControlRef?) -> OSStatus {
    guard let parent = ControlView.of(container), let child = ControlView.of(control) else { return ViewError.noView.rawValue }
    var frame = child.view.frame
    if parent.view.tree?.isCompositing == true, child.view.tree != nil,
       let delta = try? View.offset(from: child.view, to: parent.view) {
        frame.origin = child.view.bounds.origin + delta
    }
    let result = carbon_view_add(container, control)
    if result == 0 { child.view.setFrame(frame) }
    return result
}

/// Takes a view out of the one it is in, whose reference goes to the program.
func removeView(_ child: ControlView) {
    guard let parent = ControlView.of(child.view.superview) else { return }
    child.isLeaving = true
    child.view.removeFromSuperview()
    child.isLeaving = false
    child.copyAll()
    child.showState()
    parent.mustDraw()
}

private func carbon_view_dispose(_ control: Control, children: Bool) {
    guard let child = ControlView.of(control), !child.isDisposing else { return }
    if children {
        // What is in it goes first, then it goes itself without being told.
        for view in child.view.subviews {
            if let other = ControlView.of(view)?.control { carbon_view_dispose(other, children: false) }
        }
        child.isDisposing = true
    }
    removeView(child)
    child.isDisposing = false
    _ = carbon_release_control(control)
}

@c @implementation
public func carbon_view_dispose(_ control: ControlRef?) {
    if let control { carbon_view_dispose(control, children: true) }
}

@c @implementation
public func carbon_view_destroy(_ control: ControlRef?) {
    guard let control, let child = ControlView.of(control) else { return }
    // A handler may retain and release it while it goes.
    control.pointee.retains = 1 << 30
    for view in child.view.subviews {
        if let other = ControlView.of(view)?.control { carbon_view_dispose(other, children: false) }
    }
    child.isDisposing = true
    removeView(child)
    let object = UnsafeMutableRawPointer(control)
    if child.isCustom || ObjectInfo.existing(object)?.type != nil { ViewEvent(1001, to: control).send(to: control) }
    ObjectInfo.destroy(object)
    releaseImage(child.image)
    child.image = nil
    control.pointee.model = nil
    Unmanaged.passUnretained(child).release()
    carbon_control_free(control)
}

@c @implementation
public func carbon_view_find(_ start: ControlRef?, _ signature: OSType, _ identifier: Int32) -> ControlRef? {
    guard let view = ControlView.of(start) else { return nil }
    let isContent = view.window != nil && signature == code("wind") && identifier == 1
    if isContent, let content = view.window?.content { return content.control }
    let found = view.view.descendants.lazy.compactMap { ControlView.of($0)?.control }
        .first { $0.pointee.signature == signature && $0.pointee.identifier == identifier }
    // A window that doesn't composite has its content in its root.
    return found ?? (isContent ? view.control : nil)
}

@c @implementation
public func carbon_view_count(_ control: ControlRef?) -> Int32 { Int32(ControlView.of(control)?.view.subviews.count ?? 0) }

@c @implementation
public func carbon_view_at_index(_ control: ControlRef?, _ index: Int32) -> ControlRef? {
    ControlView.of(try? ControlView.of(control)?.view.subview(at: Int(index)))?.control
}

// MARK: - Place and state

@c @implementation
public func carbon_view_invalidate(_ control: ControlRef?, _ region: RgnHandle?, _ needs: Bool) {
    guard let view = ControlView.of(control)?.view else { return }
    if let region { view.setNeedsDisplay(needs, in: Regions.load(region)) } else { view.setNeedsDisplay(needs) }
}

@c @implementation
public func carbon_view_get_bounds(_ control: ControlRef?, _ bounds: UnsafeMutablePointer<Rect>?) {
    if let view = ControlView.of(control)?.view { bounds?.pointee = Rect(view.frame.pixels) }
}

@c @implementation
public func carbon_view_set_bounds(_ control: ControlRef?, _ bounds: UnsafePointer<Rect>?) {
    guard let view = ControlView.of(control)?.view, let bounds else { return }
    view.setFrame(ViewRect(GraphiteCore.Rect(bounds.pointee)))
}

@c @implementation
public func carbon_view_set_visible(_ control: ControlRef?, _ visible: Bool) {
    guard let view = ControlView.of(control) else { return }
    view.view.setVisible(visible)
    view.copyState()
    view.showState()
}

@c @implementation
public func carbon_view_set_enabled(_ control: ControlRef?, _ enabled: Bool) {
    guard let view = ControlView.of(control) else { return }
    view.view.setEnabled(enabled)
    view.copyState()
    view.showState()
}

@c @implementation
public func carbon_view_set_active(_ control: ControlRef?, _ active: Bool) {
    guard let view = ControlView.of(control) else { return }
    view.view.setActivated(active)
    view.copyState()
    view.showState()
}

@c @implementation
public func carbon_view_set_hilite(_ control: ControlRef?, _ part: Int16) {
    guard let view = ControlView.of(control) else { return }
    view.view.setHilite(ViewPart(rawValue: part))
    view.copyState()
    view.showState()
}

@c @implementation
public func carbon_view_hilite(_ control: ControlRef?) -> Int16 { ControlView.of(control)?.view.hilite.rawValue ?? 0 }

@c @implementation
public func carbon_view_set_value(_ control: ControlRef?, _ value: Int32) { ControlView.of(control)?.view.setValue(value) }

@c @implementation
public func carbon_view_set_minimum(_ control: ControlRef?, _ minimum: Int32) { ControlView.of(control)?.view.setMinimum(minimum) }

@c @implementation
public func carbon_view_set_maximum(_ control: ControlRef?, _ maximum: Int32) {
    guard let view = ControlView.of(control) else { return }
    view.view.setMaximum(maximum)
    view.maximumChanged()
}

@c @implementation
public func carbon_view_set_size(_ control: ControlRef?, _ size: Int32) { ControlView.of(control)?.view.setViewSize(size) }

@c @implementation
public func carbon_view_title_changed(_ control: ControlRef?) {
    guard let control, let view = ControlView.of(control)?.view else { return }
    let text = carbon_control_copy_text(control)
    view.setText(characters(of: text) ?? "")
    releaseObject(text)
}

@c @implementation
public func carbon_view_part(_ control: ControlRef?, _ point: Point) -> Int16 {
    guard let view = ControlView.of(control) else { return 0 }
    return view.view(view.view, partAt: view.viewPoint(point)).rawValue
}

// MARK: - Features

/// What the Toolbox's own controls are, as Mac OS X 10.5.8 has them
/// (ReferenceTests/Carbon/HIViewControls-macos-10.5.8-ppc.txt in Graphite).
struct ControlClass {
    let kind: UInt32
    let name: String
    let viewFeatures: ViewFeatures
    let controlFeatures: UInt32
    /// Whether HIViewSetTextHorizontalFlush and the like do something.
    var hasTextLayout = false

    private init(_ kind: StaticString, _ name: String, _ view: UInt32, _ control: UInt32, textLayout: Bool = false) {
        self.kind = code(kind)
        self.name = "com.apple." + name
        viewFeatures = ViewFeatures(rawValue: view)
        controlFeatures = control
        hasTextLayout = textLayout
    }

    static let all = [
        ControlClass("butn", "HIPushButton", 0x0100_0000, 0x0102_0250, textLayout: true),
        ControlClass("cbox", "HICheckBox", 0x0100_4000, 0x0102_4240, textLayout: true),
        ControlClass("rdio", "HIRadioButton", 0x0100_4000, 0x0102_4240, textLayout: true),
        ControlClass("rgrp", "HIRadioGroup", 2, 0x0002_0042),
        ControlClass("popb", "HIPopupButton", 0x0100_0000, 0x0102_0250, textLayout: true),
        ControlClass("stxt", "HIStaticTextView", 0, 0x0002_0240, textLayout: true),
        ControlClass("etxt", "HITextField", 0x4080_0100, 0x0082_0374),
        ControlClass("sbar", "HIScrollBar", 0x0080_0001, 0x0082_0241),
        ControlClass("sldr", "HISlider", 0x0080_0001, 0x0082_0241),
        ControlClass("prgb", "HIProgressBar", 0, 0x0002_0240),
        ControlClass("upan", "HIUserPane", 2, 0x0000_0042),
        ControlClass("grpb", "HIGroupBox", 2, 0x0002_0042, textLayout: true),
        ControlClass("imag", "HIImageView", 0, 0x0002_0040),
        ControlClass("scrl", "HIScrollView", 2, 0x0002_0042),
        ControlClass("bevl", "HIBevelButton", 0x0100_0000, 0x0102_0250, textLayout: true),
        ControlClass("rndb", "HIRoundButton", 0x0100_0000, 0x0102_0250),
        ControlClass("disb", "HIDisclosureButton", 0x0100_0000, 0x0102_0250),
        ControlClass("dist", "HIDisclosureTriangle", 0x0100_0000, 0x0102_0250, textLayout: true),
        ControlClass("parr", "hipopuparrow", 0, 0x0002_0240),
        ControlClass("larr", "HILittleArrows", 0x0080_0001, 0x0082_0241),
        ControlClass("carr", "HIChasingArrows", 0, 0x0002_0240),
        ControlClass("clck", "HIClock", 0x4080_0100, 0x0082_0374),
        ControlClass("tabs", "HITabbedView", 2, 0x0002_0042),
        ControlClass("sgmt", "HISegmentedView", 0x0100_0000, 0x0102_0250),
        ControlClass("cbbx", "HIComboBox", 0x4080_0100, 0x0082_0374),
        ControlClass("srfd", "HISearchField", 0x4080_0100, 0x0082_0374),
        ControlClass("cgrp", "HICheckBoxGroup", 2, 0x0002_0042, textLayout: true),
        ControlClass("pgrp", "HIGroupBox", 2, 0x0002_0042, textLayout: true),
        ControlClass("plac", "HIPlacardView", 2, 0x0002_0042),
        ControlClass("whed", "HIWindowHeaderView", 2, 0x0002_0042),
        ControlClass("sepa", "HIVisualSeparator", 0, 0x0002_0240),
        ControlClass("icon", "HIIconView", 0, 0x0002_0040),
        ControlClass("well", "HIImageWell", 0, 0x0002_0040),
        ControlClass("grow", "higrowboxview", 0, 0x0002_0040),
        ControlClass("hins", "HICocoaView", 0, 0x0002_0040),
        ControlClass("hitx", "HITextView", 0x4080_0100, 0x0082_0374),
        ControlClass("wfrm", "hiview", 2, 0x0002_0042),
        ControlClass("cnvw", "hiview", 0x0200_0002, 0x0002_0042),
    ]

    static let program = ControlClass("base", "hiview", 0, 0x0002_0040)

    static func of(_ control: Control) -> ControlClass { all.first { $0.kind == control.pointee.kind } ?? program }

    /// The bits that mean the same of a control and of a view.
    static let shared: UInt32 = 1 << 0 | 1 << 1 | 1 << 8 | 1 << 10 | 1 << 11 | 1 << 14 | 1 << 23 | 1 << 24
}

@c @implementation
public func carbon_view_features(_ control: ControlRef?) -> UInt32 {
    guard let control, let view = ControlView.of(control)?.view else { return 0 }
    var features = ControlClass.of(control).controlFeatures & ~ControlClass.shared | view.features.rawValue & ControlClass.shared
    if let info = ObjectInfo.existing(UnsafeMutableRawPointer(control)) { features |= info.controlFeatures }
    if let pane = control.pointee.pane { features |= paneFeatures(pane) }
    return features
}

@c @implementation
public func carbon_view_features_changed(_ control: ControlRef?) {
    guard let pane = control?.pointee.pane, let view = ControlView.of(control)?.view else { return }
    let features = ViewFeatures(rawValue: paneFeatures(pane) & ControlClass.shared).union(.allowsSubviews)
    try? view.changeFeatures(set: features, clear: [])
}

@c @implementation
public func carbon_view_change_features(_ control: ControlRef?, _ set: UInt32, _ clear: UInt32) -> OSStatus {
    guard let view = ControlView.of(control)?.view else { return ViewError.noView.rawValue }
    return viewStatus { () throws(ViewError) in
        try view.changeFeatures(set: ViewFeatures(rawValue: set), clear: ViewFeatures(rawValue: clear))
    }
}

@c @implementation
public func carbon_view_allows_subviews(_ control: ControlRef?) -> Bool {
    guard let view = ControlView.of(control) else { return false }
    return view.isCustom || view.view.features.contains(.allowsSubviews)
}

// MARK: - Focus

@c @implementation
public func carbon_window_focus(_ window: WindowRef?) -> ControlRef? {
    guard let views = WindowViews.of(window) else { return nil }
    // The user may have clicked in a field, which AppKit tells nobody of.
    let focus = ControlView.of(views.tree.focus?.view)
    if let focus, carbon_control_is_editing(focus.control) { return focus.control }
    if let field = views.order.first(where: carbon_control_is_editing), let view = ControlView.of(field)?.view {
        try? views.tree.setFocus(view, part: ViewPart(rawValue: 5))
    } else if let focus, !focus.isCustom {
        views.tree.clearFocus()
    }
    return ControlView.of(views.tree.focus?.view)?.control
}

@c @implementation
public func carbon_window_clear_focus(_ window: WindowRef?) { WindowViews.of(window)?.tree.clearFocus() }

@c @implementation
public func carbon_window_set_focus(_ window: WindowRef?, _ control: ControlRef?, _ part: Int16) -> OSStatus {
    guard let tree = WindowViews.of(window)?.tree, let view = ControlView.of(control)?.view, view.tree === tree else {
        return ViewError.couldntSetFocus.rawValue
    }
    _ = carbon_window_focus(window)
    return viewStatus { () throws(ViewError) in try tree.setFocus(view, part: ViewPart(rawValue: part)) }
}

@c @implementation
public func carbon_window_advance_focus(_ window: WindowRef?, _ backward: Bool) -> OSStatus {
    guard let tree = WindowViews.of(window)?.tree else { return ViewError.couldntSetFocus.rawValue }
    _ = carbon_window_focus(window)
    return viewStatus { () throws(ViewError) in try tree.advanceFocus(in: tree.root, backward: backward) }
}

// MARK: - A program's own frame

@c @implementation
public func carbon_attach_window_frame(_ window: WindowRef?, _ frame: ControlRef?) -> OSStatus {
    guard let frame = ControlView.of(carbon_control_from(frame)) else { return ViewError.parameter.rawValue }
    guard let views = WindowViews.made(for: window), let root = ControlView.of(views.tree.root) else { return -108 }
    let result = carbon_view_add(root.control, frame.control)
    guard result == 0 else { return result }
    views.frame = frame
    frame.view.setFrame(root.view.bounds)
    // The frame is behind what is in the window.
    if views.tree.isCompositing { try? frame.view.setOrder(.below) }
    // Nobody is told of it while the window isn't shown, so this copies it.
    carbon_view_set_visible(frame.control, true)
    views.stack()
    return 0
}
