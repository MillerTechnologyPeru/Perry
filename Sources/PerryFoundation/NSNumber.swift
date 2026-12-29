import CPerryFoundation
import FoundationEssentials
import FoundationPrivate
import FoundationInternationalization
import Glibc
import PerryObjCInterop
import Synchronization

/// An NSNumber's value.
final class NumberStorage {
    typealias Value = NumberValue.Value

    let numeric: NumberValue

    init(_ value: Value, encoding: String? = nil) {
        numeric = NumberValue(value, encoding: encoding)
    }

    var value: Value { numeric.value }
    var int64: Int64 { numeric.int64 }
    var uint64: UInt64 { numeric.uint64 }
    var double: Double { numeric.double }
    var isFloatingPoint: Bool { numeric.isFloatingPoint }
    var description: String { numeric.description }

    func compare(_ other: NumberStorage) -> Int { numeric.compare(other.numeric) }
}

/// The type encodings -objCType returns, which live as long as the process.
enum NumberTypes {
    nonisolated(unsafe) static let encodings: [String: UnsafePointer<CChar>] = Dictionary(uniqueKeysWithValues:
        ["c", "C", "s", "S", "i", "I", "q", "Q", "f", "d"].map { name in
            (name, name.withCString { UnsafePointer(strdup($0)!) })
        })
}

/// CoreFoundation's constant numbers (kCFNumberNaN and the infinities), kept
/// alive for the process.
@ObjCConstants
enum NumberConstants {
    nonisolated(unsafe) static let kCFNumberNaN: UnsafeMutableRawPointer? = constant(.nan)
    nonisolated(unsafe) static let kCFNumberPositiveInfinity: UnsafeMutableRawPointer? = constant(.infinity)
    nonisolated(unsafe) static let kCFNumberNegativeInfinity: UnsafeMutableRawPointer? = constant(-.infinity)

    private static func constant(_ value: Double) -> UnsafeMutableRawPointer? {
        ObjC.retain(Numbers.make(nil, .double(value)))
    }
}

enum Numbers {
    nonisolated(unsafe) static var numberClass: Class!
    nonisolated(unsafe) static var constantIntegerClass: Class!
    nonisolated(unsafe) static var constantDoubleClass: Class!
    nonisolated(unsafe) static var constantFloatClass: Class!
    nonisolated(unsafe) static var booleanClass: Class!
    /// The class of the small numbers kept for good.
    nonisolated(unsafe) static var keptClass: Class?

    /// A number's value, read from the static layouts of literals and
    /// kCFBooleanTrue/False, or from the storage of allocated numbers.
    static func storage(_ object: id?) -> NumberStorage {
        guard let object else { return NumberStorage(.signed(0)) }
        switch ObjC.objectGetClass(object) {
        case constantIntegerClass:
            let encoding = object.load(fromByteOffset: DarwinLayout.numberEncoding, as: UnsafePointer<CChar>?.self)?.pointee ?? 0
            let raw = object.loadUnaligned(fromByteOffset: DarwinLayout.integerNumberValue, as: UInt64.self)
            // Unsigned encodings: C, S, I, L, Q.
            if "CSILQ".utf8.contains(UInt8(bitPattern: encoding)) {
                let type = String(UnicodeScalar(UInt8(bitPattern: encoding)))
                return NumberStorage(.unsigned(raw), encoding: type == "L" ? "Q" : type)
            }
            let type = String(UnicodeScalar(UInt8(bitPattern: encoding)))
            return NumberStorage(.signed(Int64(bitPattern: raw)), encoding: type == "l" ? "q" : type)
        case constantDoubleClass:
            return NumberStorage(.double(object.loadUnaligned(fromByteOffset: DarwinLayout.floatingNumberValue, as: Double.self)))
        case constantFloatClass:
            return NumberStorage(.double(Double(object.load(fromByteOffset: DarwinLayout.floatingNumberValue, as: Float.self))), encoding: "f")
        case booleanClass:
            // The value follows the isa: at 4 on 32-bit, whose ABIs align a
            // uint64_t in a structure to 4, and at 8 on 64-bit.
            return NumberStorage(.bool(object.loadUnaligned(fromByteOffset: MemoryLayout<UnsafeRawPointer>.size, as: UInt64.self) != 0))
        default:
            return Storage.get(object, as: NumberStorage.self) ?? NumberStorage(.signed(0))
        }
    }

