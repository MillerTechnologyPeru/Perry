import Glibc

// AMDeviceRef: an iPhone, iPad or iPod touch usbmuxd reports. A program only
// holds the reference, retains and releases it, and passes it back, so it is
// a CFData of a number (and a tag, to tell it from a service connection's),
// kept as long as the device is attached, for the program's own copies.

final class Device: @unchecked Sendable {
    /// The number the program's reference holds.
    let id: UInt32
    let udid: String
    /// 1 for USB, 2 for Wi-Fi (AMDeviceGetInterfaceType's).
    let interface: Int32
    /// The reference programs hold (+1, ours).
    let object: CFRef

    private let lock = Lock()
    private var device: Handle?
    private var client: Handle?
    private(set) var isConnected = false
    private(set) var hasSession = false

    init?(id: UInt32, udid: String, interface: Int32) {
        guard let object = CF.data(Devices.tag(.device, id)) else { return nil }
        (self.id, self.udid, self.interface, self.object) = (id, udid, interface, object)
    }

    // MARK: Connecting

    /// Opens the device and the lockdown client that reads its public values.
    func connect() -> Int32 {
        guard IMD.isAvailable, let deviceNew = IMD.deviceNew, let lockdownNew = IMD.lockdownNew else { return AMDError.notConnected }
        return lock.withLock {
            if isConnected { return AMDError.success }
            var opened: Handle?
            // IDEVICE_LOOKUP_USBMUX (1) or IDEVICE_LOOKUP_NETWORK (2).
            var status = udid.withCString { deviceNew(&opened, $0, interface == 2 ? 2 : 1) }
            guard status == 0, let opened else {
                mobileTrace("idevice_new \(udid): \(status)")
                return AMDError.notConnected
            }
            var made: Handle?
            status = "iTunes".withCString { lockdownNew(opened, &made, $0) }
            guard status == 0, let made else {
                mobileTrace("lockdownd_client_new \(udid): \(status)")
                _ = IMD.deviceFree?(opened)
                return IMD.error(fromLockdown: status)
            }
            (device, client, isConnected) = (opened, made, true)
            return AMDError.success
        }
    }

    func disconnect() -> Int32 {
        lock.withLock {
            closeLocked()
            return AMDError.success
        }
    }

    private func closeLocked() {
        if let client { _ = IMD.lockdownFree?(client) }
        if let device { _ = IMD.deviceFree?(device) }
        (client, device, isConnected, hasSession) = (nil, nil, false, false)
    }

    // MARK: Pairing and sessions

    func validatePairing() -> Int32 {
        withClient { client in IMD.lockdownValidatePair.map { IMD.error(fromLockdown: $0(client, nil)) } ?? AMDError.undefined }
    }

    func pair() -> Int32 {
        withClient { client in IMD.lockdownPair.map { IMD.error(fromLockdown: $0(client, nil)) } ?? AMDError.undefined }
    }

    func unpair() -> Int32 {
        withClient { client in IMD.lockdownUnpair.map { IMD.error(fromLockdown: $0(client, nil)) } ?? AMDError.undefined }
    }

    /// Starts a session: libimobiledevice's handshake checks the pairing and
    /// starts one, on a client of its own that replaces the first.
    func startSession() -> Int32 {
        guard let handshake = IMD.lockdownHandshake else { return AMDError.undefined }
        return lock.withLock {
            guard isConnected, let device else { return AMDError.notConnected }
            if hasSession { return AMDError.success }
            var made: Handle?
            let status = "iTunes".withCString { handshake(device, &made, $0) }
            guard status == 0, let made else {
                mobileTrace("lockdownd_client_new_with_handshake \(udid): \(status)")
                return IMD.error(fromLockdown: status)
            }
            if let client { _ = IMD.lockdownFree?(client) }
            (client, hasSession) = (made, true)
            return AMDError.success
        }
    }

    func stopSession() -> Int32 {
        lock.withLock {
            guard hasSession else { return AMDError.sessionInactive }
            // Freeing the client says goodbye to lockdownd, which ends the session.
            if let client { _ = IMD.lockdownFree?(client) }
            client = nil
            hasSession = false
            var made: Handle?
            if let device, let lockdownNew = IMD.lockdownNew, "iTunes".withCString({ lockdownNew(device, &made, $0) }) == 0 { client = made }
            return AMDError.success
        }
    }

    // MARK: Values

