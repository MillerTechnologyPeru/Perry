import CPerryGeometry
import Glibc
import PerryObjCInterop
import QuartzCorePrivate
import Synchronization

// The animation engine: a layer as it presents is its model with each of
// its animations' values at the current media time applied, in the order
// they were added. Delegates hear animations start and stop as their
// times pass, and finished animations are removed unless told to stay.

enum Presentation {
    /// The layers with animations.
    nonisolated(unsafe) private static var layers: [UnsafeMutableRawPointer] = []
    nonisolated(unsafe) private static var settleAt: Double?
    /// How many wake-ups settle() has asked for.
    nonisolated(unsafe) private static var wakeUps = 0

    static func track(_ layer: CALayer) {
        if !layers.contains(layer.objcObject) { layers.append(layer.objcObject) }
        settle()
    }

    static func forget(_ layer: UnsafeMutableRawPointer) { layers.removeAll { $0 == layer } }

    /// Whether anything animating has changed: frames must keep coming,
    /// except that a discrete animation, like an activity indicator's
    /// steps, needs one only when it reaches its next value.
    static var animating: Bool {
        var changed = false
        for layer in layers {
            let (now, rate) = CALayer.wrap(layer).localNow
            // A stopped layer's animations change only when its time is set.
            guard rate != 0 else { continue }
            for entry in CALayer.state(of: layer).animations {
                guard let step = discreteStep(of: entry.animation, at: now) else { return true }
                if entry.animation.state.lastDiscreteStep != step {
                    entry.animation.state.lastDiscreteStep = step
                    changed = true
                }
            }
        }
        return changed
    }

    /// Which value a discrete keyframe animation of evenly spaced values
    /// has reached, counted from its start; nil for any other animation.
    private static func discreteStep(of animation: CAAnimation, at now: Double) -> Int? {
        guard animation.is(CAKeyframeAnimation.self), animation.calculationMode() == "discrete", animation.path() == nil,
              animation.keyTimes() == nil, let count = animation.values()?.as(NSArray.self)?.elements.count, count > 0 else { return nil }
        let state = animation.state
        guard state.duration > 0 else { return nil }
        let elapsed = (now - state.beginTime) * Double(state.speed) + state.timeOffset
        return Int((elapsed / state.duration * Double(count)).rounded(.down))
    }

    /// The layer as it presents now.
    static func state(of layer: CALayer) -> LayerState { presented(layer).state }

    /// The layer, and a shape layer's shape, as they present now: the model
    /// itself when nothing animates it.
    static func presented(_ layer: CALayer) -> (state: LayerState, shape: ShapeLayerState?) {
        let model = layer.state
        let shapeModel = layer.as(CAShapeLayer.self)?.shape
        let modifiers = PresentationModifiers.values(on: layer.objcObject)
        guard !model.animations.isEmpty || !modifiers.isEmpty else { return (model, shapeModel) }
        let state = model.copy()
        let shape = shapeModel?.copy()
        let now = layer.localNow.time
        for entry in model.animations {
            evaluate(entry.animation, at: now, keyPath: nil, model: { AnimatedValue.value(of: model, shape: shapeModel, $0) }) { key, value in
                value.write(to: state, shape: shape, key)
            }
        }
        // Presentation modifiers' values, over the animations'.
        for modifier in modifiers {
            guard var value = AnimatedValue(boxed: modifier.value, key: modifier.keyPath) else { continue }
            if modifier.additive, let base = AnimatedValue.value(of: state, shape: shape, modifier.keyPath) {
                value = AnimatedValue.add(base, value)
            }
            value.write(to: state, shape: shape, modifier.keyPath)
        }
        return (state, shape)
    }

    // MARK: Evaluation

