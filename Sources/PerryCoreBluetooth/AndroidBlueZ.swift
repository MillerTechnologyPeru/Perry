#if os(Android)
import CPerryAndroidBluetooth
import DBus
import Glibc

// Android's Bluetooth, shaped as BlueZ's D-Bus objects so the managers and peripherals work
// unchanged: one adapter (/org/bluez/hci0), a device for each address heard or connected, and below
// a connected device its GATT services, characteristics and descriptors, by their order in the
// device's database (.../service0000/char0001/desc0000). Calls to those objects are answered by
// dev.perry.app.PerryBluetooth, the Java class in the app that drives BluetoothLeScanner and
// BluetoothGatt; what happens afterwards (scan results, connections, answers) it queues as events,
// which this polls for: often while something is going on, else once in a while.

actor BlueZ {
    static let shared = BlueZ()

    static let adapterPath = "/org/bluez/hci0"

    /// path → interface → properties.
    private(set) var objects: [String: Interfaces] = [:]
    private var observers: [Int: @Sendable (BlueZEvent, Interfaces) -> Void] = [:]
    private var nextObserver = 0
    private var started = false
    private var state = ""
    private var scanning = false
    private var scanUUIDs: [String] = []
    private var scanDuplicates = false
    private var nextOperation = 0
    private var connects: [String: CheckedContinuation<Void, Error>] = [:]
    private var operations: [String: CheckedContinuation<(status: Int, value: [UInt8]), Never>] = [:]
    /// A device's database as it is being reported: service, characteristic and descriptor lines.
    private var databases: [String: [(kind: String, fields: [String])]] = [:]
    private var mtus: [String: Int] = [:]
    /// Polls remaining at the quick rate.
    private var busy = 0

    // MARK: Java

    private static func java(_ request: String) -> String? {
        guard let reply = request.withCString({ perry_bluetooth_command($0) }) else { return nil }
        defer { free(reply) }
        return String(cString: reply)
    }

    private static func fields(_ line: Substring) -> [Substring] { line.split(separator: "\t", omittingEmptySubsequences: false) }

    // MARK: Availability

    var isAvailable: Bool { objects[Self.adapterPath] != nil }

    private func start() async {
        guard !started else { return }
        started = true
        _ = Self.java("authorize")
        poll()
        Task.detached { await BlueZ.shared.run() }
    }

    private func run() async {
        while true {
            let quick = busy > 0 || scanning || !connects.isEmpty || !operations.isEmpty
                || objects.values.contains { $0[BlueZInterface.device]?["Connected"]?.boolValue == true }
            try? await Task.sleep(nanoseconds: quick ? 40_000_000 : 500_000_000)
            if busy > 0 { busy -= 1 }
            poll()
        }
    }

    // MARK: Polling

    private func poll() {
        updateAdapter()
        guard let reply = Self.java("events"), !reply.isEmpty else { return }
        for line in reply.split(separator: "\n") { handle(Self.fields(line)) }
    }

    /// The adapter as Android reports it: none without Bluetooth LE; powered when enabled, and the
    /// app allowed to use it.
    private func updateAdapter() {
        guard let reply = Self.java("state") else { return }
        let f = Self.fields(Substring(reply))
        guard f.count >= 3 else { return }
        let supported = f[0] == "1", enabled = f[1] == "1", authorized = f[2] == "1"
        if !authorized, f.count > 3, f[3] == "0" { _ = Self.java("authorize") }
        guard supported else {
            if let interfaces = objects[Self.adapterPath] {
                objects[Self.adapterPath] = nil
                notify(.removed(path: Self.adapterPath, interfaces: Array(interfaces.keys)))
            }
            return
        }
        let properties: [String: DBusValue] = [
            "Powered": .boolean(enabled && authorized), "Authorized": .boolean(authorized),
            "Name": .string("Android"), "Address": .string("00:00:00:00:00:00"),
        ]
        if objects[Self.adapterPath]?[BlueZInterface.adapter] == nil {
            objects[Self.adapterPath, default: [:]][BlueZInterface.adapter] = properties
            notify(.added(path: Self.adapterPath, interfaces: [BlueZInterface.adapter: properties]))
            return
        }
        change(Self.adapterPath, BlueZInterface.adapter, properties)
    }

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

    // MARK: Events

    private func handle(_ f: [Substring]) {
        guard let kind = f.first else { return }
        switch kind {
        case "scan" where f.count >= 9: scanned(f)
        case "connected" where f.count >= 2:
            let address = String(f[1])
            change(Self.devicePath(address), BlueZInterface.device, ["Connected": .boolean(true)])
            connects.removeValue(forKey: address)?.resume()
        case "disconnected" where f.count >= 4: disconnected(String(f[1]), status: Int(f[2]) ?? 0, wasConnected: f[3] == "1")
        case "mtu" where f.count >= 3: mtus[String(f[1])] = Int(f[2])
        case "S", "C", "D":
            guard f.count >= 3 else { return }
            databases[String(f[1]), default: []].append((String(kind), f.dropFirst(2).map(String.init)))
        case "resolved" where f.count >= 3: resolved(String(f[1]))
        case "changed" where f.count >= 5:
            guard let s = Int(f[2]), let c = Int(f[3]) else { return }
            let path = Self.characteristicPath(Self.devicePath(String(f[1])), s, c)
            let value = Self.unhex(f[4])
            objects[path]?[BlueZInterface.characteristic]?["Value"] = .byteArray(value)
            notify(.changed(path: path, interface: BlueZInterface.characteristic, changed: ["Value": .byteArray(value)]))
        case "done" where f.count >= 4:
            operations.removeValue(forKey: String(f[1]))?.resume(returning: (Int(f[2]) ?? 133, Self.unhex(f[3])))
        case "permission": updateAdapter()
        default: break
        }
    }

    private func scanned(_ f: [Substring]) {
        let address = String(f[1])
        let path = Self.devicePath(address)
        var properties: [String: DBusValue] = [
            "Address": .string(address), "AddressType": .string("random"), "RSSI": .int16(Int16(f[3]) ?? -127),
        ]
        if !f[2].isEmpty { properties["Name"] = .string(String(f[2])) }
        if !f[5].isEmpty, let power = Int16(f[5]) { properties["TxPower"] = .int16(power) }
        if !f[6].isEmpty { properties["UUIDs"] = .strings(f[6].split(separator: ",").map(String.init)) }
        if !f[7].isEmpty {
            let parts = f[7].split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            if parts.count == 2, let identifier = UInt16(parts[0]) {
                properties["ManufacturerData"] = .dictionary(DBusValue.Dictionary(keyType: .uint16, valueType: .variant, [
                    .init(key: .uint16(identifier), value: .variant(DBusVariant(.byteArray(Self.unhex(parts[1]))))),
                ])!)
            }
        }
        if !f[8].isEmpty {
            var items: [(String, [UInt8])] = []
            for item in f[8].split(separator: ",") {
                let parts = item.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
                if parts.count == 2 { items.append((String(parts[0]), Self.unhex(parts[1]))) }
            }
            if let service = DBusValue.Dictionary(keyType: .string, valueType: .variant, items.map {
                .init(key: .string($0.0), value: .variant(DBusVariant(.byteArray($0.1))))
            }) { properties["ServiceData"] = .dictionary(service) }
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

    private func disconnected(_ address: String, status: Int, wasConnected: Bool) {
        let path = Self.devicePath(address)
        databases[address] = nil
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
    private func resolved(_ address: String) {
        let path = Self.devicePath(address)
        let lines = databases.removeValue(forKey: address) ?? []
        let mtu = mtus[address] ?? 23
        for line in lines {
            let kind = line.kind, f = line.fields
            var added: (path: String, interface: String, properties: [String: DBusValue])?
            switch kind {
            case "S" where f.count >= 3:
                guard let s = Int(f[0]) else { continue }
                added = (Self.servicePath(path, s), BlueZInterface.service,
                         ["UUID": .string(f[1]), "Primary": .boolean(f[2] == "1"), "Device": .string(path)])
            case "C" where f.count >= 4:
                guard let s = Int(f[0]), let c = Int(f[1]) else { continue }
                added = (Self.characteristicPath(path, s, c), BlueZInterface.characteristic,
                         ["UUID": .string(f[2]), "Service": .string(Self.servicePath(path, s)),
                          "Flags": .strings(Self.flags(Int(f[3]) ?? 0)), "Notifying": .boolean(false), "MTU": .uint16(UInt16(mtu))])
            case "D" where f.count >= 4:
                guard let s = Int(f[0]), let c = Int(f[1]), let d = Int(f[2]) else { continue }
                added = (Self.descriptorPath(path, s, c, d), BlueZInterface.descriptor,
                         ["UUID": .string(f[3]), "Characteristic": .string(Self.characteristicPath(path, s, c))])
            default: break
            }
            guard let added else { continue }
            objects[added.path, default: [:]][added.interface] = added.properties
            notify(.added(path: added.path, interfaces: [added.interface: added.properties]))
        }
        change(path, BlueZInterface.device, ["ServicesResolved": .boolean(true)])
    }

    /// BlueZ's flags for Android's BluetoothGattCharacteristic.getProperties.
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

    private static func unhex<S: StringProtocol>(_ text: S) -> [UInt8] {
        let characters = Array(text.utf8)
        var bytes: [UInt8] = []
        bytes.reserveCapacity(characters.count / 2)
        func nibble(_ c: UInt8) -> UInt8 { c >= 97 ? c - 87 : c >= 65 ? c - 55 : c - 48 }
        var index = 0
        while index + 1 < characters.count {
            bytes.append(nibble(characters[index]) << 4 | nibble(characters[index + 1]))
            index += 2
        }
        return bytes
    }

    private static func hex(_ bytes: [UInt8]) -> String {
        let digits = Array("0123456789abcdef")
        return String(bytes.flatMap { [digits[Int($0 >> 4)], digits[Int($0 & 0xf)]] })
    }

    // MARK: Calls

    /// Calls a method of an object, as BlueZ would.
    func call(_ path: String, _ interface: String, _ method: String, _ body: [DBusValue] = []) async throws -> [DBusValue] {
        await start()
        busy = 50
        switch (interface, method) {
        case (BlueZInterface.adapter, "SetDiscoveryFilter"):
            if case .dictionary(let entries)? = body.first {
                scanUUIDs = entries.first { $0.key.stringValue == "UUIDs" }?.value.stringArray ?? []
                scanDuplicates = entries.first { $0.key.stringValue == "DuplicateData" }?.value.boolValue ?? false
            }
            return []
        case (BlueZInterface.adapter, "StartDiscovery"):
            scanning = true
            _ = Self.java("scan\tstart\t\(scanUUIDs.joined(separator: ","))\t\(scanDuplicates ? 1 : 0)")
            return []
        case (BlueZInterface.adapter, "StopDiscovery"):
            scanning = false
            _ = Self.java("scan\tstop")
            return []
        case (BlueZInterface.device, "Connect"):
            guard let address = Self.parse(path)?.address else { throw Self.failed("invalid path") }
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                connects.removeValue(forKey: address)?.resume(throwing: Self.failed("Connection replaced"))
                connects[address] = continuation
                if Self.java("connect\t\(address)") == nil {
                    connects.removeValue(forKey: address)?.resume(throwing: Self.failed("Bluetooth is not available"))
                }
            }
            return []
        case (BlueZInterface.device, "Disconnect"):
            guard let address = Self.parse(path)?.address else { throw Self.failed("invalid path") }
            _ = Self.java("disconnect\t\(address)")
            return []
        case (BlueZInterface.characteristic, "ReadValue"), (BlueZInterface.descriptor, "ReadValue"):
            guard let parsed = Self.parse(path), parsed.indexes.count >= (interface == BlueZInterface.descriptor ? 3 : 2) else { throw Self.failed("invalid path") }
            let (address, i) = (parsed.address, parsed.indexes)
            let result = await operation(interface == BlueZInterface.descriptor ? "dread\t\(address)\t\(i[0])\t\(i[1])\t\(i[2])"
                                                                                 : "read\t\(address)\t\(i[0])\t\(i[1])")
            try Self.check(result.status)
            return [.byteArray(result.value)]
        case (BlueZInterface.characteristic, "WriteValue"), (BlueZInterface.descriptor, "WriteValue"):
            guard let parsed = Self.parse(path), parsed.indexes.count >= (interface == BlueZInterface.descriptor ? 3 : 2),
                  let bytes = body.first?.bytes else { throw Self.failed("invalid path") }
            let (address, i) = (parsed.address, parsed.indexes)
            if interface == BlueZInterface.descriptor {
                try Self.check(await operation("dwrite\t\(address)\t\(i[0])\t\(i[1])\t\(i[2])\t\(Self.hex(bytes))").status)
            } else {
                var command = false
                if body.count > 1, case .dictionary(let entries) = body[1] {
                    command = entries.first { $0.key.stringValue == "type" }?.value.stringValue == "command"
                }
                try Self.check(await operation("write\t\(address)\t\(i[0])\t\(i[1])\t\(command ? 1 : 0)\t\(Self.hex(bytes))").status)
            }
            return []
        case (BlueZInterface.characteristic, "StartNotify"), (BlueZInterface.characteristic, "StopNotify"):
            guard let parsed = Self.parse(path), parsed.indexes.count >= 2 else { throw Self.failed("invalid path") }
            let (address, i) = (parsed.address, parsed.indexes)
            let enable = method == "StartNotify"
            try Self.check(await operation("notify\t\(address)\t\(i[0])\t\(i[1])\t\(enable ? 1 : 0)").status)
            objects[path]?[BlueZInterface.characteristic]?["Notifying"] = .boolean(enable)
            return []
        default:
            throw BlueZError(name: "org.bluez.Error.NotSupported", message: "\(interface).\(method)")
        }
    }

    /// Runs a GATT operation on Java's queue, waiting for its answer.
    private func operation(_ request: String) async -> (status: Int, value: [UInt8]) {
        nextOperation += 1
        let id = String(nextOperation)
        return await withCheckedContinuation { continuation in
            operations[id] = continuation
            if Self.java("\(request)\t\(id)") == nil { operations.removeValue(forKey: id)?.resume(returning: (133, [])) }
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
        await start()
        return objects(with: BlueZInterface.adapter).first
    }

    // MARK: Observers

    func observe(_ observer: @escaping @Sendable (BlueZEvent, Interfaces) -> Void) -> Int {
        nextObserver += 1
        observers[nextObserver] = observer
        Task { await start() }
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
