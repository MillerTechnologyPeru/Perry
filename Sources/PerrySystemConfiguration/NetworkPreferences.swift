import FoundationEssentials
import Glibc
import PerryObjCInterop

@ObjCWrapper("NSDictionary")
class PreferencesDictionary: NSObject {
    @ObjCClassMethod("dictionaryWithContentsOfFile:")
    static func make(contentsOfFile path: String) -> PreferencesDictionary?
    @ObjCMethod("objectForKey:")
    func object(forKey key: NSObject) -> NSObject?
}

@ObjCWrapper("NSNumber")
class PreferencesNumber: NSObject {
    @ObjCClassMethod("numberWithBool:")
    static func make(bool: Bool) -> PreferencesNumber
}

/// Linux exposes the wireless radio state through rfkill. With no wireless
/// radios there is no airplane mode to enable.
private func hostAirplaneMode() -> Bool {
    let root = "/sys/class/rfkill"
    let entries = (try? FileManager.default.contentsOfDirectory(atPath: root)) ?? []
    func value(_ file: String) -> String? {
        guard let data = try? Data(contentsOf: URL(filePath: file)) else { return nil }
        return String(decoding: data, as: UTF8.self).split(whereSeparator: \.isWhitespace).first.map(String.init)
    }
    let radios = entries.map { root + "/" + $0 }.filter {
        let type = value($0 + "/type")
        return type == "wlan" || type == "wwan"
    }
    return !radios.isEmpty && radios.allSatisfy {
        value($0 + "/soft") == "1" || value($0 + "/hard") == "1"
    }
}

final class PreferencesState {
    let path: String
    let lock = Lock()
    var values: PreferencesDictionary?
    var airplaneMode: PreferencesNumber?
    var callback: UnsafeRawPointer?
    var info: UnsafeRawPointer?
    var release: (@convention(c) (UnsafeRawPointer?) -> Void)?
    var queue: UnsafeMutableRawPointer?

    init(preferencesID: String?) {
        let id = preferencesID ?? "preferences.plist"
        path = id.hasPrefix("/") ? id : "/Library/Preferences/SystemConfiguration/" + id
        synchronize()
    }

    func synchronize() {
        let root = getenv("PERRY_DARWIN_ROOT").map { String(cString: $0) } ?? ""
        let file = !root.isEmpty && access(root + path, F_OK) == 0 ? root + path : path
        let dictionary = access(file, F_OK) == 0 ? PreferencesDictionary.make(contentsOfFile: file) : nil
        let mode = path.hasSuffix("/com.apple.radios.plist") ? PreferencesNumber.make(bool: hostAirplaneMode()) : nil
        lock.withLock {
            values = dictionary
            airplaneMode = mode
        }
    }

    func releaseInfo() {
        if let info { release?(info) }
        info = nil
        release = nil
    }

    deinit { releaseInfo() }
}

@ObjCClass("__SCPreferences")
open class SCPreferences: NSObject {
    static let states = StateTable<PreferencesState>()

    @ObjCMethod("dealloc")
    func dealloc() {
        Self.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: SCPreferences.objCClass.pointer)
    }
}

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
    let object = NSObject(SCPreferences.objCClass.pointer).newInstance()
    let id = preferencesID.map { String(objCArgument: UnsafeMutableRawPointer(mutating: $0)) }
    SCPreferences.states.set(object.objcObject, PreferencesState(preferencesID: id))
    return object.objCOwnedReturnValue()
}

@c(_SCPreferencesGetValue)
public func SCPreferencesGetValue(_ preferences: UnsafeMutableRawPointer?, _ key: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let state = SCPreferences.states[preferences], let key else { return nil }
    return state.lock.withLock {
        if let value = state.values?.object(forKey: NSObject(key)) { return value.objcObject }
        if String(objCArgument: key) == "AirplaneMode" { return state.airplaneMode?.objcObject }
        return nil
    }
}

@c(_SCPreferencesSynchronize)
public func SCPreferencesSynchronize(_ preferences: UnsafeMutableRawPointer?) {
    SCPreferences.states[preferences]?.synchronize()
}

@c(_SCPreferencesSetCallback)
public func SCPreferencesSetCallback(
    _ preferences: UnsafeMutableRawPointer?, _ callback: UnsafeRawPointer?, _ context: UnsafeRawPointer?
) -> Bool {
    guard let state = SCPreferences.states[preferences] else { return false }
    typealias Retain = @convention(c) (UnsafeRawPointer?) -> UnsafeRawPointer?
    typealias Release = @convention(c) (UnsafeRawPointer?) -> Void
    state.lock.withLock {
        state.releaseInfo()
        state.callback = callback
        guard let context, callback != nil else { return }
        let stride = MemoryLayout<UnsafeRawPointer>.size
        var info = context.load(fromByteOffset: stride, as: UnsafeRawPointer?.self)
        if let retain = context.load(fromByteOffset: 2 * stride, as: UnsafeRawPointer?.self) {
            info = darwinCallable(unsafeBitCast(retain, to: Retain.self))(info)
        }
        state.info = info
        if let release = context.load(fromByteOffset: 3 * stride, as: UnsafeRawPointer?.self) {
            state.release = darwinCallable(unsafeBitCast(release, to: Release.self))
        }
    }
    return true
}

@c(_SCPreferencesSetDispatchQueue)
public func SCPreferencesSetDispatchQueue(_ preferences: UnsafeMutableRawPointer?, _ queue: UnsafeMutableRawPointer?) -> Bool {
    guard let state = SCPreferences.states[preferences] else { return false }
    state.lock.withLock { state.queue = queue }
    return true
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
