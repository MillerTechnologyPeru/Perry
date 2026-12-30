import CPerryGeometry
import Glibc
import PerryObjCInterop
import QuartzCorePrivate

// Core Animation's animations. A layer runs copies of those added to it
// (CALayer.addAnimation:forKey:); each frame, the layer is drawn as it
// presents, its animations' values applied to its model values
// (Presentation). Timing follows CAMediaTiming: begin time, speed, time
// offset, repeats, autoreversing and fill modes, then a timing function's
// cubic Bézier curve.

final class AnimationState {
    var values: [String: NSObject] = [:]
    var frameRateRange = CAFrameRateRange(minimum: 0, maximum: 0, preferred: 0)
    var duration = 0.0
    var delegate: NSObject?
    var timingFunction: CAMediaTimingFunction?
    var removedOnCompletion = true
    var repeatCount: Float = 0
    var repeatDuration: Double = 0
    var autoreverses = false
    var beginTime: Double = 0
    var timeOffset: Double = 0
    /// A discrete animation's value when a frame last showed it.
    var lastDiscreteStep: Int?
    var speed: Float = 1
    var additive = false
    var cumulative = false
    var fillMode = "removed"
    // CASpringAnimation's.
    var mass: Double = 1
    var stiffness: Double = 100
    var damping: Double = 10
    var initialVelocity: Double = 0
    var allowsOverdamping = false
    var spring: SpringSolver {
        SpringSolver(mass: mass, stiffness: stiffness, damping: damping, velocity: initialVelocity,
                     allowsOverdamping: allowsOverdamping)
    }

    var timing: AnimationTiming {
        var timing = AnimationTiming()
        timing.beginTime = beginTime
        timing.duration = duration
        timing.speed = speed
        timing.timeOffset = timeOffset
        timing.repeatCount = repeatCount
        timing.repeatDuration = repeatDuration
        timing.autoreverses = autoreverses
        timing.fillMode = fillMode
        return timing
    }

    /// When the layer was given it, and whether its delegate has heard it
    /// start.
    var added: Double = 0
    var started = false
}

@ObjCClass("CAAnimation")
open class CAAnimation: NSObject, CAMediaTimingProtocol {
    var state = AnimationState()

    @ObjCMethod("init") public required override init() { super.init() }

    @ObjCClassMethod("animation") static func animation(_ cls: ObjCClass) -> NSObject { cls.object.allocated().initialized() }

    @ObjCMethod("preferredFrameRateRange", types: "{CAFrameRateRange=fff}16@0:8")
    func preferredFrameRateRange() -> CAFrameRateRange { state.frameRateRange }

    @ObjCMethod("setPreferredFrameRateRange:", types: "v28@0:8{CAFrameRateRange=fff}16")
    func setPreferredFrameRateRange(_ range: CAFrameRateRange) { state.frameRateRange = range }

    /// A copy of the same class with the same settings, as a layer keeps.
    @ObjCMethod("copyWithZone:")
    func copy(zone: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
        let copy = NSObject(ObjCRuntime.objectClass(objcObject)!).allocated().initialized().unsafeCast(to: CAAnimation.self)
        let (from, to) = (state, copy.state)
        to.frameRateRange = from.frameRateRange
        (to.values, to.duration, to.delegate, to.timingFunction) = (from.values, from.duration, from.delegate, from.timingFunction)
        (to.removedOnCompletion, to.repeatCount, to.repeatDuration, to.autoreverses) = (from.removedOnCompletion, from.repeatCount,
                                                                                      from.repeatDuration, from.autoreverses)
        (to.beginTime, to.timeOffset, to.speed, to.additive, to.cumulative) = (from.beginTime, from.timeOffset, from.speed,
                                                                               from.additive, from.cumulative)
        (to.fillMode, to.mass, to.stiffness, to.damping, to.initialVelocity) = (from.fillMode, from.mass, from.stiffness, from.damping,
                                                                                from.initialVelocity)
        to.allowsOverdamping = from.allowsOverdamping
        return ObjCRuntime.retain(copy.objcObject)
    }

