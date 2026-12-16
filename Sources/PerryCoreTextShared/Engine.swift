import CPerryGeometry
import Glibc
import PerryObjCInterop
import SwiftText

// Core Text over SwiftText, for AppKit's and UIKit's providers: shaped
// lines, with fallback fonts and text of both directions in order. A
// provider's CTLine, CTRun and CTTypesetter objects hold an EngineLine,
// EngineRun and EngineText when PERRY_CORETEXT_ENGINE is 1, and lay text out
// themselves, a glyph a character, when it isn't. Each provider links its
// own copy of this module, as it does of PerryObjCInterop.

#if _pointerBitWidth(_32)
public typealias CGFloat = Float
#else
public typealias CGFloat = Double
#endif

/// An object of a C function's.
public typealias ObjectRef = UnsafeMutableRawPointer

/// What differs between the providers: a CTFont is an NSFont in one and a
/// UIFont in the other, and each has its own descriptors and paragraph styles.
public protocol CoreTextHost: Sendable {
    /// A symbol of another library, by install name.
    func symbol(_ library: String, _ name: String) -> UnsafeMutableRawPointer?

    // Fonts (Fonts.swift).

    /// What a font is; nil for an object that isn't one.
    func describe(_ font: NSObject) -> FontDescription?

    /// The font of a PostScript name, or of one the provider has a font of
    /// its own for.
    func font(named name: String, size: Double, settings: FontSettings) -> NSObject

    /// A font at another size or with other settings.
    func font(_ font: NSObject, size: Double, settings: FontSettings) -> NSObject

    /// A font with bold and italic as given, of the provider's own.
    func font(_ font: NSObject, traits: UInt32, size: Double) -> NSObject

    /// The system's font.
    func systemFont(size: Double, bold: Bool, italic: Bool) -> NSObject

    /// The font the provider has for a descriptor no font there is matches:
    /// the system's, a text style's, and those drawn in another's face.
    func font(descriptor: NSObject, size: Double) -> NSObject

    /// Whether a name or family is of a font the system would have, which
    /// another's face is drawn for.
    func standsIn(for name: String) -> Bool

    // Descriptors (FontDescriptors.swift).

    /// A new descriptor with a dictionary's attributes.
    func descriptor(attributes: NSObject) -> NSObject

    /// The attributes a descriptor has; nil for an object that isn't one.
    func attributes(descriptor: NSObject) -> NSObject?

    /// The same with those that are there without being said.
    func allAttributes(descriptor: NSObject) -> NSObject?

    /// Whether a descriptor is of the system's font or a text style's.
    func isSystem(descriptor: NSObject) -> Bool

    /// An attribute of such a descriptor that it doesn't say itself.
    func attribute(_ key: String, descriptor: NSObject) -> NSObject?

    /// The attributes of a font's descriptor, but for its settings'.
    func attributes(font: NSObject) -> NSObject

    /// The name of one of ATS' fonts, and a font's number there, 0 for none.
    func platformFont(_ number: UInt32) -> String?
    func platformFont(named name: String) -> UInt32

    /// A paragraph style's settings.
    func paragraph(_ style: NSObject) -> EngineParagraph

    /// What an NSTextTab has, nil for another object; and a new one.
    func tab(_ object: NSObject) -> EngineParagraph.Tab?
    func tab(_ tab: EngineParagraph.Tab) -> NSObject

    /// A run delegate's width, ascent and descent; nil for another object.
    func delegate(_ object: NSObject) -> (width: Double, metrics: EngineMetrics)?

    /// A glyph info's glyph and the string it stands for; nil for another
    /// object.
    func glyphInfo(_ object: NSObject) -> (glyph: UInt16, baseString: String)?
}

extension CoreTextHost {
    public func allAttributes(descriptor: NSObject) -> NSObject? { attributes(descriptor: descriptor) ?? Wrapped.MutableDictionary.empty() }
    public func platformFont(_ number: UInt32) -> String? { nil }
    public func platformFont(named name: String) -> UInt32 { 0 }
}

public struct EngineMetrics: Sendable {
    public var ascent: Double
    public var descent: Double
    public var leading: Double

