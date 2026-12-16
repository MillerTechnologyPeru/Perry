import CPerryGeometry
import Glibc
import PerryCoreTextShared
import PerryObjCInterop

// CoreText's typesetting as UIKit's string drawing does it: a framesetter
// holds an attributed string, a frame that string laid out in a path's
// bounding box, and drawing a frame draws its lines in its first run's
// font, color and paragraph style, as NSAttributedString draws. Frames are
// drawn in CoreText's coordinates, y up, as apps flip their contexts for.
// With PERRY_CORETEXT_ENGINE=1 text is the shared engine's instead
// (PerryCoreTextShared), which shapes it, and a frame draws its lines.

/// A framesetter's or frame's attributed string, and a frame's box.
final class TypesetState: ObjectState {
    var string: NSAttributedString?
    var box: CGRect = .zero
    /// The part of the string a line sets, in UTF-16 units; nil for all.
    var range: (location: Int, length: Int)?
    /// A truncated line's token, set after its text.
    var suffix: NSAttributedString?
    /// A frame's lines and their origins, a line's runs, and a
    /// framesetter's typesetter, kept so what the functions return lives
    /// as long as the object.
    var lines: NSMutableArray?
    var origins: [CGPoint] = []
    var visibleLength = 0
    var runs: NSMutableArray?
    var typesetter: NSObject?
    /// A framesetter's or typesetter's string and a line, shaped, when the
    /// engine is on.
    var engineText: EngineText?
    var engineLine: EngineLine?
    /// A frame set by the engine, and the path and attributes it was made
    /// with.
    var engineFrame: EngineFrame?
    var path: NSObject?
    var frameAttributes: NSObject?
    required init() {}
}

enum Typesetting {
    static let states = StateTable<TypesetState>()

    /// The state of a framesetter or frame that holds a string.
    static func state(_ object: UnsafeMutableRawPointer?) -> (state: TypesetState, string: NSAttributedString)? {
        guard let object else { return nil }
        let state = states[object]
        return state.string.map { (state, $0) }
    }

    /// A new object of `cls` holding `string` in `box`, +1.
    static func make(_ cls: ObjCClass, _ string: NSAttributedString, box: CGRect = .zero) -> UnsafeMutableRawPointer {
        let object = cls.object.allocated().initialized()
        let state = states[object.objcObject]
        (state.string, state.box) = (string, box)
        return ObjCRuntime.retain(object.objcObject)!
    }
}

@ObjCClass("__NSCFFramesetter")
final class CTFramesetter: NSObject {
    @ObjCMethod("_cfTypeID") func cfTypeID() -> UInt { CoreTextTypeIDs.framesetter }

    @ObjCMethod("dealloc")
    func dealloc() {
        Typesetting.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: CTFramesetter.objCClass.pointer)
    }
}

@ObjCClass("__NSCFFrame")
final class CTFrame: NSObject {
    @ObjCMethod("_cfTypeID") func cfTypeID() -> UInt { CoreTextTypeIDs.frame }

    @ObjCMethod("dealloc")
    func dealloc() {
        Typesetting.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: CTFrame.objCClass.pointer)
    }
}

// MARK: Fonts

/// The font of that PostScript or family name, or the system font.
@c(_CTFontCreateWithName)
public func CTFontCreateWithName(_ name: UnsafeMutableRawPointer?, _ size: CGFloat, _ matrix: UnsafeRawPointer?) -> UnsafeMutableRawPointer? {
    let fontName = name.map { String(objCArgument: $0) } ?? ".SFUI-Regular"
    let font = UIFont.make(name: fontName, size: size > 0 ? size : 12, weight: 0)
    return ObjCRuntime.retain(font.objcObject)
}

// MARK: Framesetters

@c(_CTFramesetterCreateWithAttributedString)
public func CTFramesetterCreateWithAttributedString(_ string: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let string else { return nil }
    let copy = NSObject(objCArgument: string).unsafeCast(to: NSAttributedString.self)
    let framesetter = Typesetting.make(CTFramesetter.objCClass, copy)
    _ = Typesetting.engineText(framesetter)
    return framesetter
}

