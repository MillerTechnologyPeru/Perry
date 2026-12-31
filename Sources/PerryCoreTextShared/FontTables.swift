import CPerryGeometry
import Glibc
import PerryObjCInterop

// What a face's own tables say of it: name, OS/2, post, fvar, GSUB and GPOS
// features, GDEF's ligature carets, and vertical metrics.

/// A CGFont's tables, each read once.
final class FontTables: @unchecked Sendable {
    let cgFont: UnsafeMutableRawPointer
    private let lock = Lock()
    private var read: [UInt32: Bytes?] = [:]

    nonisolated(unsafe) private static var known: [UnsafeMutableRawPointer: FontTables] = [:]
    private static let knownLock = Lock()

    /// The tables of a CGFont that is kept for good.
    static func of(_ cgFont: UnsafeMutableRawPointer) -> FontTables {
        knownLock.withLock {
            if let tables = known[cgFont] { return tables }
            let tables = FontTables(cgFont)
            known[cgFont] = tables
            return tables
        }
    }

    private init(_ cgFont: UnsafeMutableRawPointer) { self.cgFont = cgFont }

    /// Big-endian values at offsets; nil past the end.
    struct Bytes {
        let bytes: [UInt8]

        func u8(_ offset: Int) -> Int? { bytes.indices.contains(offset) ? Int(bytes[offset]) : nil }
        func u16(_ offset: Int) -> Int? {
            offset >= 0 && offset + 2 <= bytes.count ? Int(bytes[offset]) << 8 | Int(bytes[offset + 1]) : nil
        }
        func i16(_ offset: Int) -> Int? { u16(offset).map { Int(Int16(truncatingIfNeeded: $0)) } }
        func u32(_ offset: Int) -> UInt32? {
            guard let high = u16(offset), let low = u16(offset + 2) else { return nil }
            return UInt32(high) << 16 | UInt32(low)
        }
        func fixed(_ offset: Int) -> Double? { u32(offset).map { Double(Int32(bitPattern: $0)) / 65536 } }
        func tag(_ offset: Int) -> String? {
            offset >= 0 && offset + 4 <= bytes.count ? String(decoding: bytes[offset ..< offset + 4], as: UTF8.self) : nil
        }
    }

    func table(_ tag: String) -> Bytes? {
        let tag = tag.utf8.reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        return lock.withLock {
            if let table = read[tag] { return table }
            let table = Graphics.copyTable?(cgFont, tag).map { Bytes(bytes: Wrapped.Data(objCOwned: $0).array) }
            read[tag] = .some(table)
            return table
        }
    }

    // MARK: Names

    private struct Name { var id: Int, language: String?, rank: Int, string: String }

    private var names: [Name] { lock.withLock { loadedNames } }
    private lazy var loadedNames: [Name] = {
        guard let table = table("name"), let count = table.u16(2), let storage = table.u16(4) else { return [] }
        return (0 ..< count).compactMap { index in
            let record = 6 + index * 12
            guard let platform = table.u16(record), let language = table.u16(record + 4), let id = table.u16(record + 6),
                  let length = table.u16(record + 8), let offset = table.u16(record + 10),
                  storage + offset + length <= table.bytes.count else { return nil }
            let bytes = table.bytes[storage + offset ..< storage + offset + length]
            switch platform {
            case 0, 3:
                let units = stride(from: bytes.startIndex, to: bytes.endIndex - 1, by: 2).map { UInt16(bytes[$0]) << 8 | UInt16(bytes[$0 + 1]) }
                return Name(id: id, language: platform == 3 ? Self.windowsLanguages[language & 0x3FF] : nil, rank: platform == 3 ? 0 : 2,
                            string: String(decoding: units, as: UTF16.self))
            case 1:
                return Name(id: id, language: language == 0 ? "en" : nil, rank: 1, string: String(bytes.map { Character(Unicode.Scalar($0)) }))
            default:
                return nil
            }
        }
    }()

    /// Windows' primary languages, which names are told apart by here.
    private static let windowsLanguages: [Int: String] = [
        0x01: "ar", 0x02: "bg", 0x03: "ca", 0x04: "zh", 0x05: "cs", 0x06: "da", 0x07: "de", 0x08: "el", 0x09: "en", 0x0A: "es", 0x0B: "fi",
        0x0C: "fr", 0x0D: "he", 0x0E: "hu", 0x0F: "is", 0x10: "it", 0x11: "ja", 0x12: "ko", 0x13: "nl", 0x14: "nb", 0x15: "pl", 0x16: "pt",
        0x18: "ro", 0x19: "ru", 0x1A: "hr", 0x1B: "sk", 0x1C: "sq", 0x1D: "sv", 0x1E: "th", 0x1F: "tr", 0x20: "ur", 0x21: "id", 0x22: "uk",
        0x23: "be", 0x24: "sl", 0x25: "et", 0x26: "lv", 0x27: "lt", 0x29: "fa", 0x2A: "vi", 0x2B: "hy", 0x2D: "eu", 0x39: "hi", 0x3E: "ms",
    ]