    /// An animation is its own mutable form: -mutableCopy is a copy.
    @ObjCMethod("mutableCopyWithZone:")
    func mutableCopy(zone: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? { copy(zone: zone) }

    func copied() -> CAAnimation { CAAnimation.objCInstance(copy(zone: nil)!, ownership: .adopt) }

    @ObjCMethod("duration") func duration() -> Double { state.duration }
    @ObjCMethod("setDuration:") func setDuration(_ duration: Double) { state.duration = duration }
    @ObjCMethod("delegate") func delegate() -> NSObject? { state.delegate }
    @ObjCMethod("setDelegate:") func setDelegate(_ delegate: NSObject?) { state.delegate = delegate }
    @ObjCMethod("timingFunction") func timingFunction() -> CAMediaTimingFunction? { state.timingFunction }
    @ObjCMethod("setTimingFunction:") func setTimingFunction(_ function: CAMediaTimingFunction?) { state.timingFunction = function }
    @ObjCMethod("isRemovedOnCompletion") func isRemovedOnCompletion() -> Bool { state.removedOnCompletion }
    @ObjCMethod("setRemovedOnCompletion:") func setRemovedOnCompletion(_ removed: Bool) { state.removedOnCompletion = removed }
    @ObjCMethod("fillMode") func fillMode() -> String { state.fillMode }
    @ObjCMethod("setFillMode:") func setFillMode(_ mode: String?) { state.fillMode = mode ?? "removed" }

    /// The other properties (type, subtype, fromValue, keyPath...), kept.
    @ObjCMethod("valueForKey:") func value(forKey key: String) -> NSObject? { state.values[key] }
    @ObjCMethod("setValue:forKey:") func setValue(_ value: NSObject?, forKey key: String) { state.values[key] = value }

    private func string(_ key: String) -> String? { state.values[key]?.stringValue }
    private func setString(_ key: String, _ value: String?) { state.values[key] = value.map { NSObject($0.objCReturnValue()!) } }

    @ObjCMethod("type") func type() -> String? { string("type") }
    @ObjCMethod("setType:") func setType(_ type: String?) { setString("type", type) }
    @ObjCMethod("subtype") func subtype() -> String? { string("subtype") }
    @ObjCMethod("setSubtype:") func setSubtype(_ subtype: String?) { setString("subtype", subtype) }
    @ObjCMethod("keyPath") func keyPath() -> String? { string("keyPath") }
    @ObjCMethod("setKeyPath:") func setKeyPath(_ keyPath: String?) { setString("keyPath", keyPath) }
    @ObjCMethod("fromValue") func fromValue() -> NSObject? { state.values["fromValue"] }
    @ObjCMethod("setFromValue:") func setFromValue(_ value: NSObject?) { state.values["fromValue"] = value }
    @ObjCMethod("toValue") func toValue() -> NSObject? { state.values["toValue"] }
    @ObjCMethod("setToValue:") func setToValue(_ value: NSObject?) { state.values["toValue"] = value }
    @ObjCMethod("byValue") func byValue() -> NSObject? { state.values["byValue"] }
    @ObjCMethod("setByValue:") func setByValue(_ value: NSObject?) { state.values["byValue"] = value }
    @ObjCMethod("valueFunction") func valueFunction() -> NSObject? { state.values["valueFunction"] }
    @ObjCMethod("setValueFunction:") func setValueFunction(_ function: NSObject?) { state.values["valueFunction"] = function }

    // CAMediaTiming.
    @ObjCMethod("repeatCount") func repeatCount() -> Float { state.repeatCount }
    @ObjCMethod("setRepeatCount:") func setRepeatCount(_ count: Float) { state.repeatCount = count }
    @ObjCMethod("repeatDuration") func repeatDuration() -> Double { state.repeatDuration }
    @ObjCMethod("setRepeatDuration:") func setRepeatDuration(_ duration: Double) { state.repeatDuration = duration }
    @ObjCMethod("autoreverses") func autoreverses() -> Bool { state.autoreverses }
    @ObjCMethod("setAutoreverses:") func setAutoreverses(_ autoreverses: Bool) { state.autoreverses = autoreverses }
    @ObjCMethod("beginTime") func beginTime() -> Double { state.beginTime }
    @ObjCMethod("setBeginTime:") func setBeginTime(_ time: Double) { state.beginTime = time }
    @ObjCMethod("timeOffset") func timeOffset() -> Double { state.timeOffset }
    @ObjCMethod("setTimeOffset:") func setTimeOffset(_ offset: Double) { state.timeOffset = offset }
    @ObjCMethod("speed") func speed() -> Float { state.speed }
    @ObjCMethod("setSpeed:") func setSpeed(_ speed: Float) { state.speed = speed }

    @ObjCMethod("isAdditive") func isAdditive() -> Bool { state.additive }
    @ObjCMethod("setAdditive:") func setAdditive(_ additive: Bool) { state.additive = additive }
    @ObjCMethod("isCumulative") func isCumulative() -> Bool { state.cumulative }
    @ObjCMethod("setCumulative:") func setCumulative(_ cumulative: Bool) { state.cumulative = cumulative }

    // CAKeyframeAnimation's and CAAnimationGroup's.
    @ObjCMethod("values") func values() -> NSObject? { state.values["values"] }
    @ObjCMethod("setValues:") func setValues(_ values: NSObject?) { state.values["values"] = values }
    @ObjCMethod("keyTimes") func keyTimes() -> NSObject? { state.values["keyTimes"] }
    @ObjCMethod("setKeyTimes:") func setKeyTimes(_ times: NSObject?) { state.values["keyTimes"] = times }
    @ObjCMethod("timingFunctions") func timingFunctions() -> NSObject? { state.values["timingFunctions"] }
    @ObjCMethod("setTimingFunctions:") func setTimingFunctions(_ functions: NSObject?) { state.values["timingFunctions"] = functions }
    @ObjCMethod("calculationMode") func calculationMode() -> String { string("calculationMode") ?? "linear" }
    @ObjCMethod("setCalculationMode:") func setCalculationMode(_ mode: String?) { setString("calculationMode", mode) }
    @ObjCMethod("rotationMode") func rotationMode() -> String? { string("rotationMode") }
    @ObjCMethod("setRotationMode:") func setRotationMode(_ mode: String?) { setString("rotationMode", mode) }
    @ObjCMethod("path") func path() -> UnsafeMutableRawPointer? { state.values["path"]?.objcObject }
    @ObjCMethod("setPath:") func setPath(_ path: UnsafeMutableRawPointer?) { state.values["path"] = path.map { NSObject($0) } }
    @ObjCMethod("animations") func animations() -> NSObject? { state.values["animations"] }
    @ObjCMethod("setAnimations:") func setAnimations(_ animations: NSObject?) { state.values["animations"] = animations }

    // CASpringAnimation's.
    @ObjCMethod("mass") func mass() -> Double { state.mass }
    @ObjCMethod("setMass:") func setMass(_ mass: Double) { state.mass = mass }
    @ObjCMethod("stiffness") func stiffness() -> Double { state.stiffness }
    @ObjCMethod("setStiffness:") func setStiffness(_ stiffness: Double) { state.stiffness = stiffness }
    @ObjCMethod("damping") func damping() -> Double { state.damping }
    @ObjCMethod("setDamping:") func setDamping(_ damping: Double) { state.damping = damping }
    @ObjCMethod("initialVelocity") func initialVelocity() -> Double { state.initialVelocity }
    @ObjCMethod("setInitialVelocity:") func setInitialVelocity(_ velocity: Double) { state.initialVelocity = velocity }
    @ObjCMethod("settlingDuration") func settlingDuration() -> Double { state.spring.settlingDuration }
    @ObjCMethod("allowsOverdamping") func allowsOverdamping() -> Bool { state.allowsOverdamping }
    @ObjCMethod("setAllowsOverdamping:") func setAllowsOverdamping(_ value: Bool) { state.allowsOverdamping = value }
    @ObjCMethod("perceptualDuration") func perceptualDuration() -> Double { state.spring.perceptualDuration }
    @ObjCMethod("bounce") func bounce() -> Double { state.spring.bounce }

    /// CAAction: an animation run for a key adds itself to the layer.
    @ObjCMethod("runActionForKey:object:arguments:")
    func runAction(forKey key: String, object: NSObject, arguments: NSObject?) {
        object.as(CALayer.self)?.addAnimation(self, forKey: key)
    }

    @ObjCMethod("shouldArchiveValueForKey:") func shouldArchiveValue(forKey key: String) -> Bool { true }

    @ObjCClassMethod("defaultValueForKey:") static func defaultValue(forKey key: String) -> NSObject? { nil }
}

@ObjCClass("CAPropertyAnimation")
open class CAPropertyAnimation: CAAnimation {
    @ObjCClassMethod("animationWithKeyPath:")
    static func animation(_ cls: ObjCClass, keyPath: String?) -> NSObject {
        let animation = cls.object.allocated().initialized().unsafeCast(to: CAAnimation.self)
        animation.setKeyPath(keyPath)
        return animation
    }
}

@ObjCClass("CABasicAnimation") open class CABasicAnimation: CAPropertyAnimation {}
@ObjCClass("CAKeyframeAnimation") open class CAKeyframeAnimation: CAPropertyAnimation {}

/// A basic animation whose progress follows a damped spring, for as long
/// as the spring takes to settle unless told otherwise.
@ObjCClass("CASpringAnimation")
open class CASpringAnimation: CABasicAnimation {
    @ObjCMethod("init") public required init() { super.init() }

