import CPerryGeometry
import CPerryFoundation
import FoundationEssentials
import Glibc
import PerryObjCInterop

// NSValue: a copy of a C value, with its Objective-C type encoding.

/// An NSValue's bytes and type.
final class ValueStorage {
    let bytes: [UInt8]
    let type: String
    /// objCType: valid as long as the value.
    let cType: UnsafeMutablePointer<CChar>

    init(bytes: [UInt8], type: String) {
        self.bytes = bytes
        self.type = type
        cType = strdup(type)
    }

    deinit {
        free(cType)
    }
}

enum Values {
    nonisolated(unsafe) static var valueClass: Class!

    static func storage(_ object: id?) -> ValueStorage? {
        Storage.get(object, as: ValueStorage.self)
    }

    /// A value's bytes as `T`, or `fallback` when it holds fewer.
    static func load<T>(_ object: id?, _ fallback: T) -> T {
        guard let storage = storage(object), storage.bytes.count >= MemoryLayout<T>.size else { return fallback }
        return storage.bytes.withUnsafeBytes { $0.loadUnaligned(as: T.self) }
    }

    /// A new value of `cls` copying `size` bytes, +1.
    static func make(_ cls: UnsafeMutableRawPointer, bytes: UnsafeRawPointer?, type: String) -> id? {
        guard let size = TypeEncoding.size(of: type) else {
            foundationFatal("+[NSValue valueWithBytes:objCType:] cannot handle type encoding '\(type)'")
        }
        let copied = bytes.map { Array(UnsafeRawBufferPointer(start: $0, count: size)) } ?? Array(repeating: 0, count: size)
        guard let object = Storage.allocate(cls) else { return nil }
        Storage.set(object, ValueStorage(bytes: copied, type: type))
        return object
    }
}

/// Sizes of Objective-C type encodings, laid out as C lays out the types on
/// arm64 (pointers are a word in a 32-bit program): "i" is 4 bytes, "{_NSRange=QQ}" 16, "[4c]" 4.
enum TypeEncoding {
    static func size(of encoding: String) -> Int? {
        var parser = Parser(bytes: Array(encoding.utf8))
        guard let (size, _) = parser.type(), parser.index == parser.bytes.count else { return nil }
        return size
    }

    struct Parser {
        let bytes: [UInt8]
        var index = 0

        /// What an object, a class, a selector or a pointer takes.
        static let word = MemoryLayout<UnsafeRawPointer>.size

        private var current: Character? { index < bytes.count ? Character(UnicodeScalar(bytes[index])) : nil }

        private mutating func number() -> Int {
            var value = 0
            while let c = current, let digit = c.wholeNumberValue {
                value = value * 10 + digit
                index += 1
            }
            return value
        }

        private static func align(_ value: Int, _ alignment: Int) -> Int {
            (value + alignment - 1) / alignment * alignment
        }

        /// One type: its size and alignment.
        mutating func type() -> (Int, Int)? {
            // Qualifiers: const, in, inout, out, bycopy, byref, oneway, atomic.
            while let c = current, "rnNoORVAj".contains(c) { index += 1 }
            guard let c = current else { return nil }
            index += 1
            switch c {
            case "c", "C", "B": return (1, 1)
            case "s", "S": return (2, 2)
            case "i", "I", "l", "L", "f": return (4, 4)
            case "q", "Q", "d", "D": return (8, 8)
            case "*", "#", ":": return (Self.word, Self.word)
            case "v": return (0, 1)
            case "@":
                if current == "?" {
                    index += 1                          // a block
                    if current == "<" {
                        index += 1
                        while current != ">" {
                            guard type() != nil else { return nil }
                        }
                        index += 1
                    }
                } else if current == "\"" {
                    index += 1                          // @"ClassName"
                    while let c = current, c != "\"" { index += 1 }
                    index += 1
                }
                return (Self.word, Self.word)
            case "^":
                // A pointer to any type; only the pointee needs skipping.
                guard type() != nil || current == "?" else { return nil }
                if current == "?" { index += 1 }
                return (Self.word, Self.word)
            case "?":
                return (0, 1)
            case "[":
                let count = number()
                guard let (size, alignment) = type(), current == "]" else { return nil }
                index += 1
                return (count * size, alignment)
            case "{", "(":
                let close: Character = c == "{" ? "}" : ")"
                // The tag name, then "=" and the members, which may be absent.
                while let c = current, c != "=", c != close { index += 1 }
                var size = 0, alignment = 1
                if current == "=" {
                    index += 1
                    // A struct lays its members out in order; a union overlaps them.
                    while current != close, current != nil {
                        guard let (memberSize, memberAlignment) = type() else { return nil }
                        alignment = max(alignment, memberAlignment)
                        size = close == ")" ? max(size, memberSize) : Self.align(size, memberAlignment) + memberSize
                    }
                }
                guard current == close else { return nil }
                index += 1
                return (Self.align(size, alignment), alignment)
            case "b":
                // A bit-field: counted as whole bytes.
                let bits = number()
                return ((bits + 7) / 8, 1)
            default:
                return nil
            }
        }
    }
}