    /// The numbers kept for good, by kind and value. Darwin's small numbers
    /// are tagged pointers, which are never deallocated, and programs count
    /// on it: one kept with OBJC_ASSOCIATION_ASSIGN is read long after its
    /// last release. So small whole numbers and booleans are each made
    /// once and never freed.
    private struct Kept: Hashable {
        let kind: UInt8
        let bits: UInt64
        let encoding: String
    }
    private static let kept = Mutex<[Kept: UInt]>([:])

    static func isKept(_ value: NumberStorage.Value, encoding: String? = nil) -> Bool {
        keptKey(NumberStorage(value, encoding: encoding).numeric) != nil
    }

    private static func keptKey(_ numberValue: NumberValue) -> Kept? {
        let encoding = numberValue.encoding
        switch numberValue.value {
        case .signed(let number): return (-1024...4096).contains(number) ? Kept(kind: 0, bits: UInt64(bitPattern: number), encoding: encoding) : nil
        case .unsigned(let number): return number <= 4096 ? Kept(kind: 1, bits: number, encoding: encoding) : nil
        case .double(let number):
            return number == number.rounded() && abs(number) <= 4096 ? Kept(kind: 2, bits: number.bitPattern, encoding: encoding) : nil
        case .bool(let flag): return Kept(kind: 3, bits: flag ? 1 : 0, encoding: encoding)
        }
    }

    static func make(_ cls: id?, _ value: NumberStorage.Value, encoding: String? = nil) -> id? {
        // Bridged booleans must have CFBoolean identity. Flutter's message
        // codec distinguishes them from numeric zero and one by type.
        if cls == nil || cls == UnsafeMutableRawPointer(numberClass), case .bool(let flag) = value {
            return perry_foundation_boolean(flag ? 1 : 0)
        }
        let storage = NumberStorage(value, encoding: encoding)
        if cls == nil || cls == UnsafeMutableRawPointer(numberClass), let key = keptKey(storage.numeric) {
            if let known = kept.withLock({ $0[key] }) { return UnsafeMutableRawPointer(bitPattern: known) }
            // An instance of the class whose retain and release do nothing,
            // as a tagged pointer's do: a release too many, harmless on
            // Darwin, must not free a number the table still gives out.
            guard let object = Storage.allocate(UnsafeMutableRawPointer(keptClass ?? numberClass)) else { return nil }
            Storage.set(object, storage)
            // The table's reference is never released; another thread's
            // number for the same value, made meanwhile, is the one kept.
            let stored = kept.withLock { table -> UInt in
                if let existing = table[key] { return existing }
                table[key] = UInt(bitPattern: object)
                return UInt(bitPattern: object)
            }
            if stored != UInt(bitPattern: object) { ObjC.release(object) }
            return UnsafeMutableRawPointer(bitPattern: stored)
        }
        guard let object = Storage.allocate(cls ?? UnsafeMutableRawPointer(numberClass)) else { return nil }
        Storage.set(object, storage)
        return ObjC.autorelease(object)
    }

    static func initialize(_ object: id?, _ value: NumberStorage.Value) -> id? {
        if let object { Storage.set(object, NumberStorage(value)) }
        return object
    }


    /// A new number wrapped for returning, +0.
    static func wrapped(_ cls: ObjCClass, _ value: NumberStorage.Value, encoding: String? = nil) -> NSNumber {
        NSNumber(objCReturnValue: make(cls.pointer, value, encoding: encoding))
    }
}

/// NSNumber.
/// A number is a value, as on Darwin, where code that takes either asks
/// whether what it has is an NSValue.
@ObjCClass("NSNumber")
public class NSNumber: NSValue {
    /// What the Swift runtime asks to tell Foundation's classes apart.
    @ObjCMethod("isNSNumber__") func isNSNumber__() -> Bool { true }