    /// A name in the first of some languages it has, else any, and which.
    func name(_ id: Int, languages: [String] = ["en"]) -> (string: String, language: String?)? {
        let names = self.names.filter { $0.id == id }
        for language in languages + ["en"] {
            if let name = names.filter({ $0.language == language }).min(by: { $0.rank < $1.rank }) { return (name.string, language) }
        }
        return names.min { $0.rank < $1.rank }.map { ($0.string, $0.language) }
    }

    // MARK: Axes

    struct Axis { var tag: UInt32, string: String, minimum: Double, defaultValue: Double, maximum: Double, flags: Int, name: String? }

    var axes: [Axis] { lock.withLock { loadedAxes } }
    private lazy var loadedAxes: [Axis] = {
        guard let fvar = table("fvar"), let offset = fvar.u16(4), let count = fvar.u16(8), let size = fvar.u16(10) else { return [] }
        return (0 ..< count).compactMap { index in
            let record = offset + index * size
            guard let tag = fvar.u32(record), let string = fvar.tag(record), let minimum = fvar.fixed(record + 4),
                  let defaultValue = fvar.fixed(record + 8), let maximum = fvar.fixed(record + 12), let flags = fvar.u16(record + 16),
                  let name = fvar.u16(record + 18) else { return nil }
            return Axis(tag: tag, string: string, minimum: minimum, defaultValue: defaultValue, maximum: maximum, flags: flags, name: self.name(name)?.string)
        }
    }()

    /// Where the face is on its axes, in their order.
    var location: [Double] { lock.withLock { loadedLocation } }
    private lazy var loadedLocation: [Double] = {
        var values: [String: Double] = [:]
        if !axes.isEmpty, let location = Graphics.copyLocation?(cgFont) {
            let parts = Wrapped.Array(objCOwned: location).elements
            for axis in parts.count == 3 ? parts[2].text.split(separator: ",") : [] {
                let pair = axis.split(separator: "=")
                if pair.count == 2, let value = Double(String(pair[1])) { values[String(pair[0])] = value }
            }
        }
        return axes.map { min(max(values[$0.string] ?? $0.defaultValue, $0.minimum), $0.maximum) }
    }()

    /// Whether it is anywhere but at its axes' defaults.
    var isVaried: Bool { zip(axes, location).contains { $0.defaultValue != $1 } }

    private func position(_ tag: String) -> Double? { axes.firstIndex { $0.string == tag }.map { location[$0] } }

    /// Whether where it is has a name.
    var isInstance: Bool { instanceName != nil }

    private var instanceName: String? {
        if isVaried, let fvar = table("fvar"), let offset = fvar.u16(4), let axisSize = fvar.u16(10), let count = fvar.u16(12), let size = fvar.u16(14) {
            for index in 0 ..< count {
                let record = offset + axes.count * axisSize + index * size
                guard axes.indices.allSatisfy({ fvar.fixed(record + 4 + $0 * 4) == location[$0] }), let id = fvar.u16(record) else { continue }
                if let name = name(id)?.string { return name }
            }
        }
        return nil
    }

    /// The name of the place on its axes: an instance's, else every axis and
    /// its value. nil at the defaults.
    var variedStyle: String? {
        guard isVaried else { return nil }
        return instanceName ?? zip(axes, location).map { axis, value in
            "\(axis.name ?? axis.string) " + (value == value.rounded() ? String(Int(value)) : String(value))
        }.joined(separator: " ")
    }

    var family: String? { (name(16) ?? name(1))?.string }
    var style: String? { variedStyle ?? (name(17) ?? name(2))?.string }
    /// With the style always, for a face that has axes.
    var fullName: String? { axes.isEmpty ? name(4)?.string : family.map { $0 + " " + (style ?? "") } }

    // MARK: Traits

    /// Weights as Core Text has them, and OS/2's classes of them.
    static func weight(class value: Double) -> Double {
        let points: [(Double, Double)] = [(100, -0.6), (200, -0.4), (300, -0.23), (400, 0), (500, 0.2), (600, 0.3), (700, 0.4), (800, 0.6),
                                          (900, 0.8), (1000, 1)]
        guard value > 100 else { return -0.6 }
        for (low, high) in zip(points, points.dropFirst()) where value <= high.0 {
            return low.1 + (high.1 - low.1) * (value - low.0) / (high.0 - low.0)
        }
        return 1
    }

