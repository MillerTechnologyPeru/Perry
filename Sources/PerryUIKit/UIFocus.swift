import CPerryGeometry
import PerryObjCInterop

// Focus and menu systems. iOS gives a focus system only where a keyboard or
// pointer moves focus between items (iPad with a keyboard, Mac Catalyst,
// tvOS); like an iPhone, no environment has one here. Focus effects are kept
// as made, for the views that ask for them. The menu systems exist, but iOS
// apps here have no main menu bar or context menu builder to rebuild.

@ObjCClass("UIFocusSystem")
open class UIFocusSystem: NSObject {
    /// No environment has a focus system here.
    @ObjCClassMethod("focusSystemForEnvironment:")
    static func focusSystem(for environment: NSObject?) -> UIFocusSystem? { nil }

    @ObjCMethod("focusedItem") func focusedItem() -> NSObject? { nil }
    @ObjCMethod("requestFocusUpdateToEnvironment:") func requestFocusUpdate(to environment: NSObject?) {}
    @ObjCMethod("updateFocusIfNeeded") func updateFocusIfNeeded() {}

    /// Whether `other` is `environment` or within it: found by following
    /// other's parentFocusEnvironment, or its superviews for views.
    @ObjCClassMethod("environment:containsEnvironment:")
    static func environment(_ environment: NSObject?, contains other: NSObject?) -> Bool {
        guard let environment, var current = other else { return false }
        for _ in 0..<1024 {
            if current.objcObject == environment.objcObject { return true }
            let parent: NSObject?
            if current.responds(to: "parentFocusEnvironment") {
                parent = current.sendParentFocusEnvironment()
            } else if let view = current.as(UIView.self) {
                parent = view.superview()
            } else {
                parent = nil
            }
            guard let parent else { return false }
            current = parent
        }
        return false
    }
}

extension NSObject {
    @ObjCMethod("parentFocusEnvironment") func sendParentFocusEnvironment() -> NSObject?
}

@ObjCClass("UIFocusEffect")
open class UIFocusEffect: NSObject {
    @ObjCMethod("init") public required override init() { super.init() }

    @ObjCClassMethod("effect") static func effect(_ cls: ObjCClass) -> NSObject { cls.object.allocated().initialized() }

    /// A plain effect has nothing to change, so a copy is the effect.
    @ObjCMethod("copyWithZone:") func copy(zone: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer { ObjCRuntime.retain(objcObject)! }
}

/// UIFocusHaloEffectPosition: automatic 0, outside 1, inside 2.
@ObjCClass("UIFocusHaloEffect")
open class UIFocusHaloEffect: UIFocusEffect {
    var rect = CGRect(x: 0, y: 0, width: 0, height: 0)
    var cornerRadius: CGFloat = 0
    var curve: String?
    var path: NSObject?
    /// Not retained, as Darwin's are weak.
    let container = WeakObject()
    let reference = WeakObject()
    var haloPosition = 0

    @ObjCMethod("init") public required init() { super.init() }

    @ObjCClassMethod("effectWithRect:")
    static func effect(rect: CGRect) -> UIFocusHaloEffect {
        let effect = UIFocusHaloEffect()
        effect.rect = rect
        return effect
    }

    @ObjCClassMethod("effectWithRoundedRect:cornerRadius:curve:")
    static func effect(roundedRect rect: CGRect, cornerRadius: CGFloat, curve: String?) -> UIFocusHaloEffect {
        let effect = UIFocusHaloEffect()
        (effect.rect, effect.cornerRadius, effect.curve) = (rect, cornerRadius, curve)
        return effect
    }

    @ObjCClassMethod("effectWithPath:")
    static func effect(path: NSObject?) -> UIFocusHaloEffect {
        let effect = UIFocusHaloEffect()
        effect.path = path
        return effect
    }

    @ObjCMethod("containerView") func containerView() -> NSObject? { container.object.map { NSObject($0) } }
    @ObjCMethod("setContainerView:") func setContainerView(_ view: NSObject?) { container.object = view?.objcObject }
    @ObjCMethod("referenceView") func referenceView() -> NSObject? { reference.object.map { NSObject($0) } }
    @ObjCMethod("setReferenceView:") func setReferenceView(_ view: NSObject?) { reference.object = view?.objcObject }
    @ObjCMethod("position") func position() -> Int { haloPosition }
    @ObjCMethod("setPosition:") func setPosition(_ position: Int) { haloPosition = position }

    @ObjCMethod("copyWithZone:")
    func copyHalo(zone: UnsafeMutableRawPointer?) -> UIFocusHaloEffect {
        let copy = UIFocusHaloEffect()
        (copy.rect, copy.cornerRadius, copy.curve, copy.path, copy.haloPosition) = (rect, cornerRadius, curve, path, haloPosition)
        copy.container.object = container.object
        copy.reference.object = reference.object
        return copy
    }

    @ObjCMethod("isEqual:")
    func isEqual(_ other: NSObject?) -> Bool {
        guard let other, let halo = other.as(UIFocusHaloEffect.self) else { return false }
        return halo.rect == rect && halo.cornerRadius == cornerRadius && halo.curve == curve
            && halo.path?.objcObject == path?.objcObject && halo.haloPosition == haloPosition
            && halo.container.object == container.object && halo.reference.object == reference.object
    }
}

@ObjCClass("UIMenuSystem")
open class UIMenuSystem: NSObject {
    @ObjCMethod("init") public required override init() { super.init() }

    nonisolated(unsafe) static let main = UIMenuSystem()
    nonisolated(unsafe) static let context = UIMenuSystem()

    @ObjCClassMethod("mainSystem") static func mainSystem() -> UIMenuSystem { main }
    @ObjCClassMethod("contextSystem") static func contextSystem() -> UIMenuSystem { context }

    /// There is no main menu bar or context menu builder to rebuild here.
    @ObjCMethod("setNeedsRebuild") func setNeedsRebuild() {}
    @ObjCMethod("setNeedsRevalidate") func setNeedsRevalidate() {}
}
