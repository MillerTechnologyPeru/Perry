import PerryObjCInterop

// CAPackage: layers and animations a program loads from a Core Animation
// archive (a .caar file or the data of one), whose root layer it shows.
// Those archives' format is not read here, so a package loads with an empty
// root layer: a program that holds one (Swift Playgrounds' accessory views)
// goes on, showing nothing for it.

@ObjCClass("CAPackage")
open class CAPackage: NSObject {
    /// The root layer: a layer with no sublayers.
    var root: NSObject?

    @ObjCMethod("init") public required override init() { super.init() }

    private static func make(_ cls: ObjCClass) -> CAPackage {
        let package = cls.object.allocated().initialized().unsafeCast(to: CAPackage.self)
        package.root = ObjCClass(named: "CALayer").object.allocated().initialized()
        return package
    }

    @ObjCClassMethod("packageWithContentsOfURL:type:options:error:")
    static func package(_ cls: ObjCClass, contentsOf url: NSObject?, type: String?, options: NSObject?,
                        error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> CAPackage? {
        make(cls)
    }

    @ObjCClassMethod("packageWithData:type:options:error:")
    static func package(_ cls: ObjCClass, data: NSObject?, type: String?, options: NSObject?,
                        error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> CAPackage? {
        make(cls)
    }

    @ObjCMethod("rootLayer") func rootLayer() -> NSObject? { root }

    /// An object the package published by name: none is.
    @ObjCMethod("publishedObjectWithName:") func publishedObject(named name: String?) -> NSObject? { nil }

    @ObjCMethod("isGeometryFlipped") func isGeometryFlipped() -> Bool { false }
}

/// The kinds of package a program asks to load.
@ObjCConstants
enum PackageTypes {
    static let kCAPackageTypeArchive = "com.apple.coreanimation-archive"
    static let kCAPackageTypeCAMLFile = "com.apple.coreanimation-caml"
    static let kCAPackageTypeCAMLBundle = "com.apple.coreanimation-caml-bundle"
}

// MARK: Layer states

final class CAStateStorage {
    var name: String?
    var basedOn: String?
    var elements: [NSObject] = []
    var enabled = true
    var initial = false
}

/// A named configuration of a layer and its state elements.
@ObjCClass("CAState")
open class CAState: NSObject {
    static let states = ObjectStates { CAStateStorage() }
    var state: CAStateStorage { CAState.states[objcObject] }

    @ObjCMethod("dealloc")
    func dealloc() {
        CAState.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: CAState.objCClass.pointer)
    }

    @ObjCMethod("name") func name() -> String? { state.name }
    @ObjCMethod("setName:") func setName(_ name: String?) { state.name = name }
    @ObjCMethod("basedOn") func basedOn() -> String? { state.basedOn }
    @ObjCMethod("setBasedOn:") func setBasedOn(_ name: String?) { state.basedOn = name }
    @ObjCMethod("isEnabled") func isEnabled() -> Bool { state.enabled }
    @ObjCMethod("setEnabled:") func setEnabled(_ value: Bool) { state.enabled = value }
    @ObjCMethod("isInitial") func isInitial() -> Bool { state.initial }
    @ObjCMethod("setInitial:") func setInitial(_ value: Bool) { state.initial = value }
    @ObjCMethod("elements") func elements() -> NSObject { NSMutableArray.of(state.elements) }
    @ObjCMethod("setElements:") func setElements(_ elements: NSArray?) { state.elements = elements?.elements ?? [] }
    @ObjCMethod("addElement:") func addElement(_ element: NSObject) { state.elements.append(element) }
    @ObjCMethod("removeElement:")
    func removeElement(_ element: NSObject) { state.elements.removeAll { $0.objcObject == element.objcObject } }
}

/// State elements address a layer weakly, so a layer owning states does not
/// retain itself through them.
final class CAStateElementStorage {
    let target = WeakObject()
    var source: NSObject?
    var keyPath: String?
    var value: NSObject?
}

@ObjCClass("CAStateElement")
open class CAStateElement: NSObject {
    static let elements = ObjectStates { CAStateElementStorage() }
    var element: CAStateElementStorage { CAStateElement.elements[objcObject] }

    @ObjCMethod("dealloc")
    func dealloc() {
        CAStateElement.elements.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: CAStateElement.objCClass.pointer)
    }

    @ObjCMethod("target") func target() -> NSObject? { element.target.object.map { NSObject($0) } }
    @ObjCMethod("setTarget:") func setTarget(_ target: NSObject?) { element.target.object = target?.objcObject }
    @ObjCMethod("source") func source() -> NSObject? { element.source }
    @ObjCMethod("setSource:") func setSource(_ source: NSObject?) { element.source = source }
    @ObjCMethod("apply:") func apply(_ undo: NSMutableArray?) {}
}