/// A framesetter of a typesetter's string, whose lines are cut from it.
@c(_CTFramesetterCreateWithTypesetter)
public func CTFramesetterCreateWithTypesetter(_ typesetter: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let typesetter, let (_, string) = Typesetting.state(typesetter) else { return nil }
    let framesetter = Typesetting.make(CTFramesetter.objCClass, string)
    let state = Typesetting.states[framesetter]
    (state.typesetter, state.engineText) = (NSObject(typesetter), Typesetting.engineText(typesetter))
    return framesetter
}

/// The size the text takes within `constraints`: what of it fits with the
/// engine, else all of it.
@c(_CTFramesetterSuggestFrameSizeWithConstraints)
public func CTFramesetterSuggestFrameSizeWithConstraints(_ framesetter: UnsafeMutableRawPointer?, _ range: PerryCFRange, _ attributes: UnsafeMutableRawPointer?,
                                                         _ constraints: CGSize, _ fitRange: UnsafeMutablePointer<PerryCFRange>?) -> CGSize {
    guard let (_, string) = Typesetting.state(framesetter) else { return .zero }
    if let text = Typesetting.engineText(framesetter) {
        let (size, fits) = text.suggestedSize(text.characters(range.location, range.length), attributes: attributes, constraints: constraints)
        fitRange?.pointee = PerryCFRange(location: fits.lowerBound, length: fits.count)
        return size
    }
    let width = constraints.width > 0 && constraints.width < 1e8 ? constraints.width : .greatestFiniteMagnitude
    let height = constraints.height > 0 && constraints.height < 1e8 ? constraints.height : .greatestFiniteMagnitude
    let layout = AttributedLayout(string, size: CGSize(width: width, height: height), lineLimit: 0)
    fitRange?.pointee = PerryCFRange(location: 0, length: Int(string.length()))
    return CGSize(width: ceil(layout.size.width), height: ceil(layout.size.height))
}

/// The text laid out in the path, as the attributes say; without the
/// engine, in its bounding box.
@c(_CTFramesetterCreateFrame)
public func CTFramesetterCreateFrame(_ framesetter: UnsafeMutableRawPointer?, _ range: PerryCFRange, _ path: UnsafeMutableRawPointer?,
                                     _ attributes: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let (_, string) = Typesetting.state(framesetter) else { return nil }
    let frame = Typesetting.make(CTFrame.objCClass, string, box: path.map { CG.pathGetBoundingBox($0) } ?? .zero)
    let state = Typesetting.states[frame]
    (state.path, state.frameAttributes) = (path.map(NSObject.init), attributes.map(NSObject.init))
    if let text = Typesetting.engineText(framesetter) {
        let engine = text.frame(text.characters(range.location, range.length), path: path, attributes: attributes)
        let lines = NSMutableArray.empty()
        for line in engine.lines {
            let line = Typesetting.make(line, string)
            lines.add(NSObject(line))
            ObjCRuntime.release(line)
        }
        (state.engineFrame, state.lines) = (engine, lines)
    } else {
        FrameLines.layOut(state, string: string, from: max(range.location, 0), length: range.length > 0 ? range.length : nil)
    }
    return frame
}

/// Draws the frame's lines from the top of its box: in CoreText's
/// coordinates, y up, so flipped to UIKit's to draw them upright. A run
/// colored from the context (kCTForegroundColorFromContextAttributeName)
/// draws in its fill color and text drawing mode, which outlining apps set.
/// The color a string's first run draws in: its NSColor, else CoreText's
/// CGColor (kCTForegroundColorAttributeName), or nil to draw in the
/// context's fill color (kCTForegroundColorFromContextAttributeName).
private func runColor(_ string: NSAttributedString, _ layout: AttributedLayout) -> (color: UIColor?, fromContext: Bool) {
    let attributes = string.length() > 0 ? string.attributes(at: 0, effectiveRange: nil) : nil
    if attributes?.object(forKey: "CTForegroundColorFromContext") != nil { return (nil, true) }
    if attributes?.object(forKey: "NSColor") == nil, let cgColor = attributes?.object(forKey: "CTForegroundColor") {
        return (UIColor.color(UIColor.objCClass, cgColor: cgColor.objcObject), false)
    }
    return (layout.color, false)
}

