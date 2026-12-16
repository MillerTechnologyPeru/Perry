import CPerryGeometry
import PerryObjCInterop

// Core Text's fonts: what a provider's font is, its names, traits, metrics
// and tables, and the ways to make one. The functions are here for both
// providers; those that pass geometry's structures are in each, which call
// these.

/// What a font has beyond its name and size.
public struct FontSettings: @unchecked Sendable {
    /// The name CoreGraphics finds its face by, where that isn't its own.
    public var drawingName: String?
    /// nil for the identity.
    public var matrix: CGAffineTransform?
    /// CTFontCopyFeatureSettings' dictionaries.
    public var features: [NSObject] = []
    /// The descriptors of the fonts to draw what it hasn't in.
    public var cascade: NSObject?

    public init() {}

    public var isEmpty: Bool { drawingName == nil && matrix == nil && features.isEmpty && cascade == nil }

    /// Whether fonts with these settings and others are drawn the same.
    public func isSame(as other: FontSettings) -> Bool {
        func values(_ m: CGAffineTransform?) -> [CGFloat] { m.map { [$0.a, $0.b, $0.c, $0.d, $0.tx, $0.ty] } ?? [] }
        func isEqual(_ a: NSObject?, _ b: NSObject?) -> Bool { a.map { a in b.map { a.isEqual(to: $0) } ?? false } ?? (b == nil) }
        return drawingName == other.drawingName && values(matrix) == values(other.matrix) && features.count == other.features.count
            && zip(features, other.features).allSatisfy { isEqual($0, $1) } && isEqual(cascade, other.cascade)
    }
}

public struct FontMetrics: Sendable {
    public var ascent: Double, descent: Double, leading: Double, capHeight: Double, xHeight: Double

    public init(ascent: Double, descent: Double, leading: Double, capHeight: Double, xHeight: Double) {
        (self.ascent, self.descent, self.leading, self.capHeight, self.xHeight) = (ascent, descent, leading, capHeight, xHeight)
    }
}

/// What a provider's font is.
public struct FontDescription {
    public var name: String
    public var size: Double
    /// The name CoreGraphics finds its face by, and the size it is drawn at.
    public var drawingName: String
    public var drawingSize: Double
    /// Whether it is the system's font.
    public var isSystem = false
    /// What a font drawn in the face of another is called; nil for one whose
    /// names are its face's.
    public var names: (family: String, style: String, fullName: String)?
    /// What changes its face's traits, and its metrics.
    public var traits: ((FontTraits) -> FontTraits)?
    public var metrics: ((FontMetrics) -> FontMetrics)?
    public var settings = FontSettings()
    var cache: FontDescriptionCache?

    public init(name: String, size: Double, drawingName: String, drawingSize: Double) {
        (self.name, self.size, self.drawingName, self.drawingSize) = (name, size, drawingName, drawingSize)
    }
}

/// What a font is, worked out once: until it changes, or the fonts there are
/// do. Every metric asks for it.
public final class FontDescriptionCache: @unchecked Sendable {
    private let lock = Lock()
    private var kept: (generation: Int, about: FontDescription)?
    private var keptMetrics: FontMetrics?

    public init() {}

    public func clear() { lock.withLock { (kept, keptMetrics) = (nil, nil) } }

    public func description(_ make: () -> FontDescription) -> FontDescription {
        let generation = Graphics.fontGeneration?() ?? 0
        if let about = lock.withLock({ kept.flatMap { $0.generation == generation ? $0.about : nil } }) {
            var about = about
            about.cache = self
            return about
        }
        var about = make()
        lock.withLock { (kept, keptMetrics) = ((generation, about), nil) }
        about.cache = self
        return about
    }

    /// The metrics of the description it gave last.
    func metrics(_ make: () -> FontMetrics) -> FontMetrics {
        if let metrics = lock.withLock({ keptMetrics }) { return metrics }
        let metrics = make()
        lock.withLock { if kept != nil { keptMetrics = metrics } }
        return metrics
    }
}

// MARK: - A font

/// A provider's font with the face it is drawn in.
struct ProviderFont {
    let object: NSObject
    let about: FontDescription

    init?(_ object: NSObject) {
        guard let about = CoreTextEngine.host.describe(object) else { return nil }
        (self.object, self.about) = (object, about)
    }

    init?(_ object: ObjectRef?) {
        guard let object else { return nil }
        self.init(NSObject(object))
    }

    /// The font of a string's attribute, or Core Text's default one.
    init(attribute: NSObject?) {
        self = attribute.flatMap { ProviderFont($0) } ?? ProviderFont(Fonts.make(named: "Helvetica", size: 12))!
    }

    var name: String { about.name }
    var settings: FontSettings { about.settings }
    var cgFont: UnsafeMutableRawPointer? { DrawnFonts.cgFont(named: about.drawingName) }
    var tables: FontTables? { cgFont.map(FontTables.of) }
    var matrix: CGAffineTransform { settings.matrix ?? CGAffineTransform(a: 1, b: 0, c: 0, d: 1, tx: 0, ty: 0) }

    /// Points for a unit of its face.
    var scale: Double { about.drawingSize / (tables?.unitsPerEm ?? 1000) }

    /// Its family, style and full name, in some languages.
    var family: String { about.names?.family ?? tables?.family ?? FontCatalog.entry(named: name)?.family ?? name }
    var style: String { about.names?.style ?? tables?.style ?? FontCatalog.entry(named: name)?.style ?? "Regular" }
    var fullName: String { about.names?.fullName ?? tables?.fullName ?? FontCatalog.entry(named: name)?.fullName ?? name }
    /// A variable font's is its default's, unless it is at a named place.
    var displayName: String { tables?.isInstance == true || tables?.isVaried == false ? fullName : about.names?.fullName ?? tables?.name(4)?.string ?? fullName }

    /// Whether it is drawn in a face of its own.
    var isInstalled: Bool { about.names == nil && !about.isSystem }

    var traits: FontTraits {
        let traits = tables?.traits ?? FontTraits()
        return about.traits?(traits) ?? traits
    }

