import PerryObjCInterop

// Which of an app's scenes an activation by target content identifier may
// go to and which it prefers: predicates over the identifier, by default
// any (TRUEPREDICATE) and none (FALSEPREDICATE), as Darwin's.

@ObjCWrapper("NSPredicate")
class NSPredicate: NSObject {
    @ObjCClassMethod("predicateWithValue:") static func make(value: Bool) -> NSPredicate
    @ObjCMethod("predicateFormat") func predicateFormat() -> String
}

@ObjCClass("UISceneActivationConditions")
open class UISceneActivationConditions: NSObject {
    var canActivate: NSObject = NSPredicate.make(value: true)
    var prefersToActivate: NSObject = NSPredicate.make(value: false)

    @ObjCMethod("init") public required override init() { super.init() }

    @ObjCClassMethod("supportsSecureCoding") static func supportsSecureCoding() -> Bool { true }

    @ObjCMethod("canActivateForTargetContentIdentifierPredicate") func canActivatePredicate() -> NSObject { canActivate }
    @ObjCMethod("setCanActivateForTargetContentIdentifierPredicate:")
    func setCanActivatePredicate(_ predicate: NSObject?) { canActivate = predicate ?? NSPredicate.make(value: true) }
    @ObjCMethod("prefersToActivateForTargetContentIdentifierPredicate") func prefersToActivatePredicate() -> NSObject { prefersToActivate }
    @ObjCMethod("setPrefersToActivateForTargetContentIdentifierPredicate:")
    func setPrefersToActivatePredicate(_ predicate: NSObject?) { prefersToActivate = predicate ?? NSPredicate.make(value: false) }

    @ObjCMethod("copyWithZone:")
    func copy(zone: UnsafeMutableRawPointer?) -> UISceneActivationConditions {
        let copy = UISceneActivationConditions()
        (copy.canActivate, copy.prefersToActivate) = (canActivate, prefersToActivate)
        return copy
    }

    @ObjCMethod("isEqual:")
    func isEqual(_ other: NSObject?) -> Bool {
        guard let other = other?.as(UISceneActivationConditions.self) else { return false }
        return other.canActivate.sendIsEqual(canActivate) && other.prefersToActivate.sendIsEqual(prefersToActivate)
    }

    @ObjCMethod("hash") func hash() -> UInt { canActivate.sendHash() ^ prefersToActivate.sendHash() }

    @ObjCMethod("encodeWithCoder:")
    func encode(with coder: NSObject) {
        coder.sendEncodeObject(canActivate, forKey: "canActivateForTargetContentIdentifierPredicate")
        coder.sendEncodeObject(prefersToActivate, forKey: "prefersToActivateForTargetContentIdentifierPredicate")
    }

    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject) {
        super.init()
        let decoded = Coder(coder: coder)
        if let predicate = decoded.object("canActivateForTargetContentIdentifierPredicate") { canActivate = predicate }
        if let predicate = decoded.object("prefersToActivateForTargetContentIdentifierPredicate") { prefersToActivate = predicate }
    }
}

extension NSObject {
    @ObjCMethod("hash") func sendHash() -> UInt
}
