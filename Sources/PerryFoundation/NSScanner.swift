import CPerryFoundation
import FoundationEssentials
import Glibc
import PerryObjCInterop

/// A scanner's string, as UTF-16, and where it is.
final class ScannerStorage {
    let units: [UInt16]
    let string: id
    /// A subclass's scanner, whose primitives these were read from: a
    /// location set is set on it.
    private var owner: id?
    var location = 0 {
        didSet {
            guard let owner, location != oldValue else { return }
            typealias F = @convention(c) (id?, SEL, UInt) -> Void
            unsafeBitCast(ObjC.msgSend, to: F.self)(owner, ObjC.selector("setScanLocation:"), UInt(location))
        }
    }
    var skipped: id?
    var caseSensitive = false
    var locale: id?

    init(_ string: id) {
        self.string = ObjC.retain(string)!
        units = Array((Strings.value(of: string) ?? "").utf16)
        skipped = ObjC.retain(CharacterSets.whitespaceAndNewline)
    }

    /// A subclass's scanner as its primitives give it now: -string,
    /// -scanLocation, -charactersToBeSkipped, -caseSensitive and -locale,
    /// as Darwin's abstract NSScanner scans with them.
    init(primitivesOf scanner: id) {
        let text = ObjC.send(scanner, ObjC.selector("string"))
        string = ObjC.retain(text ?? Strings.autoreleased(""))!
        units = Array((text.flatMap { Strings.value(of: $0) } ?? "").utf16)
        location = Int(ObjC.sendUInt(scanner, ObjC.selector("scanLocation")))
        skipped = ObjC.retain(ObjC.send(scanner, ObjC.selector("charactersToBeSkipped")))
        caseSensitive = ObjC.sendBool(scanner, ObjC.selector("caseSensitive"), nil)
        locale = ObjC.retain(ObjC.send(scanner, ObjC.selector("locale")))
        owner = scanner
    }

    deinit {
        ObjC.release(string)
        ObjC.release(skipped)
        ObjC.release(locale)
    }

    func isSkipped(_ unit: UInt16) -> Bool {
        guard let skipped else { return false }
        return ObjC.sendBool(skipped, ObjC.selector("characterIsMember:"), UnsafeMutableRawPointer(bitPattern: UInt(unit)))
    }

    /// Where scanning starts: past the characters to skip.
    var start: Int {
        var index = location
        while index < units.count, isSkipped(units[index]) { index += 1 }
        return index
    }

    /// Runs a scan from past the skipped characters; it moves the
    /// location only when it succeeds.
    func scan<T>(_ body: (inout Int) -> T?) -> T? {
        var index = start
        guard let value = body(&index) else { return nil }
        location = index
        return value
    }

    func digits(_ index: inout Int, hex: Bool = false) -> String {
        var text = ""
        while index < units.count, let scalar = Unicode.Scalar(units[index]),
              hex ? scalar.properties.isASCIIHexDigit : ("0"..."9").contains(Character(scalar)) {
            text.unicodeScalars.append(scalar)
            index += 1
        }
        return text
    }

    /// An optionally signed run of decimal digits.
    func integerText(_ index: inout Int) -> String? {
        var text = ""
        if index < units.count, units[index] == 0x2D || units[index] == 0x2B {   // - +
            if units[index] == 0x2D { text = "-" }
            index += 1
        }
        let digits = digits(&index)
        return digits.isEmpty ? nil : text + digits
    }

    /// A floating-point number as strtod reads it.
    func doubleValue(_ index: inout Int) -> Double? {
        var text = ""
        var cursor = index
        if cursor < units.count, units[cursor] == 0x2D || units[cursor] == 0x2B {
            text.unicodeScalars.append(Unicode.Scalar(units[cursor])!)
            cursor += 1
        }
        let whole = digits(&cursor)
        var fraction = ""
        if cursor < units.count, units[cursor] == 0x2E {   // .
            var after = cursor + 1
            fraction = digits(&after)
            if !whole.isEmpty || !fraction.isEmpty { cursor = after }
        }
        guard !whole.isEmpty || !fraction.isEmpty else { return nil }
        text += whole + (fraction.isEmpty ? "" : "." + fraction)
        if cursor < units.count, units[cursor] == 0x65 || units[cursor] == 0x45 {   // e E
            var after = cursor + 1
            var exponent = "e"
            if after < units.count, units[after] == 0x2D || units[after] == 0x2B {
                exponent.unicodeScalars.append(Unicode.Scalar(units[after])!)
                after += 1
            }
            let power = digits(&after)
            if !power.isEmpty {
                text += exponent + power
                cursor = after
            }
        }
        index = cursor
        return strtod(text, nil)
    }