    /// In points, without its matrix.
    private var plainMetrics: FontMetrics { about.cache?.metrics { faceMetrics } ?? faceMetrics }

    private var faceMetrics: FontMetrics {
        var metrics = tables?.metrics ?? FontMetrics(ascent: 0, descent: 0, leading: 0, capHeight: 0, xHeight: 0)
        let scale = scale
        metrics = FontMetrics(ascent: metrics.ascent * scale, descent: metrics.descent * scale, leading: metrics.leading * scale,
                              capHeight: metrics.capHeight * scale, xHeight: metrics.xHeight * scale)
        return about.metrics?(metrics) ?? metrics
    }

    var metrics: FontMetrics {
        let metrics = plainMetrics
        guard let height = settings.matrix.map({ Double($0.d) }) else { return metrics }
        return FontMetrics(ascent: metrics.ascent * height, descent: metrics.descent * height, leading: metrics.leading * height,
                           capHeight: metrics.capHeight * height, xHeight: metrics.xHeight * height)
    }

    var engineMetrics: EngineMetrics {
        let metrics = metrics
        return EngineMetrics(ascent: metrics.ascent, descent: metrics.descent, leading: metrics.leading)
    }

    /// The size it is laid out at, and how it is drawn then: as wide as its
    /// matrix makes it, and the rest of the matrix.
    var layout: (size: Double, matrix: CGAffineTransform?) {
        guard let matrix = settings.matrix, matrix.a != 0 else { return (about.drawingSize, settings.matrix) }
        let width = abs(matrix.a)
        let rest = CGAffineTransform(a: matrix.a / width, b: matrix.b / width, c: matrix.c / width, d: matrix.d / width, tx: matrix.tx, ty: matrix.ty)
        return (about.drawingSize * Double(width), rest)
    }

    /// One of the post table's lengths, in points.
    func underline(_ offset: Int) -> Double? {
        tables?.table("post")?.i16(offset).map { Double($0) * scale * Double(matrix.d) }
    }
}

extension CGAffineTransform {
    var isPlain: Bool { a == 1 && b == 0 && c == 0 && d == 1 && tx == 0 && ty == 0 }

    func applied(to point: CGPoint) -> CGPoint { CGPoint(x: a * point.x + c * point.y + tx, y: b * point.x + d * point.y + ty) }

    /// The box around a rectangle's corners.
    func applied(to rect: CGRect) -> CGRect {
        if isPlain { return rect }
        let (left, bottom) = (rect.origin.x, rect.origin.y), (right, top) = (left + rect.size.width, bottom + rect.size.height)
        let corners = [(left, bottom), (right, bottom), (left, top), (right, top)].map { applied(to: CGPoint(x: $0.0, y: $0.1)) }
        let xs = corners.map(\.x), ys = corners.map(\.y)
        return CGRect(origin: CGPoint(x: xs.min()!, y: ys.min()!), size: CGSize(width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!))
    }

    /// This, then another.
    func then(_ other: CGAffineTransform) -> CGAffineTransform {
        CGAffineTransform(a: a * other.a + b * other.c, b: a * other.b + b * other.d, c: c * other.a + d * other.c, d: c * other.b + d * other.d,
                          tx: tx * other.a + ty * other.c + other.tx, ty: tx * other.b + ty * other.d + other.ty)
    }

    var inverse: CGAffineTransform? {
        let determinant = a * d - b * c
        guard determinant != 0 else { return nil }
        return CGAffineTransform(a: d / determinant, b: -b / determinant, c: -c / determinant, d: a / determinant,
                                 tx: (c * ty - d * tx) / determinant, ty: (b * tx - a * ty) / determinant)
    }
}

// MARK: - Making fonts

enum Fonts {
    static var host: any CoreTextHost { CoreTextEngine.host }

    static func matrix(_ matrix: UnsafeRawPointer?) -> CGAffineTransform? {
        matrix?.loadUnaligned(as: CGAffineTransform.self)
    }

    /// The font of a PostScript name, full name or family, else the one the
    /// provider has in its place.
    static func make(named name: String, size: Double, matrix: CGAffineTransform? = nil) -> NSObject {
        var settings = FontSettings()
        if let matrix, !matrix.isPlain { settings.matrix = matrix }
        return host.font(named: resolve(name), size: size > 0 ? size : 12, settings: settings)
    }

    private static func resolve(_ name: String) -> String {
        if name.hasPrefix(".") { return name }
        if let entry = FontCatalog.entry(named: name) { return entry.name }
        if FontCatalog.has(name) { return name }
        return FontCatalog.best(.init(family: name))?.name ?? name
    }

    /// A name's font elsewhere on its axes, given by their tags; the same for
    /// one without any.
    static func varied(_ name: String, _ variation: Wrapped.Dictionary) -> String {
        var tags: [UInt32] = [], values: [Double] = []
        for key in variation.allKeys().elements {
            guard let tag = key.double, let value = variation.object(for: key)?.double else { continue }
            tags.append(UInt32(truncatingIfNeeded: Int64(tag)))
            values.append(value)
        }
        guard !tags.isEmpty else { return name }
        let string = name.objCOwnedReturnValue()
        defer { ObjCRuntime.release(string) }
        return Graphics.copyVariedName?(string, tags, values, tags.count).map { Wrapped.string(owned: $0) } ?? name
    }

