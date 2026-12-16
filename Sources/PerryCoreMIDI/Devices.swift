@_spi(Transport) import MIDI

struct MIDIHardwareObject {
    let name: String
    let uniqueID: Int32
    let type: Int32
    let parent: MIDIObjectRef
}

enum MIDIHardware {
    private struct Key: Hashable {
        let client: UInt8
        let port: UInt8?
        let name: String
    }

    // Accessed under MIDIServices.lock.
    nonisolated(unsafe) private static var references: [Key: MIDIObjectRef] = [:]
    nonisolated(unsafe) static var objects: [MIDIObjectRef: MIDIHardwareObject] = [:]
    nonisolated(unsafe) static var devices: [MIDIObjectRef] = []
    nonisolated(unsafe) static var children: [MIDIObjectRef: [MIDIObjectRef]] = [:]
    nonisolated(unsafe) static var parents: [MIDIObjectRef: MIDIObjectRef] = [:]

    private static func reference(_ key: Key) -> MIDIObjectRef {
        if let ref = references[key] { return ref }
        let ref = MIDIServices.reference()
        references[key] = ref
        return ref
    }

    static func update(_ ports: [MIDIObjectRef]) {
        objects.removeAll()
        devices.removeAll()
        children.removeAll()
        parents.removeAll()
        for endpoint in ports {
            guard let value = MIDIServices.endpoints[endpoint] else { continue }
            let port = value.port
            let device = reference(Key(client: port.address.client, port: nil, name: port.clientName))
            let entity = reference(Key(client: port.address.client, port: port.address.port, name: port.portName))
            if objects[device] == nil {
                objects[device] = MIDIHardwareObject(name: port.clientName, uniqueID: Int32(bitPattern: device), type: 0, parent: 0)
                devices.append(device)
            }
            if objects[entity] == nil {
                objects[entity] = MIDIHardwareObject(name: port.portName, uniqueID: Int32(bitPattern: entity), type: 1, parent: device)
                children[device, default: []].append(entity)
            }
            parents[endpoint] = entity
            children[entity, default: []].append(endpoint)
        }
    }

    static func query<T>(_ body: () -> T) -> T {
        _ = MIDIServices.sequencer
        return MIDIServices.lock.withLock {
            if MIDIServices.transport?.announced == false { MIDIServices.update(notifying: false) }
            return body()
        }
    }

    static func index(_ index: UInt, _ objects: [MIDIObjectRef]) -> MIDIObjectRef {
        index < objects.count ? objects[Int(index)] : 0
    }

    static func endpoints(_ entity: MIDIObjectRef, sources: Bool) -> [MIDIObjectRef] {
        (children[entity] ?? []).filter { MIDIServices.endpoints[$0]?.port.isSource == sources }
    }
}

@c(_MIDIGetNumberOfDevices)
public func MIDIGetNumberOfDevices() -> UInt { MIDIHardware.query { UInt(MIDIHardware.devices.count) } }

@c(_MIDIGetDevice)
public func MIDIGetDevice(_ index: UInt) -> MIDIObjectRef {
    MIDIHardware.query { MIDIHardware.index(index, MIDIHardware.devices) }
}

@c(_MIDIDeviceGetNumberOfEntities)
public func MIDIDeviceGetNumberOfEntities(_ device: MIDIObjectRef) -> UInt {
    MIDIHardware.query { MIDIHardware.objects[device]?.type == 0 ? UInt(MIDIHardware.children[device]?.count ?? 0) : 0 }
}

@c(_MIDIDeviceGetEntity)
public func MIDIDeviceGetEntity(_ device: MIDIObjectRef, _ index: UInt) -> MIDIObjectRef {
    MIDIHardware.query {
        MIDIHardware.objects[device]?.type == 0 ? MIDIHardware.index(index, MIDIHardware.children[device] ?? []) : 0
    }
}

@c(_MIDIEntityGetNumberOfSources)
public func MIDIEntityGetNumberOfSources(_ entity: MIDIObjectRef) -> UInt {
    MIDIHardware.query { UInt(MIDIHardware.endpoints(entity, sources: true).count) }
}

@c(_MIDIEntityGetNumberOfDestinations)
public func MIDIEntityGetNumberOfDestinations(_ entity: MIDIObjectRef) -> UInt {
    MIDIHardware.query { UInt(MIDIHardware.endpoints(entity, sources: false).count) }
}

@c(_MIDIEntityGetSource)
public func MIDIEntityGetSource(_ entity: MIDIObjectRef, _ index: UInt) -> MIDIObjectRef {
    MIDIHardware.query { MIDIHardware.index(index, MIDIHardware.endpoints(entity, sources: true)) }
}

@c(_MIDIEntityGetDestination)
public func MIDIEntityGetDestination(_ entity: MIDIObjectRef, _ index: UInt) -> MIDIObjectRef {
    MIDIHardware.query { MIDIHardware.index(index, MIDIHardware.endpoints(entity, sources: false)) }
}

@c(_MIDIEntityGetDevice)
public func MIDIEntityGetDevice(_ entity: MIDIObjectRef, _ device: UnsafeMutablePointer<MIDIObjectRef>?) -> Int32 {
    guard let device else { return MIDIStatus.paramErr }
    device.pointee = MIDIHardware.query { MIDIHardware.objects[entity]?.parent ?? 0 }
    return device.pointee == 0 ? MIDIStatus.objectNotFound : 0
}

@c(_MIDIEndpointGetEntity)
public func MIDIEndpointGetEntity(_ endpoint: MIDIObjectRef, _ entity: UnsafeMutablePointer<MIDIObjectRef>?) -> Int32 {
    guard let entity else { return MIDIStatus.paramErr }
    entity.pointee = MIDIHardware.query { MIDIHardware.parents[endpoint] ?? 0 }
    if entity.pointee != 0 { return 0 }
    #if PERRY_MEDIA_CORE_MIDI
    if isVirtualEndpoint(endpoint) { return 0 }
    #endif
    return MIDIStatus.objectNotFound
}

@c(_MIDIObjectFindByUniqueID)
public func MIDIObjectFindByUniqueID(_ id: Int32, _ object: UnsafeMutablePointer<MIDIObjectRef>?,
                                     _ type: UnsafeMutablePointer<Int32>?) -> Int32 {
    let result = MIDIHardware.query { () -> (MIDIObjectRef, Int32)? in
        if let entry = MIDIServices.endpoints.first(where: { $0.value.uniqueID == id }) {
            return (entry.key, entry.value.port.isSource ? 2 : 3)
        }
        return MIDIHardware.objects.first(where: { $0.value.uniqueID == id }).map { ($0.key, $0.value.type) }
    }
    if let (reference, kind) = result {
        object?.pointee = reference
        type?.pointee = kind
        return 0
    }
    #if PERRY_MEDIA_CORE_MIDI
    let reference = UInt32(bitPattern: id)
    if let kind = virtualEndpointType(reference) {
        object?.pointee = reference
        type?.pointee = kind
        return 0
    }
    #endif
    object?.pointee = 0
    type?.pointee = -1
    return MIDIStatus.objectNotFound
}