    func matches(_ needle: [UInt16], at index: Int) -> Bool {
        guard index + needle.count <= units.count else { return false }
        let slice = Array(units[index..<index + needle.count])
        if caseSensitive { return slice == needle }
        return String(decoding: slice, as: UTF16.self).lowercased() == String(decoding: needle, as: UTF16.self).lowercased()
    }

    func inSet(_ set: id, _ unit: UInt16) -> Bool {
        ObjC.sendBool(set, ObjC.selector("characterIsMember:"), UnsafeMutableRawPointer(bitPattern: UInt(unit)))
    }
}

enum Scanners {
    nonisolated(unsafe) static var scannerClass: Class!

    static func store<T>(_ pointer: UnsafeMutablePointer<T>?, _ value: T?) -> Bool {
        guard let value else { return false }
        pointer?.pointee = value
        return true
    }

    static func text(_ storage: ScannerStorage, _ from: Int, _ to: Int) -> id {
        Strings.autoreleased(String(decoding: storage.units[from..<to], as: UTF16.self))
    }
}

/// NSScanner.
@ObjCClass("NSScanner")
public final class NSScanner: NSObject {
    override public class func didDefineObjCClass(_ cls: ObjCClass) {
        NSObject.registerObjCCategoryStorageAllocated(cls)
        Scanners.scannerClass = cls.storage
    }

    /// The scanner's own state, or for a subclass that keeps its own (as
    /// Darwin's NSScanner is abstract), its primitives' now; a subclass
    /// without -string raises, as Darwin's does.
    var storage: ScannerStorage {
        if let own = Storage.get(objcObject, as: ScannerStorage.self) { return own }
        guard ObjC.overrides(objcObject, ObjC.selector("string"), of: Scanners.scannerClass) else { Coders.abstract(objcObject, "string") }
        return ScannerStorage(primitivesOf: objcObject)
    }

    @ObjCMethod("dealloc")
    func dealloc() {
        Storage.set(objcObject, nil)
        ObjC.superDealloc(objcObject, from: Scanners.scannerClass)
    }

    @ObjCClassMethod("scannerWithString:")
    static func make(_ cls: ObjCClass, string: ObjCObject) -> UnsafeMutableRawPointer? {
        guard let object = Storage.allocate(cls.pointer) else { return nil }
        Storage.set(object, ScannerStorage(string.id))
        return ObjC.autorelease(object)
    }

    @ObjCClassMethod("localizedScannerWithString:")
    static func localized(_ cls: ObjCClass, string: ObjCObject) -> UnsafeMutableRawPointer? { make(cls, string: string) }

    @ObjCMethod("initWithString:")
    func initialize(string: ObjCObject) -> Self {
        Storage.set(objcObject, ScannerStorage(string.id))
        return self
    }

    /// The scanner's own state; a subclass without the primitive raises,
    /// as Darwin's abstract NSScanner does.
    private func own(_ selector: String) -> ScannerStorage {
        guard let own = Storage.get(objcObject, as: ScannerStorage.self) else { Coders.abstract(objcObject, selector) }
        return own
    }
    private var ownIfAny: ScannerStorage? { Storage.get(objcObject, as: ScannerStorage.self) }

    @ObjCMethod("string") func string() -> UnsafeMutableRawPointer { own("string").string }
    @ObjCMethod("scanLocation") func scanLocation() -> UInt { UInt(own("scanLocation").location) }

    @ObjCMethod("setScanLocation:")
    func setScanLocation(_ location: UInt) {
        let own = own("setScanLocation:")
        guard Int(location) <= own.units.count else {
            foundationFatal("-[NSScanner setScanLocation:]: Index \(location) out of bounds; string length \(own.units.count)")
        }
        own.location = Int(location)
    }

