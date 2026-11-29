import CPerryGeometry
import Glibc
import PerryObjCInterop

// SpriteKit's actions, run by the view's frames after the scene's -update:.
// Like SceneKit's (SceneKitActions.swift), an action is a definition with
// a duration, timing mode and speed, and each run of it on a node has a
// runner that hands back the time it did not use once it is done.

indirect enum SKActionDef {
    case move(CGPoint, by: Bool)
    /// To one of x and y, the other left as it is.
    case moveAxis(x: CGFloat?, y: CGFloat?)
    case rotate(CGFloat, by: Bool)
    case scale(x: CGFloat, y: CGFloat, by: Bool)
    case scaleAxis(x: CGFloat?, y: CGFloat?)
    /// A scale that makes a sprite this size.
    case scaleToSize(CGSize)
    /// A sprite's width and height, to or by; nil leaves one as it is.
    case resize(width: CGFloat?, height: CGFloat?, by: Bool)
    case fade(CGFloat, by: Bool)
    /// A sprite's colour (nil keeps its own) and how much it is blended.
    case colorize(NSObject?, blend: CGFloat)
    /// The node's speed.
    case speed(CGFloat, by: Bool)
    case hide(Bool)
    case wait
    case sequence([SKAction])
    case group([SKAction])
    case repeatCount(SKAction, Int)
    case forever(SKAction)
    case remove
    case block(ObjCBlock)
    case custom(ObjCBlock)
    /// A sprite's texture, each of the textures in turn; `resize` gives the sprite each one's size, and `restore`
    /// gives it back the texture it had once they have been shown.
    case animate([SKTexture], resize: Bool, restore: Bool)
    case setTexture(SKTexture?, resize: Bool)
    /// A sound file's, which takes as long as it plays when the action waits for it; nothing plays it yet.
    case sound(String, wait: Bool)
    case nothing
}

final class SKActionState: ObjectState {
    var def = SKActionDef.nothing
    var duration = 0.0
    /// SKActionTimingMode: linear 0, ease in 1, ease out 2, ease in ease out 3.
    var timing = 0
    /// How an archived action moves through its time: its archive's timing mode, which SpriteKit reports as
    /// linear once it is read.
    var curve: Int?
    var speed: CGFloat = 1
    /// A wait's: how much longer or shorter than its duration, at most, a run of it may be (in all).
    var range = 0.0
}

@ObjCClass("SKAction")
open class SKAction: NSObject {
    static let states = StateTable<SKActionState>()
    var action: SKActionState { SKAction.states[objcObject] }