    /// The font a descriptor asks for at a size, else its own size, else 12;
    /// or a copy of a font with what the descriptor says different.
    static func make(_ descriptor: NSObject?, size: Double, matrix: CGAffineTransform? = nil, copying original: ProviderFont? = nil) -> NSObject {
        let given = descriptor.flatMap(host.attributes(descriptor:))
        let attributes = Wrapped.Dictionary((given ?? Wrapped.MutableDictionary.empty()).objcObject)
        let own = attributes.object(forKey: FontKeys.size)?.double ?? 0
        let size = size > 0 ? size : own > 0 ? own : original?.about.size ?? 12
        var request = FontCatalog.Request(attributes)
        // A copy's traits don't change its face.
        if original != nil { request.traits = nil }
        var settings = original?.settings ?? FontSettings()
        var font: NSObject
        if let descriptor, host.isSystem(descriptor: descriptor), request.name != nil || original == nil {
            (font, settings.drawingName) = (host.font(descriptor: descriptor, size: size), nil)
        } else if let name = request.name, let drawingName = attributes.object(forKey: FontKeys.drawingName)?.text {
            settings.drawingName = drawingName
            font = host.font(named: name, size: size, settings: settings)
        } else if request.name != nil || request.family != nil || request.style != nil {
            settings.drawingName = nil
            if let name = request.name.map(resolve), FontCatalog.has(name) {
                font = host.font(named: name, size: size, settings: settings)
            } else if let entry = FontCatalog.best(request) {
                font = host.font(named: entry.name, size: size, settings: settings)
            } else {
                font = host.font(descriptor: descriptor!, size: size)
            }
        } else if let original {
            font = host.font(original.object, size: size, settings: settings)
        } else {
            font = descriptor.map { host.font(descriptor: $0, size: size) } ?? host.font(named: "Helvetica", size: size, settings: settings)
        }
        if let variation = attributes.object(forKey: FontKeys.variation), let about = host.describe(font), about.names == nil, !about.isSystem {
            let variation = Wrapped.Dictionary(variation.objcObject)
            if let drawingName = settings.drawingName { settings.drawingName = varied(drawingName, variation) }
            font = host.font(named: varied(about.name, variation), size: size, settings: settings)
            if settings.drawingName != nil, let tables = ProviderFont(font)?.tables, let name = Graphics.copyPostScriptName?(tables.cgFont) {
                font = host.font(named: Wrapped.string(owned: name), size: size, settings: settings)
            }
        }
        if let matrix = matrix ?? attributes.object(forKey: FontKeys.matrix).flatMap(Self.matrix) {
            settings.matrix = matrix.isPlain ? nil : matrix
        }
        if let cascade = attributes.object(forKey: FontKeys.cascadeList) { settings.cascade = cascade }
        if let wanted = attributes.object(forKey: FontKeys.featureSettings) {
            settings.features = FontFeatures.settings(settings.features + Wrapped.Array(wanted.objcObject).elements, in: ProviderFont(font)?.tables)
        }
        if let about = host.describe(font), !about.settings.isSame(as: settings) { font = host.font(font, size: size, settings: settings) }
        return font
    }

    /// kCTFontMatrixAttribute's data.
    private static func matrix(_ value: NSObject) -> CGAffineTransform? {
        guard let data = value.as(Wrapped.Data.self), data.length() >= UInt(MemoryLayout<CGAffineTransform>.size), let bytes = data.bytes() else { return nil }
        return bytes.loadUnaligned(as: CGAffineTransform.self)
    }

    /// The font with symbolic traits changed as the mask says, in the face of
    /// its family most like that.
    static func copy(_ font: ProviderFont, size: Double, matrix: CGAffineTransform?, traits value: UInt32, mask: UInt32) -> NSObject {
        let size = size > 0 ? size : font.about.size
        var settings = font.settings
        if let matrix { settings.matrix = matrix.isPlain ? nil : matrix }
        let symbolic = font.traits.symbolic & ~mask | value & mask
        if font.isInstalled {
            if symbolic == font.traits.symbolic { return host.font(font.object, size: size, settings: settings) }
            if let name = face(of: font.family, like: font.traits, symbolic: symbolic) {
                settings.drawingName = nil
                return host.font(named: name, size: size, settings: settings)
            }
        }
        let copy = host.font(font.object, traits: symbolic, size: size)
        return settings.isEmpty ? copy : host.font(copy, size: size, settings: settings)
    }

    /// The face of a family with some symbolic traits, else most like
    /// others.
    static func face(of family: String, like traits: FontTraits, symbolic: UInt32? = nil) -> String? {
        var traits = traits
        if let symbolic {
            if (symbolic ^ traits.symbolic) & FontTraits.bold != 0 { traits.weight = symbolic & FontTraits.bold != 0 ? 0.4 : 0 }
            if (symbolic ^ traits.symbolic) & FontTraits.italic != 0 { traits.slant = symbolic & FontTraits.italic != 0 ? FontTraits.italicSlant : 0 }
            if (symbolic ^ traits.symbolic) & (FontTraits.condensed | FontTraits.expanded) != 0 {
                traits.width = symbolic & FontTraits.condensed != 0 ? -0.2 : symbolic & FontTraits.expanded != 0 ? 0.2 : 0
            }
            traits.symbolic = symbolic
        }
        return FontCatalog.best(FontCatalog.matches(.init(family: family)), like: traits)?.name
    }

    /// CTFontUIFontType's fonts: the system's, or one by name, and the size
    /// each is when none is given.
    static func uiFont(_ type: UInt32, size: Double) -> NSObject {
        let sizes: [UInt32: Double] = [0: 12, 1: 10, 4: 11, 5: 11, 6: 9, 7: 9, 8: 12, 10: 10, 17: 11, 19: 9, 20: 9, 21: 11, 22: 10, 24: 11, 25: 11, 26: 12]
        let size = size > 0 ? size : sizes[type] ?? 13
        switch type {
        case 0: return make(named: "Helvetica", size: size)
        case 1: return make(named: "Menlo-Regular", size: size)
        default: return host.systemFont(size: size, bold: [3, 5, 7, 15, 18, 20].contains(type), italic: type == 27)
        }
    }

    /// The font of a name the engine found to stand in for another.
    static func fallback(named name: String, insteadOf font: NSObject) -> ProviderFont {
        let about = host.describe(font)
        var settings = FontSettings()
        settings.matrix = about?.settings.matrix
        return ProviderFont(host.font(named: name, size: about?.drawingSize ?? 12, settings: settings)) ?? ProviderFont(attribute: nil)
    }

    /// The name that finds a character's font, when one hasn't it.
    static func fallback(for scalar: UInt32, family: String?) -> String? {
        let family = family?.objCOwnedReturnValue()
        defer { ObjCRuntime.release(family) }
        return Graphics.copyFontForCharacter?(family, scalar).map { Wrapped.string(owned: $0) }
    }
}

