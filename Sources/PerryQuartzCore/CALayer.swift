import CPerryGeometry
import Glibc
import PerryObjCInterop
import QuartzCorePrivate

// CALayer: a layer tree with geometry and appearance, rendered through
// CoreGraphics. Each of UIKit's views is backed by a layer, whose delegate
// it is. Changing an animatable property asks the layer for an action, as
// Core Animation does: its delegate's -actionForLayer:forKey:, its actions,
// then a default, which animates a standalone layer already on screen for
// the transaction's duration. Layers are drawn as they present, with the
// animations running on them applied (Presentation).
//
// Two private messages tell a layer about its delegate, as UIKit's views
// know: -_perryDrawsLayer: whether the delegate draws the layer's content
// (a view whose class has -drawRect:), and -_perryLayerContentChanged:
// whether what it draws has changed without its saying so.

/// Pixels a layer shows in place of contents, as an OpenGL ES drawable's
/// are read back: RGBA rows, bottom row first. A new frame replaces the
/// pixels and counts up the generation, so the compositor updates its
/// texture in place rather than making an image each frame.
final class LivePixels {
    private(set) var data: UnsafeMutableRawPointer
    private(set) var width: Int
    private(set) var height: Int
    private(set) var generation = 0
    /// The generation the compositor last put on the screen.
    var shown = -1
    var opaque = false
    /// B, G, R, A bytes rather than R, G, B, A, as Metal's drawables have
    /// them; and rows top first rather than bottom first, as GL's.
    var bgra = false
    var topFirst = false

    init(width: Int, height: Int) {
        (self.width, self.height) = (width, height)
        data = .allocate(byteCount: max(width * height * 4, 4), alignment: 16)
    }

    deinit { data.deallocate() }

    /// Takes a frame of `width` by `height` from `pixels`.
    func update(from pixels: UnsafeRawPointer, width: Int, height: Int, opaque: Bool, bgra: Bool = false, topFirst: Bool = false) {
        if width != self.width || height != self.height {
            data.deallocate()
            (self.width, self.height) = (width, height)
            data = .allocate(byteCount: max(width * height * 4, 4), alignment: 16)
        }
        data.copyMemory(from: pixels, byteCount: width * height * 4)
        self.opaque = opaque
        self.bgra = bgra
        self.topFirst = topFirst
        generation &+= 1
    }
}

final class LayerState {
    /// kCAContentsFormatRGBA8Uint; the contents are drawn as RGBA whatever
    /// the format asked for.
    var contentsFormat = "RGBA8"
    /// A view can set the direction of its layer's sublayer coordinates.
    /// Standalone sublayers inherit the surrounding coordinate system.
    var viewSublayerGeometryFlipped: Bool?
    var bounds = CGRect.zero
    var position = CGPoint.zero
    var anchorPoint = CGPoint(x: 0.5, y: 0.5)
    var zPosition: CGFloat = 0
    var beginTime: Double = 0
    var timeOffset: Double = 0
    var speed: Float = 1
    var additionalTiming = AnimationTiming()
    var transform3D = CATransform3D.identity
    var sublayerTransform = CATransform3D.identity
    var hidden = false
    /// Whether the sublayers' y runs the other way from the layer's
    /// surroundings. A view decides for its own layer, whatever is set.
    var geometryFlipped = false
    var doubleSided = true
    /// CAAutoresizingMask, kept as set: layers here are not laid out by it.
    var explicitlySetKeys: Set<String> = []
    var autoresizingMask: UInt32 = 0
    var opacity: Float = 1
    var masksToBounds = false
    var cornerRadius: CGFloat = 0
    /// CACornerMask: all four corners.
    var maskedCorners: UInt = 0xf
    var borderWidth: CGFloat = 0
    var backgroundColor: CGRef?
    var borderColor: CGRef?
    var shadowColor: CGRef?
    var shadowOpacity: Float = 0
    var shadowOffset = CGSize(width: 0, height: -3)
    var shadowRadius: CGFloat = 3
    var contents: NSObject?
    /// A GL drawable's frames, shown in place of contents.
    var livePixels: LivePixels?
    /// GL frames shared as GPU buffers, which the compositor shows in
    /// place of live pixels.
    var sharedFrames: SharedFrames?
    var contentsScale: CGFloat = 1
    var contentsGravity = "resize"
    /// The part of the contents shown, in unit coordinates; kept, though
    /// the whole of the contents is drawn.
    var contentsRect = CGRect(x: 0, y: 0, width: 1, height: 1)
    /// The part of the contents that stretches, in unit coordinates; kept,
    /// though the contents are drawn scaled as a whole.
    var contentsCenter = CGRect(x: 0, y: 0, width: 1, height: 1)
    /// CALayerContentsScaling ("stretch", "repeat"); kept, as contents are
    /// stretched here.
    var contentsScaling = "stretch"
    /// Extended dynamic range, which the compositor doesn't show: kept.
    var dynamicRange = LayerDynamicRange()
    var contentsMaximumDesiredEDR: CGFloat = 1
    /// Private: the color the contents are multiplied by, and whether their
    /// alpha stands for every channel ("AAAA"), as template images are
    /// drawn: the color where the contents are opaque.
    var contentsMultiplyColor: CGRef?
    var contentsSwizzle = "RGBA"
    var name: String?
    var isOpaque = false
    var needsDisplayOnBoundsChange = false
    var allowsGroupOpacity = true
    var sublayers: [CALayer] = [] { didSet { sublayersArray = nil } }
    /// The array -sublayers returned, kept until the sublayers change: a
    /// caller asking for each child in turn, as SwiftUI does as it places
    /// them, then gets it at once.
    var sublayersArray: NSObject?
    /// Compositing's generation when what the layer draws last changed, and
    /// when where or whether it shows in its superlayer last did.
    var changedGeneration: UInt = 0
    var movedGeneration: UInt = 0
    /// The superlayer, which retains this layer; not retained.
    var superlayer: UnsafeMutableRawPointer?
    /// Not retained.
    var delegate: UnsafeMutableRawPointer?
    var mask: CALayer?
    var actions: NSObject?
    var style: NSObject?
    /// A blend mode's name (Lottie's track mattes use one); other filters are
    /// kept but not applied in drawing.
    var compositingFilter: NSObject?
    var allowsEdgeAntialiasing = false
    /// CAEdgeAntialiasingMask: all four edges.
    var edgeAntialiasingMask: UInt32 = 0xf
    var allowsGroupBlending = true
    var minificationFilter = "linear"
    var magnificationFilter = "linear"
    var filters: NSObject?
    var backgroundFilters: NSObject?
    var needsDisplay = false
    var needsLayout = true
    /// What -display drew, and the size it drew at.
    var backing: CGRef?
    var backingSize = CGSize.zero
    /// Whether the delegate has displayed the layer itself, through
    /// -displayLayer:.
    var displayedByDelegate = false
    /// Whether the layer has been drawn, after which changes to it animate.
    var rendered = false
    var values: [String: NSObject] = [:]
    var dynamicColors: [String: Owned] = [:]
    /// The animations running on the layer, in the order they were added.
    var animations: [(key: String, animation: CAAnimation)] = []
    var layoutManager: NSObject?
    var constraints: [CAConstraint] = []
    var needsLayoutOnGeometryChange = false
    var contentsCDRStrength: CGFloat = 0
    var contentsEDRStrength: CGFloat = 0

    deinit {
        for color in [backgroundColor, borderColor, shadowColor, backing, contentsMultiplyColor] { if let color { CG.release(color) } }
        for filters in [filters, backgroundFilters] { if let filters { ObjCRuntime.release(filters.objcObject) } }
    }

    var transform: CGAffineTransform {
        get { transform3D.affine }
        set { transform3D = CATransform3D(newValue) }
    }

    /// The frame in the superlayer: the bounds around the position, at the
    /// anchor point, through the transform.
    var frame: CGRect {
        get {
            let local = CGRect(x: -anchorPoint.x * bounds.width, y: -anchorPoint.y * bounds.height, width: bounds.width, height: bounds.height)
            let rect = transform.isIdentity ? local : transform.apply(local)
            return CGRect(x: rect.minX + position.x, y: rect.minY + position.y, width: rect.width, height: rect.height)
        }
        set {
            if transform.isIdentity {
                bounds.size = newValue.size
            } else {
                // The frame's box through the transform's inverse, as Core
                // Animation takes it: a frame of 526 by 13 under a quarter
                // turn makes bounds of 13 by 526.
                let t = transform
                let determinant = t.a * t.d - t.b * t.c
                if abs(determinant) > 1e-9 {
                    let width = (abs(t.d * newValue.width) + abs(t.c * newValue.height)) / abs(determinant)
                    let height = (abs(t.b * newValue.width) + abs(t.a * newValue.height)) / abs(determinant)
                    bounds.size = CGSize(width: width, height: height)
                }
            }
            position = CGPoint(x: newValue.minX + anchorPoint.x * newValue.width, y: newValue.minY + anchorPoint.y * newValue.height)
        }
    }

    /// From this layer's coordinates to its superlayer's, which applies
    /// its sublayer transform about its center to this one.
    func toSuperlayer(within superlayer: LayerState?) -> CGAffineTransform {
        let anchor = CGPoint(x: bounds.minX + anchorPoint.x * bounds.width, y: bounds.minY + anchorPoint.y * bounds.height)
        var result = CGAffineTransform(a: 1, b: 0, c: 0, d: 1, tx: -anchor.x, ty: -anchor.y)
            .concatenating(transform)
            .concatenating(CGAffineTransform(a: 1, b: 0, c: 0, d: 1, tx: position.x, ty: position.y))
        if let superlayer, !superlayer.sublayerTransform.affine.isIdentity {
            let center = CGPoint(x: superlayer.bounds.midX, y: superlayer.bounds.midY)
            result = result.concatenating(CGAffineTransform(a: 1, b: 0, c: 0, d: 1, tx: -center.x, ty: -center.y))
                .concatenating(superlayer.sublayerTransform.affine)
                .concatenating(CGAffineTransform(a: 1, b: 0, c: 0, d: 1, tx: center.x, ty: center.y))
        }
        return result
    }

    /// Expresses the model transform in the compositor's top-left coordinates.
    /// Reflecting both sides maps the geometry while keeping layers' contents upright.
    func displayTransform(within parent: LayerState, parentFlipped: Bool) -> CGAffineTransform {
        let transform = toSuperlayer(within: parent)
        guard !parentFlipped else { return transform }
        return boundsFlip.concatenating(transform).concatenating(parent.boundsFlip)
    }

    /// Whether the sublayers' y runs down the screen, in a layer whose own
    /// does if `inherited`.
    func flipsSublayers(inherited: Bool) -> Bool { viewSublayerGeometryFlipped ?? (inherited != geometryFlipped) }

