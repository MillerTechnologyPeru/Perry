#if os(Android)
import CPerryBluetoothPAL
import Glibc

// The platform's Bluetooth, through Perry's Bluetooth PAL (perry_bluetooth_pal.h): a shared library of
// the platform's, opened at run time, that scans, connects and reads and writes GATT. Its reports are
// shaped here as BlueZ's D-Bus objects, so the managers and peripherals work unchanged: one adapter
// (/org/bluez/hci0), a device for each address heard or connected, and below a connected device its
// GATT services, characteristics and descriptors, by their order in the device's database
// (.../service0000/char0001/desc0000). Linux, which has BlueZ's D-Bus client in this module, joins
// this once it has a PAL of its own.

/// A scan's sighting of a device, copied out of the PAL's call.
struct PALAdvertisement: Sendable {
    var address: String
    var name: String?
    var rssi: Int
    var connectable: Bool
    var txPower: Int?
    var services: [String]
    var manufacturer: (id: Int, data: [UInt8])?
    var serviceData: [(uuid: String, data: [UInt8])]
}

struct PALAttribute: Sendable {
    var kind: Int
    var service: Int, characteristic: Int, descriptor: Int
    var uuid: String
    var properties: Int
    var primary: Bool
}

enum PALEvent: Sendable {
    case adapter(supported: Bool, powered: Bool, authorized: Bool)
    case advertisement(PALAdvertisement)
    case connected(String)
    case disconnected(String, status: Int, wasConnected: Bool)
    case mtu(String, Int)
    case database(String, [PALAttribute])
    case notification(String, service: Int, characteristic: Int, value: [UInt8])
    case completed(UInt64, status: Int, value: [UInt8])
}

/// The PAL's callbacks, in order, from whichever thread it calls from.
enum PALChannel {
    static let events = AsyncStream.makeStream(of: PALEvent.self)

    fileprivate static func bytes(_ value: perry_bt_bytes) -> [UInt8] {
        guard let pointer = value.bytes, value.length > 0 else { return [] }
        return Array(UnsafeBufferPointer(start: pointer, count: value.length))
    }

    fileprivate static func string(_ pointer: UnsafePointer<CChar>?) -> String { pointer.map { String(cString: $0) } ?? "" }

    static func host() -> UnsafeMutablePointer<perry_bt_host> {
        let host = UnsafeMutablePointer<perry_bt_host>.allocate(capacity: 1)
        host.initialize(to: perry_bt_host())
        host.pointee.adapter_changed = { _, supported, powered, authorized in
            PALChannel.events.continuation.yield(.adapter(supported: supported, powered: powered, authorized: authorized))
        }
        host.pointee.advertisement = { _, pointer in
            guard let ad = pointer?.pointee else { return }
            var services: [String] = []
            for index in 0..<ad.service_uuid_count { if let uuid = ad.service_uuids[index] { services.append(String(cString: uuid)) } }
            var data: [(uuid: String, data: [UInt8])] = []
            for index in 0..<ad.service_data_count {
                let entry = ad.service_data[index]
                data.append((PALChannel.string(entry.uuid), PALChannel.bytes(entry.data)))
            }
            PALChannel.events.continuation.yield(.advertisement(PALAdvertisement(
                address: PALChannel.string(ad.address), name: ad.name.map { String(cString: $0) }, rssi: Int(ad.rssi),
                connectable: ad.connectable, txPower: ad.has_tx_power ? Int(ad.tx_power) : nil, services: services,
                manufacturer: ad.has_manufacturer ? (Int(ad.manufacturer_id), PALChannel.bytes(ad.manufacturer_data)) : nil, serviceData: data)))
        }
        host.pointee.connected = { _, address in PALChannel.events.continuation.yield(.connected(PALChannel.string(address))) }
        host.pointee.disconnected = { _, address, status, was in
            PALChannel.events.continuation.yield(.disconnected(PALChannel.string(address), status: Int(status), wasConnected: was))
        }
        host.pointee.mtu = { _, address, mtu in PALChannel.events.continuation.yield(.mtu(PALChannel.string(address), Int(mtu))) }
        host.pointee.database = { _, address, attributes, count in
            var list: [PALAttribute] = []
            for index in 0..<count {
                let a = attributes![index]
                list.append(PALAttribute(kind: Int(a.kind.rawValue), service: Int(a.service), characteristic: Int(a.characteristic),
                                         descriptor: Int(a.descriptor), uuid: PALChannel.string(a.uuid), properties: Int(a.properties), primary: a.primary))
            }
            PALChannel.events.continuation.yield(.database(PALChannel.string(address), list))
        }
        host.pointee.notification = { _, address, service, characteristic, value in
            PALChannel.events.continuation.yield(.notification(PALChannel.string(address), service: Int(service), characteristic: Int(characteristic), value: PALChannel.bytes(value)))
        }
        host.pointee.completed = { _, request, status, value in
            PALChannel.events.continuation.yield(.completed(request, status: Int(status), value: PALChannel.bytes(value)))
        }
        return host
    }
}