@c(_CTGetCoreTextVersion) public func CTGetCoreTextVersion() -> UInt32 { 0x000D_0000 }

@c(_CTFontGetTypeID) public func CTFontGetTypeID() -> UInt { 0x50_01 }

/// A font by its PostScript name, at a size (12 for 0).
@DarwinC("_CTFontCreateWithName")
public func CTFontCreateWithName(_ name: ObjectRef?, _ size: CGFloat, _ matrix: UnsafeRawPointer?) -> ObjectRef? {
    Fonts.make(named: name.map { String(objCArgument: $0) } ?? "Helvetica", size: Double(size), matrix: Fonts.matrix(matrix)).objCOwnedReturnValue()
}

/// The options say whether fonts may be activated to find one: there are
/// none to activate.
@DarwinC("_CTFontCreateWithNameAndOptions")
public func CTFontCreateWithNameAndOptions(_ name: ObjectRef?, _ size: CGFloat, _ matrix: UnsafeRawPointer?, _ options: UInt) -> ObjectRef? {
    CTFontCreateWithName(name, size, matrix)
}

@DarwinC("_CTFontCreateWithFontDescriptor")
public func CTFontCreateWithFontDescriptor(_ descriptor: ObjectRef?, _ size: CGFloat, _ matrix: UnsafeRawPointer?) -> ObjectRef? {
    Fonts.make(descriptor.map { NSObject($0) }, size: Double(size), matrix: Fonts.matrix(matrix)).objCOwnedReturnValue()
}

@DarwinC("_CTFontCreateWithFontDescriptorAndOptions")
public func CTFontCreateWithFontDescriptorAndOptions(_ descriptor: ObjectRef?, _ size: CGFloat, _ matrix: UnsafeRawPointer?, _ options: UInt) -> ObjectRef? {
    CTFontCreateWithFontDescriptor(descriptor, size, matrix)
}

/// A user interface font; 0 is the type's own size.
@DarwinC("_CTFontCreateUIFontForLanguage")
public func CTFontCreateUIFontForLanguage(_ type: UInt32, _ size: CGFloat, _ language: ObjectRef?) -> ObjectRef? {
    Fonts.uiFont(type, size: Double(size)).objCOwnedReturnValue()
}

/// kCTFontUIFontNone, kCTFontUIFontSystem 2 or kCTFontUIFontEmphasizedSystem 3.
@c(_CTFontGetUIFontType)
public func CTFontGetUIFontType(_ font: ObjectRef?) -> UInt32 {
    guard let font = ProviderFont(font), font.about.isSystem else { return UInt32.max }
    return font.traits.symbolic & FontTraits.bold != 0 ? 3 : 2
}

/// Preserve the original font metrics on hosts without a grade axis.
@DarwinC("_CTFontCreateCopyOfSystemUIFontWithGrade")
public func CTFontCreateCopyOfSystemUIFontWithGrade(_ font: ObjectRef?, _ grade: Int32) -> ObjectRef? {
    CTFontCreateCopyWithAttributes(font, 0, nil, nil)
}

@DarwinC("_CTFontCreateCopyWithAttributes")
public func CTFontCreateCopyWithAttributes(_ font: ObjectRef?, _ size: CGFloat, _ matrix: UnsafeRawPointer?, _ attributes: ObjectRef?) -> ObjectRef? {
    guard let font = ProviderFont(font) else { return nil }
    return Fonts.make(attributes.map { NSObject($0) }, size: Double(size), matrix: Fonts.matrix(matrix), copying: font).objCOwnedReturnValue()
}

@DarwinC("_CTFontCreateCopyWithSymbolicTraits")
public func CTFontCreateCopyWithSymbolicTraits(_ font: ObjectRef?, _ size: CGFloat, _ matrix: UnsafeRawPointer?, _ value: UInt32,
                                               _ mask: UInt32) -> ObjectRef? {
    guard let font = ProviderFont(font) else { return nil }
    return Fonts.copy(font, size: Double(size), matrix: Fonts.matrix(matrix), traits: value, mask: mask).objCOwnedReturnValue()
}

/// The face of another family most like the font; NULL without the family.
@DarwinC("_CTFontCreateCopyWithFamily")
public func CTFontCreateCopyWithFamily(_ font: ObjectRef?, _ size: CGFloat, _ matrix: UnsafeRawPointer?, _ family: ObjectRef?) -> ObjectRef? {
    guard let font = ProviderFont(font), let family = family.map({ String(objCArgument: $0) }) else { return nil }
    var settings = font.settings
    settings.drawingName = nil
    if let matrix = Fonts.matrix(matrix) { settings.matrix = matrix.isPlain ? nil : matrix }
    let size = size > 0 ? Double(size) : font.about.size
    if let name = Fonts.face(of: family, like: font.traits) { return Fonts.host.font(named: name, size: size, settings: settings).objCOwnedReturnValue() }
    guard Fonts.host.standsIn(for: family) else { return nil }
    let copy = Fonts.host.font(Fonts.host.font(named: family, size: size, settings: settings), traits: font.traits.symbolic, size: size)
    return Fonts.host.font(copy, size: size, settings: settings).objCOwnedReturnValue()
}

/// The font of a graphics font's face, registered or not.
@DarwinC("_CTFontCreateWithGraphicsFont")
public func CTFontCreateWithGraphicsFont(_ graphicsFont: ObjectRef?, _ size: CGFloat, _ matrix: UnsafeRawPointer?, _ attributes: ObjectRef?) -> ObjectRef? {
    guard let graphicsFont, let name = Graphics.copyPostScriptName?(graphicsFont).map({ Wrapped.string(owned: $0) }) else { return nil }
    let drawingName = Graphics.copyDrawingName?(graphicsFont).map { Wrapped.string(owned: $0) } ?? name
    var settings = FontSettings()
    if drawingName != name || !FontCatalog.has(name) { settings.drawingName = drawingName }
    let font = ProviderFont(Fonts.host.font(named: name, size: 12, settings: settings))
    return Fonts.make(attributes.map { NSObject($0) }, size: Double(size), matrix: Fonts.matrix(matrix), copying: font).objCOwnedReturnValue()
}