    static func width(class value: Double) -> Double { (min(max(value, 1), 9) - 5) / 10 }

    /// The width class of a percentage, the widths FontConfig and the wdth
    /// axis have.
    static func widthClass(percent: Double) -> Double {
        let points = [50, 62.5, 75, 87.5, 100, 112.5, 125, 150, 200]
        guard percent > 50 else { return 1 }
        for index in 1 ..< points.count where percent <= points[index] {
            return Double(index) + (percent - points[index - 1]) / (points[index] - points[index - 1])
        }
        return 9
    }

    var traits: FontTraits {
        let os2 = table("OS/2"), post = table("post")
        let width = Self.width(class: position("wdth").map(Self.widthClass) ?? Double(os2?.u16(6) ?? 5))
        let weight = Self.weight(class: position("wght") ?? Double(os2?.u16(4) ?? 400))
        let selection = os2?.u16(62) ?? 0
        let isItalic = selection & 0x201 != 0 || (post?.fixed(4) ?? 0) != 0 || (position("slnt") ?? 0) != 0 || (position("ital") ?? 0) != 0
        var traits = FontTraits(weight: weight, width: width, slant: isItalic ? FontTraits.italicSlant : 0)
        if isItalic { traits.symbolic |= FontTraits.italic }
        if weight >= FontTraits.boldWeight { traits.symbolic |= FontTraits.bold }
        if width >= 0.2 { traits.symbolic |= FontTraits.expanded }
        if width <= -0.2 { traits.symbolic |= FontTraits.condensed }
        if (post?.u32(12) ?? 0) != 0 { traits.symbolic |= FontTraits.monoSpace }
        // CBLC locates embedded color bitmaps without loading the large CBDT payload.
        if table("CBLC") != nil { traits.symbolic |= FontTraits.colorGlyphs }
        let familyClass = (os2?.u16(30) ?? 0) >> 8
        if (1 ... 12).contains(familyClass) { traits.symbolic |= UInt32(familyClass) << 28 }
        return traits
    }

    // MARK: Metrics

    var unitsPerEm: Double { lock.withLock { loadedUnitsPerEm } }
    private lazy var loadedUnitsPerEm: Double = {
        let units = Graphics.unitsPerEm?(cgFont) ?? 0
        return units > 0 ? Double(units) : 1000
    }()

    /// In the face's units; the descent is how far below the baseline.
    var metrics: FontMetrics { lock.withLock { loadedMetrics } }
    private lazy var loadedMetrics: FontMetrics = {
        let os2 = table("OS/2")
        /// A height OS/2 gives from its version 2, else a letter's.
        func height(_ offset: Int, _ letter: Unicode.Scalar) -> Double {
            if let os2, os2.u16(0) ?? 0 >= 2, let height = os2.i16(offset), height > 0 { return Double(height) }
            guard var glyph = Graphics.glyphForCharacter?(cgFont, letter.value), glyph != 0 else { return 0 }
            var box = Bounds.zero
            _ = Graphics.glyphBBoxes?(cgFont, &glyph, 1, &box)
            return Double(box.origin.y + box.size.height)
        }
        return FontMetrics(ascent: Double(Graphics.ascent?(cgFont) ?? 0), descent: abs(Double(Graphics.descent?(cgFont) ?? 0)),
                           leading: Double(Graphics.leading?(cgFont) ?? 0), capHeight: height(88, "H"), xHeight: height(86, "x"))
    }()

    // MARK: Vertical metrics

    /// How far the next glyph is below one, and how far the glyph's
    /// horizontal origin is from its vertical one.
    func vertical(_ glyphs: UnsafeBufferPointer<UInt16>) -> [(advance: Double, origin: (x: Double, y: Double))] {
        var advances = [Int32](repeating: 0, count: glyphs.count)
        var boxes = [CGRect](repeating: Bounds.zero, count: glyphs.count)
        _ = Graphics.glyphAdvances?(cgFont, glyphs.baseAddress, glyphs.count, &advances)
        _ = Graphics.glyphBBoxes?(cgFont, glyphs.baseAddress, glyphs.count, &boxes)
        let vmtx = table("vmtx"), count = table("vhea")?.u16(34) ?? 0
        let origins = table("VORG")
        return glyphs.indices.map { index in
            let glyph = Int(glyphs[index]), box = boxes[index]
            let top = Double(box.origin.y + box.size.height), x = -Double(advances[index]) / 2
            guard let vmtx, count > 0, let advance = vmtx.u16(min(glyph, count - 1) * 4),
                  let bearing = vmtx.i16(glyph < count ? glyph * 4 + 2 : count * 4 + (glyph - count) * 2) else {
                return (metrics.ascent + metrics.descent, (x, -metrics.ascent))
            }
            if let origins, let y = origins.i16(4), let count = origins.u16(6) {
                let own = (0 ..< count).first { origins.u16(8 + $0 * 4) == glyph }.flatMap { origins.i16(10 + $0 * 4) }
                return (Double(advance), (x, -Double(own ?? y)))
            }
            return (Double(advance), (x, box.size.height > 0 ? -(top + Double(bearing)) : 0))
        }
    }

