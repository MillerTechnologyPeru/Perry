import CFontConfig
import CPerryGeometry
import Glibc
import PerryObjCInterop
import SilicaCairo

// Faces of font files by the names Core Text gives them: those of the fonts
// FontConfig has, of files that are used without being registered (a
// CGFont's data), and of variable fonts at any place on their axes, whose
// names say where ("Name-Regular_Heavy" for an instance of a name, else
// "Name-Regular_wght28A0000_TEST", each axis with its value as 16.16 in hex
// when it isn't its default). And the files an app registers.

enum FontFiles {
    /// A face: where it is, what it is called, and FontConfig's measures.
    struct Face {
        var name: String
        var family: String
        var style: String
        var fullName: String
        var path: String
        /// In its file, without the number of an instance.
        var index: Int
        /// Where on a variable font's axes.
        var variations: [String: Double] = [:]
        var weight = 80.0, slant = 0, width = 100, spacing = 0

        var dictionary: NSObject {
            NSMutableDictionary.of([
                ("PostScriptName", .string(name)), ("Family", .string(family)), ("Style", .string(style)),
                ("FullName", .string(fullName)), ("File", .string(path)), ("Index", .number(index)), ("Weight", .number(weight)),
                ("Slant", .number(slant)), ("Width", .number(width)), ("Spacing", .number(spacing)),
                ("Instance", .number(variations.isEmpty ? 0 : 1)),
            ])
        }
    }

    private static let lock = Lock()
    nonisolated(unsafe) private static var listed: (faces: [Face], byName: [String: Int])?
    /// Faces used without being registered, by names that find them.
    nonisolated(unsafe) private static var unregistered: [String: Face] = [:]
    nonisolated(unsafe) private static var aliases = 0
    nonisolated(unsafe) private static var variable: [String: VariableFont?] = [:]
    /// Counts the changes to the fonts there are.
    nonisolated(unsafe) private(set) static var generation = 0

    /// The faces of the fonts FontConfig has.
    static var faces: [Face] { list().faces }

    private static func list() -> (faces: [Face], byName: [String: Int]) {
        lock.withLock {
            if let listed { return listed }
            var found: [Face] = []
            if let pattern = FcPatternCreate(), let objects = FcObjectSetCreate() {
                defer {
                    FcPatternDestroy(pattern)
                    FcObjectSetDestroy(objects)
                }
                for object in ["family", "style", "fullname", "postscriptname", "file", "index", "weight", "slant", "width", "spacing"] {
                    _ = FcObjectSetAdd(objects, object)
                }
                if let set = FcFontList(nil, pattern, objects) {
                    defer { FcFontSetDestroy(set) }
                    found = faces(of: set)
                }
            }
            var byName: [String: Int] = [:]
            // A PostScript name finds its own face before another's full name.
            for (index, face) in found.enumerated() where byName[face.name.lowercased()] == nil { byName[face.name.lowercased()] = index }
            for (index, face) in found.enumerated() where byName[face.fullName.lowercased()] == nil { byName[face.fullName.lowercased()] = index }
            listed = (found, byName)
            return (found, byName)
        }
    }

    private static func faces(of set: UnsafeMutablePointer<FcFontSet>) -> [Face] {
        (0..<Int(set.pointee.nfont)).compactMap { index in set.pointee.fonts[index].flatMap(face) }
    }

    /// The face of one of FontConfig's patterns; nil for a variable font as a
    /// whole, whose default and named instances have their own.
    static func face(_ pattern: OpaquePointer) -> Face? {
        guard let name = FontCatalog.postScriptName(pattern), let family = FontCatalog.string(pattern, "family"),
              let path = FontCatalog.string(pattern, "file") else { return nil }
        let index = FontCatalog.integer(pattern, "index") ?? 0
        let style = FontCatalog.string(pattern, "style") ?? "Regular"
        var face = Face(name: name, family: family, style: style, fullName: FontCatalog.string(pattern, "fullname") ?? family + " " + style,
                        path: path, index: index & 0xFFFF)
        (face.weight, face.slant) = (FontCatalog.double(pattern, "weight") ?? 80, FontCatalog.integer(pattern, "slant") ?? 0)
        (face.width, face.spacing) = (Int(FontCatalog.double(pattern, "width") ?? 100), FontCatalog.integer(pattern, "spacing") ?? 0)
        // A named instance: its number from 1 is in the index's upper half.
        let instance = index >> 16
        if instance > 0 {
            guard let font = variableFont(path, face.index), font.instances.indices.contains(instance - 1) else { return face }
            let values = font.instances[instance - 1].values
            // The default's own name is the font's.
            guard !values.allSatisfy({ tag, value in font.axes.first { $0.tag == tag }?.defaultValue == value }) else { return nil }
            (face.name, face.variations) = (font.name(at: values), values)
        }
        return face
    }

