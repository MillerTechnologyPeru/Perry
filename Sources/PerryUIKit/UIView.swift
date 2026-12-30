import CPerryGeometry
import Glibc
import PerryObjCInterop

// UIView: geometry, the view hierarchy with UIKit's callbacks, coordinate
// conversion, layout, drawing and the responder chain. Each view has a
// layer, made with the view, whose delegate it is; the view's geometry,
// visibility and opacity are the layer's, and its subviews' layers are
// the layer's sublayers in the same order.

/// A registration for trait changes (iOS 17): the handler or the target's
/// action is called when the view's or view controller's traits change.
final class TraitObserver {
    let token: NSObject
    let block: ObjCBlock?
    let target: NSObject?
    let action: ObjCSelector?

    init(token: NSObject, block: ObjCBlock?, target: NSObject?, action: ObjCSelector?) {
        (self.token, self.block, self.target, self.action) = (token, block, target, action)
    }

    /// Calls each registration for the object whose traits changed: a
    /// handler with the object and its previous traits, a target's action
    /// with the object.
    static func call(_ observers: [TraitObserver], for object: UnsafeMutableRawPointer, previous: UITraitCollection) {
        for observer in observers {
            if let block = observer.block {
                block.function(as: (@convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void).self)(
                    block.object, object, previous.objcObject)
            } else if let target = observer.target, let action = observer.action {
                typealias Send = @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer?, UnsafeMutableRawPointer?) -> Void
                unsafeBitCast(ObjCRuntime.msgSend, to: Send.self)(target.objcObject, action.pointer, object)
            }
        }
    }
}

extension UICornerInsets: ObjCStructure {
    #if _pointerBitWidth(_32)
    public typealias ObjCType = ObjCWords8
    public static var objCTypeEncoding: String { "{_UICornerInsets={CGSize=ff}{CGSize=ff}{CGSize=ff}{CGSize=ff}}" }
    #else
    public typealias ObjCType = UICornerInsets
    public static var objCTypeEncoding: String { "{_UICornerInsets={CGSize=dd}{CGSize=dd}{CGSize=dd}{CGSize=dd}}" }
    #endif
}

final class ViewState: ObjectState {
    var traitObservers: [TraitObserver] = []
    var focusGroupIdentifier: String?
    /// The intrinsic content size the constraints were last solved with.
    var solvedIntrinsicSize: CGSize?
    /// The view's layer, and its properties.
    var layer: CALayer!
    var geometry: LayerGeometry!
    var tag = 0
    var userInteractionEnabled = true
    var maskView: UIView?
    var backgroundColor: UIColor?
    var tintColor: UIColor?
    /// UIViewContentMode: scale to fill 0.
    var contentMode = 0
    /// Whether -drawRect: starts from a cleared context; drawing always does here.
    var clearsContextBeforeDrawing = true
    /// UISemanticContentAttribute: unspecified 0.
    var semanticContentAttribute = 0
    var autoresizingMask: UInt = 0
    var autoresizesSubviews = true
    var multipleTouchEnabled = false
    var exclusiveTouch = false
    var gestureRecognizers: [UIGestureRecognizer] = []
    var motionEffects: [NSObject] = []
    var constraints: [NSObject] = []
    var translatesAutoresizingMaskIntoConstraints = true
    /// Content hugging and compression resistance, per axis.
    var contentHuggingPriority = (width: Float(250), height: Float(250))
    var compressionResistancePriority = (width: Float(750), height: Float(750))
    var accessibilityIdentifier: String?
    var restorationIdentifier: String?
    var needsLayout = true
    /// Inside -layoutSubviews, where another -layoutIfNeeded finds the view mid-layout.
    var layingOut = false
    /// A constraint the view's layout solves has changed: the constraints
    /// are solved again, and the view laid out only if a frame came out
    /// different.
    var constraintsChanged = false
    /// The superview, which retains this view; not retained.
    var superview: UnsafeMutableRawPointer?
    /// The subviews, back to front. After SwiftUI reorders their layers
    /// directly, they are put in the layers' order when next asked for.
    var subviews: [UIView] {
        get {
            if subviewOrderStale { putSubviewsInLayerOrder() }
            return orderedSubviews
        }
        set {
            orderedSubviews = newValue
            subviewOrderStale = false
        }
    }
    private var orderedSubviews: [UIView] = []
    /// Whether the layers were reordered since the subviews were.
    var subviewOrderStale = false

    /// The subviews in their layers' order, each subview's place among the
    /// layers found once; nothing moves when they are in order already.
    private func putSubviewsInLayerOrder() {
        subviewOrderStale = false
        guard orderedSubviews.count > 1, let sublayers = layer?.sublayers()?.elements else { return }
        var order: [UnsafeMutableRawPointer: Int] = [:]
        order.reserveCapacity(sublayers.count)
        for (index, sublayer) in sublayers.enumerated() { order[sublayer.objcObject] = index }
        let subviews = orderedSubviews
        let places = subviews.map { view in view.state.layer.map { order[$0.objcObject] ?? Int.max } ?? Int.max }
        guard zip(places, places.dropFirst()).contains(where: { $0 > $1 }) else { return }
        orderedSubviews = places.indices.sorted { (places[$0], $0) < (places[$1], $1) }.map { subviews[$0] }
    }
    /// Its interactions (pointer, context menu…), which never act here.
    var interactions: [NSObject] = []
    /// The view controller whose view this is; not retained.
    var viewController: UnsafeMutableRawPointer?
    /// overrideUserInterfaceStyle: unspecified 0, light 1, dark 2.
    var userInterfaceStyle = 0

    var center: CGPoint {
        get { geometry.position }
        set { geometry.position = newValue }
    }

    var bounds: CGRect {
        get { geometry.bounds }
        set { geometry.bounds = newValue }
    }

    var frame: CGRect {
        get { geometry.frame }
        set { geometry.frame = newValue }
    }

    var hidden: Bool {
        get { geometry.hidden }
        set { geometry.hidden = newValue }
    }

    var needsConstraintUpdate = true

    var alpha: CGFloat {
        get { CGFloat(geometry.opacity) }
        set { geometry.opacity = Float(newValue) }
    }
    var focusEffect: NSObject?
    var hoverStyle: NSObject?
    /// The native typed storage, when UIKit's Swift implementation is loaded.
    var typedStorage: NSObject?
    var lastNotedTraits: UITraitCollection?
    var hasAddedConstraints = false
    var explicitLayoutMargins: UIEdgeInsets?
    var respectsSafeAreaForMargins = true
    var preservesParentMargins = false
    var explicitDirectionalLayoutMargins: UIEdgeInsets?
}

/// The default size of views a controller makes for itself, and of
/// windows: an iPhone's screen, in points, at three pixels a point, held
/// as the app's Info.plist allows: in portrait, unless it supports only
/// landscape orientations.
enum Screen {
    /// UIInterfaceOrientation: portrait 1, landscape right 3, landscape left 4.
    /// PERRY_UIKIT_ORIENTATION set to "landscape" or "portrait" holds an app
    /// that supports both that way ("landscapeleft" and "landscaperight"
    /// name the side).
    nonisolated(unsafe) static let orientation: Int = {
        let bundle = NSBundle.main()
        if let setting = getenv("PERRY_UIKIT_ORIENTATION").map({ String(cString: $0).lowercased() }) {
            switch setting {
            case "portrait": return 1
            case "landscaperight": return 3
            case "landscapeleft": return 4
            case "landscape":
                // The side the app lists first, if it lists one.
                let names = (bundle.infoObject(forKey: "UISupportedInterfaceOrientations~ipad")
                    ?? bundle.infoObject(forKey: "UISupportedInterfaceOrientations"))?.as(NSArray.self)?.elements.map { $0.stringValue } ?? []
                let first = names.first { $0.hasPrefix("UIInterfaceOrientationLandscape") }
                return first == "UIInterfaceOrientationLandscapeLeft" ? 4 : 3
            default: break
            }
        }
        // An iPad-only app lists them for the iPad alone; else the one it
        // starts in.
        var names = (bundle.infoObject(forKey: "UISupportedInterfaceOrientations~iphone")
            ?? bundle.infoObject(forKey: "UISupportedInterfaceOrientations")
            ?? bundle.infoObject(forKey: "UISupportedInterfaceOrientations~ipad"))?.as(NSArray.self)?.elements.map { $0.stringValue } ?? []
        if names.isEmpty, let initial = bundle.infoObject(forKey: "UIInterfaceOrientation")?.stringValue { names = [initial] }
        if names.isEmpty || names.contains("UIInterfaceOrientationPortrait") { return 1 }
        for name in names {
            if name == "UIInterfaceOrientationLandscapeRight" { return 3 }
            if name == "UIInterfaceOrientationLandscapeLeft" { return 4 }
        }
        return 1
    }()

    static var isLandscape: Bool { orientation == 3 || orientation == 4 }

    /// PERRY_UIKIT_SCREEN set to "ipad" (1024 by 768 points at @2x) or to
    /// points and a scale ("1024x768@2", or "1024x768" at @1x) gives the app
    /// that screen whatever the display, held as the app is (landscape or
    /// portrait; other sizes are as given), and drawn as large as fits the
    /// display, with bars beside it.
    nonisolated(unsafe) static let fixed: (size: CGSize, scale: CGFloat)? = {
        guard let setting = getenv("PERRY_UIKIT_SCREEN").map({ String(cString: $0).lowercased() }) else { return nil }
        var text = setting == "ipad" ? "1024x768@2" : setting
        var scale: CGFloat = 1
        if let at = text.firstIndex(of: "@") {
            guard let value = Double(text[text.index(after: at)...]), value > 0 else { return nil }
            scale = CGFloat(value)
            text = String(text[..<at])
        }
        let sides = text.split(separator: "x").compactMap { Double($0) }
        guard sides.count == 2, sides[0] > 0, sides[1] > 0 else { return nil }
        // "ipad" is held as the app is; other sizes are as given.
        guard setting == "ipad" else { return (CGSize(width: CGFloat(sides[0]), height: CGFloat(sides[1])), scale) }
        return (isLandscape ? CGSize(width: 1024, height: 768) : CGSize(width: 768, height: 1024), scale)
    }()

    /// With a live view, the screen is the display's own: its usable area,
    /// in points at the desktop's scale (one pixel a point unless it scales
    /// its display). PERRY_UIKIT_SCREEN=iphone keeps an iPhone's instead, as
    /// without a display.
    nonisolated(unsafe) static let nativeSize: CGSize? = {
        if let fixed { return fixed.size }
        if let setting = getenv("PERRY_UIKIT_SCREEN"), String(cString: setting) == "iphone" { return nil }
        guard Display.wanted, let pixels = SDLSetup.usableDisplaySize() else { return nil }
        let scale = max(Display.scale, 1)
        return CGSize(width: (pixels.width / scale).rounded(.down), height: (pixels.height / scale).rounded(.down))
    }()