    @ObjCMethod("currentIndex") func currentIndex() -> UInt { UInt(storage.location) }
    // A subclass's scanner that doesn't keep these is case insensitive,
    // skips whitespace and newlines and has no locale, as on Darwin.
    @ObjCMethod("caseSensitive") func caseSensitive() -> Bool { ownIfAny?.caseSensitive ?? false }
    @ObjCMethod("setCaseSensitive:") func setCaseSensitive(_ value: Bool) { own("setCaseSensitive:").caseSensitive = value }
    @ObjCMethod("charactersToBeSkipped") func charactersToBeSkipped() -> UnsafeMutableRawPointer? {
        ownIfAny.map { $0.skipped } ?? CharacterSets.whitespaceAndNewline
    }

    @ObjCMethod("setCharactersToBeSkipped:")
    func setCharactersToBeSkipped(_ set: ObjCObject?) {
        let storage = own("setCharactersToBeSkipped:")
        let old = storage.skipped
        storage.skipped = ObjC.retain(set?.id)
        ObjC.release(old)
    }

    @ObjCMethod("locale") func locale() -> UnsafeMutableRawPointer? { ownIfAny?.locale }

    @ObjCMethod("setLocale:")
    func setLocale(_ locale: ObjCObject?) {
        let storage = own("setLocale:")
        let old = storage.locale
        storage.locale = ObjC.retain(locale?.id)
        ObjC.release(old)
    }

    /// At the end once only characters to skip remain.
    @ObjCMethod("isAtEnd") func isAtEnd() -> Bool { storage.start >= storage.units.count }

    @ObjCMethod("copyWithZone:")
    func copy(zone: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
        guard let object = Storage.allocate(UnsafeMutableRawPointer(Scanners.scannerClass)) else { return nil }
        let copy = ScannerStorage(storage.string)
        copy.location = storage.location
        copy.caseSensitive = storage.caseSensitive
        Storage.set(object, copy)
        return object
    }

    // MARK: Numbers

    /// Overflow clamps to the type's limits, as Darwin's does.
    private func integer<T: FixedWidthInteger>(_ type: T.Type) -> T? {
        storage.scan { index in
            guard let text = storage.integerText(&index) else { return nil }
            return T(text) ?? (text.hasPrefix("-") ? T.min : T.max)
        }
    }

    @ObjCMethod("scanInt:")
    func scanInt(_ value: UnsafeMutablePointer<Int32>?) -> Bool { Scanners.store(value, integer(Int32.self)) }

    @ObjCMethod("scanInteger:")
    func scanInteger(_ value: UnsafeMutablePointer<Int>?) -> Bool { Scanners.store(value, integer(Int.self)) }

    @ObjCMethod("scanLongLong:")
    func scanLongLong(_ value: UnsafeMutablePointer<Int64>?) -> Bool { Scanners.store(value, integer(Int64.self)) }

    @ObjCMethod("scanUnsignedLongLong:")
    func scanUnsignedLongLong(_ value: UnsafeMutablePointer<UInt64>?) -> Bool {
        Scanners.store(value, storage.scan { index -> UInt64? in
            guard let text = storage.integerText(&index), !text.hasPrefix("-") else { return nil }
            return UInt64(text) ?? .max
        })
    }

    @ObjCMethod("scanDouble:")
    func scanDouble(_ value: UnsafeMutablePointer<Double>?) -> Bool {
        Scanners.store(value, storage.scan { storage.doubleValue(&$0) })
    }

    /// A decimal number, as NSDecimal keeps it: up to 38 digits of
    /// mantissa (later ones only move the exponent) and an exponent, with
    /// trailing zeros moved into the exponent, as Darwin's are. The decimal
    /// separator is the locale's, "." without one.
    @ObjCMethod("scanDecimal:")
    func scanDecimal(_ decimal: UnsafeMutableRawPointer?) -> Bool {
        let separator = Array((storage.locale.flatMap {
            Strings.value(of: ObjC.send($0, ObjC.selector("objectForKey:"), Strings.autoreleased(LocaleKeys.NSLocaleDecimalSeparator)))
        } ?? ".").utf16)
        guard let scanned = storage.scan({ ScannedDecimal.scan(storage.units, &$0, separator: separator) }) else { return false }
        if let decimal { scanned.store(into: decimal) }
        return true
    }