    @ObjCMethod("initWithPerceptualDuration:bounce:")
    public required init(perceptualDuration duration: Double, bounce: Double) {
        super.init()
        let spring = SpringSolver.perceptual(duration: duration, bounce: bounce)
        state.mass = spring.mass
        state.stiffness = spring.stiffness
        state.damping = spring.damping
        state.allowsOverdamping = spring.allowsOverdamping
        state.duration = spring.settlingDuration
    }
}

/// A transition, which shows the layer's new state at once.
@ObjCClass("CATransition") open class CATransition: CAAnimation {}
@ObjCClass("CAAnimationGroup") open class CAAnimationGroup: CAAnimation {}

/// The function pacing an animation: a cubic Bézier curve from (0, 0) to
/// (1, 1) through two control points.
final class TimingFunctionState {
    var points: (Double, Double, Double, Double) = (0, 0, 1, 1)
}

@ObjCClass("CAMediaTimingFunction")
open class CAMediaTimingFunction: NSObject {
    var state = TimingFunctionState()

    @ObjCMethod("init") public required override init() { super.init() }

    static func points(named name: String) -> (Double, Double, Double, Double) {
        let curve = BezierCurve.named(name) ?? BezierCurve(x1: 0, y1: 0, x2: 1, y2: 1)
        return (curve.x1, curve.y1, curve.x2, curve.y2)
    }

