import CPerryGeometry
import Glibc
import PerryObjCInterop

// SKKeyframeSequence: values at times, as an emitter's particles take their colours, alphas and scales over their
// lives. Numbers are sampled between keyframes by the interpolation mode (linear 1, spline 2, step 3; none 0 is
// the earlier one's); colours by their components. Before the first time and after the last a sequence clamps
// (repeat mode 1) or repeats (2).

final class SKKeyframeState: ObjectState {
    var values: [NSObject] = []
    var times: [CGFloat] = []
    var interpolation = 1
    var repeating = 1
}

@ObjCClass("SKKeyframeSequence")
open class SKKeyframeSequence: NSObject {
    static let states = StateTable<SKKeyframeState>()
    var sequence: SKKeyframeState { SKKeyframeSequence.states[objcObject] }

    @ObjCMethod("dealloc")
    func dealloc() {
        SKKeyframeSequence.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: SKKeyframeSequence.objCClass.pointer)
    }

    @ObjCMethod("init") func initialize() -> Self { self }
    @ObjCMethod("initWithCapacity:") func initialize(capacity: Int) -> Self { self }

    @ObjCMethod("initWithKeyframeValues:times:")
    func initialize(keyframeValues values: NSArray, times: NSArray) -> Self {
        sequence.values = values.elements
        sequence.times = times.elements.map { CGFloat($0.skDoubleValue()) }
        return self
    }

    @ObjCMethod("initWithCoder:")
    func initialize(coder: NSObject) -> Self {
        let c = SKCoder(coder)
        sequence.values = c.array("_values")
        sequence.times = c.array("_times").map { CGFloat($0.skDoubleValue()) }
        sequence.interpolation = c.integer("_interpolationMode", 1)
        sequence.repeating = c.integer("_repeatMode", 1)
        return self
    }

    @ObjCMethod("copyWithZone:")
    func copy(zone: UnsafeMutableRawPointer?) -> SKKeyframeSequence {
        let cls = ObjCRuntime.objectClass(objcObject).map { ObjCClass($0) } ?? SKKeyframeSequence.objCClass
        let made = cls.object.allocated().unsafeCast(to: SKKeyframeSequence.self)
        let (from, to) = (sequence, made.sequence)
        (to.values, to.times, to.interpolation, to.repeating) = (from.values, from.times, from.interpolation, from.repeating)
        return made
    }

    @ObjCMethod("count") func count() -> Int { sequence.values.count }
    @ObjCMethod("interpolationMode") func interpolationMode() -> Int { sequence.interpolation }
    @ObjCMethod("setInterpolationMode:") func setInterpolationMode(_ mode: Int) { sequence.interpolation = mode }
    @ObjCMethod("repeatMode") func repeatMode() -> Int { sequence.repeating }
    @ObjCMethod("setRepeatMode:") func setRepeatMode(_ mode: Int) { sequence.repeating = mode }

    @ObjCMethod("addKeyframeValue:time:")
    func addKeyframeValue(_ value: NSObject, time: CGFloat) {
        sequence.values.append(value)
        sequence.times.append(time)
    }

    @ObjCMethod("removeLastKeyframe")
    func removeLastKeyframe() {
        guard !sequence.values.isEmpty else { return }
        sequence.values.removeLast()
        sequence.times.removeLast()
    }

    @ObjCMethod("removeKeyframeAtIndex:")
    func removeKeyframe(at index: Int) {
        guard sequence.values.indices.contains(index) else { return }
        sequence.values.remove(at: index)
        sequence.times.remove(at: index)
    }

    @ObjCMethod("setKeyframeValue:forIndex:")
    func setKeyframeValue(_ value: NSObject, forIndex index: Int) {
        if sequence.values.indices.contains(index) { sequence.values[index] = value }
    }

    @ObjCMethod("setKeyframeTime:forIndex:")
    func setKeyframeTime(_ time: CGFloat, forIndex index: Int) {
        if sequence.times.indices.contains(index) { sequence.times[index] = time }
    }

    @ObjCMethod("setKeyframeValue:time:forIndex:")
    func setKeyframeValue(_ value: NSObject, time: CGFloat, forIndex index: Int) {
        setKeyframeValue(value, forIndex: index)
        setKeyframeTime(time, forIndex: index)
    }

    @ObjCMethod("getKeyframeValueForIndex:")
    func keyframeValue(forIndex index: Int) -> NSObject? { sequence.values.indices.contains(index) ? sequence.values[index] : nil }

    @ObjCMethod("getKeyframeTimeForIndex:")
    func keyframeTime(forIndex index: Int) -> CGFloat { sequence.times.indices.contains(index) ? sequence.times[index] : 0 }

    /// The value at `time`: an NSNumber, or a colour.
    @ObjCMethod("sampleAtTime:")
    func sample(atTime time: CGFloat) -> NSObject? {
        guard let (a, b, fraction) = sequence.span(at: time) else { return nil }
        let first = sequence.values[a], second = sequence.values[b]
        if first.responds(to: "doubleValue"), second.responds(to: "doubleValue") {
            let value = first.skDoubleValue() + (second.skDoubleValue() - first.skDoubleValue()) * Double(fraction)
            return NSNumber.make(double: value)
        }
        guard fraction > 0, let x = SKRenderer.components(first.objcObject), let y = SKRenderer.components(second.objcObject) else { return first }
        let f = Double(fraction)
        return Platform.color(red: CGFloat(x.0 + (y.0 - x.0) * f), green: CGFloat(x.1 + (y.1 - x.1) * f),
                              blue: CGFloat(x.2 + (y.2 - x.2) * f), alpha: CGFloat(x.3 + (y.3 - x.3) * f))
    }
}

