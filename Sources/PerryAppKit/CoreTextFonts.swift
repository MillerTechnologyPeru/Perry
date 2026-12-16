import CPerryGeometry
import Glibc
import PerryObjCInterop

// Core Text's fonts for Mac apps, as macOS describes them: the fonts there
// are are FontConfig's, which CoreGraphics lists, and collections, matching
// and the font manager's families are of them; a descriptor's name gives
// the family, face, display name, traits and file of the font of that
// name. A font's names, traits, tables, characters and variation axes are
// those of the face it draws in, from the face's own tables: OS/2 and post
// give its weight, width, slant, pitch and class, as macOS reads them, name
// its names, and fvar its axes. The system font is ".AppleSystemUIFont",
// and a Mac font drawn in a face of another name (Helvetica, Menlo) keeps
// its own family and style, whatever face draws them. A string's characters the font has no glyph for
// are drawn in the font FontConfig has for them, which CTFontCreateForString
// gives, and its cascade list is the fonts FontConfig falls back to.

enum CTFonts {
    typealias Ref = UnsafeMutableRawPointer?
    private static let coreGraphics = "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics"
    private static let coreFoundation = "/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation"

    nonisolated(unsafe) static var copyFonts: (@convention(c) () -> Ref)?
    nonisolated(unsafe) static var fontForCharacter: (@convention(c) (Ref, UInt32) -> Ref)?
    nonisolated(unsafe) static var fallbacks: (@convention(c) (Ref) -> Ref)?
    nonisolated(unsafe) static var tableTags: (@convention(c) (Ref) -> Ref)?
    nonisolated(unsafe) static var characterRanges: (@convention(c) (Ref) -> Ref)?
    nonisolated(unsafe) static var copyPath: (@convention(c) (Ref) -> Ref)?
    nonisolated(unsafe) static var copyTable: (@convention(c) (Ref, UInt32) -> Ref)?
    nonisolated(unsafe) static var glyphCount: (@convention(c) (Ref) -> Int)?
    nonisolated(unsafe) static var dataProviderCreateWithCFData: (@convention(c) (Ref) -> Ref)?
    nonisolated(unsafe) static var dataProviderCreateWithURL: (@convention(c) (Ref) -> Ref)?
    nonisolated(unsafe) static var fontCreateWithDataProvider: (@convention(c) (Ref) -> Ref)?
    nonisolated(unsafe) static var register: (@convention(c) (Ref) -> Bool)?
    nonisolated(unsafe) static var copyPostScriptName: (@convention(c) (Ref) -> Ref)?
    nonisolated(unsafe) static var arrayCreate: (@convention(c) (UnsafeRawPointer?, UnsafePointer<UnsafeRawPointer?>?, Int, UnsafeRawPointer?) -> Ref)?
    nonisolated(unsafe) static var characterSetCreateMutable: (@convention(c) (UnsafeRawPointer?) -> Ref)?
    nonisolated(unsafe) static var characterSetAddRange: (@convention(c) (Ref, PerryCFRange) -> Void)?

    nonisolated(unsafe) private static var loaded = false
    private static let lock = RecursiveLock()

    static func load() {
        lock.withLock {
            guard !loaded else { return }
            loaded = true
            func bind<T>(_ library: String, _ name: String) -> T? {
                (Symbols.symbol(library, "perry_native_" + name) ?? Symbols.symbol(library, "_" + name)).map { unsafeBitCast($0, to: T.self) }
            }
            copyFonts = bind(coreGraphics, "perry_fontconfig_copy_fonts")
            fontForCharacter = bind(coreGraphics, "perry_fontconfig_copy_font_for_character")
            fallbacks = bind(coreGraphics, "perry_fontconfig_copy_fallbacks")
            tableTags = bind(coreGraphics, "perry_cgfont_copy_table_tags")
            characterRanges = bind(coreGraphics, "perry_cgfont_copy_character_ranges")
            copyPath = bind(coreGraphics, "perry_cgfont_copy_path")
            copyTable = bind(coreGraphics, "CGFontCopyTableForTag")
            glyphCount = bind(coreGraphics, "CGFontGetNumberOfGlyphs")
            dataProviderCreateWithCFData = bind(coreGraphics, "CGDataProviderCreateWithCFData")
            dataProviderCreateWithURL = bind(coreGraphics, "CGDataProviderCreateWithURL")
            fontCreateWithDataProvider = bind(coreGraphics, "CGFontCreateWithDataProvider")
            register = bind(coreGraphics, "perry_cgfont_register")
            copyPostScriptName = bind(coreGraphics, "CGFontCopyPostScriptName")
            arrayCreate = bind(coreFoundation, "CFArrayCreate")
            characterSetCreateMutable = bind(coreFoundation, "CFCharacterSetCreateMutable")
            characterSetAddRange = bind(coreFoundation, "CFCharacterSetAddCharactersInRange")
        }
    }

    // MARK: The fonts there are

    /// A face FontConfig has.
    struct Entry {
        var postScriptName: String
        var family: String
        var style: String
        var fullName: String
        var file: String?
        /// FontConfig's weight, slant, width and spacing.
        var weight: Double, slant: Int, width: Int, spacing: Int
    }

    nonisolated(unsafe) private static var listed: [Entry]?

    /// Every face, one for each PostScript name, listed once (again after a
    /// font is registered).
    static var catalog: [Entry] {
        lock.withLock {
            if let listed { return listed }
            load()
            var entries: [Entry] = []
            var seen: Set<String> = []
            if let fonts = copyFonts?() {
                defer { ObjCRuntime.release(fonts) }
                for item in NSObject(fonts).as(NSArray.self)?.elements ?? [] {
                    guard let dictionary = item.as(NSDictionary.self),
                          let name = dictionary.object(forKey: "PostScriptName")?.stringValue, seen.insert(name).inserted,
                          let family = dictionary.object(forKey: "Family")?.stringValue else { continue }
                    func number(_ key: String) -> Double { dictionary.object(forKey: key)?.as(NSNumber.self)?.doubleValue() ?? 0 }
                    let style = dictionary.object(forKey: "Style")?.stringValue ?? "Regular"
                    entries.append(Entry(postScriptName: name, family: family, style: style,
                                         fullName: dictionary.object(forKey: "FullName")?.stringValue ?? family + " " + style,
                                         file: dictionary.object(forKey: "File")?.stringValue, weight: number("Weight"),
                                         slant: Int(number("Slant")), width: Int(number("Width")), spacing: Int(number("Spacing"))))
                }
            }
            listed = entries
            return entries
        }
    }