    /// The animation's values at `now`, given to `emit` by key path; nothing
    /// when it has no effect then.
    /// A group's animations without durations of their own last as long as
    /// it does.
    /// One in a group still has its last value at the moment it ends: a
    /// group that stays at its end holds its animations' final values,
    /// whether or not they fill.
    static func evaluate(_ animation: CAAnimation, at now: Double, keyPath inherited: String?, groupDuration: Double? = nil,
                         inGroup: Bool = false, model: (String) -> AnimatedValue?, emit: (String, AnimatedValue) -> Void) {
        let state = animation.state
        if animation.is(CAAnimationGroup.self) {
            let duration = state.duration > 0 ? state.duration : groupDuration ?? 0.25
            guard let fraction = fraction(state, at: now, duration: duration, endIncluded: inGroup) else { return }
            let local = fraction * duration
            for child in state.values["animations"]?.as(NSArray.self)?.elements ?? [] {
                guard let child = child.as(CAAnimation.self) else { continue }
                evaluate(child, at: local, keyPath: nil, groupDuration: duration, inGroup: true, model: model, emit: emit)
            }
            return
        }
        guard !animation.is(CATransition.self), let key = animation.keyPath() ?? inherited, let base = model(key) else { return }
        let spring = animation.is(CASpringAnimation.self) ? state.spring : nil
        let duration = state.duration > 0 ? state.duration : spring?.settlingDuration ?? groupDuration ?? 0.25
        guard let fraction = fraction(state, at: now, duration: duration, endIncluded: inGroup) else { return }
        let value: AnimatedValue?
        if animation.is(CAKeyframeAnimation.self) {
            value = keyframe(animation, key: key, at: state.timingFunction?.value(at: fraction) ?? fraction)
        } else {
            let progress = spring.map { $0.progress(at: fraction * duration) } ?? state.timingFunction?.value(at: fraction) ?? fraction
            value = basic(animation, key: key, base: base, at: progress)
        }
        guard var value else { return }
        if state.additive { value = AnimatedValue.add(base, value) }
        emit(key, value)
    }

    /// How far through its duration the animation is at `now`, 0 to 1,
    /// after its begin time, speed, offset, repeats and reversal; nil when
    /// it has not begun or has ended and does not fill.
    static func fraction(_ state: AnimationState, at now: Double, duration: Double, endIncluded: Bool = false) -> Double? {
        state.timing.progress(at: now, duration: duration, holdsEnd: endIncluded)
    }

    /// How long the animation runs, repeats included, in its own time.
    static func active(_ state: AnimationState, duration: Double) -> Double {
        state.timing.activeDuration(duration: duration)
    }

    /// When the animation ends on the media clock; infinity when it repeats
    /// for ever.
    static func end(of animation: CAAnimation) -> Double {
        let state = animation.state
        let duration = state.duration > 0 ? state.duration
            : animation.is(CASpringAnimation.self) ? state.spring.settlingDuration : 0.25
        let speed = Double(state.speed)
        guard speed > 0 else { return .infinity }
        return state.beginTime + max(active(state, duration: duration) - state.timeOffset, 0) / speed
    }

    /// From, to and by values, each falling back on the model's.
    private static func basic(_ animation: CAAnimation, key: String, base: AnimatedValue, at progress: Double) -> AnimatedValue? {
        let function = animation.valueFunction()?.as(CAValueFunction.self)
        func value(_ name: String) -> AnimatedValue? {
            guard let boxed = animation.state.values[name] else { return nil }
            if let function, key == "transform", let number = AnimatedValue(boxed: boxed, key: "opacity"), case .number(let amount) = number {
                return .transform(function.transform(amount))
            }
            return AnimatedValue(boxed: boxed, key: key)
        }
        let (from, to, by) = (value("fromValue"), value("toValue"), value("byValue"))
        let start: AnimatedValue, end: AnimatedValue
        switch (from, to, by) {
        case (let from?, let to?, _): (start, end) = (from, to)
        case (let from?, nil, let by?): (start, end) = (from, AnimatedValue.add(from, by))
        case (nil, let to?, let by?): (start, end) = (AnimatedValue.subtract(to, by), to)
        case (let from?, nil, nil): (start, end) = (from, animation.state.additive ? zero(like: base) : base)
        case (nil, let to?, nil): (start, end) = (animation.state.additive ? zero(like: base) : base, to)
        case (nil, nil, let by?): (start, end) = (base, AnimatedValue.add(base, by))
        default: return nil
        }
        return AnimatedValue.interpolate(start, end, progress, key: key)
    }

    private static func zero(like value: AnimatedValue) -> AnimatedValue {
        switch value {
        case .number: return .number(0)
        case .point: return .point(.zero)
        case .size: return .size(.zero)
        case .rect: return .rect(.zero)
        case .transform: return .transform(.identity)
        case .color: return .color([0, 0, 0, 0])
        case .object: return value
        }
    }

