import CPerryGeometry
import Glibc
import PerryCoreTextShared
import PerryObjCInterop

// Core Text for Mac apps, which bind it to ApplicationServices: a CTFont is
// an NSFont, as they are toll-free bridged on macOS, and its functions are
// PerryCoreTextShared's, over AppKitCoreTextHost. A CTLine is an
// attributed string's runs, drawn through CoreGraphics' text functions at the
// context's text position; its glyph runs, typesetters and truncated lines
// are in CoreTextRuns.swift. With PERRY_CORETEXT_ENGINE=1 a line is the
// shared engine's instead (PerryCoreTextShared), which shapes its text.

enum CoreText {
    static func font(_ object: UnsafeMutableRawPointer?) -> NSFont? {
        object.flatMap { NSObject(objCArgument: $0).as(NSFont.self) }
    }
}

@ObjCConstants
enum CoreTextConstants {
    static let kCTFontAttributeName = "NSFont"
    static let kCTForegroundColorAttributeName = "CTForegroundColor"
    static let kCTForegroundColorFromContextAttributeName = "CTForegroundColorFromContext"
    static let kCTGlyphInfoAttributeName = "NSGlyphInfo"
    static let kCTKernAttributeName = "NSKern"
    static let kCTTrackingAttributeName = "CTTracking"
    static let kCTLigatureAttributeName = "NSLigature"
    static let kCTLanguageAttributeName = "NSLanguage"
    static let kCTParagraphStyleAttributeName = "NSParagraphStyle"
    static let kCTFontLegibilityWeightAttribute = "NSCTFontLegibilityWeightAttribute"
    static let kCTFontUIFontDesignTrait = "NSCTFontUIFontDesignTrait"
    static let kCTFontUIFontDesignDefault = "NSCTFontUIFontDesignDefault"
    static let kCTFontUIFontDesignMonospaced = "NSCTFontUIFontDesignMonospaced"
    static let kCTFontUIFontDesignRounded = "NSCTFontUIFontDesignRounded"
    static let kCTFontUIFontDesignSerif = "NSCTFontUIFontDesignSerif"
    // Typesetter options. Text is laid out bounded or not; the embedding
    // level is for the engine's typesetters.
    static let kCTTypesetterOptionAllowUnboundedLayout = "CTTypesetterOptionAllowUnboundedLayout"
    static let kCTTypesetterOptionForcedEmbeddingLevel = "CTTypesetterOptionForcedEmbeddingLevel"
}

// AppKit's stand-in system fonts have no oversized-character table.
@c(_CTFontCopySystemUIFontExcessiveLineHeightCharacterSet)
public func CTFontCopySystemUIFontExcessiveLineHeightCharacterSet() -> ObjectRef? { nil }

// MARK: - Lines

/// A line of an attributed string: its runs, each in one font and color.
/// A run's color is a CGColor (kCTForegroundColorAttributeName) or NSColor
/// (NSForegroundColorAttributeName), defaulting to black. The context's fill
/// is used only when kCTForegroundColorFromContextAttributeName is true.
@ObjCClass("PerryCTLine")
final class CTLine: NSObject {
    @ObjCMethod("_cfTypeID") func cfTypeID() -> UInt { CoreTextTypeIDs.line }

    struct Run {
        // Keep line endings in the source range for indexing, but give
        // them no ink or advance, matching the glyph-run layout.
        var visibleText: String {
            text.contains(where: { $0.isNewline }) ? text.filter { !$0.isNewline } : text
        }

        var text: String
        var font: NSFont
        var cgColor: NSObject?
        var color: NSColor?
        /// The attributes the string gives the run's text.
        var attributes: NSDictionary?
        /// The characters of the string the run stands for, by UTF-16
        /// index: its text's, or a truncation token's the ones it replaces.
        var location = 0
        var length = 0
        var isToken = false
    }

    /// The line shaped, when the engine is on; its runs are then left empty.
    var engine: EngineLine?

    var runs: [Run] = []
    /// The characters of its string the line was made from.
    var range: Range<Int> = 0..<0
    /// The runs as CTRun objects, made when first asked for.
    var glyphRuns: NSMutableArray?

    @ObjCMethod("init")
    public required override init() { super.init() }

    /// The UTF-16 units of an attributed string's text.
    static func units(_ attributed: UnsafeMutableRawPointer) -> [UInt16] {
        guard let stringObject = Send.object(attributed, "string") else { return [] }
        return Array(String(objCArgument: stringObject).utf16)
    }

    /// The runs of an attributed string's characters in `range`; Core
    /// Text's default font is Helvetica at 12 points.
    static func attributeRuns(of attributed: UnsafeMutableRawPointer, units: [UInt16], in range: Range<Int>) -> [Run] {
        typealias AttributesAt = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UInt, UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?
        let attributesAt = unsafeBitCast(ObjCRuntime.msgSend, to: AttributesAt.self)
        var runs: [Run] = []
        var location = range.lowerBound
        while location < range.upperBound {
            var effective = NSRange(location: 0, length: 0)
            let attributes = attributesAt(attributed, ObjCRuntime.selector("attributesAtIndex:effectiveRange:"), UInt(location), &effective)
                .map(NSObject.init)?.as(NSDictionary.self)
            let end = min(range.upperBound, max(location + 1, Int(effective.location + effective.length)))
            var run = Run(text: String(decoding: units[location..<end], as: UTF16.self), font: NSFont(name: "Helvetica", size: 12),
                          attributes: attributes, location: location, length: end - location)
            if let font = attributes?.object(forKey: "NSFont")?.as(NSFont.self) { run.font = font }
            let fromContext = attributes?.object(forKey: "CTForegroundColorFromContext")
            if !Send.bool(fromContext?.objcObject, "boolValue") {
                if let cgColor = attributes?.object(forKey: "CTForegroundColor") {
                    run.cgColor = cgColor
                } else {
                    run.color = attributes?.object(forKey: "NSColor")?.as(NSColor.self) ?? .blackColor()
                }
            }
            runs.append(run)
            location = end
        }
        return runs
    }