    private var boundsFlip: CGAffineTransform {
        CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: bounds.minY + bounds.maxY)
    }

    /// From this layer's coordinates to its superlayer's, reflected in its
    /// bounds if its geometry is flipped.
    var toSuperlayer: CGAffineTransform {
        let transform = toSuperlayer(within: superlayer.map(CALayer.state(of:)))
        return geometryFlipped && viewSublayerGeometryFlipped == nil ? boundsFlip.concatenating(transform) : transform
    }

    static func setColor(_ slot: inout CGRef?, _ color: CGRef?) {
        let retained = ObjCRuntime.retain(color)
        if let old = slot { CG.release(old) }
        slot = retained
    }

    /// A copy to present, with the colors and backing retained again.
    func copy() -> LayerState {
        let copy = LayerState()
        copy.viewSublayerGeometryFlipped = viewSublayerGeometryFlipped
        copy.needsLayoutOnGeometryChange = needsLayoutOnGeometryChange
        (copy.contentsCDRStrength, copy.contentsEDRStrength) = (contentsCDRStrength, contentsEDRStrength)
        (copy.bounds, copy.position, copy.anchorPoint, copy.zPosition) = (bounds, position, anchorPoint, zPosition)
        (copy.transform3D, copy.sublayerTransform, copy.hidden, copy.opacity) = (transform3D, sublayerTransform, hidden, opacity)
        copy.doubleSided = doubleSided
        (copy.geometryFlipped, copy.autoresizingMask) = (geometryFlipped, autoresizingMask)
        copy.explicitlySetKeys = explicitlySetKeys
        (copy.beginTime, copy.timeOffset, copy.speed) = (beginTime, timeOffset, speed)
        copy.additionalTiming = additionalTiming
        (copy.masksToBounds, copy.cornerRadius, copy.maskedCorners, copy.borderWidth) = (masksToBounds, cornerRadius, maskedCorners, borderWidth)
        LayerState.setColor(&copy.backgroundColor, backgroundColor)
        LayerState.setColor(&copy.borderColor, borderColor)
        LayerState.setColor(&copy.shadowColor, shadowColor)
        LayerState.setColor(&copy.backing, backing)
        (copy.shadowOpacity, copy.shadowOffset, copy.shadowRadius) = (shadowOpacity, shadowOffset, shadowRadius)
        (copy.contents, copy.contentsScale, copy.contentsGravity) = (contents, contentsScale, contentsGravity)
        copy.contentsRect = contentsRect
        LayerState.setColor(&copy.contentsMultiplyColor, contentsMultiplyColor)
        copy.contentsSwizzle = contentsSwizzle
        copy.livePixels = livePixels
        copy.sharedFrames = sharedFrames
        copy.dynamicColors = dynamicColors
        (copy.isOpaque, copy.sublayers, copy.superlayer, copy.delegate, copy.mask) = (isOpaque, sublayers, superlayer, delegate, mask)
        (copy.backingSize, copy.displayedByDelegate, copy.allowsGroupOpacity) = (backingSize, displayedByDelegate, allowsGroupOpacity)
        return copy
    }
}

@ObjCClass("CALayer")
open class CALayer: NSObject, CAMediaTimingProtocol {
    /// The model values.
    var state = LayerState()

    /// The layer at `object`: its Swift object.
    static func wrap(_ object: UnsafeMutableRawPointer) -> CALayer { CALayer.objCInstance(object, ownership: .retain) }

    /// The model values of the layer at `object`.
    static func state(of object: UnsafeMutableRawPointer) -> LayerState { wrap(object).state }

    @ObjCClassMethod("layer")
    static func layer(_ cls: ObjCClass) -> NSObject { cls.object.allocated().initialized() }

    @ObjCClassMethod("layerWithRemoteClientId:")
    static func layer(_ cls: ObjCClass, remoteClientId: UInt32) -> CALayer {
        guard let object = ContextRegistry.remote.context(remoteClientId) else { return CALayer() }
        let candidate = NSObject(objcObject: object, ownership: .adopt)
        guard ObjCRuntime.isKind(object, of: CARemoteLayerClient.objCClass.pointer) else { return CALayer() }
        let client = candidate.unsafeCast(to: CARemoteLayerClient.self)
        return client.root.map { CALayer(layer: $0) } ?? CALayer()
    }

    @ObjCMethod("init")
    public required override init() {
        super.init()
        state.borderColor = CG.colorCreateGenericGray(0, 1)
    }

    /// A copy of the model layer, as -presentationLayer's starting point.
    @ObjCMethod("initWithLayer:")
    public required init(layer: CALayer) {
        let copy = layer.state.copy()
        copy.sublayers = []
        copy.superlayer = nil
        state = copy
        super.init()
    }

    deinit {
        // Presentation snapshots share the model's children. Only the
        // actual parent may detach them when its layer is released.
        for sublayer in state.sublayers where sublayer.state.superlayer == objcObject {
            sublayer.state.superlayer = nil
        }
        if let mask = state.mask, mask.state.superlayer == objcObject { mask.state.superlayer = nil }
        Presentation.forget(objcObject)
        PresentationModifiers.forget(objcObject)
    }

    /// The layer as it presents now: a copy with its animations applied.
    @ObjCMethod("presentationLayer")
    func presentationLayer() -> CALayer? {
        guard !state.animations.isEmpty else { return self }
        let presented = CALayer()
        presented.state = Presentation.state(of: self)
        return presented
    }

    @ObjCMethod("modelLayer") func modelLayer() -> CALayer { self }

    // MARK: Geometry

    @ObjCMethod("bounds") func bounds() -> CGRect { state.bounds }

    @ObjCMethod("setBounds:")
    func setBounds(_ bounds: CGRect) {
        let state = state
        let previous = state.bounds.size
        change("bounds") {
            if state.bounds.size != bounds.size {
                state.needsLayout = true
                if state.needsDisplayOnBoundsChange { state.needsDisplay = true }
            } else if state.needsLayoutOnGeometryChange, state.bounds != bounds {
                state.needsLayout = true
            }
            state.bounds = bounds
        }
        if previous != bounds.size { resizeSublayers(withOldSize: previous) }
    }

    @ObjCMethod("resizeSublayersWithOldSize:")
    func resizeSublayers(withOldSize size: CGSize) {
        for child in state.sublayers { child.resize(withOldSuperlayerSize: size) }
    }

    @ObjCMethod("resizeWithOldSuperlayerSize:")
    func resize(withOldSuperlayerSize size: CGSize) {
        guard let parent = state.superlayer else { return }
        let parentSize = CALayer.wrap(parent).state.bounds.size
        let frame = state.frame
        let mask = state.autoresizingMask
        let x = autoresizedAxis(origin: frame.origin.x, extent: frame.size.width, oldSize: size.width, newSize: parentSize.width, mask: mask & 7)
        let y = autoresizedAxis(origin: frame.origin.y, extent: frame.size.height, oldSize: size.height, newSize: parentSize.height, mask: mask >> 3 & 7)
        setFrame(CGRect(origin: CGPoint(x: x.origin, y: y.origin), size: CGSize(width: x.extent, height: y.extent)))
    }

    @ObjCClassMethod("cornerCurveExpansionFactor:")
    static func cornerCurveExpansionFactor(_ curve: String?) -> CGFloat {
        CGFloat(QuartzCorePrivate.cornerCurveExpansionFactor(curve ?? ""))
    }

    @ObjCMethod("shouldArchiveValueForKey:")
    func shouldArchiveValue(forKey key: String) -> Bool { state.explicitlySetKeys.contains(key) }

    @ObjCMethod("position") func position() -> CGPoint { state.position }
    @ObjCMethod("setPosition:")
    func setPosition(_ position: CGPoint) {
        change("position", moves: true) {
            if state.needsLayoutOnGeometryChange, state.position != position { state.needsLayout = true }
            state.position = position
        }
    }
    @ObjCMethod("anchorPoint") func anchorPoint() -> CGPoint { state.anchorPoint }
    @ObjCMethod("setAnchorPoint:")
    func setAnchorPoint(_ point: CGPoint) {
        change("anchorPoint", moves: true) {
            if state.needsLayoutOnGeometryChange, state.anchorPoint != point { state.needsLayout = true }
            state.anchorPoint = point
        }
    }
    @ObjCMethod("zPosition") func zPosition() -> CGFloat { state.zPosition }
    @ObjCMethod("setZPosition:") func setZPosition(_ z: CGFloat) { change("zPosition", moves: true) { state.zPosition = z } }
    @ObjCMethod("frame") func frame() -> CGRect { state.frame }

    /// The bounds and position the frame makes, each changing as a property.
    @ObjCMethod("setFrame:")
    func setFrame(_ frame: CGRect) {
        let state = state
        let model = LayerState()
        (model.bounds, model.position, model.anchorPoint, model.transform3D) = (state.bounds, state.position, state.anchorPoint, state.transform3D)
        model.frame = frame
        // Subclasses and key-value observers see the geometry setters made
        // by a frame change, just as when they are called directly.
        if model.position != state.position { sendSetPosition(model.position) }
        if model.bounds != state.bounds { sendSetBounds(model.bounds) }
    }

    @ObjCMethod("transform") func transform() -> CATransform3D { state.transform3D }
    @ObjCMethod("setTransform:")
    func setTransform(_ transform: CATransform3D) {
        change("transform", moves: true) {
            if state.needsLayoutOnGeometryChange, !CATransform3DEqualToTransform(state.transform3D, transform) { state.needsLayout = true }
            state.transform3D = transform
        }
    }
    @ObjCMethod("affineTransform") func affineTransform() -> CGAffineTransform { state.transform }
    @ObjCMethod("setAffineTransform:")
    func setAffineTransform(_ transform: CGAffineTransform) {
        change("transform", moves: true) {
            if state.needsLayoutOnGeometryChange,
               !CATransform3DEqualToTransform(state.transform3D, CATransform3D(transform)) {
                state.needsLayout = true
            }
            state.transform = transform
        }
    }
    @ObjCMethod("sublayerTransform") func sublayerTransform() -> CATransform3D { state.sublayerTransform }
    @ObjCMethod("setSublayerTransform:")
    func setSublayerTransform(_ transform: CATransform3D) { change("sublayerTransform") { state.sublayerTransform = transform } }

    @ObjCMethod("_perrySetViewSublayerGeometryFlipped:")
    func setViewSublayerGeometryFlipped(_ flipped: Bool) {
        changed { state.viewSublayerGeometryFlipped = flipped }
    }

    @ObjCMethod("_perryClearViewSublayerGeometry")
    func clearViewSublayerGeometry() {
        changed { state.viewSublayerGeometryFlipped = nil }
    }

    // MARK: Appearance

    @ObjCMethod("isHidden") func isHidden() -> Bool { state.hidden }
    @ObjCMethod("setHidden:") func setHidden(_ hidden: Bool) { change("hidden", moves: true) { state.hidden = hidden } }
    @ObjCMethod("autoresizingMask") func autoresizingMask() -> UInt32 { state.autoresizingMask }
    @ObjCMethod("setAutoresizingMask:") func setAutoresizingMask(_ mask: UInt32) { state.autoresizingMask = mask }
    @ObjCMethod("isDoubleSided") func isDoubleSided() -> Bool { state.doubleSided }
    @ObjCMethod("setDoubleSided:") func setDoubleSided(_ flag: Bool) { change("doubleSided") { state.doubleSided = flag } }

    /// Follow the same inherited orientation as the display list. A view
    /// establishes an absolute direction, independent of its ancestors.
    @ObjCMethod("contentsAreFlipped")
    func contentsAreFlipped() -> Bool {
        var flipped = false
        var current: LayerState? = state
        while let layer = current {
            flipped = layer.flipsSublayers(inherited: false) != flipped
            if layer.viewSublayerGeometryFlipped != nil { break }
            current = layer.superlayer.map(CALayer.state(of:))
        }
        return flipped
    }