    /// The name that finds a pattern's face.
    static func name(of pattern: OpaquePointer) -> String? { face(pattern)?.name ?? FontCatalog.postScriptName(pattern) }

    /// The faces of a font file, whether or not it is registered: none if
    /// it isn't a font.
    static func faces(at path: String) -> [Face] {
        guard let set = FcFontSetCreate() else { return [] }
        defer { FcFontSetDestroy(set) }
        var count: Int32 = 0
        _ = path.withCString { path in
            path.withMemoryRebound(to: FcChar8.self, capacity: 1) { FcFreeTypeQueryAll($0, UInt32.max, nil, &count, set) }
        }
        var seen: Set<String> = []
        return faces(of: set).filter { seen.insert($0.name).inserted }
    }

    // MARK: Names

    /// The face a name finds: a font's PostScript or full name, or a
    /// variable font's at some place on its axes.
    static func face(named name: String) -> Face? {
        func known(_ name: String) -> Face? {
            let (faces, byName) = list()
            return byName[name.lowercased()].map { faces[$0] } ?? lock.withLock { unregistered[name] }
        }
        if let face = known(name) { return face }
        // The font's own name ends before one of the underscores.
        for index in name.indices.reversed() where name[index] == "_" && index > name.startIndex {
            guard let base = known(String(name[..<index])), let font = variableFont(base.path, base.index),
                  let values = font.values(String(name[name.index(after: index)...])) else { continue }
            var face = base
            (face.name, face.variations) = (name, values)
            return face
        }
        return nil
    }

    /// A name CGFontCreateWithFontName and CGContextSelectFont find exactly
    /// this face by: its own unless another font has it, else one made up.
    static func drawingName(of face: Face) -> String {
        func isSame(_ other: Face) -> Bool { other.path == face.path && other.index == face.index }
        // A variable font is found by its default's name, wherever it is drawn on its axes.
        let font = variableFont(face.path, face.index)
        let base = font?.postScriptName ?? face.name
        let place = String(face.name.dropFirst(face.name.hasPrefix(base) ? base.count : 0))
        if let known = self.face(named: base), isSame(known) { return face.name }
        var plain = face
        (plain.name, plain.variations) = (base, [:])
        return lock.withLock {
            if let (name, _) = unregistered.first(where: { isSame($0.value) }) { return font == nil ? name : name + place }
            var name = base
            if self.face(named: base) != nil {
                aliases += 1
                name = "\(base)@\(aliases)"
            }
            unregistered[name] = plain
            return font == nil ? name : name + place
        }
    }

    /// What a variable font has beyond its default; nil for another font.
    static func variableFont(_ path: String, _ index: Int) -> VariableFont? {
        lock.withLock {
            let key = "\(path)#\(index)"
            if let known = variable[key] { return known }
            let font = VariableFont(path: path, index: index)
            variable[key] = .some(font)
            return font
        }
    }

    // MARK: Registering

    /// The files an app has registered, in order.
    nonisolated(unsafe) private(set) static var registered: [String] = []
    /// What else has been added to the system's fonts.
    nonisolated(unsafe) private static var added: [(path: String, isDirectory: Bool)] = []

    /// Adds a font file, or a directory of them, for good.
    static func add(_ path: String, isDirectory: Bool) {
        lock.withLock { added.append((path, isDirectory)) }
        addToFontConfig(path, isDirectory: isDirectory)
        changed()
    }

