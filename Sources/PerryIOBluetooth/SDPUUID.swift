import PerryObjCInterop

// IOBluetoothSDPUUID: a UUID of 2, 4 or 16 bytes, which is an NSData of
// them, as on macOS: its bytes, length, description and equality are
// NSData's. A short UUID stands for the 128-bit one it makes on the
// Bluetooth base UUID (0000xxxx-0000-1000-8000-00805F9B34FB); UUIDs are the
// same UUID when their 128-bit forms are. A UUID widens to a longer length
// and doesn't narrow (nil), as macOS has it.

enum SDPUUIDs {
    static let base: [UInt8] = [0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x10, 0x00, 0x80, 0x00, 0x00, 0x80, 0x5F, 0x9B, 0x34, 0xFB]

    /// The 128-bit form of 2, 4 or 16 bytes.
    static func full(_ bytes: [UInt8]) -> [UInt8]? {
        switch bytes.count {
        case 2: return [0, 0] + bytes + base.dropFirst(4)
        case 4: return bytes + base.dropFirst(4)
        case 16: return bytes
        default: return nil
        }
    }

    /// The UUID's bytes at a length: the same, or longer.
    static func widened(_ bytes: [UInt8], to length: Int) -> [UInt8]? {
        guard length >= bytes.count else { return nil }
        switch (bytes.count, length) {
        case (let from, let to) where from == to: return bytes
        case (2, 4): return [0, 0] + bytes
        case (_, 16): return full(bytes)
        default: return nil
        }
    }
}

@ObjCClass("IOBluetoothSDPUUID")
final class IOBluetoothSDPUUID: NSData {
    var full: [UInt8]? { SDPUUIDs.full(array) }

    /// An instance of `cls` holding the bytes, made as NSData makes its
    /// subclasses' (+dataWithBytes:length:); nil for a length that isn't a UUID's.
    static func make(_ cls: UnsafeRawPointer, _ bytes: [UInt8]) -> NSObject? {
        guard [2, 4, 16].contains(bytes.count) else { return nil }
        typealias Make = @convention(c) (UnsafeRawPointer, UnsafeRawPointer, UnsafeRawPointer?, UInt) -> UnsafeMutableRawPointer?
        let made = bytes.withUnsafeBytes {
            unsafeBitCast(ObjCRuntime.msgSend, to: Make.self)(cls, ObjCRuntime.selector("dataWithBytes:length:"), $0.baseAddress, UInt($0.count))
        }
        return made.map { NSObject(objCArgument: $0) }
    }

    @ObjCClassMethod("uuidWithBytes:length:")
    static func uuid(_ cls: ObjCClass, bytes: UnsafeRawPointer?, length: UInt) -> NSObject? {
        guard let bytes else { return nil }
        return make(cls.pointer, Array(UnsafeRawBufferPointer(start: bytes, count: Int(length))))
    }

    @ObjCClassMethod("uuidWithData:")
    static func uuid(_ cls: ObjCClass, data: NSObject?) -> NSObject? {
        data?.as(NSData.self).flatMap { make(cls.pointer, $0.array) }
    }

    @ObjCClassMethod("uuid16:")
    static func uuid(_ cls: ObjCClass, uuid16 value: UInt16) -> NSObject? { make(cls.pointer, [UInt8(value >> 8), UInt8(value & 0xFF)]) }

    @ObjCClassMethod("uuid32:")
    static func uuid(_ cls: ObjCClass, uuid32 value: UInt32) -> NSObject? {
        make(cls.pointer, [UInt8(value >> 24), UInt8(value >> 16 & 0xFF), UInt8(value >> 8 & 0xFF), UInt8(value & 0xFF)])
    }

    /// The UUID at a length (2, 4 or 16): widened; nil to narrow.
    @ObjCMethod("getUUIDWithLength:")
    func uuid(withLength length: UInt) -> NSObject? {
        guard let bytes = SDPUUIDs.widened(array, to: Int(length)) else { return nil }
        return IOBluetoothSDPUUID.make(IOBluetoothSDPUUID.objCClass.pointer, bytes)
    }

    @ObjCMethod("isEqualToUUID:")
    func isEqual(toUUID other: NSObject?) -> Bool {
        guard let mine = full, let theirs = other?.as(IOBluetoothSDPUUID.self)?.full else { return false }
        return mine == theirs
    }
}