/// NSValue.
@ObjCClass("NSValue")
public class NSValue: NSObject {
    /// What the Swift runtime asks to tell Foundation's classes apart.
    @ObjCMethod("isNSValue__") func isNSValue__() -> Bool { true }

    /// Set-up after the class is defined.
    override public class func didDefineObjCClass(_ cls: ObjCClass) {
        NSObject.registerObjCCategoryStorageAllocated(cls)
        Values.valueClass = cls.storage
        addGeometryMethods(cls)
    }

    /// Rectangles, points and sizes in values (AppKit's NSValue additions),
    /// as C functions, since this library's methods don't take them.
    private static func addGeometryMethods(_ cls: ObjCClass) {
        let word = MemoryLayout<UnsafeRawPointer>.size
        let rect: @convention(c) (id?, SEL, CGRect) -> id? = { cls, _, value in
            withUnsafeBytes(of: value) { ObjC.autorelease(Values.make(cls!, bytes: $0.baseAddress, type: NSValue.rectType)) }
        }
        let point: @convention(c) (id?, SEL, CGPoint) -> id? = { cls, _, value in
            withUnsafeBytes(of: value) { ObjC.autorelease(Values.make(cls!, bytes: $0.baseAddress, type: NSValue.pointType)) }
        }
        let size: @convention(c) (id?, SEL, CGSize) -> id? = { cls, _, value in
            withUnsafeBytes(of: value) { ObjC.autorelease(Values.make(cls!, bytes: $0.baseAddress, type: NSValue.sizeType)) }
        }
        let rectValue: @convention(c) (id?, SEL) -> CGRect = { value, _ in Values.load(value, CGRect(origin: CGPoint(x: 0, y: 0), size: CGSize(width: 0, height: 0))) }
        let pointValue: @convention(c) (id?, SEL) -> CGPoint = { value, _ in Values.load(value, CGPoint(x: 0, y: 0)) }
        let sizeValue: @convention(c) (id?, SEL) -> CGSize = { value, _ in Values.load(value, CGSize(width: 0, height: 0)) }
        func add(_ name: String, _ types: String, _ implementation: UnsafeRawPointer, _ isClassMethod: Bool) {
            cls.addMethod(name, types: types, implementation: implementation, isClassMethod: isClassMethod)
        }
        add("valueWithRect:", "@\(word * 2 + MemoryLayout<CGRect>.size)@0:\(word)\(rectType)\(word * 2)", unsafeBitCast(rect, to: UnsafeRawPointer.self), true)
        add("valueWithPoint:", "@\(word * 2 + MemoryLayout<CGPoint>.size)@0:\(word)\(pointType)\(word * 2)", unsafeBitCast(point, to: UnsafeRawPointer.self), true)
        add("valueWithSize:", "@\(word * 2 + MemoryLayout<CGSize>.size)@0:\(word)\(sizeType)\(word * 2)", unsafeBitCast(size, to: UnsafeRawPointer.self), true)
        add("rectValue", "\(rectType)\(word * 2)@0:\(word)", unsafeBitCast(rectValue, to: UnsafeRawPointer.self), false)
        add("pointValue", "\(pointType)\(word * 2)@0:\(word)", unsafeBitCast(pointValue, to: UnsafeRawPointer.self), false)
        add("sizeValue", "\(sizeType)\(word * 2)@0:\(word)", unsafeBitCast(sizeValue, to: UnsafeRawPointer.self), false)
    }

    private var storage: ValueStorage? { Values.storage(objcObject) }

    @ObjCClassMethod("valueWithBytes:objCType:")
    static func value(_ cls: ObjCClass, bytes: UnsafeRawPointer?, objCType type: UnsafePointer<CChar>?) -> NSValue? {
        Values.make(cls.pointer, bytes: bytes, type: type.map { String(cString: $0) } ?? "").map(NSValue.init(objCOwned:))
    }

    @ObjCClassMethod("value:withObjCType:")
    static func value(_ cls: ObjCClass, _ bytes: UnsafeRawPointer?, withObjCType type: UnsafePointer<CChar>?) -> NSValue? {
        value(cls, bytes: bytes, objCType: type)
    }

    @ObjCMethod("initWithBytes:objCType:")
    func initialize(bytes: UnsafeRawPointer?, objCType type: UnsafePointer<CChar>?) -> Self {
        let type = type.map { String(cString: $0) } ?? ""
        guard let size = TypeEncoding.size(of: type) else {
            foundationFatal("-[NSValue initWithBytes:objCType:] cannot handle type encoding '\(type)'")
        }
        let copied = bytes.map { Array(UnsafeRawBufferPointer(start: $0, count: size)) } ?? Array(repeating: 0, count: size)
        Storage.set(objcObject, ValueStorage(bytes: copied, type: type))
        return self
    }