    public init(ascent: Double, descent: Double, leading: Double) {
        (self.ascent, self.descent, self.leading) = (ascent, descent, leading)
    }
}

public enum CoreTextEngine {
    /// Whether lines are the engine's: PERRY_CORETEXT_ENGINE set, and not to
    /// 0. Off otherwise, while apps are compared.
    public static let isOn: Bool = getenv("PERRY_CORETEXT_ENGINE").map { String(cString: $0) != "0" } ?? false

    /// Set when the provider starts, once it can define classes.
    nonisolated(unsafe) public static var host: (any CoreTextHost)! {
        didSet {
            registerConstants()
            CTFontCollection.defineObjCClass()
        }
    }

    private static func registerConstants() { ObjCConstantExports.shared.register([CoreTextFontConstants.self]) }

    /// A font constant, which the loader may ask for before the provider
    /// starts.
    public static func constant(_ symbol: String) -> UnsafeMutableRawPointer? {
        guard symbol.hasPrefix("_kCTFont") else { return nil }
        registerConstants()
        return ObjCConstantExports.shared.symbol(symbol)
    }
}

// MARK: - CoreGraphics

enum Graphics {
    typealias Ref = UnsafeMutableRawPointer?
    static let library = "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics"

    private static func bind<T>(_ name: String, _ type: T.Type = T.self) -> T? {
        let host = CoreTextEngine.host!
        return (host.symbol(library, "perry_native_" + name) ?? host.symbol(library, "_" + name)).map { unsafeBitCast($0, to: T.self) }
    }

    static let copyLocation: (@convention(c) (Ref) -> Ref)? = bind("perry_cgfont_copy_location")
    static let copyFontForCharacter: (@convention(c) (Ref, UInt32) -> Ref)? = bind("perry_fontconfig_copy_font_for_character")
    static let createWithFontName: (@convention(c) (Ref) -> Ref)? = bind("CGFontCreateWithFontName")
    static let unitsPerEm: (@convention(c) (Ref) -> Int32)? = bind("CGFontGetUnitsPerEm")
    static let ascent: (@convention(c) (Ref) -> Int32)? = bind("CGFontGetAscent")
    static let descent: (@convention(c) (Ref) -> Int32)? = bind("CGFontGetDescent")
    static let leading: (@convention(c) (Ref) -> Int32)? = bind("CGFontGetLeading")
    static let glyphCount: (@convention(c) (Ref) -> Int)? = bind("CGFontGetNumberOfGlyphs")
    static let fontBBox: (@convention(c) (Ref) -> CGRect)? = bind("CGFontGetFontBBox")
    static let glyphAdvances: (@convention(c) (Ref, UnsafePointer<UInt16>?, Int, UnsafeMutablePointer<Int32>?) -> Bool)?
        = bind("CGFontGetGlyphAdvances")
    static let glyphForCharacter: (@convention(c) (Ref, UInt32) -> UInt16)? = bind("perry_cgfont_glyph_for_character")
    static let glyphWithName: (@convention(c) (Ref, Ref) -> UInt16)? = bind("CGFontGetGlyphWithGlyphName")
    static let copyGlyphName: (@convention(c) (Ref, UInt16) -> Ref)? = bind("CGFontCopyGlyphNameForGlyph")
    static let pathForGlyph: (@convention(c) (Ref, UInt16, CGFloat, UnsafePointer<CGAffineTransform>?) -> Ref)?
        = bind("perry_cgfont_create_path_for_glyph")
    static let copyPostScriptName: (@convention(c) (Ref) -> Ref)? = bind("CGFontCopyPostScriptName")
    static let copyDrawingName: (@convention(c) (Ref) -> Ref)? = bind("perry_cgfont_copy_drawing_name")
    static let copyVariedName: (@convention(c) (Ref, UnsafePointer<UInt32>?, UnsafePointer<Double>?, Int) -> Ref)?
        = bind("perry_cgfont_copy_varied_name")
    static let copyPath: (@convention(c) (Ref) -> Ref)? = bind("perry_cgfont_copy_path")
    static let copyTableTags: (@convention(c) (Ref) -> Ref)? = bind("perry_cgfont_copy_table_tags")
    static let copyCharacterRanges: (@convention(c) (Ref) -> Ref)? = bind("perry_cgfont_copy_character_ranges")
    static let register: (@convention(c) (Ref) -> Bool)? = bind("perry_cgfont_register")
    static let unregister: (@convention(c) (Ref) -> Bool)? = bind("perry_cgfont_unregister")