    static func named(_ name: String) -> CAMediaTimingFunction {
        let function = CAMediaTimingFunction()
        function.state.points = points(named: name)
        return function
    }

    @ObjCClassMethod("functionWithName:")
    static func function(_ cls: ObjCClass, name: String) -> NSObject {
        let function = cls.object.allocated().initialized().unsafeCast(to: CAMediaTimingFunction.self)
        function.state.points = points(named: name)
        return function
    }

    @ObjCClassMethod("functionWithControlPoints::::")
    static func function(_ cls: ObjCClass, x1: Float, y1: Float, x2: Float, y2: Float) -> NSObject {
        let function = cls.object.allocated().initialized().unsafeCast(to: CAMediaTimingFunction.self)
        function.state.points = (Double(x1), Double(y1), Double(x2), Double(y2))
        return function
    }

    @ObjCMethod("initWithControlPoints::::")
    public required init(x1: Float, y1: Float, x2: Float, y2: Float) {
        super.init()
        state.points = (Double(x1), Double(y1), Double(x2), Double(y2))
    }

    /// Point 0 is (0, 0), 1 and 2 the control points, 3 is (1, 1).
    @ObjCMethod("getControlPointAtIndex:values:")
    func getControlPoint(at index: UInt, values: UnsafeMutablePointer<Float>?) {
        guard let values else { return }
        let points = state.points
        let point: (Double, Double) = index == 0 ? (0, 0) : index == 1 ? (points.0, points.1) : index == 2 ? (points.2, points.3) : (1, 1)
        (values[0], values[1]) = (Float(point.0), Float(point.1))
    }

    /// The eased progress at `t`: the curve's y where its x is `t`.
    func value(at t: Double) -> Double {
        let (x1, y1, x2, y2) = state.points
        return BezierCurve(x1: x1, y1: y1, x2: x2, y2: y2).value(at: t)
    }
}

// MARK: - Animated values

/// A value an animation interpolates, read from and written to a layer.
enum AnimatedValue {
    case number(Double)
    case point(CGPoint)
    case size(CGSize)
    case rect(CGRect)
    case transform(CATransform3D)
    /// Red, green, blue and alpha.
    case color([Double])
    /// A value that changes in steps: a path, contents, hidden.
    case object(NSObject?)

    static let colorKeys: Set<String> = ["backgroundColor", "borderColor", "shadowColor", "strokeColor", "fillColor"]
    static let numberKeys: Set<String> = [
        "opacity", "zPosition", "contentsScale", "cornerRadius", "borderWidth", "shadowOpacity", "shadowRadius", "position.x", "position.y",
        "bounds.size.width", "bounds.size.height", "bounds.origin.x", "bounds.origin.y", "transform.rotation", "transform.rotation.z",
        "transform.scale", "transform.scale.x", "transform.scale.y", "transform.translation.x", "transform.translation.y",
        "transform.rotation.x", "transform.rotation.y",
        "strokeStart", "strokeEnd", "lineWidth", "lineDashPhase", "miterLimit", "hidden",
    ]
    static let discreteKeys: Set<String> = ["hidden", "contents", "path", "masksToBounds"]