    @ObjCClassMethod("valueWithPointer:")
    static func value(_ cls: ObjCClass, pointer: UnsafeRawPointer?) -> NSValue? {
        var pointer = pointer
        return value(cls, bytes: &pointer, objCType: "^v")
    }

    @ObjCClassMethod("valueWithNonretainedObject:")
    static func value(_ cls: ObjCClass, nonretainedObject object: UnsafeMutableRawPointer?) -> NSValue? {
        var object = object
        return value(cls, bytes: &object, objCType: "@")
    }

    @ObjCClassMethod("valueWithRange:")
    static func value(_ cls: ObjCClass, range: NSRange) -> NSValue? {
        var range = range
        return value(cls, bytes: &range, objCType: NSRange.objCTypeEncoding)
    }

    // MARK: Keyed archives

    @ObjCClassMethod("supportsSecureCoding") static func supportsSecureCoding() -> Bool { true }

    /// A keyed archive's value, as Foundation archives the geometry: a point
    /// (NS.special 1), size (2) or rectangle (3) as its string form under
    /// NS.pointval, NS.sizeval or NS.rectval, or a range (4) as
    /// NS.rangeval.location and .length. A value of another kind archives
    /// nothing a keyed archive can read back, and is empty.
    @ObjCMethod("initWithCoder:")
    func initialize(coder: ObjCObject) -> Self {
        typealias DecodeInteger = @convention(c) (id, SEL, id?) -> Int
        let integer = { (key: String) in
            unsafeBitCast(ObjC.msgSend, to: DecodeInteger.self)(coder.id, ObjC.selector("decodeIntegerForKey:"), Strings.autoreleased(key))
        }
        /// The numbers in a value's string form, in order: "{{x, y}, {w, h}}".
        func numbers(_ key: String, _ count: Int) -> [Double] {
            let text = ObjC.send(coder.id, ObjC.selector("decodeObjectForKey:"), Strings.autoreleased(key)).flatMap { Strings.value(of: $0) } ?? ""
            var values: [Double] = [], current = ""
            for character in text + "," {
                if character.isNumber || "+-.eE".contains(character) {
                    current.append(character)
                } else if !current.isEmpty {
                    values.append(Double(current) ?? 0)
                    current = ""
                }
            }
            return values + Array(repeating: 0, count: max(count - values.count, 0))
        }
        func store<T>(_ value: T, _ type: String) {
            var value = value
            withUnsafeBytes(of: &value) { Storage.set(objcObject, ValueStorage(bytes: Array($0), type: type)) }
        }
        switch integer("NS.special") {
        case 1:
            let p = numbers("NS.pointval", 2)
            store(CGPoint(x: .init(p[0]), y: .init(p[1])), Self.pointType)
        case 2:
            let s = numbers("NS.sizeval", 2)
            store(CGSize(width: .init(s[0]), height: .init(s[1])), Self.sizeType)
        case 3:
            let r = numbers("NS.rectval", 4)
            store(CGRect(origin: CGPoint(x: .init(r[0]), y: .init(r[1])), size: CGSize(width: .init(r[2]), height: .init(r[3]))), Self.rectType)
        case 4:
            store(NSRange(location: UInt(max(integer("NS.rangeval.location"), 0)), length: UInt(max(integer("NS.rangeval.length"), 0))), NSRange.objCTypeEncoding)
        default:
            Storage.set(objcObject, ValueStorage(bytes: [], type: ""))
        }
        return self
    }

