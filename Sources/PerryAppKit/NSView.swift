import CPerryGeometry
import Glibc
import PerryObjCInterop

// NSView: a rectangle in its superview, in AppKit's coordinates (origin at
// the bottom left, y up, unless the view is flipped). Every view in a
// window is backed by a layer, made by -makeBackingLayer (a Metal view's
// CAMetalLayer) when the view first needs one, and QuartzCore composites
// the window's content view's layer tree. A layer's frame is its view's,
// expressed in its superlayer's coordinates. Changing a view's frame
// moves and resizes its layer and autoresizes its subviews. A view whose class draws
// (overrides -drawRect:) is its layer's delegate, and draws into the
// layer's bitmap with an NSGraphicsContext current, in its own coordinates,
// when it needs display. Views from nibs decode their frame, flags,
// subviews and constraints; a view's constraints lay out its subviews when
// it lays out (Layout.swift).

@ObjCClass("NSView")
open class NSView: NSResponder {
    /// ProKit reads geometry and the view hierarchy through AppKit's ivars.
    override public class var objCInstanceVariables: [ObjCInstanceVariable] {
        [ObjCInstanceVariable("_frame", size: MemoryLayout<CGRect>.size, alignment: 3, types: "{CGRect={CGPoint=dd}{CGSize=dd}}"),
         ObjCInstanceVariable("_bounds", size: MemoryLayout<CGRect>.size, alignment: 3, types: "{CGRect={CGPoint=dd}{CGSize=dd}}"),
         ObjCInstanceVariable("_superview", types: "@"),
         ObjCInstanceVariable("_window", types: "@"),
         ObjCInstanceVariable("_vFlags", size: 8, alignment: 2, types: "Q"),
         ObjCInstanceVariable("_animations", types: "@"),
         ObjCInstanceVariable("_backgroundColor", types: "@"),
         ObjCInstanceVariable("_perryBackgroundColorSet", size: 1, alignment: 0, types: "C"),
         ObjCInstanceVariable("_cornerRadius", size: MemoryLayout<CGFloat>.size,
                              alignment: MemoryLayout<CGFloat>.size == 8 ? 3 : 2, types: MemoryLayout<CGFloat>.size == 8 ? "d" : "f"),
         ObjCInstanceVariable("_perryInactiveContentSizeConstraints", size: 1, alignment: 0, types: "C"),
         ObjCInstanceVariable("_perrySemanticContext", size: MemoryLayout<Int>.size,
                              alignment: MemoryLayout<Int>.size == 8 ? 3 : 2, types: MemoryLayout<Int>.size == 8 ? "q" : "i")]
    }

    private static let frameOffset = ObjCRuntime.ivarOffset(NSView.objCClass, "_frame")
    private static let boundsOffset = ObjCRuntime.ivarOffset(NSView.objCClass, "_bounds")
    private static let parentOffset = ObjCRuntime.ivarOffset(NSView.objCClass, "_superview")
    private static let windowOffset = ObjCRuntime.ivarOffset(NSView.objCClass, "_window")
    private static let animationsOffset = ObjCRuntime.ivarOffset(NSView.objCClass, "_animations")!
    private static let flagsOffset = ObjCRuntime.ivarOffset(NSView.objCClass, "_vFlags")
    private static let contentSizeConstraintFlagsOffset = ObjCRuntime.ivarOffset(NSView.objCClass, "_perryInactiveContentSizeConstraints")!
    private static let semanticContextOffset = ObjCRuntime.ivarOffset(NSView.objCClass, "_perrySemanticContext")!
    private static let cornerRadiusOffset = ObjCRuntime.ivarOffset(NSView.objCClass, "_cornerRadius")!
    private static let backgroundColorOffset = ObjCRuntime.ivarOffset(NSView.objCClass, "_backgroundColor")!
    private static let backgroundColorSetOffset = ObjCRuntime.ivarOffset(NSView.objCClass, "_perryBackgroundColorSet")!

    private final func mirrorGeometry() {
        if let offset = Self.frameOffset { objcObject.storeBytes(of: frame, toByteOffset: offset, as: CGRect.self) }
        if let offset = Self.boundsOffset { objcObject.storeBytes(of: bounds, toByteOffset: offset, as: CGRect.self) }
    }

    var frame = CGRect.zero { didSet { mirrorGeometry() } }
    var boundsOrigin = CGPoint.zero { didSet { mirrorGeometry() } }
    /// The frame's size over the bounds': a view whose bounds are half its
    /// frame's size draws its contents, and its subviews, twice as large.
    var boundsScale = CGSize(width: 1, height: 1) { didSet { mirrorGeometry() } }
    var draggedTypes: NSObject?
    var constraintsNeedUpdate = true
    var subviews: [NSView] = []
    /// Not retained.
    var superviewObject: UnsafeMutableRawPointer? {
        didSet {
            if let offset = Self.parentOffset {
                objcObject.storeBytes(of: superviewObject, toByteOffset: offset, as: UnsafeMutableRawPointer?.self)
            }
        }
    }
    /// Not retained.
    var windowObject: UnsafeMutableRawPointer? {
        didSet {
            if let offset = Self.windowOffset {
                objcObject.storeBytes(of: windowObject, toByteOffset: offset, as: UnsafeMutableRawPointer?.self)
            }
        }
    }
    var layer: NSObject?
    private var hostsLayer = false
    private var installingBackingLayer = false
    private var opacityOverride: Bool?
    private var compositingFilter: NSObject?
    private var contentFilters: NSObject?
    private var flipsCoordinates = false
    var wantsLayer = false
    private var allowsConcurrentDrawing = false
    /// Whether the view takes touch events: kept as set, as there are no
    /// trackpad touches to deliver.
    var acceptsTouchEvents = false
    var hidden = false
    var autoresizingMask: UInt = 0 {
        didSet {
            if let offset = Self.flagsOffset {
                let flags = objcObject.advanced(by: offset + 3).assumingMemoryBound(to: UInt8.self)
                flags.pointee = (flags.pointee & 0xc0) | UInt8(autoresizingMask & 63)
            }
        }
    }
    var autoresizesSubviews = true
    var needsDisplay = false
    /// Whether the view's own -drawRect: is running.
    private var drawingRect = false
    private var liveResizing = false
    private var drawsOwnDescendants = false
    /// While the view sets its cells' values to draw them (a table's rows),
    /// when what a cell is given is what is being drawn, not a change.
    var drawingCells = false
    var needsLayout = false {
        didSet { if needsLayout { Layout.changed(self) } }
    }
    /// When the view last changed in a way layout depends on, and when the
    /// part of the tree it heads was last solved (see Layout).
    var layoutStamp = 0
    var layoutSolvedStamp = 0
    var alphaValue: CGFloat = 1
    var tag = -1
    var trackingAreas: [NSTrackingArea] = []
    var postsFrameChangedNotifications = true
    var postsBoundsChangedNotifications = true
    var identifier: String?
    var toolTip: String?
    /// The view's shadow, stored separately from the current graphics state.
    var shadow: NSObject?
    var appearance: NSObject?
    private var layoutDirection: Int?
    private var propagatesLayoutDirection = false
    private lazy var nextKeyViewReference = WeakObject()
    private lazy var previousKeyViewReference = WeakObject()
    var nextKeyView: NSObject? { nextKeyViewReference.object.map { NSObject($0) } }
    var constraints: [NSLayoutConstraint] = []
    var translatesAutoresizingMask = true
    var gestureRecognizers: [NSObject] = []
    var hugging: [Float] = [250, 250]
    var compressionResistance: [Float] = [750, 750]

    public required init() { super.init() }

    /// -init is -initWithFrame: with an empty frame, sent so a subclass's
    /// -initWithFrame: runs, as Darwin's NSView does.
    @ObjCMethod("init")
    func initialize() -> NSObject { initializeView(frame: .zero) }

    @ObjCMethod("initWithFrame:")
    public required init(frame: CGRect) {
        super.init()
        self.frame = frame
        mirrorGeometry()
    }