extension SKKeyframeState {
    /// The keyframes `time` is between, and how far from the first to the second it is by the interpolation mode.
    func span(at time: CGFloat) -> (Int, Int, CGFloat)? {
        let count = min(values.count, times.count)
        guard count > 0 else { return nil }
        guard count > 1, let first = times.first, let last = times[..<count].last, last > first else { return (0, 0, 0) }
        var t = time
        if repeating == 2 { t = first + (t - first).truncatingRemainder(dividingBy: last - first); if t < first { t += last - first } }
        if t <= first { return (0, 0, 0) }
        if t >= last { return (count - 1, count - 1, 0) }
        var index = 0
        while index + 1 < count, times[index + 1] <= t { index += 1 }
        let next = min(index + 1, count - 1)
        let width = times[next] - times[index]
        var fraction = width > 0 ? (t - times[index]) / width : 0
        switch interpolation {
        case 0, 3: fraction = 0
        case 2: fraction = fraction * fraction * (3 - 2 * fraction)
        default: break
        }
        return (index, next, fraction)
    }

    /// A number at `time`, for a particle's alpha, scale or colour blend.
    func number(at time: CGFloat) -> CGFloat? {
        guard let (a, b, fraction) = span(at: time), values[a].responds(to: "doubleValue"), values[b].responds(to: "doubleValue") else { return nil }
        let x = CGFloat(values[a].skDoubleValue()), y = CGFloat(values[b].skDoubleValue())
        return x + (y - x) * fraction
    }

    /// A colour's components at `time`, for a particle's colour.
    func color(at time: CGFloat) -> (Double, Double, Double, Double)? {
        guard let (a, b, fraction) = span(at: time), let x = SKRenderer.components(values[a].objcObject) else { return nil }
        guard let y = SKRenderer.components(values[b].objcObject) else { return x }
        let f = Double(fraction)
        return (x.0 + (y.0 - x.0) * f, x.1 + (y.1 - x.1) * f, x.2 + (y.2 - x.2) * f, x.3 + (y.3 - x.3) * f)
    }
}