    @ObjCMethod("dealloc")
    func dealloc() {
        SKAction.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: SKAction.objCClass.pointer)
    }

    static func make(_ def: SKActionDef, duration: Double? = nil) -> SKAction {
        let made = SKAction.objCClass.object.allocated().unsafeCast(to: SKAction.self)
        made.action.def = def
        made.action.duration = max(duration ?? SKAction.duration(of: def), 0)
        return made
    }

    /// The time a sequence, group or repeat takes, from its actions': none for one that repeats forever.
    static func duration(of def: SKActionDef) -> Double {
        switch def {
        case .sequence(let actions): return actions.reduce(0) { $0 + $1.action.duration }
        case .group(let actions): return actions.map { $0.action.duration }.max() ?? 0
        case .repeatCount(let inner, let count): return inner.action.duration * Double(max(count, 0))
        default: return 0
        }
    }

    @ObjCMethod("init") func initialize() -> Self { self }

    /// The same action again: its definition, whose actions are shared (an action does not change once made),
    /// its time and how it takes it.
    @ObjCMethod("copyWithZone:")
    func copy(zone: UnsafeMutableRawPointer?) -> SKAction {
        let from = action
        let made = SKAction.make(from.def, duration: from.duration)
        (made.action.timing, made.action.curve, made.action.speed, made.action.range) = (from.timing, from.curve, from.speed, from.range)
        return made
    }

    @ObjCClassMethod("animateWithTextures:timePerFrame:")
    static func animate(_ cls: ObjCClass, textures: NSArray, timePerFrame: Double) -> SKAction {
        animate(cls, textures: textures, timePerFrame: timePerFrame, resize: false, restore: false)
    }
    @ObjCClassMethod("animateWithTextures:timePerFrame:resize:restore:")
    static func animate(_ cls: ObjCClass, textures: NSArray, timePerFrame: Double, resize: Bool, restore: Bool) -> SKAction {
        let list = textures.elements.filter { $0.is(SKTexture.self) }.map { $0.unsafeCast(to: SKTexture.self) }
        return make(.animate(list, resize: resize, restore: restore), duration: timePerFrame * Double(list.count))
    }
    @ObjCClassMethod("setTexture:")
    static func setTexture(_ cls: ObjCClass, texture: SKTexture?) -> SKAction { make(.setTexture(texture, resize: false)) }
    @ObjCClassMethod("setTexture:resize:")
    static func setTexture(_ cls: ObjCClass, texture: SKTexture?, resize: Bool) -> SKAction { make(.setTexture(texture, resize: resize)) }

    @ObjCClassMethod("moveBy:duration:")
    static func move(_ cls: ObjCClass, by delta: CGPoint, duration: Double) -> SKAction { make(.move(delta, by: true), duration: duration) }
    @ObjCClassMethod("moveToX:duration:")
    static func move(_ cls: ObjCClass, toX x: CGFloat, duration: Double) -> SKAction { make(.moveAxis(x: x, y: nil), duration: duration) }
    @ObjCClassMethod("moveToY:duration:")
    static func move(_ cls: ObjCClass, toY y: CGFloat, duration: Double) -> SKAction { make(.moveAxis(x: nil, y: y), duration: duration) }
    @ObjCClassMethod("scaleXTo:duration:")
    static func scale(_ cls: ObjCClass, xTo x: CGFloat, duration: Double) -> SKAction { make(.scaleAxis(x: x, y: nil), duration: duration) }
    @ObjCClassMethod("scaleYTo:duration:")
    static func scale(_ cls: ObjCClass, yTo y: CGFloat, duration: Double) -> SKAction { make(.scaleAxis(x: nil, y: y), duration: duration) }
    @ObjCClassMethod("scaleToSize:duration:")
    static func scale(_ cls: ObjCClass, toSize size: CGSize, duration: Double) -> SKAction { make(.scaleToSize(size), duration: duration) }
    @ObjCClassMethod("resizeToWidth:height:duration:")
    static func resize(_ cls: ObjCClass, toWidth width: CGFloat, height: CGFloat, duration: Double) -> SKAction {
        make(.resize(width: width, height: height, by: false), duration: duration)
    }
    @ObjCClassMethod("resizeToWidth:duration:")
    static func resize(_ cls: ObjCClass, toWidth width: CGFloat, duration: Double) -> SKAction { make(.resize(width: width, height: nil, by: false), duration: duration) }
    @ObjCClassMethod("resizeToHeight:duration:")
    static func resize(_ cls: ObjCClass, toHeight height: CGFloat, duration: Double) -> SKAction {
        make(.resize(width: nil, height: height, by: false), duration: duration)
    }
    @ObjCClassMethod("resizeByWidth:height:duration:")
    static func resize(_ cls: ObjCClass, byWidth width: CGFloat, height: CGFloat, duration: Double) -> SKAction {
        make(.resize(width: width, height: height, by: true), duration: duration)
    }
    @ObjCClassMethod("colorizeWithColor:colorBlendFactor:duration:")
    static func colorize(_ cls: ObjCClass, color: NSObject?, colorBlendFactor blend: CGFloat, duration: Double) -> SKAction {
        make(.colorize(color, blend: blend), duration: duration)
    }
    @ObjCClassMethod("colorizeWithColorBlendFactor:duration:")
    static func colorize(_ cls: ObjCClass, colorBlendFactor blend: CGFloat, duration: Double) -> SKAction { make(.colorize(nil, blend: blend), duration: duration) }
    @ObjCClassMethod("speedTo:duration:")
    static func speed(_ cls: ObjCClass, to speed: CGFloat, duration: Double) -> SKAction { make(.speed(speed, by: false), duration: duration) }
    @ObjCClassMethod("speedBy:duration:")
    static func speed(_ cls: ObjCClass, by speed: CGFloat, duration: Double) -> SKAction { make(.speed(speed, by: true), duration: duration) }
    @ObjCClassMethod("waitForDuration:withRange:")
    static func wait(_ cls: ObjCClass, duration: Double, withRange range: Double) -> SKAction {
        let made = make(.wait, duration: duration)
        made.action.range = max(range, 0)
        return made
    }

    @ObjCClassMethod("moveTo:duration:")
    static func move(_ cls: ObjCClass, to point: CGPoint, duration: Double) -> SKAction { make(.move(point, by: false), duration: duration) }
    @ObjCClassMethod("moveByX:y:duration:")
    static func move(_ cls: ObjCClass, byX x: CGFloat, y: CGFloat, duration: Double) -> SKAction {
        make(.move(CGPoint(x: x, y: y), by: true), duration: duration)
    }
    @ObjCClassMethod("rotateToAngle:duration:")
    static func rotate(_ cls: ObjCClass, toAngle angle: CGFloat, duration: Double) -> SKAction { make(.rotate(angle, by: false), duration: duration) }
    /// The short way round is the way the angle says here.
    @ObjCClassMethod("rotateToAngle:duration:shortestUnitArc:")
    static func rotate(_ cls: ObjCClass, toAngle angle: CGFloat, duration: Double, shortestUnitArc: Bool) -> SKAction {
        make(.rotate(angle, by: false), duration: duration)
    }
    @ObjCClassMethod("rotateByAngle:duration:")
    static func rotate(_ cls: ObjCClass, byAngle angle: CGFloat, duration: Double) -> SKAction { make(.rotate(angle, by: true), duration: duration) }
    @ObjCClassMethod("scaleTo:duration:")
    static func scale(_ cls: ObjCClass, to scale: CGFloat, duration: Double) -> SKAction { make(.scale(x: scale, y: scale, by: false), duration: duration) }
    @ObjCClassMethod("scaleBy:duration:")
    static func scale(_ cls: ObjCClass, by scale: CGFloat, duration: Double) -> SKAction { make(.scale(x: scale, y: scale, by: true), duration: duration) }
    @ObjCClassMethod("scaleXTo:y:duration:")
    static func scale(_ cls: ObjCClass, toX x: CGFloat, y: CGFloat, duration: Double) -> SKAction { make(.scale(x: x, y: y, by: false), duration: duration) }
    @ObjCClassMethod("scaleXBy:y:duration:")
    static func scale(_ cls: ObjCClass, byX x: CGFloat, y: CGFloat, duration: Double) -> SKAction { make(.scale(x: x, y: y, by: true), duration: duration) }

    @ObjCClassMethod("fadeInWithDuration:")
    static func fadeIn(_ cls: ObjCClass, duration: Double) -> SKAction { make(.fade(1, by: false), duration: duration) }
    @ObjCClassMethod("fadeOutWithDuration:")
    static func fadeOut(_ cls: ObjCClass, duration: Double) -> SKAction { make(.fade(0, by: false), duration: duration) }
    @ObjCClassMethod("fadeAlphaTo:duration:")
    static func fadeAlpha(_ cls: ObjCClass, to alpha: CGFloat, duration: Double) -> SKAction { make(.fade(alpha, by: false), duration: duration) }
    @ObjCClassMethod("fadeAlphaBy:duration:")
    static func fadeAlpha(_ cls: ObjCClass, by alpha: CGFloat, duration: Double) -> SKAction { make(.fade(alpha, by: true), duration: duration) }
    @ObjCClassMethod("hide") static func hide(_ cls: ObjCClass) -> SKAction { make(.hide(true)) }
    @ObjCClassMethod("unhide") static func unhide(_ cls: ObjCClass) -> SKAction { make(.hide(false)) }
    @ObjCClassMethod("waitForDuration:") static func wait(_ cls: ObjCClass, duration: Double) -> SKAction { make(.wait, duration: duration) }

    @ObjCClassMethod("sequence:")
    static func sequence(_ cls: ObjCClass, actions: NSArray) -> SKAction { make(.sequence(actions.elements.map { $0.unsafeCast(to: SKAction.self) })) }
    @ObjCClassMethod("group:")
    static func group(_ cls: ObjCClass, actions: NSArray) -> SKAction { make(.group(actions.elements.map { $0.unsafeCast(to: SKAction.self) })) }
    @ObjCClassMethod("repeatAction:count:")
    static func repeatAction(_ cls: ObjCClass, action: SKAction, count: Int) -> SKAction { make(.repeatCount(action, count)) }
    @ObjCClassMethod("repeatActionForever:")
    static func repeatForever(_ cls: ObjCClass, action: SKAction) -> SKAction { make(.forever(action)) }
    @ObjCClassMethod("removeFromParent") static func removeFromParent(_ cls: ObjCClass) -> SKAction { make(.remove) }
    /// A sound file's action: as long as the sound when it waits for it (a WAV file's length is known), and
    /// nothing plays it yet.
    @ObjCClassMethod("playSoundFileNamed:waitForCompletion:")
    static func playSound(_ cls: ObjCClass, fileNamed name: String?, waitForCompletion wait: Bool) -> SKAction {
        guard let name else { return make(.nothing) }
        return make(.sound(name, wait: wait), duration: wait ? SKActions.soundLength(name) : 0)
    }
    @ObjCClassMethod("runBlock:") static func run(_ cls: ObjCClass, block: ObjCBlock) -> SKAction { make(.block(block)) }
    @ObjCClassMethod("customActionWithDuration:actionBlock:")
    static func custom(_ cls: ObjCClass, duration: Double, actionBlock: ObjCBlock) -> SKAction { make(.custom(actionBlock), duration: duration) }

    @ObjCMethod("duration") func duration() -> Double { action.duration }
    @ObjCMethod("setDuration:") func setDuration(_ duration: Double) { action.duration = max(duration, 0) }
    @ObjCMethod("timingMode") func timingMode() -> Int { action.timing }
    @ObjCMethod("setTimingMode:") func setTimingMode(_ mode: Int) { action.timing = mode }
    @ObjCMethod("speed") func speed() -> CGFloat { action.speed }
    @ObjCMethod("setSpeed:") func setSpeed(_ speed: CGFloat) { action.speed = speed }

    @ObjCMethod("reversedAction")
    func reversedAction() -> SKAction {
        let state = action
        let def: SKActionDef
        switch state.def {
        case .move(let p, true): def = .move(CGPoint(x: -p.x, y: -p.y), by: true)
        case .resize(let width, let height, true): def = .resize(width: width.map { -$0 }, height: height.map { -$0 }, by: true)
        case .speed(let delta, true): def = .speed(-delta, by: true)
        case .animate(let textures, let resize, let restore): def = .animate(textures.reversed(), resize: resize, restore: restore)
        case .rotate(let a, true): def = .rotate(-a, by: true)
        case .scale(let x, let y, true): def = .scale(x: 1 / x, y: 1 / y, by: true)
        case .fade(let a, true): def = .fade(-a, by: true)
        case .fade(1, false): def = .fade(0, by: false)
        case .fade(0, false): def = .fade(1, by: false)
        case .hide(let hide): def = .hide(!hide)
        case .sequence(let actions): def = .sequence(actions.reversed().map { $0.reversedAction() })
        case .group(let actions): def = .group(actions.map { $0.reversedAction() })
        case .repeatCount(let inner, let count): def = .repeatCount(inner.reversedAction(), count)
        case .forever(let inner): def = .forever(inner.reversedAction())
        default: def = state.def
        }
        let made = SKAction.make(def, duration: state.duration)
        made.action.timing = state.timing
        made.action.curve = state.curve
        made.action.speed = state.speed
        made.action.range = state.range
        return made
    }
}

