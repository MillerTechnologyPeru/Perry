import PerryObjCInterop
import SpriteCore
import SpriteKitPrivate

// SpriteKit's transitions between scenes. A transition keeps its style, its
// duration and whether it pauses the scenes, as SpriteKitPrivate's
// TransitionStyle describes them, for an app that reads them back; a view
// given one presents the incoming scene at once, without the effect.

final class SKTransitionState: ObjectState {
    var style = TransitionStyle(.crossFade, duration: 0)
}

@ObjCClass("SKTransition")
open class SKTransition: NSObject {
    static let states = StateTable<SKTransitionState>()
    var state: SKTransitionState { SKTransition.states[objcObject] }

    @ObjCMethod("dealloc")
    func dealloc() {
        SKTransition.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: SKTransition.objCClass.pointer)
    }

    static func make(_ cls: ObjCClass, _ kind: TransitionStyle.Kind, duration: Double) -> SKTransition {
        let transition = cls.object.allocated().unsafeCast(to: SKTransition.self)
        transition.state.style = TransitionStyle(kind, duration: duration)
        return transition
    }

    /// The SDK's direction value as a code; one it has none of is up.
    static func code(_ direction: Int) -> TransitionDirectionCode { TransitionDirectionCode(rawValue: direction) ?? .up }

    @ObjCClassMethod("crossFadeWithDuration:")
    static func crossFade(_ cls: ObjCClass, duration: Double) -> SKTransition { make(cls, .crossFade, duration: duration) }
    @ObjCClassMethod("fadeWithDuration:")
    static func fade(_ cls: ObjCClass, duration: Double) -> SKTransition { make(cls, .fade(red: 0, green: 0, blue: 0, alpha: 1), duration: duration) }
    @ObjCClassMethod("fadeWithColor:duration:")
    static func fade(_ cls: ObjCClass, color: NSObject?, duration: Double) -> SKTransition {
        let c = color.flatMap { Color(object: $0.objcObject) } ?? Color(red: 0, green: 0, blue: 0, alpha: 1)
        return make(cls, .fade(red: c.red, green: c.green, blue: c.blue, alpha: c.alpha), duration: duration)
    }
    @ObjCClassMethod("flipHorizontalWithDuration:")
    static func flipHorizontal(_ cls: ObjCClass, duration: Double) -> SKTransition { make(cls, .flipHorizontal, duration: duration) }
    @ObjCClassMethod("flipVerticalWithDuration:")
    static func flipVertical(_ cls: ObjCClass, duration: Double) -> SKTransition { make(cls, .flipVertical, duration: duration) }
    @ObjCClassMethod("revealWithDirection:duration:")
    static func reveal(_ cls: ObjCClass, direction: Int, duration: Double) -> SKTransition { make(cls, .reveal(code(direction)), duration: duration) }
    @ObjCClassMethod("moveInWithDirection:duration:")
    static func moveIn(_ cls: ObjCClass, direction: Int, duration: Double) -> SKTransition { make(cls, .moveIn(code(direction)), duration: duration) }
    @ObjCClassMethod("pushWithDirection:duration:")
    static func push(_ cls: ObjCClass, direction: Int, duration: Double) -> SKTransition { make(cls, .push(code(direction)), duration: duration) }
    @ObjCClassMethod("doorsOpenHorizontalWithDuration:")
    static func doorsOpenHorizontal(_ cls: ObjCClass, duration: Double) -> SKTransition { make(cls, .doorsOpenHorizontal, duration: duration) }
    @ObjCClassMethod("doorsOpenVerticalWithDuration:")
    static func doorsOpenVertical(_ cls: ObjCClass, duration: Double) -> SKTransition { make(cls, .doorsOpenVertical, duration: duration) }
    @ObjCClassMethod("doorsCloseHorizontalWithDuration:")
    static func doorsCloseHorizontal(_ cls: ObjCClass, duration: Double) -> SKTransition { make(cls, .doorsCloseHorizontal, duration: duration) }
    @ObjCClassMethod("doorsCloseVerticalWithDuration:")
    static func doorsCloseVertical(_ cls: ObjCClass, duration: Double) -> SKTransition { make(cls, .doorsCloseVertical, duration: duration) }
    @ObjCClassMethod("doorwayWithDuration:")
    static func doorway(_ cls: ObjCClass, duration: Double) -> SKTransition { make(cls, .doorway, duration: duration) }
    @ObjCClassMethod("transitionWithCIFilter:duration:")
    static func filter(_ cls: ObjCClass, filter: NSObject?, duration: Double) -> SKTransition { make(cls, .crossFade, duration: duration) }  // A filter transition has no style of its own here.

    @ObjCMethod("pausesIncomingScene") func pausesIncomingScene() -> Bool { state.style.pausesIncomingScene }
    @ObjCMethod("setPausesIncomingScene:") func setPausesIncomingScene(_ pauses: Bool) { state.style.pausesIncomingScene = pauses }
    @ObjCMethod("pausesOutgoingScene") func pausesOutgoingScene() -> Bool { state.style.pausesOutgoingScene }
    @ObjCMethod("setPausesOutgoingScene:") func setPausesOutgoingScene(_ pauses: Bool) { state.style.pausesOutgoingScene = pauses }
}
