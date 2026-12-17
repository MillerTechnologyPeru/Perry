import PerryNetworkManager
import PerryObjCInterop

// WiFiNetworkRef: a network, known by its record, the dictionary that
// Apple80211 describes a network with.

final class WiFiNetworkState {
    let record: UnsafeMutableRawPointer
    var password: String?
    /// When the network was joined: by the person, and by the system.
    var dates: [Int32: UnsafeMutableRawPointer] = [:]

    init(record: UnsafeMutableRawPointer) { self.record = record }

    deinit {
        ObjCRuntime.release(record)
        dates.values.forEach { ObjCRuntime.release($0) }
    }

    var fields: NSMutableDictionary { NSMutableDictionary(record) }
}

@ObjCClass("__WiFiNetwork")
open class WiFiNetwork: NSObject {
    static let states = StateTable<WiFiNetworkState>()

    @ObjCMethod("dealloc")
    func dealloc() {
        WiFiNetwork.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: WiFiNetwork.objCClass.pointer)
    }

    /// A network of a record, which it copies.
    static func make(_ record: NSObject) -> NSObject {
        let object = NSObject(WiFiNetwork.objCClass.pointer).newInstance()
        states.set(object.objcObject, WiFiNetworkState(record: record.copied().objCOwnedReturnValue()!))
        return object
    }
}

/// The record of an access point, in the keys Apple80211's scans use. There
/// is no "IE", the vendor's information elements, by which AirPort Utility
/// knows an unconfigured base station: NetworkManager doesn't report them.
enum Record {
    /// NM80211ApSecurityFlags.
    private enum Security {
        static let pairTKIP = 0x4, pairCCMP = 0x8, groupWEP40 = 0x10, groupWEP104 = 0x20, groupTKIP = 0x40, groupCCMP = 0x80
        static let psk = 0x100, enterprise = 0x200, sae = 0x400
    }

    /// IEEE 802.11's cipher and key management suite numbers.
    private static func security(_ flags: Int, _ name: String) -> NSMutableDictionary {
        func chosen(_ suites: [(Int, Int)]) -> [NSObject] { suites.filter { flags & $0.0 != 0 }.map { NSNumber.make(integer: $0.1) } }
        let group = chosen([(Security.groupCCMP, 4), (Security.groupTKIP, 2), (Security.groupWEP104, 5), (Security.groupWEP40, 1)])
        var fields: [(String, NSObject)] = [
            ("IE_KEY_\(name)_VERSION", NSNumber.make(integer: 1)),
            ("IE_KEY_\(name)_UCIPHERS", NSMutableArray.of(chosen([(Security.pairCCMP, 4), (Security.pairTKIP, 2)]))),
            ("IE_KEY_\(name)_AUTHSELS", NSMutableArray.of(chosen([(Security.enterprise, 1), (Security.psk, 2), (Security.sae, 8)]))),
        ]
        if let cipher = group.first { fields.append(("IE_KEY_\(name)_MCIPHER", cipher)) }
        return NSMutableDictionary.of(fields)
    }

    static func of(_ point: NMAccessPoint) -> NSMutableDictionary {
        // The capabilities say whether it is an access point or a peer (ESS,
        // IBSS) and whether it is encrypted.
        let encrypted = point.flags & 1 != 0 || point.wpaFlags != 0 || point.rsnFlags != 0
        let capabilities = (point.mode == 1 ? 0x02 : 0x01) | (encrypted ? 0x10 : 0)
        var fields: [(String, NSObject)] = [
            ("SSID", NSData.of(point.ssid)), ("SSID_STR", WiFi.ssidString(point.ssid).objCObject), ("BSSID", point.bssid.lowercased().objCObject),
            ("CHANNEL", NSNumber.make(integer: WiFi.channel(frequency: point.frequency))),
            ("RSSI", NSNumber.make(integer: WiFi.rssi(strength: point.strength))), ("NOISE", NSNumber.make(integer: 0)),
            ("AP_MODE", NSNumber.make(integer: point.mode == 1 ? 1 : 2)), ("CAPABILITIES", NSNumber.make(integer: capabilities)),
        ]
        if point.rsnFlags != 0 { fields.append(("RSN_IE", security(point.rsnFlags, "RSN"))) }
        if point.wpaFlags != 0 { fields.append(("WPA_IE", security(point.wpaFlags, "WPA"))) }
        return NSMutableDictionary.of(fields)
    }
}