    @ObjCMethod("isGeometryFlipped") func isGeometryFlipped() -> Bool { state.geometryFlipped }
    @ObjCMethod("setGeometryFlipped:") func setGeometryFlipped(_ flipped: Bool) { change("geometryFlipped") { state.geometryFlipped = flipped } }
    @ObjCMethod("opacity") func opacity() -> Float { state.opacity }
    @ObjCMethod("setOpacity:") func setOpacity(_ opacity: Float) { change("opacity", moves: true) { state.opacity = opacity } }
    @ObjCMethod("masksToBounds") func masksToBounds() -> Bool { state.masksToBounds }
    @ObjCMethod("setMasksToBounds:") func setMasksToBounds(_ masks: Bool) { changed { state.masksToBounds = masks } }
    @ObjCMethod("cornerRadius") func cornerRadius() -> CGFloat { state.cornerRadius }
    @ObjCMethod("setCornerRadius:") func setCornerRadius(_ radius: CGFloat) { change("cornerRadius") { state.cornerRadius = radius } }
    @ObjCMethod("maskedCorners") func maskedCorners() -> UInt { state.maskedCorners }
    @ObjCMethod("setMaskedCorners:") func setMaskedCorners(_ corners: UInt) { changed { state.maskedCorners = corners } }
    @ObjCMethod("cornerCurve") func cornerCurve() -> String { state.values["cornerCurve"]?.stringValue ?? "circular" }
    @ObjCMethod("setCornerCurve:") func setCornerCurve(_ curve: NSObject?) { state.values["cornerCurve"] = curve }
    @ObjCMethod("borderWidth") func borderWidth() -> CGFloat { state.borderWidth }
    @ObjCMethod("setBorderWidth:") func setBorderWidth(_ width: CGFloat) { change("borderWidth") { state.borderWidth = width } }
    @ObjCMethod("backgroundColor", types: "^{CGColor=}16@0:8") func backgroundColor() -> UnsafeMutableRawPointer? { state.backgroundColor }
    @ObjCMethod("setBackgroundColor:", types: "v24@0:8^{CGColor=}16")
    func setBackgroundColor(_ color: UnsafeMutableRawPointer?) { change("backgroundColor") { LayerState.setColor(&state.backgroundColor, color) } }
    @ObjCMethod("borderColor", types: "^{CGColor=}16@0:8") func borderColor() -> UnsafeMutableRawPointer? { state.borderColor }
    @ObjCMethod("setBorderColor:", types: "v24@0:8^{CGColor=}16")
    func setBorderColor(_ color: UnsafeMutableRawPointer?) { change("borderColor") { LayerState.setColor(&state.borderColor, color) } }
    @ObjCMethod("shadowColor", types: "^{CGColor=}16@0:8") func shadowColor() -> UnsafeMutableRawPointer? { state.shadowColor }
    @ObjCMethod("setShadowColor:", types: "v24@0:8^{CGColor=}16")
    func setShadowColor(_ color: UnsafeMutableRawPointer?) { change("shadowColor") { LayerState.setColor(&state.shadowColor, color) } }
    @ObjCMethod("shadowOpacity") func shadowOpacity() -> Float { state.shadowOpacity }
    @ObjCMethod("setShadowOpacity:") func setShadowOpacity(_ opacity: Float) { change("shadowOpacity") { state.shadowOpacity = opacity } }
    @ObjCMethod("shadowOffset") func shadowOffset() -> CGSize { state.shadowOffset }
    @ObjCMethod("setShadowOffset:") func setShadowOffset(_ offset: CGSize) { change("shadowOffset") { state.shadowOffset = offset } }
    @ObjCMethod("shadowRadius") func shadowRadius() -> CGFloat { state.shadowRadius }
    @ObjCMethod("setShadowRadius:") func setShadowRadius(_ radius: CGFloat) { change("shadowRadius") { state.shadowRadius = radius } }
    @ObjCMethod("shadowPath") func shadowPath() -> UnsafeMutableRawPointer? { nil }
    @ObjCMethod("setShadowPath:") func setShadowPath(_ path: UnsafeMutableRawPointer?) {}
    @ObjCMethod("contents") func contents() -> NSObject? { state.contents }
    @ObjCMethod("setContents:") func setContents(_ contents: NSObject?) { change("contents") { state.contents = contents } }

    /// Perry's: shows a GL frame, RGBA rows bottom first, without making an
    /// image; nil pixels go back to the contents.
    @ObjCMethod("_perrySetPixels:width:height:opaque:")
    func setPixels(_ pixels: UnsafeRawPointer?, width: Int, height: Int, opaque: Bool) {
        setPixels(pixels, width: width, height: height, opaque: opaque, layout: 0)
    }

    /// Perry's: the same with their layout, the sum of 1 for B, G, R, A
    /// bytes and 2 for rows top first; Metal's drawables are 3, and shown
    /// without converting them.
    @ObjCMethod("_perrySetPixels:width:height:opaque:layout:")
    func setPixels(_ pixels: UnsafeRawPointer?, width: Int, height: Int, opaque: Bool, layout: Int) {
        guard let pixels, width > 0, height > 0 else {
            changed { state.livePixels = nil }
            return
        }
        let live = state.livePixels ?? LivePixels(width: width, height: height)
        live.update(from: pixels, width: width, height: height, opaque: opaque, bgra: layout & 1 != 0, topFirst: layout & 2 != 0)
        changed { state.livePixels = live }
    }
    /// Perry's: the dma-bufs GL frames will be shared in, as `count`
    /// records of seven 64-bit values (fd, width, height, stride, offset,
    /// fourcc, modifier), whose fds are duplicated; nil goes back to live
    /// pixels and contents.
    @ObjCMethod("_perrySetSharedBuffers:count:")
    func setSharedBuffers(_ records: UnsafeRawPointer?, count: Int) {
        setSharedBuffers(records, count: count, topFirst: false)
    }

    /// As -_perrySetSharedBuffers:count:, for frames whose rows are top
    /// first (Metal's) or bottom first (GL's).
    func setSharedBuffers(_ records: UnsafeRawPointer?, count: Int, topFirst: Bool) {
        let frames = records.flatMap { count > 0 ? SharedFrames(records: $0, count: count, topFirst: topFirst) : nil }
        changed {
            state.sharedFrames = frames
            if frames != nil { state.livePixels = nil }
        }
    }

    /// Perry's: the shared buffer at `slot` is getting a new frame, to
    /// show once `fence` signals (a sync file descriptor, taken over; -1
    /// when the frame is already finished).
    @ObjCMethod("_perryPublishSharedSlot:opaque:fence:")
    func publishSharedSlot(_ slot: Int, opaque: Bool, fence: Int) {
        guard let frames = state.sharedFrames else {
            if fence >= 0 { close(Int32(fence)) }
            return
        }
        frames.publish(slot, opaque: opaque, fence: Int32(fence))
        changed {}
    }

    /// Perry's: the shared buffers in use, which are not to be drawn
    /// into, as a mask of their indexes; -1 when the compositor can't
    /// import them (or there are none).
    @ObjCMethod("_perrySharedSlotsInUse")
    func sharedSlotsInUse() -> Int { state.sharedFrames?.slotsInUse ?? -1 }

    /// Perry's: whether the compositor has shown the last GL frame, so a
    /// newer one would be seen; true without one.
    @ObjCMethod("_perryPixelsShown")
    func pixelsShown() -> Bool { state.livePixels.map { $0.shown == $0.generation } ?? true }
    @ObjCMethod("contentsScale") func contentsScale() -> CGFloat { state.contentsScale }
    @ObjCMethod("setContentsScale:") func setContentsScale(_ scale: CGFloat) { change("contentsScale") { state.contentsScale = scale } }
    @ObjCMethod("contentsGravity") func contentsGravity() -> String { state.contentsGravity }
    @ObjCMethod("setContentsGravity:") func setContentsGravity(_ gravity: String) { changed { state.contentsGravity = gravity } }
    @ObjCMethod("contentsRect") func contentsRect() -> CGRect { state.contentsRect }
    @ObjCMethod("setContentsRect:") func setContentsRect(_ rect: CGRect) { changed { state.contentsRect = rect } }
    @ObjCMethod("contentsCenter") func contentsCenter() -> CGRect { state.contentsCenter }
    @ObjCMethod("setContentsCenter:") func setContentsCenter(_ rect: CGRect) { changed { state.contentsCenter = rect } }
    @ObjCMethod("contentsScaling") func contentsScaling() -> String { state.contentsScaling }
    @ObjCMethod("setContentsScaling:") func setContentsScaling(_ scaling: String) { state.contentsScaling = scaling }
    @ObjCMethod("wantsExtendedDynamicRangeContent") func wantsExtendedDynamicRangeContent() -> Bool { state.dynamicRange.wantsExtendedContent }
    @ObjCMethod("setWantsExtendedDynamicRangeContent:") func setWantsExtendedDynamicRangeContent(_ wants: Bool) {
        state.dynamicRange.wantsExtendedContent = wants
    }
    @ObjCMethod("contentsMaximumDesiredEDR") func contentsMaximumDesiredEDR() -> CGFloat { state.contentsMaximumDesiredEDR }
    @ObjCMethod("setContentsMaximumDesiredEDR:") func setContentsMaximumDesiredEDR(_ edr: CGFloat) { state.contentsMaximumDesiredEDR = edr }
    @ObjCMethod("contentsCDRStrength")
    final func contentsCDRStrength() -> CGFloat { state.contentsCDRStrength }
    @ObjCMethod("setContentsCDRStrength:")
    final func setContentsCDRStrength(_ strength: CGFloat) { changed { state.contentsCDRStrength = strength } }

    @ObjCMethod("contentsEDRStrength")
    final func contentsEDRStrength() -> CGFloat { state.contentsEDRStrength }
    @ObjCMethod("setContentsEDRStrength:")
    final func setContentsEDRStrength(_ strength: CGFloat) { changed { state.contentsEDRStrength = strength } }