/// ATS' fonts are the numbers it gives names.
@DarwinC("_CTFontCreateWithPlatformFont")
public func CTFontCreateWithPlatformFont(_ platformFont: UInt32, _ size: CGFloat, _ matrix: UnsafeRawPointer?, _ attributes: ObjectRef?) -> ObjectRef? {
    guard let name = Fonts.host.platformFont(platformFont) else { return nil }
    let font = ProviderFont(Fonts.make(named: name, size: 12))
    return Fonts.make(attributes.map { NSObject($0) }, size: Double(size), matrix: Fonts.matrix(matrix), copying: font).objCOwnedReturnValue()
}

@c(_CTFontGetPlatformFont)
public func CTFontGetPlatformFont(_ font: ObjectRef?, _ attributes: UnsafeMutablePointer<ObjectRef?>?) -> UInt32 {
    attributes?.pointee = nil
    return ProviderFont(font).map { Fonts.host.platformFont(named: $0.name) } ?? 0
}

/// QuickDraw's fonts are known by their names alone, a Pascal string, with
/// bold 1 and italic 2 for a style.
@DarwinC("_CTFontCreateWithQuickdrawInstance")
public func CTFontCreateWithQuickdrawInstance(_ name: UnsafePointer<UInt8>?, _ identifier: Int16, _ style: UInt8, _ size: CGFloat) -> ObjectRef? {
    let string = name.map { name in String((0 ..< Int(name[0])).map { Character(Unicode.Scalar(name[1 + $0])) }) } ?? ""
    let font = Fonts.make(named: string.isEmpty ? "Helvetica" : string, size: Double(size))
    guard style & 3 != 0, let made = ProviderFont(font) else { return font.objCOwnedReturnValue() }
    let traits = (style & 1 != 0 ? FontTraits.bold : 0) | (style & 2 != 0 ? FontTraits.italic : 0)
    return Fonts.copy(made, size: 0, matrix: nil, traits: traits, mask: traits).objCOwnedReturnValue()
}

/// The CGFont the font is drawn in (+1), and what it doesn't say.
@c(_CTFontCopyGraphicsFont)
public func CTFontCopyGraphicsFont(_ font: ObjectRef?, _ attributes: UnsafeMutablePointer<ObjectRef?>?) -> ObjectRef? {
    attributes?.pointee = nil
    guard let reference = font, let font = ProviderFont(font), let cgFont = font.cgFont else { return nil }
    attributes?.pointee = CTFontCopyFontDescriptor(reference)
    return ObjCRuntime.retain(cgFont)
}

// MARK: - Fonts for strings

/// The font to draw a range's characters in: the font itself if it has them
/// all, else the first of its cascade list that has the one it hasn't, else
/// the one FontConfig has for it.
public func fontForString(_ reference: ObjectRef?, _ string: ObjectRef?, location: Int, length: Int) -> ObjectRef? {
    guard let reference else { return nil }
    guard let string, length > 0, let font = ProviderFont(reference), let cgFont = font.cgFont, let lookup = Graphics.glyphForCharacter else {
        return ObjCRuntime.retain(reference)
    }
    let units = Array(String(objCArgument: string).utf16)
    let start = min(max(0, location), units.count), end = min(units.count, start + min(length, units.count))
    let scalars = String(decoding: units[start ..< end], as: UTF16.self).unicodeScalars
    for scalar in scalars where lookup(cgFont, scalar.value) == 0 && !scalar.properties.isDefaultIgnorableCodePoint && scalar.value >= 0x20 {
        for descriptor in font.settings.cascade.map({ Wrapped.Array($0.objcObject).elements }) ?? [] {
            let next = Fonts.make(descriptor, size: font.about.size, matrix: font.settings.matrix)
            if let cgFont = ProviderFont(next)?.cgFont, lookup(cgFont, scalar.value) != 0 { return next.objCOwnedReturnValue() }
        }
        guard let name = Fonts.fallback(for: scalar.value, family: font.about.isSystem ? nil : font.family) else { break }
        var settings = FontSettings()
        settings.matrix = font.settings.matrix
        return Fonts.host.font(named: name, size: font.about.size, settings: settings).objCOwnedReturnValue()
    }
    return ObjCRuntime.retain(reference)
}

/// The name of the font FontConfig has for a character a font hasn't; nil
/// for one it has, or none does.
public func fallbackFontName(for scalar: Unicode.Scalar, in font: ObjectRef?) -> String? {
    guard let font = ProviderFont(font), let cgFont = font.cgFont, let lookup = Graphics.glyphForCharacter, lookup(cgFont, scalar.value) == 0 else { return nil }
    return Fonts.fallback(for: scalar.value, family: font.about.isSystem ? nil : font.family)
}

/// The PostScript name of the font there is by one or a full name.
public func installedFont(_ name: String) -> String? { FontCatalog.entry(named: name)?.name }

/// Whether there is a font of exactly this name.
public func hasFont(_ name: String) -> Bool { FontCatalog.has(name) }

/// The families there are, sorted, and the names of the fonts of one.
public func installedFamilies() -> [String] { Set(FontCatalog.entries.map(\.family)).sorted() }
public func installedFonts(ofFamily family: String) -> [String] { FontCatalog.matches(.init(family: family)).map(\.name) }

public func fontFamily(_ font: ObjectRef?) -> String? { ProviderFont(font)?.family }
public func fontTraits(_ font: ObjectRef?) -> FontTraits? { ProviderFont(font)?.traits }

/// The descriptors (+1) of the fonts FontConfig falls back to from the font's.
@c(_CTFontCopyDefaultCascadeListForLanguages)
public func CTFontCopyDefaultCascadeListForLanguages(_ font: ObjectRef?, _ languages: ObjectRef?) -> ObjectRef? {
    guard let font = ProviderFont(font) else { return nil }
    let family = font.about.isSystem ? nil : font.family.objCOwnedReturnValue()
    defer { ObjCRuntime.release(family) }
    let names = Graphics.copyFallbacks?(family).map { Wrapped.Array(objCOwned: $0).elements } ?? []
    return Wrapped.MutableArray.of(names.prefix(32).map { Descriptors.named($0.text) }).objCOwnedReturnValue()
}