    static func animatable(_ key: String) -> Bool {
        colorKeys.contains(key) || numberKeys.contains(key) || discreteKeys.contains(key)
            || ["position", "anchorPoint", "bounds", "bounds.size", "bounds.origin", "transform", "sublayerTransform", "shadowOffset",
                "transform.translation"].contains(key)
    }

    // MARK: Reading and writing

    /// The key's value in the model layer.
    static func model(of layer: CALayer, _ key: String) -> AnimatedValue? {
        value(of: layer.state, shape: layer.as(CAShapeLayer.self)?.shape, key)
    }

    static func value(of state: LayerState, shape: ShapeLayerState?, _ key: String) -> AnimatedValue? {
        let affine = state.transform
        switch key {
        case "opacity": return .number(Double(state.opacity))
        case "zPosition": return .number(Double(state.zPosition))
        case "contentsScale": return .number(Double(state.contentsScale))
        case "cornerRadius": return .number(Double(state.cornerRadius))
        case "borderWidth": return .number(Double(state.borderWidth))
        case "shadowOpacity": return .number(Double(state.shadowOpacity))
        case "shadowRadius": return .number(Double(state.shadowRadius))
        case "shadowOffset": return .size(state.shadowOffset)
        case "position": return .point(state.position)
        case "position.x": return .number(Double(state.position.x))
        case "position.y": return .number(Double(state.position.y))
        case "anchorPoint": return .point(state.anchorPoint)
        case "bounds": return .rect(state.bounds)
        case "bounds.size": return .size(state.bounds.size)
        case "bounds.origin": return .point(state.bounds.origin)
        case "bounds.size.width": return .number(Double(state.bounds.width))
        case "bounds.size.height": return .number(Double(state.bounds.height))
        case "bounds.origin.x": return .number(Double(state.bounds.minX))
        case "bounds.origin.y": return .number(Double(state.bounds.minY))
        case "transform": return .transform(state.transform3D)
        case "sublayerTransform": return .transform(state.sublayerTransform)
        case "transform.rotation", "transform.rotation.z": return .number(atan2(Double(affine.b), Double(affine.a)))
        case "transform.scale", "transform.scale.x": return .number(Double((affine.a * affine.a + affine.b * affine.b).squareRoot()))
        case "transform.scale.y": return .number(Double((affine.c * affine.c + affine.d * affine.d).squareRoot()))
        case "transform.translation": return .point(CGPoint(x: affine.tx, y: affine.ty))
        // Turns out of the plane: none in a model transform kept flat.
        case "transform.rotation.x", "transform.rotation.y": return .number(0)
        case "transform.translation.x": return .number(Double(affine.tx))
        case "transform.translation.y": return .number(Double(affine.ty))
        case "backgroundColor": return color(state.backgroundColor)
        case "borderColor": return color(state.borderColor)
        case "shadowColor": return color(state.shadowColor)
        case "hidden": return .number(state.hidden ? 1 : 0)
        case "masksToBounds": return .number(state.masksToBounds ? 1 : 0)
        case "contents": return .object(state.contents)
        case "strokeStart": return shape.map { .number(Double($0.strokeStart)) }
        case "strokeEnd": return shape.map { .number(Double($0.strokeEnd)) }
        case "lineWidth": return shape.map { .number(Double($0.lineWidth)) }
        case "lineDashPhase": return shape.map { .number(Double($0.lineDashPhase)) }
        case "miterLimit": return shape.map { .number(Double($0.miterLimit)) }
        case "strokeColor": return shape.flatMap { color($0.strokeColor) }
        case "fillColor": return shape.flatMap { color($0.fillColor) }
        case "path": return shape.map { .object($0.path.map { NSObject($0) }) }
        default: return nil
        }
    }