    @ObjCMethod("preferredDynamicRange") final func preferredDynamicRange() -> String { state.dynamicRange.preferredRange }
    @ObjCMethod("setPreferredDynamicRange:")
    final func setPreferredDynamicRange(_ range: String?) {
        state.dynamicRange.preferredRange = range ?? "standard"
    }
    @ObjCMethod("toneMapMode") func toneMapMode() -> String { state.dynamicRange.toneMapMode }
    @ObjCMethod("setToneMapMode:") func setToneMapMode(_ mode: String?) { state.dynamicRange.toneMapMode = mode ?? "automatic" }
    @ObjCMethod("contentsHeadroom") func contentsHeadroom() -> CGFloat { CGFloat(state.dynamicRange.headroom) }
    @ObjCMethod("setContentsHeadroom:") func setContentsHeadroom(_ value: CGFloat) { state.dynamicRange.headroom = Double(value) }
    @ObjCMethod("name") func name() -> String? { state.name }
    @ObjCMethod("setName:") func setName(_ name: String?) { state.name = name }
    @ObjCMethod("isOpaque") func isOpaque() -> Bool { state.isOpaque }
    @ObjCMethod("setOpaque:") func setOpaque(_ opaque: Bool) { state.isOpaque = opaque }
    @ObjCMethod("mask") func mask() -> CALayer? { state.mask }
    /// The mask's superlayer is the layer it masks, as Core Animation's:
    /// it is laid out with the layer and takes its time from it.
    @ObjCMethod("setMask:")
    func setMask(_ mask: CALayer?) {
        changed {
            if let old = state.mask, old.state.superlayer == objcObject { old.state.superlayer = nil }
            state.mask = mask
            mask?.state.superlayer = objcObject
        }
    }
    @ObjCMethod("needsDisplayOnBoundsChange") func needsDisplayOnBoundsChange() -> Bool { state.needsDisplayOnBoundsChange }
    @ObjCMethod("setNeedsDisplayOnBoundsChange:") func setNeedsDisplayOnBoundsChange(_ needs: Bool) { state.needsDisplayOnBoundsChange = needs }
    @ObjCMethod("allowsGroupOpacity") func allowsGroupOpacity() -> Bool { state.allowsGroupOpacity }
    @ObjCMethod("setAllowsGroupOpacity:") func setAllowsGroupOpacity(_ allows: Bool) { state.allowsGroupOpacity = allows }
    @ObjCMethod("allowsGroupBlending") func allowsGroupBlending() -> Bool { state.allowsGroupBlending }
    @ObjCMethod("setAllowsGroupBlending:") func setAllowsGroupBlending(_ allows: Bool) { state.allowsGroupBlending = allows }
    @ObjCMethod("allowsEdgeAntialiasing") func allowsEdgeAntialiasing() -> Bool { state.allowsEdgeAntialiasing }
    @ObjCMethod("setAllowsEdgeAntialiasing:") func setAllowsEdgeAntialiasing(_ allows: Bool) { state.allowsEdgeAntialiasing = allows }
    @ObjCMethod("edgeAntialiasingMask") func edgeAntialiasingMask() -> UInt32 { state.edgeAntialiasingMask }
    @ObjCMethod("setEdgeAntialiasingMask:") func setEdgeAntialiasingMask(_ mask: UInt32) { state.edgeAntialiasingMask = mask }
    @ObjCMethod("minificationFilter") func minificationFilter() -> String { state.minificationFilter }
    @ObjCMethod("setMinificationFilter:") func setMinificationFilter(_ filter: String) { state.minificationFilter = filter }
    @ObjCMethod("magnificationFilter") func magnificationFilter() -> String { state.magnificationFilter }
    @ObjCMethod("setMagnificationFilter:") func setMagnificationFilter(_ filter: String) { state.magnificationFilter = filter }
    /// Whether the layer has been drawn.
    @ObjCMethod("hasBeenCommitted") func hasBeenCommitted() -> Bool { state.rendered }
    @ObjCMethod("shouldRasterize") func shouldRasterize() -> Bool { false }
    @ObjCMethod("setShouldRasterize:") func setShouldRasterize(_ rasterize: Bool) {}
    @ObjCMethod("rasterizationScale") func rasterizationScale() -> CGFloat { state.contentsScale }
    @ObjCMethod("setRasterizationScale:") func setRasterizationScale(_ scale: CGFloat) {}
    @ObjCMethod("contentsFormat") func contentsFormat() -> String { state.contentsFormat }
    @ObjCMethod("contentsMultiplyColor") func contentsMultiplyColor() -> UnsafeMutableRawPointer? { state.contentsMultiplyColor }
    @ObjCMethod("setContentsMultiplyColor:")
    func setContentsMultiplyColor(_ color: UnsafeMutableRawPointer?) {
        change("contentsMultiplyColor") { LayerState.setColor(&state.contentsMultiplyColor, color) }
    }
    @ObjCMethod("contentsSwizzle") func contentsSwizzle() -> String { state.contentsSwizzle }
    @ObjCMethod("setContentsSwizzle:")
    func setContentsSwizzle(_ swizzle: String?) { change("contentsSwizzle") { state.contentsSwizzle = swizzle ?? "RGBA" } }
    @ObjCMethod("setContentsFormat:") func setContentsFormat(_ format: String) { state.contentsFormat = format }
    @ObjCMethod("drawsAsynchronously") func drawsAsynchronously() -> Bool { false }
    @ObjCMethod("setDrawsAsynchronously:") func setDrawsAsynchronously(_ asynchronously: Bool) {}

    @ObjCMethod("delegate") func delegate() -> NSObject? { state.delegate.map { NSObject($0) } }
    @ObjCMethod("setDelegate:") func setDelegate(_ delegate: NSObject?) { state.delegate = delegate?.objcObject }
    @ObjCMethod("actions") func actions() -> NSObject? { state.actions }
    @ObjCMethod("setActions:") func setActions(_ actions: NSObject?) { state.actions = actions }
    @ObjCMethod("compositingFilter") func compositingFilter() -> NSObject? { state.compositingFilter }
    @ObjCMethod("setCompositingFilter:") func setCompositingFilter(_ filter: NSObject?) { changed { state.compositingFilter = filter } }
    @ObjCMethod("filters") func filters() -> NSObject? { state.filters }
    @ObjCMethod("setFilters:")
    func setFilters(_ filters: NSObject?) {
        let retained = ObjCRuntime.retain(filters?.objcObject)
        if let old = state.filters { ObjCRuntime.release(old.objcObject) }
        state.filters = retained.map { NSObject($0) }
        Compositing.changed(self)
    }
    @ObjCMethod("backgroundFilters") func backgroundFilters() -> NSObject? { state.backgroundFilters }
    @ObjCMethod("setBackgroundFilters:")
    func setBackgroundFilters(_ filters: NSObject?) {
        let retained = ObjCRuntime.retain(filters?.objcObject)
        if let old = state.backgroundFilters { ObjCRuntime.release(old.objcObject) }
        state.backgroundFilters = retained.map { NSObject($0) }
        Compositing.changed(self)
    }
    @ObjCMethod("style") func style() -> NSObject? { state.style }
    @ObjCMethod("setStyle:") func setStyle(_ style: NSObject?) { state.style = style }

    /// The animatable properties by name, boxed, and key-value coding's
    /// values for keys a layer does not define.
    @ObjCMethod("valueForKey:")
    func value(forKey key: String) -> NSObject? {
        if let value = AnimatedValue.model(of: self, key) { return value.boxed() }
        return state.values[key]
    }

    @ObjCMethod("valueForKeyPath:")
    func value(forKeyPath keyPath: String) -> NSObject? { value(forKey: keyPath) }

    @ObjCMethod("setValue:forKey:")
    func setValue(_ value: NSObject?, forKey key: String) {
        if let value, let unboxed = AnimatedValue(boxed: value, key: key) {
            change(key) { unboxed.apply(to: self, key: key) }
            return
        }
        state.values[key] = value
    }

    // MARK: Presentation modifiers (private), which SwiftUI sets values through

    @ObjCMethod("addPresentationModifier:")
    func addPresentationModifier(_ modifier: CAPresentationModifier) {
        PresentationModifiers.add(modifier.modifier, to: objcObject)
    }

    @ObjCMethod("removePresentationModifier:")
    func removePresentationModifier(_ modifier: CAPresentationModifier) {
        PresentationModifiers.remove(modifier.modifier, from: objcObject)
    }

    @ObjCMethod("setValue:forKeyPath:")
    func setValue(_ value: NSObject?, forKeyPath keyPath: String) { setValue(value, forKey: keyPath) }

    // MARK: Actions

    /// Changes an animatable property, running the action for it. One that
    /// `moves` the layer changes where or whether it shows, not what it draws.
    func change(_ key: String, moves: Bool = false, _ body: () -> Void) {
        state.explicitlySetKeys.insert(key)
        let old = Actions.wanted(for: self) ? AnimatedValue.model(of: self, key) : nil
        body()
        if let old { Actions.run(for: self, key: key, from: old) }
        if moves { Compositing.moved(self) } else { Compositing.changed(self) }
    }

    /// Changes a property that does not animate.
    func changed(_ body: () -> Void) {
        body()
        Compositing.changed(self)
    }

    /// The delegate's action, the layer's actions' or style's, then the
    /// default; nil for none.
    @ObjCMethod("actionForKey:")
    func action(forKey key: String) -> NSObject? {
        if let delegate = state.delegate, ActionKeys.responds(delegate, ActionKeys.actionForLayer),
           let action = NSObject(delegate).sendAction(for: self, forKeyString: ActionKeys.string(key)) {
            return action
        }
        if let action = state.actions?.sendObject(forKey: key) { return action }
        if let actions = state.style?.sendObject(forKey: "actions"), let action = actions.sendObject(forKey: key) { return action }
        return CALayer.defaultAction(forKey: key)
    }

    /// A basic animation of the key, for the transaction's duration and
    /// timing function, when it animates.
    @ObjCClassMethod("defaultActionForKey:")
    static func defaultAction(forKey key: String) -> NSObject? {
        guard AnimatedValue.animatable(key) else { return nil }
        let animation = CABasicAnimation()
        animation.setKeyPath(key)
        animation.state.duration = CATransaction.animationDuration()
        animation.state.timingFunction = CATransaction.animationTimingFunction()
            ?? CAMediaTimingFunction.named(LayerConstants.kCAMediaTimingFunctionDefault)
        return animation
    }

    @ObjCClassMethod("needsDisplayForKey:") static func needsDisplay(forKey key: String) -> Bool { false }

    // MARK: Animations

    /// A copy of the animation runs on the layer, from now unless it says
    /// when; one under the same key is replaced.
    @ObjCMethod("addAnimation:forKey:")
    func addAnimation(_ animation: CAAnimation?, forKey key: String?) {
        // A nil animation adds nothing, as on iOS.
        guard let animation else { return }
        let copy = animation.copied()
        // Begin times are in the layer's time space.
        if copy.state.beginTime == 0 { copy.state.beginTime = localNow.time }
        copy.state.added = Clock.now
        let key = key ?? "__perry.animation.\(copy.objcObject)"
        if let index = state.animations.firstIndex(where: { $0.key == key }) {
            let replaced = state.animations.remove(at: index).animation
            Presentation.stopped(replaced, on: self, finished: false)
        }
        state.animations.append((key, copy))
        CATransaction.added(copy)
        Presentation.track(self)
        Compositing.changed(self)
    }

    @ObjCMethod("removeAnimationForKey:")
    func removeAnimation(forKey key: String) {
        guard let index = state.animations.firstIndex(where: { $0.key == key }) else { return }
        let removed = state.animations.remove(at: index).animation
        Presentation.stopped(removed, on: self, finished: false)
        Compositing.changed(self)
    }

    @ObjCMethod("removeAllAnimations")
    func removeAllAnimations() {
        let removed = state.animations
        state.animations = []
        for entry in removed { Presentation.stopped(entry.animation, on: self, finished: false) }
        Compositing.changed(self)
    }

    @ObjCMethod("animationForKey:")
    func animation(forKey key: String) -> CAAnimation? { state.animations.first { $0.key == key }?.animation }

    /// What a view tree dump says of the layer beyond its frame: opacity,
    /// timing, a shape's path and colors, and its animations with their
    /// key paths.
    @ObjCMethod("_perryDebugDetails")
    func perryDebugDetails() -> String? {
        var text = ""
        // As presented: with its animations' values at this moment.
        let (state, shape) = Presentation.presented(self)
        if state.opacity != 1 { text += " opacity \(state.opacity)" }
        if let filter = state.compositingFilter { text += " filter \(CALayer.filterName(filter))" }
        if state.hidden != self.state.hidden { text += " presented hidden \(state.hidden)" }
        if state.speed != 1 || state.timeOffset != 0 { text += " speed \(state.speed) offset \(state.timeOffset)" }
        if !state.transform.isIdentity {
            let t = state.transform
            text += " transform [\(t.a), \(t.b), \(t.c), \(t.d), \(t.tx), \(t.ty)]"
        }
        if state.anchorPoint != CGPoint(x: 0.5, y: 0.5) { text += " anchor (\(state.anchorPoint.x), \(state.anchorPoint.y))" }
        if let shape {
            func components(_ color: CGRef) -> String {
                guard let c = CG.colorGetComponents(color) else { return "?" }
                return "(" + (0..<CG.colorGetNumberOfComponents(color)).map { "\((c[$0] * 100).rounded() / 100)" }.joined(separator: ", ") + ")"
            }
            if let path = shape.path {
                let box = CG.pathGetBoundingBox(path)
                text += " path in (\(box.minX.rounded()), \(box.minY.rounded()), \(box.width.rounded()), \(box.height.rounded()))"
            } else {
                text += " no path"
            }
            if let fill = shape.fillColor { text += " fill \(components(fill))" }
            if let stroke = shape.strokeColor { text += " stroke \(components(stroke)) \(shape.lineWidth)" }
        }
        func describe(_ animation: CAAnimation) -> String {
            let name = animation.is(CAAnimationGroup.self) ? "group" : animation.is(CAKeyframeAnimation.self) ? "keyframe" : "basic"
            let timing = animation.state
            var text = "\(name) \(animation.keyPath() ?? "-")"
            if name == "group" { text += " begin \(timing.beginTime) duration \(timing.duration) repeats \(timing.repeatCount)" }
            if name == "keyframe" {
                if animation.path() != nil { text += " along a path" }
                text += " times \(animation.keyTimes()?.as(NSArray.self)?.elements.map { $0.sendDoubleValue() } ?? []) \(animation.calculationMode())"
            }
            let children = timing.values["animations"]?.as(NSArray.self)?.elements.compactMap { $0.as(CAAnimation.self) } ?? []
            if !children.isEmpty { text += " [" + children.map(describe).joined(separator: "; ") + "]" }
            return text
        }
        if !self.state.animations.isEmpty {
            text += " animations {" + self.state.animations.map { describe($0.animation) }.joined(separator: " | ") + "}"
        }
        return text
    }

