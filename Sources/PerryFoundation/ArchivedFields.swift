import CPerryFoundation
import FoundationEssentials
import PerryObjCInterop

/// An archived object's keyed fields, kept as they were decoded so the
/// object archives again as it was: for classes whose archives hold more
/// than the object here uses (a number formatter in a xib that Interface
/// Builder reads and compiles to a nib).
final class ArchivedFields {
    enum Kind {
        case object, bool, integer, bytes
    }

    typealias Field = (key: String, kind: Kind)

    private let fields: [Field]
    private var objects: [String: id] = [:]
    private var numbers: [String: Int] = [:]
    private var bytes: [String: [UInt8]] = [:]

    /// Decodes the fields the coder has.
    init(coder: id, fields: [Field]) {
        self.fields = fields
        for (key, kind) in fields {
            let name = Strings.autoreleased(key)
            guard ObjC.sendBool(coder, ObjC.selector("containsValueForKey:"), name) else { continue }
            switch kind {
            case .object:
                if let value = ObjC.send(coder, ObjC.selector("decodeObjectForKey:"), name) { objects[key] = ObjC.retain(value) }
            case .bool:
                numbers[key] = ObjC.sendBool(coder, ObjC.selector("decodeBoolForKey:"), name) ? 1 : 0
            case .integer:
                numbers[key] = ObjC.sendInt(coder, ObjC.selector("decodeIntegerForKey:"), name)
            case .bytes:
                typealias Decode = @convention(c) (id?, SEL, id?, UnsafeMutablePointer<UInt>?) -> UnsafeRawPointer?
                var length: UInt = 0
                let decode = unsafeBitCast(ObjC.msgSend, to: Decode.self)
                if let start = decode(coder, ObjC.selector("decodeBytesForKey:returnedLength:"), name, &length) {
                    bytes[key] = Array(UnsafeRawBufferPointer(start: start, count: Int(length)))
                }
            }
        }
    }

    deinit {
        objects.values.forEach { ObjC.release($0) }
    }

    func object(_ key: String) -> id? { objects[key] }
    func string(_ key: String) -> String? { objects[key].flatMap { ObjC.isKind($0, of: Strings.stringClass) ? Strings.value(of: $0) : nil } }
    func integer(_ key: String) -> Int? { numbers[key] }
    func bool(_ key: String) -> Bool? { numbers[key].map { $0 != 0 } }

    /// Encodes the fields that were decoded, under their keys.
    func encode(coder: id) {
        typealias EncodeObject = @convention(c) (id?, SEL, id?, id?) -> Void
        typealias EncodeInteger = @convention(c) (id?, SEL, Int, id?) -> Void
        typealias EncodeBool = @convention(c) (id?, SEL, Bool, id?) -> Void
        typealias EncodeBytes = @convention(c) (id?, SEL, UnsafeRawPointer?, UInt, id?) -> Void
        for (key, kind) in fields {
            let name = Strings.autoreleased(key)
            switch kind {
            case .object:
                guard let value = objects[key] else { continue }
                unsafeBitCast(ObjC.msgSend, to: EncodeObject.self)(coder, ObjC.selector("encodeObject:forKey:"), value, name)
            case .bool:
                guard let value = numbers[key] else { continue }
                unsafeBitCast(ObjC.msgSend, to: EncodeBool.self)(coder, ObjC.selector("encodeBool:forKey:"), value != 0, name)
            case .integer:
                guard let value = numbers[key] else { continue }
                unsafeBitCast(ObjC.msgSend, to: EncodeInteger.self)(coder, ObjC.selector("encodeInteger:forKey:"), value, name)
            case .bytes:
                guard let value = bytes[key] else { continue }
                value.withUnsafeBytes {
                    unsafeBitCast(ObjC.msgSend, to: EncodeBytes.self)(coder, ObjC.selector("encodeBytes:length:forKey:"), $0.baseAddress,
                                                                      UInt(value.count), name)
                }
            }
        }
    }
}

/// What a decimal number is archived as: its exponent, length, sign and
/// mantissa. Decoding one gives an NSDecimalNumber, as on Darwin, which
/// archives under this name again (a nib's text field value, or a number
/// formatter's minimum and maximum).
@ObjCClass("NSDecimalNumberPlaceholder")
public final class NSDecimalNumberPlaceholder: NSObject {
    /// The number, +1, in place of the placeholder, which is released.
    @ObjCMethod("initWithCoder:")
    func initialize(coder: ObjCObject) -> UnsafeMutableRawPointer? {
        func has(_ key: String) -> Bool { ObjC.sendBool(coder.id, ObjC.selector("containsValueForKey:"), Strings.autoreleased(key)) }
        func integer(_ key: String) -> Int {
            has(key) ? ObjC.sendInt(coder.id, ObjC.selector("decodeIntegerForKey:"), Strings.autoreleased(key)) : 0
        }
        func flag(_ key: String) -> Bool { has(key) && ObjC.sendBool(coder.id, ObjC.selector("decodeBoolForKey:"), Strings.autoreleased(key)) }
        var value = PerryDecimal()
        value.exponent = Int32(truncatingIfNeeded: integer("NS.exponent"))
        value.length = UInt32(max(0, min(integer("NS.length"), PerryDecimal.maxSize)))
        value.isNegative = flag("NS.negative")
        value.isCompact = flag("NS.compact")
        typealias Decode = @convention(c) (id?, SEL, id?, UnsafeMutablePointer<UInt>?) -> UnsafeRawPointer?
        var length: UInt = 0
        let decode = unsafeBitCast(ObjC.msgSend, to: Decode.self)
        if has("NS.mantissa"), let start = decode(coder.id, ObjC.selector("decodeBytesForKey:returnedLength:"),
                                                  Strings.autoreleased("NS.mantissa"), &length) {
            let bytes = UnsafeRawBufferPointer(start: start, count: Int(length))
            // NS_BigEndian is 2.
            let big = integer("NS.mantissa.bo") == 2
            for index in 0 ..< min(PerryDecimal.maxSize, bytes.count / 2) {
                let (first, second) = (UInt16(bytes[index * 2]), UInt16(bytes[index * 2 + 1]))
                value.mantissa[index] = big ? first << 8 | second : second << 8 | first
            }
        }
        return DecimalNumbers.make(nil, value).flatMap { ObjC.retain($0) }
    }
}