    /// Writes the value under `key` into a layer's state, or its shape's.
    func write(to state: LayerState, shape: ShapeLayerState?, _ key: String) {
        func number() -> Double? { if case .number(let value) = self { return value }; return nil }
        func transformed(_ body: (inout Decomposed) -> Void) {
            var parts = Decomposed(state.transform)
            body(&parts)
            state.transform = parts.affine
        }
        switch (key, self) {
        case ("opacity", .number(let value)): state.opacity = Float(value)
        case ("zPosition", .number(let value)): state.zPosition = CGFloat(value)
        case ("contentsScale", .number(let value)): state.contentsScale = CGFloat(value)
        case ("cornerRadius", .number(let value)): state.cornerRadius = CGFloat(value)
        case ("borderWidth", .number(let value)): state.borderWidth = CGFloat(value)
        case ("shadowOpacity", .number(let value)): state.shadowOpacity = Float(value)
        case ("shadowRadius", .number(let value)): state.shadowRadius = CGFloat(value)
        case ("shadowOffset", .size(let value)): state.shadowOffset = value
        case ("position", .point(let value)): state.position = value
        case ("position.x", .number(let value)): state.position.x = CGFloat(value)
        case ("position.y", .number(let value)): state.position.y = CGFloat(value)
        case ("anchorPoint", .point(let value)): state.anchorPoint = value
        case ("bounds", .rect(let value)): state.bounds = value
        case ("bounds.size", .size(let value)): state.bounds.size = value
        case ("bounds.origin", .point(let value)): state.bounds.origin = value
        case ("bounds.size.width", .number(let value)): state.bounds.size.width = CGFloat(value)
        case ("bounds.size.height", .number(let value)): state.bounds.size.height = CGFloat(value)
        case ("bounds.origin.x", .number(let value)): state.bounds.origin.x = CGFloat(value)
        case ("bounds.origin.y", .number(let value)): state.bounds.origin.y = CGFloat(value)
        case ("transform", .transform(let value)): state.transform3D = value
        case ("sublayerTransform", .transform(let value)): state.sublayerTransform = value
        case ("transform.rotation", .number(let value)), ("transform.rotation.z", .number(let value)): transformed { $0.rotation = value }
        case ("transform.scale", .number(let value)): transformed { ($0.scaleX, $0.scaleY) = (value, value) }
        case ("transform.scale.x", .number(let value)): transformed { $0.scaleX = value }
        case ("transform.scale.y", .number(let value)): transformed { $0.scaleY = value }
        case ("transform.translation", .point(let value)): transformed { ($0.tx, $0.ty) = (Double(value.x), Double(value.y)) }
        case ("transform.translation", .size(let value)): transformed { ($0.tx, $0.ty) = (Double(value.width), Double(value.height)) }
        // A turn about x or y, seen from the front, narrows the other axis.
        case ("transform.rotation.x", .number(let value)): transformed { $0.scaleY *= cos(value) }
        case ("transform.rotation.y", .number(let value)): transformed { $0.scaleX *= cos(value) }
        case ("transform.translation.x", .number(let value)): transformed { $0.tx = value }
        case ("transform.translation.y", .number(let value)): transformed { $0.ty = value }
        case ("backgroundColor", .color(let value)): AnimatedValue.assign(&state.backgroundColor, value)
        case ("borderColor", .color(let value)): AnimatedValue.assign(&state.borderColor, value)
        case ("shadowColor", .color(let value)): AnimatedValue.assign(&state.shadowColor, value)
        case ("hidden", _): state.hidden = (number() ?? 0) >= 0.5
        case ("masksToBounds", _): state.masksToBounds = (number() ?? 0) >= 0.5
        case ("contents", .object(let value)): state.contents = value
        case ("strokeStart", .number(let value)): shape?.strokeStart = CGFloat(value)
        case ("strokeEnd", .number(let value)): shape?.strokeEnd = CGFloat(value)
        case ("lineWidth", .number(let value)): shape?.lineWidth = CGFloat(value)
        case ("lineDashPhase", .number(let value)): shape?.lineDashPhase = CGFloat(value)
        case ("miterLimit", .number(let value)): shape?.miterLimit = CGFloat(value)
        case ("strokeColor", .color(let value)): if let shape { AnimatedValue.assign(&shape.strokeColor, value) }
        case ("fillColor", .color(let value)): if let shape { AnimatedValue.assign(&shape.fillColor, value) }
        case ("path", .object(let value)): if let shape { LayerState.setColor(&shape.path, value?.objcObject) }
        default: break
        }
    }

    /// Sets the model layer's value, as -setValue:forKey: does.
    func apply(to layer: CALayer, key: String) {
        write(to: layer.state, shape: layer.as(CAShapeLayer.self)?.shape, key)
    }

    private static func color(_ color: CGRef?) -> AnimatedValue? {
        guard let color, let components = CG.colorGetComponents(color) else { return .color([0, 0, 0, 0]) }
        return .color(rgba(components, count: CG.colorGetNumberOfComponents(color)))
    }

    /// A new CGColor, +1.
    static func makeColor(_ rgba: [Double]) -> CGRef? {
        CG.colorCreateSRGB(CGFloat(rgba[0]), CGFloat(rgba[1]), CGFloat(rgba[2]), CGFloat(rgba[3]))
    }