    private static func addToFontConfig(_ path: String, isDirectory: Bool) {
        path.withCString { path in
            path.withMemoryRebound(to: FcChar8.self, capacity: 1) { path in
                _ = isDirectory ? FcConfigAppFontAddDir(nil, path) : FcConfigAppFontAddFile(nil, path)
            }
        }
    }

    /// Registers or unregisters a font file: 0, or CTFontManagerError's
    /// file not found, unrecognized format, already registered or not
    /// registered.
    static func setRegistered(_ path: String, _ isRegistered: Bool) -> Int32 {
        if !isRegistered {
            return lock.withLock {
                guard let index = registered.firstIndex(of: path) else { return 201 }
                registered.remove(at: index)
                // FontConfig takes away all of an app's fonts or none.
                FcConfigAppFontClear(nil)
                for (path, isDirectory) in added { addToFontConfig(path, isDirectory: isDirectory) }
                for path in registered { addToFontConfig(path, isDirectory: false) }
                changed()
                return 0
            }
        }
        guard access(path, R_OK) == 0 else { return 101 }
        guard !lock.withLock({ registered.contains(path) }) else { return 105 }
        guard !faces(at: path).isEmpty else { return 103 }
        lock.withLock { registered.append(path) }
        addToFontConfig(path, isDirectory: false)
        changed()
        return 0
    }

    private static func changed() {
        lock.withLock {
            listed = nil
            generation += 1
        }
        Fonts.forgetNames()
    }

    /// Writes a font's bytes to a file of its own; nil if that fails.
    static func write(_ bytes: [UInt8]) -> String? {
        mkdir(Fonts.directory, 0o755)
        var template = Array((Fonts.directory + "/perry-font-XXXXXX").utf8CString)
        let file = mkstemp(&template)
        guard file >= 0 else { return nil }
        let path = String(cString: template)
        let written = bytes.withUnsafeBytes { Glibc.write(file, $0.baseAddress, $0.count) }
        close(file)
        guard written == bytes.count else {
            unlink(path)
            return nil
        }
        return path
    }
}

/// A variable font's axes and named instances, from its fvar table.
struct VariableFont {
    struct Axis {
        var tag: String
        var name: String?
        var minimum: Double
        var defaultValue: Double
        var maximum: Double
    }

    struct Instance {
        var name: String?
        var postScriptName: String?
        var values: [String: Double]
    }

    var postScriptName: String
    var axes: [Axis] = []
    var instances: [Instance] = []

    init?(path: String, index: Int) {
        guard let fvar = VariableFont.table(0x6676_6172, path, index), let names = VariableFont.table(0x6E61_6D65, path, index) else { return nil }
        func u16(_ offset: Int) -> Int { offset + 2 <= fvar.count ? Int(fvar[offset]) << 8 | Int(fvar[offset + 1]) : 0 }
        func fixed(_ offset: Int) -> Double { Double(Int32(truncatingIfNeeded: u16(offset) << 16 | u16(offset + 2))) / 65536 }
        guard let postScriptName = VariableFont.name(6, in: names) else { return nil }
        self.postScriptName = postScriptName
        let start = u16(4), axisSize = u16(10), count = u16(8)
        guard count > 0, axisSize >= 20, start + count * axisSize <= fvar.count else { return nil }
        for index in 0..<count {
            let record = start + index * axisSize
            axes.append(Axis(tag: String(decoding: fvar[record..<record + 4], as: UTF8.self), name: VariableFont.name(u16(record + 18), in: names),
                             minimum: fixed(record + 4), defaultValue: fixed(record + 8), maximum: fixed(record + 12)))
        }
        let instanceSize = u16(14)
        for index in 0..<u16(12) {
            let record = start + count * axisSize + index * instanceSize
            guard instanceSize >= 4 + count * 4, record + instanceSize <= fvar.count else { break }
            var values: [String: Double] = [:]
            for (index, axis) in axes.enumerated() { values[axis.tag] = fixed(record + 4 + index * 4) }
            let named = instanceSize >= 6 + count * 4 ? u16(record + 4 + count * 4) : 0xFFFF
            instances.append(Instance(name: VariableFont.name(u16(record), in: names),
                                      postScriptName: named == 0xFFFF ? nil : VariableFont.name(named, in: names), values: values))
        }
    }