    // The fonts there are.
    static let fontGeneration: (@convention(c) () -> Int)? = bind("perry_fontconfig_generation")
    static let copyFonts: (@convention(c) () -> Ref)? = bind("perry_fontconfig_copy_fonts")
    static let hasFont: (@convention(c) (Ref) -> Bool)? = bind("perry_fontconfig_has_font")
    static let copyFallbacks: (@convention(c) (Ref) -> Ref)? = bind("perry_fontconfig_copy_fallbacks")
    static let copyFaces: (@convention(c) (Ref) -> Ref)? = bind("perry_fontfile_copy_faces")
    static let copyFacesOfData: (@convention(c) (Ref) -> Ref)? = bind("perry_fontdata_copy_faces")
    static let setRegistered: (@convention(c) (Ref, Bool) -> Int32)? = bind("perry_fontfile_set_registered")
    static let copyRegistered: (@convention(c) () -> Ref)? = bind("perry_fontfile_copy_registered")

    static let getTextMatrix: (@convention(c) (Ref) -> CGAffineTransform)? = bind("CGContextGetTextMatrix")
    static let setTextMatrix: (@convention(c) (Ref, CGAffineTransform) -> Void)? = bind("CGContextSetTextMatrix")
    static let glyphBBoxes: (@convention(c) (Ref, UnsafePointer<UInt16>?, Int, UnsafeMutablePointer<CGRect>?) -> Bool)?
        = bind("CGFontGetGlyphBBoxes")
    static let setFont: (@convention(c) (Ref, Ref) -> Void)? = bind("CGContextSetFont")
    static let setFontSize: (@convention(c) (Ref, CGFloat) -> Void)? = bind("CGContextSetFontSize")
    static let showGlyphs: (@convention(c) (Ref, UnsafePointer<UInt16>?, UnsafePointer<CGPoint>?, Int) -> Void)?
        = bind("CGContextShowGlyphsAtPositions")
    static let copyTable: (@convention(c) (Ref, UInt32) -> Ref)? = bind("CGFontCopyTableForTag")
    static let saveGState: (@convention(c) (Ref) -> Void)? = bind("CGContextSaveGState")
    static let restoreGState: (@convention(c) (Ref) -> Void)? = bind("CGContextRestoreGState")
    static let translateCTM: (@convention(c) (Ref, CGFloat, CGFloat) -> Void)? = bind("CGContextTranslateCTM")
    static let getCTM: (@convention(c) (Ref) -> CGAffineTransform)? = bind("CGContextGetCTM")
    static let fillRect: (@convention(c) (Ref, CGRect) -> Void)? = bind("CGContextFillRect")
    static let clipToRect: (@convention(c) (Ref, CGRect) -> Void)? = bind("CGContextClipToRect")
    static let rotateCTM: (@convention(c) (Ref, CGFloat) -> Void)? = bind("CGContextRotateCTM")
    static let setTextPosition: (@convention(c) (Ref, CGFloat, CGFloat) -> Void)? = bind("CGContextSetTextPosition")
    static let getTextPosition: (@convention(c) (Ref) -> CGPoint)? = bind("CGContextGetTextPosition")
    static let setTextDrawingMode: (@convention(c) (Ref, Int32) -> Void)? = bind("CGContextSetTextDrawingMode")
    static let setLineWidth: (@convention(c) (Ref, CGFloat) -> Void)? = bind("CGContextSetLineWidth")
    static let strokeLineSegments: (@convention(c) (Ref, UnsafePointer<CGPoint>?, Int) -> Void)? = bind("CGContextStrokeLineSegments")
    static let pathApply: (@convention(c) (Ref, UnsafeMutableRawPointer?,
                                           @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer?) -> Void) -> Void)?
        = bind("CGPathApply")
}

// MARK: - Fonts