    /// NSView's archive: its frame ("NSFrame", or "NSFrameSize" at the
    /// origin), "NSvFlags" (the autoresizing mask in the low six bits,
    /// hidden in the top bit), "NSSubviews" and "NSViewConstraints".
    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) {
        super.init()
        guard let coder else { return }
        let decoded = Coder(coder: coder)
        frame = NSView.frame(from: decoded)
        mirrorGeometry()
        decodeContents(decoded)
    }

    /// The keys initWithCoder: reads: the frame ("NSFrameSize" at the
    /// origin), "NSvFlags", the subviews, and the superview it is in.
    @ObjCMethod("encodeWithCoder:")
    func encode(with coder: NSObject?) {
        guard let coder else { return }
        let encoder = Encoder(coder: coder)
        if let superview {
            encoder.object(superview, "NSSuperview")
            encoder.object(superview, "NSNextResponder")
        }
        if !subviews.isEmpty { encoder.object(NSMutableArray.of(subviews), "NSSubviews") }
        var flags = Int(autoresizingMask & 0x3f)
        if autoresizesSubviews { flags |= 0x100 }
        if hidden { flags |= 1 << 31 }
        encoder.integer(flags, "NSvFlags")
        if frame.minX == 0 && frame.minY == 0 { encoder.size(frame.size, "NSFrameSize") } else { encoder.rect(frame, "NSFrame") }
        encoder.string(toolTip, "NSToolTip")
        encoder.string(identifier, "NSUserInterfaceItemIdentifier")
        if wantsLayer { encoder.bool(true, "NSViewWantsLayer") }
    }

    static func frame(from coder: Coder) -> CGRect {
        coder.has("NSFrame") ? coder.rect("NSFrame") : CGRect(origin: .zero, size: coder.size("NSFrameSize"))
    }

    /// What a view's archive holds besides its frame.
    /// A custom view's (`keepingAutoresizesSubviews`) keeps whether it
    /// resizes its subviews as -initWithFrame: set it: AppKit's NSCustomView
    /// gives the view it makes the placeholder's frame, mask and subviews,
    /// not that.
    func decodeContents(_ decoded: Coder, reversingSubviews: Bool = false, keepingAutoresizesSubviews: Bool = false) {
        let flags = UInt32(truncatingIfNeeded: decoded.integer("NSvFlags"))
        autoresizingMask = UInt(flags & 0x3f)
        if !keepingAutoresizesSubviews { autoresizesSubviews = flags & 0x100 != 0 || !decoded.has("NSvFlags") }
        hidden = flags & 0x8000_0000 != 0
        translatesAutoresizingMask = !decoded.bool("NSDoNotTranslateAutoresizingMask")
        if decoded.bool("NSViewIsLayerTreeHost") || decoded.bool("NSViewWantsLayer") { wantsLayer = true }
        identifier = decoded.string("NSUserInterfaceItemIdentifier") ?? decoded.string("NSViewIdentifier")
        toolTip = decoded.string("NSToolTip")
        if decoded.has("NSHuggingPriority") {
            let v = decoded.string("NSHuggingPriority").map(NSView.pair) ?? []
            if v.count == 2 { hugging = v }
        }
        if decoded.has("NSAntiCompressionPriority") {
            let v = decoded.string("NSAntiCompressionPriority").map(NSView.pair) ?? []
            if v.count == 2 { compressionResistance = v }
        }
        let subviews = decoded.array("NSSubviews")
        for subview in reversingSubviews ? subviews.reversed() : subviews {
            guard let view = subview.as(NSView.self) else { continue }
            addSubview(view)
        }
        for constraint in decoded.array("NSViewConstraints") {
            if let constraint = constraint.as(NSLayoutConstraint.self) { constraints.append(constraint) }
        }
        if !constraints.isEmpty { needsLayout = true }
        gestureRecognizers = decoded.array("NSGestureRecognizers")
    }

    /// "{250, 750}"
    private static func pair(_ text: String) -> [Float] {
        text.split(whereSeparator: { "{}, ".contains($0) }).compactMap { Float(String($0)) }
    }

    deinit {
        ObjCRuntime.release(animationOverrides)
        ObjCRuntime.release(storedBackgroundColor)
        for subview in subviews { subview.superviewObject = nil }
        InputContexts.contexts[objcObject] = nil
    }

    static func wrap(_ object: UnsafeMutableRawPointer) -> NSView { NSView.objCInstance(object, ownership: .retain) }

    var superview: NSView? { superviewObject.map(NSView.wrap) }
    var window: NSWindow? { windowObject.map(NSWindow.wrap) }
    var bounds: CGRect {
        CGRect(origin: boundsOrigin, size: CGSize(width: frame.width / boundsScale.width, height: frame.height / boundsScale.height))
    }
    /// The size in its layer's points of a unit of the view's frame: its
    /// superviews' bounds scales.
    var frameScale: CGSize { superview?.contentScale ?? CGSize(width: 1, height: 1) }
    /// The size in its layer's points of a unit of the view's bounds.
    var contentScale: CGSize {
        let outer = frameScale
        return CGSize(width: outer.width * boundsScale.width, height: outer.height * boundsScale.height)
    }
    /// -isFlipped, as the view's class answers.
    var flipped: Bool { Send.bool(objcObject, "isFlipped") }

    // MARK: Geometry

    @ObjCMethod("frame") func viewFrame() -> CGRect { frame }
    @ObjCMethod("bounds") func viewBounds() -> CGRect { bounds }
    @ObjCMethod("isFlipped") func isFlipped() -> Bool { flipsCoordinates }
    @ObjCMethod("setFlipped:")
    func setFlipped(_ value: Bool) {
        guard flipsCoordinates != value else { return }
        flipsCoordinates = value
        if hostsLayer { Send.void(layer?.objcObject, "_perrySetViewSublayerGeometryFlipped:", bool: flipped) }
        for view in subviews { view.updateLayerGeometry() }
        setNeedsDisplay(true)
    }
    @ObjCMethod("frameRotation") func frameRotation() -> CGFloat { 0 }

    /// Moves and resizes through -setFrameOrigin: and -setFrameSize:, which
    /// subclasses override.
    @ObjCMethod("setFrame:")
    func setFrame(_ frame: CGRect) {
        Send.void(objcObject, "setFrameOrigin:", point: frame.origin)
        Send.void(objcObject, "setFrameSize:", size: frame.size)
    }

    @ObjCMethod("setFrameOrigin:")
    func setFrameOrigin(_ origin: CGPoint) {
        guard origin != frame.origin else { return }
        frame.origin = origin
        Layout.changed(self)
        updateLayerGeometry()
        postFrameChanged()
    }

    @ObjCMethod("setFrameSize:")
    func setFrameSize(_ size: CGSize) {
        let old = frame.size
        guard size != old else { return }
        frame.size = size
        updateLayerGeometry()
        if draws { setNeedsDisplay(true) }
        if autoresizesSubviews, !subviews.isEmpty {
            typealias F = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, CGSize) -> Void
            unsafeBitCast(ObjCRuntime.msgSend, to: F.self)(objcObject, ObjCRuntime.selector("resizeSubviewsWithOldSize:"), old)
        }
        // Subviews' layers sit from the top: a height change moves them.
        for subview in subviews { subview.updateLayerGeometry() }
        needsLayout = true
        postFrameChanged()
    }

    @ObjCMethod("setBounds:")
    func setBounds(_ bounds: CGRect) {
        Send.void(objcObject, "setBoundsOrigin:", point: bounds.origin)
        Send.void(objcObject, "setBoundsSize:", size: bounds.size)
    }
    @ObjCMethod("setBoundsOrigin:")
    func setBoundsOrigin(_ origin: CGPoint) {
        guard origin != boundsOrigin else { return }
        boundsOrigin = origin
        for subview in subviews { subview.updateLayerGeometry() }
        if draws && redrawsWhenScrolled { setNeedsDisplay(true) }
        if postsBoundsChangedNotifications { post(Constants.NSViewBoundsDidChangeNotification, object: self) }
    }
    @ObjCMethod("translateOriginToPoint:")
    func translateOrigin(to point: CGPoint) {
        setBoundsOrigin(CGPoint(x: boundsOrigin.x - point.x, y: boundsOrigin.y - point.y))
    }

    /// Scales the contents, keeping the frame: the bounds' size over the
    /// frame's is the scale. A size of nothing, or a frame of nothing, has
    /// no scale, and changes none.
    @ObjCMethod("setBoundsSize:")
    func setBoundsSize(_ size: CGSize) {
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0, frame.width > 0, frame.height > 0 else { return }
        setBoundsScale(CGSize(width: frame.width / size.width, height: frame.height / size.height))
    }

    @ObjCMethod("scaleUnitSquareToSize:")
    func scaleUnitSquare(to size: CGSize) {
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0 else { return }
        setBoundsScale(CGSize(width: boundsScale.width * size.width, height: boundsScale.height * size.height))
    }

    private func setBoundsScale(_ scale: CGSize) {
        guard scale != boundsScale else { return }
        boundsScale = scale
        boundsScaleChanged()
        setNeedsDisplay(true)
        for subview in subviews { subview.outerScaleChanged() }
        if postsBoundsChangedNotifications { post(Constants.NSViewBoundsDidChangeNotification, object: self) }
    }

    /// The bounds' scale changed, and with it their size: for subclasses
    /// that lay out within their bounds.
    func boundsScaleChanged() {}

    /// A superview's scale changed: the layer moves and resizes, and the
    /// view and its subviews draw again at the new size.
    func outerScaleChanged() {
        updateLayerGeometry()
        if draws { setNeedsDisplay(true) }
        for subview in subviews { subview.outerScaleChanged() }
    }

    private func postFrameChanged() {
        if postsFrameChangedNotifications { post(Constants.NSViewFrameDidChangeNotification, object: self) }
        // A clip view keeps showing its document as the document changes.
        if let clip = superview?.as(NSClipView.self), clip.documentView === self { clip.documentFrameChanged() }
    }

    @ObjCMethod("resizeSubviewsWithOldSize:")
    func resizeSubviews(withOldSize old: CGSize) {
        for subview in subviews {
            typealias F = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, CGSize) -> Void
            unsafeBitCast(ObjCRuntime.msgSend, to: F.self)(subview.objcObject, ObjCRuntime.selector("resizeWithOldSuperviewSize:"), old)
        }
    }

    /// NSAutoresizingMaskOptions: min-x margin 1, width 2, max-x margin 4,
    /// min-y margin 8, height 16, max-y margin 32. The superview's change
    /// is shared among the flexible parts.
    @ObjCMethod("resizeWithOldSuperviewSize:")
    func resize(withOldSuperviewSize old: CGSize) {
        guard let superview, autoresizingMask != 0 else { return }
        let new = superview.frame.size
        var frame = self.frame
        Self.resizeAxis(false, mask: autoresizingMask, old: old, new: new, frame: &frame)
        Self.resizeAxis(true, mask: autoresizingMask, old: old, new: new, frame: &frame)
        if frame != self.frame { Send.void(objcObject, "setFrame:", rect: frame) }
    }

    private static func resizeAxis(_ vertical: Bool, mask: UInt, old: CGSize, new: CGSize, frame: inout CGRect) {
        let parts = (vertical ? mask >> 3 : mask) & 7
        guard parts != 0 else { return }
        let change = vertical ? new.height - old.height : new.width - old.width
        let share = change / CGFloat(parts.nonzeroBitCount)
        if vertical {
            if parts & 1 != 0 { frame.origin.y += share }
            if parts & 2 != 0 { frame.size.height = max(0, frame.height + share) }
        } else {
            if parts & 1 != 0 { frame.origin.x += share }
            if parts & 2 != 0 { frame.size.width = max(0, frame.width + share) }
        }
    }

    @ObjCMethod("_autoSizeView:::::")
    final func autoSizeView(_ axis: UInt, _ mask: UInt, _ old: UnsafeMutablePointer<CGRect>?,
                            _ new: UnsafeMutablePointer<CGRect>?, _ result: UnsafeMutablePointer<CGRect>?) {
        guard let old, let new, let result else { return }
        Self.resizeAxis(axis != 0, mask: mask, old: old.pointee.size, new: new.pointee.size, frame: &result.pointee)
    }

    @ObjCMethod("_noVerticalAutosizing") final func noVerticalAutosizing() -> Bool { !autoresizesSubviews }

    @ObjCMethod("autoresizingMask") func viewAutoresizingMask() -> UInt { autoresizingMask }
    @ObjCMethod("setAutoresizingMask:") func setAutoresizingMask(_ mask: UInt) { autoresizingMask = mask }
    @ObjCMethod("autoresizesSubviews") func viewAutoresizesSubviews() -> Bool { autoresizesSubviews }
    @ObjCMethod("setAutoresizesSubviews:") func setAutoresizesSubviews(_ value: Bool) { autoresizesSubviews = value }
    @ObjCMethod("translatesAutoresizingMaskIntoConstraints") func translatesAutoresizingMaskIntoConstraints() -> Bool { translatesAutoresizingMask }
    @ObjCMethod("setTranslatesAutoresizingMaskIntoConstraints:")
    func setTranslatesAutoresizingMaskIntoConstraints(_ value: Bool) {
        translatesAutoresizingMask = value
        superview?.needsLayout = true
    }
    @ObjCMethod("postsFrameChangedNotifications") func viewPostsFrameChanged() -> Bool { postsFrameChangedNotifications }
    @ObjCMethod("setPostsFrameChangedNotifications:") func setPostsFrameChangedNotifications(_ value: Bool) { postsFrameChangedNotifications = value }
    @ObjCMethod("setPostsBoundsChangedNotifications:") func setPostsBoundsChangedNotifications(_ value: Bool) { postsBoundsChangedNotifications = value }

    // Keep the prepared region in local coordinates even after scrolling.
    private var preparedRegion: CGRect?
    @ObjCMethod("preparedContentRect")
    func preparedContentRect() -> CGRect { preparedRegion ?? visibleRect() }

    @ObjCMethod("setPreparedContentRect:")
    func setPreparedContentRect(_ rect: CGRect) { preparedRegion = rect }

    @ObjCMethod("prepareContentInRect:")
    func prepareContent(in rect: CGRect) { preparedRegion = rect }

    /// The part of the bounds its superviews (clip views) show.
    @ObjCMethod("visibleRect")
    func visibleRect() -> CGRect {
        guard let superview else { return bounds }
        let shown = superview.visibleRect()
        let mine = convert(shown, from: superview)
        let x0 = max(bounds.minX, mine.minX), y0 = max(bounds.minY, mine.minY)
        let x1 = min(bounds.maxX, mine.maxX), y1 = min(bounds.maxY, mine.maxY)
        return x1 > x0 && y1 > y0 ? CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0) : .zero
    }
    // The animator applies changes immediately, but clients can still
    // customize per-key animations by editing a copy of the dictionary.
    private final var animationOverrides: UnsafeMutableRawPointer? {
        objcObject.load(fromByteOffset: Self.animationsOffset, as: UnsafeMutableRawPointer?.self)
    }

    @ObjCMethod("animations")
    final func animations() -> NSObject { animationOverrides.map(NSObject.init) ?? NSMutableDictionary.empty() }

    @ObjCMethod("setAnimations:")
    final func setAnimations(_ animations: NSObject?) {
        let old = animationOverrides
        let copy = animations.flatMap { Send.object($0.objcObject, "copy") }
        objcObject.storeBytes(of: copy, toByteOffset: Self.animationsOffset, as: UnsafeMutableRawPointer?.self)
        ObjCRuntime.release(old)
    }

    @ObjCMethod("animationForKey:")
    final func animation(forKey key: String) -> NSObject? {
        animationOverrides.map(NSObject.init)?.as(NSDictionary.self)?.object(forKey: key)
    }

    @ObjCMethod("animator") func animator() -> NSView { self }
    @ObjCMethod("isHidden") func isHidden() -> Bool { hidden }
    @ObjCMethod("isHiddenOrHasHiddenAncestor") func isHiddenOrHasHiddenAncestor() -> Bool { hidden || (superview?.isHiddenOrHasHiddenAncestor() ?? false) }

    @ObjCMethod("setHidden:")
    func setHidden(_ hidden: Bool) {
        let changed = self.hidden != hidden
        self.hidden = hidden
        layer.map { CALayer(objcObject: $0.objcObject, ownership: .retain).setHidden(hidden) }
        // A parent can draw the background and decorations for a child
        // itself. Changing only the child's layer leaves those pixels stale.
        if changed { superview?.setNeedsDisplay(in: frame) }
    }

    @ObjCMethod("alphaValue") func viewAlphaValue() -> CGFloat { alphaValue }
    @ObjCMethod("setAlphaValue:") func setAlphaValue(_ alpha: CGFloat) { alphaValue = alpha }

    @ObjCMethod("prepareForReuse")
    final func prepareViewForReuse() {
        let attributes = "_collectionViewLayoutAttributes"
        if Send.responds(objcObject, attributes), Send.object(objcObject, attributes) != nil { return }
        Send.void(objcObject, "setHidden:", bool: false)
        typealias SetAlpha = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, CGFloat) -> Void
        unsafeBitCast(ObjCRuntime.msgSend, to: SetAlpha.self)(objcObject, ObjCRuntime.selector("setAlphaValue:"), 1)
        Send.void(objcObject, "setNeedsLayout:", bool: true)
        Send.void(objcObject, "setNeedsDisplay:", bool: true)
    }

    @ObjCMethod("isOpaque") func isOpaque() -> Bool { opacityOverride ?? false }
    @ObjCMethod("setOpaque:")
    func setOpaque(_ value: Bool) {
        opacityOverride = value
        Send.void(layer?.objcObject, "setOpaque:", bool: value)
    }
    @ObjCMethod("tag") func viewTag() -> Int { tag }
    @ObjCMethod("setTag:") func setTag(_ tag: Int) { self.tag = tag }
    @ObjCMethod("identifier") func viewIdentifier() -> String? { identifier }
    @ObjCMethod("setIdentifier:") func setIdentifier(_ identifier: String?) { self.identifier = identifier }
    @ObjCMethod("toolTip") func viewToolTip() -> String? { toolTip }
    @ObjCMethod("setToolTip:") func setToolTip(_ toolTip: String?) { self.toolTip = toolTip }
    @ObjCMethod("removeAllToolTips") func removeAllToolTips() { toolTip = nil }
    // Per-rectangle tooltips have no tag when there is no tooltip service.
    @ObjCMethod("addToolTipRect:owner:userData:")
    func addToolTipRect(_ rect: CGRect, owner: NSObject?, userData: UnsafeMutableRawPointer?) -> Int { 0 }
    @ObjCMethod("removeToolTip:") func removeToolTip(_ tag: Int) {}
    @ObjCMethod("shadow") func viewShadow() -> NSObject? { shadow }
    @ObjCMethod("setShadow:") func setShadow(_ shadow: NSObject?) { self.shadow = shadow }
    @ObjCMethod("appearance") func viewAppearance() -> NSObject? { appearance }
    /// In a window, the view and those below it that take its appearance
    /// hear that it changed, and draw again.
    @ObjCMethod("setAppearance:")
    func setAppearance(_ appearance: NSObject?) {
        guard appearance !== self.appearance else { return }
        self.appearance = appearance
        updateLayerBackgroundColor()
        guard window != nil else { return }
        Send.void(objcObject, "viewDidChangeEffectiveAppearance")
        setNeedsDisplay(true)
        for subview in subviews { subview.systemAppearanceChanged(inherited: true) }
    }
    @ObjCMethod("effectiveAppearance")
    func effectiveAppearance() -> NSObject? {
        appearance ?? superview?.effectiveAppearance() ?? window?.effectiveAppearance() ?? App.shared?.effectiveAppearance() ?? NSAppearance.system
    }
    /// Overridden to update what a view keeps for its appearance, such as
    /// its layer's colors.
    @ObjCMethod("viewDidChangeEffectiveAppearance") func viewDidChangeEffectiveAppearance() {}

    /// The appearance above this view changed, the desktop's, its window's
    /// or a superview's: this view and those below it draw again, and those
    /// that take that appearance (`inherited`, and none of their own) hear
    /// that it changed.
    func systemAppearanceChanged(inherited: Bool) {
        let takesSystem = inherited && appearance == nil
        if takesSystem {
            updateLayerBackgroundColor()
            Send.void(objcObject, "viewDidChangeEffectiveAppearance")
        }
        setNeedsDisplay(true)
        for subview in subviews { subview.systemAppearanceChanged(inherited: takesSystem) }
    }
    /// The default loop follows the view tree, which NSWindow traverses
    /// at each Tab. Discard explicit links when a tile requests this loop.
    @ObjCMethod("_setDefaultKeyViewLoop")
    final func setDefaultKeyViewLoop() {
        for view in allViews {
            view.primitiveSetNextKeyView(nil)
            view.primitiveSetPreviousKeyView(nil)
        }
        window?.recalculateKeyViewLoop()
    }

    @ObjCMethod("_isAncestorOfViewIdenticalTo:")
    final func isAncestor(of view: NSView?) -> Bool { view?.isDescendant(of: self) == true }

    @ObjCMethod("_findLastViewInKeyViewLoopStartingAtView:")
    final func lastKeyView(startingAt start: NSView?) -> NSView? {
        guard var current = start, current.isDescendant(of: self) else { return nil }
        var seen: Set<UnsafeMutableRawPointer> = [current.objcObject]
        while let next = current.nextKeyView?.as(NSView.self), next.isDescendant(of: self),
              seen.insert(next.objcObject).inserted { current = next }
        return current
    }

    @ObjCMethod("nextKeyView") func viewNextKeyView() -> NSObject? { nextKeyView }
    @ObjCMethod("setNextKeyView:") func setNextKeyView(_ view: NSObject?) {
        if let old = nextKeyView?.as(NSView.self), old.previousKeyViewReference.object == objcObject {
            old.primitiveSetPreviousKeyView(nil)
        }
        primitiveSetNextKeyView(view)
        view?.as(NSView.self)?.primitiveSetPreviousKeyView(self)
    }
    @ObjCMethod("_primitiveSetNextKeyView:")
    final func primitiveSetNextKeyView(_ view: NSObject?) { nextKeyViewReference.object = view?.objcObject }
    @ObjCMethod("_primitiveSetPreviousKeyView:")
    final func primitiveSetPreviousKeyView(_ view: NSObject?) { previousKeyViewReference.object = view?.objcObject }
    @ObjCMethod("inLiveResize") func inLiveResize() -> Bool { liveResizing }
    @ObjCMethod("viewWillStartLiveResize") func viewWillStartLiveResize() {}
    @ObjCMethod("viewDidEndLiveResize") func viewDidEndLiveResize() {}

    /// Private: a program that resizes views itself says so to a view and
    /// all below it, each hearing it before its subviews do.
    @ObjCMethod("_startLiveResizeAsTopLevel")
    func startLiveResizeAsTopLevel() {
        Send.void(objcObject, "viewWillStartLiveResize")
        liveResizing = true
        for subview in subviews { subview.startLiveResizeAsTopLevel() }
    }

    @ObjCMethod("_endLiveResizeAsTopLevel")
    func endLiveResizeAsTopLevel() {
        liveResizing = false
        Send.void(objcObject, "viewDidEndLiveResize")
        for subview in subviews { subview.endLiveResizeAsTopLevel() }
    }
    @ObjCMethod("_startLiveResize") func startLiveResize() { startLiveResizeAsTopLevel() }
    @ObjCMethod("_endLiveResize") func endLiveResize() { endLiveResizeAsTopLevel() }

    @ObjCMethod("mouseDownCanMoveWindow") func mouseDownCanMoveWindow() -> Bool { false }
    @ObjCMethod("acceptsFirstMouse:") func acceptsFirstMouse(_ event: NSObject?) -> Bool { false }
    @ObjCMethod("needsPanelToBecomeKey") func needsPanelToBecomeKey() -> Bool { false }
    @ObjCMethod("allowedTouchTypes") func allowedTouchTypes() -> UInt { 1 }
    @ObjCMethod("setAllowedTouchTypes:") func setAllowedTouchTypes(_ types: UInt) {}
    @ObjCMethod("setWantsRestingTouches:") func setWantsRestingTouches(_ wants: Bool) {}
    @ObjCMethod("setFocusRingType:") func setFocusRingType(_ type: UInt) {}
    @ObjCMethod("userInterfaceLayoutDirection")
    func userInterfaceLayoutDirection() -> Int {
        if let layoutDirection { return layoutDirection }
        var ancestor = superview
        while let view = ancestor {
            if view.propagatesLayoutDirection { return view.userInterfaceLayoutDirection() }
            ancestor = view.superview
        }
        return 0
    }
    @ObjCMethod("setUserInterfaceLayoutDirection:")
    func setUserInterfaceLayoutDirection(_ value: Int) {
        layoutDirection = value
        setNeedsLayout(true)
    }
    @ObjCMethod("_userInterfaceLayoutDirectionPropagatesToDescendants")
    func layoutDirectionPropagatesToDescendants() -> Bool { propagatesLayoutDirection }
    @ObjCMethod("_setUserInterfaceLayoutDirectionPropagatesToDescendants:")
    func setLayoutDirectionPropagatesToDescendants(_ value: Bool) {
        propagatesLayoutDirection = value
        setNeedsLayout(true)
    }
    @ObjCMethod("_setVibrantBlendingStyleForSubtree:") func setVibrantBlendingStyleForSubtree(_ style: UInt) {}

    @ObjCMethod("_semanticContext")
    final func semanticContext() -> Int {
        objcObject.load(fromByteOffset: Self.semanticContextOffset, as: Int.self)
    }

    @ObjCMethod("_setSemanticContext:")
    final func setSemanticContext(_ value: Int) {
        guard value != semanticContext() else { return }
        objcObject.storeBytes(of: value, toByteOffset: Self.semanticContextOffset, as: Int.self)
        setNeedsDisplay(true)
    }

    @ObjCMethod("_effectiveSemanticContext")
    final func effectiveSemanticContext() -> Int {
        let context = Send.integer(objcObject, "_semanticContext")
        if context != 0 { return context }
        if let parent = superviewObject { return Send.integer(parent, "_effectiveSemanticContext") }
        if let window = windowObject, Send.responds(window, "_semanticContext") {
            return Send.integer(window, "_semanticContext")
        }
        return 1
    }

    @ObjCMethod("enclosingScrollView")
    func enclosingScrollView() -> NSView? {
        var view = superview
        while let current = view {
            if current.is(NSScrollView.self) { return current }
            view = current.superview
        }
        return nil
    }
    @ObjCMethod("gestureRecognizers") func viewGestureRecognizers() -> NSObject { NSMutableArray.of(gestureRecognizers) }
    @ObjCMethod("setGestureRecognizers:") func setGestureRecognizers(_ value: NSObject?) { gestureRecognizers = value?.as(NSArray.self)?.elements ?? [] }
    @ObjCMethod("addGestureRecognizer:") func addGestureRecognizer(_ recognizer: NSObject?) { recognizer.map { gestureRecognizers.append($0) } }
    @ObjCMethod("removeGestureRecognizer:") func removeGestureRecognizer(_ recognizer: NSObject?) { gestureRecognizers.removeAll { $0 === recognizer } }
    @ObjCMethod("wantsDefaultClipping") func wantsDefaultClipping() -> Bool { true }
    @ObjCMethod("clipsToBounds") func clipsToBounds() -> Bool {
        layer.map { Send.bool($0.objcObject, "masksToBounds") } ?? Clipping.byDefault
    }
    @ObjCMethod("setClipsToBounds:") func setClipsToBounds(_ value: Bool) { layer.map { CALayer(objcObject: $0.objcObject, ownership: .retain).setMasksToBounds(value) } }
    @ObjCMethod("isRotatedFromBase") func isRotatedFromBase() -> Bool { false }
    @ObjCMethod("isRotatedOrScaledFromBase") func isRotatedOrScaledFromBase() -> Bool { false }
    // This is permission to draw off the main thread. Perry still draws
    // synchronously, even for views that permit concurrent drawing.
    @ObjCMethod("canDrawConcurrently") func canDrawConcurrently() -> Bool { allowsConcurrentDrawing }
    @ObjCMethod("setCanDrawConcurrently:") func setCanDrawConcurrently(_ flag: Bool) {
        allowsConcurrentDrawing = flag
    }

    @ObjCMethod("canDraw") func canDraw() -> Bool { windowObject != nil }
    @ObjCMethod("canBecomeKeyView") func canBecomeKeyView() -> Bool { Send.bool(objcObject, "acceptsFirstResponder") && !isHiddenOrHasHiddenAncestor() }
    @ObjCMethod("previousKeyView") func previousKeyView() -> NSObject? { previousKeyViewReference.object.map { NSObject($0) } }
    @ObjCMethod("nextValidKeyView") func nextValidKeyView() -> NSObject? { validKeyView(following: "nextKeyView") }
    @ObjCMethod("previousValidKeyView") final func previousValidKeyView() -> NSObject? { validKeyView(following: "previousKeyView") }

    // A key loop can lead back to its starting view, or cycle through
    // ineligible views without ever coming back to the start.
    private final func validKeyView(following selector: String) -> NSObject? {
        var seen: Set<UnsafeMutableRawPointer> = []
        var current = objcObject
        while let view = Send.object(current, selector), seen.insert(view).inserted {
            if Send.bool(view, "canBecomeKeyView") { return NSObject(view) }
            current = view
        }
        return nil
    }

    @ObjCMethod("setKeyboardFocusRingNeedsDisplayInRect:") func setKeyboardFocusRingNeedsDisplay(in rect: CGRect) {}
    @ObjCClassMethod("defaultFocusRingType") static func defaultFocusRingType() -> UInt { 0 }
    @ObjCMethod("focusRingType") func focusRingType() -> UInt { 0 }
    private final var enclosingClipView: NSClipView? {
        var ancestor = superview
        while let view = ancestor {
            if let clip = view.as(NSClipView.self) { return clip }
            ancestor = view.superview
        }
        return nil
    }

    @ObjCMethod("scrollPoint:")
    func scroll(_ point: CGPoint) {
        guard let clip = enclosingClipView else { return }
        let origin = convert(point, to: clip)
        let target = clip.constrainedBounds(CGRect(origin: origin, size: clip.bounds.size))
        Send.void(clip.objcObject, "scrollToPoint:", point: target.origin)
    }
    @ObjCMethod("scrollRectToVisible:")
    func scrollRectToVisible(_ rect: CGRect) -> Bool {
        guard let clip = enclosingClipView else { return false }
        return scroll(rect, toVisibleIn: clip)
    }
    /// Private: the receiver, a clip view or a scroll view for its clip
    /// view, scrolls to show a rectangle of a view within it, given by
    /// address. Xcode 2 sends it for a view some way below the clip view.
    @ObjCMethod("_scrollRectToVisible:fromView:")
    func scrollRectToVisible(_ rect: UnsafePointer<CGRect>?, from view: NSView?) -> Bool {
        guard let rect = rect?.pointee, let view, let clip = self.as(NSClipView.self) ?? self.as(NSScrollView.self)?.contentView() else { return false }
        return view.scroll(rect, toVisibleIn: clip)
    }
    private func scroll(_ rect: CGRect, toVisibleIn clip: NSClipView) -> Bool {
        let target = convert(rect, to: clip)
        var origin = clip.bounds.origin
        if target.minX < clip.bounds.minX { origin.x = target.minX } else if target.maxX > clip.bounds.maxX { origin.x = target.maxX - clip.bounds.width }
        if target.minY < clip.bounds.minY { origin.y = target.minY } else if target.maxY > clip.bounds.maxY { origin.y = target.maxY - clip.bounds.height }
        let previous = clip.bounds.origin
        guard origin != previous else { return false }
        let constrained = clip.constrainedBounds(CGRect(origin: origin, size: clip.bounds.size))
        guard constrained.origin != previous else { return false }
        Send.void(clip.objcObject, "scrollToPoint:", point: constrained.origin)
        return clip.bounds.origin != previous
    }
    /// Copies what is drawn in a rectangle by an offset, so a view that
    /// scrolls itself (iTunes 12's) needn't draw it again, and moves the
    /// parts waiting to be drawn with it. Perry draws the whole view again.
    @ObjCMethod("scrollRect:by:") func scrollRect(_ rect: CGRect, by offset: CGSize) { setNeedsDisplay(true) }
    @ObjCMethod("translateRectsNeedingDisplayInRect:by:")
    func translateRectsNeedingDisplay(in rect: CGRect, by offset: CGSize) { setNeedsDisplay(true) }
    @ObjCMethod("autoscroll:") func autoscroll(_ event: NSObject?) -> Bool { false }
    @ObjCMethod("enclosingMenuItem") func enclosingMenuItem() -> NSObject? { nil }
    @ObjCMethod("ancestorSharedWithView:")
    func ancestorShared(with view: NSView?) -> NSView? {
        var current: NSView? = self
        while let candidate = current {
            if let view, view.isDescendant(of: candidate) { return candidate }
            current = candidate.superview
        }
        return nil
    }

    // MARK: The view hierarchy

    @ObjCMethod("superview") func viewSuperview() -> NSView? { superview }
    @ObjCMethod("window") func viewWindow() -> NSWindow? { window }
    @ObjCMethod("subviews") func viewSubviews() -> NSObject { NSMutableArray.of(subviews) }

    @ObjCMethod("setSubviews:")
    func setSubviews(_ views: NSObject?) {
        for subview in subviews { Send.void(subview.objcObject, "removeFromSuperview") }
        for object in views?.as(NSArray.self)?.elements ?? [] { Send.void(objcObject, "addSubview:", object.objcObject) }
    }

    @ObjCMethod("sortSubviewsUsingFunction:context:")
    func sortSubviews(_ comparator: UnsafeRawPointer?, context: UnsafeMutableRawPointer?) {
        guard let comparator else { return }
        typealias Compare = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer, UnsafeMutableRawPointer?) -> Int
        let compare = unsafeBitCast(comparator, to: Compare.self)
        reorderSubviews { compare($0.objcObject, $1.objcObject, context) < 0 }
    }

    @ObjCMethod("sortSubviewsUsingBlock:")
    final func sortSubviews(using comparator: ObjCBlock?) {
        guard let comparator else { return }
        typealias Compare = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer, UnsafeMutableRawPointer) -> Int
        let compare = comparator.function(as: Compare.self)
        reorderSubviews { compare(comparator.object, $0.objcObject, $1.objcObject) < 0 }
    }

    private final func reorderSubviews(by areInIncreasingOrder: (NSView, NSView) -> Bool) {
        subviews.sort(by: areInIncreasingOrder)
        let layers = NSMutableArray.of(subviews.compactMap(\.layer))
        Send.void(layer?.objcObject, "setSublayers:", layers.objcObject)
        setNeedsDisplay(true)
    }

    /// The subviews in the opposite order: Interface Builder turns a nib's
    /// back to front order to its own (or reads AppKit's instance variable
    /// when a view doesn't have this).
    @ObjCMethod("_reverseSubviewsForIB")
    func reverseSubviewsForIB() { setSubviews(NSMutableArray.of(Array(subviews.reversed()))) }

    @ObjCMethod("addSubview:")
    func addSubview(_ view: NSView?) {
        if let view { insert(view, at: subviews.count) }
    }

    /// NSWindowOrderingMode: above 1, below -1.
    @ObjCMethod("addSubview:positioned:relativeTo:")
    func addSubview(_ view: NSView?, positioned place: Int, relativeTo other: NSView?) {
        guard let view else { return }
        guard let other, let index = subviews.firstIndex(where: { $0 === other }) else {
            insert(view, at: place == -1 ? 0 : subviews.count)
            return
        }
        insert(view, at: place == -1 ? index : index + 1)
    }

    /// `newView` in `oldView`'s place among the subviews, and `oldView` out.
    /// Without an old view in the subviews the new one goes on top; without
    /// a new view the old one just leaves.
    @ObjCMethod("replaceSubview:with:")
    func replaceSubview(_ oldView: NSView?, with newView: NSView?) {
        guard oldView !== newView else { return }
        guard let oldView, let index = subviews.firstIndex(where: { $0 === oldView }) else {
            newView.map { insert($0, at: subviews.count) }
            return
        }
        withExtendedLifetime(oldView) {
            Send.void(oldView.objcObject, "removeFromSuperview")
            newView.map { insert($0, at: index) }
        }
    }

    private func insert(_ view: NSView, at index: Int) {
        if view.superviewObject == objcObject, let current = subviews.firstIndex(where: { $0 === view }) {
            subviews.remove(at: current)
        } else {
            view.detachFromSuperview()
            Send.void(view.objcObject, "viewWillMoveToSuperview:", objcObject)
        }
        let moving = view.windowObject != windowObject
        if moving { view.willMoveToWindowTree(windowObject) }
        subviews.insert(view, at: min(index, subviews.count))
        view.superviewObject = objcObject
        view.linkResponder(to: objcObject)
        view.attachedToSuperview()
        view.setWindowTree(windowObject)
        if windowObject != nil || layer != nil {
            ensureLayer()
            // A view built apart from a window gets its layers now, its
            // subviews' with it.
            view.ensureLayer()
            view.attachLayer(to: self)
        }
        Send.void(view.objcObject, "viewDidMoveToSuperview")
        Send.void(objcObject, "didAddSubview:", view.objcObject)
        if moving { view.didMoveToWindowTree() }
        needsLayout = true
        Windows.layersChanged()
    }

    /// The view's superview holds it now, whatever else the view's class
    /// does about -viewDidMoveToSuperview.
    func attachedToSuperview() {}

    /// As -removeFromSuperview: the window is drawn whole anyway.
    @ObjCMethod("removeFromSuperviewWithoutNeedingDisplay")
    func removeFromSuperviewWithoutNeedingDisplay() { Send.void(objcObject, "removeFromSuperview") }

    @ObjCMethod("removeFromSuperview")
    func removeFromSuperview() {
        guard superviewObject != nil else { return }
        Send.void(objcObject, "viewWillMoveToSuperview:", nil)
        let hadWindow = windowObject != nil
        if hadWindow { willMoveToWindowTree(nil) }
        detachFromSuperview()
        setWindowTree(nil)
        Send.void(objcObject, "viewDidMoveToSuperview")
        if hadWindow { didMoveToWindowTree() }
        Windows.layersChanged()
    }

    /// Out of its superview's subviews and its layer out of the superview's.
    private func detachFromSuperview() {
        guard let superview else { return }
        withExtendedLifetime(self) {
            Send.void(superview.objcObject, "willRemoveSubview:", objcObject)
            superview.subviews.removeAll { $0 === self }
            // Removing a child changes the old parent’s layout even when its frame is unchanged.
            superview.needsLayout = true
            superviewObject = nil
            if let controller = owningController, controller.nextResponderObject == superview.objcObject {
                controller.nextResponderObject = nil
            } else if nextResponderObject == superview.objcObject {
                nextResponderObject = nil
            }
            layer.map { CALayer(objcObject: $0.objcObject, ownership: .retain).removeFromSuperlayer() }
        }
    }

    /// The view controller whose view this is, when it is this view's next
    /// responder, as -[NSViewController setView:] makes it.
    var owningController: NSViewController? {
        guard let next = nextResponderObject, let controller = NSObject(next).as(NSViewController.self),
              controller.viewObject === self else { return nil }
        return controller
    }

    /// The responder after this view, now in `superview`: the superview, or
    /// after the view's own controller, which AppKit keeps between them.
    func linkResponder(to superview: UnsafeMutableRawPointer) {
        if let controller = owningController {
            controller.nextResponderObject = superview
        } else {
            nextResponderObject = superview
        }
    }

    /// The window of this view and its subviews.
    func setWindowTree(_ window: UnsafeMutableRawPointer?) {
        windowObject = window
        for subview in subviews { subview.setWindowTree(window) }
    }

    /// -viewWillMoveToWindow: down the tree, as AppKit sends it to a view
    /// and all its subviews (Xcode's editor text view, inside a scroll
    /// view, sets up its layout manager's delegate there).
    func willMoveToWindowTree(_ window: UnsafeMutableRawPointer?) {
        Send.void(objcObject, "viewWillMoveToWindow:", window)
        for subview in subviews { subview.willMoveToWindowTree(window) }
    }

    /// -viewDidMoveToWindow down the tree, after the layers are in place.
    func didMoveToWindowTree() {
        updateLayerScale()
        Send.void(objcObject, "viewDidMoveToWindow")
        for subview in subviews { subview.didMoveToWindowTree() }
    }

    /// The scale of the layer's contents: the display's where the view
    /// draws them, and otherwise the one the app is told.
    func updateLayerScale() {
        guard let window, let layer else { return }
        CALayer(objcObject: layer.objcObject, ownership: .retain)
            .setContentsScale(draws && !hostsLayer ? window.displayScale : window.backingScale)
    }

    @ObjCMethod("viewWillMoveToWindow:") func viewWillMove(toWindow window: NSObject?) {}
    @ObjCMethod("viewDidMoveToWindow") func viewDidMoveToWindow() {}

    private var inFullScreenMode: Bool {
        get { window?.fullScreenView === self }
    }
    @ObjCMethod("enterFullScreenMode:withOptions:")
    func enterFullScreenMode(_ screen: NSObject?, options: NSObject?) -> Bool {
        guard let window, let sdlWindow = window.sdlWindow else { return false }
        window.fullScreenView = self
        return (try? sdlWindow.setFullscreen(true)) != nil
    }
    @ObjCMethod("exitFullScreenModeWithOptions:")
    func exitFullScreenMode(options: NSObject?) {
        guard let window, window.fullScreenView === self else { return }
        window.fullScreenView = nil
        if let sdlWindow = window.sdlWindow { try? sdlWindow.setFullscreen(false) }
    }
    @ObjCMethod("isInFullScreenMode") func isInFullScreenMode() -> Bool { inFullScreenMode }
    @ObjCMethod("viewWillMoveToSuperview:") func viewWillMove(toSuperview view: NSObject?) {}
    @ObjCMethod("viewDidMoveToSuperview") func viewDidMoveToSuperview() {}
    @ObjCMethod("viewDidChangeBackingProperties") func viewDidChangeBackingProperties() {}
    @ObjCMethod("viewDidHide") func viewDidHide() {}
    @ObjCMethod("viewDidUnhide") func viewDidUnhide() {}
    @ObjCMethod("didAddSubview:") func didAddSubview(_ view: NSObject?) {}
    @ObjCMethod("willRemoveSubview:") func willRemoveSubview(_ view: NSObject?) {}

    @ObjCMethod("isDescendantOf:")
    func isDescendant(of view: NSView?) -> Bool {
        guard let view else { return false }
        var current: NSView? = self
        while let candidate = current {
            if candidate === view { return true }
            current = candidate.superview
        }
        return false
    }

    @ObjCMethod("viewWithTag:")
    func view(withTag tag: Int) -> NSView? {
        // Each view is asked: an app can have -tag or -viewWithTag: of its
        // own, as iTunes does, which gives every NSView a tag.
        typealias Tag = @convention(c) (Send.Object, Send.Selector) -> Int
        typealias Find = @convention(c) (Send.Object, Send.Selector, Int) -> Send.Object?
        if unsafeBitCast(ObjCRuntime.msgSend, to: Tag.self)(objcObject, ObjCRuntime.selector("tag")) == tag { return self }
        for subview in subviews {
            let found = unsafeBitCast(ObjCRuntime.msgSend, to: Find.self)(subview.objcObject, ObjCRuntime.selector("viewWithTag:"), tag)
            if let found { return NSObject(found).as(NSView.self) }
        }
        return nil
    }

    // MARK: Layers

    @ObjCMethod("acceptsTouchEvents") func viewAcceptsTouchEvents() -> Bool { acceptsTouchEvents }
    @ObjCMethod("setAcceptsTouchEvents:") func setAcceptsTouchEvents(_ accepts: Bool) { acceptsTouchEvents = accepts }

    /// The caller schedules the link on its run loop. QuartzCore currently
    /// uses one refresh clock for all displays.
    @ObjCMethod("displayLinkWithTarget:selector:")
    final func displayLink(target: NSObject, selector: ObjCSelector) -> NSObject? {
        ObjCClass(named: "CADisplayLink").object.mtkDisplayLink(target: target, selector: selector)
    }

    @ObjCMethod("wantsLayer") func viewWantsLayer() -> Bool { wantsLayer || layer != nil }

    @ObjCMethod("setWantsLayer:")
    func setWantsLayer(_ wants: Bool) {
        wantsLayer = wants
        if wants { ensureLayer() }
    }

    @ObjCMethod("layer") func viewLayer() -> NSObject? { layer }

    @ObjCMethod("_cornerRadius")
    final func viewCornerRadius() -> CGFloat {
        objcObject.load(fromByteOffset: Self.cornerRadiusOffset, as: CGFloat.self)
    }

    @ObjCMethod("_setCornerRadius:")
    final func setViewCornerRadius(_ radius: CGFloat) {
        guard radius != viewCornerRadius() else { return }
        objcObject.storeBytes(of: radius, toByteOffset: Self.cornerRadiusOffset, as: CGFloat.self)
        if let layer { CALayer(objcObject: layer.objcObject, ownership: .retain).setCornerRadius(radius) }
        setNeedsDisplay(true)
    }

    @ObjCMethod("cornerRadius") final func publicViewCornerRadius() -> CGFloat { viewCornerRadius() }
    @ObjCMethod("setCornerRadius:") final func setPublicViewCornerRadius(_ radius: CGFloat) { setViewCornerRadius(radius) }

    private final var storedBackgroundColor: UnsafeMutableRawPointer? {
        objcObject.load(fromByteOffset: Self.backgroundColorOffset, as: UnsafeMutableRawPointer?.self)
    }

    @ObjCMethod("backgroundColor")
    final func viewBackgroundColor() -> NSObject? { storedBackgroundColor.map { NSObject($0) } }

    @ObjCMethod("setBackgroundColor:")
    final func setViewBackgroundColor(_ color: NSObject?) {
        let old = storedBackgroundColor
        let copy = Send.object(color?.objcObject, "copy")
        objcObject.storeBytes(of: copy, toByteOffset: Self.backgroundColorOffset, as: UnsafeMutableRawPointer?.self)
        objcObject.storeBytes(of: UInt8(1), toByteOffset: Self.backgroundColorSetOffset, as: UInt8.self)
        ObjCRuntime.release(old)
        updateLayerBackgroundColor()
    }

    @ObjCMethod("_updateLayerBackgroundColorFromView")
    final func updateLayerBackgroundColor() {
        guard let layer, objcObject.load(fromByteOffset: Self.backgroundColorSetOffset, as: UInt8.self) != 0 else { return }
        let saved = NSAppearance.current
        NSAppearance.current = effectiveAppearance()?.as(NSAppearance.self) ?? saved
        defer { NSAppearance.current = saved }
        let color = Send.object(storedBackgroundColor, "CGColor")
        CALayer(objcObject: layer.objcObject, ownership: .retain).setBackgroundColor(color)
    }

    /// A layer-hosting view: the app's layer is the view's.
    @ObjCMethod("setLayer:")
    func setLayer(_ newLayer: NSObject?) {
        if let old = layer {
            CALayer(objcObject: old.objcObject, ownership: .retain).removeFromSuperlayer()
            Send.void(old.objcObject, "_perryClearViewSublayerGeometry")
        }
        layer = newLayer
        hostsLayer = newLayer != nil && !installingBackingLayer
        guard let newLayer, !installingBackingLayer else { return }
        let radius = viewCornerRadius()
        if radius != 0 { CALayer(objcObject: newLayer.objcObject, ownership: .retain).setCornerRadius(radius) }
        updateLayerBackgroundColor()
        Send.void(newLayer.objcObject, "_perrySetViewSublayerGeometryFlipped:", bool: flipped)
        if let opacityOverride { Send.void(newLayer.objcObject, "setOpaque:", bool: opacityOverride) }
        if let compositingFilter { Send.void(newLayer.objcObject, "setCompositingFilter:", compositingFilter.objcObject) }
        if let contentFilters { Send.void(newLayer.objcObject, "setFilters:", contentFilters.objcObject) }
        updateLayerGeometry()
        if let superview { superview.ensureLayer(); attachLayer(to: superview) }
        for subview in subviews { subview.ensureLayer(); subview.attachLayer(to: self) }
        Windows.layersChanged()
    }

    @ObjCMethod("makeBackingLayer")
    func makeBackingLayer() -> NSObject {
        if Send.responds(objcObject, "_createLayer"), let made = Send.object(objcObject, "_createLayer") {
            return NSObject(made)
        }
        return CALayer.make()
    }
    @ObjCMethod("makeBackingLayerIfNeeded") func makeBackingLayerIfNeeded() { ensureLayer() }
    @ObjCMethod("wantsUpdateLayer") func wantsUpdateLayer() -> Bool { false }
    @ObjCMethod("updateLayer") func updateLayer() {}
    @ObjCMethod("layerContentsRedrawPolicy") func layerContentsRedrawPolicy() -> Int { 1 }
    @ObjCMethod("setLayerContentsRedrawPolicy:") func setLayerContentsRedrawPolicy(_ policy: Int) {}
    @ObjCMethod("setLayerContentsPlacement:") func setLayerContentsPlacement(_ placement: Int) {}
    @ObjCMethod("setCanDrawSubviewsIntoLayer:") func setCanDrawSubviewsIntoLayer(_ value: Bool) {}
    @ObjCMethod("setWantsBestResolutionOpenGLSurface:") func setWantsBestResolutionOpenGLSurface(_ value: Bool) {}
    @ObjCMethod("wantsBestResolutionOpenGLSurface") func wantsBestResolutionOpenGLSurface() -> Bool { true }
    @ObjCMethod("setWantsExtendedDynamicRangeOpenGLSurface:") func setWantsEDROpenGLSurface(_ value: Bool) {}
    @ObjCMethod("setLayerUsesCoreImageFilters:") func setLayerUsesCoreImageFilters(_ value: Bool) {}

    @ObjCMethod("compositingFilter") func viewCompositingFilter() -> NSObject? { compositingFilter }
    @ObjCMethod("setCompositingFilter:")
    func setCompositingFilter(_ filter: NSObject?) {
        compositingFilter = filter
        Send.void(layer?.objcObject, "setCompositingFilter:", filter?.objcObject)
        Windows.layersChanged()
    }

    @ObjCMethod("contentFilters") func viewContentFilters() -> NSObject? { contentFilters }
    @ObjCMethod("setContentFilters:")
    func setContentFilters(_ filters: NSObject?) {
        contentFilters = filters
        Send.void(layer?.objcObject, "setFilters:", filters?.objcObject)
    }

    /// The view's layer, made by -makeBackingLayer the first time.
    func ensureLayer() {
        guard layer == nil, !installingBackingLayer else { return }
        guard let made = Send.object(objcObject, "makeBackingLayer") else { return }
        // Subclasses such as Qt's QNSView install the delegate or wrap the
        // backing layer in setLayer:. Keep this a layer-backed view even
        // when the setter passes a different layer to super.
        installingBackingLayer = true
        Send.void(objcObject, "setLayer:", made)
        installingBackingLayer = false
        guard let backing = layer?.objcObject else { return }
        let wrapped = CALayer(objcObject: backing, ownership: .retain)
        let radius = viewCornerRadius()
        if radius != 0 { wrapped.setCornerRadius(radius) }
        updateLayerBackgroundColor()
        Send.void(backing, "_perrySetViewSublayerGeometryFlipped:", bool: true)
        if let opacityOverride { Send.void(backing, "setOpaque:", bool: opacityOverride) }
        if let compositingFilter { Send.void(backing, "setCompositingFilter:", compositingFilter.objcObject) }
        if let contentFilters { Send.void(backing, "setFilters:", contentFilters.objcObject) }
        updateLayerScale()
        if hidden { wrapped.setHidden(true) }
        if Clipping.byDefault { wrapped.setMasksToBounds(true) }
        // A view that draws draws its layer, as its delegate.
        if draws {
            wrapped.setDelegate(self)
            wrapped.setNeedsDisplay()
        }
        updateLayerGeometry()
        for subview in subviews {
            subview.ensureLayer()
            subview.attachLayer(to: self)
        }
    }

    /// Puts the layer in the superview's, in subview order.
    func attachLayer(to superview: NSView) {
        guard let layer, let superlayer = superview.layer,
              let index = superview.subviews.firstIndex(where: { $0 === self }) else { return }
        CATransaction.withoutActions {
            let parent = CALayer(objcObject: superlayer.objcObject, ownership: .retain)
            // A view can add drawing layers of its own before its subviews.
            // Only a sibling already in this layer tree anchors the insertion.
            let next = superview.subviews.dropFirst(index + 1).lazy.compactMap { $0.layer }.first {
                CALayer(objcObject: $0.objcObject, ownership: .retain).superlayer()?.objcObject == superlayer.objcObject
            }
            if let next { parent.insertSublayer(layer, below: next) }
            else { parent.addSublayer(layer) }
        }
        updateLayerGeometry()
    }

    /// The layer's frame, in its superlayer's coordinates. The
    /// window's content view's fills the window.
    func updateLayerGeometry() {
        guard let layer else { return }
        let wrapped = CALayer(objcObject: layer.objcObject, ownership: .retain)
        var rect = frame
        if let superview {
            // Backing layers use top-left coordinates. A hosted layer uses
            // the superview's own coordinates to place its children.
            let scale = superview.contentScale, origin = superview.boundsOrigin
            rect.origin.x = (frame.minX - origin.x) * scale.width
            rect.origin.y = (superview.hostsLayer || superview.flipped) ? (frame.minY - origin.y) * scale.height
                : superview.frame.height * superview.frameScale.height - (frame.maxY - origin.y) * scale.height
            rect.size = CGSize(width: frame.width * scale.width, height: frame.height * scale.height)
        } else if windowObject != nil {
            rect.origin = .zero
        }
        CATransaction.withoutActions {
            wrapped.setFrame(rect)
            // A layer's bounds start at the view's bounds origin, which a
            // clip view moves to scroll.
        }
        Windows.layersChanged()
    }

    // MARK: Display and layout

    @ObjCMethod("needsDisplay") func viewNeedsDisplay() -> Bool { needsDisplay }
    /// The view's text input context, for a view that adopts
    /// NSTextInputClient.
    @ObjCMethod("inputContext") func inputContext() -> NSTextInputContext? { InputContexts.context(for: self) }

    // Dragging: nothing is dragged between views or apps here, so the types
    // are kept only to be read back.
    @ObjCMethod("registerForDraggedTypes:") func registerForDraggedTypes(_ types: NSObject?) { draggedTypes = types }
    @ObjCMethod("unregisterDraggedTypes") func unregisterDraggedTypes() { draggedTypes = nil }
    @ObjCMethod("registeredDraggedTypes") func registeredDraggedTypes() -> NSObject { draggedTypes ?? NSMutableArray.empty() }

    // NSView supplies concludeDragOperation: but leaves the optional
    // draggingEnded: selector to individual destinations.
    @ObjCMethod("concludeDragOperation:")
    func concludeDragOperation(_ sender: NSObject?) {}

    @ObjCMethod("dragImage:at:offset:event:pasteboard:source:slideBack:")
    func dragImage(_ image: NSImage?, at origin: CGPoint, offset: CGSize, event: NSEvent?,
                   pasteboard: NSPasteboard?, source: NSObject?, slideBack: Bool) {
        runLegacyDrag(image, from: origin, offset: offset, event: event, pasteboard: pasteboard, source: source)
    }


    /// AppKit's own from before setNeedsDisplay:, which Xcode 3's views
    /// still call.
    @ObjCMethod("setNeedsDisplay") func setNeedsDisplayWithoutArgument() { setNeedsDisplay(true) }

    @ObjCMethod("setNeedsDisplay:")
    func setNeedsDisplay(_ needs: Bool) {
        // A view that marks itself while it draws is not drawn again, as on
        // macOS: Xcode 2.5's toolbar buttons set a new image each time.
        if needs, drawingRect { return }
        needsDisplay = needs
        guard needs else { return }
        if let ancestor = drawingAncestor { ancestor.setNeedsDisplay(true); return }
        if draws, let layer { CALayer(objcObject: layer.objcObject, ownership: .retain).setNeedsDisplay() }
        Windows.layersChanged()
    }
    @ObjCMethod("setNeedsDisplayInRect:") func setNeedsDisplay(in rect: CGRect) { setNeedsDisplay(true) }
    @ObjCMethod("display") func display() { setNeedsDisplay(true) }
    @ObjCMethod("displayIfNeeded") func displayIfNeeded() {}
    @ObjCMethod("displayRect:") func display(_ rect: CGRect) { setNeedsDisplay(true) }
    @ObjCMethod("displayRectIgnoringOpacity:") func displayIgnoringOpacity(_ rect: CGRect) { display(rect) }
    @ObjCMethod("displayRectIgnoringOpacity:inContext:")
    func displayIgnoringOpacity(_ rect: CGRect, in graphics: NSGraphicsContext?) {
        guard let graphics else { displayIgnoringOpacity(rect); return }
        guard let context = graphics.cgContext, rect.width > 0, rect.height > 0 else { return }
        Send.void(objcObject, "layoutSubtreeIfNeeded")
        ensureLayer()
        guard let layer else { return }
        CG.saveGState(context)
        defer { CG.restoreGState(context) }
        CG.clipToRect(context, rect)
        // The layer renders from the top left in local coordinates.
        CG.translateCTM(context, bounds.minX, graphics.flipped ? bounds.minY : bounds.maxY)
        if !graphics.flipped { CG.scaleCTM(context, 1, -1) }
        Send.void(layer.objcObject, "renderInContext:", context)
    }
    @ObjCMethod("displayIfNeededIgnoringOpacity") func displayIfNeededIgnoringOpacity() {}
    @ObjCMethod("displayIgnoringOpacity") func displayIgnoringOpacity() { display() }
    @ObjCMethod("displayIfNeededInRect:") func displayIfNeeded(in rect: CGRect) {}
    @ObjCMethod("displayIfNeededInRectIgnoringOpacity:") func displayIfNeededIgnoringOpacity(in rect: CGRect) {}
    @ObjCMethod("drawRect:") func draw(_ rect: CGRect) {}
    /// A key equivalent is any shown subview's, the first to take it.
    @ObjCMethod("performKeyEquivalent:")
    override func performKeyEquivalent(_ event: NSObject?) -> Bool {
        guard !hidden else { return false }
        return subviews.contains { Send.bool($0.objcObject, "performKeyEquivalent:", event?.objcObject) }
    }
    @ObjCMethod("viewWillDraw") func viewWillDraw() {}
    /// Nothing is drawn outside -drawRect:, but the view locked is the one
    /// -[NSBitmapImageRep initWithFocusedViewRect:] reads.
    @ObjCMethod("lockFocus") func lockFocus() { NSView.focusLocks.append(objcObject) }
    @ObjCMethod("unlockFocus") func unlockFocus() { _ = NSView.focusLocks.popLast() }
    @ObjCMethod("lockFocusIfCanDraw") func lockFocusIfCanDraw() -> Bool { false }
    @ObjCMethod("getRectsBeingDrawn:count:")
    func getRectsBeingDrawn(_ rects: UnsafeMutablePointer<UnsafePointer<CGRect>?>?, count: UnsafeMutablePointer<Int>?) {
        // drawRect: gets the whole bounds. The mirrored rectangle belongs
        // to the view, so the pointer remains valid after this call.
        guard drawingRect, let offset = Self.boundsOffset else {
            rects?.pointee = nil
            count?.pointee = 0
            return
        }
        rects?.pointee = UnsafeRawPointer(objcObject.advanced(by: offset)).assumingMemoryBound(to: CGRect.self)
        count?.pointee = 1
    }
    @ObjCMethod("needsToDrawRect:")
    func needsToDraw(_ rect: CGRect) -> Bool {
        let area = bounds
        return drawingRect && max(area.minX, rect.minX) < min(area.maxX, rect.maxX)
            && max(area.minY, rect.minY) < min(area.maxY, rect.maxY)
    }
    @ObjCMethod("needsLayout") func viewNeedsLayout() -> Bool { needsLayout }
    @ObjCMethod("setNeedsLayout:")
    func setNeedsLayout(_ needs: Bool) {
        needsLayout = needs
        if needs { Windows.layersChanged() }
    }
    /// Lays out the subviews that constraints place.
    @ObjCMethod("layout") func layout() { Layout.apply(self) }
    @ObjCMethod("layoutSubtreeIfNeeded")
    func layoutSubtreeIfNeeded() {
        // NSWindow brackets layout for its content controller. Independently
        // managed child views also need their controller's layout callbacks.
        let owner = needsLayout ? owningController : nil
        let nested = owner === window?.contentViewControllerObject ? nil : owner
        if needsLayout {
            needsLayout = false
            if let nested { Send.void(nested.objcObject, "viewWillLayout") }
            Send.void(objcObject, "layout")
        }
        // Some older views maintain their own layout and drawing caches
        // through the informal -layoutIfNeeded hook.
        if Send.responds(objcObject, "layoutIfNeeded") { Send.void(objcObject, "layoutIfNeeded") }
        for subview in subviews { subview.layoutSubtreeIfNeeded() }
        if let nested { Send.void(nested.objcObject, "viewDidLayout") }
    }
    /// Where a view adds the constraints it makes itself; subclasses call
    /// super's.
    @ObjCMethod("updateConstraints") func updateConstraints() {}
    /// The update pass before layout: subviews first, then the view, each
    /// once it needs it (as every view does at first).
    @ObjCMethod("updateConstraintsForSubtreeIfNeeded")
    func updateConstraintsForSubtreeIfNeeded() {
        for subview in subviews { Send.void(subview.objcObject, "updateConstraintsForSubtreeIfNeeded") }
        if constraintsNeedUpdate {
            constraintsNeedUpdate = false
            Send.void(objcObject, "updateConstraints")
            needsLayout = true
        }
    }
    @ObjCMethod("needsUpdateConstraints") func needsUpdateConstraints() -> Bool { constraintsNeedUpdate }
    @ObjCMethod("setNeedsUpdateConstraints:")
    func setNeedsUpdateConstraints(_ needs: Bool) {
        constraintsNeedUpdate = needs
        if needs {
            needsLayout = true
            Windows.layersChanged()
        }
    }
    @ObjCMethod("fittingSize") func fittingSize() -> CGSize { Layout.fittingSize(self) }
    @ObjCMethod("_layoutSizeThatFits:fixedAxes:")
    func layoutSizeThatFits(_ size: CGSize, fixedAxes: UInt64) -> CGSize {
        var fitting = Send.size(objcObject, "fittingSize")
        if fixedAxes & 1 != 0 { fitting.width = size.width }
        if fixedAxes & 2 != 0 { fitting.height = size.height }
        return fitting
    }
    @ObjCMethod("_wantsConstraintBasedLayout")
    func wantsConstraintBasedLayout() -> Bool {
        let cls = ObjCRuntime.functions.objectGetClass(objcObject)
        return !translatesAutoresizingMask || !constraints.isEmpty ||
            (Send.responds(cls, "requiresConstraintBasedLayout") && Send.bool(cls, "requiresConstraintBasedLayout"))
    }
    @ObjCMethod("measureMin:max:ideal:")
    func measure(minimum: UnsafeMutablePointer<CGSize>, maximum: UnsafeMutablePointer<CGSize>, ideal: UnsafeMutablePointer<CGSize>) {
        let size = Send.size(objcObject, "fittingSize")
        ideal.pointee = size
        minimum.pointee = CGSize(width: compressionResistance[0] >= 750 ? size.width : 0,
                                height: compressionResistance[1] >= 750 ? size.height : 0)
        maximum.pointee = CGSize(width: hugging[0] >= 750 ? size.width : .greatestFiniteMagnitude,
                                height: hugging[1] >= 750 ? size.height : .greatestFiniteMagnitude)
    }
    @ObjCMethod("intrinsicContentSize") func intrinsicContentSize() -> CGSize { CGSize(width: -1, height: -1) }
    @ObjCMethod("invalidateIntrinsicContentSize") func invalidateIntrinsicContentSize() { superview?.setNeedsLayout(true) }

    @ObjCMethod("isHorizontalContentSizeConstraintActive")
    final func isHorizontalContentSizeConstraintActive() -> Bool { inactiveContentSizeConstraints.pointee & 1 == 0 }

    @ObjCMethod("isVerticalContentSizeConstraintActive")
    final func isVerticalContentSizeConstraintActive() -> Bool { inactiveContentSizeConstraints.pointee & 2 == 0 }

    @ObjCMethod("setHorizontalContentSizeConstraintActive:")
    final func setHorizontalContentSizeConstraintActive(_ active: Bool) { setContentSizeConstraint(active, mask: 1) }

    @ObjCMethod("setVerticalContentSizeConstraintActive:")
    final func setVerticalContentSizeConstraintActive(_ active: Bool) { setContentSizeConstraint(active, mask: 2) }

    private final var inactiveContentSizeConstraints: UnsafeMutablePointer<UInt8> {
        objcObject.advanced(by: Self.contentSizeConstraintFlagsOffset).assumingMemoryBound(to: UInt8.self)
    }

    private final func setContentSizeConstraint(_ active: Bool, mask: UInt8) {
        let flags = inactiveContentSizeConstraints
        let old = flags.pointee
        flags.pointee = active ? old & ~mask : old | mask
        if old != flags.pointee {
            setNeedsUpdateConstraints(true)
            invalidateIntrinsicContentSize()
        }
    }

    @ObjCMethod("alignmentRectInsets") func alignmentRectInsets() -> NSEdgeInsets { NSEdgeInsets() }

    /// The layout engine stores its solved rectangle in the view's frame.
    @ObjCMethod("_layoutFrame")
    final func layoutFrame() -> CGRect { frame }

    /// The frame inset by the alignment insets, and back; the top and
    /// bottom insets follow the view's flippedness.
    @ObjCMethod("alignmentRectForFrame:")
    func alignmentRect(forFrame frame: CGRect) -> CGRect {
        let insets = alignmentRectInsets()
        let bottom = isFlipped() ? insets.top : insets.bottom
        return CGRect(x: frame.minX + insets.left, y: frame.minY + bottom,
                      width: frame.width - insets.left - insets.right, height: frame.height - insets.top - insets.bottom)
    }
    @ObjCMethod("frameForAlignmentRect:")
    func frame(forAlignmentRect rect: CGRect) -> CGRect {
        let insets = alignmentRectInsets()
        let bottom = isFlipped() ? insets.top : insets.bottom
        return CGRect(x: rect.minX - insets.left, y: rect.minY - bottom,
                      width: rect.width + insets.left + insets.right, height: rect.height + insets.top + insets.bottom)
    }
    @ObjCMethod("baselineOffsetFromBottom") func baselineOffsetFromBottom() -> CGFloat { 0 }
    @ObjCMethod("firstBaselineOffsetFromTop") func firstBaselineOffsetFromTop() -> CGFloat { 0 }
    @ObjCMethod("contentHuggingPriorityForOrientation:")
    func contentHuggingPriority(for orientation: Int) -> Float { hugging[orientation == 1 ? 1 : 0] }
    @ObjCMethod("setContentHuggingPriority:forOrientation:")
    func setContentHuggingPriority(_ priority: Float, for orientation: Int) { hugging[orientation == 1 ? 1 : 0] = priority }
    @ObjCMethod("contentCompressionResistancePriorityForOrientation:")
    func contentCompressionResistancePriority(for orientation: Int) -> Float { compressionResistance[orientation == 1 ? 1 : 0] }
    @ObjCMethod("setContentCompressionResistancePriority:forOrientation:")
    func setContentCompressionResistancePriority(_ priority: Float, for orientation: Int) { compressionResistance[orientation == 1 ? 1 : 0] = priority }

    // MARK: Constraints

    @ObjCMethod("constraints") func viewConstraints() -> NSObject { NSMutableArray.of(constraints) }
    @ObjCMethod("addConstraint:")
    func addConstraint(_ constraint: NSLayoutConstraint?) {
        guard let constraint, !constraints.contains(where: { $0 === constraint }) else { return }
        constraints.append(constraint)
        needsLayout = true
        Windows.layersChanged()
    }
    @ObjCMethod("addConstraints:")
    func addConstraints(_ list: NSObject?) {
        for item in list?.as(NSArray.self)?.elements ?? [] { addConstraint(item.as(NSLayoutConstraint.self)) }
    }
    @ObjCMethod("removeConstraint:")
    func removeConstraint(_ constraint: NSLayoutConstraint?) {
        constraints.removeAll { $0 === constraint }
        needsLayout = true
    }
    @ObjCMethod("removeConstraints:")
    func removeConstraints(_ list: NSObject?) {
        for item in list?.as(NSArray.self)?.elements ?? [] { removeConstraint(item.as(NSLayoutConstraint.self)) }
    }
    @ObjCMethod("leadingAnchor") func leadingAnchor() -> NSLayoutAnchor { NSLayoutAnchor.make(self, 5) }
    @ObjCMethod("trailingAnchor") func trailingAnchor() -> NSLayoutAnchor { NSLayoutAnchor.make(self, 6) }
    @ObjCMethod("leftAnchor") func leftAnchor() -> NSLayoutAnchor { NSLayoutAnchor.make(self, 1) }
    @ObjCMethod("rightAnchor") func rightAnchor() -> NSLayoutAnchor { NSLayoutAnchor.make(self, 2) }
    @ObjCMethod("topAnchor") func topAnchor() -> NSLayoutAnchor { NSLayoutAnchor.make(self, 3) }
    @ObjCMethod("bottomAnchor") func bottomAnchor() -> NSLayoutAnchor { NSLayoutAnchor.make(self, 4) }
    @ObjCMethod("widthAnchor") func widthAnchor() -> NSLayoutAnchor { NSLayoutAnchor.make(self, 7) }
    @ObjCMethod("heightAnchor") func heightAnchor() -> NSLayoutAnchor { NSLayoutAnchor.make(self, 8) }
    @ObjCMethod("centerXAnchor") func centerXAnchor() -> NSLayoutAnchor { NSLayoutAnchor.make(self, 9) }
    @ObjCMethod("centerYAnchor") func centerYAnchor() -> NSLayoutAnchor { NSLayoutAnchor.make(self, 10) }
    @ObjCMethod("firstBaselineAnchor") func firstBaselineAnchor() -> NSLayoutAnchor { NSLayoutAnchor.make(self, 12) }
    @ObjCMethod("lastBaselineAnchor") func lastBaselineAnchor() -> NSLayoutAnchor { NSLayoutAnchor.make(self, 11) }

    // MARK: Layout guides

    /// The guides the view owns. The safe area and the layout margins are
    /// the view's bounds here: no titlebar or edge covers them.
    var layoutGuides: [NSLayoutGuide] = []
    var safeAreaGuide: NSLayoutGuide?
    var marginsGuide: NSLayoutGuide?

    @ObjCMethod("safeAreaLayoutGuide")
    func safeAreaLayoutGuide() -> NSLayoutGuide {
        if let safeAreaGuide { return safeAreaGuide }
        let guide = NSLayoutGuide()
        guide.owningViewObject = objcObject
        safeAreaGuide = guide
        return guide
    }
    @ObjCMethod("layoutMarginsGuide")
    func layoutMarginsGuide() -> NSLayoutGuide {
        if let marginsGuide { return marginsGuide }
        let guide = NSLayoutGuide()
        guide.owningViewObject = objcObject
        marginsGuide = guide
        return guide
    }
    @ObjCMethod("safeAreaInsets") func safeAreaInsets() -> NSEdgeInsets { NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0) }
    @ObjCMethod("computedSafeAreaInsets") func computedSafeAreaInsets() -> NSEdgeInsets { safeAreaInsets() }
    @ObjCMethod("safeAreaRect") func safeAreaRect() -> CGRect { bounds }
    @ObjCMethod("additionalSafeAreaInsets") func additionalSafeAreaInsets() -> NSEdgeInsets { NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0) }
    @ObjCMethod("setAdditionalSafeAreaInsets:") func setAdditionalSafeAreaInsets(_ insets: NSEdgeInsets) {}
    @ObjCMethod("layoutGuides") func viewLayoutGuides() -> NSObject { NSMutableArray.of(layoutGuides) }
    @ObjCMethod("addLayoutGuide:")
    func addLayoutGuide(_ guide: NSLayoutGuide?) {
        guard let guide, !layoutGuides.contains(where: { $0 === guide }) else { return }
        guide.owningViewObject = objcObject
        layoutGuides.append(guide)
    }
    @ObjCMethod("removeLayoutGuide:")
    func removeLayoutGuide(_ guide: NSLayoutGuide?) {
        layoutGuides.removeAll { $0 === guide }
        if guide?.owningViewObject == objcObject { guide?.owningViewObject = nil }
    }

    // MARK: Drawing into the layer

    /// Whether what the view draws moves with its bounds origin, so it is
    /// drawn again when that scrolls.
    var redrawsWhenScrolled: Bool { true }

    /// Whether the view's class draws: overrides -drawRect:.
    var draws: Bool { Methods.overrides(objcObject, "drawRect:", of: NSView.objCClass.pointer) }

    private var drawingAncestor: NSView? {
        guard let parent = superview else { return nil }
        return parent.drawingAncestor ?? (parent.drawsOwnDescendants ? parent : nil)
    }

    @ObjCMethod("_drawnByAncestor") func drawnByAncestor() -> Bool { drawingAncestor != nil }

    @ObjCMethod("_setDrawsOwnDescendants:")
    func setDrawsOwnDescendants(_ value: Bool) {
        guard value != drawsOwnDescendants else { return }
        drawsOwnDescendants = value
        for view in allViews.dropFirst() where view.draws {
            view.layer?.as(CALayer.self)?.setNeedsDisplay()
        }
        setNeedsDisplay(true)
    }

    @ObjCMethod("_perryDrawsLayer:") func drawsLayer(_ layer: NSObject?) -> Bool { draws }

    /// Draws the view into its layer's context: in the view's bounds, y up
    /// unless the view is flipped.
    @ObjCMethod("drawLayer:inContext:")
    func draw(_ layer: NSObject?, in context: UnsafeMutableRawPointer?) {
        guard let context, !drawnByAncestor() else { return }
        let flipped = self.flipped
        NSGraphicsContext.with(context, flipped: flipped, window: window) {
            // The layer's context has its origin at the top left.
            if !flipped {
                CG.translateCTM(context, 0, frame.height * frameScale.height)
                CG.scaleCTM(context, 1, -1)
            }
            let scale = contentScale
            if scale.width != 1 || scale.height != 1 { CG.scaleCTM(context, scale.width, scale.height) }
            CG.translateCTM(context, -boundsOrigin.x, -boundsOrigin.y)
            Send.void(objcObject, "viewWillDraw")
            // AppKit draws the window's background into its content view,
            // so a view that clears (iTunes 12's menus) can see through it.
            if let window, window.drawsBackgroundInContentView, window.contentView === self {
                CG.saveGState(context)
                CG.setFill(context, window.background)
                CG.fillRect(context, bounds)
                CG.restoreGState(context)
            }
            let previous = NSView.focused
            NSView.focused = objcObject
            defer { NSView.focused = previous }
            typealias F = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, CGRect) -> Void
            let wasDrawing = drawingRect
            drawingRect = true
            defer { drawingRect = wasDrawing }
            unsafeBitCast(ObjCRuntime.msgSend, to: F.self)(objcObject, ObjCRuntime.selector("drawRect:"), bounds)
        }
        needsDisplay = false
    }

    // MARK: Caching what the view draws

    /// A bitmap for -cacheDisplayInRect:toBitmapImageRep:: the rectangle's
    /// size at the view's backing scale, 8-bit RGBA, transparent.
    @ObjCMethod("bitmapImageRepForCachingDisplayInRect:")
    func bitmapImageRepForCachingDisplay(in rect: CGRect) -> NSBitmapImageRep? {
        let scale = backingScale
        let width = Int((rect.width * scale).rounded(.up)), height = Int((rect.height * scale).rounded(.up))
        guard width > 0, height > 0 else { return nil }
        let rep = NSBitmapImageRep(planes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: "NSCalibratedRGBColorSpace", bitmapFormat: 0,
                                   bytesPerRow: width * 4, bitsPerPixel: 32)
        rep.size = rect.size
        return rep
    }

    /// Draws `rect` of the view and its subviews into `rep`, scaled to fill
    /// it, whether or not the view is in a window: through its layers, laid
    /// out first, as the window shows them.
    @ObjCMethod("cacheDisplayInRect:toBitmapImageRep:")
    func cacheDisplay(in rect: CGRect, to rep: NSBitmapImageRep?) {
        guard let rep, rect.width > 0, rect.height > 0, let context = rep.makeContext() else { return }
        defer { CG.release(context) }
        Send.void(objcObject, "layoutSubtreeIfNeeded")
        ensureLayer()
        guard let layer else { return }
        // Layers draw from the top left; the bitmap context's y is upwards.
        CG.scaleCTM(context, CGFloat(rep.pixelsWide) / rect.width, CGFloat(rep.pixelsHigh) / rect.height)
        CG.translateCTM(context, 0, rect.height)
        CG.scaleCTM(context, 1, -1)
        let top = flipped ? rect.minY - bounds.minY : bounds.maxY - rect.maxY
        CG.translateCTM(context, -(rect.minX - bounds.minX), -top)
        Send.void(layer.objcObject, "renderInContext:", context)
    }

    /// The views between -lockFocus and -unlockFocus, innermost last. Not
    /// retained.
    nonisolated(unsafe) static var focusLocks: [UnsafeMutableRawPointer] = []

    /// The view drawing now, which +focusView answers. Not retained.
    nonisolated(unsafe) static var focused: UnsafeMutableRawPointer?

    @ObjCClassMethod("focusView")
    static func focusView() -> UnsafeMutableRawPointer? { focused }

    // MARK: Hit testing and conversion

    @ObjCMethod("ignoreHitTest")
    final func ignoreHitTest() -> Bool {
        guard let offset = Self.flagsOffset else { return false }
        return objcObject.load(fromByteOffset: offset + 1, as: UInt8.self) & 1 != 0
    }

    @ObjCMethod("setIgnoreHitTest:")
    final func setIgnoreHitTest(_ ignore: Bool) {
        guard let offset = Self.flagsOffset else { return }
        let flags = objcObject.advanced(by: offset + 1).assumingMemoryBound(to: UInt8.self)
        flags.pointee = (flags.pointee & ~1) | (ignore ? 1 : 0)
    }

    /// The deepest visible view at `point`, in the superview's coordinates.
    @ObjCMethod("hitTest:")
    func hitTest(_ point: CGPoint) -> NSView? {
        guard !hidden, frame.contains(point) else { return nil }
        let local = fromSuperview(point)
        for subview in subviews.reversed() {
            if let hit = Send.hitTest(subview.objcObject, local) { return NSView.wrap(hit) }
        }
        return ignoreHitTest() ? nil : self
    }

    @ObjCMethod("mouse:inRect:") func mouse(_ point: CGPoint, in rect: CGRect) -> Bool { rect.contains(point) }

    /// A point in this view's coordinates, in its superview's (or the
    /// window's, for a view without one), and back.
    func toSuperview(_ point: CGPoint) -> CGPoint {
        let superFlipped = superview?.flipped ?? false
        let x = frame.minX + (point.x - boundsOrigin.x) * boundsScale.width
        let local = (point.y - boundsOrigin.y) * boundsScale.height
        let y = flipped != superFlipped ? frame.minY + frame.height - local : frame.minY + local
        return CGPoint(x: x, y: y)
    }

    func fromSuperview(_ point: CGPoint) -> CGPoint {
        let superFlipped = superview?.flipped ?? false
        let x = (point.x - frame.minX) / boundsScale.width + boundsOrigin.x
        let y = flipped != superFlipped ? frame.minY + frame.height - point.y : point.y - frame.minY
        return CGPoint(x: x, y: y / boundsScale.height + boundsOrigin.y)
    }

    /// In the window's base coordinates.
    func toWindow(_ point: CGPoint) -> CGPoint {
        var point = point, view: NSView? = self
        while let current = view {
            point = current.toSuperview(point)
            view = current.superview
        }
        return point
    }

    func fromWindow(_ point: CGPoint) -> CGPoint {
        var chain: [NSView] = [], view: NSView? = self
        while let current = view {
            chain.append(current)
            view = current.superview
        }
        return chain.reversed().reduce(point) { $1.fromSuperview($0) }
    }

    private func convert(_ rect: CGRect, _ convert: (CGPoint) -> CGPoint) -> CGRect {
        let a = convert(rect.origin), b = convert(CGPoint(x: rect.maxX, y: rect.maxY))
        return CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
    }

    @ObjCMethod("convertPoint:fromView:")
    func convert(_ point: CGPoint, from view: NSView?) -> CGPoint { fromWindow(view.map { $0.toWindow(point) } ?? point) }
    @ObjCMethod("convertPoint:toView:")
    func convert(_ point: CGPoint, to view: NSView?) -> CGPoint {
        let base = toWindow(point)
        return view.map { $0.fromWindow(base) } ?? base
    }
    @ObjCMethod("convertRect:fromView:")
    func convert(_ rect: CGRect, from view: NSView?) -> CGRect { convert(rect) { self.convert($0, from: view) } }
    @ObjCMethod("convertRect:toView:")
    func convert(_ rect: CGRect, to view: NSView?) -> CGRect { convert(rect) { self.convert($0, to: view) } }

    @ObjCMethod("convertRectFromBase:")
    func convertRectFromBase(_ rect: CGRect) -> CGRect { convert(rect, from: nil) }
    // The window's base coordinates, before 10.7, are its own.
    @ObjCMethod("convertRectToBase:")
    func convertRectToBase(_ rect: CGRect) -> CGRect { convert(rect, to: nil) }
    @ObjCMethod("convertPointToBase:")
    func convertPointToBase(_ point: CGPoint) -> CGPoint { convert(point, to: nil) }
    @ObjCMethod("convertPointFromBase:")
    func convertPointFromBase(_ point: CGPoint) -> CGPoint { convert(point, from: nil) }

    /// Sizes scale between views whose bounds are scaled.
    @ObjCMethod("convertSize:fromView:")
    func convert(_ size: CGSize, from view: NSView?) -> CGSize { convert(CGRect(origin: .zero, size: size), from: view).size }
    @ObjCMethod("convertSize:toView:")
    func convert(_ size: CGSize, to view: NSView?) -> CGSize { convert(CGRect(origin: .zero, size: size), to: view).size }

    // A view's layer has the view's coordinates on the Mac. Here a layer's
    // bounds start at zero, and a backing layer's y runs down.
    @ObjCMethod("convertPointToLayer:")
    func convertPointToLayer(_ point: CGPoint) -> CGPoint {
        let scale = contentScale, height = bounds.height * scale.height
        let y = (point.y - boundsOrigin.y) * scale.height
        return CGPoint(x: (point.x - boundsOrigin.x) * scale.width, y: hostsLayer || flipped ? y : height - y)
    }
    @ObjCMethod("convertPointFromLayer:")
    func convertPointFromLayer(_ point: CGPoint) -> CGPoint {
        let scale = contentScale, height = bounds.height * scale.height
        let y = hostsLayer || flipped ? point.y : height - point.y
        return CGPoint(x: point.x / scale.width + boundsOrigin.x, y: y / scale.height + boundsOrigin.y)
    }
    @ObjCMethod("convertSizeToLayer:")
    func convertSizeToLayer(_ size: CGSize) -> CGSize {
        CGSize(width: size.width * contentScale.width, height: size.height * contentScale.height)
    }
    @ObjCMethod("convertSizeFromLayer:")
    func convertSizeFromLayer(_ size: CGSize) -> CGSize {
        CGSize(width: size.width / contentScale.width, height: size.height / contentScale.height)
    }
    @ObjCMethod("convertRectToLayer:")
    func convertRectToLayer(_ rect: CGRect) -> CGRect {
        let one = convertPointToLayer(rect.origin), other = convertPointToLayer(CGPoint(x: rect.maxX, y: rect.maxY))
        return CGRect(origin: CGPoint(x: one.x, y: min(one.y, other.y)), size: convertSizeToLayer(rect.size))
    }
    @ObjCMethod("convertRectFromLayer:")
    func convertRectFromLayer(_ rect: CGRect) -> CGRect {
        let one = convertPointFromLayer(rect.origin), other = convertPointFromLayer(CGPoint(x: rect.maxX, y: rect.maxY))
        return CGRect(origin: CGPoint(x: one.x, y: min(one.y, other.y)), size: convertSizeFromLayer(rect.size))
    }

    var backingScale: CGFloat { window?.backingScaleFactor() ?? Screens.display.backingScale }
    @ObjCMethod("backingScaleFactor")
    final func backingScaleFactor() -> CGFloat {
        typealias Convert = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, CGSize) -> CGSize
        let convert = unsafeBitCast(ObjCRuntime.msgSend(returning: CGSize.self), to: Convert.self)
        let size = convert(objcObject, ObjCRuntime.selector("convertSizeToBacking:"), CGSize(width: 1, height: 1))
        return max(size.width, size.height)
    }

    @ObjCMethod("convertRectToBacking:") func convertRectToBacking(_ rect: CGRect) -> CGRect { Backing.scale(rect, by: backingScale) }
    @ObjCMethod("convertRectFromBacking:") func convertRectFromBacking(_ rect: CGRect) -> CGRect { Backing.scale(rect, by: 1 / backingScale) }
    // Backing coordinates retain the view origin but point up, even in
    // flipped views. Flutter negates this Y when delivering pointer events.
    private func backingPoint(_ point: CGPoint, scale: CGFloat) -> CGPoint {
        let scaled = Backing.scale(point, by: scale)
        return flipped ? CGPoint(x: scaled.x, y: -scaled.y) : scaled
    }

    @ObjCMethod("convertPointToBacking:") func convertPointToBacking(_ point: CGPoint) -> CGPoint {
        backingPoint(point, scale: backingScale)
    }
    @ObjCMethod("convertPointFromBacking:") func convertPointFromBacking(_ point: CGPoint) -> CGPoint {
        backingPoint(point, scale: 1 / backingScale)
    }
    @ObjCMethod("convertSizeToBacking:") func convertSizeToBacking(_ size: CGSize) -> CGSize { Backing.scale(size, by: backingScale) }
    @ObjCMethod("convertSizeFromBacking:") func convertSizeFromBacking(_ size: CGSize) -> CGSize { Backing.scale(size, by: 1 / backingScale) }
    @ObjCMethod("backingAlignedRect:options:")
    func backingAlignedRect(_ rect: CGRect, options: UInt64) -> CGRect { Backing.aligned(rect, scale: backingScale) }
    /// The rectangle's edges moved to the nearest whole pixels.
    @ObjCMethod("centerScanRect:")
    func centerScanRect(_ rect: CGRect) -> CGRect {
        let scale = backingScale
        let minX = (rect.minX * scale).rounded() / scale, minY = (rect.minY * scale).rounded() / scale
        let maxX = (rect.maxX * scale).rounded() / scale, maxY = (rect.maxY * scale).rounded() / scale
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    // MARK: Context menus

    /// The view's menu, as -menu gives it (subclasses may override it).
    @ObjCMethod("menuForEvent:")
    func menu(for event: NSObject?) -> NSObject? { Send.object(objcObject, "menu").map(NSObject.init) }

    /// A right click shows the menu -menuForEvent: gives; with none, the
    /// click goes on up the responder chain.
    @ObjCMethod("rightMouseDown:")
    override func rightMouseDown(_ event: NSObject?) {
        guard let menu = Send.object(objcObject, "menuForEvent:", event?.objcObject).flatMap({ NSObject($0).as(NSMenu.self) }) else {
            super.rightMouseDown(event)
            return
        }
        NSMenu.popUpContextMenu(menu, with: event?.as(NSEvent.self), for: self)
    }

    // MARK: Tracking areas and cursor rectangles

    // Nil does nothing, as AppKit's: views remove the area they haven't
    // made yet before they make one.
    @ObjCMethod("addTrackingArea:") func addTrackingArea(_ area: NSTrackingArea?) { if let area { trackingAreas.append(area) } }
    @ObjCMethod("removeTrackingArea:")
    func removeTrackingArea(_ area: NSTrackingArea?) { if let area { trackingAreas.removeAll { $0 === area } } }
    @ObjCMethod("trackingAreas") func viewTrackingAreas() -> NSObject { NSMutableArray.of(trackingAreas) }
    @ObjCMethod("updateTrackingAreas") func updateTrackingAreas() {}

    /// Before 10.5: an area whose owner hears the mouse enter and leave the
    /// rectangle, with the user data in its events. Its tag is the area's
    /// address.
    @ObjCMethod("addTrackingRect:owner:userData:assumeInside:")
    func addTrackingRect(_ rect: CGRect, owner: NSObject?, userData: UnsafeMutableRawPointer?, assumeInside: Bool) -> Int {
        let area = NSTrackingArea(rect: rect, options: 0x01, owner: owner, userInfo: nil)
        area.rectUserData = userData
        area.inside = assumeInside
        trackingAreas.append(area)
        return area.tag
    }

    @ObjCMethod("removeTrackingRect:")
    func removeTrackingRect(_ tag: Int) { trackingAreas.removeAll { $0.tag == tag } }
    @ObjCMethod("addCursorRect:cursor:") func addCursorRect(_ rect: CGRect, cursor: NSObject?) {}
    @ObjCMethod("removeCursorRect:cursor:") func removeCursorRect(_ rect: CGRect, cursor: NSObject?) {}
    @ObjCMethod("discardCursorRects") func discardCursorRects() {}
    @ObjCMethod("resetCursorRects") func resetCursorRects() {}

    /// Every view in the tree, depth first.
    var allViews: [NSView] { [self] + subviews.flatMap(\.allViews) }
}