    @ObjCMethod("animationKeys")
    func animationKeys() -> NSObject? {
        let keys = state.animations.map(\.key).filter { !$0.hasPrefix("__perry.") }
        return keys.isEmpty ? nil : NSMutableArray.of(keys.map { NSObject($0.objCReturnValue()!) })
    }

    // MARK: The layer tree

    @ObjCMethod("superlayer") func superlayer() -> CALayer? { state.superlayer.map(CALayer.wrap) }

    /// nil when there are none, as Core Animation's.
    @ObjCMethod("sublayers")
    func sublayers() -> NSObject? {
        let state = state
        guard !state.sublayers.isEmpty else { return nil }
        if let array = state.sublayersArray { return array }
        let array = NSMutableArray.of(state.sublayers)
        state.sublayersArray = array
        return array
    }

    /// How many sublayers there are, and one of them, without making the
    /// array: SwiftUI's subview placement asks these for each child.
    @ObjCMethod("_perrySublayerCount") func perrySublayerCount() -> Int { state.sublayers.count }
    @ObjCMethod("_perrySublayerAtIndex:")
    func perrySublayer(at index: Int) -> CALayer? {
        let sublayers = state.sublayers
        return sublayers.indices.contains(index) ? sublayers[index] : nil
    }

    @ObjCMethod("setSublayers:")
    func setSublayers(_ sublayers: NSArray?) {
        for sublayer in state.sublayers {
            CATransaction.keepRemoved(sublayer)
            sublayer.state.superlayer = nil
        }
        state.sublayers = []
        Compositing.changed(self)
        for sublayer in sublayers?.elements ?? [] { addSublayer(sublayer.unsafeCast(to: CALayer.self)) }
    }

    @ObjCMethod("addSublayer:")
    func addSublayer(_ layer: CALayer?) {
        guard let layer else { return }
        insert(layer, at: state.sublayers.count)
    }

    @ObjCMethod("insertSublayer:atIndex:")
    func insertSublayer(_ layer: CALayer, at index: UInt32) { insert(layer, at: Int(index)) }

    @ObjCMethod("insertSublayer:below:")
    func insertSublayer(_ layer: CALayer, below sibling: CALayer?) {
        insert(layer, at: sibling.flatMap(index(of:)) ?? 0)
    }

    @ObjCMethod("insertSublayer:above:")
    func insertSublayer(_ layer: CALayer, above sibling: CALayer?) {
        insert(layer, at: sibling.flatMap(index(of:)).map { $0 + 1 } ?? state.sublayers.count)
    }

    @ObjCMethod("replaceSublayer:with:")
    func replaceSublayer(_ old: CALayer, with new: CALayer) {
        guard let index = index(of: old) else { return }
        old.removeFromSuperlayer()
        insert(new, at: index)
    }

    @ObjCMethod("removeFromSuperlayer")
    func removeFromSuperlayer() {
        guard let superlayer = state.superlayer else { return }
        let retained = self
        CATransaction.keepRemoved(self)
        let parent = CALayer.state(of: superlayer)
        parent.sublayers.removeAll { $0.objcObject == objcObject }
        if parent.mask?.objcObject == objcObject { parent.mask = nil }
        retained.state.superlayer = nil
        retained.state.rendered = false
        Compositing.changed(CALayer.wrap(superlayer))
    }

    /// Adds or moves `layer` to `index` among the sublayers.
    func insert(_ layer: CALayer, at index: Int) {
        guard layer.objcObject != objcObject else { return }
        let retained = layer
        var index = index
        // Moving within the same layer: the index counts the layer itself.
        if retained.state.superlayer == objcObject, let current = self.index(of: layer), current < index { index -= 1 }
        if let old = retained.state.superlayer {
            CALayer.state(of: old).sublayers.removeAll { $0.objcObject == layer.objcObject }
            if old != objcObject { Compositing.changed(CALayer.wrap(old)) }
        }
        if state.layoutManager != nil { state.needsLayout = true }
        state.sublayers.insert(retained, at: min(max(index, 0), state.sublayers.count))
        retained.state.superlayer = objcObject
        Compositing.changed(self)
    }

    func index(of layer: CALayer) -> Int? { state.sublayers.firstIndex { $0.objcObject == layer.objcObject } }

    // MARK: Coordinates

    /// From this layer's coordinates to the root's.
    var toRoot: CGAffineTransform {
        var transform = CGAffineTransform.identity
        var current: UnsafeMutableRawPointer? = objcObject
        while let layer = current {
            let state = CALayer.state(of: layer)
            guard state.superlayer != nil else { break }
            transform = transform.concatenating(state.toSuperlayer)
            current = state.superlayer
        }
        return transform
    }

    @ObjCMethod("convertPoint:toLayer:")
    func convert(_ point: CGPoint, to layer: CALayer?) -> CGPoint {
        let root = toRoot.apply(point)
        return layer.map { $0.toRoot.inverted.apply(root) } ?? root
    }

    @ObjCMethod("convertPoint:fromLayer:")
    func convert(_ point: CGPoint, from layer: CALayer?) -> CGPoint {
        toRoot.inverted.apply(layer.map { $0.toRoot.apply(point) } ?? point)
    }

    // MARK: Media timing

    @ObjCMethod("beginTime") func beginTime() -> Double { state.beginTime }
    @ObjCMethod("setBeginTime:") func setBeginTime(_ time: Double) { state.beginTime = time }
    @ObjCMethod("timeOffset") func timeOffset() -> Double { state.timeOffset }
    @ObjCMethod("setTimeOffset:") func setTimeOffset(_ offset: Double) { changed { state.timeOffset = offset } }
    @ObjCMethod("speed") func speed() -> Float { state.speed }
    @ObjCMethod("setSpeed:") func setSpeed(_ speed: Float) { changed { state.speed = speed } }

    @ObjCMethod("duration") func duration() -> Double { state.additionalTiming.duration }
    @ObjCMethod("setDuration:") func setDuration(_ duration: Double) { state.additionalTiming.duration = duration }
    @ObjCMethod("repeatCount") func repeatCount() -> Float { state.additionalTiming.repeatCount }
    @ObjCMethod("setRepeatCount:") func setRepeatCount(_ count: Float) { state.additionalTiming.repeatCount = count }
    @ObjCMethod("repeatDuration") func repeatDuration() -> Double { state.additionalTiming.repeatDuration }
    @ObjCMethod("setRepeatDuration:") func setRepeatDuration(_ duration: Double) { state.additionalTiming.repeatDuration = duration }
    @ObjCMethod("autoreverses") func autoreverses() -> Bool { state.additionalTiming.autoreverses }
    @ObjCMethod("setAutoreverses:") func setAutoreverses(_ value: Bool) { state.additionalTiming.autoreverses = value }
    @ObjCMethod("fillMode") func fillMode() -> String { state.additionalTiming.fillMode }
    @ObjCMethod("setFillMode:") func setFillMode(_ mode: String?) { state.additionalTiming.fillMode = mode ?? "removed" }

    /// The current media time in this layer's time space, and how fast it
    /// runs against the clock: the clock's own time at rate 1 unless the
    /// layer or one above it has a begin time, speed or offset, as a
    /// stopped layer scrubbed by its time offset has.
    var localNow: (time: Double, rate: Double) {
        var layers: [LayerState] = []
        var plain = true
        var next: LayerState? = state
        while let layer = next {
            layers.append(layer)
            if layer.speed != 1 || layer.timeOffset != 0 || layer.beginTime != 0 { plain = false }
            next = layer.superlayer.map { CALayer.state(of: $0) }
        }
        let now = Clock.now
        guard !plain else { return (now, 1) }
        return layers.reversed().reduce((now, 1)) { time, layer in
            ((time.0 - layer.beginTime) * Double(layer.speed) + layer.timeOffset, time.1 * Double(layer.speed))
        }
    }

    /// The layers from this one up to the root.
    private var ancestry: [CALayer] {
        var layers = [self]
        while let parent = layers[layers.count - 1].superlayer() { layers.append(parent) }
        return layers
    }

    /// A time of the root's time space in this layer's: each layer's local
    /// time is its parent's from its begin time, at its speed, plus its
    /// offset.
    private func localTime(ofRoot time: Double) -> Double {
        ancestry.reversed().reduce(time) { time, layer in
            (time - layer.state.beginTime) * Double(layer.state.speed) + layer.state.timeOffset
        }
    }

    /// The reverse; a stopped layer (speed 0) has no one answer, and gives
    /// its begin time.
    private func rootTime(ofLocal time: Double) -> Double {
        ancestry.reduce(time) { time, layer in
            let speed = Double(layer.state.speed)
            return speed == 0 ? layer.state.beginTime : (time - layer.state.timeOffset) / speed + layer.state.beginTime
        }
    }

    @ObjCMethod("convertTime:fromLayer:")
    func convert(time: Double, from layer: CALayer?) -> Double {
        localTime(ofRoot: layer.map { $0.rootTime(ofLocal: time) } ?? time)
    }

    @ObjCMethod("convertTime:toLayer:")
    func convert(time: Double, to layer: CALayer?) -> Double {
        let root = rootTime(ofLocal: time)
        return layer.map { $0.localTime(ofRoot: root) } ?? root
    }

    // Only the nearest scroll layer defines this layer's visible region.
    @ObjCMethod("visibleRect")
    func visibleRect() -> CGRect {
        var current: CALayer? = self
        while let layer = current {
            if layer.as(CAScrollLayer.self) != nil {
                if layer.objcObject == objcObject { return bounds() }
                let overlap = bounds().intersection(convert(layer.bounds(), from: layer))
                if overlap.width <= 0 || overlap.height <= 0 {
                    return CGRect(x: .infinity, y: .infinity, width: 0, height: 0)
                }
                return overlap
            }
            current = layer.superlayer()
        }
        return bounds()
    }

    @ObjCMethod("convertRect:toLayer:")
    func convert(_ rect: CGRect, to layer: CALayer?) -> CGRect {
        let transform = layer.map { toRoot.concatenating($0.toRoot.inverted) } ?? toRoot
        return transform.apply(rect)
    }

    @ObjCMethod("convertRect:fromLayer:")
    func convert(_ rect: CGRect, from layer: CALayer?) -> CGRect {
        let transform = (layer?.toRoot ?? .identity).concatenating(toRoot.inverted)
        return transform.apply(rect)
    }

    /// From this layer's coordinates to its superlayer's.
    @ObjCMethod("_perryTransformToSuperlayer")
    func transformToSuperlayer() -> CGAffineTransform { state.toSuperlayer }

    @ObjCMethod("containsPoint:") func contains(_ point: CGPoint) -> Bool { state.bounds.contains(point) }

    /// The deepest visible layer at `point`, in the superlayer's coordinates.
    @ObjCMethod("hitTest:")
    func hitTest(_ point: CGPoint) -> CALayer? {
        let state = state
        guard !state.hidden else { return nil }
        let local = state.toSuperlayer.inverted.apply(point)
        if state.masksToBounds, !state.bounds.contains(local) { return nil }
        for sublayer in state.sublayers.reversed() {
            if let hit = sublayer.hitTest(local) { return hit }
        }
        return state.bounds.contains(local) ? self : nil
    }