    /// The screen's points; a resizable app's change with its window.
    nonisolated(unsafe) static var bounds = nativeSize.map { CGRect(origin: .zero, size: $0) }
        ?? (isLandscape ? CGRect(x: 0, y: 0, width: 844, height: 390) : CGRect(x: 0, y: 0, width: 390, height: 844))

    /// Whether the app runs in a window of any size, as an iPad app that
    /// supports multitasking does: it supports the iPad, both portrait and
    /// landscape, and does not require the full screen; or the screen is the
    /// display's. PERRY_UIKIT_RESIZABLE set to 1 or 0 decides it instead.
    nonisolated(unsafe) static let isResizable: Bool = {
        if fixed != nil { return false }
        if let setting = getenv("PERRY_UIKIT_RESIZABLE") { return String(cString: setting) != "0" }
        // The display's screen is a desktop window's.
        if nativeSize != nil { return true }
        let bundle = NSBundle.main()
        let families = bundle.infoObject(forKey: "UIDeviceFamily")?.as(NSArray.self)?.elements.map { $0.sendIntegerValue() } ?? []
        guard families.contains(2) else { return false }
        if let required = bundle.infoObject(forKey: "UIRequiresFullScreen"), required.sendIntegerValue() != 0 { return false }
        let names = (bundle.infoObject(forKey: "UISupportedInterfaceOrientations~ipad")
            ?? bundle.infoObject(forKey: "UISupportedInterfaceOrientations"))?.as(NSArray.self)?.elements.map { $0.stringValue } ?? []
        let portrait = names.isEmpty || names.contains { $0.hasPrefix("UIInterfaceOrientationPortrait") }
        let landscape = names.isEmpty || names.contains { $0.hasPrefix("UIInterfaceOrientationLandscape") }
        return portrait && landscape
    }()

    /// The screen takes a new size: windows that filled it fill it again,
    /// their view hierarchies following by autoresizing and layout, and
    /// root view controllers hear of it first.
    static func resize(to size: CGSize) {
        let old = bounds
        guard size.width > 0, size.height > 0, size != old.size else { return }
        let previousTraits = UITraitCollection.device()
        bounds = CGRect(origin: .zero, size: size)
        for window in Windows.all.map({ UIWindow(objcObject: $0, ownership: .retain) }) where window.state.frame == old {
            if let root = window.windowState.rootViewController, root.responds(to: "viewWillTransitionToSize:withTransitionCoordinator:") {
                root.sendViewWillTransition(to: size, with: nil)
            }
            window.sendSetFrame(bounds)
            window.setNeedsLayout()
        }
        for scene in Lifecycle.scenes {
            scene.as(UIWindowScene.self)?.announceTraitChange(from: previousTraits)
        }
        Display.markDirty()
        Updates.schedule()
    }
    /// Pixels per point: the display's when the screen is the display's,
    /// else the iPhone's. Apps size what they draw from it (a game its
    /// renderbuffer and its interface), so an iPhone's screen keeps three
    /// whatever the live view's scale.
    /// With a live view, the window's pixels a point: the display's scale
    /// (1.67 on a desktop scaled by 166%), or the fitted one of a fixed-size
    /// iPhone screen, which layers draw at. Without one, an iPhone's @3x.
    nonisolated(unsafe) static let scale: CGFloat = fixed?.scale ?? (Display.wanted ? Display.scale : 3)

    /// The scale of the images picked for the screen: its own, rounded up,
    /// from @1x to @3x, so an image is never shown larger than it was made
    /// (@2x for a 1.67 screen).
    nonisolated(unsafe) static let assetScale: Int = max(1, min(3, Int((scale - 0.01).rounded(.up))))
    /// One pixel of what is drawn: of the live view at its scale, else of
    /// the screen. Hairlines are a pixel thick, and layout rounds to
    /// pixels, so lines are not lost between them.
    static var pixel: CGFloat { 1 / (Display.isLive ? max(Display.scale, 1) : scale) }
    /// Under the home indicator, and under a status bar when
    /// PERRY_UIKIT_STATUS_BAR_HEIGHT gives it a height (47 on this
    /// iPhone); none is drawn, so by default it has none.
    /// In landscape, beside the sensor housing and above the home indicator.
    nonisolated(unsafe) static let safeAreaInsets: UIEdgeInsets = {
        // A window on a desktop has no sensor housing or home indicator.
        if isResizable { return UIEdgeInsets(top: 0, left: 0, bottom: 0, right: 0) }
        if isLandscape { return UIEdgeInsets(top: 0, left: 47, bottom: 21, right: 47) }
        let statusBar = getenv("PERRY_UIKIT_STATUS_BAR_HEIGHT").flatMap { Double(String(cString: $0)) } ?? 0
        return UIEdgeInsets(top: CGFloat(max(statusBar, 0)), left: 0, bottom: 34, right: 0)
    }()
}

/// A coordinate space: one with bounds that converts to and from others.
@ObjCProtocol("UICoordinateSpace")
protocol UICoordinateSpace {
    @ObjCRequired("bounds")
    func bounds() -> CGRect

    @ObjCRequired("convertPoint:toCoordinateSpace:")
    func convert(_ point: CGPoint, toCoordinateSpace space: NSObject) -> CGPoint

    @ObjCRequired("convertPoint:fromCoordinateSpace:")
    func convert(_ point: CGPoint, fromCoordinateSpace space: NSObject) -> CGPoint

    @ObjCRequired("convertRect:toCoordinateSpace:")
    func convert(_ rect: CGRect, toCoordinateSpace space: NSObject) -> CGRect

    @ObjCRequired("convertRect:fromCoordinateSpace:")
    func convert(_ rect: CGRect, fromCoordinateSpace space: NSObject) -> CGRect
}

@ObjCClass("UIView")
open class UIView: UIResponder, UICoordinateSpace {
    // AppSupportUI's optional layout debugging has no overlay here.
    @ObjCClassMethod("_naui_beginDebuggingAutolayout") static func beginDebuggingAutolayout() {}

    static let states = StateTable<ViewState>()

    /// The view's state, with its layer, made on first use.
    var state: ViewState {
        let state = UIView.states[objcObject]
        if state.layer == nil { makeLayer(state) }
        return state
    }

    static func state(of view: UnsafeMutableRawPointer) -> ViewState { wrap(view).state }

    static func wrap(_ object: UnsafeMutableRawPointer) -> UIView { UIView(objcObject: object, ownership: .retain) }

    /// A layer of the class's +layerClass, with the view as its delegate.
    private func makeLayer(_ state: ViewState) {
        let cls = NSObject(ObjCRuntime.objectClass(objcObject)!).sendLayerClass()
        let layer = cls.object.allocated().initializeLayer().unsafeCast(to: CALayer.self)
        state.layer = layer
        state.geometry = LayerGeometry(layer)
        layer.setDelegate(self)
        layer.setContentsScale(Screen.scale)
    }

    @ObjCClassMethod("layerClass") static func layerClass() -> ObjCClass { CALayer.objCClass }
    @ObjCMethod("layer") func layer() -> CALayer { state.layer }

    // MARK: Creating

    /// -init is -initWithFrame: with an empty frame, sent so a subclass's
    /// initializer runs.
    @ObjCMethod("init")
    func initialize() -> NSObject { initializeView(frame: .zero) }

    @ObjCMethod("initWithFrame:")
    func initialize(frame: CGRect) -> Self {
        setFrame(frame)
        return self
    }

    /// A view backed by `layer`, which it becomes the delegate of, in place
    /// of one of its +layerClass; its frame is the layer's.
    @ObjCMethod("_initWithLayer:")
    func initialize(layer: CALayer) -> Self {
        let state = UIView.states[objcObject]
        state.layer = layer
        state.geometry = LayerGeometry(layer)
        layer.setDelegate(self)
        return self
    }

    /// From a nib: the geometry, appearance and behavior Interface Builder
    /// set, the constraints, then the subviews.
    @ObjCMethod("initWithCoder:")
    func initialize(coder: NSObject) -> Self {
        let decoded = Coder(coder: coder)
        let state = state
        state.bounds = decoded.rect("UIBounds")
        state.center = decoded.point("UICenter")
        state.needsLayout = true
        if decoded.has("UIAlpha") { state.alpha = decoded.double("UIAlpha") }
        state.hidden = decoded.bool("UIHidden")
        state.tag = decoded.integer("UITag")
        state.geometry.isOpaque = decoded.bool("UIOpaque")
        state.geometry.masksToBounds = decoded.bool("UIClipsToBounds")
        state.autoresizingMask = UInt(bitPattern: decoded.integer("UIAutoresizingMask"))
        state.autoresizesSubviews = decoded.has("UIAutoresizeSubviews") ? decoded.bool("UIAutoresizeSubviews") : true
        state.contentMode = decoded.integer("UIContentMode")
        state.userInteractionEnabled = !decoded.bool("UIUserInteractionDisabled")
        state.multipleTouchEnabled = decoded.bool("UIMultipleTouchEnabled")
        state.tintColor = decoded.object("UITintColor")?.as(UIColor.self)
        if let color = decoded.object("UIBackgroundColor")?.as(UIColor.self) { setBackgroundColor(color) }
        state.translatesAutoresizingMaskIntoConstraints = !decoded.bool("UIViewDoesNotTranslateAutoresizingMaskIntoConstraints")
        state.constraints = decoded.array("UIViewAutolayoutConstraints")
        adoptArchivedGuides(decoded.array("UIViewLayoutGuides"))
        if let hugging = UIView.priorities(decoded.string("UIViewContentHuggingPriority")) { state.contentHuggingPriority = hugging }
        if let compression = UIView.priorities(decoded.string("UIViewContentCompressionResistancePriority")) {
            state.compressionResistancePriority = compression
        }
        for subview in decoded.array("UISubviews") {
            if let view = subview.as(UIView.self) { addSubview(view) }
        }
        return self
    }

    @ObjCMethod("awakeFromNib") func awakeFromNib() {}

    // MARK: Constraints, kept for Auto Layout

    @ObjCMethod("constraints") func constraints() -> NSObject { NSMutableArray.of(state.constraints) }
    @ObjCMethod("_hasAddedConstraints")
    final func hasAddedConstraints() -> Bool { state.hasAddedConstraints }