// MARK: - Names

private func copy(_ font: ObjectRef?, _ name: (ProviderFont) -> String?) -> ObjectRef? { ProviderFont(font).flatMap(name)?.objCOwnedReturnValue() }

@c(_CTFontCopyPostScriptName) public func CTFontCopyPostScriptName(_ font: ObjectRef?) -> ObjectRef? { copy(font) { $0.name } }
@c(_CTFontCopyFamilyName) public func CTFontCopyFamilyName(_ font: ObjectRef?) -> ObjectRef? { copy(font) { $0.family } }
@c(_CTFontCopyFullName) public func CTFontCopyFullName(_ font: ObjectRef?) -> ObjectRef? { copy(font) { $0.fullName } }
@c(_CTFontCopyDisplayName) public func CTFontCopyDisplayName(_ font: ObjectRef?) -> ObjectRef? { copy(font) { $0.displayName } }

extension ProviderFont {
    /// kCTFont…NameKey's name table IDs.
    private static let nameIDs: [String: Int] = [
        "CTFontCopyrightName": 0, "CTFontFamilyName": 1, "CTFontSubFamilyName": 2, "CTFontUniqueName": 3, "CTFontFullName": 4,
        "CTFontVersionName": 5, "CTFontTrademarkName": 7, "CTFontManufacturerName": 8, "CTFontDesignerName": 9, "CTFontDescriptionName": 10,
        "CTFontVendorURLName": 11, "CTFontDesignerURLName": 12, "CTFontLicenseNameName": 13, "CTFontLicenseURLName": 14,
        "CTFontSampleTextName": 19, "CTFontPostScriptCIDName": 20,
    ]

    /// The name of a kCTFont…NameKey, and the language it is in.
    func name(key: String, languages: [String] = ["en"]) -> (string: String, language: String?)? {
        if key == "CTFontPostScriptName" { return (name, nil) }
        switch key {
        case "CTFontFamilyName": if about.names != nil { return (family, "en") }
        case "CTFontSubFamilyName": if about.names != nil || tables?.isVaried == true { return (style, "en") }
        case "CTFontFullName": if about.names != nil || tables?.axes.isEmpty == false { return (fullName, "en") }
        default: break
        }
        guard let tables, let id = Self.nameIDs[key] else { return nil }
        // The typographic family and style are before those of four faces.
        return (id == 1 ? tables.name(16, languages: languages) : id == 2 ? tables.name(17, languages: languages) : nil) ?? tables.name(id, languages: languages)
    }
}

@c(_CTFontCopyName)
public func CTFontCopyName(_ font: ObjectRef?, _ key: ObjectRef?) -> ObjectRef? {
    guard let key else { return nil }
    return copy(font) { $0.name(key: String(objCArgument: key))?.string }
}

/// The name in the first of the user's languages the font has it in, and
/// which that is.
@c(_CTFontCopyLocalizedName)
public func CTFontCopyLocalizedName(_ font: ObjectRef?, _ key: ObjectRef?, _ language: UnsafeMutablePointer<ObjectRef?>?) -> ObjectRef? {
    language?.pointee = nil
    let languages = Wrapped.Locale.preferredLanguages().elements.map { String($0.text.prefix { $0 != "-" }) }
    guard let key, let name = ProviderFont(font)?.name(key: String(objCArgument: key), languages: languages) else { return nil }
    language?.pointee = name.language?.objCOwnedReturnValue()
    return name.string.objCOwnedReturnValue()
}

// MARK: - Traits and metrics

@c(_CTFontCopyTraits)
public func CTFontCopyTraits(_ font: ObjectRef?) -> ObjectRef? { ProviderFont(font)?.traits.dictionary.objCOwnedReturnValue() }

/// The symbolic traits, without the system font's UI-optimized one, which
/// only its traits dictionary has, as on macOS.
@c(_CTFontGetSymbolicTraits)
public func CTFontGetSymbolicTraits(_ font: ObjectRef?) -> UInt32 { (ProviderFont(font)?.traits.symbolic ?? 0) & ~FontTraits.uiOptimized }

@DarwinC("_CTFontGetSize") public func CTFontGetSize(_ font: ObjectRef?) -> CGFloat { CGFloat(ProviderFont(font)?.about.size ?? 0) }
@DarwinC("_CTFontGetAscent") public func CTFontGetAscent(_ font: ObjectRef?) -> CGFloat { CGFloat(ProviderFont(font)?.metrics.ascent ?? 0) }
@DarwinC("_CTFontGetDescent") public func CTFontGetDescent(_ font: ObjectRef?) -> CGFloat { CGFloat(ProviderFont(font)?.metrics.descent ?? 0) }
@DarwinC("_CTFontGetLeading") public func CTFontGetLeading(_ font: ObjectRef?) -> CGFloat { CGFloat(ProviderFont(font)?.metrics.leading ?? 0) }
@DarwinC("_CTFontGetXHeight") public func CTFontGetXHeight(_ font: ObjectRef?) -> CGFloat { CGFloat(ProviderFont(font)?.metrics.xHeight ?? 0) }
@DarwinC("_CTFontGetCapHeight") public func CTFontGetCapHeight(_ font: ObjectRef?) -> CGFloat { CGFloat(ProviderFont(font)?.metrics.capHeight ?? 0) }

@c(_CTFontGetUnitsPerEm)
public func CTFontGetUnitsPerEm(_ font: ObjectRef?) -> UInt32 { ProviderFont(font)?.tables.map { UInt32($0.unitsPerEm) } ?? 0 }

/// The post table's italic angle, in degrees.
@DarwinC("_CTFontGetSlantAngle")
public func CTFontGetSlantAngle(_ font: ObjectRef?) -> CGFloat {
    guard let font = ProviderFont(font) else { return 0 }
    return CGFloat(font.tables?.table("post")?.fixed(4) ?? (font.traits.slant > 0 ? -12 : 0))
}