@c(_CTFrameDraw)
public func CTFrameDraw(_ frame: UnsafeMutableRawPointer?, _ context: UnsafeMutableRawPointer?) {
    guard let (state, string) = Typesetting.state(frame), let context else { return }
    if let engine = state.engineFrame { return engine.draw(in: context) { Typesetting.draw($0, in: context) } }
    let box = state.box
    let layout = AttributedLayout(string, size: box.size, lineLimit: 0)
    let (color, fromContext) = runColor(string, layout)
    Graphics.push(context)
    defer { Graphics.pop() }
    CG.saveGState(context)
    defer { CG.restoreGState(context) }
    CG.translateCTM(context, 0, box.minY + box.maxY)
    CG.scaleCTM(context, 1, -1)
    let lineHeight = Text.lineHeight(layout.font)
    for (index, line) in layout.lines.enumerated() {
        let width = Text.size(line, font: layout.font).width
        let x = layout.alignment == 1 ? box.minX + (box.width - width) / 2 : layout.alignment == 2 ? box.maxX - width : box.minX
        Text.draw(line, at: CGPoint(x: x, y: box.minY + CGFloat(index) * lineHeight), font: layout.font, color: color, keepingMode: fromContext)
    }
}

@c(_CTFrameGetStringRange)
public func CTFrameGetStringRange(_ frame: UnsafeMutableRawPointer?) -> PerryCFRange {
    if let range = Typesetting.state(frame)?.state.engineFrame?.range { return PerryCFRange(location: range.lowerBound, length: range.count) }
    return PerryCFRange(location: 0, length: Int(Typesetting.state(frame)?.string.length() ?? 0))
}

/// What of the string the frame's lines hold: the lines that fit its box.
@c(_CTFrameGetVisibleStringRange)
public func CTFrameGetVisibleStringRange(_ frame: UnsafeMutableRawPointer?) -> PerryCFRange {
    if let range = Typesetting.state(frame)?.state.engineFrame?.visibleRange { return PerryCFRange(location: range.lowerBound, length: range.count) }
    guard let (state, _) = Typesetting.state(frame), let first = state.lines?.elements.first else { return CTFrameGetStringRange(frame) }
    let start = Typesetting.states[first.objcObject].range?.location ?? 0
    return PerryCFRange(location: start, length: state.visibleLength)
}

/// The path and the attributes the frame was made with, which live as long
/// as it does.
@c(_CTFrameGetPath)
public func CTFrameGetPath(_ frame: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? { Typesetting.state(frame)?.state.path?.objcObject }

@c(_CTFrameGetFrameAttributes)
public func CTFrameGetFrameAttributes(_ frame: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    Typesetting.state(frame)?.state.frameAttributes?.objcObject
}

@c(_CTFramesetterGetTypeID) public func CTFramesetterGetTypeID() -> UInt { CoreTextTypeIDs.framesetter }
@c(_CTFrameGetTypeID) public func CTFrameGetTypeID() -> UInt { CoreTextTypeIDs.frame }

/// CoreText's string attribute keys, with Darwin's values.
@ObjCConstants
enum CoreTextAttributeKeys {
    static let kCTKernAttributeName = "NSKern"
    static let kCTParagraphStyleAttributeName = "NSParagraphStyle"
    static let kCTForegroundColorFromContextAttributeName = "CTForegroundColorFromContext"
    static let kCTStrokeWidthAttributeName = "NSStrokeWidth"
    static let kCTStrokeColorAttributeName = "CTStrokeColor"
    static let kCTUnderlineStyleAttributeName = "NSUnderline"
    static let kCTLigatureAttributeName = "NSLigature"
}

/// NSTextAlignment (left, center, right, justified, natural) as
/// CTTextAlignment (left, right, center, justified, natural).
@c(_NSTextAlignmentToCTTextAlignment)
public func NSTextAlignmentToCTTextAlignment(_ alignment: Int) -> UInt8 { coreTextAlignment(AppTextAlignment.convert(alignment)) }

/// UIKit's own NSTextAlignment as CTTextAlignment.
func coreTextAlignment(_ alignment: Int) -> UInt8 { [0, 2, 1, 3, 4][min(max(alignment, 0), 4)] }

@c(_NSTextAlignmentFromCTTextAlignment)
public func NSTextAlignmentFromCTTextAlignment(_ alignment: UInt8) -> Int { AppTextAlignment.convert([0, 2, 1, 3, 4][min(Int(alignment), 4)]) }

// MARK: Lines

/// A line of the whole string, in its first run's font and color.
@ObjCClass("__NSCFLine")
final class CTLine: NSObject {
    @ObjCMethod("_cfTypeID") func cfTypeID() -> UInt { CoreTextTypeIDs.line }

    @ObjCMethod("dealloc")
    func dealloc() {
        Typesetting.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: CTLine.objCClass.pointer)
    }
}