    @ObjCMethod("set_hasAddedConstraints:")
    final func setHasAddedConstraints(_ added: Bool) { state.hasAddedConstraints = added }
    /// A constraint a view is given is active, and one taken from it no
    /// longer is, as with -setActive:, which these came before.
    @ObjCMethod("addConstraint:") func addConstraint(_ constraint: NSObject) { addConstraints(NSMutableArray.of([constraint])) }
    @ObjCMethod("addConstraints:") func addConstraints(_ constraints: NSArray) {
        for constraint in constraints.elements where !state.constraints.contains(where: { $0.objcObject == constraint.objcObject }) {
            state.constraints.append(constraint)
            constraint.as(NSLayoutConstraint.self)?.state.active = true
            if let traced = constraint.as(NSLayoutConstraint.self) { ConstraintTrace.note(traced, "added") }
        }
        constraintsNeedSolving()
    }
    @ObjCMethod("removeConstraint:") func removeConstraint(_ constraint: NSObject) { removeConstraints(NSMutableArray.of([constraint])) }
    @ObjCMethod("removeConstraints:") func removeConstraints(_ constraints: NSArray) {
        let removed = Set(constraints.elements.map(\.objcObject))
        for constraint in state.constraints where removed.contains(constraint.objcObject) {
            constraint.as(NSLayoutConstraint.self)?.state.active = false
            if let traced = constraint.as(NSLayoutConstraint.self) { ConstraintTrace.note(traced, "removed") }
        }
        state.constraints.removeAll { removed.contains($0.objcObject) }
        constraintsNeedSolving()
    }
    @ObjCMethod("translatesAutoresizingMaskIntoConstraints") func translatesAutoresizingMaskIntoConstraints() -> Bool {
        state.translatesAutoresizingMaskIntoConstraints
    }
    @ObjCMethod("setTranslatesAutoresizingMaskIntoConstraints:") func setTranslatesAutoresizingMaskIntoConstraints(_ translates: Bool) {
        state.translatesAutoresizingMaskIntoConstraints = translates
    }
    @ObjCMethod("setNeedsUpdateConstraints") func setNeedsUpdateConstraints() {
        state.needsConstraintUpdate = true
        setNeedsLayout()
    }
    @ObjCMethod("updateConstraintsIfNeeded") func updateConstraintsIfNeeded() {
        guard state.needsConstraintUpdate else { return }
        state.needsConstraintUpdate = false
        if let controller = state.viewController { NSObject(controller).sendUpdateViewConstraints() }
        sendUpdateConstraints()
    }
    @ObjCMethod("updateConstraints") func updateConstraints() {}
    @ObjCMethod("needsUpdateConstraints") func needsUpdateConstraints() -> Bool { state.needsConstraintUpdate }
    @ObjCMethod("mtui_isRTL") final func timerIsRTL() -> Bool { effectiveUserInterfaceLayoutDirection() == 1 }
    /// Every property animates inside an animation block.
    @ObjCMethod("_shouldAnimatePropertyWithKey:") func shouldAnimateProperty(withKey key: String?) -> Bool { true }
    /// The subviews put in their layers' order, after the sublayers were
    /// reordered directly (as SwiftUI does, then calls this): UIKit's
    /// subviews follow the layer tree.
    @ObjCMethod("_invalidateSubviewCache")
    func invalidateSubviewCache() { state.subviewOrderStale = true }
    @ObjCMethod("_wantsConstraintBasedLayout") func wantsConstraintBasedLayout() -> Bool { !state.constraints.isEmpty }
    /// Alignment rects are frames: views have no alignment insets.
    @ObjCMethod("alignmentRectInsets") func alignmentRectInsets() -> UIEdgeInsets { UIEdgeInsets(top: 0, left: 0, bottom: 0, right: 0) }
    @ObjCMethod("frameForAlignmentRect:") func frame(forAlignmentRect rect: CGRect) -> CGRect { rect }
    @ObjCMethod("alignmentRectForFrame:") func alignmentRect(forFrame frame: CGRect) -> CGRect { frame }
    /// The constraints are solved again, unless the size is the one they
    /// were last solved with: a view that invalidates it as it is laid out
    /// would else be laid out again and again.
    @ObjCMethod("invalidateIntrinsicContentSize")
    func invalidateIntrinsicContentSize() {
        if let solved = state.solvedIntrinsicSize {
            let size = sendIntrinsicContentSize()
            if size.width == solved.width, size.height == solved.height { return }
        }
        state.solvedIntrinsicSize = nil
        setNeedsLayout()
        superviewNeedsLayout()
    }
    @ObjCMethod("intrinsicContentSize") func intrinsicContentSizeOfView() -> CGSize { CGSize(width: -1, height: -1) }

    /// A view without constraints inside: as tall as its content at the
    /// width (a label's text wrapped to it), else its intrinsic height,
    /// else its own.
    private func unconstrainedHeight(width: CGFloat) -> CGFloat {
        if let label = self.as(UILabel.self) { return label.sizeThatFits(CGSize(width: width, height: 0)).height }
        let intrinsic = sendIntrinsicContentSize()
        return intrinsic.height >= 0 ? intrinsic.height : state.bounds.height
    }

    /// The width given, and the least height the constraints allow there.
    @ObjCMethod("systemLayoutSizeFittingSize:")
    func systemLayoutSizeFitting(_ size: CGSize) -> CGSize {
        let width = size.width > 0 ? size.width : state.bounds.width
        let fitted = CGSize(width: width, height: AutoLayout.fittingHeight(self, width: width) ?? unconstrainedHeight(width: width))
        if CollectionTrace.enabled {
            let line = "perry: fitting size of \(describedByObject() ?? "?") for \(size) is \(fitted), bounds \(state.bounds.size)\n"
            _ = line.withCString { Glibc.write(2, $0, strlen($0)) }
        }
        return fitted
    }

    @ObjCMethod("systemLayoutSizeFittingSize:withHorizontalFittingPriority:verticalFittingPriority:")
    func systemLayoutSizeFitting(_ size: CGSize, horizontalPriority: Float, verticalPriority: Float) -> CGSize {
        systemLayoutSizeFitting(size)
    }

    /// UILayoutConstraintAxis: horizontal 0, vertical 1.
    @ObjCMethod("setContentHuggingPriority:forAxis:")
    func setContentHuggingPriority(_ priority: Float, for axis: Int) {
        if axis == 0 { state.contentHuggingPriority.width = priority } else { state.contentHuggingPriority.height = priority }
        superviewNeedsLayout()
    }
    @ObjCMethod("contentHuggingPriorityForAxis:")
    func contentHuggingPriority(for axis: Int) -> Float { axis == 0 ? state.contentHuggingPriority.width : state.contentHuggingPriority.height }
    @ObjCMethod("setContentCompressionResistancePriority:forAxis:")
    func setContentCompressionResistancePriority(_ priority: Float, for axis: Int) {
        if axis == 0 { state.compressionResistancePriority.width = priority } else { state.compressionResistancePriority.height = priority }
        superviewNeedsLayout()
    }
    @ObjCMethod("contentCompressionResistancePriorityForAxis:")
    func contentCompressionResistancePriority(for axis: Int) -> Float {
        axis == 0 ? state.compressionResistancePriority.width : state.compressionResistancePriority.height
    }

    /// A nib's priorities, "{horizontal, vertical}".
    static func priorities(_ text: String?) -> (width: Float, height: Float)? {
        guard let text else { return nil }
        let values = text.split(whereSeparator: { "{}, ".contains($0) }).compactMap { Float($0) }
        return values.count == 2 ? (values[0], values[1]) : nil
    }

