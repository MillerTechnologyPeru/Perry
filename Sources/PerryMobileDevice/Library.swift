import Glibc

// libimobiledevice and libplist, opened at run time: the machine may not have
// them, and then every device call fails as it would with no usbmuxd. Their
// functions are typed here by hand, as their headers aren't needed to build.

typealias Handle = UnsafeMutableRawPointer

/// What libimobiledevice's functions give back: 0 for success.
typealias Status = Int32

/// libimobiledevice's idevice_event_t, read where its fields are: the event
/// (an int), the udid (a string, after padding) and the connection type (an int).
struct DeviceEvent {
    let event: Int32
    let udid: String?
    let connection: Int32

    init(_ pointer: UnsafeRawPointer) {
        event = pointer.load(as: Int32.self)
        udid = pointer.load(fromByteOffset: MemoryLayout<UnsafePointer<CChar>>.stride, as: UnsafePointer<CChar>?.self).map { String(cString: $0) }
        connection = pointer.load(fromByteOffset: 2 * MemoryLayout<UnsafePointer<CChar>>.stride, as: Int32.self)
    }
}

/// Whether a lockdownd_service_descriptor (a port, then a flag) asks for SSL.
func descriptorWantsSSL(_ descriptor: UnsafeRawPointer) -> Bool {
    descriptor.load(fromByteOffset: 2, as: UInt8.self) != 0
}

/// dlopen by name, then from the folder this library is in: a program started
/// with no environment has no LD_LIBRARY_PATH to find them by.
private func openLibrary(_ names: [String]) -> UnsafeMutableRawPointer? {
    for name in names {
        if let handle = dlopen(name, RTLD_NOW | RTLD_GLOBAL) { return handle }
    }
    guard let directory = providerDirectory else { return nil }
    for name in names {
        if let handle = dlopen(directory + "/" + name, RTLD_NOW | RTLD_GLOBAL) { return handle }
    }
    return nil
}

enum IMD {
    nonisolated(unsafe) private static let handle: UnsafeMutableRawPointer? = {
        // The ones libimobiledevice needs go first, so it finds them by name.
        _ = openLibrary(["libplist-2.0.so.4", "libplist-2.0.so.3", "libplist-2.0.so"])
        _ = openLibrary(["libimobiledevice-glue-1.0.so.0"])
        _ = openLibrary(["libusbmuxd-2.0.so.7", "libusbmuxd-2.0.so.6"])
        if let handle = openLibrary(["libimobiledevice-1.0.so.6", "libimobiledevice-1.0.so", "libimobiledevice-1.0.so.5"]) { return handle }
        mobileTrace("libimobiledevice is not installed")
        return nil
    }()

    nonisolated(unsafe) private static let plistHandle: UnsafeMutableRawPointer? = {
        openLibrary(["libplist-2.0.so.4", "libplist-2.0.so.3", "libplist-2.0.so"])
    }()

    private static func function<T>(_ name: String, as type: T.Type) -> T? {
        guard let symbol = dlsym(handle, name) else { return nil }
        return unsafeBitCast(symbol, to: T.self)
    }

    private static func plistFunction<T>(_ name: String, as type: T.Type) -> T? {
        guard let symbol = dlsym(plistHandle, name) else { return nil }
        return unsafeBitCast(symbol, to: T.self)
    }

    /// True if libimobiledevice is there.
    static var isAvailable: Bool { handle != nil && plistHandle != nil }

    // MARK: Events and devices

    typealias EventCallback = @convention(c) (UnsafeRawPointer?, UnsafeMutableRawPointer?) -> Void

    nonisolated(unsafe) static let eventSubscribe = function("idevice_event_subscribe", as: (@convention(c) (EventCallback?, UnsafeMutableRawPointer?) -> Status).self)
    nonisolated(unsafe) static let eventUnsubscribe = function("idevice_event_unsubscribe", as: (@convention(c) () -> Status).self)
    nonisolated(unsafe) static let deviceNew = function("idevice_new_with_options", as: (@convention(c) (UnsafeMutablePointer<Handle?>?, UnsafePointer<CChar>?, Int32) -> Status).self)
    nonisolated(unsafe) static let deviceFree = function("idevice_free", as: (@convention(c) (Handle?) -> Status).self)

    // MARK: lockdownd

