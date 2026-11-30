import CPerryGeometry
import Glibc
import PerryObjCInterop

// Binary property lists, as UIKit's nib reader parses them: SceneKit's
// .scn files and compiled scenes are keyed archives.
enum KeyedNib {
    indirect enum Plist {
        case null, bool(Bool), integer(Int64), real(Double), data([UInt8]), string(String), uid(Int)
        case array([Plist]), dictionary([String: Plist])
    }

    /// A binary property list's top object.
    static func parse(_ bytes: [UInt8]) -> Plist? {
        guard bytes.count >= 40 else { return nil }
        func big(_ at: Int, _ size: Int) -> Int? {
            guard at >= 0, size > 0, at + size <= bytes.count else { return nil }
            return bytes[at..<at + size].reduce(0) { $0 << 8 | Int($1) }
        }
        let trailer = bytes.count - 32
        let offsetSize = Int(bytes[trailer + 6]), referenceSize = Int(bytes[trailer + 7])
        guard let count = big(trailer + 8, 8), let top = big(trailer + 16, 8), let table = big(trailer + 24, 8),
              offsetSize > 0, referenceSize > 0 else { return nil }
        var parsed: [Int: Plist] = [:]
        func object(_ index: Int, depth: Int) -> Plist? {
            if let known = parsed[index] { return known }
            guard depth < 64, index < count, let offset = big(table + index * offsetSize, offsetSize), offset < trailer else { return nil }
            let marker = bytes[offset], kind = marker >> 4, low = Int(marker & 0xf)
            var position = offset + 1
            // A length of 15 is followed by the length as an integer.
            func length() -> Int? {
                guard low == 0xf else { return low }
                guard position < trailer else { return nil }
                let size = 1 << Int(bytes[position] & 0xf)
                defer { position += 1 + size }
                return big(position + 1, size)
            }
            func references(_ number: Int) -> [Plist]? {
                var items: [Plist] = []
                for _ in 0..<number {
                    guard let reference = big(position, referenceSize), let item = object(reference, depth: depth + 1) else { return nil }
                    items.append(item)
                    position += referenceSize
                }
                return items
            }
            let value: Plist
            switch kind {
            case 0x0: value = marker == 0x08 ? .bool(false) : marker == 0x09 ? .bool(true) : .null
            case 0x1:
                guard let raw = big(position, 1 << low) else { return nil }
                value = .integer(Int64(truncatingIfNeeded: raw))
            case 0x2, 0x3:
                guard let raw = big(position, 1 << low) else { return nil }
                value = .real(low == 2 ? Double(Float(bitPattern: UInt32(truncatingIfNeeded: raw))) : Double(bitPattern: UInt64(bitPattern: Int64(raw))))
            case 0x4:
                guard let size = length(), position + size <= trailer else { return nil }
                value = .data(Array(bytes[position..<position + size]))
            case 0x5:
                guard let size = length(), position + size <= trailer else { return nil }
                value = .string(String(decoding: bytes[position..<position + size], as: UTF8.self))
            case 0x6:
                guard let size = length(), position + size * 2 <= trailer else { return nil }
                let units = (0..<size).map { UInt16(bytes[position + $0 * 2]) << 8 | UInt16(bytes[position + $0 * 2 + 1]) }
                value = .string(String(decoding: units, as: UTF16.self))
            case 0x8:
                guard let raw = big(position, low + 1) else { return nil }
                value = .uid(raw)
            case 0xa, 0xc:
                guard let size = length(), let items = references(size) else { return nil }
                value = .array(items)
            case 0xd:
                guard let size = length(), let keys = references(size), let values = references(size) else { return nil }
                var dictionary: [String: Plist] = [:]
                for (key, item) in zip(keys, values) {
                    if case .string(let name) = key { dictionary[name] = item }
                }
                value = .dictionary(dictionary)
            default: return nil
            }
            parsed[index] = value
            return value
        }
        return object(top, depth: 0)
    }
}