    @ObjCMethod("dealloc")
    func dealloc() {
        for subview in state.subviews { subview.state.superview = nil }
        state.layer.setDelegate(nil)
        GeometryObservers.remove(objcObject)
        UIView.states.remove(objcObject)
        UIView.guides.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: UIView.objCClass.pointer)
    }

    // MARK: Geometry

    @ObjCMethod("frame") func frame() -> CGRect { state.frame }

    @ObjCMethod("setFrame:")
    func setFrame(_ frame: CGRect) {
        let state = state
        let size = state.bounds.size
        state.frame = frame
        Updates.schedule()
        // As UIKit, only a new size lays the view out again: a view moved,
        // as a pinned header follows the scrolling, keeps its layout.
        guard state.bounds.size != size else { return }
        state.needsLayout = true
        boundsSizeChanged(from: size)
    }

    @ObjCMethod("bounds") func bounds() -> CGRect { state.bounds }

    /// Keeps the center, so the frame grows or shrinks around it.
    @ObjCMethod("setBounds:")
    func setBounds(_ bounds: CGRect) {
        let state = state
        let size = state.bounds.size
        state.bounds = bounds
        state.needsLayout = true
        if state.bounds.size != size { boundsSizeChanged(from: size) }
    }

    /// A view that draws redraws at its new size, as with the redraw
    /// content mode; its subviews resize by their autoresizing masks.
    private func boundsSizeChanged(from size: CGSize) {
        let state = state
        if state.contentMode == 3 { state.geometry.needsDisplay = true }
        guard state.autoresizesSubviews else { return }
        let delta = CGSize(width: state.bounds.width - size.width, height: state.bounds.height - size.height)
        for subview in state.subviews where subview.state.autoresizingMask != 0 {
            let mask = subview.state.autoresizingMask, frame = subview.state.frame
            let (x, width) = Autoresizing.resize(frame.minX, frame.width, size.width - frame.maxX, by: delta.width,
                                                 flexible: (mask & 1 != 0, mask & 2 != 0, mask & 4 != 0))
            let (y, height) = Autoresizing.resize(frame.minY, frame.height, size.height - frame.maxY, by: delta.height,
                                                  flexible: (mask & 8 != 0, mask & 16 != 0, mask & 32 != 0))
            let resized = CGRect(x: x, y: y, width: width, height: height)
            if resized != frame { subview.sendSetFrame(resized) }
        }
    }

    @ObjCMethod("transform") func transform() -> CGAffineTransform { state.geometry.transform }
    @ObjCMethod("setTransform:") func setTransform(_ transform: CGAffineTransform) { state.geometry.transform = transform }

    @ObjCMethod("center") func center() -> CGPoint { state.center }
    @ObjCMethod("setCenter:") func setCenter(_ center: CGPoint) { state.center = center }

    // MARK: Appearance

    /// The device's, in the appearance the view, its controller or the
    /// nearest superview or controller above it overrides it with.
    @ObjCMethod("traitCollection") func traitCollection() -> UITraitCollection { UITraitCollection.device(style: interfaceStyle) }

    /// Nothing to do here; subclasses override it.
    @ObjCMethod("traitCollectionDidChange:") func traitCollectionDidChange(_ previous: UITraitCollection?) {}

    @ObjCMethod("overrideUserInterfaceStyle") func overrideUserInterfaceStyle() -> Int { state.userInterfaceStyle }
    @ObjCMethod("setOverrideUserInterfaceStyle:")
    func setOverrideUserInterfaceStyle(_ style: Int) {
        let previous = traitCollection()
        state.userInterfaceStyle = style
        announceTraitChange(from: previous)
    }

    /// The appearance this view is drawn in: the first override from it up.
    var interfaceStyle: Int {
        var current: UIView? = self
        while let view = current {
            if view.state.userInterfaceStyle != 0 { return view.state.userInterfaceStyle }
            if let controller = view.state.viewController.map({ UIViewController.wrap($0) }),
               controller.state.userInterfaceStyle != 0 {
                return controller.state.userInterfaceStyle
            }
            current = view.state.superview.map { UIView.wrap($0) }
        }
        return SystemAppearance.style
    }

    /// Sends -traitCollectionDidChange: to this view, its subviews and their
    /// controllers when their appearance changed.
    func announceTraitChange(from previous: UITraitCollection) {
        guard previous.traits.style != interfaceStyle else { return }
        var pending = [self]
        while let view = pending.popLast() {
            view.state.lastNotedTraits = view.sendTraitCollection()
            view.sendTraitCollectionDidChange(previous)
            view.callTraitObservers(previous)
            if let controller = view.state.viewController {
                NSObject(controller).sendTraitCollectionDidChange(previous)
                UIViewController.wrap(controller).callTraitObservers(previous)
            }
            pending.append(contentsOf: view.state.subviews)
        }
    }

    /// Refreshes the effective traits of the subtree and delivers changes
    /// to views and their controllers. Native view subclasses can supply
    /// their own trait collection.
    @ObjCMethod("_noteTraitsDidChangeRecursively")
    final func noteTraitsDidChangeRecursively() {
        var pending = [self]
        while let view = pending.popLast() {
            pending.append(contentsOf: view.state.subviews)
            guard let current = view.sendTraitCollection() else { continue }
            let previous = view.state.lastNotedTraits
            view.state.lastNotedTraits = current
            guard let previous, !current.sendIsEqual(previous) else { continue }
            view.sendTraitCollectionDidChange(previous)
            view.callTraitObservers(previous)
            if let controller = view.state.viewController {
                NSObject(controller).sendTraitCollectionDidChange(previous)
                UIViewController.wrap(controller).callTraitObservers(previous)
            }
            view.setNeedsLayout()
        }
    }

    /// iOS 17's trait overrides: the style set on it is the view's override.
    /// Trait changes are delivered as they happen here: nothing waits to be updated.
    @ObjCMethod("updateTraitsIfNeeded") func updateTraitsIfNeeded() {}
    @ObjCMethod("traitOverrides")
    func traitOverrides() -> NSObject {
        let overrides = UITraitOverrides.objCClass.object.allocated().unsafeCast(to: UITraitOverrides.self)
        overrides.overrides.viewOwner = self
        return overrides
    }

    /// The focus group a keyboard's focus moves within: there is no focus
    /// system here, so it's kept only for the getter.
    @ObjCMethod("hoverStyle") final func hoverStyle() -> NSObject? { state.hoverStyle }
    @ObjCMethod("setHoverStyle:") final func setHoverStyle(_ style: NSObject?) { state.hoverStyle = style }
    @ObjCMethod("focusEffect") final func focusEffect() -> NSObject? { state.focusEffect }
    @ObjCMethod("setFocusEffect:") final func setFocusEffect(_ effect: NSObject?) { state.focusEffect = effect }
    @ObjCMethod("focusGroupIdentifier") func focusGroupIdentifier() -> String? { state.focusGroupIdentifier }
    @ObjCMethod("setFocusGroupIdentifier:")
    func setFocusGroupIdentifier(_ identifier: String?) { state.focusGroupIdentifier = identifier }

    // MARK: Trait change registrations

    @ObjCMethod("registerForTraitChanges:withHandler:")
    func registerForTraitChanges(_ traits: NSObject?, withHandler handler: ObjCBlock) -> NSObject {
        let token = ObjCClass(named: "NSObject").object.newInstance()
        state.traitObservers.append(TraitObserver(token: token, block: handler, target: nil, action: nil))
        return token
    }

    @ObjCMethod("registerForTraitChanges:withTarget:action:")
    func registerForTraitChanges(_ traits: NSObject?, withTarget target: NSObject?, action: ObjCSelector?) -> NSObject {
        let token = ObjCClass(named: "NSObject").object.newInstance()
        state.traitObservers.append(TraitObserver(token: token, block: nil, target: target, action: action))
        return token
    }

    @ObjCMethod("unregisterForTraitChanges:")
    func unregisterForTraitChanges(_ token: NSObject?) {
        state.traitObservers.removeAll { $0.token.objcObject == token?.objcObject }
    }

    /// Calls the registrations made for any trait: a change of the traits
    /// here is of the appearance alone.
    func callTraitObservers(_ previous: UITraitCollection) {
        TraitObserver.call(state.traitObservers, for: objcObject, previous: previous)
    }

    @ObjCMethod("isHidden") func isHidden() -> Bool { state.hidden }
    /// A stack view closes up around an arranged subview that hides. As
    /// with the other changes that show, the next update pass draws it.
    @ObjCMethod("setHidden:")
    func setHidden(_ hidden: Bool) {
        guard hidden != state.hidden else { return }
        state.hidden = hidden
        Updates.schedule()
        if let superview = state.superview, ObjCRuntime.isKind(superview, of: UIStackView.objCClass.pointer) {
            UIView.wrap(superview).unsafeCast(to: UIStackView.self).arrangementChanged()
        }
    }
    @ObjCMethod("alpha") func alpha() -> CGFloat { state.alpha }
    @ObjCMethod("setAlpha:")
    func setAlpha(_ alpha: CGFloat) {
        state.alpha = alpha
        Updates.schedule()
    }
    @ObjCMethod("maskView") func maskView() -> UIView? { state.maskView }
    @ObjCMethod("setMaskView:")
    func setMaskView(_ view: UIView?) {
        let state = state
        if let view {
            // A mask owns a separate layer tree. Reject an attached layer
            // or an ancestor, including a cycle through another mask.
            let mask = view.state.layer!
            guard mask.superlayer() == nil else { return }
            var current: CALayer? = state.layer
            while let layer = current {
                guard layer.objcObject != mask.objcObject else { return }
                current = layer.superlayer()
            }
        }
        state.layer.setMask(view?.state.layer)
        state.maskView = view
        Updates.schedule()
    }

    @ObjCMethod("backgroundColor") func backgroundColor() -> UIColor? { state.backgroundColor }

    @ObjCMethod("setBackgroundColor:")
    func setBackgroundColor(_ color: UIColor?) {
        let state = state
        state.backgroundColor = color
        state.geometry.backgroundColor = color?.sendCGColor()
    }

    /// Pixels per point of the layer's content.
    @ObjCMethod("contentScaleFactor") func contentScaleFactor() -> CGFloat { state.geometry.contentsScale }

    @ObjCMethod("setContentScaleFactor:")
    func setContentScaleFactor(_ scale: CGFloat) {
        // A scale that is not positive leaves the view's as it is: a game
        // that passes zero for "the screen's" (BioShock) would otherwise
        // have a layer with no pixels.
        guard scale > 0 else { return }
        state.geometry.contentsScale = scale
        state.geometry.needsDisplay = true
    }

    @ObjCMethod("clipsToBounds") func clipsToBounds() -> Bool { state.geometry.masksToBounds }
    @ObjCMethod("setClipsToBounds:") func setClipsToBounds(_ clips: Bool) { state.geometry.masksToBounds = clips }
    @ObjCMethod("isOpaque") func isOpaque() -> Bool { state.geometry.isOpaque }
    @ObjCMethod("setOpaque:") func setOpaque(_ opaque: Bool) { state.geometry.isOpaque = opaque }
    @ObjCMethod("clearsContextBeforeDrawing") func clearsContextBeforeDrawing() -> Bool { state.clearsContextBeforeDrawing }
    @ObjCMethod("setClearsContextBeforeDrawing:")
    func setClearsContextBeforeDrawing(_ clears: Bool) { state.clearsContextBeforeDrawing = clears }
    @ObjCMethod("contentMode") func contentMode() -> Int { state.contentMode }
    @ObjCMethod("setContentMode:") func setContentMode(_ mode: Int) { state.contentMode = mode }
    @ObjCMethod("semanticContentAttribute") func semanticContentAttribute() -> Int { state.semanticContentAttribute }
    @ObjCMethod("setSemanticContentAttribute:") func setSemanticContentAttribute(_ attribute: Int) { state.semanticContentAttribute = attribute }
    /// The direction a semantic content attribute lays out in: only force right to left (4) is right to left, as the system language is left to right.
    @ObjCClassMethod("userInterfaceLayoutDirectionForSemanticContentAttribute:")
    static func userInterfaceLayoutDirection(_ cls: ObjCClass, forSemanticContentAttribute attribute: Int) -> Int { attribute == 4 ? 1 : 0 }

    @ObjCClassMethod("userInterfaceLayoutDirectionForSemanticContentAttribute:relativeToLayoutDirection:")
    static func userInterfaceLayoutDirection(_ cls: ObjCClass, forSemanticContentAttribute attribute: Int, relativeTo direction: Int) -> Int {
        attribute == 3 ? 0 : attribute == 4 ? 1 : direction
    }

    @ObjCMethod("effectiveUserInterfaceLayoutDirection") func effectiveUserInterfaceLayoutDirection() -> Int { state.semanticContentAttribute == 4 ? 1 : 0 }
    @ObjCMethod("autoresizingMask") func autoresizingMask() -> UInt { state.autoresizingMask }
    @ObjCMethod("setAutoresizingMask:") func setAutoresizingMask(_ mask: UInt) { state.autoresizingMask = mask }
    @ObjCMethod("autoresizesSubviews") func autoresizesSubviews() -> Bool { state.autoresizesSubviews }
    @ObjCMethod("setAutoresizesSubviews:") func setAutoresizesSubviews(_ autoresizes: Bool) { state.autoresizesSubviews = autoresizes }
    @ObjCMethod("isMultipleTouchEnabled") func isMultipleTouchEnabled() -> Bool { state.multipleTouchEnabled }
    @ObjCMethod("setMultipleTouchEnabled:") func setMultipleTouchEnabled(_ enabled: Bool) { state.multipleTouchEnabled = enabled }
    @ObjCMethod("isExclusiveTouch") func isExclusiveTouch() -> Bool { state.exclusiveTouch }
    @ObjCMethod("setExclusiveTouch:") func setExclusiveTouch(_ exclusive: Bool) { state.exclusiveTouch = exclusive }

    /// UIKit's private Swift storage is owned by each view and created on demand.
    @ObjCMethod("_typedStorage")
    final func typedStorage() -> NSObject? {
        if let storage = state.typedStorage { return storage }
        guard let cls = Classes.named("_UITypedStorage") else { return nil }
        let storage = cls.object.newInstance()
        state.typedStorage = storage
        return storage
    }

    @ObjCMethod("tintColor")
    func tintColor() -> UIColor { undimmedTintColor() }

    /// The view's inherited tint before any tint adjustment is applied.
    @ObjCMethod("_undimmedTintColor")
    final func undimmedTintColor() -> UIColor {
        var current: UnsafeMutableRawPointer? = objcObject
        while let view = current {
            let state = UIView.states[view]
            if let tint = state.tintColor { return tint }
            current = state.superview
        }
        return UIColor.systemBlue()
    }

    /// The view and those under it that take its tint hear of the change.
    @ObjCMethod("setTintColor:")
    func setTintColor(_ color: UIColor?) {
        state.tintColor = color
        UIView.tintChanged(self)
    }

    private static func tintChanged(_ view: UIView) {
        view.sendTintColorDidChange()
        for subview in view.state.subviews where subview.state.tintColor == nil { tintChanged(subview) }
    }

    @ObjCMethod("tintColorDidChange") func tintColorDidChange() {}
    /// UIViewTintAdjustmentMode: the tint is never dimmed, so normal (1).
    @ObjCMethod("tintAdjustmentMode") func tintAdjustmentMode() -> Int { 1 }
    @ObjCMethod("setTintAdjustmentMode:") func setTintAdjustmentMode(_ mode: Int) {}
    // The content size category is the same everywhere, so its limits
    // are kept as said and change nothing.
    @ObjCMethod("minimumContentSizeCategory") func minimumContentSizeCategory() -> String? { nil }
    @ObjCMethod("setMinimumContentSizeCategory:") func setMinimumContentSizeCategory(_ category: String?) {}
    @ObjCMethod("maximumContentSizeCategory") func maximumContentSizeCategory() -> String? { nil }
    @ObjCMethod("setMaximumContentSizeCategory:") func setMaximumContentSizeCategory(_ category: String?) {}
    @ObjCMethod("tag") func tag() -> Int { state.tag }
    @ObjCMethod("setTag:") func setTag(_ tag: Int) { state.tag = tag }
    @ObjCMethod("isUserInteractionEnabled") func isUserInteractionEnabled() -> Bool { state.userInteractionEnabled }
    @ObjCMethod("setUserInteractionEnabled:") func setUserInteractionEnabled(_ enabled: Bool) {
        state.userInteractionEnabled = enabled
    }
    @ObjCMethod("accessibilityIdentifier") func accessibilityIdentifier() -> String? { state.accessibilityIdentifier }
    @ObjCMethod("setAccessibilityIdentifier:") func setAccessibilityIdentifier(_ identifier: String?) {
        state.accessibilityIdentifier = identifier
    }
    @ObjCMethod("restorationIdentifier") func restorationIdentifier() -> String? { state.restorationIdentifier }
    @ObjCMethod("setRestorationIdentifier:") func setRestorationIdentifier(_ identifier: String?) {
        state.restorationIdentifier = identifier
    }

    // MARK: Hierarchy

    @ObjCMethod("superview") func superview() -> UIView? { state.superview.map(UIView.wrap) }
    @ObjCMethod("subviews") func subviews() -> NSObject { NSMutableArray.of(state.subviews) }
    @ObjCMethod("interactions") func interactions() -> NSObject { NSMutableArray.of(state.interactions) }
    @ObjCMethod("setInteractions:") func setInteractions(_ interactions: NSObject?) {
        state.interactions = interactions.map { $0.unsafeCast(to: NSArray.self).elements } ?? []
    }
    @ObjCMethod("addInteraction:") func addInteraction(_ interaction: NSObject?) {
        guard let interaction else { return }
        state.interactions.append(interaction)
        // UIInteraction's -willMoveToView: and -didMoveToView:, where it has them.
        typealias Send = @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer?, UnsafeMutableRawPointer?) -> Void
        for selector in ["willMoveToView:", "didMoveToView:"] where interaction.responds(to: selector) {
            unsafeBitCast(ObjCRuntime.msgSend, to: Send.self)(interaction.objcObject, ObjCRuntime.selector(selector), objcObject)
        }
    }
    @ObjCMethod("removeInteraction:") func removeInteraction(_ interaction: NSObject?) {
        guard let interaction else { return }
        state.interactions.removeAll { $0.objcObject == interaction.objcObject }
    }

    /// The window the view is in: the nearest UIWindow at or above it.
    @ObjCMethod("window")
    func window() -> UIView? { windowObject.map(UIView.wrap) }

    var windowObject: UnsafeMutableRawPointer? {
        var current: UnsafeMutableRawPointer? = objcObject
        while let view = current {
            if UIView.wrap(view).is(UIWindow.self) { return view }
            current = UIView.states[view].superview
        }
        return nil
    }

    /// Nil adds nothing, as on iOS.
    @ObjCMethod("addSubview:")
    func addSubview(_ view: UIView?) {
        guard let view else {
            uikitWarning("-[UIView addSubview:] with nil")
            return
        }
        insert(view, at: state.subviews.count)
    }

    // A nil view inserts nothing, as addSubview: does.
    @ObjCMethod("insertSubview:atIndex:")
    func insertSubview(_ view: UIView?, at index: Int) {
        guard let view else { return uikitWarning("-[UIView insertSubview:atIndex:] with nil") }
        insert(view, at: index)
    }

    @ObjCMethod("insertSubview:belowSubview:")
    func insertSubview(_ view: UIView?, below sibling: UIView?) {
        guard let view else { return uikitWarning("-[UIView insertSubview:belowSubview:] with nil") }
        insert(view, at: sibling.flatMap(index(of:)) ?? 0)
    }

    @ObjCMethod("insertSubview:aboveSubview:")
    func insertSubview(_ view: UIView?, above sibling: UIView?) {
        guard let view else { return uikitWarning("-[UIView insertSubview:aboveSubview:] with nil") }
        insert(view, at: sibling.flatMap(index(of:)).map { $0 + 1 } ?? state.subviews.count)
    }

    // No view moves nothing, as on iOS (an outlet a layout leaves out).
    @ObjCMethod("bringSubviewToFront:")
    func bringSubviewToFront(_ view: UIView?) {
        guard let view, let index = index(of: view) else { return }
        state.subviews.append(state.subviews.remove(at: index))
        placeLayer(of: view)
    }

    @ObjCMethod("sendSubviewToBack:")
    func sendSubviewToBack(_ view: UIView?) {
        guard let view, let index = index(of: view) else { return }
        state.subviews.insert(state.subviews.remove(at: index), at: 0)
        placeLayer(of: view)
    }

    @ObjCMethod("exchangeSubviewAtIndex:withSubviewAtIndex:")
    func exchangeSubview(at first: Int, withSubviewAt second: Int) {
        let subviews = state.subviews
        guard subviews.indices.contains(first), subviews.indices.contains(second) else { return }
        state.subviews.swapAt(first, second)
        placeLayer(of: subviews[first])
        placeLayer(of: subviews[second])
    }

    /// Puts a subview's layer among the layer's sublayers where the
    /// subview is among the subviews: below the next subview's layer.
    private func placeLayer(of view: UIView) {
        let subviews = state.subviews
        guard let index = index(of: view) else { return }
        let layer = state.layer!, sublayer = view.state.layer!
        if index + 1 < subviews.count {
            layer.insertSublayer(sublayer, below: subviews[index + 1].state.layer)
        } else {
            layer.addSublayer(sublayer)
        }
    }

    @ObjCMethod("removeFromSuperview")
    func removeFromSuperview() {
        guard let superviewObject = state.superview else { return }
        let superview = UIView.wrap(superviewObject)
        removeConstraintsToSubtree()
        let window = windowObject
        superview.sendWillRemoveSubview(self)
        sendWillMoveToSuperview(nil)
        if window != nil { UIView.willMove(self, toWindow: nil) }
        superview.state.subviews.removeAll { $0.objcObject == objcObject }
        state.superview = nil
        state.layer.removeFromSuperlayer()
        if window != nil { UIView.didMoveToWindow(self) }
        sendDidMoveToSuperview()
        Updates.schedule()
    }

    /// Removes from the view's ancestors the constraints that refer to it,
    /// to a view in its subtree or to a guide one of them owns, as UIKit
    /// does when a view leaves its superview: constraints don't keep their
    /// items, which would otherwise outlive them.
    private func removeConstraintsToSubtree() {
        var subtree: Set<UnsafeMutableRawPointer> = []
        var pending = [self]
        while let view = pending.popLast() {
            subtree.insert(view.objcObject)
            pending.append(contentsOf: view.state.subviews)
        }
        func refers(_ item: UnsafeMutableRawPointer?) -> Bool {
            guard let item else { return false }
            return subtree.contains(item) || (LayoutItems.resolve(item).map { subtree.contains($0.view.objcObject) } ?? false)
        }
        var ancestor = state.superview.map(UIView.wrap)
        while let view = ancestor {
            view.state.constraints.removeAll { constraint in
                guard let constraintState = constraint.as(NSLayoutConstraint.self)?.state,
                      refers(constraintState.firstItem) || refers(constraintState.secondItem) else { return false }
                constraintState.active = false
                if let traced = constraint.as(NSLayoutConstraint.self) { ConstraintTrace.note(traced, "dropped, \(ConstraintTrace.name(self.objcObject)) left \(ConstraintTrace.name(self.state.superview))") }
                return true
            }
            ancestor = view.state.superview.map(UIView.wrap)
        }
    }

    /// Adds or moves `view` here, with UIKit's callbacks: the superview
    /// move, then the window move down the subtree, then the superview
    /// notified.
    private func insert(_ view: UIView, at index: Int) {
        guard view.objcObject != objcObject else { return }
        if view.state.superview == objcObject {
            guard let current = self.index(of: view) else { return }
            let moved = state.subviews.remove(at: current)
            state.subviews.insert(moved, at: min(max(index, 0), state.subviews.count))
            placeLayer(of: moved)
            return
        }
        let oldSuperview = view.state.superview.map(UIView.wrap)
        let oldWindow = view.windowObject, newWindow = windowObject
        oldSuperview?.sendWillRemoveSubview(view)
        view.sendWillMoveToSuperview(self)
        if oldWindow != newWindow { UIView.willMove(view, toWindow: newWindow) }
        oldSuperview?.state.subviews.removeAll { $0.objcObject == view.objcObject }
        state.subviews.insert(view, at: min(max(index, 0), state.subviews.count))
        view.state.superview = objcObject
        placeLayer(of: view)
        if oldWindow != newWindow { UIView.didMoveToWindow(view) }
        view.sendDidMoveToSuperview()
        sendDidAddSubview(view)
        setNeedsLayout()
    }

    private func index(of view: UIView) -> Int? {
        state.subviews.firstIndex { $0.objcObject == view.objcObject }
    }

    /// -willMoveToWindow: to a subtree, each view before its subviews.
    static func willMove(_ view: UIView, toWindow window: UnsafeMutableRawPointer?) {
        if let controller = view.state.viewController { UIViewController.wrap(controller).viewWillMove(toWindow: window) }
        view.sendWillMoveToWindow(window.map(UIView.wrap))
        for subview in view.state.subviews { willMove(subview, toWindow: window) }
    }

    /// -didMoveToWindow to a subtree, each view after its subviews.
    static func didMoveToWindow(_ view: UIView) {
        for subview in view.state.subviews { didMoveToWindow(subview) }
        view.sendDidMoveToWindow()
    }

    @ObjCMethod("viewWithTag:")
    func viewWithTag(_ tag: Int) -> UIView? {
        if state.tag == tag { return self }
        // Subviews are sent -viewWithTag:, which they can override; a view's
        // own -tag isn't asked for, as it is in AppKit.
        typealias Find = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, Int) -> UnsafeMutableRawPointer?
        for subview in state.subviews {
            let found = unsafeBitCast(ObjCRuntime.msgSend, to: Find.self)(subview.objcObject, ObjCRuntime.selector("viewWithTag:"), tag)
            if let found { return UIView.wrap(found) }
        }
        return nil
    }

    /// Has the first responder resign, if it is this view or one inside
    /// it: true if it did, or if there was none to.
    @ObjCMethod("endEditing:")
    func endEditing(_ force: Bool) -> Bool {
        guard let responder = Keyboard.responder, let view = responder.as(UIView.self), view.isDescendant(of: self) else {
            return false
        }
        return responder.sendResignFirstResponder() || force
    }

    @ObjCMethod("isDescendantOfView:")
    func isDescendant(of view: UIView?) -> Bool {
        guard let view else { return false }
        var current: UnsafeMutableRawPointer? = objcObject
        while let candidate = current {
            if candidate == view.objcObject { return true }
            current = UIView.states[candidate].superview
        }
        return false
    }

    // The hierarchy's callbacks, for subclasses.
    @ObjCMethod("willMoveToSuperview:") func willMoveToSuperview(_ superview: UIView?) {}
    @ObjCMethod("didMoveToSuperview") func didMoveToSuperview() {}
    @ObjCMethod("willMoveToWindow:") func willMoveToWindow(_ window: UIView?) {}
    @ObjCMethod("didMoveToWindow") func didMoveToWindow() {}
    @ObjCMethod("didAddSubview:") func didAddSubview(_ subview: UIView) {}
    @ObjCMethod("willRemoveSubview:") func willRemoveSubview(_ subview: UIView) {}

    // MARK: Coordinates

    /// A point in this view's bounds, in its window's base coordinates.
    private func toBase(_ point: CGPoint) -> CGPoint {
        var point = point
        var current: UnsafeMutableRawPointer? = objcObject
        while let view = current {
            let state = UIView.state(of: view)
            guard let superview = state.superview else { break }
            let frame = state.frame
            point = CGPoint(x: point.x - state.bounds.origin.x + frame.origin.x,
                            y: point.y - state.bounds.origin.y + frame.origin.y)
            current = superview
        }
        return point
    }

    private func fromBase(_ point: CGPoint) -> CGPoint {
        let origin = toBase(.zero)
        return CGPoint(x: point.x - origin.x, y: point.y - origin.y)
    }

    /// A point of this view's bounds in the bounds of a view it's the
    /// superview of or a subview of, which is a shift by where the subview
    /// sits; nil for any other view. A hit test converts to each subview
    /// down the tree, and going up to the window from both ends for each
    /// would cost the tree's depth every time.
    private func convertToNeighbor(_ point: CGPoint, _ view: UIView) -> CGPoint? {
        let child = view.state
        if child.superview == objcObject {
            let frame = child.frame
            return CGPoint(x: point.x - frame.origin.x + child.bounds.origin.x, y: point.y - frame.origin.y + child.bounds.origin.y)
        }
        let state = state
        if state.superview == view.objcObject {
            let frame = state.frame
            return CGPoint(x: point.x - state.bounds.origin.x + frame.origin.x, y: point.y - state.bounds.origin.y + frame.origin.y)
        }
        return nil
    }

    @ObjCMethod("convertPoint:toView:")
    func convert(_ point: CGPoint, to view: UIView?) -> CGPoint {
        if let view, let converted = convertToNeighbor(point, view) { return converted }
        let base = toBase(point)
        return view?.fromBase(base) ?? base
    }

    @ObjCMethod("convertPoint:fromView:")
    func convert(_ point: CGPoint, from view: UIView?) -> CGPoint {
        if let view, let converted = view.convertToNeighbor(point, self) { return converted }
        return fromBase(view?.toBase(point) ?? point)
    }

    @ObjCMethod("convertRect:toView:")
    func convert(_ rect: CGRect, to view: UIView?) -> CGRect {
        CGRect(origin: convert(rect.origin, to: view), size: rect.size)
    }

    @ObjCMethod("convertRect:fromView:")
    func convert(_ rect: CGRect, from view: UIView?) -> CGRect {
        CGRect(origin: convert(rect.origin, from: view), size: rect.size)
    }

    // UICoordinateSpace: another view's space, or else the window's.

    private func view(of space: NSObject) -> UIView? { space.as(UIView.self) }

    @ObjCMethod("convertPoint:toCoordinateSpace:")
    func convert(_ point: CGPoint, toCoordinateSpace space: NSObject) -> CGPoint { convert(point, to: view(of: space)) }

    @ObjCMethod("convertPoint:fromCoordinateSpace:")
    func convert(_ point: CGPoint, fromCoordinateSpace space: NSObject) -> CGPoint { convert(point, from: view(of: space)) }

    @ObjCMethod("convertRect:toCoordinateSpace:")
    func convert(_ rect: CGRect, toCoordinateSpace space: NSObject) -> CGRect { convert(rect, to: view(of: space)) }

    @ObjCMethod("convertRect:fromCoordinateSpace:")
    func convert(_ rect: CGRect, fromCoordinateSpace space: NSObject) -> CGRect { convert(rect, from: view(of: space)) }

    // MARK: Layout

    /// Marks the view, and has the next update pass lay it out, as Core
    /// Animation commits at the end of the run loop's turn: changes made
    /// from a timer or a message performed on the main thread show too.
    @ObjCMethod("setNeedsLayout")
    func setNeedsLayout() {
        if LayoutTrace.enabled, !state.needsLayout { LayoutTrace.marked(self) }
        state.needsLayout = true
        Updates.schedule()
    }

    /// A change to the view's intrinsic size: the ancestors whose layout
    /// solves the view solve it again, and are laid out if a frame comes
    /// out different. A size that changes nothing lays nothing out, so a
    /// view that sets its labels' text when laid out settles.
    func superviewNeedsLayout() { constraintsNeedSolving() }

    /// A constraint on the view changed: it and the ancestors whose layout
    /// solves it solve their constraints again in the next pass.
    func constraintsNeedSolving() {
        var view = self
        view.state.constraintsChanged = true
        while let superview = view.state.superview {
            let next = UIView.wrap(superview)
            next.state.constraintsChanged = true
            guard !next.state.translatesAutoresizingMaskIntoConstraints else { break }
            view = next
        }
        Updates.schedule()
    }

    /// Lays out the subtree's views that need it, each before its subviews.
    /// A controller's view is laid out between its controller's
    /// -viewWillLayoutSubviews and -viewDidLayoutSubviews.
    @ObjCMethod("layoutIfNeeded")
    func layoutIfNeeded() {
        // As Core Animation, a view laying itself out is not laid out again
        // from inside: a controller that sets frames and asks for layout in
        // -viewDidLayoutSubviews would otherwise recurse until the stack ends.
        if state.layingOut { return }
        // A view whose constraints may use its safe area is laid out again
        // when the area changes, as when its screen slides into place.
        if let guides = UIView.guides.existing(objcObject), guides.safeArea != nil {
            let insets = safeAreaInsets()
            if insets != guides.laidOutSafeArea {
                guides.laidOutSafeArea = insets
                state.needsLayout = true
                sendSafeAreaInsetsDidChange()
            }
        }
        // Changed constraints that give the frames there already were lay
        // nothing out again, as on iOS: code that sets its constraints
        // anew each time it is laid out would otherwise never settle.
        if state.constraintsChanged, !state.needsLayout {
            state.constraintsChanged = false
            if AutoLayout.layOut(self) { state.needsLayout = true }
        }
        if state.needsLayout {
            state.needsLayout = false
            state.constraintsChanged = false
            if LayoutTrace.enabled { LayoutTrace.note(self) }
            defer { if LayoutTrace.enabled { LayoutTrace.layingOut.removeLast() } }
            // A layer class with its own -layoutSublayers (Texture's lays
            // out its node there) is sent it, and reaches the view through
            // -layoutSublayersOfLayer:, as Core Animation lays a view out.
            let layer = state.layer
            state.layingOut = true
            defer { state.layingOut = false }
            if let layer, Methods.overrides(layer.objcObject, "layoutSublayers", of: CALayer.objCClass.pointer) {
                layer.sendLayoutSublayers()
            } else {
                layoutSublayers(of: layer)
            }
        }
        for subview in state.subviews { subview.layoutIfNeeded() }
    }

    /// PERRY_UIKIT_LAYOUT_TRACE: every second in which views were laid
    /// out, how many times each class's were, the most first, and which
    /// views were marked as needing layout while which were being laid
    /// out, to find a layout that keeps asking for another; the first time
    /// each pair is seen, the return addresses of the calls that marked it.
    enum LayoutTrace {
        static let enabled = getenv("PERRY_UIKIT_LAYOUT_TRACE") != nil
        nonisolated(unsafe) static var counts: [String: Int] = [:]
        nonisolated(unsafe) static var marks: [String: Int] = [:]
        /// The classes of the views being laid out, innermost last.
        nonisolated(unsafe) static var layingOut: [String] = []
        nonisolated(unsafe) static var since = 0.0

        static func name(_ view: UIView) -> String {
            ObjCRuntime.objectClass(view.objcObject).flatMap { NSObject($0).describedByObject() } ?? "?"
        }

        /// A view is about to be laid out.
        static func note(_ view: UIView) {
            let name = name(view)
            layingOut.append(name)
            counts[name, default: 0] += 1
            let now = Clock.now
            guard now - since >= 1 else { return }
            since = now
            func top(_ counts: [String: Int]) -> String {
                counts.sorted { $0.value > $1.value }.prefix(12).map { "\($0.key) \($0.value)" }.joined(separator: ", ")
            }
            uikitWarning("layout: \(top(counts))")
            if !marks.isEmpty { uikitWarning("layout marked: \(top(marks))") }
            counts = [:]
            marks = [:]
        }

        nonisolated(unsafe) static var moves = 0

        /// Constraints gave a view another frame: the first forty, and
        /// every five hundredth after, are written.
        static func moved(_ view: UIView, from old: CGRect, to new: CGRect) {
            moves += 1
            guard moves <= 40 || moves % 500 == 0 else { return }
            uikitWarning("layout moved \(name(view)) from \(old.minX),\(old.minY) \(old.width)x\(old.height) to \(new.minX),\(new.minY) \(new.width)x\(new.height)")
        }

        /// A view that didn't need layout was marked as needing it.
        static func marked(_ view: UIView) {
            let key = "\(name(view)) during \(layingOut.last ?? "no layout")"
            if marks[key] == nil, !reported.contains(key), view.state.superview != nil || layingOut.last == name(view) {
                reported.insert(key)
                uikitWarning("layout marked \(key), by:\n\(callers())")
            }
            marks[key, default: 0] += 1
        }

        /// The marks whose callers were written: each once.
        nonisolated(unsafe) static var reported: Set<String> = []

        /// The return addresses of the calls that led here, a line each
        /// (glibc's backtrace, looked up as it has no Swift import).
        static func callers() -> String {
            typealias Backtrace = @convention(c) (UnsafeMutablePointer<UnsafeMutableRawPointer?>?, Int32) -> Int32
            guard let symbol = dlsym(dlopen(nil, RTLD_NOW), "backtrace") else { return "  (no backtrace)" }
            var frames = [UnsafeMutableRawPointer?](repeating: nil, count: 24)
            let count = Int(unsafeBitCast(symbol, to: Backtrace.self)(&frames, Int32(frames.count)))
            return frames.prefix(count).dropFirst(2).map { "  \(String(describing: $0))" }.joined(separator: "\n")
        }
    }

    /// The view's layout, as its layer's delegate: its controller is told
    /// before and after -layoutSubviews.
    @ObjCMethod("layoutSublayersOfLayer:")
    func layoutSublayers(of layer: CALayer?) {
        guard layer?.objcObject == state.layer?.objcObject else { return }
        let controller = state.viewController.map { NSObject($0) }
        updateConstraintsIfNeeded()
        controller?.sendViewWillLayoutSubviews()
        sendLayoutSubviews()
        controller?.sendViewDidLayoutSubviews()
    }

    // MARK: Gesture recognizers

    /// UIKit's private notice of ancestors' geometry changes, which
    /// SwiftUI's hosting view asks for: after an update pass the view is
    /// sent -_geometryChanges:forAncestor: if where it is in its window
    /// has changed since.
    @ObjCMethod("_registerForGeometryChanges") func registerForGeometryChanges() { GeometryObservers.register(self) }
    @ObjCMethod("_unregisterForGeometryChanges") func unregisterForGeometryChanges() { GeometryObservers.remove(objcObject) }

    @ObjCMethod("gestureRecognizers")
    func gestureRecognizers() -> NSObject? { state.gestureRecognizers.isEmpty ? nil : NSMutableArray.of(state.gestureRecognizers) }

    /// Replaces the recognizers, as a nib's outlet collection connects them.
    @ObjCMethod("setGestureRecognizers:")
    func setGestureRecognizers(_ recognizers: NSArray?) {
        for recognizer in state.gestureRecognizers { removeGestureRecognizer(recognizer) }
        for recognizer in recognizers?.elements.compactMap({ $0.as(UIGestureRecognizer.self) }) ?? [] {
            addGestureRecognizer(recognizer)
        }
    }

    /// A view lets the recognizers attached to it begin; a subclass that
    /// has its own answer sends this to super for the others.
    @ObjCMethod("gestureRecognizerShouldBegin:") func gestureRecognizerShouldBegin(_ recognizer: NSObject?) -> Bool { true }

    @ObjCMethod("addGestureRecognizer:")
    func addGestureRecognizer(_ recognizer: UIGestureRecognizer?) {
        // A program that could not make its recognizer passes nil, which UIKit ignores.
        guard let recognizer else { return }
        if let old = recognizer.state.view, old != objcObject { UIView.wrap(old).removeGestureRecognizer(recognizer) }
        guard !state.gestureRecognizers.contains(where: { $0.objcObject == recognizer.objcObject }) else { return }
        state.gestureRecognizers.append(recognizer)
        recognizer.state.view = objcObject
    }

    @ObjCMethod("removeGestureRecognizer:")
    func removeGestureRecognizer(_ recognizer: UIGestureRecognizer?) {
        guard let recognizer else { return }
        state.gestureRecognizers.removeAll { $0.objcObject == recognizer.objcObject }
        if recognizer.state.view == objcObject { recognizer.state.view = nil }
    }

    // MARK: Safe area and margins

    /// The parts of the view under its window's unsafe edges and under the
    /// bars of the navigation controller its controller is in, plus its
    /// controller's additional insets.
    /// The compositor has a rectangular usable area with no corner cutouts.
    @ObjCMethod("_safeAreaCornerInsets")
    final func safeAreaCornerInsets() -> UICornerInsets { UICornerInsets() }

    @ObjCMethod("safeAreaInsets")
    func safeAreaInsets() -> UIEdgeInsets { safeAreaInsets(ignoringController: false) }

    func safeAreaInsets(ignoringController: Bool) -> UIEdgeInsets {
        if self.is(UIWindow.self) { return Screen.safeAreaInsets }
        let state = state
        guard let superviewObject = state.superview, windowObject != nil else { return .zero }
        let superview = UIView.wrap(superviewObject)
        var superInsets = superview.safeAreaInsets(ignoringController: false)
        // A scroll view's content insets take in its safe area where it
        // adjusts them, as a list's under a navigation bar: its subviews,
        // as UIKit's, are not inset again there as they scroll.
        if let scrollView = superview.as(UIScrollView.self) {
            let absorbed = scrollView.adjustingSafeArea
            superInsets = UIEdgeInsets(top: max(0, superInsets.top - absorbed.top), left: max(0, superInsets.left - absorbed.left),
                                       bottom: max(0, superInsets.bottom - absorbed.bottom), right: max(0, superInsets.right - absorbed.right))
        }
        let safe = superview.state.bounds.inset(by: superInsets)
        let frame = convert(state.bounds, to: superview)
        // Only the superview's insets are unsafe, not its edges: a side it
        // has no inset on leaves the view's side safe, though the view
        // reaches past it, as a cell scrolled partly out of view.
        var insets = UIEdgeInsets(top: superInsets.top > 0 ? max(0, safe.minY - frame.minY) : 0,
                                  left: superInsets.left > 0 ? max(0, safe.minX - frame.minX) : 0,
                                  bottom: superInsets.bottom > 0 ? max(0, frame.maxY - safe.maxY) : 0,
                                  right: superInsets.right > 0 ? max(0, frame.maxX - safe.maxX) : 0)
        if !ignoringController, let controllerObject = state.viewController {
            let controller = UIViewController.wrap(controllerObject)
            if let parent = controller.state.parent, ObjCRuntime.isKind(parent, of: UINavigationController.objCClass.pointer) {
                let navigation = UINavigationController(objcObject: parent, ownership: .retain)
                let bar = navigation.navigationBar()
                if !navigation.navigation.barHidden, !bar.state.hidden, bar.windowObject != nil {
                    insets.top = max(insets.top, bar.convert(bar.state.bounds, to: self).maxY - state.bounds.minY)
                }
            }
            let extra = controller.state.additionalSafeAreaInsets
            insets = UIEdgeInsets(top: insets.top + extra.top, left: insets.left + extra.left,
                                  bottom: insets.bottom + extra.bottom, right: insets.right + extra.right)
        }
        return insets
    }

    @ObjCMethod("layoutMargins")
    func layoutMargins() -> UIEdgeInsets {
        let safe = state.respectsSafeAreaForMargins ? safeAreaInsets() : .zero
        let side: CGFloat = state.viewController != nil ? 16 : 8
        let directional = state.explicitDirectionalLayoutMargins.map { margins in
            traitCollection().layoutDirection() == 1
                ? UIEdgeInsets(top: margins.top, left: margins.right, bottom: margins.bottom, right: margins.left) : margins
        }
        var margins = directional ?? state.explicitLayoutMargins ?? UIEdgeInsets(top: safe.top + 8, left: side, bottom: safe.bottom + 8, right: side)
        margins.top = max(safe.top, margins.top)
        margins.left = max(safe.left, margins.left)
        margins.bottom = max(safe.bottom, margins.bottom)
        margins.right = max(safe.right, margins.right)
        if state.preservesParentMargins, let parent = superview() {
            let inherited = parent.sendLayoutMargins()
            let bounds = parent.state.bounds, frame = state.frame
            margins.top = max(margins.top, inherited.top - (frame.minY - bounds.minY))
            margins.left = max(margins.left, inherited.left - (frame.minX - bounds.minX))
            margins.bottom = max(margins.bottom, inherited.bottom - (bounds.maxY - frame.maxY))
            margins.right = max(margins.right, inherited.right - (bounds.maxX - frame.maxX))
        }
        return margins
    }

    @ObjCMethod("setLayoutMargins:") func setLayoutMargins(_ margins: UIEdgeInsets) {
        guard state.explicitLayoutMargins != margins || state.explicitDirectionalLayoutMargins != nil else { return }
        state.explicitLayoutMargins = margins
        state.explicitDirectionalLayoutMargins = nil
        marginsChanged()
    }
    @ObjCMethod("directionalLayoutMargins")
    final func directionalLayoutMargins() -> UIEdgeInsets {
        let margins = sendLayoutMargins()
        if traitCollection().layoutDirection() == 1 {
            return UIEdgeInsets(top: margins.top, left: margins.right, bottom: margins.bottom, right: margins.left)
        }
        return margins
    }
    @ObjCMethod("setDirectionalLayoutMargins:")
    final func setDirectionalLayoutMargins(_ margins: UIEdgeInsets) {
        guard state.explicitDirectionalLayoutMargins != margins || state.explicitLayoutMargins != nil else { return }
        state.explicitDirectionalLayoutMargins = margins
        state.explicitLayoutMargins = nil
        marginsChanged()
    }
    @ObjCMethod("insetsLayoutMarginsFromSafeArea") func insetsLayoutMarginsFromSafeArea() -> Bool { state.respectsSafeAreaForMargins }
    @ObjCMethod("setInsetsLayoutMarginsFromSafeArea:") func setInsetsLayoutMarginsFromSafeArea(_ insets: Bool) {
        guard state.respectsSafeAreaForMargins != insets else { return }
        state.respectsSafeAreaForMargins = insets
        marginsChanged()
    }
    @ObjCMethod("preservesSuperviewLayoutMargins") func preservesSuperviewLayoutMargins() -> Bool { state.preservesParentMargins }
    @ObjCMethod("setPreservesSuperviewLayoutMargins:") func setPreservesSuperviewLayoutMargins(_ preserves: Bool) {
        guard state.preservesParentMargins != preserves else { return }
        state.preservesParentMargins = preserves
        marginsChanged()
    }
    private func marginsChanged() {
        setNeedsUpdateConstraints()
        setNeedsLayout()
        sendLayoutMarginsDidChange()
    }
    @ObjCMethod("safeAreaInsetsDidChange") func safeAreaInsetsDidChange() {}
    @ObjCMethod("layoutMarginsDidChange") func layoutMarginsDidChange() {}

    /// Subviews laid out by constraints get their frames.
    @ObjCMethod("layoutSubviews") func layoutSubviews() { AutoLayout.layOut(self) }

    /// A plain view fits its current size.
    @ObjCMethod("sizeThatFits:") func sizeThatFits(_ size: CGSize) -> CGSize { state.bounds.size }

    @ObjCMethod("sizeToFit")
    func sizeToFit() {
        let size = sendSizeThatFits(state.bounds.size)
        let frame = state.frame
        setFrame(CGRect(origin: frame.origin, size: size))
    }

    // MARK: Drawing

    /// Draws nothing; a subclass that implements it draws its layer's
    /// content.
    @ObjCMethod("drawRect:") func draw(_ rect: CGRect) {}

    @ObjCMethod("setNeedsDisplay")
    func setNeedsDisplay() {
        state.geometry.needsDisplay = true
        Updates.schedule()
    }

    @ObjCMethod("setNeedsDisplayInRect:") func setNeedsDisplay(in rect: CGRect) { setNeedsDisplay() }

    /// Whether the view draws its layer's content: its class has -drawRect:.
    @ObjCMethod("_perryDrawsLayer:")
    func drawsLayer(_ layer: NSObject) -> Bool { Methods.overrides(objcObject, "drawRect:", of: UIView.objCClass.pointer) }

    /// The animation for a change to the layer inside an animation block;
    /// outside one, none, as a view's layer does not animate by itself.
    @ObjCMethod("actionForLayer:forKey:")
    func action(for layer: NSObject, forKey key: String) -> NSObject? {
        ViewAnimations.action(forKey: key) ?? NSNull.null()
    }

    /// The layer's content: -drawRect: with the layer's context current.
    @ObjCMethod("drawLayer:inContext:")
    func drawLayer(_ layer: CALayer, in context: UnsafeMutableRawPointer?) {
        guard let context else { return }
        let bounds = state.bounds
        Graphics.drawing(in: context) { sendDraw(bounds) }
    }

    /// Renders the view's hierarchy, laid out, into the current context,
    /// scaled to `rect`.
    @ObjCMethod("drawViewHierarchyInRect:afterScreenUpdates:")
    func drawHierarchy(in rect: CGRect, afterScreenUpdates: Bool) -> Bool {
        guard let context = Graphics.current else { return false }
        layoutIfNeeded()
        let bounds = state.bounds
        CG.saveGState(context)
        CG.translateCTM(context, rect.minX, rect.minY)
        if bounds.width > 0, bounds.height > 0 { CG.scaleCTM(context, rect.width / bounds.width, rect.height / bounds.height) }
        CG.translateCTM(context, -bounds.minX, -bounds.minY)
        state.layer.render(in: context)
        CG.restoreGState(context)
        return true
    }

    /// A new view the size of this one showing it as it is now: its
    /// hierarchy rendered, at the screen's scale, into its layer's contents.
    @ObjCMethod("snapshotViewAfterScreenUpdates:")
    func snapshotView(afterScreenUpdates: Bool) -> UIView? {
        snapshotView(of: state.bounds)
    }

    /// The part of the view in `rect`, as -snapshotViewAfterScreenUpdates:
    /// shows the whole. The view is not stretched, so the insets go unused.
    @ObjCMethod("resizableSnapshotViewFromRect:afterScreenUpdates:withCapInsets:")
    func resizableSnapshotView(from rect: CGRect, afterScreenUpdates: Bool, withCapInsets insets: UIEdgeInsets) -> UIView? {
        snapshotView(of: rect)
    }

    private func snapshotView(of rect: CGRect) -> UIView {
        let snapshot = UIView.objCClass.object.allocated()
            .initializeView(frame: CGRect(origin: .zero, size: rect.size)).unsafeCast(to: UIView.self)
        let scale = Screen.scale
        guard rect.width > 0, rect.height > 0, let context = CG.makeContext(size: rect.size, scale: scale, opaque: false) else {
            return snapshot
        }
        defer { CG.release(context) }
        let bounds = state.bounds
        Graphics.drawing(in: context) {
            _ = drawHierarchy(in: CGRect(x: bounds.minX - rect.minX, y: bounds.minY - rect.minY, width: bounds.width, height: bounds.height),
                              afterScreenUpdates: false)
        }
        if let image = CG.bitmapContextCreateImage(context) {
            snapshot.state.layer.setContents(NSObject(image))
            snapshot.state.layer.setContentsScale(scale)
            CG.release(image)
        }
        return snapshot
    }

    // MARK: Hit testing

    /// The deepest visible, interactive descendant containing `point`,
    /// front to back.
    @ObjCMethod("hitTest:withEvent:")
    func hitTest(_ point: CGPoint, with event: NSObject?) -> UIView? {
        let state = state
        guard !state.hidden, state.userInteractionEnabled, state.alpha > 0.01, sendPointInside(point, with: event) else { return nil }
        for subview in state.subviews.reversed() {
            let local = subview.convert(point, from: self)
            if let hit = subview.sendHitTest(local, with: event) { return hit }
        }
        return self
    }

    @ObjCMethod("pointInside:withEvent:")
    func pointInside(_ point: CGPoint, with event: NSObject?) -> Bool { state.bounds.contains(point) }

    // MARK: Responder chain

    /// The view's controller, if it is a controller's view; otherwise the
    /// superview.
    @ObjCMethod("nextResponder")
    override func nextResponder() -> NSObject? {
        if let controller = state.viewController { return NSObject(controller) }
        return state.superview.map(UIView.wrap)
    }
}

