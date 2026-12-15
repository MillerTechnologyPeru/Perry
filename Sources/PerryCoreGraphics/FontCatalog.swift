import CFontConfig
import CCairo
import CFreeType
import Glibc
import PerryObjCInterop

// The fonts FontConfig has, for CoreText's font collections, descriptors
// and fallback: each face's names, file, weight, slant, width and spacing;
// the face that has a character, preferring a family; and the faces
// FontConfig would fall back to from a family, in its order. And what a
// CGFont's file has: its tables' tags, the characters its character map
// covers, and its path.

enum FontCatalog {
    /// A pattern's string value, or nil.
    static func string(_ pattern: OpaquePointer?, _ object: String) -> String? {
        var value: UnsafeMutablePointer<FcChar8>?
        guard FcPatternGetString(pattern, object, 0, &value) == FcResultMatch, let value else { return nil }
        return String(cString: value)
    }

    static func integer(_ pattern: OpaquePointer?, _ object: String) -> Int? {
        var value: Int32 = 0
        guard FcPatternGetInteger(pattern, object, 0, &value) == FcResultMatch else { return nil }
        return Int(value)
    }

    static func double(_ pattern: OpaquePointer?, _ object: String) -> Double? {
        var value = 0.0
        if FcPatternGetDouble(pattern, object, 0, &value) == FcResultMatch { return value }
        return integer(pattern, object).map(Double.init)
    }

    /// A face's PostScript name: FontConfig's, else its full name's.
    static func postScriptName(_ pattern: OpaquePointer?) -> String? {
        string(pattern, "postscriptname") ?? string(pattern, "fullname")
    }

    /// The faces FontConfig sorts for a pattern of a family (none: the
    /// default) and a character, best first: each one's PostScript name and
    /// family, and whether it has the character.
    static func sorted(family: String?, character: UInt32?) -> [(name: String, family: String, covers: Bool)] {
        let characters = character.map { [$0] } ?? []
        guard let pattern = FcPatternCreate() else { return [] }
        defer { FcPatternDestroy(pattern) }
        if let family { _ = FcPatternAddString(pattern, "family", family) }
        if !characters.isEmpty, let set = FcCharSetCreate() {
            for character in characters { _ = FcCharSetAddChar(set, character) }
            _ = FcPatternAddCharSet(pattern, "charset", set)
            FcCharSetDestroy(set)
        }
        _ = FcConfigSubstitute(nil, pattern, FcMatchPattern)
        FcDefaultSubstitute(pattern)
        var result = FcResultMatch
        guard let fonts = FcFontSort(nil, pattern, FcTrue, nil, &result) else { return [] }
        defer { FcFontSetDestroy(fonts) }
        let set = fonts.pointee
        return (0..<Int(set.nfont)).compactMap { index in
            guard let face = set.fonts[index], let name = postScriptName(face), let faceFamily = string(face, "family") else { return nil }
            return (name, faceFamily, character.map { hasCharacter(face, $0) } ?? true)
        }
    }

    static func hasCharacter(_ pattern: OpaquePointer?, _ character: UInt32) -> Bool {
        var set: OpaquePointer?
        guard FcPatternGetCharSet(pattern, "charset", 0, &set) == FcResultMatch else { return false }
        return FcCharSetHasChar(set, character) != 0
    }
}

/// Every face FontConfig has (+1): an array of dictionaries of its
/// "PostScriptName", "Family", "Style", "FullName", "File", "Index",
/// "Weight", "Slant", "Width" and "Spacing", FontConfig's values.
@c(_perry_fontconfig_copy_fonts)
public func perryFontConfigCopyFonts() -> Ref? {
    guard let pattern = FcPatternCreate(), let objects = FcObjectSetCreate() else { return nil }
    defer {
        FcPatternDestroy(pattern)
        FcObjectSetDestroy(objects)
    }
    for object in ["family", "style", "fullname", "postscriptname", "file", "index", "weight", "slant", "width", "spacing"] {
        _ = FcObjectSetAdd(objects, object)
    }
    guard let list = FcFontList(nil, pattern, objects) else { return nil }
    defer { FcFontSetDestroy(list) }
    var fonts: [NSObject] = []
    for index in 0..<Int(list.pointee.nfont) {
        guard let face = list.pointee.fonts[index], let name = FontCatalog.postScriptName(face),
              let family = FontCatalog.string(face, "family") else { continue }
        var entries: [(String, NSObject)] = [("PostScriptName", .string(name)), ("Family", .string(family))]
        if let style = FontCatalog.string(face, "style") { entries.append(("Style", .string(style))) }
        if let full = FontCatalog.string(face, "fullname") { entries.append(("FullName", .string(full))) }
        if let file = FontCatalog.string(face, "file") { entries.append(("File", .string(file))) }
        entries.append(("Index", .number(FontCatalog.integer(face, "index") ?? 0)))
        entries.append(("Weight", .number(FontCatalog.double(face, "weight") ?? 80)))
        entries.append(("Slant", .number(FontCatalog.integer(face, "slant") ?? 0)))
        entries.append(("Width", .number(FontCatalog.integer(face, "width") ?? 100)))
        entries.append(("Spacing", .number(FontCatalog.integer(face, "spacing") ?? 0)))
        fonts.append(NSMutableDictionary.of(entries))
    }
    return NSMutableArray.of(fonts).objCOwnedReturnValue()
}

