@_spi(Transport) import MIDI
@_spi(MIDIHost) import CoreMIDI
import PerryObjCInterop

@ObjCWrapper("NSNumber")
private class MIDIPropertyNumber: NSObject {
    @ObjCClassMethod("numberWithInt:") static func make(_ value: Int32) -> MIDIPropertyNumber
}

@ObjCWrapper("NSMutableDictionary")
private class MIDIPropertyDictionary: NSObject {
    @ObjCClassMethod("dictionary") static func make() -> MIDIPropertyDictionary
    @ObjCMethod("setObject:forKey:") func set(_ object: NSObject, for key: String)
}

@ObjCWrapper("NSMutableArray")
private class MIDIPropertyArray: NSObject {
    @ObjCClassMethod("array") static func make() -> MIDIPropertyArray
    @ObjCMethod("addObject:") func append(_ object: NSObject)
}

/// The properties CoreMIDI keeps as integers and as strings, of which an
/// endpoint here has uniqueID, offline, name and displayName.
private let integerProperties: Set<String> = ["uniqueID", "driverVersion", "offline", "deviceID", "receiveChannels", "transmitChannels",
                                               "maxSysExSpeed", "advanceScheduleTimeMuSec", "isEmbeddedEntity", "isBroadcast",
                                               "singleRealtimeEntity", "connectionUniqueID", "private", "isDrumMachine", "isMixer",
                                               "isSampler", "isEffectUnit", "supportsMMC", "supportsGeneralMIDI", "supportsShowControl",
                                               "maxReceiveChannels", "maxTransmitChannels", "protocolID", "umpActiveGroupBitmap",
                                               "umpCanTransmitGroupless", "canRoute", "receivesClock", "receivesMTC", "receivesNotes",
                                               "receivesProgramChanges", "receivesBankSelectMSB", "receivesBankSelectLSB",
                                               "transmitsClock", "transmitsMTC", "transmitsNotes", "transmitsProgramChanges",
                                               "transmitsBankSelectMSB", "transmitsBankSelectLSB", "panDisruptsStereo",
                                               "offlineDevice"]
private let stringProperties: Set<String> = ["name", "displayName", "manufacturer", "model", "driverOwner", "driverDeviceEditorApp",
                                              "image", "nameConfiguration"]

enum MIDIProperties {
    enum Value {
        case integer(Int32)
        case string(String)
    }

    private struct Snapshot {
        let values: [String: Value]
        var children: [String: [Snapshot]] = [:]

        func dictionary() -> MIDIPropertyDictionary {
            let result = MIDIPropertyDictionary.make()
            for (key, value) in values {
                switch value {
                case .integer(let number): result.set(MIDIPropertyNumber.make(number), for: key)
                case .string(let string):
                    if let object = string.objCOwnedReturnValue() {
                        result.set(NSObject(objCOwned: object), for: key)
                    }
                }
            }
            for (key, members) in children {
                let items = MIDIPropertyArray.make()
                for member in members { items.append(member.dictionary()) }
                result.set(items, for: key)
            }
            return result
        }
    }

    // Property changes belong to this provider session. Access is under MIDIServices.lock.
    nonisolated(unsafe) private static var overrides: [MIDIObjectRef: [String: Value]] = [:]

    static func remove(_ object: MIDIObjectRef) { overrides[object] = nil }

    static func pruneVirtualObjects() {
        let disposed = overrides.keys.filter { $0 >= 0x4000_0000 && CoreMIDI.MIDIObjectName($0) == nil }
        for object in disposed { remove(object) }
    }

    private static func defaults(_ object: MIDIObjectRef) -> [String: Value]? {
        if let name = CoreMIDI.MIDIObjectName(object) {
            return ["name": .string(name), "displayName": .string(name), "uniqueID": .integer(Int32(bitPattern: object)),
                    "private": .integer(0), "offline": .integer(0),
                    "protocolID": .integer(CoreMIDI.MIDIObjectProtocol(object)?.rawValue ?? 1)]
        }
        if let endpoint = MIDIServices.endpoints[object] {
            return ["name": .string(endpoint.port.portName), "displayName": .string(endpoint.displayName),
                    "uniqueID": .integer(endpoint.uniqueID), "offline": .integer(endpoint.online ? 0 : 1),
                    "protocolID": .integer(1)]
        }
        if let hardware = MIDIHardware.objects[object] {
            return ["name": .string(hardware.name), "displayName": .string(hardware.name),
                    "uniqueID": .integer(hardware.uniqueID), "offline": .integer(0)]
        }
        return nil
    }

    static func value(_ object: MIDIObjectRef, _ key: String) -> (Value?, Int32) {
        MIDIServices.lock.withLock {
            guard let base = defaults(object) else { return (nil, MIDIStatus.paramErr) }
            let value = overrides[object]?[key] ?? base[key]
            return (value, value == nil ? MIDIStatus.unknownProperty : 0)
        }
    }

    static func find(uniqueID: Int32) -> (MIDIObjectRef, Int32)? {
        for (reference, properties) in overrides {
            guard case .integer(uniqueID)? = properties["uniqueID"] else { continue }
            if let endpoint = MIDIServices.endpoints[reference] {
                return (reference, endpoint.port.isSource ? 2 : 3)
            }
            if let hardware = MIDIHardware.objects[reference] { return (reference, hardware.type) }
            if let kind = virtualEndpointType(reference) { return (reference, kind) }
        }
        if let entry = MIDIServices.endpoints.first(where: { $0.value.uniqueID == uniqueID && overrides[$0.key]?["uniqueID"] == nil }) {
            return (entry.key, entry.value.port.isSource ? 2 : 3)
        }
        if let entry = MIDIHardware.objects.first(where: { $0.value.uniqueID == uniqueID && overrides[$0.key]?["uniqueID"] == nil }) {
            return (entry.key, entry.value.type)
        }
        let reference = UInt32(bitPattern: uniqueID)
        guard overrides[reference]?["uniqueID"] == nil, let kind = virtualEndpointType(reference) else { return nil }
        return (reference, kind)
    }