    /// Values at key times, or a point along a path.
    private static func keyframe(_ animation: CAAnimation, key: String, at fraction: Double) -> AnimatedValue? {
        if let path = animation.path() { return point(along: path, of: animation, at: fraction).map { .point($0) } }
        let values = animation.values()?.as(NSArray.self)?.elements.compactMap { AnimatedValue(boxed: $0, key: key) } ?? []
        guard let first = values.first else { return nil }
        guard values.count > 1 else { return first }
        var times = animation.keyTimes()?.as(NSArray.self)?.elements.map { $0.sendDoubleValue() } ?? []
        let discrete = animation.calculationMode() == "discrete"
        // Stepped values may come with one more key time than values: each
        // value lasts from its time to the next, and one whose stretch is
        // empty (both times the same) never shows, at the very end either.
        if discrete, times.count == values.count + 1 {
            let index = values.indices.last { times[$0] <= fraction && times[$0] < times[$0 + 1] } ?? 0
            return values[index]
        }
        if times.count != values.count {
            let segments = Double(discrete ? values.count : values.count - 1)
            times = (0..<values.count).map { Double($0) / segments }
        }
        if discrete {
            let index = times.lastIndex { $0 <= fraction } ?? 0
            return values[min(index, values.count - 1)]
        }
        guard let segment = (0..<values.count - 1).first(where: { fraction <= times[$0 + 1] }) else { return values.last }
        let span = times[segment + 1] - times[segment]
        var local = span > 0 ? (fraction - times[segment]) / span : 1
        let functions = animation.timingFunctions()?.as(NSArray.self)?.elements ?? []
        if segment < functions.count, let function = functions[segment].as(CAMediaTimingFunction.self) { local = function.value(at: local) }
        return AnimatedValue.interpolate(values[segment], values[segment + 1], local, key: key)
    }

    /// Where an animation along a path is: paced ones go by the path's
    /// length; the others take each point of the path as a keyframe, at
    /// its key time (evenly spaced without them), and follow the path's
    /// own line or curve between two, eased by that stretch's timing
    /// function. Past the last key time it stays at the last point.
    private static func point(along path: UnsafeMutableRawPointer, of animation: CAAnimation, at fraction: Double) -> CGPoint? {
        let mode = animation.calculationMode()
        if mode == "paced" || mode == "cubicPaced" { return PathTrimming.point(at: CGFloat(fraction), along: path) }
        var times = animation.keyTimes()?.as(NSArray.self)?.elements.map { $0.sendDoubleValue() } ?? []
        let keyframes = PathKeyframes(path, points: times.isEmpty ? nil : times.count)
        guard keyframes.count > 1 else { return keyframes.first }
        if times.count != keyframes.count {
            times = (0..<keyframes.count).map { Double($0) / Double(keyframes.count - 1) }
        }
        if mode == "discrete" { return keyframes.point(times.lastIndex { $0 <= fraction } ?? 0) }
        guard fraction > times[0] else { return keyframes.first }
        guard let segment = (0..<keyframes.count - 1).first(where: { fraction <= times[$0 + 1] }) else {
            return keyframes.point(keyframes.count - 1)
        }
        let span = times[segment + 1] - times[segment]
        var local = span > 0 ? (fraction - times[segment]) / span : 1
        let functions = animation.timingFunctions()?.as(NSArray.self)?.elements ?? []
        if segment < functions.count, let function = functions[segment].as(CAMediaTimingFunction.self) { local = function.value(at: local) }
        return keyframes.point(in: segment, at: CGFloat(local))
    }

    // MARK: Starting and stopping