/// The CGFonts fonts are drawn in, by the names CoreGraphics finds them by:
/// the same one each time, until the fonts there are change, and never freed.
public enum DrawnFonts {
    nonisolated(unsafe) private static var fonts: [String: UnsafeMutableRawPointer] = [:]
    nonisolated(unsafe) private static var generation = 0
    private static let lock = Lock()

    public static func cgFont(named name: String) -> UnsafeMutableRawPointer? {
        lock.withLock {
            let current = Graphics.fontGeneration?() ?? 0
            if current != generation { (fonts, generation) = ([:], current) }
            if let font = fonts[name] { return font }
            func make(_ name: String) -> UnsafeMutableRawPointer? {
                let string = name.objCOwnedReturnValue()
                defer { ObjCRuntime.release(string) }
                return Graphics.createWithFontName?(string)
            }
            guard let font = make(name) ?? make("sans-serif") else { return nil }
            fonts[name] = font
            return font
        }
    }

    /// The family the system font is drawn in: Inter, which is drawn after
    /// Apple's San Francisco, when FontConfig has it, and DejaVu Sans, which
    /// Perry's packages install, otherwise.
    public static let systemFamily: String = {
        guard let font = cgFont(named: "Inter"), let name = Graphics.copyPostScriptName?(font) else { return "DejaVu Sans" }
        return Wrapped.string(owned: name).hasPrefix("Inter") ? "Inter" : "DejaVu Sans"
    }()
}

/// The engine's faces, each opened once from the file CoreGraphics draws it
/// from, so that glyphs measured are the glyphs drawn.
enum Faces {
    /// A face, the CGFont it is drawn in and its PostScript name, if it was
    /// found by one.
    struct Entry: @unchecked Sendable {
        let face: FontFace
        let cgFont: UnsafeMutableRawPointer
        var name: String?
    }

    private struct State {
        var generation = 0
        var byFont: [UnsafeMutableRawPointer: Entry?] = [:]
        var byName: [String: Entry?] = [:]
        var byFace: [FontFace: Entry] = [:]
    }
    nonisolated(unsafe) private static var state = State()
    private static let lock = Lock()

    static func entry(_ cgFont: UnsafeMutableRawPointer) -> Entry? {
        lock.withLock {
            if let known = state.byFont[cgFont] { return known }
            let entry = open(cgFont).map { Entry(face: $0, cgFont: cgFont, name: nil) }
            state.byFont[cgFont] = .some(entry)
            if let entry { state.byFace[entry.face] = entry }
            return entry
        }
    }

    static func entry(named name: String) -> Entry? {
        lock.withLock {
            let generation = Graphics.fontGeneration?() ?? 0
            if state.generation != generation { (state.byName, state.generation) = ([:], generation) }
            if let known = state.byName[name] { return known }
            let string = name.objCOwnedReturnValue()
            defer { ObjCRuntime.release(string) }
            // The CGFont is kept for good, as its face is.
            var entry = Graphics.createWithFontName?(string).flatMap { self.entry($0) }
            entry?.name = name
            state.byName[name] = .some(entry)
            if let entry { state.byFace[entry.face] = entry }
            return entry
        }
    }

    /// What a face the engine gives back was opened for.
    static func entry(_ face: FontFace) -> Entry? { lock.withLock { state.byFace[face] } }

    private static func open(_ cgFont: UnsafeMutableRawPointer) -> FontFace? {
        guard let location = Graphics.copyLocation?(cgFont) else { return nil }
        let parts = Wrapped.Array(objCOwned: location).elements
        guard parts.count == 3 else { return nil }
        var variations: [String: Double] = [:]
        for axis in String(objCArgument: parts[2].objcObject).split(separator: ",") {
            let pair = axis.split(separator: "=")
            if pair.count == 2, let value = Double(String(pair[1])) { variations[String(pair[0])] = value }
        }
        // The index's high half names a variable font's instance, whose axes
        // are in the variations.
        let index = Int(Wrapped.Number(parts[1].objcObject).doubleValue()) & 0xFFFF
        return try? FontFace(path: String(objCArgument: parts[0].objcObject), index: index, variations: variations)
    }
}