    // MARK: Layout tables

    /// GDEF's carets within a ligature, in units from its origin.
    func ligatureCarets(_ glyph: UInt16) -> [Double] {
        guard let gdef = table("GDEF"), let list = gdef.u16(8), list != 0, let coverage = gdef.u16(list), let count = gdef.u16(list + 2),
              let index = Self.coverage(gdef, list + coverage, glyph), index < count, let offset = gdef.u16(list + 4 + index * 2),
              let carets = gdef.u16(list + offset) else { return [] }
        return (0 ..< carets).compactMap { caret in
            guard let value = gdef.u16(list + offset + 2 + caret * 2) else { return nil }
            let position = list + offset + value
            // Format 2 is a point of the outline, which hinted fonts had.
            return gdef.u16(position) == 2 ? nil : gdef.i16(position + 2).map(Double.init)
        }
    }

    private static func coverage(_ table: Bytes, _ offset: Int, _ glyph: UInt16) -> Int? {
        guard let count = table.u16(offset + 2) else { return nil }
        if table.u16(offset) == 1 { return (0 ..< count).first { table.u16(offset + 4 + $0 * 2) == Int(glyph) } }
        for index in 0 ..< count {
            let record = offset + 4 + index * 6
            if let first = table.u16(record), let last = table.u16(record + 2), let start = table.u16(record + 4), (first ... max(first, last)).contains(Int(glyph)) {
                return start + Int(glyph) - first
            }
        }
        return nil
    }

    /// The features GSUB and GPOS have, with the names a stylistic set or
    /// character variant gives itself.
    var features: [String: String?] { lock.withLock { loadedFeatures } }
    private lazy var loadedFeatures: [String: String?] = {
        var features: [String: String?] = [:]
        for name in ["GSUB", "GPOS"] {
            guard let table = table(name), let list = table.u16(6), let count = table.u16(list) else { continue }
            for index in 0 ..< count {
                let record = list + 2 + index * 6
                guard let tag = table.tag(record), let offset = table.u16(record + 4) else { continue }
                var own: String?
                if tag.hasPrefix("ss") || tag.hasPrefix("cv"), let parameters = table.u16(list + offset), parameters != 0 {
                    // The set's version, or the variant's format, is first.
                    own = table.u16(list + offset + parameters + 2).flatMap { self.name($0)?.string }
                }
                if let known = features[tag], known != nil { continue }
                features[tag] = .some(own)
            }
        }
        return features
    }()
}

/// What CTFontCopyTraits gives.
public struct FontTraits: Sendable {
    public static let italic: UInt32 = 1 << 0, bold: UInt32 = 1 << 1, expanded: UInt32 = 1 << 5, condensed: UInt32 = 1 << 6
    public static let colorGlyphs: UInt32 = 1 << 13
    public static let monoSpace: UInt32 = 1 << 10, uiOptimized: UInt32 = 1 << 14
    /// Every slanted font's slant, whatever its angle: 12.5 degrees.
    public static let italicSlant = 12.5 / 180
    /// The least weight that is bold, 550's.
    public static let boldWeight = 0.25

    public var symbolic: UInt32
    public var weight: Double
    public var width: Double
    public var slant: Double

    public init(symbolic: UInt32 = 0, weight: Double = 0, width: Double = 0, slant: Double = 0) {
        (self.symbolic, self.weight, self.width, self.slant) = (symbolic, weight, width, slant)
    }

    var dictionary: Wrapped.MutableDictionary {
        Wrapped.MutableDictionary.of([
            ("NSCTFontSymbolicTrait", .number(Int(symbolic))), ("NSCTFontWeightTrait", .number(weight)),
            ("NSCTFontProportionTrait", .number(width)), ("NSCTFontSlantTrait", .number(slant)),
        ])
    }
}