    // MARK: Layout and display

    @ObjCMethod("setNeedsLayout") func setNeedsLayout() { state.needsLayout = true }
    @ObjCMethod("needsLayout") func needsLayout() -> Bool { state.needsLayout }

    @ObjCMethod("needsLayoutOnGeometryChange")
    final func needsLayoutOnGeometryChange() -> Bool { state.needsLayoutOnGeometryChange }

    @ObjCMethod("setNeedsLayoutOnGeometryChange:")
    final func setNeedsLayoutOnGeometryChange(_ needs: Bool) { state.needsLayoutOnGeometryChange = needs }

    @ObjCMethod("layoutIfNeeded")
    func layoutIfNeeded() {
        if state.needsLayout {
            state.needsLayout = false
            sendLayoutSublayers()
        }
        for sublayer in state.sublayers { sublayer.layoutIfNeeded() }
        state.mask?.layoutIfNeeded()
    }

    @ObjCMethod("layoutManager") final func layoutManager() -> NSObject? { state.layoutManager }
    @ObjCMethod("setLayoutManager:")
    final func setLayoutManager(_ manager: NSObject?) {
        state.layoutManager = manager
        setNeedsLayout()
    }

    @ObjCMethod("constraints") final func constraints() -> NSObject { NSMutableArray.of(state.constraints) }
    @ObjCMethod("setConstraints:")
    final func setConstraints(_ constraints: NSArray?) {
        state.constraints = constraints?.elements.compactMap { $0.as(CAConstraint.self) } ?? []
        superlayer()?.setNeedsLayout()
    }
    @ObjCMethod("addConstraint:")
    final func addConstraint(_ constraint: CAConstraint?) {
        guard let constraint else { return }
        state.constraints.append(constraint)
        superlayer()?.setNeedsLayout()
    }

    /// Asks the delegate to lay out the layer.
    @ObjCMethod("layoutSublayers")
    func layoutSublayers() {
        let delegate = state.delegate.map { NSObject($0) }
        let target = delegate?.responds(to: "layoutSublayersOfLayer:") == true ? delegate : state.layoutManager
        if let target, target.responds(to: "layoutSublayersOfLayer:") { target.sendLayoutSublayers(of: self) }
    }

    @ObjCMethod("preferredFrameSize") func preferredFrameSize() -> CGSize { state.bounds.size }

    @ObjCMethod("setNeedsDisplay") func setNeedsDisplay() { changed { state.needsDisplay = true } }
    @ObjCMethod("setNeedsDisplayInRect:") func setNeedsDisplay(in rect: CGRect) { changed { state.needsDisplay = true } }
    @ObjCMethod("needsDisplay") func needsDisplay() -> Bool { state.needsDisplay }

    @ObjCMethod("displayIfNeeded")
    func displayIfNeeded() {
        if state.needsDisplay { sendDisplay() }
    }

    /// The delegate's -displayLayer: if it has one; otherwise draws into a
    /// backing bitmap through -drawInContext:, when the layer draws.
    @ObjCMethod("display")
    func display() {
        let state = state
        state.needsDisplay = false
        let delegate = state.delegate.map { NSObject($0) }
        if let delegate, delegate.responds(to: "displayLayer:") {
            delegate.sendDisplay(self)
            state.displayedByDelegate = true
            state.backingSize = state.bounds.size
            return
        }
        // An empty layer shows nothing: not what it drew when it was larger.
        guard state.bounds.width > 0, state.bounds.height > 0 else {
            LayerState.setColor(&state.backing, nil)
            state.backingSize = state.bounds.size
            return
        }
        guard draws, let context = CG.makeContext(size: state.bounds.size, scale: state.contentsScale, opaque: false) else { return }
        defer { CG.release(context) }
        CG.translateCTM(context, -state.bounds.minX, -state.bounds.minY)
        sendDraw(in: context)
        LayerState.setColor(&state.backing, nil)
        state.backing = CG.bitmapContextCreateImage(context)
        state.backingSize = state.bounds.size
    }

    /// The delegate's -drawLayer:inContext:.
    @ObjCMethod("drawInContext:")
    func draw(in context: UnsafeMutableRawPointer?) {
        guard let delegate = state.delegate.map({ NSObject($0) }), delegate.responds(to: "drawLayer:inContext:") else { return }
        delegate.sendDrawLayer(self, in: context)
    }

    /// Whether the layer draws its own content: a subclass's
    /// -drawInContext:, or a delegate that draws.
    var draws: Bool {
        if ActionKeys.overridesDrawInContext(objcObject) { return true }
        guard let delegate = state.delegate else { return false }
        if ActionKeys.responds(delegate, ActionKeys.displayLayer) { return true }
        if ActionKeys.responds(delegate, ActionKeys.drawsLayer) { return NSObject(delegate).sendDraws(self) }
        return ActionKeys.responds(delegate, ActionKeys.drawLayerInContext)
    }

    /// Draws the layer and its sublayers into `context`, in the layer's
    /// coordinates, as they present now.
    @ObjCMethod("renderInContext:")
    func render(in context: UnsafeMutableRawPointer?) {
        guard let context else { return }
        CALayer.render(self, in: context)
    }
}

// MARK: - Rendering

extension CALayer {
    /// Draws `layer` as it presents: its background, its content, its
    /// sublayers by zPosition, then its border, at its opacity and clipped
    /// when it masks to its bounds.
    static func render(_ layer: CALayer, in context: CGRef, parent: LayerState? = nil, parentFlipped: Bool = true) {
        let (state, shape) = Presentation.presented(layer)
        layer.state.rendered = true
        guard !state.hidden, state.opacity > 0 else { return }
        let toSuperlayer = parent.map { state.displayTransform(within: $0, parentFlipped: parentFlipped) } ?? .identity
        let flipped = state.flipsSublayers(inherited: parentFlipped)
        // A layer scaled to nothing (or to a number that is not one) shows
        // nothing, and cairo cannot start a group under a matrix with no
        // inverse.
        if !(abs(toSuperlayer.a * toSuperlayer.d - toSuperlayer.b * toSuperlayer.c) > 1e-9) { return }
        CG.saveGState(context)
        defer { CG.restoreGState(context) }
        if parent != nil { CG.concatCTM(context, toSuperlayer) }
        // A blend mode applies where the layer's whole drawing composites.
        let blend = blendMode(named: state.compositingFilter)
        let group = state.opacity < 1 || blend != 0
        var grouped: CGRect?
        if group {
            // A group is as large as the clip: one for a layer much larger
            // than what it draws takes the time of its whole size.
            if state.mask == nil, blendLeavesOutsideAlone(blend), let drawn = drawnExtent(of: layer, parentFlipped: parentFlipped, depth: 0) { grouped = drawn }
            if state.mask == nil, blendLeavesOutsideAlone(blend), grouped == nil { return }
            CG.saveGState(context)
            if let grouped { CG.clipToRect(context, grouped) }
            CG.setAlpha(context, CGFloat(state.opacity))
            if blend != 0 { CG.setBlendMode(context, blend) }
            CG.beginTransparencyLayer(context, nil)
            if blend != 0 { CG.setBlendMode(context, 0) }
        }
        if let masked = maskedImage(of: layer, state: state, shape: shape, flipped: flipped) {
            CG.drawFlipped(masked.object, in: maskedExtent(of: state, flipped: flipped), context: context)
        } else {
            drawTree(of: layer, state: state, shape: shape, flipped: flipped, in: context)
        }
        if group {
            CG.endTransparencyLayer(context)
            CG.restoreGState(context)
        }
    }

    /// Whether a layer drawn under the blend mode changes nothing where it
    /// draws nothing (the unbounded modes, destination in and the like,
    /// clear what is outside).
    static func blendLeavesOutsideAlone(_ mode: Int32) -> Bool {
        mode <= 15 || [20, 21, 23, 25, 26, 27].contains(mode)
    }

    /// Where the layer and its sublayers draw anything, as they present, in
    /// its own coordinates; nil when nowhere. A shape is its path's box (and
    /// stroke), not its layer's bounds, which an animation made at 3840x2160
    /// gives a shape the size of a letter.
    static func drawnExtent(of layer: CALayer, parentFlipped: Bool, depth: Int) -> CGRect? {
        let (state, shape) = Presentation.presented(layer)
        guard !state.hidden, state.opacity > 0, depth < 24 else { return nil }
        var extent: CGRect?
        func add(_ rect: CGRect) {
            guard rect.minX.isFinite, rect.minY.isFinite, rect.maxX.isFinite, rect.maxY.isFinite else { return }
            if let current = extent {
                let minX = min(current.minX, rect.minX), minY = min(current.minY, rect.minY)
                extent = CGRect(x: minX, y: minY, width: max(current.maxX, rect.maxX) - minX, height: max(current.maxY, rect.maxY) - minY)
            } else {
                extent = rect
            }
        }
        let bounds = state.bounds
        if state.backgroundColor != nil || state.contents != nil || state.livePixels != nil || state.sharedFrames != nil
            || layer.state.backing != nil || state.borderWidth > 0 || layer.draws {
            add(bounds)
        }
        if let shape, let path = shape.path {
            let box = CG.pathGetBoundingBox(path)
            let pad = shape.strokeColor == nil ? 1 : shape.lineWidth * max(shape.miterLimit, 1) / 2 + 1
            add(CGRect(x: box.minX - pad, y: box.minY - pad, width: box.width + 2 * pad, height: box.height + 2 * pad))
        }
        let flipped = state.flipsSublayers(inherited: parentFlipped)
        for sublayer in state.sublayers {
            guard let inside = drawnExtent(of: sublayer, parentFlipped: flipped, depth: depth + 1) else { continue }
            add(Presentation.state(of: sublayer).displayTransform(within: state, parentFlipped: flipped).apply(inside))
        }
        if state.masksToBounds, let current = extent {
            let minX = max(current.minX, bounds.minX), minY = max(current.minY, bounds.minY)
            let width = min(current.maxX, bounds.maxX) - minX, height = min(current.maxY, bounds.maxY) - minY
            return width > 0 && height > 0 ? CGRect(x: minX, y: minY, width: width, height: height) : nil
        }
        return extent
    }

    /// The CGBlendMode a compositing filter's name stands for, 0 (normal) for
    /// the names that are not blend modes.
    /// A compositing filter's name: a string, or a CIFilter's, as the Mac
    /// gives one ("CIMultiplyBlendMode" as "MultiplyBlendMode").
    static func filterName(_ filter: NSObject) -> String {
        guard let ciFilter = filter.as(CIFilter.self) else { return filter.stringValue }
        var name = Substring(ciFilter.filter.name)
        if name.hasPrefix("CI") { name = name.dropFirst(2) }
        if name.hasSuffix("Compositing") { name = name.dropLast(11) }
        return String(name)
    }

    static func blendMode(named filter: NSObject?) -> Int32 {
        guard let filter else { return 0 }
        var name = filterName(filter).lowercased()
        for (word, replacement) in [("blendmode", ""), ("destination", "dest")] where name.hasSuffix(word) || name.hasPrefix(word) {
            name = name.hasSuffix(word) ? String(name.dropLast(word.count)) : replacement + name.dropFirst(word.count)
        }
        let names = ["", "multiply", "screen", "overlay", "darken", "lighten", "colordodge", "colorburn", "softlight", "hardlight",
                     "difference", "exclusion", "hue", "saturation", "color", "luminosity", "clear", "copy", "sourcein", "sourceout",
                     "sourceatop", "destover", "destin", "destout", "destatop", "xor", "plusd", "plusl"]
        return Int32(names.firstIndex(of: name) ?? 0)
    }

