import CPerryFoundation
import FoundationEssentials
import FoundationPrivate
import PerryObjCInterop

/// An NSUUID's value: swift-foundation's UUID.
final class UUIDStorage {
    let uuid: UUID

    init(_ uuid: UUID) {
        self.uuid = uuid
    }
}

enum UUIDs {
    nonisolated(unsafe) static var uuidClass: Class!

    static func uuid(_ object: id?) -> UUID? {
        Storage.get(object, as: UUIDStorage.self)?.uuid
    }

    static func initialize(_ object: id?, _ uuid: UUID?) -> id? {
        guard let object else { return nil }
        guard let uuid else {
            ObjC.release(object)
            return nil
        }
        Storage.set(object, UUIDStorage(uuid))
        return object
    }

}

/// NSUUID.
@ObjCClass("NSUUID")
public final class NSUUID: NSObject {
    /// Set-up after the class is defined.
    override public class func didDefineObjCClass(_ cls: ObjCClass) {
        NSObject.registerObjCCategoryStorageAllocated(cls)
        UUIDs.uuidClass = cls.storage
    }

    var uuid: UUID? { UUIDs.uuid(objcObject) }

    private func setUUID(_ uuid: UUID?) -> Self? {
        guard let uuid else { return nil }
        Storage.set(objcObject, UUIDStorage(uuid))
        return self
    }

    @ObjCClassMethod("UUID")
    static func make(_ cls: ObjCClass) -> NSUUID? {
        Storage.allocate(cls.pointer).flatMap { NSUUID(objCOwned: $0).setUUID(UUID()) }
    }

    @ObjCMethod("init") func initialize() -> Self? { setUUID(UUID()) }

    @ObjCMethod("initWithUUIDString:")
    func initialize(string: String?) -> Self? { setUUID(string.flatMap { UUID(uuidString: $0) }) }

    /// uuid_t, 16 bytes.
    @ObjCMethod("initWithUUIDBytes:")
    func initialize(bytes: UnsafePointer<UInt8>?) -> Self? {
        let b = bytes.map { Array(UnsafeBufferPointer(start: $0, count: 16)) } ?? Array(repeating: 0, count: 16)
        return setUUID(UUID(uuid: (b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7],
                                   b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15])))
    }

    @ObjCMethod("getUUIDBytes:")
    func getBytes(_ bytes: UnsafeMutablePointer<UInt8>) {
        guard let uuid else { return }
        withUnsafeBytes(of: uuid.uuid) { raw in
            for index in 0..<16 { bytes[index] = raw[index] }
        }
    }

    @ObjCMethod("dealloc")
    func dealloc() {
        Storage.set(objcObject, nil)
        ObjC.superDealloc(objcObject, from: UUIDs.uuidClass)
    }

    @ObjCMethod("UUIDString") func string() -> String { uuid?.uuidString ?? "" }

    @ObjCMethod("description")
    func description() -> String { "<__NSConcreteUUID \(objcObject)> \(uuid?.uuidString ?? "")" }

    @ObjCMethod("isEqual:")
    func isEqual(_ other: ObjCObject?) -> Bool {
        guard let other, other.is(NSUUID.self) else { return false }
        return other.unsafeCast(to: NSUUID.self).uuid == uuid
    }

    /// NSComparisonResult, by the 16 bytes in order, as memcmp compares them.
    @ObjCMethod("compare:")
    func compare(_ other: NSUUID) -> Int {
        let zero = UUIDValue(bytes: Array(repeating: 0, count: 16))!
        let left = uuid.flatMap { UUIDValue(bytes: withUnsafeBytes(of: $0.uuid) { Array($0) }) } ?? zero
        let right = other.uuid.flatMap { UUIDValue(bytes: withUnsafeBytes(of: $0.uuid) { Array($0) }) } ?? zero
        return left.compare(right)
    }

    @ObjCMethod("hash") func hash() -> UInt { UInt(bitPattern: uuid?.hashValue ?? 0) }
    @ObjCMethod("copyWithZone:") func copy(zone: UnsafeMutableRawPointer?) -> NSUUID { self }
}
