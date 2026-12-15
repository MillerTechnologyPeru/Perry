import CPerryGeometry
import Glibc
import PerryObjCInterop
import SpriteCore

// SKKeyframeSequence: values at times, as an emitter's particles take their colours, alphas and scales over their
// lives. swift-sprite samples them, as SpriteKit does: between keyframes by the interpolation mode (linear 1, spline
// 2, step 3), colours by their components; before the first time and after the last a sequence clamps (repeat mode
// 1) or repeats (2).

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
        if let numbers = sequence.numbers { return NSNumber.make(double: Double(numbers.value(at: Float(time)))) }
        guard let color = sequence.colors?.value(at: Float(time)) else { return sequence.values.first }
        return Platform.color(red: CGFloat(color.red), green: CGFloat(color.green), blue: CGFloat(color.blue), alpha: CGFloat(color.alpha))
    }
}

extension SKKeyframeState {
    /// The sequence of numbers, for a particle's alpha, scale or colour blend; none when they aren't, or there are none.
    var numbers: KeyframeSequence<Float>? { sampled { $0.responds(to: "doubleValue") ? Float($0.skDoubleValue()) : nil } }

    /// The sequence of colours, for a particle's colour.
    var colors: KeyframeSequence<Color>? { sampled { Color(object: $0.objcObject) } }

    private func sampled<Value>(_ value: (NSObject) -> Value?) -> KeyframeSequence<Value>? {
        let keyframes = zip(times, values).compactMap { time, object in value(object).map { KeyframeSequence<Value>.Keyframe(time: Float(time), value: $0) } }
        guard !keyframes.isEmpty, keyframes.count == min(times.count, values.count) else { return nil }
        return KeyframeSequence(keyframes, interpolationMode: interpolation == 1 ? .linear : interpolation == 2 ? .spline : .step,
                                repeatMode: repeating == 2 ? .loop : .clamp)
    }
}