    static func set(_ object: MIDIObjectRef, _ key: String, _ value: Value) -> Int32 {
        MIDIServices.lock.withLock {
            guard let base = defaults(object), !key.isEmpty else { return MIDIStatus.paramErr }
            let existing = overrides[object]?[key] ?? base[key]
            switch (value, existing) {
            case (.string, .integer?), (.integer, .string?): return MIDIStatus.wrongPropertyType
            default: break
            }
            if case .integer = value, stringProperties.contains(key) { return MIDIStatus.wrongPropertyType }
            if case .string = value, integerProperties.contains(key) { return MIDIStatus.wrongPropertyType }
            if key == "offline" || key == "protocolID" { return -10844 }
            if key == "uniqueID", case .integer(let id) = value {
                guard id != 0 else { return MIDIStatus.paramErr }
                if let (other, _) = find(uniqueID: id), other != object { return -10843 }
            }
            overrides[object, default: [:]][key] = value
            return 0
        }
    }

    static func propertyList(_ object: MIDIObjectRef, deep: Bool) -> UnsafeMutableRawPointer? {
        let snapshot = MIDIServices.lock.withLock { Self.snapshot(object, deep: deep) }
        return snapshot?.dictionary().objCOwnedReturnValue()
    }

    private static func snapshot(_ object: MIDIObjectRef, deep: Bool) -> Snapshot? {
        guard let base = defaults(object) else { return nil }
        var result = Snapshot(values: base.merging(overrides[object] ?? [:]) { _, set in set })
        if deep {
            for child in MIDIHardware.children[object] ?? [] {
                guard let item = snapshot(child, deep: true) else { continue }
                let key: String
                if let endpoint = MIDIServices.endpoints[child] { key = endpoint.port.isSource ? "sources" : "destinations" }
                else { key = "entities" }
                result.children[key, default: []].append(item)
            }
        }
        return result
    }
}

@c(_MIDIObjectGetIntegerProperty)
public func MIDIObjectGetIntegerProperty(_ object: MIDIObjectRef, _ property: UnsafeMutableRawPointer?,
                                         _ result: UnsafeMutablePointer<Int32>?) -> Int32 {
    result?.pointee = 0
    guard let property, let result else { return MIDIStatus.paramErr }
    let key = String(objCArgument: property)
    let (value, status) = MIDIProperties.value(object, key)
    if case .integer(let number)? = value { result.pointee = number; return 0 }
    if value != nil || (status == MIDIStatus.unknownProperty && stringProperties.contains(key)) { return MIDIStatus.wrongPropertyType }
    return status
}

@c(_MIDIObjectGetStringProperty)
public func MIDIObjectGetStringProperty(_ object: MIDIObjectRef, _ property: UnsafeMutableRawPointer?,
                                        _ result: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    result?.pointee = nil
    guard let property, let result else { return MIDIStatus.paramErr }
    let key = String(objCArgument: property)
    let (value, status) = MIDIProperties.value(object, key)
    if case .string(let string)? = value { result.pointee = string.objCOwnedReturnValue(); return 0 }
    if value != nil || (status == MIDIStatus.unknownProperty && integerProperties.contains(key)) { return MIDIStatus.wrongPropertyType }
    return status
}

@c(_MIDIObjectGetDataProperty)
public func MIDIObjectGetDataProperty(_ object: MIDIObjectRef, _ property: UnsafeMutableRawPointer?,
                                      _ result: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    result?.pointee = nil
    guard let property, result != nil else { return MIDIStatus.paramErr }
    let (value, status) = MIDIProperties.value(object, String(objCArgument: property))
    // The ALSA transport supplies string and integer metadata.
    return value == nil ? status : MIDIStatus.wrongPropertyType
}

@c(_MIDIObjectSetIntegerProperty)
public func MIDIObjectSetIntegerProperty(_ object: MIDIObjectRef, _ property: UnsafeMutableRawPointer?, _ value: Int32) -> Int32 {
    guard let property else { return MIDIStatus.paramErr }
    return MIDIProperties.set(object, String(objCArgument: property), .integer(value))
}

@c(_MIDIObjectSetStringProperty)
public func MIDIObjectSetStringProperty(_ object: MIDIObjectRef, _ property: UnsafeMutableRawPointer?, _ value: UnsafeMutableRawPointer?) -> Int32 {
    guard let property, let value else { return MIDIStatus.paramErr }
    return MIDIProperties.set(object, String(objCArgument: property), .string(String(objCArgument: value)))
}

@c(_MIDIObjectGetProperties)
public func MIDIObjectGetProperties(_ object: MIDIObjectRef, _ result: UnsafeMutablePointer<UnsafeMutableRawPointer?>?, _ deep: Bool) -> Int32 {
    guard let result else { return MIDIStatus.paramErr }
    result.pointee = MIDIProperties.propertyList(object, deep: deep)
    return result.pointee == nil ? MIDIStatus.paramErr : 0
}