/// Finds the font a character is drawn in when its own font lacks it, by
/// the PostScript name CoreGraphics then finds it by.
final class Fallback: FontFallback, @unchecked Sendable {
    private struct Request: Hashable {
        let character: Character
        let face: FontFace
    }
    private var answers: [Request: FontFace?] = [:]
    private var generation = 0
    private let lock = Lock()

    /// The faces a font's own cascade list puts before any other.
    private let cascades: [FontFace: [FontFace]]

    init(cascades: [FontFace: [FontFace]] = [:]) { self.cascades = cascades }

    func face(for character: Character, insteadOf face: FontFace, language: String?) -> FontFace? {
        lock.withLock {
            let current = Graphics.fontGeneration?() ?? 0
            if current != generation { (answers, generation) = ([:], current) }
            let request = Request(character: character, face: face)
            if let known = answers[request] { return known }
            let answer = find(character, face)
            answers[request] = .some(answer)
            return answer
        }
    }

    private func find(_ character: Character, _ face: FontFace) -> FontFace? {
        if let found = cascades[face]?.first(where: { $0.covers(character) }) { return found }
        let family = face.familyName.objCOwnedReturnValue()
        defer { ObjCRuntime.release(family) }
        guard let scalar = character.unicodeScalars.first, let name = Graphics.copyFontForCharacter?(family, scalar.value) else { return nil }
        defer { ObjCRuntime.release(name) }
        guard let found = Faces.entry(named: String(objCArgument: name))?.face, found.covers(character) else { return nil }
        return found
    }
}

// MARK: - Words

/// The starts of words in Thai, Lao, Khmer and Burmese, by ICU's
/// dictionaries, which Foundation has.
enum Words {
    private typealias LineBreaks = @convention(c) (UnsafePointer<UInt16>?, Int, UnsafeMutablePointer<Int>?) -> Int
    private static let lineBreaks: LineBreaks? = CoreTextEngine.host
        .symbol("/System/Library/Frameworks/Foundation.framework/Foundation", "_perry_icu_line_breaks")
        .map { unsafeBitCast($0, to: LineBreaks.self) }

    static func starts(_ units: [UInt16]) -> [Int] {
        guard let lineBreaks, !units.isEmpty else { return [] }
        var starts = [Int](repeating: 0, count: units.count)
        let count = lineBreaks(units, units.count, &starts)
        return Array(starts.prefix(count))
    }
}

// MARK: - Foundation

/// Foundation's classes as they are called here. The providers have wrappers
/// of their own by the classes' names.
enum Wrapped {
    @ObjCWrapper("NSArray")
    class Array: NSObject {
        @ObjCMethod("count") func count() -> UInt
        @ObjCMethod("objectAtIndex:") func object(at index: UInt) -> NSObject
        var elements: [NSObject] { (0 ..< count()).map { object(at: $0) } }
    }

    /// A string a C function gave its caller.
    static func string(owned string: UnsafeMutableRawPointer) -> String {
        defer { ObjCRuntime.release(string) }
        return String(objCArgument: string)
    }

    @ObjCWrapper("NSMutableArray")
    class MutableArray: Array {
        @ObjCClassMethod("array") static func empty() -> MutableArray
        @ObjCMethod("addObject:") func add(_ object: NSObject)

        static func of(_ objects: [NSObject]) -> MutableArray {
            let array = empty()
            objects.forEach(array.add)
            return array
        }
    }

    @ObjCWrapper("NSData")
    class Data: NSObject {
        @ObjCMethod("length") func length() -> UInt
        @ObjCMethod("bytes") func bytes() -> UnsafeMutableRawPointer?
        @ObjCClassMethod("dataWithBytes:length:") static func make(bytes: UnsafeRawPointer?, length: UInt) -> Data

        var array: [UInt8] { Swift.Array(UnsafeRawBufferPointer(start: bytes(), count: Int(length()))) }
    }

    @ObjCWrapper("NSNumber")
    class Number: NSObject {
        @ObjCMethod("doubleValue") func doubleValue() -> Double
        @ObjCMethod("integerValue") func integerValue() -> Int
        @ObjCClassMethod("numberWithDouble:") static func make(double: Double) -> Number
        @ObjCClassMethod("numberWithLongLong:") static func make(integer: Int64) -> Number
    }