    /// Tells delegates of animations that have started and stopped, removes
    /// those finished, and comes back when the next one starts or ends.
    static func settle() {
        let clock = Clock.now
        var next = Double.infinity
        for layerObject in layers {
            let state = CALayer.state(of: layerObject)
            // Animations' times are the layer's; a stopped layer's neither
            // start nor end until its time is set past them.
            let (now, rate) = CALayer.wrap(layerObject).localNow
            func wake(at time: Double) { if rate > 0 { next = min(next, clock + (time - now) / rate) } }
            var finished: [(key: String, animation: CAAnimation)] = []
            for entry in state.animations {
                let animation = entry.animation
                if !animation.state.started {
                    if now >= animation.state.beginTime {
                        animation.state.started = true
                        notify(animation, "animationDidStart:")
                    } else {
                        wake(at: animation.state.beginTime)
                    }
                }
                let end = end(of: animation)
                if traced, traceCount < 60 {
                    traceCount += 1
                    var chain = ""
                    var up: LayerState? = state
                    while let layer = up {
                        chain += " [speed \(layer.speed) offset \(layer.timeOffset) begin \(layer.beginTime)]"
                        up = layer.superlayer.map { CALayer.state(of: $0) }
                    }
                    let line = "perry: animation settle: chain\(chain)\nperry: animation settle: layer now \(now) rate \(rate) clock \(clock) begin \(animation.state.beginTime) "
                        + "end \(end) duration \(animation.state.duration) started \(animation.state.started) repeat \(animation.state.repeatCount)\n"
                    _ = line.withCString { Glibc.write(2, $0, strlen($0)) }
                }
                if now >= end { finished.append(entry) } else { wake(at: end) }
            }
            // A finished animation stops whether it is removed or not: one
            // kept (isRemovedOnCompletion false, with a fill mode that holds
            // its last value, as Lottie's are) still tells its delegate it
            // has finished, which a completion handler waits for.
            for entry in finished {
                if entry.animation.state.removedOnCompletion {
                    state.animations.removeAll { $0.animation.objcObject == entry.animation.objcObject }
                }
                stopped(entry.animation, on: CALayer.wrap(layerObject), finished: true)
            }
            if !finished.isEmpty { Compositing.changed(CALayer.wrap(layerObject)) }
        }
        layers.removeAll { CALayer.state(of: $0).animations.isEmpty }
        // No layer changed but those marked above.
        Compositing.notify()
        guard next.isFinite else {
            settleAt = nil
            return
        }
        guard next != settleAt else { return }
        // One wake-up counts, the last asked for: an earlier one, for a
        // time that is no longer the next, does nothing when it comes.
        // (Each used to settle and ask for another, so every animation
        // added left one more coming round for good.)
        settleAt = next
        wakeUps &+= 1
        let wakeUp = wakeUps
        Dispatch.onMain(after: max(next - Clock.now, 0) + 0.001) {
            guard wakeUp == wakeUps else { return }
            settleAt = nil
            settle()
        }
    }

    /// PERRY_ANIMATION_TRACE: each animation that stops, its class, and
    /// whether it has a delegate that answers -animationDidStop:finished:.
    private static let traced = getenv("PERRY_ANIMATION_TRACE") != nil
    nonisolated(unsafe) private static var traceCount = 0

    /// Tells the delegate the animation stopped, once.
    static func stopped(_ animation: CAAnimation, on layer: CALayer, finished: Bool) {
        guard animation.state.values["__perry.stopped"] == nil else { return }
        animation.state.values["__perry.stopped"] = NSNumber.make(bool: true)
        if traced {
            typealias Get = @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer?) -> UnsafeMutableRawPointer?
            let send = unsafeBitCast(ObjCRuntime.msgSend, to: Get.self)
            func className(_ object: UnsafeMutableRawPointer?) -> String {
                guard let object, let cls = send(object, ObjCRuntime.selector("class")),
                      let text = send(cls, ObjCRuntime.selector("description")) else { return "none" }
                return String(objCArgument: text)
            }
            let delegate = animation.state.delegate
            let line = "perry: animation stopped: \(className(animation.objcObject)), delegate \(className(delegate?.objcObject)), "
                + "responds \(delegate?.responds(to: "animationDidStop:finished:") ?? false)\n"
            _ = line.withCString { Glibc.write(2, $0, strlen($0)) }
        }
        guard let delegate = animation.state.delegate, delegate.responds(to: "animationDidStop:finished:") else { return }
        delegate.sendAnimationDidStop(animation, finished: finished)
    }

    private static func notify(_ animation: CAAnimation, _ selector: String) {
        guard let delegate = animation.state.delegate, delegate.responds(to: selector) else { return }
        delegate.sendAnimationDidStart(animation)
    }
}

/// Running the action for a changed property, as Core Animation does
/// within a transaction.
enum Actions {
    /// Whether a change to the layer may have an action: its delegate gives
    /// them, or it is a standalone layer already drawn.
    static func wanted(for layer: CALayer) -> Bool {
        guard !CATransaction.disableActions() else { return false }
        let state = layer.state
        if let delegate = state.delegate { return ActionKeys.responds(delegate, ActionKeys.actionForLayer) }
        return state.rendered && state.superlayer != nil
    }