    /// A value of the device (+1) by domain and key, or the error.
    func copyValue(domain: String?, key: String?) -> (value: CFRef?, error: Int32) {
        lock.withLock {
            guard isConnected, let client, let get = IMD.lockdownGetValue else { return (nil, AMDError.notConnected) }
            var node: Handle?
            let status = withOptional(domain) { domain in withOptional(key) { key in get(client, domain, key, &node) } }
            guard status == 0, let node else { return (nil, IMD.error(fromLockdown: status)) }
            defer { IMD.plistFree?(node) }
            guard let value = IMD.coreFoundation(from: node) else { return (nil, AMDError.invalidResponse) }
            return (value, AMDError.success)
        }
    }

    func setValue(domain: String?, key: String?, value: CFRef?) -> Int32 {
        lock.withLock {
            guard isConnected, let client, let set = IMD.lockdownSetValue else { return AMDError.notConnected }
            guard let node = IMD.node(from: value) else { return AMDError.invalidArgument }
            // Not freed: libimobiledevice 1.3 puts the node in its request, and
            // frees it with the request.
            let status = withOptional(domain) { domain in withOptional(key) { key in set(client, domain, key, node) } }
            return IMD.error(fromLockdown: status)
        }
    }

    func removeValue(domain: String?, key: String?) -> Int32 {
        lock.withLock {
            guard isConnected, let client, let remove = IMD.lockdownRemoveValue else { return AMDError.notConnected }
            let status = withOptional(domain) { domain in withOptional(key) { key in remove(client, domain, key) } }
            return IMD.error(fromLockdown: status)
        }
    }

    // MARK: Services

    /// Starts a service on the device, which needs a session, and opens a
    /// connection to it.
    func startService(_ name: String) -> (connection: ServiceConnection?, error: Int32) {
        lock.withLock {
            guard isConnected, let device, let client else { return (nil, AMDError.notConnected) }
            guard hasSession else { return (nil, AMDError.sessionInactive) }
            guard let start = IMD.lockdownStartService, let open = IMD.serviceNew else { return (nil, AMDError.undefined) }
            var descriptor: UnsafeMutableRawPointer?
            // Backup needs the keybag the pair record escrows, to write protected files while the device is locked.
            let starter = name.contains("mobilebackup") ? (IMD.lockdownStartServiceWithEscrow ?? start) : start
            var status = name.withCString { starter(client, $0, &descriptor) }
            guard status == 0, let descriptor else {
                mobileTrace("lockdownd_start_service \(name): \(status)")
                return (nil, status == -26 || status == -27 ? AMDError.startService : IMD.error(fromLockdown: status))
            }
            defer { _ = IMD.descriptorFree?(descriptor) }
            var service: Handle?
            status = open(device, descriptor, &service)
            guard status == 0, let service else {
                mobileTrace("service_client_new \(name): \(status)")
                return (nil, AMDError.mux)
            }
            if descriptorWantsSSL(descriptor) { _ = IMD.serviceEnableSSL?(service) }
            guard let made = ServiceConnection.make(service: service, device: self) else {
                _ = IMD.serviceFree?(service)
                return (nil, AMDError.undefined)
            }
            return (made, AMDError.success)
        }
    }

    /// The installed applications as a dictionary by bundle identifier, which
    /// installation_proxy lists as an array.
    func lookupApplications(options: CFRef?) -> (result: CFRef?, error: Int32) {
        lock.withLock {
            guard isConnected, let device, hasSession else { return (nil, AMDError.sessionInactive) }
            guard let start = IMD.instproxyStart, let browse = IMD.instproxyBrowse, let free = IMD.instproxyFree,
                  let size = IMD.plistArraySize, let item = IMD.plistArrayItem, let dictItem = IMD.plistDictItem,
                  let stringValue = IMD.plistStringValue, let newDict = IMD.plistNewDict, let set = IMD.plistDictSet,
                  let copy = IMD.plistCopy else { return (nil, AMDError.undefined) }
            var client: Handle?
            guard start(device, &client, "perry") == 0, let client else { return (nil, AMDError.startService) }
            defer { _ = free(client) }
            let query = options.flatMap { IMD.node(from: $0) }
            defer { if let query { IMD.plistFree?(query) } }
            var list: Handle?
            guard browse(client, query, &list) == 0, let list else { return (nil, AMDError.invalidResponse) }
            defer { IMD.plistFree?(list) }
            guard let table = newDict() else { return (nil, AMDError.undefined) }
            defer { IMD.plistFree?(table) }
            for index in 0..<size(list) {
                guard let app = item(list, index), let identifier = dictItem(app, "CFBundleIdentifier") else { continue }
                var text: UnsafeMutablePointer<CChar>?
                stringValue(identifier, &text)
                guard let text else { continue }
                defer { (IMD.plistMemFree ?? { Glibc.free($0) })(text) }
                // The table takes the copy, and frees it with itself.
                set(table, text, copy(app))
            }
            guard let result = IMD.coreFoundation(from: table) else { return (nil, AMDError.invalidResponse) }
            return (result, AMDError.success)
        }
    }