    @ObjCWrapper("NSDictionary")
    class Dictionary: NSObject {
        @ObjCMethod("objectForKey:") func object(forKey key: String) -> NSObject?
        @ObjCMethod("allKeys") func allKeys() -> Array
        @ObjCMethod("objectForKey:") func object(for key: NSObject) -> NSObject?
    }

    @ObjCWrapper("NSMutableDictionary")
    class MutableDictionary: Dictionary {
        @ObjCClassMethod("dictionary") static func empty() -> MutableDictionary
        @ObjCMethod("addEntriesFromDictionary:") func addEntries(from other: NSObject)
        @ObjCMethod("setObject:forKey:") func set(_ object: NSObject, forKey key: String)
        @ObjCMethod("setObject:forKey:") func set(_ object: NSObject, for key: NSObject)
        @ObjCMethod("removeObjectForKey:") func remove(_ key: String)

        static func of(_ entries: [(String, NSObject)]) -> MutableDictionary {
            let dictionary = empty()
            for (key, value) in entries { dictionary.set(value, forKey: key) }
            return dictionary
        }

        /// A copy of another, to change.
        static func of(_ other: NSObject?) -> MutableDictionary {
            let dictionary = empty()
            if let other { dictionary.addEntries(from: other) }
            return dictionary
        }
    }

    @ObjCWrapper("NSCharacterSet")
    class CharacterSet: NSObject {
        @ObjCMethod("characterIsMember:") func contains(_ character: UInt16) -> Bool
    }

    @ObjCWrapper("NSString")
    class Text: NSObject {
        @ObjCMethod("compare:options:") func compare(_ other: NSObject, options: UInt) -> Int
    }

    @ObjCWrapper("NSSet")
    class Set: NSObject {
        @ObjCMethod("allObjects") func allObjects() -> Array
        @ObjCMethod("containsObject:") func contains(_ object: NSObject) -> Bool
    }

    @ObjCWrapper("NSURL")
    class URL: NSObject {
        @ObjCClassMethod("fileURLWithPath:") static func make(path: String) -> NSObject?
        @ObjCMethod("path") func path() -> String?
    }

    @ObjCWrapper("NSError")
    class Error: NSObject {
        @ObjCClassMethod("errorWithDomain:code:userInfo:") static func make(domain: String, code: Int, userInfo: NSObject?) -> NSObject
    }

    @ObjCWrapper("NSLocale")
    class Locale: NSObject {
        @ObjCClassMethod("preferredLanguages") static func preferredLanguages() -> Array
    }

    @ObjCWrapper("NSNotificationCenter")
    class NotificationCenter: NSObject {
        @ObjCClassMethod("defaultCenter") static func standard() -> NotificationCenter
        @ObjCMethod("postNotificationName:object:") func post(_ name: String, object: NSObject?)
    }
}

extension NSObject {
    @ObjCMethod("isEqual:") func isEqual(to other: NSObject) -> Bool

    static func string(_ value: String) -> NSObject { NSObject(objCReturnValue: value.objCArgument()) }
    static func number(_ value: Int) -> NSObject { Wrapped.Number.make(integer: Int64(value)) }
    static func number(_ value: Double) -> NSObject { Wrapped.Number.make(double: value) }

    /// A string's text, and a number's value; nil for an object that has none.
    var text: String { String(objCArgument: objcObject) }
    var double: Double? { self.as(Wrapped.Number.self)?.doubleValue() }
}

/// A recursive mutex.
final class Lock: @unchecked Sendable {
    private let mutex = UnsafeMutablePointer<pthread_mutex_t>.allocate(capacity: 1)

    init() {
        var attributes = pthread_mutexattr_t()
        pthread_mutexattr_init(&attributes)
        pthread_mutexattr_settype(&attributes, Int32(PTHREAD_MUTEX_RECURSIVE))
        pthread_mutex_init(mutex, &attributes)
        pthread_mutexattr_destroy(&attributes)
    }

    deinit {
        pthread_mutex_destroy(mutex)
        mutex.deallocate()
    }

    func withLock<T>(_ body: () throws -> T) rethrows -> T {
        pthread_mutex_lock(mutex)
        defer { pthread_mutex_unlock(mutex) }
        return try body()
    }
}
