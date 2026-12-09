import Foundation
import GraphiteCore

// PLStringFuncs.h's Pascal string library, and TextUtils.h's conversions
// between C and Pascal strings in place and its case calls (a Roman script's).

private func bytes(_ string: UnsafeRawPointer) -> UnsafeBufferPointer<UInt8> {
    UnsafeBufferPointer(start: (string + 1).assumingMemoryBound(to: UInt8.self), count: Int(string.load(as: UInt8.self)))
}

/// The case-insensitive weight of a MacRoman byte: its lowercase.
private func folded(_ byte: UInt8) -> UInt8 {
    byte >= 0x41 && byte <= 0x5a ? byte + 0x20 : byte
}

/// The ordering of the first `limit` bytes of two Pascal strings: -1, 0 or 1.
private func compare(_ a: UnsafeRawPointer, _ b: UnsafeRawPointer, limit: Int) -> Int16 {
    let (x, y) = (bytes(a), bytes(b))
    let count = min(limit, max(x.count, y.count))
    for index in 0 ..< count {
        guard index < x.count else { return -1 }
        guard index < y.count else { return 1 }
        if x[index] != y[index] { return x[index] < y[index] ? -1 : 1 }
    }
    return 0
}

@c(_PLstrcmp)
public func PLstrcmp(_ a: UnsafeRawPointer?, _ b: UnsafeRawPointer?) -> Int16 {
    guard let a, let b else { return 0 }
    return compare(a, b, limit: 255)
}

@c(_PLstrncmp)
public func PLstrncmp(_ a: UnsafeRawPointer?, _ b: UnsafeRawPointer?, _ count: Int16) -> Int16 {
    guard let a, let b, count > 0 else { return 0 }
    return compare(a, b, limit: Int(count))
}

@c(_PLstrcpy)
public func PLstrcpy(_ destination: UnsafeMutableRawPointer?, _ source: UnsafeRawPointer?) -> UnsafeMutableRawPointer? {
    guard let destination, let source else { return destination }
    destination.copyMemory(from: source, byteCount: 1 + Int(source.load(as: UInt8.self)))
    return destination
}

@c(_PLstrncpy)
public func PLstrncpy(_ destination: UnsafeMutableRawPointer?, _ source: UnsafeRawPointer?, _ count: Int16) -> UnsafeMutableRawPointer? {
    guard let destination, let source else { return destination }
    let length = min(Int(source.load(as: UInt8.self)), max(0, Int(count)))
    destination.copyMemory(from: source + 1, byteCount: length)
    destination.storeBytes(of: UInt8(length), as: UInt8.self)
    return destination
}

@c(_PLstrcat)
public func PLstrcat(_ string: UnsafeMutableRawPointer?, _ append: UnsafeRawPointer?) -> UnsafeMutableRawPointer? {
    PLstrncat(string, append, 255)
}

@c(_PLstrncat)
public func PLstrncat(_ string: UnsafeMutableRawPointer?, _ append: UnsafeRawPointer?, _ count: Int16) -> UnsafeMutableRawPointer? {
    guard let string, let append else { return string }
    let length = Int(string.load(as: UInt8.self))
    let added = min(Int(append.load(as: UInt8.self)), max(0, Int(count)), 255 - length)
    (string + 1 + length).copyMemory(from: append + 1, byteCount: added)
    string.storeBytes(of: UInt8(length + added), as: UInt8.self)
    return string
}

/// A pointer to the first (or last) `character` in the string, or nil.
private func find(_ string: UnsafeRawPointer, _ character: Int16, last: Bool) -> UnsafeMutableRawPointer? {
    let characters = bytes(string)
    let wanted = UInt8(truncatingIfNeeded: character)
    let indices = last ? Array(characters.indices.reversed()) : Array(characters.indices)
    guard let index = indices.first(where: { characters[$0] == wanted }) else { return nil }
    return UnsafeMutableRawPointer(mutating: string + 1 + index)
}

@c(_PLstrchr)
public func PLstrchr(_ string: UnsafeRawPointer?, _ character: Int16) -> UnsafeMutableRawPointer? {
    string.flatMap { find($0, character, last: false) }
}

@c(_PLstrrchr)
public func PLstrrchr(_ string: UnsafeRawPointer?, _ character: Int16) -> UnsafeMutableRawPointer? {
    string.flatMap { find($0, character, last: true) }
}

@c(_PLstrpbrk)
public func PLstrpbrk(_ string: UnsafeRawPointer?, _ set: UnsafeRawPointer?) -> UnsafeMutableRawPointer? {
    guard let string, let set else { return nil }
    let members = Set(bytes(set))
    guard let index = bytes(string).firstIndex(where: members.contains) else { return nil }
    return UnsafeMutableRawPointer(mutating: string + 1 + index)
}

/// How many characters at the start of the string are in the set.
@c(_PLstrspn)
public func PLstrspn(_ string: UnsafeRawPointer?, _ set: UnsafeRawPointer?) -> Int16 {
    guard let string, let set else { return 0 }
    let members = Set(bytes(set))
    return Int16(bytes(string).prefix(while: members.contains).count)
}