@c(_CTLineGetTypeID) public func CTLineGetTypeID() -> UInt { CoreTextTypeIDs.line }

@c(_CTLineCreateWithAttributedString)
public func CTLineCreateWithAttributedString(_ string: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let string else { return nil }
    let copy = NSObject(objCArgument: string).unsafeCast(to: NSAttributedString.self)
    if CoreTextEngine.isOn, let text = EngineText(string) { return Typesetting.make(text.line(), copy) }
    return Typesetting.make(CTLine.objCClass, copy)
}

/// A line laid out run by run: each run's text in its own font and color,
/// and each tab advancing to the paragraph's next tab stop.
struct LineSegments {
    struct Segment {
        var text: String
        var font: UIFont
        var color: UIColor?
        var fromContext: Bool
        var x: CGFloat
        var width: CGFloat
        /// Where the text is in the string, in UTF-16 units.
        var start: Int
        var length: Int
        var isTab: Bool
        /// The run's attributes, as the string gives them.
        var attributes: NSDictionary? = nil
        /// A run delegate's run: space of the delegate's size, with no text.
        var isDelegate = false
    }

    var segments: [Segment] = []
    var width: CGFloat = 0
    var ascent: CGFloat = 0
    var descent: CGFloat = 0
    var leading: CGFloat = 0

    init(_ string: NSAttributedString, range part: (location: Int, length: Int)? = nil, suffix: NSAttributedString? = nil,
         text given: [UInt16]? = nil) {
        let text = given ?? Array(string.string().utf16)
        var index = min(max(part?.location ?? 0, 0), text.count)
        let limit = part.map { min(text.count, max($0.location + $0.length, index)) } ?? text.count
        var x: CGFloat = 0
        while index < limit {
            var range = PerryRange(location: 0, length: 0)
            let attributes = withUnsafeMutablePointer(to: &range) { string.attributes(at: UInt(index), effectiveRange: UnsafeMutableRawPointer($0)) }
            let end = max(index + 1, min(limit, Int(range.location + range.length)))
            if let (measured, metrics) = CTRunDelegate.callbacks(attributes?.object(forKey: "CTRunDelegate"))?.measure() {
                // Each character is a box of the delegate's size.
                let font = attributes?.object(forKey: "NSFont")?.as(UIFont.self) ?? UIFont.systemFont(size: 12)
                ascent = max(ascent, CGFloat(metrics.ascent))
                descent = max(descent, CGFloat(metrics.descent))
                let width = CGFloat(measured) * CGFloat(end - index)
                segments.append(Segment(text: "", font: font, color: nil, fromContext: false, x: x, width: width, start: index,
                                        length: end - index, isTab: false, attributes: attributes, isDelegate: true))
                x += width
                index = end
                continue
            }
            let font = attributes?.object(forKey: "NSFont")?.as(UIFont.self) ?? UIFont.systemFont(size: 12)
            let (color, fromContext) = LineSegments.color(attributes)
            let tabs = TabStops.of(attributes?.object(forKey: "NSParagraphStyle"))
            ascent = max(ascent, font.ascender())
            descent = max(descent, -font.descender())
            leading = max(leading, font.leading())
            // The run's text, split at its tabs.
            var pieceStart = index
            func flush(_ pieceEnd: Int) {
                guard pieceEnd > pieceStart else { return }
                let piece = String(decoding: text[pieceStart..<pieceEnd], as: UTF16.self)
                let width = Text.size(piece, font: font).width
                segments.append(Segment(text: piece, font: font, color: color, fromContext: fromContext, x: x, width: width,
                                        start: pieceStart, length: pieceEnd - pieceStart, isTab: false, attributes: attributes))
                x += width
            }
            for position in index..<end where text[position] == 0x09 {
                flush(position)
                let stop = tabs.locations.first { $0 > x + 0.5 } ?? ((x / tabs.interval).rounded(.down) + 1) * tabs.interval
                segments.append(Segment(text: "", font: font, color: color, fromContext: fromContext, x: x, width: stop - x,
                                        start: position, length: 1, isTab: true, attributes: attributes))
                x = stop
                pieceStart = position + 1
            }
            flush(end)
            index = end
        }
        if let suffix {
            // A truncation token follows the text, at the place it stopped.
            let token = LineSegments(suffix)
            for var segment in token.segments {
                segment.x += x
                (segment.start, segment.length) = (limit, 0)
                segments.append(segment)
            }
            x += token.width
            (ascent, descent, leading) = (max(ascent, token.ascent), max(descent, token.descent), max(leading, token.leading))
        }
        width = x
        if segments.isEmpty {
            // An empty line still has its font's height.
            let font = UIFont.systemFont(size: 12)
            (ascent, descent, leading) = (font.ascender(), -font.descender(), font.leading())
        }
    }