    /// The layer's own drawing and its sublayers', in its coordinates.
    static func drawTree(of layer: CALayer, state: LayerState, shape: ShapeLayerState?, flipped: Bool = true, in context: CGRef) {
        drawBackground(of: state, in: context)
        CG.saveGState(context)
        if state.masksToBounds { clip(to: state, in: context) }
        drawContent(of: layer, state: state, shape: shape, in: context)
        for sublayer in orderedSublayers(of: state) { render(sublayer, in: context, parent: state, parentFlipped: flipped) }
        CG.restoreGState(context)
        drawBorder(of: state, in: context)
    }

    /// A layer with a mask, drawn with its sublayers into an image of its
    /// bounds where the mask layer, drawn in its coordinates, is opaque;
    /// nil without a mask.
    /// `scale` is the pixels a point gets, where the caller knows how big the
    /// layer shows (the compositor's flattened layers): else the layers' own
    /// contents scale, which can be many times the size drawn (a 1920x1080
    /// animation scaled to a fifth on a 3x screen is 5760x3240 pixels).
    /// The area a masked layer shows in, in its own coordinates: where its
    /// mask has anything, as content outside the mask is hidden and content
    /// outside the layer's bounds is not, unless it clips. SwiftUI masks
    /// containers with bounds of a line of text around content laid out
    /// far below, by a mask layer of no size that has the shapes for
    /// sublayers.
    static func maskedExtent(of state: LayerState, flipped: Bool = true) -> CGRect {
        // Where the mask draws as it presents: an animation's matte has its
        // place and size from its animations alone, and its layers' own
        // values put it elsewhere.
        guard let mask = state.mask, !state.masksToBounds,
              let inMask = drawnExtent(of: mask, parentFlipped: flipped, depth: 0)
                  ?? contentExtent(of: mask, parentFlipped: flipped, depth: 0) else { return state.bounds }
        let frame = Presentation.state(of: mask).displayTransform(within: state, parentFlipped: flipped).apply(inMask)
        let area = frame.width * frame.height
        guard frame.minX.isFinite, frame.minY.isFinite, frame.maxX.isFinite, frame.maxY.isFinite, frame.width > 0, frame.height > 0,
              area <= max(state.bounds.width * state.bounds.height * 4, 4_000_000) else { return state.bounds }
        return frame
    }

    /// Where the layer and its sublayers have anything, in its coordinates.
    private static func contentExtent(of layer: CALayer, parentFlipped: Bool, depth: Int) -> CGRect? {
        let state = layer.state
        guard !state.hidden, state.opacity > 0, depth < 24 else { return nil }
        var extent: CGRect? = state.bounds.width > 0 && state.bounds.height > 0 ? state.bounds : nil
        let flipped = state.flipsSublayers(inherited: parentFlipped)
        for sublayer in state.sublayers {
            guard let inside = contentExtent(of: sublayer, parentFlipped: flipped, depth: depth + 1) else { continue }
            let rect = sublayer.state.displayTransform(within: state, parentFlipped: flipped).apply(inside)
            guard rect.minX.isFinite, rect.minY.isFinite, rect.maxX.isFinite, rect.maxY.isFinite else { continue }
            if let current = extent {
                let minX = min(current.minX, rect.minX), minY = min(current.minY, rect.minY)
                extent = CGRect(x: minX, y: minY, width: max(current.maxX, rect.maxX) - minX, height: max(current.maxY, rect.maxY) - minY)
            } else {
                extent = rect
            }
        }
        if state.masksToBounds, let current = extent {
            let minX = max(current.minX, state.bounds.minX), minY = max(current.minY, state.bounds.minY)
            let width = min(current.maxX, state.bounds.maxX) - minX, height = min(current.maxY, state.bounds.maxY) - minY
            return width > 0 && height > 0 ? CGRect(x: minX, y: minY, width: width, height: height) : nil
        }
        return extent
    }

    static func maskedImage(of layer: CALayer, state: LayerState, shape: ShapeLayerState?, flipped: Bool = true, scale requested: CGFloat? = nil) -> Owned? {
        guard let mask = state.mask, state.bounds.width > 0, state.bounds.height > 0 else { return nil }
        let extent = maskedExtent(of: state, flipped: flipped)
        let scale = requested ?? max(state.contentsScale, mask.state.contentsScale, 1)
        guard let content = CG.makeContext(size: extent.size, scale: scale, opaque: false) else { return nil }
        defer { CG.release(content) }
        CG.translateCTM(content, -extent.minX, -extent.minY)
        drawTree(of: layer, state: state, shape: shape, flipped: flipped, in: content)
        // kCGBlendModeDestinationIn: the content stays where the mask, drawn
        // as a group, is.
        CG.saveGState(content)
        CG.setBlendMode(content, 22)
        CG.beginTransparencyLayer(content, nil)
        CG.setBlendMode(content, 0)
        render(mask, in: content, parent: state, parentFlipped: flipped)
        CG.endTransparencyLayer(content)
        CG.restoreGState(content)
        return CG.bitmapContextCreateImage(content).map(Owned.init)
    }

    /// The sublayers back to front: by zPosition, then in order.
    static func orderedSublayers(of state: LayerState) -> [CALayer] {
        state.sublayers.enumerated().sorted {
            ($0.element.state.zPosition, $0.offset) < ($1.element.state.zPosition, $1.offset)
        }.map(\.element)
    }

    /// The background color, in the shape of the corners.
    static func drawBackground(of state: LayerState, in context: CGRef) {
        guard let background = state.backgroundColor else { return }
        CG.setFillColorWithColor(context, background)
        if state.cornerRadius > 0, let shape = roundedRect(state.bounds, radius: state.cornerRadius, corners: state.maskedCorners) {
            CG.addPath(context, shape.object)
            CG.fillPath(context)
        } else {
            CG.fillRect(context, state.bounds)
        }
    }

    /// Clips to the bounds, in the shape of the corners.
    static func clip(to state: LayerState, in context: CGRef) {
        if state.cornerRadius > 0, let shape = roundedRect(state.bounds, radius: state.cornerRadius, corners: state.maskedCorners) {
            CG.addPath(context, shape.object)
            CG.clip(context)
        } else {
            CG.clipToRect(context, state.bounds)
        }
    }

    /// Displays the layer if it needs to, then draws what it displayed, its
    /// contents, and a shape layer's path.
    static func drawContent(of layer: CALayer, state: LayerState, shape: ShapeLayerState?, in context: CGRef) {
        displayIfNeeded(layer)
        let model = layer.state
        if let backing = model.backing {
            CG.drawFlipped(backing, in: CGRect(origin: state.bounds.origin, size: model.backingSize), context: context)
        }
        if let live = state.livePixels {
            drawLivePixels(live, of: state, in: context)
        } else if let contents = state.contents {
            drawContents(contents, of: state, in: context)
        }
        if let shape, let shapeLayer = layer.as(CAShapeLayer.self) { shapeLayer.drawShape(shape, in: context) }
    }

    /// Displays a layer that draws when it needs to.
    static func displayIfNeeded(_ layer: CALayer) {
        let state = layer.state
        // A class with its own -display is sent it when the layer was
        // marked, as Core Animation does; what it shows is its affair.
        if ActionKeys.overridesDisplay(layer.objcObject) {
            if DisplayTrace.enabled { DisplayTrace.note(layer, "custom display", false, state.needsDisplay, false, state.backingSize, state.bounds.size) }
            if state.needsDisplay {
                state.needsDisplay = false
                layer.sendDisplay()
            }
            return
        }
        let redraws = state.delegate.map { ActionKeys.responds($0, ActionKeys.contentChanged) && NSObject($0).sendContentChanged(layer) } ?? false
        // An empty layer has nothing to draw, so it is not drawn again each frame.
        let undrawn = state.backing == nil && !state.displayedByDelegate && state.bounds.width > 0 && state.bounds.height > 0
        let draws = layer.draws
        if DisplayTrace.enabled && draws { DisplayTrace.note(layer, "backing bitmap", redraws, state.needsDisplay, undrawn, state.backingSize, state.bounds.size) }
        if draws, redraws || state.needsDisplay || undrawn || state.backingSize != state.bounds.size {
            layer.sendDisplay()
        }
    }

    /// The border, inside the bounds and over the sublayers.
    static func drawBorder(of state: LayerState, in context: CGRef) {
        guard state.borderWidth > 0, let border = state.borderColor else { return }
        let bounds = state.bounds, half = state.borderWidth / 2
        let inset = CGRect(x: bounds.minX + half, y: bounds.minY + half, width: bounds.width - state.borderWidth,
                           height: bounds.height - state.borderWidth)
        CG.setStrokeColorWithColor(context, border)
        CG.setLineWidth(context, state.borderWidth)
        if state.cornerRadius > 0, let path = roundedRect(inset, radius: max(state.cornerRadius - half, 0), corners: state.maskedCorners) {
            CG.addPath(context, path.object)
            CG.strokePath(context)
        } else {
            CG.strokeRect(context, inset)
        }
    }

    /// A rounded rectangle, with the radius limited to half the sides.
    /// CACornerMask's min-x min-y, max-x min-y, min-x max-y and max-x max-y
    /// corners are the top left, top right, bottom left and bottom right.
    static func roundedRect(_ rect: CGRect, radius: CGFloat, corners: UInt) -> Owned? {
        guard let path = CG.pathCreateMutable() else { return nil }
        let r = min(max(radius, 0), rect.width / 2, rect.height / 2)
        guard r > 0 else {
            CG.pathAddRect(path, nil, rect)
            return Owned(path)
        }
        let (topLeft, topRight, bottomLeft, bottomRight) = (corners & 1 != 0, corners & 2 != 0, corners & 4 != 0, corners & 8 != 0)
        CG.pathMoveToPoint(path, nil, rect.minX + (topLeft ? r : 0), rect.minY)
        if topRight {
            CG.pathAddLineToPoint(path, nil, rect.maxX - r, rect.minY)
            CG.pathAddArc(path, nil, rect.maxX - r, rect.minY + r, r, -.pi / 2, 0, false)
        } else {
            CG.pathAddLineToPoint(path, nil, rect.maxX, rect.minY)
        }
        if bottomRight {
            CG.pathAddLineToPoint(path, nil, rect.maxX, rect.maxY - r)
            CG.pathAddArc(path, nil, rect.maxX - r, rect.maxY - r, r, 0, .pi / 2, false)
        } else {
            CG.pathAddLineToPoint(path, nil, rect.maxX, rect.maxY)
        }
        if bottomLeft {
            CG.pathAddLineToPoint(path, nil, rect.minX + r, rect.maxY)
            CG.pathAddArc(path, nil, rect.minX + r, rect.maxY - r, r, .pi / 2, .pi, false)
        } else {
            CG.pathAddLineToPoint(path, nil, rect.minX, rect.maxY)
        }
        if topLeft {
            CG.pathAddLineToPoint(path, nil, rect.minX, rect.minY + r)
            CG.pathAddArc(path, nil, rect.minX + r, rect.minY + r, r, .pi, 3 * .pi / 2, false)
        } else {
            CG.pathAddLineToPoint(path, nil, rect.minX, rect.minY)
        }
        CG.pathCloseSubpath(path)
        return Owned(path)
    }

