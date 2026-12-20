import CoreBluetoothPrivate
import FoundationEssentials
import PerryObjCInterop

// CBUUID: a Bluetooth UUID, 16, 32 or 128 bits. The short forms stand for
// UUIDs of the Bluetooth base UUID, 0000xxxx-0000-1000-8000-00805F9B34FB,
// and a 128-bit UUID of that form is shortened, as Darwin does, so that
// both spellings are the same UUID and print alike.

/// A UUID's 16 bytes, and how many of them its short form keeps (2, 4, 16).
struct BluetoothUUID: Hashable, Sendable {
    let bytes: [UInt8]
    let length: Int

    init(bytes: [UInt8], shorten: Bool = true) {
        let input = [2, 4, 16].contains(bytes.count) ? bytes : Array(repeating: 0, count: 16)
        let expanded = expandedBluetoothUUID(input)
        self.bytes = withUnsafeBytes(of: expanded.uuid) { Array($0) }
        self.length = shorten ? shortenedBluetoothUUID(self.bytes).count : input.count
    }

    /// Parses a full or short Bluetooth UUID, including the legacy 0x prefix.
    init?(string: String) { self.init(string: string, shorten: true) }

    init?(string: String, shorten: Bool) {
        var text = Substring(string)
        if text.hasPrefix("0x") || text.hasPrefix("0X") { text = text.dropFirst(2) }
        let hex = String(text.filter { $0 != "-" })
        guard [4, 8, 32].contains(hex.count), let bytes = hexBytes(hex) else { return nil }
        self.init(bytes: bytes, shorten: shorten)
    }

    var data: [UInt8] {
        switch length {
        case 2: return Array(bytes[2..<4])
        case 4: return Array(bytes[0..<4])
        default: return bytes
        }
    }

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.bytes == rhs.bytes }

    func hash(into hasher: inout Hasher) { hasher.combine(bytes) }

    /// The canonical short form, or a full uppercase UUID.
    var string: String { bluetoothUUIDText(data) }

    /// The full UUID used by BlueZ.
    var bluezString: String { bluetoothUUIDText(bytes).lowercased() }

}

final class UUIDState: ObjectState {
    var uuid = BluetoothUUID(bytes: [0, 0])
}

@ObjCClass("CBUUID")
open class CBUUID: NSObject {
    static let states = StateTable<UUIDState>()
    var uuid: BluetoothUUID {
        get { CBUUID.states[objcObject].uuid }
        set { CBUUID.states[objcObject].uuid = newValue }
    }

    @ObjCMethod("dealloc")
    func dealloc() {
        CBUUID.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: CBUUID.objCClass.pointer)
    }

    static func make(_ uuid: BluetoothUUID) -> CBUUID {
        let object = CBUUID.objCClass.object.newInstance().unsafeCast(to: CBUUID.self)
        object.uuid = uuid
        return object
    }

    /// A string that is not a UUID ends the app, as Darwin's
    /// NSInternalInconsistencyException does.
    @ObjCClassMethod("UUIDWithString:")
    static func make(string: String) -> CBUUID {
        guard let uuid = BluetoothUUID(string: string, shorten: false) else {
            bluetoothFatal("Terminating app due to uncaught exception 'NSInternalInconsistencyException', reason: 'String \(string) does not represent a valid UUID'")
        }
        return make(uuid)
    }

    @ObjCClassMethod("UUIDWithData:")
    static func make(data: NSData) -> CBUUID { make(BluetoothUUID(bytes: data.byteArray, shorten: false)) }

    @ObjCClassMethod("UUIDWithNSUUID:")
    static func make(nsuuid: NSUUID) -> CBUUID { make(BluetoothUUID(string: nsuuid.uuidString(), shorten: false) ?? BluetoothUUID(bytes: [0, 0])) }

    @ObjCMethod("UUIDString") func uuidString() -> String { uuid.string }
    @ObjCMethod("description") func description() -> String { uuid.string }
    @ObjCMethod("data") func data() -> NSData { NSData.of(uuid.data) }

    @ObjCMethod("isEqual:")
    func isEqual(_ other: NSObject?) -> Bool {
        guard let other, other.is(CBUUID.self) else { return false }
        return other.unsafeCast(to: CBUUID.self).uuid.bytes == uuid.bytes
    }

    @ObjCMethod("hash") func hash() -> UInt { UInt(bitPattern: uuid.bytes.hashValue) }

    @ObjCMethod("copyWithZone:")
    func copy(zone: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? { ObjCRuntime.retain(objcObject) }
}