/// WiFiNetworkRef WiFiNetworkCreate(CFAllocatorRef, CFDictionaryRef record): +1.
@c(_WiFiNetworkCreate)
public func WiFiNetworkCreate(_ allocator: UnsafeRawPointer?, _ record: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    record.flatMap { WiFiNetwork.make(NSObject($0)).objCOwnedReturnValue() }
}

/// CFDictionaryRef WiFiNetworkCopyRecord(WiFiNetworkRef): +1.
@c(_WiFiNetworkCopyRecord)
public func WiFiNetworkCopyRecord(_ network: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    WiFiNetwork.states[network].flatMap { ObjCRuntime.retain($0.record) }
}

/// CFStringRef WiFiNetworkGetSSID(WiFiNetworkRef): the record's.
@c(_WiFiNetworkGetSSID)
public func WiFiNetworkGetSSID(_ network: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    WiFiNetwork.states[network]?.fields.object(forKey: "SSID_STR")?.objcObject
}

/// Boolean WiFiNetworkRequiresPassword(WiFiNetworkRef): whether it is encrypted.
@c(_WiFiNetworkRequiresPassword)
public func WiFiNetworkRequiresPassword(_ network: UnsafeMutableRawPointer?) -> Bool {
    guard let fields = WiFiNetwork.states[network]?.fields else { return false }
    return (fields.integer("CAPABILITIES") ?? 0) & 0x10 != 0 || fields.object(forKey: "RSN_IE") != nil || fields.object(forKey: "WPA_IE") != nil
}

/// CFStringRef WiFiNetworkCopyPassword(WiFiNetworkRef): the one it was given
/// (+1), or NULL. NetworkManager's own passwords are not read.
@c(_WiFiNetworkCopyPassword)
public func WiFiNetworkCopyPassword(_ network: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    WiFiNetwork.states[network]?.password.flatMap { $0.objCOwnedReturnValue() }
}

/// Boolean WiFiNetworkSetPassword(WiFiNetworkRef, CFStringRef): kept with the
/// network, and nowhere else.
@c(_WiFiNetworkSetPassword)
public func WiFiNetworkSetPassword(_ network: UnsafeMutableRawPointer?, _ password: UnsafeMutableRawPointer?) -> Bool {
    guard let state = WiFiNetwork.states[network], let password else { return false }
    state.password = String(objCArgument: password)
    return true
}

/// void WiFiNetworkRemovePassword(WiFiNetworkRef).
@c(_WiFiNetworkRemovePassword)
public func WiFiNetworkRemovePassword(_ network: UnsafeMutableRawPointer?) { WiFiNetwork.states[network]?.password = nil }

/// CFDateRef WiFiNetworkGetAssociationDate(WiFiNetworkRef, int kind).
@c(_WiFiNetworkGetAssociationDate)
public func WiFiNetworkGetAssociationDate(_ network: UnsafeMutableRawPointer?, _ kind: Int32) -> UnsafeMutableRawPointer? {
    WiFiNetwork.states[network]?.dates[kind]
}

/// void WiFiNetworkSetAssociationDate(WiFiNetworkRef, int kind, CFDateRef).
@c(_WiFiNetworkSetAssociationDate)
public func WiFiNetworkSetAssociationDate(_ network: UnsafeMutableRawPointer?, _ kind: Int32, _ date: UnsafeMutableRawPointer?) {
    guard let state = WiFiNetwork.states[network] else { return }
    let old = state.dates[kind]
    state.dates[kind] = date.flatMap { ObjCRuntime.retain($0) }
    ObjCRuntime.release(old)
}