    /// Set-up after the class is defined.
    override public class func didDefineObjCClass(_ cls: ObjCClass) {
        NSObject.registerObjCCategoryStorageAllocated(cls)
        Numbers.numberClass = cls.storage
    }

    /// NSNumber for the private classes numbers are made in (the kept and
    /// constant numbers, the booleans), as archivers see Darwin's; a
    /// subclass such as NSDecimalNumber stays itself.
    @ObjCMethod("classForCoder")
    func numberClassForCoder() -> UnsafeMutableRawPointer? {
        let cls = ObjC.objectGetClass(objcObject)
        let privates = [Numbers.keptClass, Numbers.booleanClass, Numbers.constantIntegerClass, Numbers.constantDoubleClass,
                        Numbers.constantFloatClass]
        if let cls, privates.contains(where: { $0 == cls }) { return UnsafeMutableRawPointer(Numbers.numberClass) }
        return cls.map { UnsafeMutableRawPointer($0) }
    }

    private var number: NumberStorage { Numbers.storage(objcObject) }

    /// An -init…'s result, +1, as the receiver is released when the method
    /// returns: the number kept for good for a small value (see
    /// Numbers.kept), in place of the one allocated, or the receiver.
    private func setValue(_ value: NumberStorage.Value, encoding: String? = nil) -> UnsafeMutableRawPointer? {
        if ObjC.objectGetClass(objcObject) == Numbers.numberClass, Numbers.isKept(value, encoding: encoding),
           let kept = Numbers.make(nil, value, encoding: encoding) {
            return ObjC.retain(kept)
        }
        Storage.set(objcObject, NumberStorage(value, encoding: encoding))
        return ObjC.retain(objcObject)
    }

    // MARK: Creating. Narrow integer arguments are read at their declared
    // width: the caller need not extend them to the full register.

    @ObjCClassMethod("numberWithInteger:")
    static func number(_ cls: ObjCClass, integer: Int) -> NSNumber { Numbers.wrapped(cls, .signed(Int64(integer))) }

    @ObjCClassMethod("numberWithLong:")
    static func number(_ cls: ObjCClass, long: Int) -> NSNumber { Numbers.wrapped(cls, .signed(Int64(long))) }

    @ObjCClassMethod("numberWithLongLong:")
    static func number(_ cls: ObjCClass, longLong: Int64) -> NSNumber { Numbers.wrapped(cls, .signed(longLong)) }

    @ObjCClassMethod("numberWithUnsignedInteger:")
    static func number(_ cls: ObjCClass, unsignedInteger: UInt) -> NSNumber {
        Numbers.wrapped(cls, .unsigned(UInt64(unsignedInteger)))
    }

    @ObjCClassMethod("numberWithUnsignedLong:")
    static func number(_ cls: ObjCClass, unsignedLong: UInt) -> NSNumber { Numbers.wrapped(cls, .unsigned(UInt64(unsignedLong))) }

    @ObjCClassMethod("numberWithUnsignedLongLong:")
    static func number(_ cls: ObjCClass, unsignedLongLong: UInt64) -> NSNumber { Numbers.wrapped(cls, .unsigned(unsignedLongLong)) }

    @ObjCClassMethod("numberWithInt:")
    static func number(_ cls: ObjCClass, int: Int32) -> NSNumber { Numbers.wrapped(cls, .signed(Int64(int)), encoding: "i") }

    @ObjCClassMethod("numberWithUnsignedInt:")
    static func number(_ cls: ObjCClass, unsignedInt: UInt32) -> NSNumber { Numbers.wrapped(cls, .unsigned(UInt64(unsignedInt)), encoding: "q") }

    @ObjCClassMethod("numberWithUnsignedShort:")
    static func number(_ cls: ObjCClass, unsignedShort: UInt16) -> NSNumber { Numbers.wrapped(cls, .unsigned(UInt64(unsignedShort)), encoding: "i") }