    /// The PostScript name at a place on the axes, those left out at their
    /// defaults.
    func name(at values: [String: Double]) -> String {
        let place = axes.map { values[$0.tag] ?? $0.defaultValue }
        if zip(axes, place).allSatisfy({ $0.defaultValue == $1 }) { return postScriptName }
        if let instance = instances.first(where: { instance in zip(axes, place).allSatisfy { instance.values[$0.tag] == $1 } }) {
            if let name = instance.postScriptName { return name }
            if let name = instance.name { return postScriptName + "_" + String(name.filter { $0 != " " }) }
        }
        return postScriptName + zip(axes, place).map { axis, value in
            let bits = UInt32(bitPattern: Int32(clamping: Int((value * 65536).rounded())))
            return "_" + axis.tag + (value == axis.defaultValue ? "" : String(bits, radix: 16, uppercase: true))
        }.joined()
    }

    /// The place on the axes the end of such a name says; nil for another.
    func values(_ place: String) -> [String: Double]? {
        if let instance = instances.first(where: { $0.name.map { String($0.filter { $0 != " " }) } == place }) { return instance.values }
        let parts = place.split(separator: "_", omittingEmptySubsequences: false)
        guard parts.count == axes.count else { return nil }
        var values: [String: Double] = [:]
        for (part, axis) in zip(parts, axes) {
            guard part.hasPrefix(axis.tag) else { return nil }
            let digits = part.dropFirst(axis.tag.count)
            guard let bits = digits.isEmpty ? UInt32(0) : UInt32(digits, radix: 16) else { return nil }
            values[axis.tag] = digits.isEmpty ? axis.defaultValue : Double(Int32(bitPattern: bits)) / 65536
        }
        return values
    }

    /// One of a font file's tables, without reading the rest.
    private static func table(_ tag: UInt32, _ path: String, _ index: Int) -> [UInt8]? {
        let file = open(path, O_RDONLY)
        guard file >= 0 else { return nil }
        defer { close(file) }
        func read(_ offset: Int, _ count: Int) -> [UInt8]? {
            var bytes = [UInt8](repeating: 0, count: count)
            return pread(file, &bytes, count, off_t(offset)) == count ? bytes : nil
        }
        func word(_ bytes: [UInt8], _ offset: Int) -> Int {
            Int(bytes[offset]) << 24 | Int(bytes[offset + 1]) << 16 | Int(bytes[offset + 2]) << 8 | Int(bytes[offset + 3])
        }
        guard let start = read(0, 12) else { return nil }
        var directory = 0
        if word(start, 0) == 0x7474_6366 {
            guard index < word(start, 8), let offset = read(12 + 4 * index, 4) else { return nil }
            directory = word(offset, 0)
        }
        guard let header = read(directory, 12) else { return nil }
        let count = Int(header[4]) << 8 | Int(header[5])
        guard count > 0, let records = read(directory + 12, count * 16) else { return nil }
        for record in stride(from: 0, to: records.count, by: 16) where word(records, record) == Int(tag) {
            let length = word(records, record + 12)
            return length < 1 << 24 ? read(word(records, record + 8), length) : nil
        }
        return nil
    }

    /// A name in English, else any.
    private static func name(_ id: Int, in table: [UInt8]) -> String? {
        func u16(_ offset: Int) -> Int { offset + 2 <= table.count ? Int(table[offset]) << 8 | Int(table[offset + 1]) : 0 }
        var best: (rank: Int, name: String)?
        for record in (0..<u16(2)).map({ 6 + $0 * 12 }) where u16(record + 6) == id {
            let platform = u16(record), start = u16(4) + u16(record + 10), length = u16(record + 8)
            guard start + length <= table.count else { continue }
            let rank = platform == 3 ? (u16(record + 4) == 0x409 ? 0 : 1) : platform == 0 ? 2 : platform == 1 ? 3 : 4
            guard rank < 4, rank < best?.rank ?? 4 else { continue }
            let name = platform == 1 ? String(table[start..<start + length].map { Character(Unicode.Scalar($0)) })
                : String(decoding: stride(from: start, to: start + length - 1, by: 2).map { UInt16(u16($0)) }, as: UTF16.self)
            best = (rank, name)
        }
        return best?.name
    }
}

