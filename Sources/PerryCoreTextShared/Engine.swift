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
typealias CGFloat = Float
#else
typealias CGFloat = Double
#endif

/// What differs between the providers: a CTFont is an NSFont in one and a
/// UIFont in the other, and each has its own paragraph styles.
public protocol CoreTextHost: Sendable {
    /// A symbol of another library, by install name.
    func symbol(_ library: String, _ name: String) -> UnsafeMutableRawPointer?

    /// The font of a string's attribute, or the default one for nil or an
    /// object that isn't a font, and the size it is drawn at.
    func font(_ object: NSObject?) -> (font: NSObject, size: Double)

    /// The CGFont a font is drawn in, which must be the same object each
    /// time and never freed.
    func face(of font: NSObject) -> UnsafeMutableRawPointer?

    /// The font by a PostScript name that stands in for `font`, at its size.
    func font(named name: String, insteadOf font: NSObject) -> NSObject

    /// What CTFontGetAscent, CTFontGetDescent and CTFontGetLeading give.
    func metrics(of font: NSObject) -> EngineMetrics

    /// A font's PostScript name.
    func name(of font: NSObject) -> String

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

    /// Set when the provider starts.
    nonisolated(unsafe) public static var host: (any CoreTextHost)!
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
    private let lock = Lock()

    func face(for character: Character, insteadOf face: FontFace, language: String?) -> FontFace? {
        lock.withLock {
            let request = Request(character: character, face: face)
            if let known = answers[request] { return known }
            let answer = find(character, face)
            answers[request] = .some(answer)
            return answer
        }
    }

    private func find(_ character: Character, _ face: FontFace) -> FontFace? {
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

    @ObjCWrapper("NSMutableArray")
    class MutableArray: Array {
        @ObjCClassMethod("array") static func empty() -> MutableArray
        @ObjCMethod("addObject:") func add(_ object: NSObject)
    }

    @ObjCWrapper("NSData")
    class Data: NSObject {
        @ObjCMethod("length") func length() -> UInt
        @ObjCMethod("bytes") func bytes() -> UnsafeMutableRawPointer?
    }

    @ObjCWrapper("NSNumber")
    class Number: NSObject {
        @ObjCMethod("doubleValue") func doubleValue() -> Double
        @ObjCMethod("integerValue") func integerValue() -> Int
    }

    @ObjCWrapper("NSDictionary")
    class Dictionary: NSObject {
        @ObjCMethod("objectForKey:") func object(forKey key: String) -> NSObject?
    }

    @ObjCWrapper("NSMutableDictionary")
    class MutableDictionary: Dictionary {
        @ObjCClassMethod("dictionary") static func empty() -> MutableDictionary
        @ObjCMethod("addEntriesFromDictionary:") func addEntries(from other: NSObject)
        @ObjCMethod("setObject:forKey:") func set(_ object: NSObject, forKey key: String)
    }

    @ObjCWrapper("NSCharacterSet")
    class CharacterSet: NSObject {
        @ObjCMethod("characterIsMember:") func contains(_ character: UInt16) -> Bool
    }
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