    // MARK: Helpers

    private func withClient(_ body: (Handle) -> Int32) -> Int32 {
        lock.withLock {
            guard isConnected, let client else { return AMDError.notConnected }
            return body(client)
        }
    }
}

/// Calls a body with a C string for the text, or nil for no text.
private func withOptional<T>(_ text: String?, _ body: (UnsafePointer<CChar>?) -> T) -> T {
    guard let text else { return body(nil) }
    return text.withCString { body($0) }
}

/// The devices usbmuxd has reported, and the references the program holds.
enum Devices {
    enum Kind: UInt32 {
        case device = 0x4D44_5644      // 'DVDM'
        case service = 0x4D44_5356     // 'VSDM'
        case afc = 0x4D44_4641         // 'AFDM'
        case afcOperation = 0x4D44_4F41 // 'AODM'
        case afcFile = 0x4D44_4644      // 'DFDM'
    }

    /// What a reference's CFData holds: a number and a tag.
    static func tag(_ kind: Kind, _ id: UInt32) -> [UInt8] {
        withUnsafeBytes(of: (id, kind.rawValue)) { Array($0) }
    }

    /// The number a reference of the kind holds, or nil if it is another's.
    static func number(_ kind: Kind, of reference: CFRef?) -> UInt32? {
        let bytes = CF.bytes(of: reference)
        guard bytes.count == 8 else { return nil }
        let (id, tag) = bytes.withUnsafeBytes { ($0.loadUnaligned(as: UInt32.self), $0.loadUnaligned(fromByteOffset: 4, as: UInt32.self)) }
        return tag == kind.rawValue ? id : nil
    }

    nonisolated(unsafe) private static var attached: [String: Device] = [:]
    nonisolated(unsafe) private static var byID: [UInt32: Device] = [:]
    nonisolated(unsafe) private static var next: UInt32 = 1
    private static let lock = Lock()

    /// The device a program's reference stands for.
    static func device(_ reference: CFRef?) -> Device? {
        guard let id = number(.device, of: reference) else { return nil }
        return lock.withLock { byID[id] }
    }

    /// The device for a udid, made the first time it attaches.
    static func attach(udid: String, interface: Int32) -> Device? {
        lock.withLock {
            if let known = attached[udid] { return known }
            let id = next
            next += 1
            guard let made = Device(id: id, udid: udid, interface: interface) else { return nil }
            attached[udid] = made
            byID[id] = made
            return made
        }
    }

    static func find(udid: String) -> Device? { lock.withLock { attached[udid] } }

    static func all() -> [Device] { lock.withLock { Array(attached.values) } }

    /// Forgets a device that has gone, closing it; references the program
    /// kept still hold their number, which names nothing.
    static func detach(udid: String) {
        let gone: Device? = lock.withLock {
            guard let device = attached.removeValue(forKey: udid) else { return nil }
            byID.removeValue(forKey: device.id)
            return device
        }
        _ = gone?.disconnect()
    }

    static func newID() -> UInt32 {
        lock.withLock {
            let id = next
            next += 1
            return id
        }
    }
}

// MARK: - The AMDevice calls

@c(_AMDeviceConnect)
public func AMDeviceConnect(_ device: CFRef?) -> Int32 {
    mobileTrace("AMDeviceConnect")
    return Devices.device(device)?.connect() ?? AMDError.invalidArgument
}

@c(_AMDeviceDisconnect)
public func AMDeviceDisconnect(_ device: CFRef?) -> Int32 { Devices.device(device)?.disconnect() ?? AMDError.invalidArgument }

/// int AMDeviceIsValid(AMDeviceRef): whether the device is still attached.
@c(_AMDeviceIsValid)
public func AMDeviceIsValid(_ device: CFRef?) -> Int32 { Devices.device(device) == nil ? 0 : 1 }

@c(_AMDeviceValidatePairing)
public func AMDeviceValidatePairing(_ device: CFRef?) -> Int32 { Devices.device(device)?.validatePairing() ?? AMDError.invalidArgument }

/// int AMDevicePairWithOptions(AMDeviceRef, CFDictionaryRef): with the options
/// ignored; the host's pairing record is libimobiledevice's.
@c(_AMDevicePairWithOptions)
public func AMDevicePairWithOptions(_ device: CFRef?, _ options: CFRef?) -> Int32 { Devices.device(device)?.pair() ?? AMDError.invalidArgument }