/// A state element that sets one of its target's key paths, recording the
/// previous value when the controller supplies an undo array.
@ObjCClass("CAStateSetValue")
open class CAStateSetValue: CAStateElement {
    @ObjCMethod("keyPath") func keyPath() -> String? { element.keyPath }
    @ObjCMethod("setKeyPath:") func setKeyPath(_ value: String?) { element.keyPath = value }
    @ObjCMethod("value") func value() -> NSObject? { element.value }
    @ObjCMethod("setValue:") func setValue(_ value: NSObject?) { element.value = value }

    @ObjCMethod("apply:")
    override func apply(_ undo: NSMutableArray?) {
        guard let target = target(), let keyPath = element.keyPath else { return }
        if let undo {
            let inverse = CAStateSetValue.objCClass.object.allocated().initialized().unsafeCast(to: CAStateSetValue.self)
            inverse.setTarget(target)
            inverse.setKeyPath(keyPath)
            inverse.setValue(target.stateValue(forKeyPath: keyPath))
            undo.add(inverse)
        }
        target.setStateValue(element.value, forKeyPath: keyPath)
    }
}

extension NSObject {
    @ObjCMethod("apply:") func applyStateElement(_ undo: NSMutableArray?)
    @ObjCMethod("valueForKeyPath:") func stateValue(forKeyPath keyPath: String) -> NSObject?
    @ObjCMethod("setValue:forKeyPath:") func setStateValue(_ value: NSObject?, forKeyPath keyPath: String)
}

@ObjCCategory("LayerStates")
extension CALayer {
    @ObjCMethod("states") func layerStates() -> NSObject? { state.values["states"] }
    @ObjCMethod("setStates:") func setLayerStates(_ states: NSObject?) { state.values["states"] = states }
    @ObjCMethod("stateWithName:")
    func stateWithName(_ name: String?) -> CAState? {
        layerStates()?.as(NSArray.self)?.elements.compactMap { $0.as(CAState.self) }.first { $0.name() == name }
    }
}

final class CAStateControllerStorage {
    struct Change {
        let layer: WeakObject
        let state: CAState
        let undo: NSMutableArray
    }
    var layer: CALayer?
    var changes: [UnsafeMutableRawPointer: Change] = [:]
    let delegate = WeakObject()
}

/// Selects named layer states and restores the preceding values when a new
/// state is selected. Values are applied to the model layer immediately.
@ObjCClass("CAStateController")
open class CAStateController: NSObject {
    static let controllers = ObjectStates { CAStateControllerStorage() }
    var controller: CAStateControllerStorage { CAStateController.controllers[objcObject] }

    @ObjCMethod("initWithLayer:")
    func initialize(layer: CALayer?) -> Self {
        controller.layer = layer
        return self
    }

    @ObjCMethod("dealloc")
    func dealloc() {
        CAStateController.controllers.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: CAStateController.objCClass.pointer)
    }

    @ObjCMethod("layer") func layer() -> CALayer? { controller.layer }
    @ObjCMethod("delegate") func delegate() -> NSObject? { controller.delegate.object.map { NSObject($0) } }
    @ObjCMethod("setDelegate:") func setDelegate(_ delegate: NSObject?) { controller.delegate.object = delegate?.objcObject }
    @ObjCMethod("stateOfLayer:")
    func state(of layer: CALayer) -> CAState? {
        guard let change = controller.changes[layer.objcObject], change.layer.object == layer.objcObject else { return nil }
        return change.state
    }

    @ObjCMethod("setState:ofLayer:")
    func setState(_ state: CAState?, of layer: CALayer) {
        if let change = controller.changes.removeValue(forKey: layer.objcObject), change.layer.object == layer.objcObject {
            for element in change.undo.elements.reversed() { element.applyStateElement(nil) }
        }
        guard let state, state.isEnabled() else { return }
        let undo = NSMutableArray.empty()
        var chain: [CAState] = []
        var visited = Set<UnsafeMutableRawPointer>()
        var current: CAState? = state
        while let value = current, visited.insert(value.objcObject).inserted {
            if value.isEnabled() { chain.append(value) }
            current = value.basedOn().flatMap { layer.stateWithName($0) }
        }
        for value in chain.reversed() {
            for element in value.state.elements { element.applyStateElement(undo) }
        }
        controller.changes[layer.objcObject] = .init(layer: WeakObject(layer.objcObject), state: state, undo: undo)
    }

    @ObjCMethod("setState:ofLayer:transitionSpeed:")
    func setState(_ state: CAState?, of layer: CALayer, transitionSpeed speed: Float) { setState(state, of: layer) }

    @ObjCMethod("setInitialStatesOfLayer:")
    func setInitialStates(of layer: CALayer) {
        if let initial = layer.layerStates()?.as(NSArray.self)?.elements.compactMap({ $0.as(CAState.self) }).first(where: { $0.isInitial() }) {
            setState(initial, of: layer)
        }
        for child in layer.state.sublayers { setInitialStates(of: child) }
    }
    @ObjCMethod("setInitialStatesOfLayer:transitionSpeed:")
    func setInitialStates(of layer: CALayer, transitionSpeed speed: Float) { setInitialStates(of: layer) }
}
