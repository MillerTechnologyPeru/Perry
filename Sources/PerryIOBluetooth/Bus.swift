import BlueZ
import DBus

// BlueZ, through PureSwift's BlueZ clients on the system bus: one
// connection, made on first use and made again if it closes. Each question
// reads BlueZ's objects afresh (GetManagedObjects), as IOBluetooth's calls
// answer what the controller knows now; the adapter is BlueZ's first
// (hci0), and its devices are those under it.

/// An object's interfaces, each with its properties.
typealias Interfaces = [String: [String: DBusValue]]

enum BlueZName {
    static let adapter = "org.bluez.Adapter1"
    static let device = "org.bluez.Device1"
}

actor Bus {
    static let shared = Bus()

    private var connection: DBusConnection?

    /// The connection; nil when there is no system bus.
    func connect() async -> DBusConnection? {
        if let connection, await connection.isConnected { return connection }
        connection = try? await DBusConnection.connect(to: .system)
        return connection
    }

    /// BlueZ's objects now; none when BlueZ isn't running.
    func objects() async -> [String: Interfaces] {
        guard let connection = await connect(),
              let managed = try? await BlueZ(connection: connection).getManagedObjects() else { return [:] }
        var objects: [String: Interfaces] = [:]
        for entry in managed {
            guard let path = entry.key.pathValue, case .dictionary(let interfaces) = entry.value.unwrapped else { continue }
            var parsed: Interfaces = [:]
            for interface in interfaces {
                guard let name = interface.key.stringValue, case .dictionary(let properties) = interface.value.unwrapped else { continue }
                var values: [String: DBusValue] = [:]
                for property in properties {
                    if let key = property.key.stringValue { values[key] = property.value.unwrapped }
                }
                parsed[name] = values
            }
            objects[path] = parsed
        }
        return objects
    }

    /// The first adapter, as BlueZ numbers them, and its properties.
    func adapter() async -> (path: String, properties: [String: DBusValue])? {
        let objects = await objects()
        return objects.compactMap { path, interfaces in interfaces[BlueZName.adapter].map { (path, $0) } }
            .sorted { $0.0 < $1.0 }.first
    }

    /// The adapter's devices, and their properties.
    func devices() async -> [(path: String, properties: [String: DBusValue])] {
        let objects = await objects()
        guard let adapter = objects.compactMap({ path, interfaces in interfaces[BlueZName.adapter] != nil ? path : nil }).sorted().first
        else { return [] }
        return objects.compactMap { path, interfaces in
            guard path.hasPrefix(adapter + "/"), let device = interfaces[BlueZName.device] else { return nil }
            return (path, device)
        }.sorted { $0.0 < $1.0 }
    }

    /// The device of an address ("AA:BB:CC:DD:EE:FF"), as BlueZ knows it.
    func device(address: String) async -> (path: String, properties: [String: DBusValue])? {
        await devices().first { $0.properties["Address"]?.stringValue?.uppercased() == address.uppercased() }
    }

    func adapterClient(_ path: String) async -> BlueZ.Adapter? {
        guard let connection = await connect() else { return nil }
        return try? BlueZ.Adapter(connection: connection, path: path)
    }

    func deviceClient(_ path: String) async -> BlueZ.Device? {
        guard let connection = await connect() else { return nil }
        return try? BlueZ.Device(connection: connection, path: path)
    }
}

/// Bluetooth device addresses: BlueZ's "AA:BB:CC:DD:EE:FF", IOBluetooth's
/// "aa-bb-cc-dd-ee-ff", and the six bytes of BluetoothDeviceAddress.
enum Address {
    /// The bytes of an address in either form (":" or "-" between bytes, or none).
    static func bytes(_ text: String) -> [UInt8]? {
        let digits = text.filter { $0 != ":" && $0 != "-" }
        guard digits.count == 12 else { return nil }
        var bytes: [UInt8] = []
        var index = digits.startIndex
        for _ in 0..<6 {
            let next = digits.index(index, offsetBy: 2)
            guard let byte = UInt8(digits[index..<next], radix: 16) else { return nil }
            bytes.append(byte)
            index = next
        }
        return bytes
    }

    static func iobluetooth(_ bytes: [UInt8]) -> String {
        bytes.map { byte in let hex = String(byte, radix: 16); return hex.count == 1 ? "0" + hex : hex }.joined(separator: "-")
    }

    static func bluez(_ bytes: [UInt8]) -> String { iobluetooth(bytes).replacingOccurrences("-", ":").uppercased() }
}

private extension String {
    func replacingOccurrences(_ target: Character, _ replacement: Character) -> String {
        String(map { $0 == target ? replacement : $0 })
    }
}