    @ObjCMethod("scanFloat:")
    func scanFloat(_ value: UnsafeMutablePointer<Float>?) -> Bool {
        Scanners.store(value, storage.scan { storage.doubleValue(&$0).map(Float.init) })
    }

    private func hex() -> UInt64? {
        storage.scan { index in
            let units = storage.units
            if index + 1 < units.count, units[index] == 0x30, units[index + 1] == 0x78 || units[index + 1] == 0x58 {
                var after = index + 2
                let digits = storage.digits(&after, hex: true)
                if !digits.isEmpty {
                    index = after
                    return UInt64(digits, radix: 16) ?? .max
                }
            }
            let digits = storage.digits(&index, hex: true)
            return digits.isEmpty ? nil : UInt64(digits, radix: 16) ?? .max
        }
    }

    @ObjCMethod("scanHexInt:")
    func scanHexInt(_ value: UnsafeMutablePointer<UInt32>?) -> Bool {
        Scanners.store(value, hex().map { UInt32(clamping: $0) })
    }

    @ObjCMethod("scanHexLongLong:")
    func scanHexLongLong(_ value: UnsafeMutablePointer<UInt64>?) -> Bool { Scanners.store(value, hex()) }

    @ObjCMethod("scanHexDouble:")
    func scanHexDouble(_ value: UnsafeMutablePointer<Double>?) -> Bool { Scanners.store(value, hex().map { Double($0) }) }

    @ObjCMethod("scanHexFloat:")
    func scanHexFloat(_ value: UnsafeMutablePointer<Float>?) -> Bool { Scanners.store(value, hex().map { Float($0) }) }

    // MARK: Strings

    @ObjCMethod("scanString:intoString:")
    func scan(_ string: String, into result: UnsafeMutablePointer<id?>?) -> Bool {
        let needle = Array(string.utf16)
        let found: (Int, Int)? = storage.scan { index in
            guard !needle.isEmpty, storage.matches(needle, at: index) else { return nil }
            let start = index
            index += needle.count
            return (start, index)
        }
        guard let found else { return false }
        result?.pointee = Scanners.text(storage, found.0, found.1)
        return true
    }

    @ObjCMethod("scanUpToString:intoString:")
    func scanUp(to string: String, into result: UnsafeMutablePointer<id?>?) -> Bool {
        let needle = Array(string.utf16)
        let found: (Int, Int)? = storage.scan { index in
            let start = index
            while index < storage.units.count, !storage.matches(needle, at: index) { index += 1 }
            return index > start ? (start, index) : nil
        }
        guard let found else { return false }
        result?.pointee = Scanners.text(storage, found.0, found.1)
        return true
    }

    @ObjCMethod("scanCharactersFromSet:intoString:")
    func scanCharacters(from set: ObjCObject, into result: UnsafeMutablePointer<id?>?) -> Bool {
        let found: (Int, Int)? = storage.scan { index in
            let start = index
            while index < storage.units.count, storage.inSet(set.id, storage.units[index]) { index += 1 }
            return index > start ? (start, index) : nil
        }
        guard let found else { return false }
        result?.pointee = Scanners.text(storage, found.0, found.1)
        return true
    }

    @ObjCMethod("scanUpToCharactersFromSet:intoString:")
    func scanUpToCharacters(from set: ObjCObject, into result: UnsafeMutablePointer<id?>?) -> Bool {
        let found: (Int, Int)? = storage.scan { index in
            let start = index
            while index < storage.units.count, !storage.inSet(set.id, storage.units[index]) { index += 1 }
            return index > start ? (start, index) : nil
        }
        guard let found else { return false }
        result?.pointee = Scanners.text(storage, found.0, found.1)
        return true
    }
}

