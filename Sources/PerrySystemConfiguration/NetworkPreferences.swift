import PerryObjCInterop

@ObjCClass("__SCPreferences")
open class SCPreferences: NSObject {}

@ObjCClass("__SCNetworkSet")
open class SCNetworkSet: NSObject {}

private final class ServiceProperties {
    let interface: UnsafeMutableRawPointer?

    init(interface: UnsafeMutableRawPointer?) {
        self.interface = ObjCRuntime.retain(interface)
    }

    deinit {
        ObjCRuntime.release(interface)
    }
}

@ObjCClass("__SCNetworkService")
open class SCNetworkService: NSObject {
    fileprivate static let properties = StateTable<ServiceProperties>()

    @ObjCMethod("dealloc")
    func dealloc() {
        Self.properties.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: SCNetworkService.objCClass.pointer)
    }
}

@c(_SCPreferencesCreate)
public func SCPreferencesCreate(
    _ allocator: UnsafeRawPointer?, _ name: UnsafeRawPointer?, _ preferencesID: UnsafeRawPointer?
) -> UnsafeMutableRawPointer? {
    SCPreferencesCreateWithAuthorization(allocator, name, preferencesID, nil)
}

@c(_SCPreferencesCreateWithAuthorization)
public func SCPreferencesCreateWithAuthorization(
    _ allocator: UnsafeRawPointer?, _ name: UnsafeRawPointer?, _ preferencesID: UnsafeRawPointer?,
    _ authorization: UnsafeRawPointer?
) -> UnsafeMutableRawPointer? {
    // This session exposes the host's current configuration through read APIs.
    NSObject(SCPreferences.objCClass.pointer).newInstance().objCOwnedReturnValue()
}

@c(_SCNetworkSetCopyCurrent)
public func SCNetworkSetCopyCurrent(_ preferences: UnsafeRawPointer?) -> UnsafeMutableRawPointer? {
    guard preferences != nil else { return nil }
    return NSObject(SCNetworkSet.objCClass.pointer).newInstance().objCOwnedReturnValue()
}

@c(_SCNetworkSetCopyServices)
public func SCNetworkSetCopyServices(_ networkSet: UnsafeRawPointer?) -> UnsafeMutableRawPointer? {
    guard networkSet != nil, let interfaces = SCNetworkInterfaceCopyAll() else { return nil }
    defer { ObjCRuntime.release(interfaces) }
    let list = NSObject(interfaces)
    let services = (0..<list.arrayCount()).map { index in
        let service = NSObject(SCNetworkService.objCClass.pointer).newInstance()
        SCNetworkService.properties.set(service.objcObject, ServiceProperties(interface: list.arrayObject(at: index)))
        return service.objCOwnedReturnValue()
    }
    return makeInterfaceArray(consuming: services)
}

@c(_SCNetworkServiceGetInterface)
public func SCNetworkServiceGetInterface(_ service: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    SCNetworkService.properties[service]?.interface
}

@c(_SCNetworkServiceGetServiceID)
public func SCNetworkServiceGetServiceID(_ service: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    SCNetworkInterfaceGetBSDName(SCNetworkServiceGetInterface(service))
}