final class SKRunning {
    let key: String?
    let action: SKAction
    let runner: SKRunner
    let completion: ObjCBlock?

    init(key: String?, action: SKAction, completion: ObjCBlock?) {
        self.key = key
        self.action = action
        runner = SKRunner(action)
        self.completion = completion
    }
}

final class SKRunner {
    private let action: SKAction
    private var elapsed = 0.0
    private var lastProgress: CGFloat = 0
    private var started = false
    private var start = (position: CGPoint.zero, rotation: CGFloat(0), scaleX: CGFloat(1), scaleY: CGFloat(1), alpha: CGFloat(1))
    private var startSize = CGSize.zero, startBlend: CGFloat = 0, startSpeed: CGFloat = 1
    private var startColor: (Double, Double, Double, Double)?
    private var startTexture: SKTexture?
    /// A wait's length this run, its range taken.
    private var length = 0.0
    private var children: [SKRunner] = []
    private var index = 0
    private var finishedChildren: [Double?] = []
    private var repeated = 0

    init(_ action: SKAction) { self.action = action }

    /// Moves the action on by `dt` seconds; nil while it goes on, else the time it did not need.
    func advance(_ node: SKNode, _ dt: Double) -> Double? {
        let speed = Double(action.action.speed)
        guard speed > 0 else { return nil }
        guard let left = run(node, dt * speed) else { return nil }
        return left / speed
    }