    /// A CGImage, or an object with one (a UIImage), placed by the contents
    /// gravity.
    /// A GL frame drawn in software, as for snapshots: its rows are bottom
    /// first, so drawn flipped back; a Metal drawable's are top first.
    static func drawLivePixels(_ live: LivePixels, of state: LayerState, in context: CGRef) {
        guard let space = CG.colorSpaceCreateDeviceRGB() else { return }
        defer { CG.release(space) }
        // Premultiplied RGBA, first byte red; or BGRA, first byte blue
        // (premultiplied first, 32-bit little-endian).
        let info: UInt32 = live.bgra ? 2 | 0x2000 : 1 | 0x4000
        guard let bitmap = CG.bitmapContextCreate(live.data, live.width, live.height, 8, live.width * 4, space, info) else { return }
        defer { CG.release(bitmap) }
        guard let image = CG.bitmapContextCreateImage(bitmap) else { return }
        defer { CG.release(image) }
        let rect = place(CGSize(width: CGFloat(live.width) / state.contentsScale, height: CGFloat(live.height) / state.contentsScale),
                         in: state.bounds, gravity: state.contentsGravity)
        guard !live.topFirst else {
            CG.drawFlipped(image, in: rect, context: context)
            return
        }
        CG.saveGState(context)
        CG.translateCTM(context, 0, rect.minY + rect.maxY)
        CG.scaleCTM(context, 1, -1)
        CG.drawFlipped(image, in: rect, context: context)
        CG.restoreGState(context)
    }

    static func drawContents(_ contents: NSObject, of state: LayerState, in context: CGRef) {
        // An IOSurface is drawn as an image of its pixels as they are now.
        if let surfaceImage = SurfaceContents.image(of: contents) {
            defer { CG.release(surfaceImage) }
            drawContents(image: surfaceImage, of: state, in: context)
            return
        }
        let image = contents.responds(to: "CGImage") ? contents.sendCGImage() : contents.objcObject
        guard let image else { return }
        drawContents(image: image, of: state, in: context)
    }

    private static func drawContents(image: CGRef, of state: LayerState, in context: CGRef) {
        let size = CGSize(width: CGFloat(CG.imageGetWidth(image)) / state.contentsScale,
                          height: CGFloat(CG.imageGetHeight(image)) / state.contentsScale)
        var rect = place(size, in: state.bounds, gravity: state.contentsGravity)
        // contentsRect, a part of the image from its top left, fills the place:
        // the whole image is drawn larger, clipped to the place.
        let part = state.contentsRect
        let partial = part != CGRect(x: 0, y: 0, width: 1, height: 1) && part.width > 0 && part.height > 0
        CG.saveGState(context)
        if partial {
            CG.clipToRect(context, rect)
            rect = CGRect(x: rect.minX - part.minX / part.width * rect.width, y: rect.minY - part.minY / part.height * rect.height,
                          width: rect.width / part.width, height: rect.height / part.height)
        }
        defer { CG.restoreGState(context) }
        guard let color = state.contentsMultiplyColor ?? (state.contentsSwizzle == "AAAA" ? whiteColor : nil) else {
            CG.drawFlipped(image, in: rect, context: context)
            return
        }
        // CGBlendMode: multiply 1, source in 18, destination in 22.
        CG.saveGState(context)
        CG.beginTransparencyLayer(context, nil)
        CG.drawFlipped(image, in: rect, context: context)
        CG.setFillColorWithColor(context, color)
        if state.contentsSwizzle == "AAAA" {
            // The color where the contents are opaque.
            CG.setBlendMode(context, 18)
            CG.fillRect(context, rect)
        } else {
            // The contents' colors multiplied by it, in their own shape.
            CG.setBlendMode(context, 1)
            CG.fillRect(context, rect)
            CG.setBlendMode(context, 22)
            CG.drawFlipped(image, in: rect, context: context)
        }
        CG.endTransparencyLayer(context)
        CG.restoreGState(context)
    }

    /// Opaque white, which alpha-for-every-channel contents are without a
    /// color to multiply.
    nonisolated(unsafe) static let whiteColor: CGRef? = CG.colorCreateGenericGray(1, 1)

    /// Where content of `size` goes in `bounds` by a gravity.
    static func place(_ size: CGSize, in bounds: CGRect, gravity: String) -> CGRect {
        switch gravity {
        case "resizeAspect", "resizeAspectFill":
            guard size.width > 0, size.height > 0 else { return bounds }
            let scales = (bounds.width / size.width, bounds.height / size.height)
            let scale = gravity == "resizeAspect" ? min(scales.0, scales.1) : max(scales.0, scales.1)
            let fitted = CGSize(width: size.width * scale, height: size.height * scale)
            return CGRect(x: bounds.midX - fitted.width / 2, y: bounds.midY - fitted.height / 2, width: fitted.width, height: fitted.height)
        case "resize":
            return bounds
        default:
            let x: CGFloat = gravity.hasSuffix("Left") || gravity == "left" ? bounds.minX
                : gravity.hasSuffix("Right") || gravity == "right" ? bounds.maxX - size.width : bounds.midX - size.width / 2
            let y: CGFloat = gravity.hasPrefix("top") ? bounds.minY
                : gravity.hasPrefix("bottom") ? bounds.maxY - size.height : bounds.midY - size.height / 2
            return CGRect(x: x, y: y, width: size.width, height: size.height)
        }
    }
}

/// A CoreGraphics object released when its owner goes.
final class Owned {
    let object: CGRef

    init(_ object: CGRef) { self.object = object }
    deinit { CG.release(object) }
}

/// CALayer's messages, sent so subclasses' overrides and delegates run.
extension NSObject {
    @ObjCMethod("setPosition:") func sendSetPosition(_ position: CGPoint)
    @ObjCMethod("setBounds:") func sendSetBounds(_ bounds: CGRect)
    @ObjCMethod("layoutSublayers") func sendLayoutSublayers()
    @ObjCMethod("layoutSublayersOfLayer:") func sendLayoutSublayers(of layer: CALayer)
    @ObjCMethod("display") func sendDisplay()
    @ObjCMethod("displayLayer:") func sendDisplay(_ layer: CALayer)
    @ObjCMethod("drawInContext:") func sendDraw(in context: UnsafeMutableRawPointer?)
    @ObjCMethod("drawLayer:inContext:") func sendDrawLayer(_ layer: CALayer, in context: UnsafeMutableRawPointer?)
    @ObjCMethod("actionForLayer:forKey:") func sendAction(for layer: CALayer, forKey key: String) -> NSObject?
    /// The same, with the key an NSString made already.
    @ObjCMethod("actionForLayer:forKey:") func sendAction(for layer: CALayer, forKeyString key: UnsafeMutableRawPointer?) -> NSObject?
    @ObjCMethod("objectForKey:") func sendObject(forKey key: String) -> NSObject?
    @ObjCMethod("CGImage") func sendCGImage() -> UnsafeMutableRawPointer?
    @ObjCMethod("_perryDrawsLayer:") func sendDraws(_ layer: CALayer) -> Bool
    @ObjCMethod("_perryLayerContentChanged:") func sendContentChanged(_ layer: CALayer) -> Bool
    @ObjCMethod("runActionForKey:object:arguments:")
    func sendRunAction(forKey key: String, object: NSObject, arguments: NSObject?)
}

/// PERRY_QUARTZ_DISPLAY_TRACE: why layers redraw.
enum DisplayTrace {
    static let enabled = getenv("PERRY_QUARTZ_DISPLAY_TRACE") != nil
    nonisolated(unsafe) static var count = 0
    static func note(_ layer: CALayer, _ path: String, _ redraws: Bool, _ needs: Bool, _ undrawn: Bool, _ backing: CGSize, _ bounds: CGSize) {
        count += 1
        guard count <= 64 || count % 500 == 0 else { return }
        typealias Get = @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer?) -> UnsafeMutableRawPointer?
        let send = unsafeBitCast(ObjCRuntime.msgSend, to: Get.self)
        func className(_ object: UnsafeMutableRawPointer?) -> String {
            guard let object, let cls = send(object, ObjCRuntime.selector("class")),
                  let text = send(cls, ObjCRuntime.selector("description")) else { return "nil" }
            return String(objCArgument: text)
        }
        let name = className(layer.objcObject) + "/" + className(send(layer.objcObject, ObjCRuntime.selector("delegate")))
        let text = "perry: display \(count): \(name) path=\(path) redraws=\(redraws) needs=\(needs) undrawn=\(undrawn) backing=\(backing) bounds=\(bounds)\n"
        _ = text.withCString { Glibc.write(2, $0, strlen($0)) }
    }
}

@ObjCClass("CAConstraint")
final class CAConstraint: NSObject {
    var attribute: UInt32 = 0
    var source: String?
    var sourceAttribute: UInt32 = 0
    var scale: CGFloat = 1
    var offset: CGFloat = 0

    @ObjCClassMethod("constraintWithAttribute:relativeTo:attribute:")
    static func make(_ target: UInt32, _ name: String?, _ source: UInt32) -> CAConstraint {
        make(target, name, source, 1, 0)
    }

    @ObjCClassMethod("constraintWithAttribute:relativeTo:attribute:offset:")
    static func make(_ target: UInt32, _ name: String?, _ source: UInt32, _ offset: CGFloat) -> CAConstraint {
        make(target, name, source, 1, offset)
    }

    @ObjCClassMethod("constraintWithAttribute:relativeTo:attribute:scale:offset:")
    static func make(_ target: UInt32, _ name: String?, _ source: UInt32, _ scale: CGFloat, _ offset: CGFloat) -> CAConstraint {
        let constraint = CAConstraint()
        constraint.attribute = target
        constraint.source = name
        constraint.sourceAttribute = source
        constraint.scale = scale
        constraint.offset = offset
        return constraint
    }

    func value(in rect: CGRect) -> CGFloat {
        let values = [rect.minX, rect.midX, rect.maxX, rect.width, rect.minY, rect.midY, rect.maxY, rect.height]
        return values[Int(sourceAttribute)] * scale + offset
    }
}

@ObjCClass("CAConstraintLayoutManager")
final class CAConstraintLayoutManager: NSObject {
    nonisolated(unsafe) private static let shared = CAConstraintLayoutManager()
    @ObjCClassMethod("layoutManager") static func manager() -> CAConstraintLayoutManager { shared }

    // Each axis has up to two independent equations for origin and extent.
    private struct Axis {
        var anchors: [Int: CGFloat] = [:]

        func resolve(_ origin: CGFloat, _ extent: CGFloat) -> (CGFloat, CGFloat) {
            let points = anchors.keys.filter { $0 < 3 }.sorted()
            var size = anchors[3] ?? extent
            guard let first = points.first, let value = anchors[first] else { return (origin, size) }
            if let last = points.last, last != first, let end = anchors[last] {
                size = (end - value) * 2 / CGFloat(last - first)
            }
            return (value - CGFloat(first) * size / 2, size)
        }
    }

    @ObjCMethod("layoutSublayersOfLayer:")
    func layout(_ parent: CALayer) {
        let layers = parent.state.sublayers
        var visited = Set<UnsafeMutableRawPointer>()
        func resolve(_ layer: CALayer) {
            guard visited.insert(layer.objcObject).inserted, !layer.state.constraints.isEmpty else { return }
            var axes = [Axis(), Axis()]
            for rule in layer.state.constraints where rule.attribute < 8 && rule.sourceAttribute < 8 {
                guard let name = rule.source else { continue }
                let rect: CGRect
                if name == "superlayer" {
                    rect = parent.state.bounds
                } else if let other = layers.first(where: { $0.state.name == name }) {
                    resolve(other)
                    rect = other.state.frame
                } else { continue }
                axes[Int(rule.attribute / 4)].anchors[Int(rule.attribute % 4)] = rule.value(in: rect)
            }
            let frame = layer.state.frame
            let (x, width) = axes[0].resolve(frame.origin.x, frame.width)
            let (y, height) = axes[1].resolve(frame.origin.y, frame.height)
            let result = CGRect(x: x, y: y, width: width, height: height)
            if result != frame { layer.setFrame(result) }
        }
        for layer in layers { resolve(layer) }
    }
}