/// Finds and opens the PAL library: PERRY_BLUETOOTH_PAL names one; else the platform's.
private func loadPAL() -> UnsafePointer<perry_bt_pal_ops>? {
    var names: [String] = []
    if let path = getenv("PERRY_BLUETOOTH_PAL") { names.append(String(cString: path)) }
    names.append("libPerryBluetoothAndroid.so")
    for name in names {
        guard let library = dlopen(name, RTLD_NOW), let symbol = dlsym(library, "perry_bluetooth_pal") else { continue }
        let entry = unsafeBitCast(symbol, to: perry_bluetooth_pal_function.self)
        let ops = entry()
        guard let ops, ops.pointee.abi == UInt32(PERRY_BLUETOOTH_PAL_ABI) else { continue }
        return ops
    }
    return nil
}

actor BlueZ {
    static let shared = BlueZ()

    static let adapterPath = "/org/bluez/hci0"

    /// path → interface → properties.
    private(set) var objects: [String: Interfaces] = [:]
    private var observers: [Int: @Sendable (BlueZEvent, Interfaces) -> Void] = [:]
    private var nextObserver = 0
    private var started = false
    private var ops: UnsafePointer<perry_bt_pal_ops>?
    private var instance: UnsafeMutableRawPointer?
    private var scanUUIDs: [String] = []
    private var scanDuplicates = false
    private var nextOperation: UInt64 = 0
    private var connects: [String: CheckedContinuation<Void, Error>] = [:]
    private var operations: [UInt64: CheckedContinuation<(status: Int, value: [UInt8]), Never>] = [:]
    private var mtus: [String: Int] = [:]
    /// The PAL has reported the adapter at least once.
    private var adapterReported = false

    // MARK: Availability

    var isAvailable: Bool { objects[Self.adapterPath] != nil }

    private func start() {
        guard !started else { return }
        started = true
        guard let ops = loadPAL() else {
            bluetoothTrace("no Bluetooth PAL library")
            return
        }
        self.ops = ops
        instance = ops.pointee.create(PALChannel.host())
        guard instance != nil else { return }
        Task.detached {
            for await event in PALChannel.events.stream { await BlueZ.shared.handle(event) }
        }
        ops.pointee.authorize?(instance)
    }

    func startIfNeeded() { start() }

    // MARK: Events

    /// Sets properties of an object, reporting those that differ.
    private func change(_ path: String, _ interface: String, _ properties: [String: DBusValue]) {
        var changed: [String: DBusValue] = [:]
        for (key, value) in properties where objects[path]?[interface]?[key] != value {
            changed[key] = value
        }
        guard !changed.isEmpty else { return }
        objects[path, default: [:]][interface, default: [:]].merge(changed) { $1 }
        notify(.changed(path: path, interface: interface, changed: changed))
    }

    private func handle(_ event: PALEvent) {
        switch event {
        case .adapter(let supported, let powered, let authorized):
            adapterReported = true
            guard supported else {
                if let interfaces = objects[Self.adapterPath] {
                    objects[Self.adapterPath] = nil
                    notify(.removed(path: Self.adapterPath, interfaces: Array(interfaces.keys)))
                }
                return
            }
            let properties: [String: DBusValue] = [
                "Powered": .boolean(powered), "Authorized": .boolean(authorized),
                "Name": .string("Perry"), "Address": .string("00:00:00:00:00:00"),
            ]
            if objects[Self.adapterPath]?[BlueZInterface.adapter] == nil {
                objects[Self.adapterPath, default: [:]][BlueZInterface.adapter] = properties
                notify(.added(path: Self.adapterPath, interfaces: [BlueZInterface.adapter: properties]))
            } else {
                change(Self.adapterPath, BlueZInterface.adapter, properties)
            }
        case .advertisement(let ad): scanned(ad)
        case .connected(let address):
            change(Self.devicePath(address), BlueZInterface.device, ["Connected": .boolean(true)])
            connects.removeValue(forKey: address)?.resume()
        case .disconnected(let address, let status, _): disconnected(address, status: status)
        case .mtu(let address, let mtu): mtus[address] = mtu
        case .database(let address, let attributes): resolved(address, attributes)
        case .notification(let address, let service, let characteristic, let value):
            let path = Self.characteristicPath(Self.devicePath(address), service, characteristic)
            objects[path]?[BlueZInterface.characteristic]?["Value"] = .byteArray(value)
            notify(.changed(path: path, interface: BlueZInterface.characteristic, changed: ["Value": .byteArray(value)]))
        case .completed(let request, let status, let value):
            operations.removeValue(forKey: request)?.resume(returning: (status, value))
        }
    }

    private func scanned(_ ad: PALAdvertisement) {
        let path = Self.devicePath(ad.address)
        var properties: [String: DBusValue] = [
            "Address": .string(ad.address), "AddressType": .string("random"), "RSSI": .int16(Int16(clamping: ad.rssi)),
        ]
        if let name = ad.name { properties["Name"] = .string(name) }
        if let power = ad.txPower { properties["TxPower"] = .int16(Int16(clamping: power)) }
        if !ad.services.isEmpty { properties["UUIDs"] = .strings(ad.services) }
        if let manufacturer = ad.manufacturer {
            properties["ManufacturerData"] = .dictionary([.init(key: .uint16(UInt16(clamping: manufacturer.id)), value: .byteArray(manufacturer.data))])
        }
        if !ad.serviceData.isEmpty {
            properties["ServiceData"] = .dictionary(ad.serviceData.map { .init(key: .string($0.uuid), value: .byteArray($0.data)) })
        }
        if objects[path]?[BlueZInterface.device] == nil {
            properties["Connected"] = .boolean(false)
            properties["ServicesResolved"] = .boolean(false)
            objects[path, default: [:]][BlueZInterface.device] = properties
            notify(.added(path: path, interfaces: [BlueZInterface.device: properties]))
        } else {
            // Every sighting is reported, as the RSSI is the latest.
            objects[path, default: [:]][BlueZInterface.device, default: [:]].merge(properties) { $1 }
            notify(.changed(path: path, interface: BlueZInterface.device, changed: properties))
        }
    }

    private func disconnected(_ address: String, status: Int) {
        let path = Self.devicePath(address)
        mtus[address] = nil
        for child in Array(objects.keys) where child.hasPrefix(path + "/") {
            let interfaces = Array((objects[child] ?? [:]).keys)
            objects[child] = nil
            notify(.removed(path: child, interfaces: interfaces))
        }
        if let waiting = connects.removeValue(forKey: address) {
            let message = status == 8 ? "Connection timed out (status \(status))" : "Connection failed (status \(status))"
            waiting.resume(throwing: BlueZError(name: "org.bluez.Error.Failed", message: message))
        }
        change(path, BlueZInterface.device, ["Connected": .boolean(false), "ServicesResolved": .boolean(false)])
    }

    /// The device's database arrived: its objects, then the services resolved.
    private func resolved(_ address: String, _ attributes: [PALAttribute]) {
        let path = Self.devicePath(address)
        let mtu = mtus[address] ?? 23
        for a in attributes {
            let added: (path: String, interface: String, properties: [String: DBusValue])
            switch a.kind {
            case 0:
                added = (Self.servicePath(path, a.service), BlueZInterface.service,
                         ["UUID": .string(a.uuid), "Primary": .boolean(a.primary), "Device": .string(path)])
            case 1:
                added = (Self.characteristicPath(path, a.service, a.characteristic), BlueZInterface.characteristic,
                         ["UUID": .string(a.uuid), "Service": .string(Self.servicePath(path, a.service)),
                          "Flags": .strings(Self.flags(a.properties)), "Notifying": .boolean(false), "MTU": .uint16(UInt16(clamping: mtu))])
            default:
                added = (Self.descriptorPath(path, a.service, a.characteristic, a.descriptor), BlueZInterface.descriptor,
                         ["UUID": .string(a.uuid), "Characteristic": .string(Self.characteristicPath(path, a.service, a.characteristic))])
            }
            objects[added.path, default: [:]][added.interface] = added.properties
            notify(.added(path: added.path, interfaces: [added.interface: added.properties]))
        }
        change(path, BlueZInterface.device, ["ServicesResolved": .boolean(true)])
    }

    /// BlueZ's flags for GATT's characteristic properties.
    private static func flags(_ properties: Int) -> [String] {
        let names: [(Int, String)] = [
            (0x01, "broadcast"), (0x02, "read"), (0x04, "write-without-response"), (0x08, "write"),
            (0x10, "notify"), (0x20, "indicate"), (0x40, "authenticated-signed-writes"), (0x80, "extended-properties"),
        ]
        return names.filter { properties & $0.0 != 0 }.map(\.1)
    }

    // MARK: Paths

    private static func devicePath(_ address: String) -> String {
        adapterPath + "/dev_" + String(address.map { $0 == ":" ? "_" : $0 })
    }

    private static func servicePath(_ device: String, _ s: Int) -> String { device + "/service" + hex4(s) }
    private static func characteristicPath(_ device: String, _ s: Int, _ c: Int) -> String { servicePath(device, s) + "/char" + hex4(c) }
    private static func descriptorPath(_ device: String, _ s: Int, _ c: Int, _ d: Int) -> String {
        characteristicPath(device, s, c) + "/desc" + hex4(d)
    }

    private static func hex4(_ value: Int) -> String {
        let digits = String(value, radix: 16)
        return String(repeating: "0", count: max(0, 4 - digits.count)) + digits
    }

    /// A path's device address, and its service, characteristic and descriptor indexes.
    private static func parse(_ path: String) -> (address: String, indexes: [Int])? {
        let parts = path.split(separator: "/")
        guard parts.count >= 4, parts[3].hasPrefix("dev_") else { return nil }
        let address = parts[3].dropFirst(4).split(separator: "_").joined(separator: ":")
        let indexes = parts.dropFirst(4).compactMap { Int($0.suffix(4), radix: 16) }
        return (address, indexes)
    }

    // MARK: Calls

    /// Runs `body` with C strings, a `const char *const *`.
    private static func withCStrings<R>(_ strings: [String], _ body: (UnsafePointer<UnsafePointer<CChar>?>?, Int) -> R) -> R {
        let pointers = strings.map { strdup($0) }
        defer { pointers.forEach { free($0) } }
        return pointers.map { UnsafePointer($0) }.withUnsafeBufferPointer { body($0.baseAddress, $0.count) }
    }

    /// Calls a method of an object, as BlueZ would.
    func call(_ path: String, _ interface: String, _ method: String, _ body: [DBusValue] = []) async throws -> [DBusValue] {
        start()
        guard let ops, let instance else { throw Self.failed("Bluetooth is not available") }
        switch (interface, method) {
        case (BlueZInterface.adapter, "SetDiscoveryFilter"):
            if case .dictionary(let entries)? = body.first {
                scanUUIDs = entries.first { $0.key.stringValue == "UUIDs" }?.value.stringArray ?? []
                scanDuplicates = entries.first { $0.key.stringValue == "DuplicateData" }?.value.boolValue ?? false
            }
            return []
        case (BlueZInterface.adapter, "StartDiscovery"):
            let duplicates = scanDuplicates
            guard Self.withCStrings(scanUUIDs, { ops.pointee.scan_start!(instance, $0, $1, duplicates) }) else {
                throw Self.failed("Scanning could not start")
            }
            return []
        case (BlueZInterface.adapter, "StopDiscovery"):
            ops.pointee.scan_stop!(instance)
            return []
        case (BlueZInterface.device, "Connect"):
            guard let address = Self.parse(path)?.address else { throw Self.failed("invalid path") }
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                connects.removeValue(forKey: address)?.resume(throwing: Self.failed("Connection replaced"))
                connects[address] = continuation
                if !ops.pointee.connect!(instance, address) {
                    connects.removeValue(forKey: address)?.resume(throwing: Self.failed("Bluetooth is not available"))
                }
            }
            return []
        case (BlueZInterface.device, "Disconnect"):
            guard let address = Self.parse(path)?.address else { throw Self.failed("invalid path") }
            _ = ops.pointee.disconnect!(instance, address)
            return []
        case (BlueZInterface.characteristic, "ReadValue"), (BlueZInterface.descriptor, "ReadValue"):
            guard let parsed = Self.parse(path), parsed.indexes.count >= (interface == BlueZInterface.descriptor ? 3 : 2) else { throw Self.failed("invalid path") }
            let (address, i) = (parsed.address, parsed.indexes)
            let result = await operation { ops.pointee.read!(instance, address, Int32(i[0]), Int32(i[1]), i.count > 2 ? Int32(i[2]) : PERRY_BT_NONE, $0) }
            try Self.check(result.status)
            return [.byteArray(result.value)]
        case (BlueZInterface.characteristic, "WriteValue"), (BlueZInterface.descriptor, "WriteValue"):
            guard let parsed = Self.parse(path), parsed.indexes.count >= (interface == BlueZInterface.descriptor ? 3 : 2),
                  let bytes = body.first?.bytes else { throw Self.failed("invalid path") }
            let (address, i) = (parsed.address, parsed.indexes)
            var withResponse = true
            if body.count > 1, case .dictionary(let entries) = body[1] {
                withResponse = entries.first { $0.key.stringValue == "type" }?.value.stringValue != "command"
            }
            let result = await operation { request in
                bytes.withUnsafeBufferPointer {
                    ops.pointee.write!(instance, address, Int32(i[0]), Int32(i[1]), i.count > 2 ? Int32(i[2]) : PERRY_BT_NONE, withResponse,
                                       perry_bt_bytes(bytes: $0.baseAddress, length: $0.count), request)
                }
            }
            try Self.check(result.status)
            return []
        case (BlueZInterface.characteristic, "StartNotify"), (BlueZInterface.characteristic, "StopNotify"):
            guard let parsed = Self.parse(path), parsed.indexes.count >= 2 else { throw Self.failed("invalid path") }
            let (address, i) = (parsed.address, parsed.indexes)
            let enable = method == "StartNotify"
            try Self.check(await operation { ops.pointee.set_notify!(instance, address, Int32(i[0]), Int32(i[1]), enable, $0) }.status)
            objects[path]?[BlueZInterface.characteristic]?["Notifying"] = .boolean(enable)
            return []
        default:
            throw BlueZError(name: "org.bluez.Error.NotSupported", message: "\(interface).\(method)")
        }
    }

    /// Starts an operation on the PAL, waiting for its completion; `begin` gives whether it could start.
    private func operation(_ begin: (UInt64) -> Bool) async -> (status: Int, value: [UInt8]) {
        nextOperation += 1
        let id = nextOperation
        return await withCheckedContinuation { continuation in
            operations[id] = continuation
            if !begin(id) { operations.removeValue(forKey: id)?.resume(returning: (133, [])) }
        }
    }

    private static func failed(_ message: String) -> BlueZError { BlueZError(name: "org.bluez.Error.Failed", message: message) }

    /// GATT's status as BlueZ's errors.
    private static func check(_ status: Int) throws {
        guard status != 0 else { return }
        let name = switch status {
        case 2, 3: "org.bluez.Error.NotPermitted"
        case 5, 8, 15: "org.bluez.Error.NotAuthorized"
        case 6: "org.bluez.Error.NotSupported"
        case 7: "org.bluez.Error.InvalidOffset"
        case 13: "org.bluez.Error.InvalidValueLength"
        default: "org.bluez.Error.Failed"
        }
        throw BlueZError(name: name, message: "GATT status \(status)")
    }

    // MARK: Objects

    func properties(_ path: String, _ interface: String) -> [String: DBusValue]? { objects[path]?[interface] }

    /// The objects below `path`, a device's services, characteristics and descriptors.
    func objects(under path: String) -> [String: Interfaces] {
        objects.filter { $0.key.hasPrefix(path + "/") }
    }

    /// The objects with `interface`, and its properties.
    func objects(with interface: String) -> [(path: String, properties: [String: DBusValue])] {
        objects.compactMap { path, interfaces in interfaces[interface].map { (path, $0) } }.sorted { $0.path < $1.path }
    }

    /// The adapter: Android's, with Bluetooth LE.
    func adapter() async -> (path: String, properties: [String: DBusValue])? {
        start()
        // The PAL says what the adapter is soon after it is created.
        for _ in 0..<150 where !adapterReported && instance != nil { try? await Task.sleep(nanoseconds: 20_000_000) }
        return objects(with: BlueZInterface.adapter).first
    }

    // MARK: Observers

    func observe(_ observer: @escaping @Sendable (BlueZEvent, Interfaces) -> Void) -> Int {
        nextObserver += 1
        observers[nextObserver] = observer
        Task { await self.startIfNeeded() }
        return nextObserver
    }

    func removeObserver(_ token: Int) { observers[token] = nil }

    private func notify(_ event: BlueZEvent) {
        let path = switch event {
        case .added(let path, _), .removed(let path, _), .changed(let path, _, _): path
        }
        let current = objects[path] ?? [:]
        observers.values.forEach { $0(event, current) }
    }
}
#endif
