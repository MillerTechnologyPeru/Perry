import Glibc
import PerryObjCInterop

/// Whether an interface is a Wi-Fi one.
func isWireless(_ name: String) -> Bool {
    let path = "/sys/class/net/\(name)"
    return access(path + "/phy80211", F_OK) == 0 || access(path + "/wireless", F_OK) == 0
}

private final class InterfaceProperties {
    let name: UnsafeMutableRawPointer?
    let type: UnsafeMutableRawPointer?
    let displayName: UnsafeMutableRawPointer?

    init(name: String) {
        let wireless = isWireless(name)
        self.name = name.objCOwnedReturnValue()
        type = (wireless ? "IEEE80211" : "Ethernet").objCOwnedReturnValue()
        displayName = (wireless ? "Wi-Fi" : name).objCOwnedReturnValue()
    }

    deinit {
        ObjCRuntime.release(name)
        ObjCRuntime.release(type)
        ObjCRuntime.release(displayName)
    }
}

@ObjCClass("__SCNetworkInterface")
open class SCNetworkInterface: NSObject {
    fileprivate static let properties = StateTable<InterfaceProperties>()

    @ObjCMethod("dealloc")
    func dealloc() {
        Self.properties.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: SCNetworkInterface.objCClass.pointer)
    }
}

@c(_SCNetworkInterfaceCopyAll)
public func SCNetworkInterfaceCopyAll() -> UnsafeMutableRawPointer? {
    var head: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&head) == 0 else { return nil }
    defer { freeifaddrs(head) }

    var names = Set<String>()
    var entry = head
    while let current = entry {
        let interface = current.pointee
        entry = interface.ifa_next
        guard interface.ifa_flags & UInt32(IFF_LOOPBACK) == 0,
              interface.ifa_addr?.pointee.sa_family == sa_family_t(AF_PACKET),
              let name = interface.ifa_name else { continue }
        names.insert(String(cString: name))
    }

    let interfaces = names.sorted().map { name in
        let interface = NSObject(SCNetworkInterface.objCClass.pointer).newInstance()
        SCNetworkInterface.properties.set(interface.objcObject, InterfaceProperties(name: name))
        return interface.objCOwnedReturnValue()
    }
    return makeInterfaceArray(consuming: interfaces)
}

func makeInterfaceArray(consuming interfaces: [UnsafeMutableRawPointer?]) -> UnsafeMutableRawPointer? {
    defer { interfaces.forEach { ObjCRuntime.release($0) } }
    typealias MakeArray = @convention(c) (
        UnsafeMutableRawPointer?, UnsafeRawPointer?, UnsafePointer<UnsafeMutableRawPointer?>?, UInt
    ) -> UnsafeMutableRawPointer?
    return interfaces.withUnsafeBufferPointer { objects in
        let makeArray = unsafeBitCast(ObjCRuntime.msgSend, to: MakeArray.self)
        let array = makeArray(ObjCRuntime.classObject("NSArray"),
                              ObjCRuntime.selector("arrayWithObjects:count:"),
                              objects.baseAddress, UInt(objects.count))
        return ObjCRuntime.retain(array)
    }
}

@c(_SCNetworkInterfaceGetBSDName)
public func SCNetworkInterfaceGetBSDName(_ interface: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    SCNetworkInterface.properties[interface]?.name
}

@c(_SCNetworkInterfaceGetInterfaceType)
public func SCNetworkInterfaceGetInterfaceType(_ interface: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    SCNetworkInterface.properties[interface]?.type
}

@c(_SCNetworkInterfaceGetLocalizedDisplayName)
public func SCNetworkInterfaceGetLocalizedDisplayName(_ interface: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    SCNetworkInterface.properties[interface]?.displayName
}

@c(_SCNetworkInterfaceGetInterface)
public func SCNetworkInterfaceGetInterface(_ interface: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    // The host interfaces exposed here are the base links.
    nil
}