    nonisolated(unsafe) static let lockdownNew = function("lockdownd_client_new", as: (@convention(c) (Handle?, UnsafeMutablePointer<Handle?>?, UnsafePointer<CChar>?) -> Status).self)
    nonisolated(unsafe) static let lockdownHandshake = function("lockdownd_client_new_with_handshake", as: (@convention(c) (Handle?, UnsafeMutablePointer<Handle?>?, UnsafePointer<CChar>?) -> Status).self)
    nonisolated(unsafe) static let lockdownFree = function("lockdownd_client_free", as: (@convention(c) (Handle?) -> Status).self)
    nonisolated(unsafe) static let lockdownGetValue = function("lockdownd_get_value", as: (@convention(c) (Handle?, UnsafePointer<CChar>?, UnsafePointer<CChar>?, UnsafeMutablePointer<Handle?>?) -> Status).self)
    nonisolated(unsafe) static let lockdownSetValue = function("lockdownd_set_value", as: (@convention(c) (Handle?, UnsafePointer<CChar>?, UnsafePointer<CChar>?, Handle?) -> Status).self)
    nonisolated(unsafe) static let lockdownRemoveValue = function("lockdownd_remove_value", as: (@convention(c) (Handle?, UnsafePointer<CChar>?, UnsafePointer<CChar>?) -> Status).self)
    nonisolated(unsafe) static let lockdownValidatePair = function("lockdownd_validate_pair", as: (@convention(c) (Handle?, Handle?) -> Status).self)
    nonisolated(unsafe) static let lockdownPair = function("lockdownd_pair", as: (@convention(c) (Handle?, Handle?) -> Status).self)
    nonisolated(unsafe) static let lockdownUnpair = function("lockdownd_unpair", as: (@convention(c) (Handle?, Handle?) -> Status).self)
    nonisolated(unsafe) static let lockdownStartService = function("lockdownd_start_service", as: (@convention(c) (Handle?, UnsafePointer<CChar>?, UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Status).self)
    nonisolated(unsafe) static let lockdownStartServiceWithEscrow = function("lockdownd_start_service_with_escrow_bag", as: (@convention(c) (Handle?, UnsafePointer<CChar>?, UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Status).self)
    nonisolated(unsafe) static let descriptorFree = function("lockdownd_service_descriptor_free", as: (@convention(c) (UnsafeMutableRawPointer?) -> Status).self)

    // MARK: Service connections

    nonisolated(unsafe) static let serviceNew = function("service_client_new", as: (@convention(c) (Handle?, UnsafeMutableRawPointer?, UnsafeMutablePointer<Handle?>?) -> Status).self)
    nonisolated(unsafe) static let serviceFree = function("service_client_free", as: (@convention(c) (Handle?) -> Status).self)
    nonisolated(unsafe) static let serviceSend = function("service_send", as: (@convention(c) (Handle?, UnsafeRawPointer?, UInt32, UnsafeMutablePointer<UInt32>?) -> Status).self)
    nonisolated(unsafe) static let serviceReceive = function("service_receive_with_timeout", as: (@convention(c) (Handle?, UnsafeMutableRawPointer?, UInt32, UnsafeMutablePointer<UInt32>?, UInt32) -> Status).self)
    nonisolated(unsafe) static let serviceEnableSSL = function("service_enable_ssl", as: (@convention(c) (Handle?) -> Status).self)

    // MARK: Installation proxy

    nonisolated(unsafe) static let instproxyStart = function("instproxy_client_start_service", as: (@convention(c) (Handle?, UnsafeMutablePointer<Handle?>?, UnsafePointer<CChar>?) -> Status).self)
    nonisolated(unsafe) static let instproxyBrowse = function("instproxy_browse", as: (@convention(c) (Handle?, Handle?, UnsafeMutablePointer<Handle?>?) -> Status).self)
    nonisolated(unsafe) static let instproxyFree = function("instproxy_client_free", as: (@convention(c) (Handle?) -> Status).self)

    // MARK: libplist

    nonisolated(unsafe) static let plistToXML = plistFunction("plist_to_xml", as: (@convention(c) (Handle?, UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?, UnsafeMutablePointer<UInt32>?) -> Void).self)
    nonisolated(unsafe) static let plistFromXML = plistFunction("plist_from_xml", as: (@convention(c) (UnsafePointer<CChar>?, UInt32, UnsafeMutablePointer<Handle?>?) -> Int32).self)
    nonisolated(unsafe) static let plistFree = plistFunction("plist_free", as: (@convention(c) (Handle?) -> Void).self)
    nonisolated(unsafe) static let plistArraySize = plistFunction("plist_array_get_size", as: (@convention(c) (Handle?) -> UInt32).self)
    nonisolated(unsafe) static let plistArrayItem = plistFunction("plist_array_get_item", as: (@convention(c) (Handle?, UInt32) -> Handle?).self)
    nonisolated(unsafe) static let plistDictItem = plistFunction("plist_dict_get_item", as: (@convention(c) (Handle?, UnsafePointer<CChar>?) -> Handle?).self)
    nonisolated(unsafe) static let plistStringValue = plistFunction("plist_get_string_val", as: (@convention(c) (Handle?, UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?) -> Void).self)
    nonisolated(unsafe) static let plistNewDict = plistFunction("plist_new_dict", as: (@convention(c) () -> Handle?).self)
    nonisolated(unsafe) static let plistDictSet = plistFunction("plist_dict_set_item", as: (@convention(c) (Handle?, UnsafePointer<CChar>?, Handle?) -> Void).self)
    nonisolated(unsafe) static let plistCopy = plistFunction("plist_copy", as: (@convention(c) (Handle?) -> Handle?).self)
    nonisolated(unsafe) static let plistMemFree = plistFunction("plist_mem_free", as: (@convention(c) (UnsafeMutableRawPointer?) -> Void).self)

    /// A libplist node as a CoreFoundation property list (+1), or nil.
    static func coreFoundation(from node: Handle?) -> CFRef? {
        guard let node, let toXML = plistToXML else { return nil }
        var text: UnsafeMutablePointer<CChar>?
        var length: UInt32 = 0
        toXML(node, &text, &length)
        guard let text else { return nil }
        defer { (plistMemFree ?? { free($0) })(text) }
        return CF.propertyList(xml: Array(UnsafeRawBufferPointer(start: text, count: Int(length))))
    }

    /// A CoreFoundation property list as a libplist node, which the caller
    /// frees, or nil.
    static func node(from propertyList: CFRef?) -> Handle? {
        guard let xml = CF.xml(of: propertyList), let fromXML = plistFromXML else { return nil }
        var node: Handle?
        let status = xml.withUnsafeBufferPointer { buffer in
            buffer.baseAddress!.withMemoryRebound(to: CChar.self, capacity: buffer.count) { fromXML($0, UInt32(buffer.count), &node) }
        }
        return status == 0 ? node : nil
    }

    // MARK: Errors

    /// MobileDevice's error for a lockdownd one: libimobiledevice's are small
    /// negative numbers (LOCKDOWN_E_...).
    static func error(fromLockdown status: Status) -> Int32 {
        switch status {
        case 0: AMDError.success
        case -1: AMDError.invalidArgument        // INVALID_ARG
        case -2: AMDError.invalidResponse        // INVALID_CONF
        case -3: AMDError.invalidResponse        // PLIST_ERROR
        case -4: AMDError.missingPairRecord      // PAIRING_FAILED
        case -5: AMDError.invalidHostID          // SSL_ERROR
        case -6: AMDError.mux                    // DICT_ERROR
        case -7: AMDError.notConnected           // RECEIVE_TIMEOUT
        case -8: AMDError.invalidResponse        // MUX_ERROR
        case -9: AMDError.getProhibited          // NO_RUNNING_SESSION
        case -10: AMDError.invalidResponse       // INVALID_RESPONSE
        case -11: AMDError.notFound              // MISSING_KEY
        case -12: AMDError.notFound              // MISSING_VALUE
        case -13: AMDError.getProhibited         // GET_PROHIBITED
        case -14: AMDError.undefined             // SET_PROHIBITED
        case -15: AMDError.undefined             // REMOVE_PROHIBITED
        case -16: AMDError.undefined             // IMMUTABLE_VALUE
        case -17: AMDError.passwordProtected     // PASSWORD_PROTECTED
        case -18: AMDError.invalidHostID         // USER_DENIED_PAIRING
        case -19: AMDError.passwordProtected     // PAIRING_DIALOG_RESPONSE_PENDING
        case -20: AMDError.invalidHostID         // MISSING_HOST_ID
        case -21: AMDError.invalidHostID         // INVALID_HOST_ID
        case -22: AMDError.sessionInactive       // SESSION_ACTIVE
        case -23: AMDError.sessionInactive       // SESSION_INACTIVE
        case -24: AMDError.sessionInactive       // MISSING_SESSION_ID
        case -25: AMDError.sessionInactive       // INVALID_SESSION_ID
        case -26: AMDError.startService          // MISSING_SERVICE
        case -27: AMDError.startService          // INVALID_SERVICE
        case -28: AMDError.startService          // SERVICE_LIMIT
        case -29: AMDError.missingPairRecord     // MISSING_PAIR_RECORD
        case -30: AMDError.invalidHostID         // SAVE_PAIR_RECORD_FAILED
        default: AMDError.undefined
        }
    }
}