/// The post table's underline position and thickness, in points; as most
/// fonts have them without one.
@DarwinC("_CTFontGetUnderlinePosition")
public func CTFontGetUnderlinePosition(_ font: ObjectRef?) -> CGFloat {
    ProviderFont(font).map { CGFloat($0.underline(8) ?? -$0.about.size / 10) } ?? 0
}

@DarwinC("_CTFontGetUnderlineThickness")
public func CTFontGetUnderlineThickness(_ font: ObjectRef?) -> CGFloat {
    ProviderFont(font).map { CGFloat($0.underline(10) ?? $0.about.size / 20) } ?? 0
}

/// For CTFontGetMatrix and CTFontGetBoundingBox.
public func fontMatrix(_ font: ObjectRef?) -> CGAffineTransform {
    ProviderFont(font)?.matrix ?? CGAffineTransform(a: 1, b: 0, c: 0, d: 1, tx: 0, ty: 0)
}

public func fontBoundingBox(_ font: ObjectRef?) -> CGRect {
    guard let font = ProviderFont(font), let cgFont = font.cgFont, let box = Graphics.fontBBox?(cgFont) else { return Bounds.zero }
    return font.matrix.applied(to: Bounds.scaled(box, font.scale))
}

// MARK: - Attributes and tables

extension ProviderFont {
    private var path: String? { cgFont.flatMap { Graphics.copyPath?($0) }.map { Wrapped.string(owned: $0) } }

    /// A font's attribute by a descriptor's key, +0.
    func attribute(_ key: String) -> NSObject? {
        func owned(_ object: ObjectRef?) -> NSObject? { object.map { NSObject(objCOwned: $0) } }
        switch key {
        case FontKeys.name: return .string(name)
        case FontKeys.displayName: return .string(displayName)
        case FontKeys.family: return .string(family)
        case FontKeys.style: return .string(style)
        case FontKeys.traits: return traits.dictionary
        case FontKeys.size: return .number(about.size)
        case FontKeys.variation: return owned(CTFontCopyVariation(object.objcObject))
        case FontKeys.variationAxes: return owned(CTFontCopyVariationAxes(object.objcObject))
        case FontKeys.characterSet: return owned(CTFontCopyCharacterSet(object.objcObject))
        case FontKeys.languages: return owned(CTFontCopySupportedLanguages(object.objcObject))
        case FontKeys.features: return owned(CTFontCopyFeatures(object.objcObject))
        case FontKeys.featureSettings: return owned(CTFontCopyFeatureSettings(object.objcObject))
        case FontKeys.cascadeList: return settings.cascade
        case FontKeys.matrix: return Descriptors.data(matrix)
        // kCTFontOrientationHorizontal.
        case FontKeys.orientation: return .number(1)
        case FontKeys.macintoshEncodings: return .number(0)
        case FontKeys.downloadable: return .number(0)
        case FontKeys.enabled: return .number(FontCatalog.isEnabled(name) ? 1 : 0)
        // kCTFontPriorityProcess, or kCTFontPrioritySystem.
        case FontKeys.priority: return .number(scope == 1 ? 60000 : 10000)
        case FontKeys.scope: return .number(scope)
        case FontKeys.format: return .number(format)
        case FontKeys.url: return path.flatMap { Wrapped.URL.make(path: $0) }
        default: return nil
        }
    }

    /// kCTFontManagerScopeProcess for a font the app registered, and the
    /// system's (2) for the rest.
    private var scope: Int { path.map { FontRegistry.registered.contains($0) } == true ? 1 : 2 }

    /// kCTFontFormatOpenTypePostScript 1 for a face of CFF outlines, TrueType
    /// 3 for one of glyf outlines alone or in a collection,
    /// OpenTypeTrueType 2 for one with OpenType's layout too, and bitmap 5
    /// for one of none.
    private var format: Int {
        guard let tables else { return 0 }
        if tables.table("CFF ") != nil || tables.table("CFF2") != nil { return 1 }
        guard tables.table("glyf") != nil else { return 5 }
        let hasLayout = ["GSUB", "GPOS", "GDEF"].contains { tables.table($0) != nil }
        return hasLayout && path?.lowercased().hasSuffix(".ttc") != true ? 2 : 3
    }
}

@c(_CTFontCopyAttribute)
public func CTFontCopyAttribute(_ font: ObjectRef?, _ attribute: ObjectRef?) -> ObjectRef? {
    guard let font = ProviderFont(font), let attribute else { return nil }
    return font.attribute(String(objCArgument: attribute))?.objCOwnedReturnValue()
}

private func fourCharacters(_ tag: UInt32) -> String { String(decoding: [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: tag >> $0) }, as: UTF8.self) }

/// The face's table (+1); NULL without it.
@c(_CTFontCopyTable)
public func CTFontCopyTable(_ font: ObjectRef?, _ tag: UInt32, _ options: UInt32) -> ObjectRef? {
    ProviderFont(font)?.cgFont.flatMap { Graphics.copyTable?($0, tag) }
}

@c(_CTFontHasTable)
public func CTFontHasTable(_ font: ObjectRef?, _ tag: UInt32) -> Bool { ProviderFont(font)?.tables?.table(fourCharacters(tag)) != nil }

/// The face's tables' tags (+1), held as they are, not as objects.
@c(_CTFontCopyAvailableTables)
public func CTFontCopyAvailableTables(_ font: ObjectRef?, _ options: UInt32) -> ObjectRef? {
    guard let cgFont = ProviderFont(font)?.cgFont, let list = Graphics.copyTableTags?(cgFont), let create = Foundation.arrayCreate else { return nil }
    let tags = Wrapped.Array(objCOwned: list).elements.map { UnsafeRawPointer(bitPattern: UInt($0.double ?? 0)) }
    return create(nil, tags, tags.count, nil)
}

/// CoreFoundation's and Foundation's C functions as they are called here.
enum Foundation {
    private static func bind<T>(_ library: String, _ name: String) -> T? {
        CoreTextEngine.host.symbol("/System/Library/Frameworks/\(library).framework/\(library)", name).map { unsafeBitCast($0, to: T.self) }
    }