    /// A line of the runs of the string's characters in `range`, all of
    /// them for nil.
    static func make(_ attributed: UnsafeMutableRawPointer, range wanted: Range<Int>? = nil) -> CTLine {
        let text = CTLine.units(attributed)
        let range = wanted.map { $0.clamped(to: 0..<text.count) } ?? 0..<text.count
        return CTLine.make(runs: CTLine.attributeRuns(of: attributed, units: text, in: range), range: range)
    }

    static func make(_ engine: EngineLine) -> CTLine {
        let line = CTLine()
        (line.engine, line.range) = (engine, engine.range)
        return line
    }

    static func make(runs: [Run], range: Range<Int>) -> CTLine {
        let line = CTLine()
        line.runs = runs
        line.range = range
        return line
    }

    /// The parts of runs in a range of their string's characters; truncation
    /// tokens are left out.
    static func slice(_ runs: [Run], _ range: Range<Int>) -> [Run] {
        var sliced: [Run] = []
        for run in runs where !run.isToken {
            let start = max(run.location, range.lowerBound), end = min(run.location + run.length, range.upperBound)
            guard start < end else { continue }
            var part = run
            if start > run.location || end < run.location + run.length {
                let units = Array(run.text.utf16)
                part.text = String(decoding: units[(start - run.location)..<(end - run.location)], as: UTF16.self)
                (part.location, part.length) = (start, end - start)
            }
            sliced.append(part)
        }
        return sliced
    }

    static func line(_ object: UnsafeMutableRawPointer?) -> CTLine? {
        object.flatMap { NSObject(objCArgument: $0).as(CTLine.self) }
    }

    /// The line's width, and its greatest ascent and descent.
    var bounds: (width: CGFloat, ascent: CGFloat, descent: CGFloat) {
        var width: CGFloat = 0, ascent: CGFloat = 0, descent: CGFloat = 0
        for run in runs {
            width += Text.width(run.visibleText, font: run.font)
            ascent = max(ascent, CTFontGetAscent(run.font.objcObject))
            descent = max(descent, CTFontGetDescent(run.font.objcObject))
        }
        return (width, ascent, descent)
    }
}

@c(_CTLineCreateWithAttributedString)
public func CTLineCreateWithAttributedString(_ string: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let string else { return nil }
    if let text = CoreText.engineText(string) { return CTLine.make(text.line()).objCOwnedReturnValue() }
    return CTLine.make(string).objCOwnedReturnValue()
}

/// The line's ink, from the context's text position: its glyphs' outlines
/// in an engine's line, else from its descent to its ascent, over its width.
@DarwinC("_CTLineGetImageBounds")
public func CTLineGetImageBounds(_ line: UnsafeMutableRawPointer?, _ context: UnsafeMutableRawPointer?) -> CGRect {
    if let engine = CTLine.line(line)?.engine { return CoreText.image(engine.glyphBounds, in: context) }
    guard let bounds = CTLine.line(line)?.bounds else { return .zero }
    return CGRect(x: 0, y: -bounds.descent, width: bounds.width, height: bounds.ascent + bounds.descent)
}

@DarwinC("_CTLineGetTypographicBounds")
public func CTLineGetTypographicBounds(_ line: UnsafeMutableRawPointer?, _ ascent: UnsafeMutablePointer<CGFloat>?,
                                       _ descent: UnsafeMutablePointer<CGFloat>?, _ leading: UnsafeMutablePointer<CGFloat>?) -> Double {
    if let engine = CTLine.line(line)?.engine {
        let metrics = engine.metrics
        ascent?.pointee = CGFloat(metrics.ascent)
        descent?.pointee = CGFloat(metrics.descent)
        leading?.pointee = CGFloat(metrics.leading)
        return engine.width
    }
    guard let bounds = CTLine.line(line)?.bounds else { return 0 }
    ascent?.pointee = bounds.ascent
    descent?.pointee = bounds.descent
    leading?.pointee = 0
    return Double(bounds.width)
}

/// Draws the line with its baseline at the context's text position, through
/// its text matrix, and leaves the position after it.
@c(_CTLineDraw)
public func CTLineDraw(_ line: UnsafeMutableRawPointer?, _ context: UnsafeMutableRawPointer?) {
    guard let line = CTLine.line(line), let context, CG.ready else { return }
    if let engine = line.engine { return CoreText.draw(engine, in: context) }
    var position = CG.getTextPosition(context)
    for run in line.runs {
        let text = run.visibleText
        guard !text.isEmpty else { continue }
        CG.saveGState(context)
        if let cgColor = run.cgColor {
            CG.setFillColorWithColor(context, cgColor.objcObject)
        } else if let color = run.color {
            CG.setFill(context, color)
        }
        run.font.drawingName.withCString { CG.selectFont(context, $0, run.font.drawingSize, 1) }
        CG.setTextDrawingMode(context, 0)
        CG.setTextPosition(context, position.x, position.y)
        var utf8 = Array(text.utf8)
        utf8.withUnsafeMutableBufferPointer { buffer in
            buffer.baseAddress!.withMemoryRebound(to: CChar.self, capacity: buffer.count) { CG.showText(context, $0, buffer.count) }
        }
        position = CG.getTextPosition(context)
        CG.restoreGState(context)
    }
    CG.setTextPosition(context, position.x, position.y)
}
