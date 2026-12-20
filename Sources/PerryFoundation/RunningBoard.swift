import Glibc
import PerryObjCInterop

// RunningBoard assertions keep an application's process executing while it
// performs work in the background. Perry's host process already runs without
// suspension, so a local assertion records its target, attributes and lifetime.

private final class RunningBoardTarget {
    let pid: Int32
    init(_ pid: Int32) { self.pid = pid }
}

@ObjCClass("RBSTarget")
public final class RBSTarget: NSObject {
    override public class func didDefineObjCClass(_ cls: ObjCClass) {
        NSObject.registerObjCCategoryStorageAllocated(cls)
    }

    var pid: Int32? { Storage.get(objcObject, as: RunningBoardTarget.self)?.pid }

    @ObjCClassMethod("targetWithPid:")
    static func target(_ cls: ObjCClass, pid: Int32) -> RBSTarget? {
        guard let object = Storage.allocate(cls.pointer) else { return nil }
        Storage.set(object, RunningBoardTarget(pid))
        return RBSTarget(objCOwned: object)
    }

    @ObjCClassMethod("currentProcess")
    static func currentProcess(_ cls: ObjCClass) -> RBSTarget? { target(cls, pid: getpid()) }

    @ObjCMethod("dealloc")
    func dealloc() {
        Storage.set(objcObject, nil)
        ObjC.superDealloc(objcObject, from: RBSTarget.objCClass.storage)
    }
}

@ObjCClass("RBSAttribute")
public class RBSAttribute: NSObject {}

private final class RunningBoardDomain {
    let domain: String
    let name: String

    init(domain: String, name: String) {
        self.domain = domain
        self.name = name
    }
}

@ObjCClass("RBSDomainAttribute")
public final class RBSDomainAttribute: RBSAttribute {
    override public class func didDefineObjCClass(_ cls: ObjCClass) {
        NSObject.registerObjCCategoryStorageAllocated(cls)
    }

    private var value: RunningBoardDomain? { Storage.get(objcObject, as: RunningBoardDomain.self) }

    @ObjCClassMethod("attributeWithDomain:name:")
    static func attribute(_ cls: ObjCClass, domain: String, name: String) -> RBSDomainAttribute? {
        guard let object = Storage.allocate(cls.pointer) else { return nil }
        Storage.set(object, RunningBoardDomain(domain: domain, name: name))
        return RBSDomainAttribute(objCOwned: object)
    }

    @ObjCMethod("domain") func domain() -> String? { value?.domain }
    @ObjCMethod("name") func name() -> String? { value?.name }

    @ObjCMethod("dealloc")
    func dealloc() {
        Storage.set(objcObject, nil)
        ObjC.superDealloc(objcObject, from: RBSDomainAttribute.objCClass.storage)
    }
}

private final class RunningBoardAssertion {
    enum Lifetime { case pending, acquired, invalidated }

    let explanation: String
    let target: RBSTarget
    let attributes: NSArray
    let monitor = Monitor()
    var lifetime = Lifetime.pending

    init(explanation: String, target: RBSTarget, attributes: NSArray) {
        self.explanation = explanation
        self.target = target
        self.attributes = attributes
    }
}

@ObjCClass("RBSAssertion")
public final class RBSAssertion: NSObject {
    override public class func didDefineObjCClass(_ cls: ObjCClass) {
        NSObject.registerObjCCategoryStorageAllocated(cls)
    }

    private var value: RunningBoardAssertion? { Storage.get(objcObject, as: RunningBoardAssertion.self) }

    @ObjCMethod("initWithExplanation:target:attributes:")
    func initialize(explanation: String, target: RBSTarget, attributes: NSArray) -> Self {
        Storage.set(objcObject, RunningBoardAssertion(explanation: explanation, target: target, attributes: attributes))
        return self
    }

    @ObjCMethod("explanation") func explanation() -> String? { value?.explanation }
    @ObjCMethod("target") func target() -> RBSTarget? { value?.target }
    @ObjCMethod("attributes") func attributes() -> NSArray? { value?.attributes }

    @ObjCMethod("acquireWithError:")
    func acquire(error: UnsafeMutablePointer<id?>?) -> Bool {
        if let value, value.target.pid == getpid() {
            let acquired = value.monitor.locked {
                guard value.lifetime != .invalidated else { return false }
                value.lifetime = .acquired
                return true
            }
            if acquired { return true }
        }
        error?.pointee = Errors.autoreleased(domain: Strings.autoreleased("RBSAssertionErrorDomain"), code: 1,
                                            description: "Assertion target or lifetime is invalid")
        return false
    }

    @ObjCMethod("isValid")
    func isValid() -> Bool {
        guard let value else { return false }
        return value.monitor.locked { value.lifetime == .acquired }
    }

    @ObjCMethod("invalidate")
    func invalidate() {
        guard let value else { return }
        value.monitor.locked { value.lifetime = .invalidated }
    }

    @ObjCMethod("dealloc")
    func dealloc() {
        invalidate()
        Storage.set(objcObject, nil)
        ObjC.superDealloc(objcObject, from: RBSAssertion.objCClass.storage)
    }
}