    private func run(_ node: SKNode, _ dt: Double) -> Double? {
        switch action.action.def {
        case .hide(let hide):
            node.node.hidden = hide
            return dt
        case .remove:
            node.removeFromParent()
            return dt
        case .nothing: return dt
        case .setTexture(let texture, let resize):
            node.node.texture = texture
            if resize, let texture { node.node.size = texture.state.size }
            return dt
        case .sound(_, false): return dt
        case .block(let block):
            typealias Invoke = @convention(c) (UnsafeMutableRawPointer) -> Void
            SKActions.trace("\(node.describedByObject()) runs a block")
            block.function(as: Invoke.self)(block.object)
            return dt
        case .sequence(let actions):
            if children.isEmpty { children = actions.map(SKRunner.init) }
            var left = dt
            while index < children.count {
                guard let remaining = children[index].advance(node, left) else { return nil }
                left = remaining
                index += 1
            }
            return left
        case .group(let actions):
            if children.isEmpty {
                children = actions.map(SKRunner.init)
                finishedChildren = Array(repeating: nil, count: children.count)
            }
            var allDone = true, leftover = dt
            for i in children.indices {
                if finishedChildren[i] == nil { finishedChildren[i] = children[i].advance(node, dt) }
                if let left = finishedChildren[i] { leftover = min(leftover, left) } else { allDone = false }
            }
            return allDone ? leftover : nil
        case .repeatCount(let inner, let count): return runRepeat(node, dt, inner, count: count)
        case .forever(let inner): return runRepeat(node, dt, inner, count: nil)
        case .move, .moveAxis, .rotate, .scale, .scaleAxis, .scaleToSize, .resize, .fade, .colorize, .speed, .wait, .custom, .animate, .sound:
            return runInterval(node, dt)
        }
    }

