import PerryObjCInterop

// SpriteKit's transitions between scenes. A transition keeps its duration
// and whether it pauses the scenes, for an app that reads them back; a view
// given one presents the incoming scene at once, without the effect.

final class SKTransitionState: ObjectState {
    var duration = 0.0
    var pausesIncomingScene = true
    var pausesOutgoingScene = true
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

    static func make(_ cls: ObjCClass, duration: Double) -> SKTransition {
        let transition = cls.object.allocated().unsafeCast(to: SKTransition.self)
        transition.state.duration = duration
        return transition
    }

    @ObjCClassMethod("crossFadeWithDuration:")
    static func crossFade(_ cls: ObjCClass, duration: Double) -> SKTransition { make(cls, duration: duration) }
    @ObjCClassMethod("fadeWithDuration:")
    static func fade(_ cls: ObjCClass, duration: Double) -> SKTransition { make(cls, duration: duration) }
    @ObjCClassMethod("fadeWithColor:duration:")
    static func fade(_ cls: ObjCClass, color: NSObject?, duration: Double) -> SKTransition { make(cls, duration: duration) }
    @ObjCClassMethod("flipHorizontalWithDuration:")
    static func flipHorizontal(_ cls: ObjCClass, duration: Double) -> SKTransition { make(cls, duration: duration) }
    @ObjCClassMethod("flipVerticalWithDuration:")
    static func flipVertical(_ cls: ObjCClass, duration: Double) -> SKTransition { make(cls, duration: duration) }
    @ObjCClassMethod("revealWithDirection:duration:")
    static func reveal(_ cls: ObjCClass, direction: Int, duration: Double) -> SKTransition { make(cls, duration: duration) }
    @ObjCClassMethod("moveInWithDirection:duration:")
    static func moveIn(_ cls: ObjCClass, direction: Int, duration: Double) -> SKTransition { make(cls, duration: duration) }
    @ObjCClassMethod("pushWithDirection:duration:")
    static func push(_ cls: ObjCClass, direction: Int, duration: Double) -> SKTransition { make(cls, duration: duration) }
    @ObjCClassMethod("doorsOpenHorizontalWithDuration:")
    static func doorsOpenHorizontal(_ cls: ObjCClass, duration: Double) -> SKTransition { make(cls, duration: duration) }
    @ObjCClassMethod("doorsOpenVerticalWithDuration:")
    static func doorsOpenVertical(_ cls: ObjCClass, duration: Double) -> SKTransition { make(cls, duration: duration) }
    @ObjCClassMethod("doorsCloseHorizontalWithDuration:")
    static func doorsCloseHorizontal(_ cls: ObjCClass, duration: Double) -> SKTransition { make(cls, duration: duration) }
    @ObjCClassMethod("doorsCloseVerticalWithDuration:")
    static func doorsCloseVertical(_ cls: ObjCClass, duration: Double) -> SKTransition { make(cls, duration: duration) }
    @ObjCClassMethod("doorwayWithDuration:")
    static func doorway(_ cls: ObjCClass, duration: Double) -> SKTransition { make(cls, duration: duration) }
    @ObjCClassMethod("transitionWithCIFilter:duration:")
    static func filter(_ cls: ObjCClass, filter: NSObject?, duration: Double) -> SKTransition { make(cls, duration: duration) }

    @ObjCMethod("pausesIncomingScene") func pausesIncomingScene() -> Bool { state.pausesIncomingScene }
    @ObjCMethod("setPausesIncomingScene:") func setPausesIncomingScene(_ pauses: Bool) { state.pausesIncomingScene = pauses }
    @ObjCMethod("pausesOutgoingScene") func pausesOutgoingScene() -> Bool { state.pausesOutgoingScene }
    @ObjCMethod("setPausesOutgoingScene:") func setPausesOutgoingScene(_ pauses: Bool) { state.pausesOutgoingScene = pauses }
}