    /// Asks the layer for the action for `key` and runs it: an animation
    /// with no values of its own animates from the old value.
    static func run(for layer: CALayer, key: String, from old: AnimatedValue) {
        // A layer of a class that keeps CALayer's -actionForKey: is asked
        // directly, without making the key an NSString and back.
        let overridden = ActionKeys.overridesActionForKey(layer.objcObject)
        guard let action = overridden ? layer.sendActionForKey(key) : layer.action(forKey: key), !action.is(NSNull.self) else { return }
        if let animation = action.as(CAAnimation.self) {
            let values = animation.state.values
            if values["fromValue"] == nil, values["toValue"] == nil, values["byValue"] == nil {
                animation.setFromValue(old.boxed())
            }
            if animation.keyPath() == nil { animation.setKeyPath(key) }
            layer.addAnimation(animation, forKey: key)
            return
        }
        if action.responds(to: "runActionForKey:object:arguments:") { action.sendRunAction(forKey: key, object: layer, arguments: nil) }
    }
}

/// Telling the live view the layer tree has changed, so it draws a frame.
enum Compositing {
    nonisolated(unsafe) static var dirty = true
    nonisolated(unsafe) static var handler: (@convention(c) () -> Void)?
    nonisolated(unsafe) private static var pending = false
    /// Bumped by each change to any layer. A layer keeps the generation of
    /// its own last change, so what was drawn of it and its sublayers at a
    /// later one still shows the same thing.
    nonisolated(unsafe) static var generation: UInt = 0
    /// The generation of the last change that isn't known to be one layer's.
    nonisolated(unsafe) static var unattributed: UInt = 0

    /// Something changed, which may show in any layer.
    static func changed() {
        generation &+= 1
        unattributed = generation
        notify()
    }

    /// What `layer` draws has changed.
    static func changed(_ layer: CALayer) {
        generation &+= 1
        layer.state.changedGeneration = generation
        notify()
    }

    /// Where `layer` shows in its superlayer, or whether it does, has
    /// changed: it still draws the same, as when a scroll view moves it.
    static func moved(_ layer: CALayer) {
        generation &+= 1
        layer.state.movedGeneration = generation
        notify()
    }

    /// The generation of the last change to what `layer` and its sublayers
    /// draw, within the layer.
    static func lastChange(in layer: CALayer) -> UInt {
        let state = layer.state
        // Pixels written in place, and a delegate that is asked whether its
        // drawing has changed, aren't told of: any change may be theirs.
        if let contents = state.contents, SurfaceContents.seed(of: contents) != nil { return generation }
        if let delegate = state.delegate, ActionKeys.responds(delegate, ActionKeys.contentChanged) { return generation }
        var last = max(state.changedGeneration, unattributed)
        func include(_ inner: CALayer) { last = max(last, inner.state.movedGeneration, lastChange(in: inner)) }
        if let mask = state.mask { include(mask) }
        state.sublayers.forEach(include)
        return last
    }

    /// Has a frame drawn.
    static func notify() {
        dirty = true
        guard let handler, !pending else { return }
        pending = true
        Dispatch.onMain {
            pending = false
            handler()
        }
    }
}

/// UIKit's display registers a function to hear of changes to layers.
@c(_PerryCASetChangeHandler)
public func PerryCASetChangeHandler(_ handler: (@convention(c) () -> Void)?) { Compositing.handler = handler }

/// Whether the layers have changed since the last frame, or animate.
@c(_PerryCANeedsDisplay)
public func PerryCANeedsDisplay() -> Bool {
    defer { Compositing.dirty = false }
    return Compositing.dirty || Presentation.animating
}

/// Transforms from a value, by name, as an animation of "transform"
/// applies its numbers.
final class ValueFunctionState {
    var name = ""
}

@ObjCClass("CAValueFunction")
open class CAValueFunction: NSObject {
    var state = ValueFunctionState()

    @ObjCMethod("init") public required override init() { super.init() }

    @ObjCClassMethod("functionWithName:")
    static func function(_ cls: ObjCClass, name: String) -> NSObject {
        let function = cls.object.allocated().initialized().unsafeCast(to: CAValueFunction.self)
        function.state.name = name
        return function
    }

    @ObjCMethod("name") func name() -> String { state.name }

    func transform(_ value: Double) -> CATransform3D {
        switch state.name {
        case "rotateX": return .rotation(value, 1, 0, 0)
        case "rotateY": return .rotation(value, 0, 1, 0)
        case "rotateZ": return .rotation(value, 0, 0, 1)
        case "scale": return .scale(value, value, value)
        case "scaleX": return .scale(value, 1, 1)
        case "scaleY": return .scale(1, value, 1)
        case "scaleZ": return .scale(1, 1, value)
        case "translateX": return .translation(value, 0, 0)
        case "translateY": return .translation(0, value, 0)
        case "translateZ": return .translation(0, 0, value)
        default: return .identity
        }
    }
}