    private func runRepeat(_ node: SKNode, _ dt: Double, _ inner: SKAction, count: Int?) -> Double? {
        var left = dt, spins = 0
        while count.map({ repeated < $0 }) ?? true {
            if children.isEmpty { children = [SKRunner(inner)] }
            guard let remaining = children[0].advance(node, left) else { return nil }
            children = []
            repeated += 1
            // An action that takes no time must not spin: once a frame.
            if remaining >= left { spins += 1; if spins > 1 { return nil } }
            left = remaining
        }
        return left
    }

    private func runInterval(_ node: SKNode, _ dt: Double) -> Double? {
        let state = action.action
        if !started {
            started = true
            let n = node.node
            start = (n.position, n.zRotation, n.xScale, n.yScale, n.alpha)
            (startSize, startBlend, startSpeed, startTexture) = (n.size, n.colorBlendFactor, n.speed, n.texture)
            startColor = n.color.flatMap { SKRenderer.components($0) }
            length = max(state.duration + (state.range > 0 ? Double.random(in: -state.range / 2...state.range / 2) : 0), 0)
        }
        let duration = length
        var step = dt
        if duration > 0 {
            step = min(dt, duration - elapsed)
            elapsed += step
        }
        let linear = duration > 0 ? CGFloat(elapsed / duration) : 1
        let p: CGFloat
        switch state.curve ?? state.timing {
        case 1: p = linear * linear
        case 2: p = 1 - (1 - linear) * (1 - linear)
        case 3: p = linear * linear * (3 - 2 * linear)
        default: p = linear
        }
        apply(node, p, elapsed: elapsed)
        if duration <= 0 || elapsed >= duration {
            if case .animate(_, _, true) = state.def, node.is(SKSpriteNode.self) { node.node.texture = startTexture }
            return dt - step
        }
        return nil
    }