/// Where the second string first occurs in the first, from 1; 0 if it doesn't.
@c(_PLpos)
public func PLpos(_ string: UnsafeRawPointer?, _ search: UnsafeRawPointer?) -> Int16 {
    guard let string, let search else { return 0 }
    let (text, wanted) = (Array(bytes(string)), Array(bytes(search)))
    guard !wanted.isEmpty, wanted.count <= text.count else { return 0 }
    for start in 0 ... text.count - wanted.count where Array(text[start ..< start + wanted.count]) == wanted {
        return Int16(start + 1)
    }
    return 0
}

@c(_PLstrstr)
public func PLstrstr(_ string: UnsafeRawPointer?, _ search: UnsafeRawPointer?) -> UnsafeMutableRawPointer? {
    guard let string, case let position = PLpos(string, search), position > 0 else { return nil }
    return UnsafeMutableRawPointer(mutating: string + Int(position))
}

@c(_PLstrlen)
public func PLstrlen(_ string: UnsafeRawPointer?) -> Int16 {
    string.map { Int16($0.load(as: UInt8.self)) } ?? 0
}

// MARK: - C and Pascal strings in place

/// Pascal for the C string at `string`, in place: its first 255 bytes shifted
/// up by one, with the length before them.
@c(_C2PStr)
public func C2PStr(_ string: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let string else { return nil }
    var length = 0
    let characters = string.assumingMemoryBound(to: UInt8.self)
    while length < 255, characters[length] != 0 { length += 1 }
    (string + 1).copyMemory(from: string, byteCount: length)
    string.storeBytes(of: UInt8(length), as: UInt8.self)
    return string
}

@c(_c2pstr)
public func c2pstr(_ string: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? { C2PStr(string) }

/// C for the Pascal string at `string`, in place: its bytes shifted down by
/// one, then a terminator.
@c(_P2CStr)
public func P2CStr(_ string: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let string else { return nil }
    let length = Int(string.load(as: UInt8.self))
    string.copyMemory(from: string + 1, byteCount: length)
    string.storeBytes(of: 0, toByteOffset: length, as: UInt8.self)
    return string
}

@c(_p2cstr)
public func p2cstr(_ string: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? { P2CStr(string) }

// MARK: - Case

/// A MacRoman byte mapped by `transform`, or itself where the result isn't one byte of MacRoman.
private func mapped(_ byte: UInt8, _ transform: (String) -> String) -> UInt8 {
    guard let result = MacRoman.encode(transform(MacRoman.decode([byte]))), result.count == 1 else { return byte }
    return result[0]
}

/// A MacRoman byte without its accent: "e" for an e acute.
private func stripped(_ byte: UInt8) -> UInt8 {
    mapped(byte) { String($0.decomposedStringWithCanonicalMapping.unicodeScalars.prefix(1)) }
}

private func convert(_ text: UnsafeMutableRawPointer?, _ length: Int16, _ transform: (UInt8) -> UInt8) {
    guard let text, length > 0 else { return }
    let bytes = text.assumingMemoryBound(to: UInt8.self)
    for index in 0 ..< Int(length) { bytes[index] = transform(bytes[index]) }
}

@c(_LowercaseText)
public func LowercaseText(_ text: UnsafeMutableRawPointer?, _ length: Int16, _ script: Int16) {
    convert(text, length) { mapped($0) { $0.lowercased() } }
}

@c(_UppercaseText)
public func UppercaseText(_ text: UnsafeMutableRawPointer?, _ length: Int16, _ script: Int16) {
    convert(text, length) { mapped($0) { $0.uppercased() } }
}

@c(_StripDiacritics)
public func StripDiacritics(_ text: UnsafeMutableRawPointer?, _ length: Int16, _ script: Int16) {
    convert(text, length, stripped)
}

@c(_UppercaseStripDiacritics)
public func UppercaseStripDiacritics(_ text: UnsafeMutableRawPointer?, _ length: Int16, _ script: Int16) {
    convert(text, length) { mapped(stripped($0)) { $0.uppercased() } }
}

/// UpperString: a Pascal string in upper case, keeping accents when diacritics matter.
@c(_UpperString)
public func UpperString(_ string: UnsafeMutableRawPointer?, _ diacriticsMatter: UInt8) {
    guard let string else { return }
    let length = Int16(string.load(as: UInt8.self))
    if diacriticsMatter != 0 { UppercaseText(string + 1, length, 0) } else { UppercaseStripDiacritics(string + 1, length, 0) }
}

/// upperstring: the same for a C string.
@c(_upperstring)
public func upperstring(_ string: UnsafeMutableRawPointer?, _ diacriticsMatter: UInt8) {
    guard let string else { return }
    var length = 0
    while string.load(fromByteOffset: length, as: UInt8.self) != 0 { length += 1 }
    if diacriticsMatter != 0 { UppercaseText(string, Int16(length), 0) } else { UppercaseStripDiacritics(string, Int16(length), 0) }
}