    /// A run's color: its NSColor (UIKit's, or another provider's by its
    /// CGColor), CoreText's CGColor, or the context's fill color.
    static func color(_ attributes: NSDictionary?) -> (UIColor?, Bool) {
        if attributes?.object(forKey: "CTForegroundColorFromContext") != nil { return (nil, true) }
        if let color = attributes?.object(forKey: "NSColor") {
            if let own = color.as(UIColor.self) { return (own, false) }
            if color.responds(to: "CGColor") {
                typealias Get = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer) -> UnsafeMutableRawPointer?
                let cgColor = unsafeBitCast(ObjCRuntime.msgSend, to: Get.self)(color.objcObject, ObjCRuntime.selector("CGColor"))
                return (UIColor.color(UIColor.objCClass, cgColor: cgColor), false)
            }
        }
        if let cgColor = attributes?.object(forKey: "CTForegroundColor") {
            return (UIColor.color(UIColor.objCClass, cgColor: cgColor.objcObject), false)
        }
        return (UIColor.black(), false)
    }

    /// The x of the caret before the UTF-16 unit at `index`.
    func offset(at index: Int) -> CGFloat {
        for segment in segments where index < segment.start + segment.length {
            guard index > segment.start, !segment.isTab else { return segment.x }
            let units = Array(segment.text.utf16).prefix(index - segment.start)
            return segment.x + Text.size(String(decoding: units, as: UTF16.self), font: segment.font).width
        }
        return width
    }

    /// The character boundary nearest an x.
    func index(at x: CGFloat) -> Int {
        for segment in segments where x < segment.x + segment.width {
            if segment.isTab { return x < segment.x + segment.width / 2 ? segment.start : segment.start + 1 }
            var index = segment.start
            var previous = segment.x
            for character in segment.text {
                let next = previous + Text.size(String(character), font: segment.font).width
                if x < (previous + next) / 2 { return index }
                index += character.utf16.count
                previous = next
            }
            return index
        }
        return segments.last.map { $0.start + $0.length } ?? 0
    }
}

func lineSegments(_ line: UnsafeMutableRawPointer?) -> LineSegments? {
    Typesetting.state(line).map { LineSegments($0.string, range: $0.state.range, suffix: $0.state.suffix) }
}

/// The width, and the fonts' greatest ascent, descent and leading.
@c(_CTLineGetTypographicBounds)
public func CTLineGetTypographicBounds(_ line: UnsafeMutableRawPointer?, _ ascent: UnsafeMutablePointer<CGFloat>?,
                                       _ descent: UnsafeMutablePointer<CGFloat>?, _ leading: UnsafeMutablePointer<CGFloat>?) -> Double {
    if let engine = Typesetting.engineLine(line) {
        let metrics = engine.metrics
        ascent?.pointee = CGFloat(metrics.ascent)
        descent?.pointee = CGFloat(metrics.descent)
        leading?.pointee = CGFloat(metrics.leading)
        return engine.width
    }
    guard let layout = lineSegments(line) else { return 0 }
    ascent?.pointee = layout.ascent
    descent?.pointee = layout.descent
    leading?.pointee = layout.leading
    return Double(layout.width)
}

/// What an engine's line's glyphs cover, from the context's text position;
/// else the box from the baseline down by the descent to up by the ascent.
@c(_CTLineGetImageBounds)
public func CTLineGetImageBounds(_ line: UnsafeMutableRawPointer?, _ context: UnsafeMutableRawPointer?) -> CGRect {
    if let engine = Typesetting.engineLine(line) { return Typesetting.image(engine.glyphBounds, in: context) }
    guard let layout = lineSegments(line) else { return .zero }
    return CGRect(x: 0, y: -layout.descent, width: layout.width, height: layout.ascent + layout.descent)
}