/// Views UIKit puts between a window and its root view controller's view.
/// They take no touches themselves: one that nothing in the controller's
/// views takes goes on to what is behind them in the window, such as a
/// game's GL view under the views of its interface.
@ObjCClass("UITransitionView")
open class UITransitionView: UIView {
    @ObjCMethod("hitTest:withEvent:")
    override func hitTest(_ point: CGPoint, with event: NSObject?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit?.objcObject == objcObject ? nil : hit
    }
}

@ObjCClass("UIDropShadowView")
open class UIDropShadowView: UIView {
    @ObjCMethod("hitTest:withEvent:")
    override func hitTest(_ point: CGPoint, with event: NSObject?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit?.objcObject == objcObject ? nil : hit
    }
}

/// UIView's messages, sent so subclasses' overrides run.
extension NSObject {
    @ObjCMethod("updateConstraints") func sendUpdateConstraints()
    @ObjCMethod("updateViewConstraints") func sendUpdateViewConstraints()

    @ObjCMethod("safeAreaInsetsDidChange") func sendSafeAreaInsetsDidChange()
    @ObjCMethod("layoutMarginsDidChange") func sendLayoutMarginsDidChange()
    @ObjCMethod("initWithFrame:")
    func initializeView(frame: CGRect) -> NSObject