// MARK: - For Core Text and Carbon

/// The faces FontConfig has (+1): an array of dictionaries of each one's
/// "PostScriptName", "Family", "Style", "FullName", "File", "Index",
/// "Weight", "Slant", "Width" and "Spacing", these four FontConfig's, and
/// "Instance", 1 for a variable font at one of its named places.
@c(_perry_fontconfig_copy_fonts)
public func perryFontConfigCopyFonts() -> Ref? { NSMutableArray.of(FontFiles.faces.map(\.dictionary)).objCOwnedReturnValue() }

/// A number that changes when the fonts there are do.
@c(_perry_fontconfig_generation)
public func perryFontConfigGeneration() -> Int { FontFiles.generation }

/// Whether a name is a font's own, and not one FontConfig finds another
/// font for.
@c(_perry_fontconfig_has_font)
public func perryFontConfigHasFont(_ name: Ref?) -> Bool { name.map { FontFiles.face(named: String(objCArgument: $0)) != nil } ?? false }

/// The faces of a font file (+1), as perry_fontconfig_copy_fonts gives them,
/// with the "DrawingName" each is found by, registered or not.
@c(_perry_fontfile_copy_faces)
public func perryFontFileCopyFaces(_ path: Ref?) -> Ref? {
    guard let path else { return nil }
    let faces = FontFiles.faces(at: String(objCArgument: path)).map { face in
        let dictionary = face.dictionary
        dictionary.unsafeCast(to: NSMutableDictionary.self).set(.string(FontFiles.drawingName(of: face)), forKey: .string("DrawingName"))
        return dictionary
    }
    return NSMutableArray.of(faces).objCOwnedReturnValue()
}

/// The faces in a font file's bytes (+1), which are kept in a file if they
/// are a font's.
@c(_perry_fontdata_copy_faces)
public func perryFontDataCopyFaces(_ data: Ref?) -> Ref? {
    guard let data, let path = FontFiles.write(NSData(objCArgument: data).array) else { return nil }
    let name = path.objCOwnedReturnValue()
    defer { ObjCRuntime.release(name) }
    if FontFiles.faces(at: path).isEmpty { unlink(path) }
    return perryFontFileCopyFaces(name)
}

/// Registers a font file or takes it away again: 0, or a
/// CTFontManagerError.
@c(_perry_fontfile_set_registered)
public func perryFontFileSetRegistered(_ path: Ref?, _ isRegistered: Bool) -> Int32 {
    path.map { FontFiles.setRegistered(String(objCArgument: $0), isRegistered) } ?? 101
}

/// The paths of the files registered (+1).
@c(_perry_fontfile_copy_registered)
public func perryFontFileCopyRegistered() -> Ref? {
    NSMutableArray.of(FontFiles.registered.map { NSObject.string($0) }).objCOwnedReturnValue()
}

/// For Carbon's activation: adds a font file, or a directory of them.
@c(perry_fontconfig_add)
public func perryFontConfigAdd(_ path: UnsafePointer<CChar>?, _ isDirectory: Bool) {
    if let path { FontFiles.add(String(cString: path), isDirectory: isDirectory) }
}

/// The name that finds exactly this font (+1), for text drawn by name.
@c(_perry_cgfont_copy_drawing_name)
public func perryCGFontCopyDrawingName(_ font: Ref?) -> Ref? {
    guard let state = Fonts.state(font) else { return nil }
    guard let face = state.face else { return CGFontCopyPostScriptName(font) }
    // Its file is now found by name.
    if state.file != nil { state.registered = true }
    return FontFiles.drawingName(of: face).objCOwnedReturnValue()
}

