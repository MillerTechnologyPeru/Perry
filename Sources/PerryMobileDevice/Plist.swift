// A property list as the mobilebackup2 service speaks it: binary ("bplist00")
// both ways. It is a small model of its own so the service's messages can be
// built and read without libplist's node calls.

indirect enum Plist: Equatable {
    case null
    case bool(Bool)
    case int(Int64)
    case real(Double)
    case string(String)
    case data([UInt8])
    /// Seconds since 2001-01-01.
    case date(Double)
    case array([Plist])
    case dictionary([(String, Plist)])

    static func == (a: Plist, b: Plist) -> Bool { a.description == b.description }

    var string: String? { if case .string(let value) = self { return value } else { return nil } }
    var int: Int64? {
        switch self {
        case .int(let value): return value
        case .real(let value): return Int64(value)
        case .bool(let value): return value ? 1 : 0
        default: return nil
        }
    }
    var double: Double? {
        switch self {
        case .real(let value): return value
        case .int(let value): return Double(value)
        default: return nil
        }
    }
    var array: [Plist]? { if case .array(let value) = self { return value } else { return nil } }
    var dictionary: [(String, Plist)]? { if case .dictionary(let value) = self { return value } else { return nil } }

    subscript(key: String) -> Plist? { dictionary?.first { $0.0 == key }?.1 }

    var description: String {
        switch self {
        case .null: return "null"
        case .bool(let value): return value ? "true" : "false"
        case .int(let value): return "\(value)"
        case .real(let value): return "\(value)"
        case .string(let value): return "\"\(value)\""
        case .data(let value): return "<\(value.count) bytes>"
        case .date(let value): return "date(\(value))"
        case .array(let items): return "[" + items.map(\.description).joined(separator: ", ") + "]"
        case .dictionary(let pairs): return "{" + pairs.map { "\($0.0): \($0.1.description)" }.joined(separator: ", ") + "}"
        }
    }

    // MARK: Writing

    func binary() -> [UInt8] {
        var objects: [Plist] = []
        var children: [[Int]] = []
        func add(_ value: Plist) -> Int {
            let index = objects.count
            objects.append(value)
            children.append([])
            switch value {
            case .array(let items):
                children[index] = items.map(add)
            case .dictionary(let pairs):
                let keys = pairs.map { add(.string($0.0)) }
                let values = pairs.map { add($0.1) }
                children[index] = keys + values
            default: break
            }
            return index
        }
        _ = add(self)
        let refSize = objects.count > 0xFFFF ? 4 : objects.count > 0xFF ? 2 : 1
        var out: [UInt8] = Array("bplist00".utf8)
        var offsets: [Int] = []

        func integer(_ value: UInt64, marker: UInt8) {
            let bytes = value > 0xFFFF_FFFF ? 8 : value > 0xFFFF ? 4 : value > 0xFF ? 2 : 1
            let power: UInt8 = bytes == 8 ? 3 : bytes == 4 ? 2 : bytes == 2 ? 1 : 0
            out.append(marker | power)
            for shift in stride(from: (bytes - 1) * 8, through: 0, by: -8) { out.append(UInt8((value >> UInt64(shift)) & 0xFF)) }
        }
        func lengthMarker(_ marker: UInt8, _ count: Int) {
            if count < 15 { out.append(marker | UInt8(count)) } else {
                out.append(marker | 0x0F)
                integer(UInt64(count), marker: 0x10)
            }
        }
        func reference(_ index: Int) {
            for shift in stride(from: (refSize - 1) * 8, through: 0, by: -8) { out.append(UInt8((index >> shift) & 0xFF)) }
        }
        for (index, object) in objects.enumerated() {
            offsets.append(out.count)
            switch object {
            case .null: out.append(0x00)
            case .bool(let value): out.append(value ? 0x09 : 0x08)
            case .int(let value):
                if value >= 0 { integer(UInt64(value), marker: 0x10) } else {
                    out.append(0x13)
                    for shift in stride(from: 56, through: 0, by: -8) { out.append(UInt8((UInt64(bitPattern: value) >> UInt64(shift)) & 0xFF)) }
                }
            case .real(let value):
                out.append(0x23)
                for shift in stride(from: 56, through: 0, by: -8) { out.append(UInt8((value.bitPattern >> UInt64(shift)) & 0xFF)) }
            case .date(let value):
                out.append(0x33)
                for shift in stride(from: 56, through: 0, by: -8) { out.append(UInt8((value.bitPattern >> UInt64(shift)) & 0xFF)) }
            case .data(let bytes):
                lengthMarker(0x40, bytes.count)
                out += bytes
            case .string(let text):
                if text.utf8.allSatisfy({ $0 < 0x80 }) {
                    lengthMarker(0x50, text.utf8.count)
                    out += Array(text.utf8)
                } else {
                    let units = Array(text.utf16)
                    lengthMarker(0x60, units.count)
                    for unit in units { out.append(UInt8(unit >> 8)); out.append(UInt8(unit & 0xFF)) }
                }
            case .array(let items):
                lengthMarker(0xA0, items.count)
                children[index].forEach(reference)
            case .dictionary(let pairs):
                lengthMarker(0xD0, pairs.count)
                children[index].forEach(reference)
            }
        }
        let tableOffset = out.count
        for offset in offsets {
            for shift in stride(from: 24, through: 0, by: -8) { out.append(UInt8((offset >> shift) & 0xFF)) }
        }
        out += [0, 0, 0, 0, 0, 0, 4, UInt8(refSize)]
        for shift in stride(from: 56, through: 0, by: -8) { out.append(UInt8((UInt64(objects.count) >> UInt64(shift)) & 0xFF)) }
        for _ in 0..<8 { out.append(0) }   // the top object is the first
        for shift in stride(from: 56, through: 0, by: -8) { out.append(UInt8((UInt64(tableOffset) >> UInt64(shift)) & 0xFF)) }
        return out
    }

    // MARK: Reading

    init?(binary bytes: [UInt8]) {
        guard bytes.count > 40, Array(bytes[0..<8]) == Array("bplist00".utf8) else { return nil }
        let trailer = bytes.count - 32
        let offsetSize = Int(bytes[trailer + 6]), refSize = Int(bytes[trailer + 7])
        func number(_ at: Int, _ count: Int) -> Int {
            var value = 0
            for index in 0..<count { value = (value << 8) | Int(bytes[at + index]) }
            return value
        }
        let count = number(trailer + 8, 8), top = number(trailer + 16, 8), table = number(trailer + 24, 8)
        guard offsetSize > 0, refSize > 0, table + count * offsetSize <= trailer else { return nil }
        var depth = 0
        func object(_ index: Int) -> Plist? {
            guard index < count, depth < 64 else { return nil }
            depth += 1
            defer { depth -= 1 }
            var at = number(table + index * offsetSize, offsetSize)
            guard at < trailer else { return nil }
            let marker = bytes[at]
            at += 1
            var length = Int(marker & 0x0F)
            func readLength() -> Bool {
                guard length == 0x0F else { return true }
                guard at < trailer, bytes[at] & 0xF0 == 0x10 else { return false }
                let size = 1 << Int(bytes[at] & 0x0F)
                guard at + 1 + size <= trailer else { return false }
                length = number(at + 1, size)
                at += 1 + size
                return true
            }
            switch marker & 0xF0 {
            case 0x00:
                switch marker {
                case 0x00: return .null
                case 0x08: return .bool(false)
                case 0x09: return .bool(true)
                default: return nil
                }
            case 0x10:
                let size = 1 << Int(marker & 0x0F)
                guard size <= 8, at + size <= trailer else { return nil }
                var value: UInt64 = 0
                for index in 0..<size { value = (value << 8) | UInt64(bytes[at + index]) }
                return .int(size == 8 ? Int64(bitPattern: value) : Int64(value))
            case 0x20, 0x30:
                let size = 1 << Int(marker & 0x0F)
                guard size == 8 || size == 4, at + size <= trailer else { return nil }
                var value: UInt64 = 0
                for index in 0..<size { value = (value << 8) | UInt64(bytes[at + index]) }
                let real = size == 8 ? Double(bitPattern: value) : Double(Float(bitPattern: UInt32(value)))
                return marker & 0xF0 == 0x30 ? .date(real) : .real(real)
            case 0x40:
                guard readLength(), at + length <= trailer else { return nil }
                return .data(Array(bytes[at..<(at + length)]))
            case 0x50:
                guard readLength(), at + length <= trailer else { return nil }
                return .string(String(decoding: bytes[at..<(at + length)], as: UTF8.self))
            case 0x60:
                guard readLength(), at + 2 * length <= trailer else { return nil }
                var units: [UInt16] = []
                for index in 0..<length { units.append(UInt16(bytes[at + 2 * index]) << 8 | UInt16(bytes[at + 2 * index + 1])) }
                return .string(String(decoding: units, as: UTF16.self))
            case 0xA0:
                guard readLength(), at + length * refSize <= trailer else { return nil }
                var items: [Plist] = []
                for index in 0..<length {
                    guard let item = object(number(at + index * refSize, refSize)) else { return nil }
                    items.append(item)
                }
                return .array(items)
            case 0xD0:
                guard readLength(), at + 2 * length * refSize <= trailer else { return nil }
                var pairs: [(String, Plist)] = []
                for index in 0..<length {
                    guard let key = object(number(at + index * refSize, refSize))?.string,
                          let value = object(number(at + (length + index) * refSize, refSize)) else { return nil }
                    pairs.append((key, value))
                }
                return .dictionary(pairs)
            default: return nil
            }
        }
        guard let root = object(top) else { return nil }
        self = root
    }
}