    @ObjCClassMethod("numberWithUnsignedChar:")
    static func number(_ cls: ObjCClass, unsignedChar: UInt8) -> NSNumber { Numbers.wrapped(cls, .unsigned(UInt64(unsignedChar)), encoding: "s") }

    @ObjCClassMethod("numberWithShort:")
    static func number(_ cls: ObjCClass, short: Int16) -> NSNumber { Numbers.wrapped(cls, .signed(Int64(short)), encoding: "s") }

    @ObjCClassMethod("numberWithChar:")
    static func number(_ cls: ObjCClass, char: Int8) -> NSNumber { Numbers.wrapped(cls, .signed(Int64(char)), encoding: "c") }

    @ObjCClassMethod("numberWithBool:")
    static func number(_ cls: ObjCClass, bool: Bool) -> NSNumber { Numbers.wrapped(cls, .bool(bool)) }

    @ObjCClassMethod("numberWithDouble:")
    static func number(_ cls: ObjCClass, double: Double) -> NSNumber { Numbers.wrapped(cls, .double(double)) }

    @ObjCClassMethod("numberWithFloat:")
    static func number(_ cls: ObjCClass, float: Float) -> NSNumber { Numbers.wrapped(cls, .double(Double(float)), encoding: "f") }

    @ObjCMethod("initWithInteger:") func initialize(integer: Int) -> UnsafeMutableRawPointer? { setValue(.signed(Int64(integer))) }
    @ObjCMethod("initWithLongLong:") func initialize(longLong: Int64) -> UnsafeMutableRawPointer? { setValue(.signed(longLong)) }
    @ObjCMethod("initWithUnsignedInteger:") func initialize(unsignedInteger: UInt) -> UnsafeMutableRawPointer? { setValue(.unsigned(UInt64(unsignedInteger))) }
    @ObjCMethod("initWithInt:") func initialize(int: Int32) -> UnsafeMutableRawPointer? { setValue(.signed(Int64(int)), encoding: "i") }
    @ObjCMethod("initWithBool:") func initialize(bool: Bool) -> UnsafeMutableRawPointer? { setValue(.bool(bool)) }
    @ObjCMethod("initWithDouble:") func initialize(double: Double) -> UnsafeMutableRawPointer? { setValue(.double(double)) }
    @ObjCMethod("initWithFloat:") func initialize(float: Float) -> UnsafeMutableRawPointer? { setValue(.double(Double(float)), encoding: "f") }
    @ObjCMethod("initWithLong:") func initialize(long: Int) -> UnsafeMutableRawPointer? { setValue(.signed(Int64(long))) }
    @ObjCMethod("initWithUnsignedLong:") func initialize(unsignedLong: UInt) -> UnsafeMutableRawPointer? { setValue(.unsigned(UInt64(unsignedLong))) }
    @ObjCMethod("initWithUnsignedLongLong:") func initialize(unsignedLongLong: UInt64) -> UnsafeMutableRawPointer? { setValue(.unsigned(unsignedLongLong)) }
    @ObjCMethod("initWithUnsignedInt:") func initialize(unsignedInt: UInt32) -> UnsafeMutableRawPointer? { setValue(.unsigned(UInt64(unsignedInt)), encoding: "q") }
    @ObjCMethod("initWithShort:") func initialize(short: Int16) -> UnsafeMutableRawPointer? { setValue(.signed(Int64(short)), encoding: "s") }
    @ObjCMethod("initWithUnsignedShort:") func initialize(unsignedShort: UInt16) -> UnsafeMutableRawPointer? { setValue(.unsigned(UInt64(unsignedShort)), encoding: "i") }
    @ObjCMethod("initWithChar:") func initialize(char: Int8) -> UnsafeMutableRawPointer? { setValue(.signed(Int64(char)), encoding: "c") }
    @ObjCMethod("initWithUnsignedChar:") func initialize(unsignedChar: UInt8) -> UnsafeMutableRawPointer? { setValue(.unsigned(UInt64(unsignedChar)), encoding: "s") }