extension NSObject {
    @ObjCMethod("actionForKey:") func sendActionForKey(_ key: String) -> NSObject?
    @ObjCMethod("animationDidStart:") func sendAnimationDidStart(_ animation: CAAnimation)
    @ObjCMethod("animationDidStop:finished:") func sendAnimationDidStop(_ animation: CAAnimation, finished: Bool)
}

/// What asking layers and their delegates for actions needs, made once:
/// the selectors, and an NSString for each key, as a layer's properties
/// change many times a frame.
enum ActionKeys {
    nonisolated(unsafe) static let respondsToSelector = ObjCRuntime.selector("respondsToSelector:")
    nonisolated(unsafe) static let actionForLayer = ObjCRuntime.selector("actionForLayer:forKey:")
    nonisolated(unsafe) static let actionForKey = ObjCRuntime.selector("actionForKey:")
    /// Each key's NSString, kept for good.
    private static let strings = Mutex<[String: UInt]>([:])
    nonisolated(unsafe) static let drawInContext = ObjCRuntime.selector("drawInContext:")
    nonisolated(unsafe) static let displayLayer = ObjCRuntime.selector("displayLayer:")
    nonisolated(unsafe) static let drawsLayer = ObjCRuntime.selector("_perryDrawsLayer:")
    nonisolated(unsafe) static let drawLayerInContext = ObjCRuntime.selector("drawLayer:inContext:")
    nonisolated(unsafe) static let contentChanged = ObjCRuntime.selector("_perryLayerContentChanged:")
    /// Whether each layer class overrides -actionForKey:.
    private static let overriding = Mutex<[UInt: Bool]>([:])
    /// Whether each layer class overrides -drawInContext:.
    private static let drawing = Mutex<[UInt: Bool]>([:])

    /// Whether `object` responds to `selector`, without wrapping it.
    static func responds(_ object: UnsafeMutableRawPointer, _ selector: UnsafeRawPointer?) -> Bool {
        typealias Send = @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer?, UnsafeRawPointer?) -> Bool
        return unsafeBitCast(ObjCRuntime.msgSend, to: Send.self)(object, respondsToSelector, selector)
    }

    /// The key as an NSString that lives as long as the program.
    static func string(_ key: String) -> UnsafeMutableRawPointer? {
        let found = strings.withLock { $0[key] }
        if let found { return UnsafeMutableRawPointer(bitPattern: found) }
        guard let made = key.objCOwnedReturnValue() else { return nil }
        let address = UInt(bitPattern: made)
        // Another thread may have made one first: theirs is kept.
        let stored = strings.withLock { table -> UInt in
            if let existing = table[key] { return existing }
            table[key] = address
            return address
        }
        if stored != address { ObjCRuntime.release(made) }
        return UnsafeMutableRawPointer(bitPattern: stored)
    }

    static func overridesDrawInContext(_ layer: UnsafeMutableRawPointer) -> Bool {
        guard let cls = ObjCRuntime.objectClass(layer) else { return true }
        let key = UInt(bitPattern: cls)
        if let known = drawing.withLock({ $0[key] }) { return known }
        let overrides = Methods.implementation(cls, drawInContext) != Methods.implementation(CALayer.objCClass.pointer, drawInContext)
        drawing.withLock { $0[key] = overrides }
        return overrides
    }

    nonisolated(unsafe) static let display = ObjCRuntime.selector("display")
    private static let displaying = Mutex<[UInt: Bool]>([:])

    /// Whether the layer's class has its own -display, which then shows
    /// the layer its own way (Texture's layers draw on other threads).
    static func overridesDisplay(_ layer: UnsafeMutableRawPointer) -> Bool {
        guard let cls = ObjCRuntime.objectClass(layer) else { return false }
        let key = UInt(bitPattern: cls)
        if let known = displaying.withLock({ $0[key] }) { return known }
        let overrides = Methods.implementation(cls, display) != Methods.implementation(CALayer.objCClass.pointer, display)
        displaying.withLock { $0[key] = overrides }
        return overrides
    }

    static func overridesActionForKey(_ layer: UnsafeMutableRawPointer) -> Bool {
        guard let cls = ObjCRuntime.objectClass(layer) else { return true }
        let key = UInt(bitPattern: cls)
        if let known = overriding.withLock({ $0[key] }) { return known }
        let overrides = Methods.implementation(cls, actionForKey) != Methods.implementation(CALayer.objCClass.pointer, actionForKey)
        overriding.withLock { $0[key] = overrides }
        return overrides
    }
}