    @ObjCMethod("willMoveToSuperview:") func sendWillMoveToSuperview(_ superview: UIView?)
    @ObjCMethod("didMoveToSuperview") func sendDidMoveToSuperview()
    @ObjCMethod("willMoveToWindow:") func sendWillMoveToWindow(_ window: UIView?)
    @ObjCMethod("didMoveToWindow") func sendDidMoveToWindow()
    @ObjCMethod("didAddSubview:") func sendDidAddSubview(_ subview: UIView)
    @ObjCMethod("willRemoveSubview:") func sendWillRemoveSubview(_ subview: UIView)
    @ObjCMethod("layoutSubviews") func sendLayoutSubviews()
    @ObjCMethod("tintColorDidChange") func sendTintColorDidChange()
    @ObjCMethod("sizeThatFits:") func sendSizeThatFits(_ size: CGSize) -> CGSize
    @ObjCMethod("layerClass") func sendLayerClass() -> ObjCClass
    @ObjCMethod("drawRect:") func sendDraw(_ rect: CGRect)
    @ObjCMethod("hitTest:withEvent:") func sendHitTest(_ point: CGPoint, with event: NSObject?) -> UIView?
    @ObjCMethod("pointInside:withEvent:") func sendPointInside(_ point: CGPoint, with event: NSObject?) -> Bool
}