@c(_AMDeviceUnpair)
public func AMDeviceUnpair(_ device: CFRef?) -> Int32 { Devices.device(device)?.unpair() ?? AMDError.invalidArgument }

@c(_AMDeviceStartSession)
public func AMDeviceStartSession(_ device: CFRef?) -> Int32 {
    mobileTrace("AMDeviceStartSession")
    return Devices.device(device)?.startSession() ?? AMDError.invalidArgument
}

@c(_AMDeviceStopSession)
public func AMDeviceStopSession(_ device: CFRef?) -> Int32 { Devices.device(device)?.stopSession() ?? AMDError.invalidArgument }

/// CFStringRef AMDeviceCopyDeviceIdentifier(AMDeviceRef): the udid (+1).
@c(_AMDeviceCopyDeviceIdentifier)
public func AMDeviceCopyDeviceIdentifier(_ device: CFRef?) -> CFRef? {
    guard let device = Devices.device(device) else { return nil }
    return CF.string(device.udid)
}

@c(_AMDeviceGetConnectionID)
public func AMDeviceGetConnectionID(_ device: CFRef?) -> UInt32 { Devices.device(device)?.id ?? 0 }

/// int AMDeviceGetInterfaceType(AMDeviceRef): 1 for USB, 2 for Wi-Fi, 0 for
/// none.
@c(_AMDeviceGetInterfaceType)
public func AMDeviceGetInterfaceType(_ device: CFRef?) -> Int32 { Devices.device(device)?.interface ?? 0 }

@c(_AMDeviceUSBLocationID)
public func AMDeviceUSBLocationID(_ device: CFRef?) -> UInt32 { 0 }

/// CFTypeRef AMDeviceCopyValue(AMDeviceRef, CFStringRef domain, CFStringRef key):
/// a value of the device (+1), or NULL.
@c(_AMDeviceCopyValue)
public func AMDeviceCopyValue(_ device: CFRef?, _ domain: CFRef?, _ key: CFRef?) -> CFRef? {
    guard let device = Devices.device(device) else { return nil }
    let result = device.copyValue(domain: CF.text(of: domain), key: CF.text(of: key))
    mobileTrace("AMDeviceCopyValue \(CF.text(of: domain) ?? "-") \(CF.text(of: key) ?? "-") -> \(result.error)")
    return result.value
}

/// CFTypeRef AMDeviceCopyValueWithError(AMDeviceRef, domain, key, CFErrorRef *).
@c(_AMDeviceCopyValueWithError)
public func AMDeviceCopyValueWithError(_ device: CFRef?, _ domain: CFRef?, _ key: CFRef?, _ error: UnsafeMutablePointer<CFRef?>?) -> CFRef? {
    error?.pointee = nil
    return AMDeviceCopyValue(device, domain, key)
}

@c(_AMDeviceSetValue)
public func AMDeviceSetValue(_ device: CFRef?, _ domain: CFRef?, _ key: CFRef?, _ value: CFRef?) -> Int32 {
    Devices.device(device)?.setValue(domain: CF.text(of: domain), key: CF.text(of: key), value: value) ?? AMDError.invalidArgument
}

@c(_AMDeviceRemoveValue)
public func AMDeviceRemoveValue(_ device: CFRef?, _ domain: CFRef?, _ key: CFRef?) -> Int32 {
    Devices.device(device)?.removeValue(domain: CF.text(of: domain), key: CF.text(of: key)) ?? AMDError.invalidArgument
}

/// CFStringRef AMDCopyErrorText(int): a description of a MobileDevice error (+1).
@c(_AMDCopyErrorText)
public func AMDCopyErrorText(_ code: Int32) -> CFRef? {
    CF.string("MobileDevice error 0x" + String(UInt32(bitPattern: code), radix: 16))
}

/// int AMDeviceLookupApplications(AMDeviceRef, CFDictionaryRef options,
/// CFDictionaryRef *result): the installed applications by bundle identifier.
@c(_AMDeviceLookupApplications)
public func AMDeviceLookupApplications(_ device: CFRef?, _ options: CFRef?, _ result: UnsafeMutablePointer<CFRef?>?) -> Int32 {
    guard let device = Devices.device(device), let result else { return AMDError.invalidArgument }
    let looked = device.lookupApplications(options: options)
    mobileTrace("AMDeviceLookupApplications -> \(looked.error)")
    result.pointee = looked.result
    return looked.error
}