    static func invalidate() { lock.withLock { listed = nil } }

    static func entry(named name: String) -> Entry? {
        let lower = name.lowercased()
        return catalog.first { $0.postScriptName.lowercased() == lower } ?? catalog.first { $0.fullName.lowercased() == lower }
    }

    // MARK: A face's tables

    /// One of the font's face's tables.
    static func table(_ font: NSFont, _ tag: UInt32) -> [UInt8]? {
        load()
        guard let face = CoreText.face(font), let data = copyTable?(face, tag) else { return nil }
        defer { ObjCRuntime.release(data) }
        let object = NSObject(data)
        let length = Int(object.sendFontDataLength())
        guard length > 0, let bytes = object.sendFontDataBytes() else { return [] }
        return Array(UnsafeRawBufferPointer(start: bytes, count: length))
    }

    static func u16(_ bytes: [UInt8], _ offset: Int) -> Int? {
        offset + 2 <= bytes.count ? Int(bytes[offset]) << 8 | Int(bytes[offset + 1]) : nil
    }

    static func i16(_ bytes: [UInt8], _ offset: Int) -> Int? { u16(bytes, offset).map { Int(Int16(truncatingIfNeeded: $0)) } }

    static func u32(_ bytes: [UInt8], _ offset: Int) -> UInt32? {
        offset + 4 <= bytes.count ? UInt32(bytes[offset]) << 24 | UInt32(bytes[offset + 1]) << 16 | UInt32(bytes[offset + 2]) << 8
            | UInt32(bytes[offset + 3]) : nil
    }

    static func fixed(_ bytes: [UInt8], _ offset: Int) -> Double? { u32(bytes, offset).map { Double(Int32(bitPattern: $0)) / 65536 } }

    /// A name from the name table: Windows' English, else Windows', else
    /// the Mac's Roman, else Unicode's.
    static func name(_ font: NSFont, _ id: Int) -> String? {
        guard let table = table(font, 0x6E61_6D65), let count = u16(table, 2), let storage = u16(table, 4) else { return nil }
        var best: (rank: Int, string: String)?
        for index in 0..<count {
            let record = 6 + index * 12
            // platformID, encodingID, languageID, nameID, length, offset.
            guard let platform = u16(table, record), let language = u16(table, record + 4), u16(table, record + 6) == id,
                  let length = u16(table, record + 8), let offset = u16(table, record + 10),
                  storage + offset + length <= table.count else { continue }
            let bytes = Array(table[(storage + offset)..<(storage + offset + length)])
            let rank: Int, string: String
            switch platform {
            case 3, 0:
                let units = stride(from: 0, to: bytes.count - 1, by: 2).map { UInt16(bytes[$0]) << 8 | UInt16(bytes[$0 + 1]) }
                string = String(decoding: units, as: UTF16.self)
                rank = platform == 3 ? (language == 0x409 ? 0 : 1) : 3
            case 1:
                string = String(bytes.map { Character(Unicode.Scalar($0)) })
                rank = 2
            default:
                continue
            }
            if best == nil || rank < best!.rank { best = (rank, string) }
        }
        return best?.string
    }

    // MARK: A font's names

    static func isSystem(_ font: NSFont) -> Bool { font.name.hasPrefix(".") }

    /// A Mac font drawn in a face of another name (Helvetica, Menlo…),
    /// whose names are its own, not the face's.
    static func isStandIn(_ font: NSFont) -> Bool { !isSystem(font) && font.drawingName != font.name }

    /// The style a font's bold and italic make.
    static func style(_ font: NSFont) -> String {
        [font.bold ? "Bold" : nil, font.italic ? "Italic" : nil].compactMap { $0 }.joined(separator: " ").nonEmpty ?? "Regular"
    }

    static func familyName(_ font: NSFont) -> String {
        if isSystem(font) { return ".AppleSystemUIFont" }
        if isStandIn(font) { return font.familyName() }
        return name(font, 16) ?? name(font, 1) ?? entry(named: font.name)?.family ?? font.familyName()
    }

    static func styleName(_ font: NSFont) -> String {
        if isSystem(font) || isStandIn(font) { return style(font) }
        return name(font, 17) ?? name(font, 2) ?? entry(named: font.name)?.style ?? "Regular"
    }

    static func fullName(_ font: NSFont) -> String {
        if isSystem(font) { return "System Font " + styleName(font) }
        if isStandIn(font) { return familyName(font) + (style(font) == "Regular" ? "" : " " + style(font)) }
        return name(font, 4) ?? entry(named: font.name)?.fullName ?? font.name
    }

    /// kCTFont…NameKey's name table ID.
    static let nameIDs: [String: Int] = [
        "CTFontCopyrightName": 0, "CTFontFamilyName": 1, "CTFontSubFamilyName": 2, "CTFontUniqueName": 3, "CTFontFullName": 4,
        "CTFontVersionName": 5, "CTFontPostScriptName": 6, "CTFontTrademarkName": 7, "CTFontManufacturerName": 8,
        "CTFontDesignerName": 9, "CTFontDescriptionName": 10, "CTFontVendorURLName": 11, "CTFontDesignerURLName": 12,
        "CTFontLicenseNameName": 13, "CTFontLicenseURLName": 14, "CTFontSampleTextName": 19, "CTFontPostScriptCIDName": 20,
    ]

    /// The name of a kCTFont…NameKey.
    static func name(_ font: NSFont, key: String) -> String? {
        switch key {
        case "CTFontPostScriptName": return font.name
        case "CTFontFamilyName": return familyName(font)
        case "CTFontSubFamilyName": return styleName(font)
        case "CTFontFullName": return fullName(font)
        default: return nameIDs[key].flatMap { name(font, $0) }
        }
    }

    // MARK: Traits

    /// Core Text's weight for an OS/2 weight class.
    static func weight(class value: Double) -> Double {
        let points: [(Double, Double)] = [(100, -0.8), (200, -0.6), (300, -0.4), (400, 0), (500, 0.23), (600, 0.3), (700, 0.4),
                                          (800, 0.56), (900, 0.62)]
        if value <= 100 { return -0.8 }
        if value >= 900 { return 0.62 }
        for (low, high) in zip(points, points.dropFirst()) where value <= high.0 {
            return low.1 + (high.1 - low.1) * (value - low.0) / (high.0 - low.0)
        }
        return 0
    }