/// NSTrackingArea: a view's rectangle and what its owner hears of the
/// mouse in it. NSTrackingAreaOptions: entered and exited 0x01, moved 0x02,
/// cursor update 0x04, in the visible rectangle 0x200.
@ObjCClass("NSTrackingArea")
open class NSTrackingArea: NSObject {
    var rect = CGRect.zero
    var options: UInt = 0
    /// Not retained, as AppKit's.
    var owner: UnsafeMutableRawPointer?
    var userInfo: NSObject?
    /// Whether the mouse was in it at the last motion.
    var inside = false
    /// The user data of a tracking rectangle, which its events give.
    var rectUserData: UnsafeMutableRawPointer?
    /// A tracking rectangle's tag: the area's address.
    var tag: Int { Int(bitPattern: objcObject) }

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("initWithRect:options:owner:userInfo:")
    public required init(rect: CGRect, options: UInt, owner: NSObject?, userInfo: NSObject?) {
        super.init()
        self.rect = rect
        self.options = options
        self.owner = owner?.objcObject
        self.userInfo = userInfo
    }

    @ObjCMethod("rect") func areaRect() -> CGRect { rect }
    @ObjCMethod("options") func areaOptions() -> UInt { options }
    @ObjCMethod("owner") func areaOwner() -> NSObject? { owner.map(NSObject.init) }
    @ObjCMethod("userInfo") func areaUserInfo() -> NSObject? { userInfo }
}

/// NSView's messages, sent so subclasses' overrides run.
extension NSObject {
    @ObjCMethod("initWithFrame:")
    func initializeView(frame: CGRect) -> NSObject
}

/// Whether views clip their subviews unless told otherwise: AppKit's did
/// for programs built with SDKs before macOS 14. Only those from before
/// 10.10 (or that don't record an SDK, 0) are held to it here; their
/// windows (Xcode 3's) leave views they shrink to nothing in place.
enum Clipping {
    nonisolated(unsafe) static let byDefault: Bool = {
        guard let system = dlopen("libPerrySystem.so", RTLD_NOW | RTLD_NOLOAD),
              let symbol = dlsym(system, "_dyld_get_program_sdk_version") else { return false }
        let sdk = unsafeBitCast(symbol, to: (@convention(c) () -> UInt32).self)()
        return sdk < 0x000A_0A00   // 10.10
    }()
}

/// NSSetFocusRingStyle: how the next drawing makes a focus ring. Views
/// draw no focus rings here, so there is no style to keep.
@c(_NSSetFocusRingStyle)
public func NSSetFocusRingStyle(_ placement: UInt) {}