    static let arrayCreate: (@convention(c) (UnsafeRawPointer?, UnsafePointer<UnsafeRawPointer?>?, Int, UnsafeRawPointer?) -> ObjectRef?)?
        = bind("CoreFoundation", "_CFArrayCreate")
    static let characterSetCreate: (@convention(c) (UnsafeRawPointer?) -> ObjectRef?)? = bind("CoreFoundation", "_CFCharacterSetCreateMutable")
    static let characterSetAdd: (@convention(c) (ObjectRef?, PerryCFRange) -> Void)? = bind("CoreFoundation", "_CFCharacterSetAddCharactersInRange")
    static let copyLanguages: (@convention(c) (UnsafePointer<UInt32>?, Int) -> ObjectRef?)? = bind("Foundation", "_perry_icu_copy_languages")
}

extension ProviderFont {
    /// The first and last of each range of characters its face has.
    var characterRanges: [UInt32] {
        guard let data = cgFont.flatMap({ Graphics.copyCharacterRanges?($0) }).map({ Wrapped.Data(objCOwned: $0) }), let bytes = data.bytes() else { return [] }
        return Array(UnsafeRawBufferPointer(start: bytes, count: Int(data.length())).bindMemory(to: UInt32.self))
    }
}

/// The characters the face's character map has (+1), and those Core Text
/// draws nothing for in any font: tabs and the ends of lines.
@c(_CTFontCopyCharacterSet)
public func CTFontCopyCharacterSet(_ font: ObjectRef?) -> ObjectRef? {
    guard let font = ProviderFont(font), let add = Foundation.characterSetAdd, let set = Foundation.characterSetCreate?(nil) else { return nil }
    let ranges = font.characterRanges
    for index in stride(from: 0, to: ranges.count - 1, by: 2) {
        add(set, PerryCFRange(location: Int(ranges[index]), length: Int(ranges[index + 1] - ranges[index]) + 1))
    }
    for (first, count) in [(0x09, 2), (0x0D, 1), (0xA0, 1), (0x2028, 2)] { add(set, PerryCFRange(location: first, length: count)) }
    return set
}

/// The languages (+1) whose letters, by ICU, the font has all of.
@c(_CTFontCopySupportedLanguages)
public func CTFontCopySupportedLanguages(_ font: ObjectRef?) -> ObjectRef? {
    guard let font = ProviderFont(font) else { return nil }
    let ranges = font.characterRanges
    return Foundation.copyLanguages?(ranges, ranges.count / 2) ?? Wrapped.MutableArray.empty().objCOwnedReturnValue()
}

/// The Mac's encoding for what OS/2's code pages say the font is for;
/// kCFStringEncodingUnicode for one that says nothing.
@c(_CTFontGetStringEncoding)
public func CTFontGetStringEncoding(_ font: ObjectRef?) -> UInt32 {
    guard let font = ProviderFont(font), !font.about.isSystem, let os2 = font.tables?.table("OS/2"), os2.u16(0) ?? 0 >= 1,
          let pages = os2.u32(78) else { return 0x100 }
    // Latin is for a font that has Mac Roman's letters.
    let ranges = font.characterRanges
    let isRoman = ([0x7A, 0xC4, 0x153, 0x2202] as [UInt32]).allSatisfy { letter in
        stride(from: 0, to: ranges.count - 1, by: 2).contains { UInt32(ranges[$0]) <= letter && letter <= UInt32(ranges[$0 + 1]) }
    }
    // Japanese, simplified and traditional Chinese, Korean; then Latin.
    for (bit, encoding) in [(17, 1), (18, 25), (20, 2), (19, 3), (29, 0), (0, 0), (2, 7), (3, 6), (4, 35), (5, 5), (6, 4), (16, 21)] as [(UInt32, UInt32)]
    where pages & 1 << bit != 0 && (encoding != 0 || isRoman) { return encoding }
    return 0x100
}

// MARK: - Variations

/// The axes of the face's fvar table (+1); NULL for a face that has none.
@c(_CTFontCopyVariationAxes)
public func CTFontCopyVariationAxes(_ font: ObjectRef?) -> ObjectRef? {
    guard let axes = ProviderFont(font)?.tables?.axes, !axes.isEmpty else { return nil }
    return Wrapped.MutableArray.of(axes.map { axis in
        let dictionary = Wrapped.MutableDictionary.of([
            ("NSCTVariationAxisIdentifier", .number(Int(axis.tag))), ("NSCTVariationAxisMinimumValue", .number(axis.minimum)),
            ("NSCTVariationAxisMaximumValue", .number(axis.maximum)), ("NSCTVariationAxisDefaultValue", .number(axis.defaultValue)),
            ("NSCTVariationAxisFlags", .number(axis.flags)),
        ])
        if axis.flags & 1 != 0 { dictionary.set(.number(1), forKey: "NSCTVariationAxisHidden") }
        if let name = axis.name { dictionary.set(.string(name), forKey: "NSCTVariationAxisName") }
        return dictionary
    }).objCOwnedReturnValue()
}

/// CTFontCopyVariationAxes as it is inside CoreText, which Chromium calls
/// for the axes without their names being localized.
@c(_CTFontCopyVariationAxesInternal)
public func CTFontCopyVariationAxesInternal(_ font: ObjectRef?) -> ObjectRef? { CTFontCopyVariationAxes(font) }

/// Where the font is on its axes (+1), but for those at their defaults; its
/// size within an optical size axis, which isn't set otherwise. NULL for a
/// font that has no axes.
@c(_CTFontCopyVariation)
public func CTFontCopyVariation(_ font: ObjectRef?) -> ObjectRef? {
    guard let font = ProviderFont(font), let tables = font.tables, !tables.axes.isEmpty else { return nil }
    let variation = Wrapped.MutableDictionary.empty()
    for (axis, value) in zip(tables.axes, tables.location) {
        var value = value
        if axis.string == "opsz", value == axis.defaultValue { value = min(max(font.about.size, axis.minimum), axis.maximum) }
        if value != axis.defaultValue { variation.set(.number(value), for: .number(Int(axis.tag))) }
    }
    return variation.objCOwnedReturnValue()
}
