import Glibc
@_spi(Transport) import MIDI
#if PERRY_MEDIA_CORE_MIDI
@_spi(MIDIHost) import CoreMIDI
import Foundation
#endif
import PerryObjCInterop

// CoreMIDI's objects: clients, their ports, and the endpoints, sources and
// destinations, that are the sequencer's ports. A MIDIObjectRef is a
// number the provider gives out; an endpoint keeps its number while the
// provider runs, as a device's does while CoreMIDI's server runs. What
// macOS answers a reference it never gave, and the properties asked of an
// object that has none, are as a probe of macOS 26 found them.

public typealias MIDIObjectRef = UInt32
public typealias NotifyProc = @convention(c) (UnsafeRawPointer, UnsafeMutableRawPointer?) -> Void
public typealias ReadProc = @convention(c) (UnsafeRawPointer, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void

final class Client {
    let notify: NotifyProc?
    let refCon: UnsafeMutableRawPointer?
    var ports: [MIDIObjectRef] = []
    init(notify: NotifyProc?, refCon: UnsafeMutableRawPointer?) { (self.notify, self.refCon) = (notify, refCon) }
}

final class Port {
    let client: MIDIObjectRef
    /// An input port's read proc and its sequencer port; nil for an output port.
    let read: ReadProc?
    let isInput: Bool
    let refCon: UnsafeMutableRawPointer?
    let sequencerPort: Int32?
    /// The sources connected, and their connection's refCon.
    var connections: [MIDIObjectRef: UnsafeMutableRawPointer?] = [:]
    init(client: MIDIObjectRef, isInput: Bool, read: ReadProc?, refCon: UnsafeMutableRawPointer?, sequencerPort: Int32?) {
        (self.client, self.isInput, self.read, self.refCon, self.sequencerPort) = (client, isInput, read, refCon, sequencerPort)
    }
}

final class Endpoint {
    var port: ALSAMIDIPort
    let uniqueID: Int32
    var online = true
    init(port: ALSAMIDIPort, uniqueID: Int32) { (self.port, self.uniqueID) = (port, uniqueID) }

    /// The name of the endpoint's port, after its client's when the port's
    /// doesn't begin with it, as CoreMIDI names an entity after its device.
    var displayName: String {
        let (client, port) = (self.port.clientName, self.port.portName)
        if port.isEmpty { return client }
        if client.isEmpty || port.hasPrefix(client) { return port }
        return "\(client) \(port)"
    }
}

enum MIDIServices {
    static let lock = Lock()
    nonisolated(unsafe) private static var next: MIDIObjectRef = 0x0001_0000
    nonisolated(unsafe) static var clients: [MIDIObjectRef: Client] = [:]
    nonisolated(unsafe) static var ports: [MIDIObjectRef: Port] = [:]
    nonisolated(unsafe) static var endpoints: [MIDIObjectRef: Endpoint] = [:]
    /// The endpoints there are, in the order they are counted.
    nonisolated(unsafe) static var sources: [MIDIObjectRef] = []
    nonisolated(unsafe) static var destinations: [MIDIObjectRef] = []
    nonisolated(unsafe) private static var started = false

    static func reference() -> MIDIObjectRef {
        next += 1
        return next
    }

    /// The sequencer, its handlers set and its ports looked at, at first use.
    static let transport = ALSAMIDISequencer(received: { received($0, $1, $2) },
                                            changed: { lock.withLock { update(notifying: true) } })

    static var sequencer: ALSAMIDISequencer? {
        lock.withLock {
            guard let sequencer = MIDIServices.transport else { return nil }
            if !started {
                started = true
                update(notifying: false)
            }
            return sequencer
        }
    }

    /// Looks at the sequencer's ports again: an endpoint for each new one,
    /// those that have gone offline. Clients hear of each endpoint added
    /// and removed, then that the setup changed.
    static func update(notifying: Bool) {
        guard let sequencer = MIDIServices.transport else { return }
        let ports = sequencer.ports()
        var added: [(MIDIObjectRef, Bool)] = [], removed: [(MIDIObjectRef, Bool)] = []
        var newSources: [MIDIObjectRef] = [], newDestinations: [MIDIObjectRef] = []
        for port in ports {
            let ref = endpoints.first { $0.value.port.address == port.address && $0.value.port.isSource == port.isSource }?.key
                ?? endpoint(port)
            let endpoint = endpoints[ref]!
            endpoint.port = port
            if !endpoint.online || !(port.isSource ? sources : destinations).contains(ref) { added.append((ref, port.isSource)) }
            endpoint.online = true
            if port.isSource { newSources.append(ref) } else { newDestinations.append(ref) }
        }
        for ref in sources where !newSources.contains(ref) { removed.append((ref, true)) }
        for ref in destinations where !newDestinations.contains(ref) { removed.append((ref, false)) }
        for (ref, isSource) in removed {
            guard let endpoint = endpoints[ref] else { continue }
            endpoint.online = false
            if !isSource { sequencer.forget(endpoint.port.address) }
        }
        (sources, destinations) = (newSources, newDestinations)
        MIDIHardware.update(newSources + newDestinations)
        guard notifying, !added.isEmpty || !removed.isEmpty else { return }
        midiTrace("\(added.count) endpoints added, \(removed.count) removed")
        let listeners = clients.values.compactMap { client in client.notify.map { ($0, client.refCon) } }
        for (notify, refCon) in listeners {
            let refCon = Unchecked(refCon)
            LibSystem.onMain {
                for (ref, isSource) in added { objectNotification(2, ref, isSource, notify, refCon.value) }
                for (ref, isSource) in removed { objectNotification(3, ref, isSource, notify, refCon.value) }
                // kMIDIMsgSetupChanged.
                var message: (Int32, UInt32) = (1, 8)
                withUnsafeBytes(of: &message) { notify($0.baseAddress!, refCon.value) }
            }
        }
    }

    /// MIDIObjectAddRemoveNotification: kMIDIMsgObjectAdded or Removed, its
    /// size as macOS gives it (40), no parent (kMIDIObjectType_Other), the
    /// endpoint and its type (kMIDIObjectType_Source or Destination).
    private static func objectNotification(_ id: Int32, _ ref: MIDIObjectRef, _ isSource: Bool, _ notify: NotifyProc,
                                           _ refCon: UnsafeMutableRawPointer?) {
        let message = UnsafeMutableRawPointer.allocate(byteCount: 40, alignment: 8)
        defer { message.deallocate() }
        message.initializeMemory(as: UInt8.self, repeating: 0, count: 40)
        let fields: [Int32] = [id, 40, 0, -1, Int32(bitPattern: ref), isSource ? 2 : 3]
        for (index, field) in fields.enumerated() { message.storeBytes(of: field, toByteOffset: index * 4, as: Int32.self) }
        notify(message, refCon)
    }

    /// A new endpoint, with a unique ID from its names that no other
    /// endpoint has.
    private static func endpoint(_ port: ALSAMIDIPort) -> MIDIObjectRef {
        var hash: UInt32 = 2_166_136_261
        for byte in Array("\(port.clientName)\u{0}\(port.portName)\u{0}\(port.isSource ? "source" : "destination")".utf8) {
            hash = (hash ^ UInt32(byte)) &* 16_777_619
        }
        var uniqueID = Int32(bitPattern: hash)
        while uniqueID == 0 || endpoints.values.contains(where: { $0.uniqueID == uniqueID }) { uniqueID &+= 1 }
        let ref = reference()
        endpoints[ref] = Endpoint(port: port, uniqueID: uniqueID)
        return ref
    }

    /// What a source sent to an input port: to its read proc, on the read
    /// queue, as a packet list of one packet timestamped now.
    static func received(_ sequencerPort: Int32, _ address: ALSAMIDIAddress, _ bytes: [UInt8]) {
        let time = LibSystem.now()
        let delivery: (ReadProc, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?)? = lock.withLock {
            guard let source = sources.first(where: { endpoints[$0]?.port.address == address }),
                  let port = ports.values.first(where: { $0.sequencerPort == sequencerPort }),
                  let read = port.read, let connection = port.connections[source] else { return nil }
            return (read, port.refCon, connection)
        }
        guard let (read, refCon, connection) = delivery else { return }
        let list = PacketList.make([(time, bytes)])
        let context = Unchecked((list, refCon, connection))
        LibSystem.onReadQueue {
            let (list, refCon, connection) = context.value
            read(list, refCon, connection)
            list.deallocate()
        }
    }
}

/// A value carried to another thread that the provider keeps consistent itself.
struct Unchecked<Value>: @unchecked Sendable {
    let value: Value
    init(_ value: Value) { self.value = value }
}

// MARK: - Clients and ports

@c(_MIDIClientCreate)
public func MIDIClientCreate(_ name: UnsafeMutableRawPointer?, _ notify: NotifyProc?, _ refCon: UnsafeMutableRawPointer?,
                             _ client: UnsafeMutablePointer<MIDIObjectRef>?) -> Int32 {
    guard let client else { return MIDIStatus.paramErr }
    if let name, let sequencer = MIDIServices.sequencer { sequencer.name(String(objCArgument: name)) }
    #if PERRY_MEDIA_CORE_MIDI
    let callback = Unchecked(notify)
    var handle: UInt32 = 0
    let status = CoreMIDI.MIDIClientCreate(virtualName(name), { message, context in
        callback.value?(UnsafeRawPointer(message), context)
    }, refCon, &handle)
    guard status == 0 else { return status }
    #endif
    client.pointee = MIDIServices.lock.withLock {
        #if PERRY_MEDIA_CORE_MIDI
        let ref = handle
        #else
        let ref = MIDIServices.reference()
        #endif
        MIDIServices.clients[ref] = Client(notify: notify, refCon: refCon)
        return ref
    }
    return MIDIStatus.noErr
}

@c(_MIDIClientDispose)
public func MIDIClientDispose(_ client: MIDIObjectRef) -> Int32 {
    let result = MIDIServices.lock.withLock {
        guard let object = MIDIServices.clients.removeValue(forKey: client) else { return MIDIStatus.paramErr }
        for port in object.ports { dispose(port) }
        return MIDIStatus.noErr
    }
    #if PERRY_MEDIA_CORE_MIDI
    if result == 0 { return CoreMIDI.MIDIClientDispose(client) }
    #endif
    return result
}

private func createPort(_ client: MIDIObjectRef, _ name: UnsafeMutableRawPointer?, _ read: ReadProc?, _ isInput: Bool,
                        _ refCon: UnsafeMutableRawPointer?, _ port: UnsafeMutablePointer<MIDIObjectRef>?) -> Int32 {
    let sequencer = isInput ? MIDIServices.sequencer : nil
    return MIDIServices.lock.withLock {
        guard let port, let object = MIDIServices.clients[client] else { return MIDIStatus.paramErr }
        let name = name.map { String(objCArgument: $0) } ?? ""
        #if PERRY_MEDIA_CORE_MIDI
        var ref: UInt32 = 0
        let callback = Unchecked(read)
        let status = isInput ? CoreMIDI.MIDIInputPortCreate(client, name as NSString, { list, context, connection in
            callback.value?(UnsafeRawPointer(list), context, connection)
        }, refCon, &ref) : CoreMIDI.MIDIOutputPortCreate(client, name as NSString, &ref)
        guard status == 0 else { return status }
        #else
        let ref = MIDIServices.reference()
        #endif
        MIDIServices.ports[ref] = Port(client: client, isInput: isInput, read: read, refCon: refCon,
                                       sequencerPort: sequencer?.createInputPort(name.isEmpty ? "Input" : name))
        object.ports.append(ref)
        port.pointee = ref
        return MIDIStatus.noErr
    }
}

@c(_MIDIInputPortCreate)
public func MIDIInputPortCreate(_ client: MIDIObjectRef, _ name: UnsafeMutableRawPointer?, _ read: ReadProc?,
                                _ refCon: UnsafeMutableRawPointer?, _ port: UnsafeMutablePointer<MIDIObjectRef>?) -> Int32 {
    createPort(client, name, read, true, refCon, port)
}

@c(_MIDIOutputPortCreate)
public func MIDIOutputPortCreate(_ client: MIDIObjectRef, _ name: UnsafeMutableRawPointer?,
                                 _ port: UnsafeMutablePointer<MIDIObjectRef>?) -> Int32 {
    createPort(client, name, nil, false, nil, port)
}

/// Removes a port, its connections and its sequencer port.
private func dispose(_ port: MIDIObjectRef) {
    guard let object = MIDIServices.ports.removeValue(forKey: port) else { return }
    #if PERRY_MEDIA_CORE_MIDI
    CoreMIDI.MIDIPortDispose(port)
    #endif
    MIDIServices.clients[object.client]?.ports.removeAll { $0 == port }
    guard let sequencer = MIDIServices.transport, let sequencerPort = object.sequencerPort else { return }
    sequencer.deleteInputPort(sequencerPort)
}

@c(_MIDIPortDispose)
public func MIDIPortDispose(_ port: MIDIObjectRef) -> Int32 {
    MIDIServices.lock.withLock {
        guard MIDIServices.ports[port] != nil else { return MIDIStatus.paramErr }
        dispose(port)
        return MIDIStatus.noErr
    }
}

/// Connects a source to an input port. A port connected to the source
/// already keeps its connection, and its refCon.
@c(_MIDIPortConnectSource)
public func MIDIPortConnectSource(_ port: MIDIObjectRef, _ source: MIDIObjectRef, _ refCon: UnsafeMutableRawPointer?) -> Int32 {
    #if PERRY_MEDIA_CORE_MIDI
    if CoreMIDI.MIDIObjectName(source) != nil { return CoreMIDI.MIDIPortConnectSource(port, source, refCon) }
    #endif
    let sequencer = MIDIServices.sequencer
    return MIDIServices.lock.withLock {
        guard let object = MIDIServices.ports[port], object.isInput, let endpoint = MIDIServices.endpoints[source] else {
            return MIDIStatus.paramErr
        }
        guard endpoint.port.isSource else { return MIDIStatus.wrongEndpointType }
        guard object.connections[source] == nil else { return MIDIStatus.noErr }
        if let sequencer, let sequencerPort = object.sequencerPort {
            guard sequencer.connect(sequencerPort, from: endpoint.port.address) else { return MIDIStatus.objectNotFound }
        }
        object.connections[source] = refCon
        return MIDIStatus.noErr
    }
}

@c(_MIDIPortDisconnectSource)
public func MIDIPortDisconnectSource(_ port: MIDIObjectRef, _ source: MIDIObjectRef) -> Int32 {
    #if PERRY_MEDIA_CORE_MIDI
    if CoreMIDI.MIDIObjectName(source) != nil { return CoreMIDI.MIDIPortDisconnectSource(port, source) }
    #endif
    return MIDIServices.lock.withLock {
        guard let object = MIDIServices.ports[port], object.isInput, let endpoint = MIDIServices.endpoints[source] else {
            return MIDIStatus.paramErr
        }
        guard object.connections.removeValue(forKey: source) != nil else { return MIDIStatus.noConnection }
        if let sequencer = MIDIServices.transport, let sequencerPort = object.sequencerPort {
            sequencer.disconnect(sequencerPort, from: endpoint.port.address)
        }
        return MIDIStatus.noErr
    }
}

/// Sends the list's packets from an output port to a destination. macOS
/// answers noErr whatever the port and destination are; a port or
/// destination that is not one sends nothing.
@c(_MIDISend)
public func MIDISend(_ port: MIDIObjectRef, _ destination: MIDIObjectRef, _ list: UnsafeRawPointer?) -> Int32 {
    #if PERRY_MEDIA_CORE_MIDI
    if let list, CoreMIDI.MIDIObjectName(destination) != nil {
        return CoreMIDI.MIDISend(port, destination, list.assumingMemoryBound(to: MIDIPacketList.self))
    }
    #endif
    guard let list, let sequencer = MIDIServices.sequencer else { return MIDIStatus.noErr }
    let address: ALSAMIDIAddress? = MIDIServices.lock.withLock {
        guard let object = MIDIServices.ports[port], !object.isInput, let endpoint = MIDIServices.endpoints[destination],
              !endpoint.port.isSource, endpoint.online else { return nil }
        return endpoint.port.address
    }
    guard let address else { return MIDIStatus.noErr }
    sequencer.send(PacketList.packets(list), to: address, delayNanoseconds: hostDelay)
    return MIDIStatus.noErr
}

// MARK: - Endpoints

/// The sources there are. Without the system's announcements, the
/// sequencer's ports are looked at again.
@c(_MIDIGetNumberOfSources)
public func MIDIGetNumberOfSources() -> UInt {
    let sequencer = MIDIServices.sequencer
    let count = MIDIServices.lock.withLock {
        if let sequencer, !sequencer.announced { MIDIServices.update(notifying: false) }
        return UInt(MIDIServices.sources.count)
    }
    #if PERRY_MEDIA_CORE_MIDI
    return count + UInt(CoreMIDI.MIDIGetNumberOfSources())
    #else
    return count
    #endif
}

@c(_MIDIGetNumberOfDestinations)
public func MIDIGetNumberOfDestinations() -> UInt {
    let sequencer = MIDIServices.sequencer
    let count = MIDIServices.lock.withLock {
        if let sequencer, !sequencer.announced { MIDIServices.update(notifying: false) }
        return UInt(MIDIServices.destinations.count)
    }
    #if PERRY_MEDIA_CORE_MIDI
    return count + UInt(CoreMIDI.MIDIGetNumberOfDestinations())
    #else
    return count
    #endif
}

/// The source at the index; 0 past the last.
@c(_MIDIGetSource)
public func MIDIGetSource(_ index: UInt) -> MIDIObjectRef {
    _ = MIDIServices.sequencer
    let physical = MIDIServices.lock.withLock { MIDIServices.sources }
    if index < physical.count { return physical[Int(index)] }
    #if PERRY_MEDIA_CORE_MIDI
    if let offset = Int(exactly: index - UInt(physical.count)) { return CoreMIDI.MIDIGetSource(offset) }
    #endif
    return 0
}

@c(_MIDIGetDestination)
public func MIDIGetDestination(_ index: UInt) -> MIDIObjectRef {
    _ = MIDIServices.sequencer
    let physical = MIDIServices.lock.withLock { MIDIServices.destinations }
    if index < physical.count { return physical[Int(index)] }
    #if PERRY_MEDIA_CORE_MIDI
    if let offset = Int(exactly: index - UInt(physical.count)) { return CoreMIDI.MIDIGetDestination(offset) }
    #endif
    return 0
}

// MARK: - Properties

@ObjCConstants
enum MIDIPropertyKeys {
    static let kMIDIPropertyName = "name"
    static let kMIDIPropertyDisplayName = "displayName"
    static let kMIDIPropertyManufacturer = "manufacturer"
    static let kMIDIPropertyModel = "model"
    static let kMIDIPropertyUniqueID = "uniqueID"
    static let kMIDIPropertyDriverVersion = "driverVersion"
    static let kMIDIPropertyOffline = "offline"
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

@c(_MIDIObjectGetIntegerProperty)
public func MIDIObjectGetIntegerProperty(_ object: MIDIObjectRef, _ property: UnsafeMutableRawPointer?,
                                         _ value: UnsafeMutablePointer<Int32>?) -> Int32 {
    value?.pointee = 0
    #if PERRY_MEDIA_CORE_MIDI
    if let property, let value, CoreMIDI.MIDIObjectName(object) != nil {
        switch String(objCArgument: property) {
        case "uniqueID": value.pointee = Int32(bitPattern: object)
        case "offline": value.pointee = 0
        default: return MIDIStatus.unknownProperty
        }
        return 0
    }
    #endif
    return MIDIServices.lock.withLock {
        guard let property, let value else { return MIDIStatus.paramErr }
        let key = String(objCArgument: property)
        if let hardware = MIDIHardware.objects[object] {
            if stringProperties.contains(key) { return MIDIStatus.wrongPropertyType }
            switch key {
            case "uniqueID": value.pointee = hardware.uniqueID
            case "offline": value.pointee = 0
            default: return MIDIStatus.unknownProperty
            }
            return 0
        }
        guard MIDIServices.clients[object] != nil || MIDIServices.ports[object] != nil || MIDIServices.endpoints[object] != nil else {
            return MIDIStatus.paramErr
        }
        guard let endpoint = MIDIServices.endpoints[object] else { return MIDIStatus.unknownProperty }
        if stringProperties.contains(key) { return MIDIStatus.wrongPropertyType }
        switch key {
        case "uniqueID": value.pointee = endpoint.uniqueID
        case "offline": value.pointee = endpoint.online ? 0 : 1
        default: return MIDIStatus.unknownProperty
        }
        return MIDIStatus.noErr
    }
}

/// A string property (+1).
@c(_MIDIObjectGetStringProperty)
public func MIDIObjectGetStringProperty(_ object: MIDIObjectRef, _ property: UnsafeMutableRawPointer?,
                                        _ value: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    value?.pointee = nil
    #if PERRY_MEDIA_CORE_MIDI
    if let property, let value, let name = CoreMIDI.MIDIObjectName(object) {
        let key = String(objCArgument: property)
        guard key == "name" || key == "displayName" else { return MIDIStatus.unknownProperty }
        value.pointee = name.objCOwnedReturnValue()
        return 0
    }
    #endif
    return MIDIServices.lock.withLock {
        guard let property, let value else { return MIDIStatus.paramErr }
        let key = String(objCArgument: property)
        if let hardware = MIDIHardware.objects[object] {
            if integerProperties.contains(key) { return MIDIStatus.wrongPropertyType }
            guard key == "name" || key == "displayName" else { return MIDIStatus.unknownProperty }
            value.pointee = hardware.name.objCOwnedReturnValue()
            return 0
        }
        guard MIDIServices.clients[object] != nil || MIDIServices.ports[object] != nil || MIDIServices.endpoints[object] != nil else {
            return MIDIStatus.paramErr
        }
        guard let endpoint = MIDIServices.endpoints[object] else { return MIDIStatus.unknownProperty }
        if integerProperties.contains(key) { return MIDIStatus.wrongPropertyType }
        let string: String
        switch key {
        case "name": string = endpoint.port.portName
        case "displayName": string = endpoint.displayName
        default: return MIDIStatus.unknownProperty
        }
        value.pointee = string.objCOwnedReturnValue()
        return MIDIStatus.noErr
    }
}