    /// A color's RGBA from its gray and alpha, or red, green, blue and alpha.
    static func rgba(_ components: UnsafePointer<CGFloat>, count: Int) -> [Double] {
        let c = (0..<min(max(count, 2), 4)).map { Double(components[$0]) }
        return count == 2 ? [c[0], c[0], c[0], c[1]] : [c[0], c[1], c[2], c[3]]
    }

    /// Puts a new color of `rgba` in `slot`.
    static func assign(_ slot: inout CGRef?, _ rgba: [Double]) {
        let color = makeColor(rgba)
        LayerState.setColor(&slot, color)
        if let color { CG.release(color) }
    }

    // MARK: Boxing

    /// The value an animation or key-value coding gives for `key`.
    init?(boxed object: NSObject?, key: String) {
        guard let object else {
            if AnimatedValue.discreteKeys.contains(key) || key == "contents" { self = .object(nil); return }
            return nil
        }
        if AnimatedValue.colorKeys.contains(key) {
            guard let components = CG.colorGetComponents(object.objcObject) else { return nil }
            self = .color(AnimatedValue.rgba(components, count: CG.colorGetNumberOfComponents(object.objcObject)))
            return
        }
        if key == "contents" || key == "path" { self = .object(object); return }
        if object.is(NSNumber.self) {
            self = .number(object.sendDoubleValue())
            return
        }
        guard object.is(NSValue.self) else { return nil }
        let value = object.unsafeCast(to: NSValue.self)
        if let point = value.unboxed(CGPoint.self) { self = .point(point) }
        else if let size = value.unboxed(CGSize.self) { self = .size(size) }
        else if let rect = value.unboxed(CGRect.self) { self = .rect(rect) }
        else if let transform = value.unboxed(CATransform3D.self) { self = .transform(transform) }
        else if let affine = value.unboxed(CGAffineTransform.self) { self = .transform(CATransform3D(affine)) }
        else { return nil }
    }

    func boxed() -> NSObject? {
        switch self {
        case .number(let value): return NSNumber.make(double: value)
        case .point(let value): return NSValue.boxing(value)
        case .size(let value): return NSValue.boxing(value)
        case .rect(let value): return NSValue.boxing(value)
        case .transform(let value): return NSValue.boxing(value)
        case .color(let value): return AnimatedValue.makeColor(value).map { NSObject(objcObject: $0, ownership: .adopt) }
        case .object(let value): return value
        }
    }

    // MARK: Arithmetic

    /// `a` at 0, `b` at 1.
    static func interpolate(_ a: AnimatedValue, _ b: AnimatedValue, _ t: Double) -> AnimatedValue {
        func mix(_ x: Double, _ y: Double) -> Double { x + (y - x) * t }
        func mixed(_ x: CGFloat, _ y: CGFloat) -> CGFloat { CGFloat(mix(Double(x), Double(y))) }
        switch (a, b) {
        case (.number(let x), .number(let y)): return .number(mix(x, y))
        case (.point(let x), .point(let y)): return .point(CGPoint(x: mixed(x.x, y.x), y: mixed(x.y, y.y)))
        case (.size(let x), .size(let y)): return .size(CGSize(width: mixed(x.width, y.width), height: mixed(x.height, y.height)))
        case (.rect(let x), .rect(let y)):
            return .rect(CGRect(x: mixed(x.minX, y.minX), y: mixed(x.minY, y.minY), width: mixed(x.width, y.width),
                                height: mixed(x.height, y.height)))
        case (.transform(let x), .transform(let y)):
            // By parts, so rotations turn rather than shear.
            guard x.isAffine, y.isAffine else { return .transform(CATransform3D(rows: zip(x.rows, y.rows).map { mix($0, $1) })) }
            let (p, q) = (Decomposed(x.affine), Decomposed(y.affine))
            var mixed = p
            (mixed.tx, mixed.ty) = (mix(p.tx, q.tx), mix(p.ty, q.ty))
            (mixed.scaleX, mixed.scaleY, mixed.rotation) = (mix(p.scaleX, q.scaleX), mix(p.scaleY, q.scaleY), mix(p.rotation, q.rotation))
            return .transform(CATransform3D(mixed.affine))
        case (.color(let x), .color(let y)): return .color(zip(x, y).map { mix($0, $1) })
        default: return t < 0.5 ? a : b
        }
    }

    /// As interpolate, with a shape's paths blended when they are made alike.
    static func interpolate(_ a: AnimatedValue, _ b: AnimatedValue, _ t: Double, key: String) -> AnimatedValue {
        if key == "path", case .object(let from?) = a, case .object(let to?) = b,
           let path = PathBlending.blend(from.objcObject, to.objcObject, CGFloat(t)) {
            return .object(NSObject(objcObject: path, ownership: .adopt))
        }
        return interpolate(a, b, t)
    }