    /// Core Text's width for an OS/2 width class (1 to 9).
    static func width(class value: Int) -> Double { [-0.5, -0.4, -0.3, -0.2, 0, 0.1, 0.2, 0.3, 0.4][max(1, min(9, value)) - 1] }

    struct Traits {
        var symbolic: UInt32 = 0
        var weight = 0.0, width = 0.0, slant = 0.0
    }

    /// A font's traits: its face's, with the bold and italic it is drawn
    /// with.
    static func traits(_ font: NSFont) -> Traits {
        var traits = Traits()
        let os2 = table(font, 0x4F53_2F32) ?? []
        let post = table(font, 0x706F_7374) ?? []
        let weightClass = Double(u16(os2, 4) ?? 400)
        let widthClass = u16(os2, 6) ?? 5
        let selection = u16(os2, 62) ?? 0
        let familyClass = (u16(os2, 30) ?? 0) >> 8
        let angle = fixed(post, 4) ?? 0
        traits.weight = weight(class: font.bold && weightClass < 600 ? 700 : weightClass)
        traits.width = width(class: widthClass)
        traits.slant = angle != 0 ? -angle / 180 : font.italic ? 12.0 / 180 : 0
        if selection & 1 != 0 || selection & 0x200 != 0 || angle != 0 || font.italic { traits.symbolic |= 1 << 0 }
        if selection & 0x20 != 0 || weightClass >= 600 || font.bold { traits.symbolic |= 1 << 1 }
        if widthClass > 5 { traits.symbolic |= 1 << 5 }
        if widthClass < 5 { traits.symbolic |= 1 << 6 }
        if (u32(post, 12) ?? 0) != 0 || font.isFixedPitch() { traits.symbolic |= 1 << 10 }
        if isSystem(font) { traits.symbolic |= 1 << 14 }
        if (1...12).contains(familyClass) { traits.symbolic |= UInt32(familyClass) << 28 }
        return traits
    }

    static func dictionary(_ traits: Traits) -> NSObject {
        let dictionary = NSMutableDictionary.empty()
        dictionary.set(NSNumber.make(unsignedInt: traits.symbolic), forKey: "NSCTFontSymbolicTrait")
        dictionary.set(NSNumber.make(double: traits.weight), forKey: "NSCTFontWeightTrait")
        dictionary.set(NSNumber.make(double: traits.width), forKey: "NSCTFontProportionTrait")
        dictionary.set(NSNumber.make(double: traits.slant), forKey: "NSCTFontSlantTrait")
        return dictionary
    }

    /// The traits FontConfig gives a face it lists.
    static func traits(_ entry: Entry) -> Traits {
        var traits = Traits()
        // FontConfig's weights: thin 0 … regular 80, medium 100, demibold
        // 180, bold 200, extrabold 205, black 210.
        let weights: [(Double, Double)] = [(0, 100), (40, 200), (50, 300), (80, 400), (100, 500), (180, 600), (200, 700), (205, 800),
                                           (210, 900)]
        var weightClass = 400.0
        for (low, high) in zip(weights, weights.dropFirst()) where entry.weight >= low.0 && entry.weight <= high.0 {
            weightClass = low.1 + (high.1 - low.1) * (entry.weight - low.0) / max(high.0 - low.0, 1)
            break
        }
        if entry.weight > 210 { weightClass = 900 }
        traits.weight = weight(class: weightClass)
        // FontConfig's widths are percentages: 100 normal, 50 to 200.
        traits.width = entry.width == 100 ? 0 : max(-0.5, min(0.4, Double(entry.width - 100) / 125))
        if entry.slant > 0 { traits.symbolic |= 1 << 0; traits.slant = 12.0 / 180 }
        if weightClass >= 600 { traits.symbolic |= 1 << 1 }
        if entry.width > 100 { traits.symbolic |= 1 << 5 }
        if entry.width < 100 { traits.symbolic |= 1 << 6 }
        if entry.spacing >= 90 { traits.symbolic |= 1 << 10 }
        return traits
    }

    // MARK: Descriptors

    /// A descriptor of the font of a PostScript name, as macOS's matching
    /// gives them.
    static func descriptor(named name: String) -> CTFontDescriptor {
        let attributes = NSMutableDictionary.empty()
        attributes.set(NSObject(objCReturnValue: name.objCReturnValue()), forKey: "NSFontNameAttribute")
        return CTFontDescriptor.make(attributes.objcObject)
    }

    /// An attribute a descriptor of a name has though it wasn't made with
    /// it: the font of that name's family, face, display name, traits or
    /// file.
    static func derivedAttribute(_ descriptor: CTFontDescriptor, _ key: String) -> NSObject? {
        guard let name = descriptor.name else { return nil }
        func text(_ string: String) -> NSObject { NSObject(objCReturnValue: string.objCReturnValue()) }
        if let entry = entry(named: name) {
            switch key {
            case "NSFontFamilyAttribute": return text(entry.family)
            case "NSFontFaceAttribute": return text(entry.style)
            case "NSFontVisibleNameAttribute": return text(entry.fullName)
            case "NSCTFontTraitsAttribute": return dictionary(traits(entry))
            case "NSCTFontFileURLAttribute": return entry.file.flatMap { NSURL.make(fileURLWithPath: $0) }
            default: return nil
            }
        }
        // A font NSFont draws in another face (the system's, Helvetica…).
        let font = NSFont(name: name, size: 12)
        switch key {
        case "NSFontFamilyAttribute": return text(familyName(font))
        case "NSFontFaceAttribute": return text(styleName(font))
        case "NSFontVisibleNameAttribute": return text(fullName(font))
        case "NSCTFontTraitsAttribute": return dictionary(traits(font))
        default: return nil
        }
    }

    /// The faces a descriptor's name, family, face and traits match.
    static func matches(_ descriptor: CTFontDescriptor) -> [String] {
        if descriptor.name?.hasPrefix(".") == true || descriptor.family?.hasPrefix(".") == true {
            return [descriptor.name ?? ".AppleSystemUIFont"]
        }
        let name = descriptor.name?.lowercased(), family = descriptor.family?.lowercased(), face = descriptor.face?.lowercased()
        let found = catalog.filter { entry in
            if let name, entry.postScriptName.lowercased() != name, entry.fullName.lowercased() != name { return false }
            if let family, entry.family.lowercased() != family { return false }
            if let face, entry.style.lowercased() != face { return false }
            let traits = traits(entry)
            if let bold = descriptor.bold, (traits.symbolic & 2 != 0) != bold { return false }
            if let italic = descriptor.italic, (traits.symbolic & 1 != 0) != italic { return false }
            return true
        }.map(\.postScriptName)
        if !found.isEmpty { return found }
        // A Mac font NSFont draws in a face of its own here.
        if let named = descriptor.name ?? descriptor.family, NSFont(name: named, size: 12).drawingName != named { return [named] }
        return []
    }