    private func apply(_ node: SKNode, _ p: CGFloat, elapsed: Double) {
        let n = node.node
        let step = p - lastProgress
        lastProgress = p
        switch action.action.def {
        case .move(let v, let by):
            n.position = by ? CGPoint(x: n.position.x + v.x * step, y: n.position.y + v.y * step)
                : CGPoint(x: start.position.x + (v.x - start.position.x) * p, y: start.position.y + (v.y - start.position.y) * p)
        case .moveAxis(let x, let y):
            if let x { n.position.x = start.position.x + (x - start.position.x) * p }
            if let y { n.position.y = start.position.y + (y - start.position.y) * p }
        case .scaleAxis(let x, let y):
            if let x { n.xScale = start.scaleX + (x - start.scaleX) * p }
            if let y { n.yScale = start.scaleY + (y - start.scaleY) * p }
        case .scaleToSize(let size):
            // From the sprite's unscaled size (a node's frame's for others).
            guard startSize.width > 0, startSize.height > 0 else { break }
            n.xScale = start.scaleX + (size.width / startSize.width - start.scaleX) * p
            n.yScale = start.scaleY + (size.height / startSize.height - start.scaleY) * p
        case .resize(let width, let height, let by):
            if let width { n.size.width = by ? n.size.width + width * step : startSize.width + (width - startSize.width) * p }
            if let height { n.size.height = by ? n.size.height + height * step : startSize.height + (height - startSize.height) * p }
        case .colorize(let color, let blend):
            n.colorBlendFactor = startBlend + (blend - startBlend) * p
            if let color, let to = SKRenderer.components(color.objcObject) {
                let from = startColor ?? (1, 1, 1, 1), f = Double(p)
                let mixed = Platform.color(red: CGFloat(from.0 + (to.0 - from.0) * f), green: CGFloat(from.1 + (to.1 - from.1) * f),
                                           blue: CGFloat(from.2 + (to.2 - from.2) * f), alpha: CGFloat(from.3 + (to.3 - from.3) * f))
                SKSupport.replace(&n.color, with: mixed?.objcObject)
            }
        case .speed(let value, let by):
            n.speed = by ? n.speed + value * step : startSpeed + (value - startSpeed) * p
        case .rotate(let angle, let by):
            n.zRotation = by ? n.zRotation + angle * step : start.rotation + (angle - start.rotation) * p
        case .scale(let x, let y, let by):
            if by {
                n.xScale *= pow(x, step)
                n.yScale *= pow(y, step)
            } else {
                n.xScale = start.scaleX + (x - start.scaleX) * p
                n.yScale = start.scaleY + (y - start.scaleY) * p
            }
        case .fade(let a, let by):
            n.alpha = by ? n.alpha + a * step : start.alpha + (a - start.alpha) * p
        case .custom(let block):
            typealias Invoke = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer?, CGFloat) -> Void
            block.function(as: Invoke.self)(block.object, node.objcObject, CGFloat(elapsed))
        case .animate(let textures, let resize, _):
            guard !textures.isEmpty, node.is(SKSpriteNode.self) else { break }
            let texture = textures[min(Int(p * CGFloat(textures.count)), textures.count - 1)]
            if n.texture !== texture {
                n.texture = texture
                if resize { n.size = texture.state.size }
            }
        default: break
        }
    }
}

enum SKActions {
    /// With PERRY_SPRITEKIT_TRACE set, the actions nodes are given, the blocks they run and the scenes shown are
    /// written to standard error.
    nonisolated(unsafe) static let tracing = getenv("PERRY_SPRITEKIT_TRACE") != nil