/// The name of a variable font at a place on its axes (+1), given by tags
/// and values; the font's own for another font.
@c(_perry_cgfont_copy_varied_name)
public func perryCGFontCopyVariedName(_ name: Ref?, _ tags: UnsafePointer<UInt32>?, _ values: UnsafePointer<Double>?, _ count: Int) -> Ref? {
    guard let name else { return nil }
    let string = String(objCArgument: name)
    guard let face = FontFiles.face(named: string), let font = FontFiles.variableFont(face.path, face.index) else { return ObjCRuntime.retain(name) }
    var place = face.variations
    for index in 0..<count {
        guard let tag = tags?[index], let value = values?[index] else { continue }
        place[String(decoding: [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: tag >> $0) }, as: UTF8.self)] = value
    }
    let varied = font.name(at: place)
    // A font found by a name that was made up is, varied, too.
    if let alias = string.firstIndex(of: "@"), varied.hasPrefix(font.postScriptName) {
        let end = string[alias...].firstIndex(of: "_") ?? string.endIndex
        return (String(string[..<end]) + varied.dropFirst(font.postScriptName.count)).objCOwnedReturnValue()
    }
    return varied.objCOwnedReturnValue()
}

// MARK: - Variations

/// A copy (+1) of the font at a place on its axes, given by their names;
/// the axes left out stay as they are in the font.
@c(_CGFontCreateCopyWithVariations)
public func CGFontCreateCopyWithVariations(_ font: Ref?, _ variations: Ref?) -> Ref? {
    guard let font, let state = Fonts.state(font) else { return nil }
    guard let face = state.face, let variable = FontFiles.variableFont(face.path, face.index),
          let wanted = variations.map(NSDictionary.init(objCArgument:)) else { return ObjCRuntime.retain(font) }
    var place: [String: Double] = [:]
    for (tag, value) in state.axes() { place[tag] = value }
    for axis in variable.axes {
        guard let name = axis.name, let value = wanted.object(name) else { continue }
        place[axis.tag] = min(max(NSNumber(objCArgument: value.objcObject).doubleValue(), axis.minimum), axis.maximum)
    }
    guard let handle = CairoFontHandle(file: face.path, index: face.index, variations: place) else { return nil }
    let copy = FontState(font: handle)
    copy.original = NSObject(font)
    return Fonts.make(copy)
}

/// Where a variable font is drawn on its axes, by their names (+1); NULL
/// for another font.
@c(_CGFontCopyVariations)
public func CGFontCopyVariations(_ font: Ref?) -> Ref? {
    guard let state = Fonts.state(font), let file = state.font.file, let variable = FontFiles.variableFont(file.path, file.index & 0xFFFF) else { return nil }
    let values = state.axes()
    return NSMutableDictionary.of(variable.axes.compactMap { axis in
        guard let name = axis.name else { return nil }
        return (name, .number(values.first { $0.tag == axis.tag }?.value ?? axis.defaultValue))
    }).objCOwnedReturnValue()
}

@c(_CGFontCopyVariationAxes)
public func CGFontCopyVariationAxes(_ font: Ref?) -> Ref? {
    guard let file = Fonts.state(font)?.font.file, let variable = FontFiles.variableFont(file.path, file.index & 0xFFFF) else { return nil }
    return NSMutableArray.of(variable.axes.map { axis in
        NSMutableDictionary.of([
            ("kCGFontVariationAxisName", .string(axis.name ?? axis.tag)), ("kCGFontVariationAxisMinValue", .number(axis.minimum)),
            ("kCGFontVariationAxisMaxValue", .number(axis.maximum)), ("kCGFontVariationAxisDefaultValue", .number(axis.defaultValue)),
        ])
    }).objCOwnedReturnValue()
}

@ObjCConstants
enum FontVariationConstants {
    static let kCGFontVariationAxisName = "kCGFontVariationAxisName"
    static let kCGFontVariationAxisMinValue = "kCGFontVariationAxisMinValue"
    static let kCGFontVariationAxisMaxValue = "kCGFontVariationAxisMaxValue"
    static let kCGFontVariationAxisDefaultValue = "kCGFontVariationAxisDefaultValue"
}