/// A decimal number as -scanDecimal: reads it, and its NSDecimal: a
/// 32-bit word of the exponent (8 bits), the length in 16-bit words of
/// the mantissa (4), the sign (1) and whether it is compact (1), then the
/// mantissa as eight 16-bit words, least significant first.
struct ScannedDecimal {
    var mantissa = [UInt16](repeating: 0, count: 8)
    var exponent = 0
    var negative = false
    var digitCount = 0

    /// Multiplies the mantissa by 10 and adds a digit; false when that
    /// would pass 38 digits or 128 bits.
    private mutating func append(_ digit: UInt32) -> Bool {
        guard digitCount < 38 else { return false }
        var carry = digit
        var result = mantissa
        for index in 0..<8 {
            let value = UInt32(result[index]) * 10 + carry
            result[index] = UInt16(truncatingIfNeeded: value)
            carry = value >> 16
        }
        guard carry == 0 else { return false }
        mantissa = result
        if digitCount > 0 || digit != 0 { digitCount += 1 }
        return true
    }

    /// Divides the mantissa by 10 while it is a multiple of 10.
    private mutating func compact() {
        while mantissa.contains(where: { $0 != 0 }), exponent < 127 {
            var remainder: UInt32 = 0
            var quotient = mantissa
            for index in stride(from: 7, through: 0, by: -1) {
                let value = remainder << 16 | UInt32(mantissa[index])
                quotient[index] = UInt16(value / 10)
                remainder = value % 10
            }
            guard remainder == 0 else { return }
            mantissa = quotient
            exponent += 1
        }
    }

    static func scan(_ units: [UInt16], _ index: inout Int, separator: [UInt16]) -> ScannedDecimal? {
        func digit(_ at: Int) -> UInt32? {
            guard at < units.count, (0x30...0x39).contains(units[at]) else { return nil }
            return UInt32(units[at] - 0x30)
        }
        var decimal = ScannedDecimal()
        var cursor = index
        if cursor < units.count, units[cursor] == 0x2D || units[cursor] == 0x2B {   // - +
            decimal.negative = units[cursor] == 0x2D
            cursor += 1
        }
        var sawDigit = false
        while let value = digit(cursor) {
            if !decimal.append(value) { decimal.exponent += 1 }
            sawDigit = true
            cursor += 1
        }
        if !separator.isEmpty, cursor + separator.count <= units.count, Array(units[cursor..<cursor + separator.count]) == separator {
            var after = cursor + separator.count
            var sawFraction = false
            while let value = digit(after) {
                if decimal.append(value) { decimal.exponent -= 1 }
                sawFraction = true
                after += 1
            }
            if sawDigit || sawFraction { cursor = after }
            sawDigit = sawDigit || sawFraction
        }
        guard sawDigit else { return nil }
        if cursor < units.count, units[cursor] == 0x65 || units[cursor] == 0x45 {   // e E
            var after = cursor + 1
            var negativeExponent = false
            if after < units.count, units[after] == 0x2D || units[after] == 0x2B {
                negativeExponent = units[after] == 0x2D
                after += 1
            }
            var power = 0, sawPower = false
            while let value = digit(after) {
                power = min(power * 10 + Int(value), 1000)
                sawPower = true
                after += 1
            }
            if sawPower {
                decimal.exponent += negativeExponent ? -power : power
                cursor = after
            }
        }
        index = cursor
        decimal.compact()
        if !decimal.mantissa.contains(where: { $0 != 0 }) {
            decimal.exponent = 0
            decimal.negative = false
        }
        decimal.exponent = max(-128, min(127, decimal.exponent))
        return decimal
    }

    /// Writes the NSDecimal.
    func store(into pointer: UnsafeMutableRawPointer) {
        let length = (mantissa.lastIndex(where: { $0 != 0 }) ?? -1) + 1
        var word = UInt32(UInt8(bitPattern: Int8(exponent)))
        word |= UInt32(length) << 8
        word |= (negative ? 1 : 0) << 12
        word |= 1 << 13   // compact
        pointer.storeBytes(of: word, as: UInt32.self)
        for (index, unit) in mantissa.enumerated() {
            pointer.storeBytes(of: unit, toByteOffset: 4 + 2 * index, as: UInt16.self)
        }
    }
}