    static func add(_ a: AnimatedValue, _ b: AnimatedValue) -> AnimatedValue {
        switch (a, b) {
        case (.number(let x), .number(let y)): return .number(x + y)
        case (.point(let x), .point(let y)): return .point(CGPoint(x: x.x + y.x, y: x.y + y.y))
        case (.size(let x), .size(let y)): return .size(CGSize(width: x.width + y.width, height: x.height + y.height))
        case (.rect(let x), .rect(let y)): return .rect(CGRect(x: x.minX + y.minX, y: x.minY + y.minY, width: x.width + y.width,
                                                              height: x.height + y.height))
        case (.transform(let x), .transform(let y)): return .transform(y.concatenating(x))
        case (.color(let x), .color(let y)): return .color(zip(x, y).map { min($0 + $1, 1) })
        default: return b
        }
    }

    static func subtract(_ a: AnimatedValue, _ b: AnimatedValue) -> AnimatedValue {
        switch (a, b) {
        case (.number(let x), .number(let y)): return .number(x - y)
        case (.point(let x), .point(let y)): return .point(CGPoint(x: x.x - y.x, y: x.y - y.y))
        case (.size(let x), .size(let y)): return .size(CGSize(width: x.width - y.width, height: x.height - y.height))
        case (.rect(let x), .rect(let y)): return .rect(CGRect(x: x.minX - y.minX, y: x.minY - y.minY, width: x.width - y.width,
                                                              height: x.height - y.height))
        case (.transform(let x), .transform(let y)): return .transform(y.inverted.concatenating(x))
        case (.color(let x), .color(let y)): return .color(zip(x, y).map { max($0 - $1, 0) })
        default: return a
        }
    }
}

/// An affine transform as scale, then rotation, then translation.
struct Decomposed {
    var scaleX, scaleY, rotation, tx, ty: Double

    init(_ t: CGAffineTransform) {
        let a = Double(t.a), b = Double(t.b), c = Double(t.c), d = Double(t.d)
        scaleX = (a * a + b * b).squareRoot()
        rotation = atan2(b, a)
        // The y axis's length, signed to keep a mirror image mirrored.
        let determinant = a * d - b * c
        scaleY = scaleX == 0 ? (c * c + d * d).squareRoot() : determinant / scaleX
        (tx, ty) = (Double(t.tx), Double(t.ty))
    }

    var affine: CGAffineTransform {
        let c = cos(rotation), s = sin(rotation)
        return CGAffineTransform(a: CGFloat(scaleX * c), b: CGFloat(scaleX * s), c: CGFloat(-scaleY * s), d: CGFloat(scaleY * c),
                                 tx: CGFloat(tx), ty: CGFloat(ty))
    }
}

@ObjCConstants
enum AnimationConstants {
    static let kCATransitionFade = "fade"
    static let kCATransitionMoveIn = "moveIn"
    static let kCATransitionPush = "push"
    static let kCATransitionReveal = "reveal"
    static let kCATransitionFromRight = "fromRight"
    static let kCATransitionFromLeft = "fromLeft"
    static let kCATransitionFromTop = "fromTop"
    static let kCATransitionFromBottom = "fromBottom"
    static let kCAAnimationLinear = "linear"
    static let kCAAnimationDiscrete = "discrete"
    static let kCAAnimationPaced = "paced"
    static let kCAAnimationCubic = "cubic"
    static let kCAAnimationCubicPaced = "cubicPaced"
    static let kCAAnimationRotateAuto = "auto"
    static let kCAAnimationRotateAutoReverse = "autoReverse"
    static let kCAValueFunctionRotateX = "rotateX"
    static let kCAValueFunctionRotateY = "rotateY"
    static let kCAValueFunctionRotateZ = "rotateZ"
    static let kCAValueFunctionScale = "scale"
    static let kCAValueFunctionScaleX = "scaleX"
    static let kCAValueFunctionScaleY = "scaleY"
    static let kCAValueFunctionScaleZ = "scaleZ"
    static let kCAValueFunctionTranslate = "translate"
    static let kCAValueFunctionTranslateX = "translateX"
    static let kCAValueFunctionTranslateY = "translateY"
    static let kCAValueFunctionTranslateZ = "translateZ"
    static let kCAOnOrderIn = "onOrderIn"
    static let kCAOnOrderOut = "onOrderOut"
    static let kCATransition = "transition"
}