    @ObjCMethod("dealloc")
    override func dealloc() {
        Storage.set(objcObject, nil)
        ObjC.superDealloc(objcObject, from: Numbers.numberClass)
    }

    // MARK: Values

    @ObjCMethod("integerValue") func integerValue() -> Int { Int(truncatingIfNeeded: number.int64) }
    @ObjCMethod("longValue") func longValue() -> Int { Int(truncatingIfNeeded: number.int64) }
    @ObjCMethod("longLongValue") func longLongValue() -> Int64 { number.int64 }
    @ObjCMethod("unsignedIntegerValue") func unsignedIntegerValue() -> UInt { UInt(truncatingIfNeeded: number.uint64) }
    @ObjCMethod("intValue") func intValue() -> Int32 { Int32(truncatingIfNeeded: number.int64) }
    @ObjCMethod("unsignedIntValue") func unsignedIntValue() -> UInt32 { UInt32(truncatingIfNeeded: number.uint64) }
    @ObjCMethod("unsignedLongValue") func unsignedLongValue() -> UInt { UInt(truncatingIfNeeded: number.uint64) }
    @ObjCMethod("unsignedLongLongValue") func unsignedLongLongValue() -> UInt64 { number.uint64 }
    @ObjCMethod("shortValue") func shortValue() -> Int16 { Int16(truncatingIfNeeded: number.int64) }
    @ObjCMethod("unsignedShortValue") func unsignedShortValue() -> UInt16 { UInt16(truncatingIfNeeded: number.uint64) }
    @ObjCMethod("charValue") func charValue() -> Int8 { Int8(truncatingIfNeeded: number.int64) }
    @ObjCMethod("unsignedCharValue") func unsignedCharValue() -> UInt8 { UInt8(truncatingIfNeeded: number.uint64) }
    @ObjCMethod("boolValue") func boolValue() -> Bool { number.int64 != 0 || number.double != 0 }

    /// Copies the number using its Objective-C type encoding.
    @ObjCMethod("getValue:")
    override func getValue(_ buffer: UnsafeMutableRawPointer?) {
        guard let buffer, let value = number.numeric.boxed else { return }
        value.bytes.withUnsafeBytes { bytes in
            if let address = bytes.baseAddress { buffer.copyMemory(from: address, byteCount: bytes.count) }
        }
    }

    @ObjCMethod("getValue:size:")
    override func getValue(_ buffer: UnsafeMutableRawPointer?, size: UInt) {
        guard let value = number.numeric.boxed else { return }
        guard size == UInt(value.bytes.count) else {
            foundationFatal("-[NSNumber getValue:size:]: size \(size) does not match the value's \(value.bytes.count)")
        }
        getValue(buffer)
    }

    @ObjCMethod("objCType")
    override func objCType() -> UnsafePointer<CChar>? {
        NumberTypes.encodings[number.numeric.encoding]
    }
    @ObjCMethod("doubleValue") func doubleValue() -> Double { number.double }
    @ObjCMethod("floatValue") func floatValue() -> Float { Float(number.double) }
    @ObjCMethod("stringValue") func stringValue() -> String { number.description }
    @ObjCMethod("description") override func description() -> String { number.description }

    /// The number as an NSDecimal: an integer exactly, a double as Darwin
    /// converts it (NSDecimalNumber.swift's NSDecimal and DecimalNumbers).
    @ObjCMethod("decimalValue") func decimalValue() -> NSDecimal { NSDecimal(DecimalNumbers.decimal(of: objcObject)) }