@c(_CTLineGetStringRange)
public func CTLineGetStringRange(_ line: UnsafeMutableRawPointer?) -> PerryCFRange {
    guard let (state, string) = Typesetting.state(line) else { return PerryCFRange(location: 0, length: 0) }
    if let range = state.range { return PerryCFRange(location: range.location, length: range.length) }
    return PerryCFRange(location: 0, length: Int(string.length()))
}

@c(_CTLineGetGlyphCount)
public func CTLineGetGlyphCount(_ line: UnsafeMutableRawPointer?) -> Int {
    guard let (state, string) = Typesetting.state(line) else { return 0 }
    if let engine = state.engineLine { return engine.glyphCount }
    return (state.range?.length ?? Int(string.length())) + Int(state.suffix?.length() ?? 0)
}

/// The x of the caret before the character at `index`.
@DarwinC("_CTLineGetOffsetForStringIndex")
public func CTLineGetOffsetForStringIndex(_ line: UnsafeMutableRawPointer?, _ index: Int, _ secondary: UnsafeMutablePointer<CGFloat>?) -> CGFloat {
    if let engine = Typesetting.engineLine(line) {
        let caret = engine.caret(at: index)
        secondary?.pointee = CGFloat(caret.secondary)
        return CGFloat(caret.primary)
    }
    let offset = lineSegments(line)?.offset(at: index) ?? 0
    secondary?.pointee = offset
    return offset
}

/// The index of the character boundary nearest to `position`'s x.
@c(_CTLineGetStringIndexForPosition)
public func CTLineGetStringIndexForPosition(_ line: UnsafeMutableRawPointer?, _ position: CGPoint) -> Int {
    if let engine = Typesetting.engineLine(line) { return engine.index(at: Double(position.x)) }
    return lineSegments(line)?.index(at: position.x) ?? 0
}

/// Calls the block with each character's leading and trailing edges, from
/// the left, until it says to stop.
@c(_CTLineEnumerateCaretOffsets)
public func CTLineEnumerateCaretOffsets(_ line: UnsafeMutableRawPointer?, _ block: UnsafeMutableRawPointer?) {
    guard let line, let block else { return }
    typealias Invoke = @convention(c) (UnsafeMutableRawPointer, Double, Int, Bool, UnsafeMutablePointer<Bool>) -> Void
    let body = ObjCBlock(objCArgument: block)
    let invoke = body.function(as: Invoke.self)
    func edge(_ x: Double, _ index: Int, _ isLeading: Bool) -> Bool {
        var stop = false
        invoke(body.object, x, index, isLeading, &stop)
        return stop
    }
    if let engine = Typesetting.engineLine(line) { return engine.enumerateCarets(edge) }
    guard let (state, string) = Typesetting.state(line), let layout = lineSegments(line) else { return }
    let text = Array(string.string().utf16)
    var index = state.range?.location ?? 0
    let end = min(index + (state.range?.length ?? text.count), text.count)
    while index < end {
        var next = index + 1
        while next < end, LineBreaks.isLowSurrogate(text[next]) { next += 1 }
        if edge(Double(layout.offset(at: index)), index, true) || edge(Double(layout.offset(at: next)), index, false) { return }
        index = next
    }
}

/// Draws the line's runs with their baseline at the context's text
/// position, in CoreText's coordinates, y up: flipped there to draw them
/// upright.
@c(_CTLineDraw)
public func CTLineDraw(_ line: UnsafeMutableRawPointer?, _ context: UnsafeMutableRawPointer?) {
    if let context, let engine = Typesetting.engineLine(line) { return Typesetting.draw(engine, in: context) }
    guard let layout = lineSegments(line), let context else { return }
    let position = CG.getTextPosition(context)
    Graphics.push(context)
    defer { Graphics.pop() }
    CG.saveGState(context)
    defer { CG.restoreGState(context) }
    CG.translateCTM(context, position.x, position.y)
    CG.scaleCTM(context, 1, -1)
    for segment in layout.segments { segment.draw() }
}

extension LineSegments.Segment {
    /// Draws the run's text from its x, the baseline at y 0, y down.
    func draw() {
        guard !isTab, !isDelegate, !text.isEmpty else { return }
        Text.draw(text, at: CGPoint(x: x, y: -font.ascender()), font: font, color: color, keepingMode: fromContext)
    }
}