    /// An array (+1) of the descriptors of the faces, or NULL for none.
    static func array(of names: [String]) -> UnsafeMutableRawPointer? {
        guard !names.isEmpty else { return nil }
        return ObjCRuntime.retain(NSMutableArray.of(names.map { descriptor(named: $0) }).objcObject)
    }
}

extension NSObject {
    @ObjCMethod("bytes") func sendFontDataBytes() -> UnsafeRawPointer?
    @ObjCMethod("length") func sendFontDataLength() -> UInt
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

/// A recursive mutex: the catalog is listed while fonts are looked at.
final class RecursiveLock: @unchecked Sendable {
    private let mutex = UnsafeMutablePointer<pthread_mutex_t>.allocate(capacity: 1)

    init() {
        var attributes = pthread_mutexattr_t()
        pthread_mutexattr_init(&attributes)
        pthread_mutexattr_settype(&attributes, Int32(PTHREAD_MUTEX_RECURSIVE))
        pthread_mutex_init(mutex, &attributes)
        pthread_mutexattr_destroy(&attributes)
    }

    func withLock<T>(_ body: () -> T) -> T {
        pthread_mutex_lock(mutex)
        defer { pthread_mutex_unlock(mutex) }
        return body()
    }
}

// MARK: - Fonts

@c(_CTGetCoreTextVersion) public func CTGetCoreTextVersion() -> UInt32 { 0x000D_0000 }

@c(_CTFontGetUnitsPerEm)
public func CTFontGetUnitsPerEm(_ font: UnsafeMutableRawPointer?) -> UInt32 {
    guard let font = CoreText.font(font), let face = CoreText.face(font) else { return 0 }
    return UInt32(max(0, CoreText.unitsPerEm?(face) ?? 0))
}

@c(_CTFontGetGlyphCount)
public func CTFontGetGlyphCount(_ font: UnsafeMutableRawPointer?) -> Int {
    CTFonts.load()
    guard let font = CoreText.font(font), let face = CoreText.face(font) else { return 0 }
    return CTFonts.glyphCount?(face) ?? 0
}

/// The post table's italic angle, in degrees.
@DarwinC("_CTFontGetSlantAngle")
public func CTFontGetSlantAngle(_ font: UnsafeMutableRawPointer?) -> CGFloat {
    guard let font = CoreText.font(font) else { return 0 }
    return CGFloat(CTFonts.table(font, 0x706F_7374).flatMap { CTFonts.fixed($0, 4) } ?? (font.italic ? -12 : 0))
}

/// The post table's underline position and thickness, in points.
@DarwinC("_CTFontGetUnderlinePosition")
public func CTFontGetUnderlinePosition(_ font: UnsafeMutableRawPointer?) -> CGFloat {
    guard let font = CoreText.font(font) else { return 0 }
    guard let units = CTFonts.table(font, 0x706F_7374).flatMap({ CTFonts.i16($0, 8) }), let face = CoreText.face(font) else {
        return font.underlinePosition()
    }
    return CGFloat(units) * CoreText.scale(font, face)
}

@DarwinC("_CTFontGetUnderlineThickness")
public func CTFontGetUnderlineThickness(_ font: UnsafeMutableRawPointer?) -> CGFloat {
    guard let font = CoreText.font(font) else { return 0 }
    guard let units = CTFonts.table(font, 0x706F_7374).flatMap({ CTFonts.i16($0, 10) }), let face = CoreText.face(font) else {
        return font.underlineThickness()
    }
    return CGFloat(units) * CoreText.scale(font, face)
}

/// No ATS font stands behind a font here.
@c(_CTFontGetPlatformFont)
public func CTFontGetPlatformFont(_ font: UnsafeMutableRawPointer?, _ descriptor: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> UInt32 {
    descriptor?.pointee = nil
    return 0
}

@c(_CTFontCopyPostScriptName)
public func CTFontCopyPostScriptName(_ font: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    CoreText.font(font).flatMap { $0.name.objCOwnedReturnValue() }
}

@c(_CTFontCopyFamilyName)
public func CTFontCopyFamilyName(_ font: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    CoreText.font(font).flatMap { CTFonts.familyName($0).objCOwnedReturnValue() }
}

@c(_CTFontCopyFullName)
public func CTFontCopyFullName(_ font: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    CoreText.font(font).flatMap { CTFonts.fullName($0).objCOwnedReturnValue() }
}

@c(_CTFontCopyName)
public func CTFontCopyName(_ font: UnsafeMutableRawPointer?, _ key: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let font = CoreText.font(font), let key else { return nil }
    return CTFonts.name(font, key: String(objCArgument: key))?.objCOwnedReturnValue()
}

/// The name, which is English's.
@c(_CTFontCopyLocalizedName)
public func CTFontCopyLocalizedName(_ font: UnsafeMutableRawPointer?, _ key: UnsafeMutableRawPointer?,
                                    _ language: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> UnsafeMutableRawPointer? {
    guard let name = CTFontCopyName(font, key) else { return nil }
    language?.pointee = "en".objCOwnedReturnValue()
    return name
}

@c(_CTFontCopyTraits)
public func CTFontCopyTraits(_ font: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let font = CoreText.font(font) else { return nil }
    return ObjCRuntime.retain(CTFonts.dictionary(CTFonts.traits(font)).objcObject)
}

/// The symbolic traits, without the system font's UI-optimized one, which
/// only its traits dictionary has, as on macOS.
@c(_CTFontGetSymbolicTraits)
public func CTFontGetSymbolicTraits(_ font: UnsafeMutableRawPointer?) -> UInt32 {
    CoreText.font(font).map { CTFonts.traits($0).symbolic & ~(1 << 14) } ?? 0
}

@c(_CTFontCopyFontDescriptor)
public func CTFontCopyFontDescriptor(_ font: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let font = CoreText.font(font) else { return nil }
    return CTFontDescriptorCreateWithNameAndSize(font.name.objCArgument(), font.size)
}

/// kCTFontFormatOpenTypePostScript (1) for a face of CFF outlines,
/// kCTFontFormatTrueType (3) for one of glyf outlines, kCTFontFormatBitmap
/// (5) for one of neither.
private func format(_ font: NSFont) -> Int32 {
    if CTFonts.table(font, 0x4346_4620) != nil || CTFonts.table(font, 0x4346_4632) != nil { return 1 }
    return CTFonts.table(font, 0x676C_7966) != nil ? 3 : 5
}

@c(_CTFontCopyAttribute)
public func CTFontCopyAttribute(_ font: UnsafeMutableRawPointer?, _ attribute: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let fontRef = font, let font = CoreText.font(fontRef), let attribute else { return nil }
    switch String(objCArgument: attribute) {
    case "NSFontNameAttribute": return font.name.objCOwnedReturnValue()
    case "NSFontFamilyAttribute": return CTFonts.familyName(font).objCOwnedReturnValue()
    case "NSFontFaceAttribute": return CTFonts.styleName(font).objCOwnedReturnValue()
    case "NSFontVisibleNameAttribute": return CTFonts.fullName(font).objCOwnedReturnValue()
    case "NSFontSizeAttribute": return ObjCRuntime.retain(NSNumber.make(double: Double(font.size)).objcObject)
    case "NSCTFontTraitsAttribute": return CTFontCopyTraits(fontRef)
    case "NSCTFontFormatAttribute": return ObjCRuntime.retain(NSNumber.make(unsignedInt: UInt32(format(font))).objcObject)
    case "NSCTFontVariationAttribute": return CTFontCopyVariation(fontRef)
    case "NSCTFontVariationAxesAttribute": return CTFontCopyVariationAxes(fontRef)
    case "NSCTFontCharacterSetAttribute": return CTFontCopyCharacterSet(fontRef)
    case "NSCTFontFileURLAttribute":
        CTFonts.load()
        guard let face = CoreText.face(font), let path = CTFonts.copyPath?(face) else { return nil }
        defer { ObjCRuntime.release(path) }
        return NSURL.make(fileURLWithPath: String(objCArgument: path)).flatMap { ObjCRuntime.retain($0.objcObject) }
    default: return nil
    }
}

/// The face's table (+1); NULL without it.
@c(_CTFontCopyTable)
public func CTFontCopyTable(_ font: UnsafeMutableRawPointer?, _ tag: UInt32, _ options: UInt32) -> UnsafeMutableRawPointer? {
    CTFonts.load()
    guard let font = CoreText.font(font), let face = CoreText.face(font) else { return nil }
    return CTFonts.copyTable?(face, tag)
}

/// The face's tables' tags (+1), held as they are, not as objects.
@c(_CTFontCopyAvailableTables)
public func CTFontCopyAvailableTables(_ font: UnsafeMutableRawPointer?, _ options: UInt32) -> UnsafeMutableRawPointer? {
    CTFonts.load()
    guard let font = CoreText.font(font), let face = CoreText.face(font), let list = CTFonts.tableTags?(face),
          let arrayCreate = CTFonts.arrayCreate else { return nil }
    defer { ObjCRuntime.release(list) }
    let tags = (NSObject(list).as(NSArray.self)?.elements ?? []).map { UInt(($0.as(NSNumber.self)?.doubleValue() ?? 0)) }
    let values = tags.map { UnsafeRawPointer(bitPattern: $0) }
    return values.withUnsafeBufferPointer { arrayCreate(nil, $0.baseAddress, $0.count, nil) }
}

/// The characters the face's character map has (+1).
@c(_CTFontCopyCharacterSet)
public func CTFontCopyCharacterSet(_ font: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    CTFonts.load()
    guard let font = CoreText.font(font), let create = CTFonts.characterSetCreateMutable, let add = CTFonts.characterSetAddRange,
          let set = create(nil) else { return nil }
    guard let face = CoreText.face(font), let data = CTFonts.characterRanges?(face) else { return set }
    defer { ObjCRuntime.release(data) }
    let object = NSObject(data)
    let count = Int(object.sendFontDataLength()) / 8
    guard count > 0, let bytes = object.sendFontDataBytes() else { return set }
    for index in 0..<count {
        let first = bytes.loadUnaligned(fromByteOffset: index * 8, as: UInt32.self)
        let last = bytes.loadUnaligned(fromByteOffset: index * 8 + 4, as: UInt32.self)
        add(set, PerryCFRange(location: Int(first), length: Int(last - first) + 1))
    }
    return set
}

/// The axes of the face's fvar table (+1); NULL for a face that has none.
@c(_CTFontCopyVariationAxes)
public func CTFontCopyVariationAxes(_ font: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let font = CoreText.font(font), let axes = variationAxes(font), !axes.isEmpty else { return nil }
    let list = axes.map { axis -> NSObject in
        let dictionary = NSMutableDictionary.empty()
        dictionary.set(NSNumber.make(unsignedInt: axis.tag), forKey: "NSCTVariationAxisIdentifier")
        dictionary.set(NSNumber.make(double: axis.minimum), forKey: "NSCTVariationAxisMinimumValue")
        dictionary.set(NSNumber.make(double: axis.maximum), forKey: "NSCTVariationAxisMaximumValue")
        dictionary.set(NSNumber.make(double: axis.defaultValue), forKey: "NSCTVariationAxisDefaultValue")
        dictionary.set(NSNumber.make(unsignedInt: UInt32(axis.flags)), forKey: "NSCTVariationAxisFlags")
        if axis.flags & 1 != 0 { dictionary.set(NSNumber.make(bool: true), forKey: "NSCTVariationAxisHidden") }
        if let name = axis.name { dictionary.set(NSObject(objCReturnValue: name.objCReturnValue()), forKey: "NSCTVariationAxisName") }
        return dictionary
    }
    return ObjCRuntime.retain(NSMutableArray.of(list).objcObject)
}

/// CTFontCopyVariationAxes as it is inside CoreText, which Chromium calls
/// for the axes without their names being localized.
@c(_CTFontCopyVariationAxesInternal)
public func CTFontCopyVariationAxesInternal(_ font: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    CTFontCopyVariationAxes(font)
}

/// The variation the font is drawn at (+1): its optical size, the font's
/// size within the axis's range, for a face that has that axis; NULL for
/// one that has no axes.
@c(_CTFontCopyVariation)
public func CTFontCopyVariation(_ font: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let font = CoreText.font(font), let axes = variationAxes(font), !axes.isEmpty else { return nil }
    let dictionary = NSMutableDictionary.empty()
    var set = false
    for axis in axes where axis.tag == 0x6F70_737A {
        let value = min(max(Double(font.size), axis.minimum), axis.maximum)
        Send.void(dictionary.objcObject, "setObject:forKey:", NSNumber.make(double: value).objcObject,
                  NSNumber.make(unsignedInt: axis.tag).objcObject)
        set = true
    }
    return set ? ObjCRuntime.retain(dictionary.objcObject) : nil
}

private struct VariationAxis {
    var tag: UInt32, minimum: Double, defaultValue: Double, maximum: Double, flags: Int, name: String?
}

/// The fvar table's axes, as OpenType lays them out.
private func variationAxes(_ font: NSFont) -> [VariationAxis]? {
    guard let fvar = CTFonts.table(font, 0x6676_6172), let offset = CTFonts.u16(fvar, 4), let count = CTFonts.u16(fvar, 8),
          let size = CTFonts.u16(fvar, 10) else { return nil }
    return (0..<count).compactMap { index in
        let record = offset + index * size
        guard let tag = CTFonts.u32(fvar, record), let minimum = CTFonts.fixed(fvar, record + 4),
              let defaultValue = CTFonts.fixed(fvar, record + 8), let maximum = CTFonts.fixed(fvar, record + 12),
              let flags = CTFonts.u16(fvar, record + 16), let nameID = CTFonts.u16(fvar, record + 18) else { return nil }
        return VariationAxis(tag: tag, minimum: minimum, defaultValue: defaultValue, maximum: maximum, flags: flags,
                             name: CTFonts.name(font, nameID))
    }
}

/// The font (+1) to draw the range's characters in: the font itself if it
/// has them all, else the font FontConfig has for the first it hasn't, at
/// the font's size.
@DarwinC("_CTFontCreateForString")
public func CTFontCreateForString(_ font: UnsafeMutableRawPointer?, _ string: UnsafeMutableRawPointer?, _ range: PerryCFRange) -> UnsafeMutableRawPointer? {
    guard let fontRef = font, let current = CoreText.font(fontRef) else { return nil }
    guard let string, range.length > 0, let face = CoreText.face(current), let lookup = CoreText.glyphForCharacter else {
        return ObjCRuntime.retain(fontRef)
    }
    let units = Array(String(objCArgument: string).utf16)
    let start = max(0, range.location), end = min(units.count, range.location + range.length)
    guard start < end else { return ObjCRuntime.retain(fontRef) }
    for scalar in String(decoding: units[start..<end], as: UTF16.self).unicodeScalars where lookup(face, scalar.value) == 0 {
        CTFonts.load()
        let family = CTFonts.isSystem(current) ? nil : CTFonts.familyName(current)
        guard let found = CTFonts.fontForCharacter?(family?.objCArgument(), scalar.value) else { break }
        defer { ObjCRuntime.release(found) }
        return NSFont(name: String(objCArgument: found), size: current.size).objCOwnedReturnValue()
    }
    return ObjCRuntime.retain(fontRef)
}

/// The descriptors (+1) of the fonts FontConfig falls back to from the font's.
@c(_CTFontCopyDefaultCascadeListForLanguages)
public func CTFontCopyDefaultCascadeListForLanguages(_ font: UnsafeMutableRawPointer?, _ languages: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    CTFonts.load()
    guard let font = CoreText.font(font) else { return nil }
    let family = CTFonts.isSystem(font) ? nil : CTFonts.familyName(font)
    guard let list = CTFonts.fallbacks?(family?.objCArgument()) else { return ObjCRuntime.retain(NSMutableArray.empty().objcObject) }
    defer { ObjCRuntime.release(list) }
    let names = (NSObject(list).as(NSArray.self)?.elements ?? []).map(\.stringValue)
    return ObjCRuntime.retain(NSMutableArray.of(names.prefix(32).map { CTFonts.descriptor(named: $0) }).objcObject)
}

// MARK: - Descriptors

@c(_CTFontDescriptorCreateCopyWithAttributes)
public func CTFontDescriptorCreateCopyWithAttributes(_ descriptor: UnsafeMutableRawPointer?, _ attributes: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    let merged = NSMutableDictionary.empty()
    for source in [CTFontDescriptor.descriptor(descriptor)?.attributes, attributes.map(NSObject.init)?.as(NSDictionary.self)] {
        guard let source else { continue }
        _ = Send.object(merged.objcObject, "addEntriesFromDictionary:", source.objcObject)
    }
    return CTFontDescriptor.make(merged.objcObject).objCOwnedReturnValue()
}

/// A copy (+1) of the descriptor with the axis set in its variation
/// (NSCTFontVariationAttribute). Perry draws a face at its default
/// instance, so the value is kept but doesn't change the glyphs.
@DarwinC("_CTFontDescriptorCreateCopyWithVariation")
public func CTFontDescriptorCreateCopyWithVariation(_ descriptor: UnsafeMutableRawPointer?, _ identifier: UnsafeMutableRawPointer?,
                                                    _ value: CGFloat) -> UnsafeMutableRawPointer? {
    let source = CTFontDescriptor.descriptor(descriptor)?.attributes
    let merged = NSMutableDictionary.empty(), variation = NSMutableDictionary.empty()
    if let source { _ = Send.object(merged.objcObject, "addEntriesFromDictionary:", source.objcObject) }
    if let existing = source?.object(forKey: "NSCTFontVariationAttribute")?.as(NSDictionary.self) {
        _ = Send.object(variation.objcObject, "addEntriesFromDictionary:", existing.objcObject)
    }
    if let identifier {
        Send.void(variation.objcObject, "setObject:forKey:", NSNumber.make(double: Double(value)).objcObject,
                  NSObject(objCArgument: identifier).objcObject)
    }
    merged.set(variation, forKey: "NSCTFontVariationAttribute")
    return CTFontDescriptor.make(merged.objcObject).objCOwnedReturnValue()
}

/// The attribute (+1), which is English's.
@c(_CTFontDescriptorCopyLocalizedAttribute)
public func CTFontDescriptorCopyLocalizedAttribute(_ descriptor: UnsafeMutableRawPointer?, _ attribute: UnsafeMutableRawPointer?,
                                                   _ language: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> UnsafeMutableRawPointer? {
    guard let value = CTFontDescriptorCopyAttribute(descriptor, attribute) else { return nil }
    language?.pointee = "en".objCOwnedReturnValue()
    return value
}

@c(_CTFontDescriptorIsSystemUIFont)
public func CTFontDescriptorIsSystemUIFont(_ descriptor: UnsafeMutableRawPointer?) -> Bool {
    guard let descriptor = CTFontDescriptor.descriptor(descriptor) else { return false }
    return descriptor.name?.hasPrefix(".") == true || descriptor.family?.hasPrefix(".") == true
}

/// The descriptors (+1) of the faces the descriptor matches; NULL for none.
@c(_CTFontDescriptorCreateMatchingFontDescriptors)
public func CTFontDescriptorCreateMatchingFontDescriptors(_ descriptor: UnsafeMutableRawPointer?, _ mandatory: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let descriptor = CTFontDescriptor.descriptor(descriptor) else { return nil }
    return CTFonts.array(of: CTFonts.matches(descriptor))
}

// MARK: - Collections

/// A font collection: the descriptors it was made with, every face's for
/// the fonts available.
@ObjCClass("PerryCTFontCollection")
final class CTFontCollection: NSObject {
    var descriptors: [CTFontDescriptor] = []
    var everything = false

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("_cfTypeID") func cfTypeID() -> UInt { 0x50_0A }
    @ObjCMethod("copyWithZone:") func copy(zone: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer { ObjCRuntime.retain(objcObject)! }

    /// The faces its descriptors match, each once.
    var names: [String] {
        if everything { return CTFonts.catalog.map(\.postScriptName) }
        var seen: Set<String> = []
        return descriptors.flatMap { CTFonts.matches($0) }.filter { seen.insert($0).inserted }
    }
}

@c(_CTFontCollectionGetTypeID) public func CTFontCollectionGetTypeID() -> UInt { 0x50_0A }

@c(_CTFontCollectionCreateFromAvailableFonts)
public func CTFontCollectionCreateFromAvailableFonts(_ options: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    let collection = CTFontCollection()
    collection.everything = true
    return collection.objCOwnedReturnValue()
}

@c(_CTFontCollectionCreateWithFontDescriptors)
public func CTFontCollectionCreateWithFontDescriptors(_ descriptors: UnsafeMutableRawPointer?, _ options: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    let collection = CTFontCollection()
    collection.descriptors = (descriptors.map(NSObject.init)?.as(NSArray.self)?.elements ?? []).compactMap { $0.as(CTFontDescriptor.self) }
    return collection.objCOwnedReturnValue()
}

@c(_CTFontCollectionCreateMatchingFontDescriptors)
public func CTFontCollectionCreateMatchingFontDescriptors(_ collection: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let collection = collection.flatMap({ NSObject(objCArgument: $0).as(CTFontCollection.self) }) else { return nil }
    return CTFonts.array(of: collection.names)
}

/// The collection's faces of one family (+1); NULL when it has none.
@c(_CTFontCollectionCreateMatchingFontDescriptorsForFamily)
public func CTFontCollectionCreateMatchingFontDescriptorsForFamily(_ collection: UnsafeMutableRawPointer?, _ family: UnsafeMutableRawPointer?,
                                                                   _ options: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let collection = collection.flatMap({ NSObject(objCArgument: $0).as(CTFontCollection.self) }), let family else { return nil }
    let name = String(objCArgument: family)
    let members = Set(CTFonts.catalog.filter { $0.family.caseInsensitiveCompare(name) == .orderedSame }.map(\.postScriptName))
    return CTFonts.array(of: collection.names.filter(members.contains))
}

// MARK: - Font manager

/// The families of the fonts there are (+1), sorted.
@c(_CTFontManagerCopyAvailableFontFamilyNames)
public func CTFontManagerCopyAvailableFontFamilyNames() -> UnsafeMutableRawPointer? {
    let families = Set(CTFonts.catalog.map(\.family)).sorted { $0.lowercased() < $1.lowercased() }
    let names = families.map { NSObject(objCReturnValue: $0.objCReturnValue()) }
    return ObjCRuntime.retain(NSMutableArray.of(names).objcObject)
}

/// A descriptor (+1) of the font in the data, which is registered so
/// fonts of its name are drawn in it; NULL when the data isn't a font.
@c(_CTFontManagerCreateFontDescriptorFromData)
public func CTFontManagerCreateFontDescriptorFromData(_ data: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    CTFonts.load()
    guard let data, let provider = CTFonts.dataProviderCreateWithCFData?(data) else { return nil }
    defer { ObjCRuntime.release(provider) }
    guard let face = CTFonts.fontCreateWithDataProvider?(provider) else { return nil }
    defer { ObjCRuntime.release(face) }
    _ = CTFonts.register?(face)
    CTFonts.invalidate()
    guard let name = CTFonts.copyPostScriptName?(face) else { return nil }
    defer { ObjCRuntime.release(name) }
    return CTFonts.descriptor(named: String(objCArgument: name)).objCOwnedReturnValue()
}

@ObjCConstants
enum CoreTextFontConstants {
    static let kCTFontNameAttribute = "NSFontNameAttribute"
    static let kCTFontDisplayNameAttribute = "NSFontVisibleNameAttribute"
    static let kCTFontFamilyNameAttribute = "NSFontFamilyAttribute"
    static let kCTFontStyleNameAttribute = "NSFontFaceAttribute"
    static let kCTFontSizeAttribute = "NSFontSizeAttribute"
    static let kCTFontTraitsAttribute = "NSCTFontTraitsAttribute"
    static let kCTFontURLAttribute = "NSCTFontFileURLAttribute"
    static let kCTFontFormatAttribute = "NSCTFontFormatAttribute"
    static let kCTFontVariationAttribute = "NSCTFontVariationAttribute"
    static let kCTFontVariationAxesAttribute = "NSCTFontVariationAxesAttribute"
    static let kCTFontCascadeListAttribute = "NSCTFontCascadeListAttribute"
    static let kCTFontCharacterSetAttribute = "NSCTFontCharacterSetAttribute"
    static let kCTFontLanguagesAttribute = "NSCTFontLanguagesAttribute"
    static let kCTFontMatrixAttribute = "NSCTFontMatrixAttribute"
    static let kCTFontFeaturesAttribute = "NSCTFontFeaturesAttribute"
    static let kCTFontFeatureSettingsAttribute = "NSCTFontFeatureSettingsAttribute"
    static let kCTFontFixedAdvanceAttribute = "NSCTFontFixedAdvanceAttribute"
    static let kCTFontOrientationAttribute = "NSCTFontOrientationAttribute"
    static let kCTFontEnabledAttribute = "NSCTFontEnabledAttribute"
    static let kCTFontPriorityAttribute = "NSCTFontPriorityAttribute"
    static let kCTFontRegistrationScopeAttribute = "NSCTFontRegistrationScopeAttribute"
    static let kCTFontDownloadableAttribute = "NSCTFontDownloadableAttribute"
    static let kCTFontOpticalSizeAttribute = "NSCTFontOpticalSizeAttribute"
    static let kCTFontBaselineAdjustAttribute = "NSCTFontBaselineAdjustAttribute"
    static let kCTFontMacintoshEncodingsAttribute = "NSCTFontMacintoshEncodingsAttribute"

    static let kCTFontSymbolicTrait = "NSCTFontSymbolicTrait"
    static let kCTFontWeightTrait = "NSCTFontWeightTrait"
    static let kCTFontWidthTrait = "NSCTFontProportionTrait"
    static let kCTFontSlantTrait = "NSCTFontSlantTrait"

    static let kCTFontCopyrightNameKey = "CTFontCopyrightName"
    static let kCTFontFamilyNameKey = "CTFontFamilyName"
    static let kCTFontSubFamilyNameKey = "CTFontSubFamilyName"
    static let kCTFontStyleNameKey = "CTFontSubFamilyName"
    static let kCTFontUniqueNameKey = "CTFontUniqueName"
    static let kCTFontFullNameKey = "CTFontFullName"
    static let kCTFontVersionNameKey = "CTFontVersionName"
    static let kCTFontPostScriptNameKey = "CTFontPostScriptName"
    static let kCTFontTrademarkNameKey = "CTFontTrademarkName"
    static let kCTFontManufacturerNameKey = "CTFontManufacturerName"
    static let kCTFontDesignerNameKey = "CTFontDesignerName"
    static let kCTFontDescriptionNameKey = "CTFontDescriptionName"
    static let kCTFontVendorURLNameKey = "CTFontVendorURLName"
    static let kCTFontDesignerURLNameKey = "CTFontDesignerURLName"
    static let kCTFontLicenseNameKey = "CTFontLicenseNameName"
    static let kCTFontLicenseURLNameKey = "CTFontLicenseURLName"
    static let kCTFontSampleTextNameKey = "CTFontSampleTextName"
    static let kCTFontPostScriptCIDNameKey = "CTFontPostScriptCIDName"

    static let kCTFontVariationAxisIdentifierKey = "NSCTVariationAxisIdentifier"
    static let kCTFontVariationAxisMinimumValueKey = "NSCTVariationAxisMinimumValue"
    static let kCTFontVariationAxisMaximumValueKey = "NSCTVariationAxisMaximumValue"
    static let kCTFontVariationAxisDefaultValueKey = "NSCTVariationAxisDefaultValue"
    static let kCTFontVariationAxisNameKey = "NSCTVariationAxisName"
    static let kCTFontVariationAxisHiddenKey = "NSCTVariationAxisHidden"

    static let kCTFontCollectionRemoveDuplicatesOption = "NSCTFontCollectionRemoveDuplicatesOption"
    static let kCTFontManagerRegisteredFontsChangedNotification = "CTFontManagerFontChangedNotification"
    static let kCTFontManagerErrorDomain = "com.apple.CoreText.CTFontManagerErrorDomain"
    static let kCTFontManagerErrorFontURLsKey = "CTFontManagerErrorFontURLs"
}

// Registrations live for the duration of the process.
@c(_CTFontManagerRegisterFontsForURL)
public func CTFontManagerRegisterFontsForURL(_ url: UnsafeMutableRawPointer?, _ scope: UInt32,
                                             _ error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Bool {
    error?.pointee = nil
    CTFonts.load()
    guard let url, let provider = CTFonts.dataProviderCreateWithURL?(url) else { return false }
    defer { ObjCRuntime.release(provider) }
    guard let face = CTFonts.fontCreateWithDataProvider?(provider) else { return false }
    defer { ObjCRuntime.release(face) }
    guard CTFonts.register?(face) == true else { return false }
    CTFonts.invalidate()
    return true
}

#if arch(x86_64) || arch(arm64)
// Keep ATS references stable across changes to the CoreText catalog.
// The Font Manager and CGFontCreateWithPlatformFont use the same IDs.
private enum ATSFaces {
    static let lock = RecursiveLock()
    nonisolated(unsafe) static var names: [String] = []

    static func register(_ name: String) -> UInt32 {
        lock.withLock {
            if let index = names.firstIndex(of: name) { return UInt32(index + 1) }
            names.append(name)
            return UInt32(names.count)
        }
    }

    static func name(_ id: UInt32) -> String? {
        lock.withLock { id > 0 && Int(id) <= names.count ? names[Int(id) - 1] : nil }
    }
}

@c(_ATSFontFindFromPostScriptName)
public func ATSFontFindFromPostScriptName(_ name: UnsafeMutableRawPointer?, _ options: UInt32) -> UInt32 {
    guard let name else { return 0 }
    let requested = String(objCArgument: name)
    guard let face = CTFonts.catalog.first(where: { $0.postScriptName == requested }) else { return 0 }
    return ATSFaces.register(face.postScriptName)
}

@c(_ATSFontFindFromName)
public func ATSFontFindFromName(_ name: UnsafeMutableRawPointer?, _ options: UInt32) -> UInt32 {
    guard let name, let face = CTFonts.entry(named: String(objCArgument: name)) else { return 0 }
    return ATSFaces.register(face.postScriptName)
}

@c(_FMGetFontFromATSFontRef)
public func FMGetFontFromATSFontRef(_ font: UInt32) -> UInt32 { ATSFaces.name(font) != nil ? font : 0 }

@c(perry_ats_font_postscript_name)
public func atsFontPostScriptName(_ font: UInt32, _ buffer: UnsafeMutablePointer<CChar>?, _ capacity: Int) -> Bool {
    guard let buffer, let name = ATSFaces.name(font), name.utf8.count < capacity else { return false }
    name.withCString { buffer.update(from: $0, count: name.utf8.count + 1) }
    return true
}
#endif