    /// With a locale, the digits as its decimal numbers have them: grouped,
    /// with its decimal separator; with nil, or anything not a locale, the
    /// description. Booleans are 0 and 1 either way.
    @ObjCMethod("descriptionWithLocale:")
    func description(withLocale locale: ObjCObject?) -> String {
        guard let locale, let chosen = Storage.get(locale.id, as: LocaleStorage.self)?.locale else { return number.description }
        switch number.value {
        case .bool: return number.description
        case .signed(let value): return IntegerFormatStyle<Int64>(locale: chosen).format(value)
        case .unsigned(let value): return IntegerFormatStyle<UInt64>(locale: chosen).format(value)
        case .double(let value):
            let text = number.description
            let decimal = chosen.decimalSeparator ?? "."
            // Not finite, or in exponent form: only the separator changes.
            guard value.isFinite, !text.contains("e"), let whole = Int64(text.split(separator: ".")[0].drop { $0 == "-" }) else {
                return text.replacing(".", with: decimal)
            }
            let parts = text.split(separator: ".", maxSplits: 1)
            let grouped = IntegerFormatStyle<Int64>(locale: chosen).format(whole)
            return (text.hasPrefix("-") ? "-" : "") + grouped + (parts.count > 1 ? decimal + parts[1] : "")
        }
    }

    // MARK: Comparing

    @ObjCMethod("compare:")
    func compare(_ other: NSNumber) -> Int { number.compare(Numbers.storage(other.id)) }

    @ObjCMethod("isEqualToNumber:")
    func isEqual(toNumber other: NSNumber?) -> Bool { other.map { compare($0) == 0 } ?? false }

    @ObjCMethod("isEqual:")
    override func isEqual(_ other: ObjCObject?) -> Bool {
        guard let other, other.is(NSNumber.self) else { return false }
        return compare(other.unsafeCast(to: NSNumber.self)) == 0
    }

    /// Equal numbers hash equally whatever their type.
    @ObjCMethod("hash")
    override func hash() -> UInt {
        UInt(truncatingIfNeeded: number.numeric.hashValue)
    }

    @ObjCMethod("copyWithZone:")
    override func copy(zone: UnsafeMutableRawPointer?) -> NSNumber { self }
}

/// @42: { isa, const char *encoding, int64 value }.
@ObjCClass("NSConstantIntegerNumber")
final class NSConstantIntegerNumber: NSNumber {
    /// Set-up after the class is defined.
    override class func didDefineObjCClass(_ cls: ObjCClass) {
        NSObject.registerObjCCategoryImmortal(cls)
        Numbers.constantIntegerClass = cls.markingStatic().storage
    }
}

/// @2.5: { isa, double value }.
@ObjCClass("NSConstantDoubleNumber")
final class NSConstantDoubleNumber: NSNumber {
    /// Set-up after the class is defined.
    override class func didDefineObjCClass(_ cls: ObjCClass) {
        NSObject.registerObjCCategoryImmortal(cls)
        Numbers.constantDoubleClass = cls.markingStatic().storage
    }
}

/// @2.5f: { isa, float value }.
@ObjCClass("NSConstantFloatNumber")
final class NSConstantFloatNumber: NSNumber {
    /// Set-up after the class is defined.
    override class func didDefineObjCClass(_ cls: ObjCClass) {
        NSObject.registerObjCCategoryImmortal(cls)
        Numbers.constantFloatClass = cls.markingStatic().storage
    }
}

/// The small numbers kept for good (Numbers.kept): numbers like any other,
/// but never retained, released or freed, as Darwin's tagged pointer
/// numbers are not.
@ObjCClass("__NSCFNumber")
final class NSKeptNumber: NSNumber {
    /// Set-up after the class is defined.
    override class func didDefineObjCClass(_ cls: ObjCClass) {
        NSObject.registerObjCCategoryStorageAllocated(cls)
        NSObject.registerObjCCategoryImmortal(cls)
        Numbers.keptClass = cls.storage
    }
}

/// kCFBooleanTrue and kCFBooleanFalse: { isa, uint64 value }, the value at
/// 4 on 32-bit and 8 on 64-bit.
@ObjCClass("__NSCFBoolean")
final class NSCFBoolean: NSNumber {
    /// Set-up after the class is defined.
    override class func didDefineObjCClass(_ cls: ObjCClass) {
        NSObject.registerObjCCategoryImmortal(cls)
        Numbers.booleanClass = cls.markingStatic().storage
    }
}