/// The PostScript name (+1) of the face that has the character, the
/// family's if it has it; nil when none has it.
@c(_perry_fontconfig_copy_font_for_character)
public func perryFontConfigCopyFontForCharacter(_ family: Ref?, _ character: UInt32) -> Ref? {
    let family = family.map { String(objCArgument: $0) }
    return FontCatalog.sorted(family: family, character: character).first { $0.covers }?.name.objCOwnedReturnValue()
}

/// The PostScript names (+1) of the faces FontConfig falls back to from the
/// family, best first, one a family, the family's own left out.
@c(_perry_fontconfig_copy_fallbacks)
public func perryFontConfigCopyFallbacks(_ family: Ref?) -> Ref? {
    let family = family.map { String(objCArgument: $0) }
    var families: Set<String> = family.map { [$0.lowercased()] } ?? []
    var names: [NSObject] = []
    for face in FontCatalog.sorted(family: family, character: nil) where families.insert(face.family.lowercased()).inserted {
        names.append(.string(face.name))
    }
    return NSMutableArray.of(names).objCOwnedReturnValue()
}

/// The tags of the font file's tables (+1), as 32-bit numbers in the
/// file's order; nil without a file.
@c(_perry_cgfont_copy_table_tags)
public func perryCGFontCopyTableTags(_ font: Ref?) -> Ref? {
    guard let tags = Fonts.state(font)?.tags() else { return nil }
    return NSMutableArray.of(tags.map { NSObject.number(Int($0)) }).objCOwnedReturnValue()
}

/// The ranges of the characters the font's character map has (+1), as
/// pairs of 32-bit numbers, first and last, one after another.
@c(_perry_cgfont_copy_character_ranges)
public func perryCGFontCopyCharacterRanges(_ font: Ref?) -> Ref? {
    guard let state = Fonts.state(font) else { return nil }
    let ranges: [UInt32] = state.scaled.withUnsafePointer { scaledFont in
        guard let face = cairo_ft_scaled_font_lock_face(scaledFont) else { return [] }
        defer { cairo_ft_scaled_font_unlock_face(scaledFont) }
        var ranges: [UInt32] = []
        var index: FT_UInt = 0
        var character = FT_Get_First_Char(face, &index)
        while index != 0 {
            let scalar = UInt32(character)
            if let last = ranges.last, last &+ 1 == scalar {
                ranges[ranges.count - 1] = scalar
            } else {
                ranges += [scalar, scalar]
            }
            character = FT_Get_Next_Char(face, character, &index)
        }
        return ranges
    }
    let bytes = ranges.withUnsafeBytes { Array($0) }
    return NSData.of(bytes).objCOwnedReturnValue()
}

/// The path of the font's file (+1); nil without one.
@c(_perry_cgfont_copy_path)
public func perryCGFontCopyPath(_ font: Ref?) -> Ref? {
    Fonts.state(font)?.font.file.flatMap { $0.path.objCOwnedReturnValue() }
}

/// Where the font's face is (+1), for opening the same one again: its
/// file's path, its index in the file, and a variable font's axes as it is
/// drawn, such as "wght=700,opsz=14"; nil without a file.
@c(_perry_cgfont_copy_location)
public func perryCGFontCopyLocation(_ font: Ref?) -> Ref? {
    guard let state = Fonts.state(font), let file = state.font.file else { return nil }
    let axes = state.axes().map { "\($0.tag)=\($0.value)" }.joined(separator: ",")
    return NSMutableArray.of([.string(file.path), .number(file.index), .string(axes)]).objCOwnedReturnValue()
}

extension FontState {
    /// A variable font's axes and their values in the face it is drawn in.
    func axes() -> [(tag: String, value: Double)] {
        scaled.withUnsafePointer { scaledFont in
            guard let face = cairo_ft_scaled_font_lock_face(scaledFont) else { return [] }
            defer { cairo_ft_scaled_font_unlock_face(scaledFont) }
            var variable: UnsafeMutablePointer<FT_MM_Var>?
            guard FT_Get_MM_Var(face, &variable) == 0, let variable else { return [] }
            defer { _ = FT_Done_MM_Var(face.pointee.glyph.pointee.library, variable) }
            let count = Int(variable.pointee.num_axis)
            var values = [FT_Fixed](repeating: 0, count: count)
            guard FT_Get_Var_Design_Coordinates(face, FT_UInt(count), &values) == 0 else { return [] }
            return (0..<count).map { index in
                let tag = UInt32(truncatingIfNeeded: variable.pointee.axis[index].tag)
                let letters = [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: tag >> $0) }
                return (String(decoding: letters, as: UTF8.self), Double(values[index]) / 65536)
            }
        }
    }

    /// The tags of the font file's tables, from its table directory.
    func tags() -> [UInt32]? {
        guard let bytes else { return nil }
        func word(_ offset: Int) -> UInt32? {
            guard offset >= 0, offset + 4 <= bytes.count else { return nil }
            return UInt32(bytes[offset]) << 24 | UInt32(bytes[offset + 1]) << 16 | UInt32(bytes[offset + 2]) << 8 | UInt32(bytes[offset + 3])
        }
        var directory = 0
        if word(0) == 0x7474_6366 {
            guard let offset = word(12 + 4 * (font.file?.index ?? 0)) else { return nil }
            directory = Int(offset)
        }
        guard directory + 6 <= bytes.count else { return nil }
        let count = Int(bytes[directory + 4]) << 8 | Int(bytes[directory + 5])
        return (0..<count).compactMap { word(directory + 12 + $0 * 16) }
    }
}