/// UIViewAutoresizing: a superview's change in size is shared among a
/// subview's flexible leading margin, size and trailing margin, in
/// proportion to their current lengths, or evenly when those are all zero.
enum Autoresizing {
    static func resize(_ leading: CGFloat, _ length: CGFloat, _ trailing: CGFloat, by delta: CGFloat,
                       flexible: (leading: Bool, length: Bool, trailing: Bool)) -> (CGFloat, CGFloat) {
        guard delta != 0 else { return (leading, length) }
        let parts = [(flexible.leading, max(leading, 0)), (flexible.length, max(length, 0)), (flexible.trailing, max(trailing, 0))]
        let count = parts.filter(\.0).count
        guard count > 0 else { return (leading, length) }
        let total = parts.reduce(0) { $0 + ($1.0 ? $1.1 : 0) }
        func share(_ part: (Bool, CGFloat)) -> CGFloat {
            guard part.0 else { return 0 }
            return total > 0 ? delta * part.1 / total : delta / CGFloat(count)
        }
        return (leading + share(parts[0]), max(length + share(parts[1]), 0))
    }
}

extension NSObject {
    @ObjCMethod("viewWillTransitionToSize:withTransitionCoordinator:")
    func sendViewWillTransition(to size: CGSize, with coordinator: NSObject?)
}