    @ObjCMethod("encodeWithCoder:")
    func encode(coder: ObjCObject) {
        guard let storage else { return }
        typealias EncodeInteger = @convention(c) (id, SEL, Int, id?) -> Void
        typealias EncodeObject = @convention(c) (id, SEL, id?, id?) -> Void
        let encodeInteger = { (value: Int, key: String) in
            unsafeBitCast(ObjC.msgSend, to: EncodeInteger.self)(coder.id, ObjC.selector("encodeInteger:forKey:"), value, Strings.autoreleased(key))
        }
        let encodeString = { (value: String, key: String) in
            unsafeBitCast(ObjC.msgSend, to: EncodeObject.self)(coder.id, ObjC.selector("encodeObject:forKey:"), Strings.autoreleased(value),
                                                              Strings.autoreleased(key))
        }
        func text(_ value: Double) -> String {
            let number = value
            return number == number.rounded() && abs(number) < 1e15 ? String(Int64(number)) : String(number)
        }
        switch storage.type {
        case Self.pointType:
            let p = Values.load(objcObject, CGPoint(x: 0, y: 0))
            encodeInteger(1, "NS.special")
            encodeString("{\(text(Double(p.x))), \(text(Double(p.y)))}", "NS.pointval")
        case Self.sizeType:
            let s = Values.load(objcObject, CGSize(width: 0, height: 0))
            encodeInteger(2, "NS.special")
            encodeString("{\(text(Double(s.width))), \(text(Double(s.height)))}", "NS.sizeval")
        case Self.rectType:
            let r = Values.load(objcObject, CGRect(origin: CGPoint(x: 0, y: 0), size: CGSize(width: 0, height: 0)))
            encodeInteger(3, "NS.special")
            encodeString("{{\(text(Double(r.origin.x))), \(text(Double(r.origin.y)))}, {\(text(Double(r.size.width))), \(text(Double(r.size.height)))}}", "NS.rectval")
        case NSRange.objCTypeEncoding:
            let range = Values.load(objcObject, NSRange(location: 0, length: 0))
            encodeInteger(4, "NS.special")
            encodeInteger(Int(range.location), "NS.rangeval.location")
            encodeInteger(Int(range.length), "NS.rangeval.length")
        default:
            break
        }
    }

    /// The geometry's type encodings, as the values' methods make them.
    private static let pointType = MemoryLayout<CGPoint>.size == 8 ? "{_NSPoint=ff}" : "{CGPoint=dd}"
    private static let sizeType = MemoryLayout<CGPoint>.size == 8 ? "{_NSSize=ff}" : "{CGSize=dd}"
    private static let rectType = MemoryLayout<CGPoint>.size == 8
        ? "{_NSRect={_NSPoint=ff}{_NSSize=ff}}" : "{CGRect={CGPoint=dd}{CGSize=dd}}"

    @ObjCMethod("dealloc")
    func dealloc() {
        Storage.set(objcObject, nil)
        ObjC.superDealloc(objcObject, from: Values.valueClass)
    }

    @ObjCMethod("objCType") func objCType() -> UnsafePointer<CChar>? { storage.map { UnsafePointer($0.cType) } }

    @ObjCMethod("getValue:")
    func getValue(_ buffer: UnsafeMutableRawPointer?) {
        guard let storage, let buffer else { return }
        storage.bytes.withUnsafeBytes { buffer.copyMemory(from: $0.baseAddress!, byteCount: $0.count) }
    }

    /// Copies the value if `size` is its size, as Foundation requires.
    @ObjCMethod("getValue:size:")
    func getValue(_ buffer: UnsafeMutableRawPointer?, size: UInt) {
        guard let storage else { return }
        guard Int(size) == storage.bytes.count else {
            foundationFatal("-[NSValue getValue:size:]: size \(size) does not match the value's \(storage.bytes.count)")
        }
        getValue(buffer)
    }

    private func load<Value>(_ type: Value.Type) -> Value? {
        guard let storage, storage.bytes.count >= MemoryLayout<Value>.size else { return nil }
        return storage.bytes.withUnsafeBytes { $0.loadUnaligned(as: Value.self) }
    }

    @ObjCMethod("pointerValue") func pointerValue() -> UnsafeMutableRawPointer? { load(UnsafeMutableRawPointer?.self) ?? nil }

    @ObjCMethod("nonretainedObjectValue")
    func nonretainedObjectValue() -> UnsafeMutableRawPointer? { load(UnsafeMutableRawPointer?.self) ?? nil }

    @ObjCMethod("rangeValue") func rangeValue() -> NSRange { load(NSRange.self) ?? NSRange(location: 0, length: 0) }

    @ObjCMethod("isEqualToValue:")
    func isEqual(toValue other: NSValue?) -> Bool {
        guard let other else { return false }
        guard let a = storage, let b = Values.storage(other.objcObject) else { return other.objcObject == objcObject }
        return a.type == b.type && a.bytes == b.bytes
    }

    @ObjCMethod("isEqual:")
    func isEqual(_ other: NSObject?) -> Bool {
        guard let other, other.is(NSValue.self) else { return false }
        return isEqual(toValue: other.unsafeCast(to: NSValue.self))
    }

    @ObjCMethod("hash")
    func hash() -> UInt {
        storage?.bytes.reduce(UInt(5381)) { ($0 &* 33) &+ UInt($1) } ?? 0
    }

    @ObjCMethod("copyWithZone:") func copy(zone: UnsafeMutableRawPointer?) -> NSValue { self }

    /// "NSRange: {1, 2}" for ranges; otherwise the bytes as NSData
    /// describes them.
    @ObjCMethod("description")
    func description() -> String {
        guard let storage else { return "" }
        if storage.type == NSRange.objCTypeEncoding, let range = load(NSRange.self) {
            return "NSRange: {\(range.location), \(range.length)}"
        }
        return DataObjects.description(Data(storage.bytes))
    }
}