    /// A WAV file's length in seconds, by its header: its data's size over its bytes a second. 0 for another kind
    /// of file, or one not in the main bundle.
    static func soundLength(_ name: String) -> Double {
        guard let path = SKArchives.path(named: name, type: "wav"), let bytes = SCNFile.read(path), bytes.count > 12,
              bytes[0..<4].elementsEqual("RIFF".utf8), bytes[8..<12].elementsEqual("WAVE".utf8) else { return 0 }
        func word(_ at: Int) -> Int { (0..<4).reduce(0) { $0 | Int(bytes[at + $1]) << (8 * $1) } }
        var at = 12, rate = 0
        while at + 8 <= bytes.count {
            let id = String(decoding: bytes[at..<at + 4], as: UTF8.self), size = word(at + 4)
            if id == "fmt ", at + 16 <= bytes.count { rate = word(at + 16) }
            if id == "data" { return rate > 0 ? Double(size) / Double(rate) : 0 }
            at += 8 + size + (size & 1)
        }
        return 0
    }

    static func trace(_ message: @autoclosure () -> String) {
        guard tracing else { return }
        let line = "perry: SpriteKit: \(message())\n"
        line.withCString { _ = write(2, $0, strlen($0)) }
    }

    static func describe(_ action: SKAction) -> String {
        let state = action.action
        func list(_ actions: [SKAction]) -> String { actions.map(describe).joined(separator: ", ") }
        switch state.def {
        case .sequence(let actions): return "sequence [\(list(actions))]"
        case .group(let actions): return "group [\(list(actions))]"
        case .repeatCount(let inner, let count): return "repeat \(count) (\(describe(inner)))"
        case .forever(let inner): return "forever (\(describe(inner)))"
        case .move, .moveAxis: return "move \(state.duration)s"
        case .rotate: return "rotate \(state.duration)s"
        case .scale, .scaleAxis, .scaleToSize: return "scale \(state.duration)s"
        case .resize: return "resize \(state.duration)s"
        case .colorize: return "colorize \(state.duration)s"
        case .speed: return "speed \(state.duration)s"
        case .setTexture: return "set texture"
        case .sound(let name, _): return "sound \(name)"
        case .fade: return "fade \(state.duration)s"
        case .wait: return "wait \(state.duration)s"
        case .hide: return "hide"
        case .remove: return "remove"
        case .block: return "block"
        case .custom: return "custom \(state.duration)s"
        case .animate: return "animate \(state.duration)s"
        case .nothing: return "nothing"
        }
    }

    /// Moves every node's actions on by `dt` seconds, parents first.
    static func advance(_ node: SKNode, _ dt: Double) {
        let state = node.node
        if !state.paused, !state.running.isEmpty {
            var finished: [SKRunning] = []
            for run in state.running where run.runner.advance(node, dt) != nil { finished.append(run) }
            state.running.removeAll { run in finished.contains { $0 === run } }
            for run in finished {
                guard let completion = run.completion else { continue }
                typealias Invoke = @convention(c) (UnsafeMutableRawPointer) -> Void
                completion.function(as: Invoke.self)(completion.object)
            }
        }
        guard !state.paused else { return }
        for child in state.children { advance(child.unsafeCast(to: SKNode.self), dt) }
    }
}

@ObjCCategory("SKNodeActions")
extension SKNode {
    private func start(_ action: SKAction?, key: String?, completion: ObjCBlock?) {
        guard let action else { return }
        SKActions.trace("\(describedByObject()) runs \(SKActions.describe(action))\(key.map { " as \($0)" } ?? "")")
        if let key { node.running.removeAll { $0.key == key } }
        node.running.append(SKRunning(key: key, action: action, completion: completion))
    }

    @ObjCMethod("runAction:") func runAction(_ action: SKAction?) { start(action, key: nil, completion: nil) }
    @ObjCMethod("runAction:withKey:") func runAction(_ action: SKAction?, withKey key: String?) { start(action, key: key, completion: nil) }
    @ObjCMethod("runAction:completion:") func runAction(_ action: SKAction?, completion: ObjCBlock?) { start(action, key: nil, completion: completion) }
    @ObjCMethod("removeAllActions") func removeAllActions() {
        if !node.running.isEmpty { SKActions.trace("\(describedByObject()) drops its \(node.running.count) actions") }
        node.running = []
    }
    @ObjCMethod("removeActionForKey:") func removeAction(forKey key: String) { node.running.removeAll { $0.key == key } }
    @ObjCMethod("hasActions") func hasActions() -> Bool { !node.running.isEmpty }
    @ObjCMethod("actionForKey:") func action(forKey key: String) -> SKAction? { node.running.first { $0.key == key }?.action }
}
