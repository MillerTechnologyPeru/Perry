import CPerryGeometry
import PerryObjCInterop
import SwiftText

/// An attributed string, shaped: what a CTTypesetter holds, and what lines
/// are cut from.
public final class EngineText: @unchecked Sendable {
    /// What the string gives a run's characters.
    struct Attributes {
        /// The string's own dictionary.
        var dictionary: NSObject?
        var font: NSObject
        /// A glyph info's glyph, drawn in place of the characters.
        var glyph: UInt16?
        var metrics: EngineMetrics
    }

    /// What finds fonts and remembers what was shaped, for all text.
    private static let shaper = TextShaper(fallback: Fallback())

    let attributes: [Attributes]
    let typesetter: Typesetter

    /// The string's length, in UTF-16 units.
    public let count: Int

    /// Shapes an attributed string; nil if a font of its can't be opened.
    ///
    /// - Parameter options: CTTypesetterCreateWithAttributedStringAndOptions's.
    public init?(_ string: UnsafeMutableRawPointer, options: UnsafeMutableRawPointer? = nil) {
        typealias Text = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer?) -> UnsafeMutableRawPointer?
        typealias AttributesAt = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer?, UInt, UnsafeMutableRawPointer)
            -> UnsafeMutableRawPointer?
        guard let host = CoreTextEngine.host,
              let text = unsafeBitCast(ObjCRuntime.msgSend, to: Text.self)(string, ObjCRuntime.selector("string")) else { return nil }
        let units = Array(String(objCArgument: text).utf16)
        let attributesAt = unsafeBitCast(ObjCRuntime.msgSend, to: AttributesAt.self)
        let selector = ObjCRuntime.selector("attributesAtIndex:effectiveRange:")

        var attributes: [Attributes] = [], runs: [StyleRun] = []
        var direction = WritingDirection.natural
        var start = 0
        while start < units.count {
            var effective: (UInt, UInt) = (0, 0)
            let dictionary = attributesAt(string, selector, UInt(start), &effective).map(Wrapped.Dictionary.init)
            let end = min(units.count, max(start + 1, Int(effective.0 + effective.1)))
            let (font, size) = host.font(dictionary?.object(forKey: "NSFont"))
            guard let face = host.face(of: font).flatMap(Faces.entry)?.face else { return nil }

            var style = TextStyle(font: Font(face: face, size: size))
            style.tag = attributes.count
            var own = Attributes(dictionary: dictionary, font: font, metrics: host.metrics(of: font))
            if let dictionary {
                if let paragraph = dictionary.object(forKey: "NSParagraphStyle").map(host.paragraph) {
                    style.tabs = Self.tabs(paragraph)
                    if start == 0 { direction = paragraph.direction == 0 ? .leftToRight : paragraph.direction == 1 ? .rightToLeft : .natural }
                }
                style.language = dictionary.object(forKey: "NSLanguage").map { String(objCArgument: $0.objcObject) }
                // Tracking is kerning that takes the place of the other.
                if let kerning = dictionary.object(forKey: "CTTracking") ?? dictionary.object(forKey: "NSKern") {
                    style.kerning = Wrapped.Number(kerning.objcObject).doubleValue()
                }
                if let ligatures = dictionary.object(forKey: "NSLigature") {
                    switch Wrapped.Number(ligatures.objcObject).integerValue() {
                    case 0: style.features = [FontFeature("liga", 0), FontFeature("clig", 0)]
                    case 2: style.features = [FontFeature("dlig"), FontFeature("hlig")]
                    default: break
                    }
                }
                if let (width, metrics) = dictionary.object(forKey: "CTRunDelegate").flatMap(host.delegate) {
                    style.box = Box(width: width, ascent: metrics.ascent, descent: metrics.descent)
                    own.metrics = metrics
                }
            }
            if let (glyph, base) = dictionary?.object(forKey: "NSGlyphInfo").flatMap(host.glyphInfo), glyph != 0,
               Array(base.utf16) == Array(units[start ..< end]) {
                // One glyph, where its string starts; the rest takes no room.
                own.glyph = glyph
                style.box = Box(width: style.font.advance(of: UInt32(glyph)), ascent: own.metrics.ascent, descent: own.metrics.descent)
                let first = start + (UTF16.isLeadSurrogate(units[start]) && start + 1 < end ? 2 : 1)
                runs.append(StyleRun(range: start ..< first, style: style))
                style.box?.width = 0
                runs.append(StyleRun(range: first ..< end, style: style))
            } else {
                runs.append(StyleRun(range: start ..< end, style: style))
            }
            attributes.append(own)
            start = end
        }
        let forced = options.flatMap { Wrapped.Dictionary($0).object(forKey: "CTTypesetterOptionForcedEmbeddingLevel") }
            .map { UInt8(clamping: Wrapped.Number($0.objcObject).integerValue() & 1) }
        self.attributes = attributes
        typesetter = Typesetter(StyledText(utf16: units, runs: runs), direction: direction, level: forced, shaper: Self.shaper,
                                words: Words.starts)
        count = units.count
    }

    private static func tabs(_ paragraph: EngineParagraph) -> TabStops {
        guard let tabs = paragraph.tabStops else { return TabStops(interval: paragraph.tabInterval > 0 ? paragraph.tabInterval : 28) }
        return TabStops(tabs.map { tab in
            var terminators: Set<Unicode.Scalar> = []
            // The characters of a set can't be listed, but these are what a
            // column of numbers may line up at.
            if let options = tab.options, let set = Wrapped.Dictionary(options.objcObject).object(forKey: "NSTabColumnTerminatorsAttributeName") {
                let set = Wrapped.CharacterSet(set.objcObject)
                terminators = Set((UInt16(0x20) ... 0xFF).filter(set.contains).compactMap(Unicode.Scalar.init))
            }
            return TabStop(at: tab.location, alignment: tab.alignment == 1 ? .center : tab.alignment == 2 ? .end : .start,
                           terminators: terminators)
        }, interval: paragraph.tabInterval)
    }

    /// The characters a CFRange names; a length of 0 is to the string's end.
    public func characters(_ location: Int, _ length: Int) -> Range<Int> {
        let first = min(max(location, 0), count)
        return first ..< (length > 0 ? min(first + min(length, count), count) : count)
    }

    /// How many characters from `start` make a line within `width`, broken
    /// between words, or with `clusters` between any characters.
    public func lineBreak(from start: Int, width: Double, offset: Double = 0, clusters: Bool = false) -> Int {
        guard start >= 0, start < count else { return 0 }
        let end = clusters ? typesetter.clusterBreak(from: start, width: width, offset: offset)
            : typesetter.lineBreak(from: start, width: width, offset: offset)
        return end - start
    }

    public func line(_ range: Range<Int>? = nil, offset: Double = 0) -> EngineLine {
        let range = range ?? 0 ..< count
        return EngineLine(text: self, range: range, offset: offset, line: typesetter.line(range, offset: offset))
    }
}

/// A CTLine.
public final class EngineLine: @unchecked Sendable {
    private let text: EngineText
    private let offset: Double
    private let line: Line
    /// The line whose runs stand for the text left out of this one.
    private let token: EngineLine?

    /// The characters of its string it was made from; a truncated line's
    /// are its original's.
    public let range: Range<Int>

    private let lock = Lock()
    private var madeRuns: [EngineRun]?
    private var madeCarets: [Line.Caret]?

    fileprivate init(text: EngineText, range: Range<Int>, offset: Double, line: Line, token: EngineLine? = nil) {
        (self.text, self.range, self.offset, self.line, self.token) = (text, range, offset, line, token)
    }

    /// The runs, from left to right.
    public var runs: [EngineRun] {
        lock.withLock {
            if let madeRuns { return madeRuns }
            let runs = line.runs.filter { !$0.run.glyphs.isEmpty }.map { placed in
                EngineRun(placed, attributes: attributes(of: placed))
            }
            madeRuns = runs
            return runs
        }
    }

    private func attributes(of placed: PlacedRun) -> EngineText.Attributes? {
        let owner = placed.isToken ? token?.text : text
        let tag = placed.run.style.tag
        return owner.flatMap { $0.attributes.indices.contains(tag) ? $0.attributes[tag] : nil }
    }

    public var glyphCount: Int { line.runs.reduce(0) { $0 + $1.run.glyphs.count } }
    public var width: Double { line.width }
    public var trailingWhitespaceWidth: Double { line.trailingWhitespaceWidth }

    /// The runs' greatest ascent, descent and leading; none for an empty
    /// line, as on Darwin.
    public var metrics: EngineMetrics {
        runs.reduce(EngineMetrics(ascent: 0, descent: 0, leading: 0)) { most, run in
            EngineMetrics(ascent: max(most.ascent, run.metrics.ascent), descent: max(most.descent, run.metrics.descent),
                          leading: max(most.leading, run.metrics.leading))
        }
    }

    /// What the glyphs cover, from the line's origin; nil for none.
    public var glyphBounds: CGRect? {
        runs.compactMap { $0.glyphBounds($0.glyphs.indices) }.reduce(nil) { Bounds.union($0, $1) }
    }

    /// CTLineGetBoundsWithOptions: the leading is below the line unless it
    /// is left out, and hanging punctuation and optical bounds leave out the
    /// spaces the line ends with. Language extents are the font's own.
    public func bounds(options: UInt) -> CGRect {
        // kCTLineBoundsUseGlyphPathBounds.
        if options & 8 != 0 { return glyphBounds ?? CGRect(origin: CGPoint(x: 0, y: 0), size: CGSize(width: 0, height: 0)) }
        let metrics = metrics
        // kCTLineBoundsExcludeTypographicLeading leaves the leading out.
        let leading = options & 1 != 0 ? 0 : metrics.leading
        // kCTLineBoundsUseHangingPunctuation and kCTLineBoundsUseOpticalBounds.
        let width = options & (4 | 16) != 0 ? self.width - trailingWhitespaceWidth : self.width
        return CGRect(origin: CGPoint(x: 0, y: CGFloat(-metrics.descent - leading)),
                      size: CGSize(width: CGFloat(width), height: CGFloat(metrics.ascent + metrics.descent + leading)))
    }

    private var carets: [Line.Caret] {
        lock.withLock {
            if let madeCarets { return madeCarets }
            let carets = line.carets
            madeCarets = carets
            return carets
        }
    }

    /// The carets before the character at an index: where text in the
    /// line's direction would go, and where text in the other's would.
    public func caret(at index: Int) -> (primary: Double, secondary: Double) {
        let carets = carets
        var low = 0, high = carets.count - 1
        while low < high {
            let middle = (low + high) / 2
            if carets[middle].index >= index { high = middle } else { low = middle + 1 }
        }
        return (carets[low].primary, carets[low].secondary)
    }

    /// The index a click at an x is nearest to; kCFNotFound for an empty
    /// line.
    public func index(at x: Double) -> Int { line.runs.isEmpty ? -1 : line.index(at: x) }

    /// CTLineEnumerateCaretOffsets: each character's two sides, from the
    /// left; `body` gives true to stop.
    public func enumerateCarets(_ body: (_ x: Double, _ index: Int, _ isLeading: Bool) -> Bool) {
        for edge in line.caretEdges where body(edge.x, edge.index, edge.isLeading) { return }
    }

    /// CTLineGetPenOffsetForFlush; negative for a line wider than `width`.
    public func penOffset(factor: Double, width: Double) -> Double {
        (width - (self.width - trailingWhitespaceWidth)) * min(max(factor, 0), 1)
    }

    /// CTLineCreateTruncatedLine: type is start 0, end 1 or middle 2.
    public func truncated(width: Double, type: UInt32, token: EngineLine?) -> EngineLine? {
        if self.width <= width || line.runs.contains(where: \.isToken) { return self }
        let truncation: Typesetter.Truncation = type == 0 ? .start : type == 2 ? .middle : .end
        return text.typesetter.truncatedLine(range, width: width, at: truncation, token: token?.line, offset: offset).map {
            EngineLine(text: text, range: range, offset: offset, line: $0, token: token)
        }
    }

    /// CTLineCreateJustifiedLine. A truncated line stays as it is.
    public func justified(factor: Double, width: Double) -> EngineLine {
        guard !line.runs.contains(where: \.isToken) else { return self }
        return EngineLine(text: text, range: range, offset: offset, line: text.typesetter.justifiedLine(range, width: width, factor: factor, offset: offset))
    }
}

/// A CTRun: its glyphs from left to right, each with its place from its
/// line's origin.
public final class EngineRun: @unchecked Sendable {
    /// The characters it draws; a truncation token's, those left out.
    public let range: Range<Int>
    public let isRightToLeft: Bool
    /// Where nil, the text has lost its attributes.
    private let own: EngineText.Attributes?
    private let entry: Faces.Entry?
    private let size: Double
    private let isBox: Bool

    // Kept in memory of their own, which CTRunGetGlyphsPtr and the rest
    // point into.
    public let glyphs: UnsafeMutableBufferPointer<UInt16>
    public let positions: UnsafeMutableBufferPointer<CGPoint>
    public let advances: UnsafeMutableBufferPointer<CGSize>
    public let indices: UnsafeMutableBufferPointer<Int>
    /// CTRunGetBaseAdvancesAndOrigins's.
    public let baseAdvances: UnsafeMutableBufferPointer<CGSize>
    public let origins: UnsafeMutableBufferPointer<CGPoint>

    /// The font it is drawn in: its text's, or the one that stands in.
    public let font: NSObject?
    public let metrics: EngineMetrics

    private let lock = Lock()
    private var madeAttributes: NSObject?

    fileprivate init(_ placed: PlacedRun, attributes: EngineText.Attributes?) {
        func buffer<Element>(_ values: [Element]) -> UnsafeMutableBufferPointer<Element> {
            let buffer = UnsafeMutableBufferPointer<Element>.allocate(capacity: values.count)
            _ = buffer.initialize(fromContentsOf: values)
            return buffer
        }
        let run = placed.run
        range = run.range
        isRightToLeft = run.isRightToLeft
        own = attributes
        size = run.font.size
        isBox = run.style.box != nil
        let entry = Faces.entry(run.font.face)
        self.entry = entry

        glyphs = buffer(run.glyphs.map { glyph in attributes?.glyph ?? UInt16(truncatingIfNeeded: glyph.id) })
        let points = run.positions
        positions = buffer(points.map { CGPoint(x: CGFloat(placed.x + $0.x), y: CGFloat($0.y)) })
        indices = buffer(run.glyphs.map(\.stringIndex))
        // To the next glyph, and from the last to the run's end.
        let width = run.width
        advances = buffer(points.indices.map { index in
            let next = index + 1 < points.count ? points[index + 1] : Point(x: width, y: 0)
            return CGSize(width: CGFloat(next.x - points[index].x), height: CGFloat(next.y - points[index].y))
        })
        baseAdvances = buffer(run.glyphs.map { CGSize(width: CGFloat($0.advance), height: 0) })
        origins = buffer(run.glyphs.map { CGPoint(x: CGFloat($0.offset.x), y: CGFloat($0.offset.y)) })

        if let attributes, run.font.face != run.style.font.face, let name = entry?.name {
            let font = CoreTextEngine.host.font(named: name, insteadOf: attributes.font)
            self.font = font
            metrics = isBox ? attributes.metrics : CoreTextEngine.host.metrics(of: font)
        } else {
            font = attributes?.font
            metrics = attributes?.metrics ?? EngineMetrics(ascent: run.ascent, descent: run.descent, leading: run.leading)
        }
    }

    deinit {
        glyphs.deallocate()
        positions.deallocate()
        advances.deallocate()
        indices.deallocate()
        baseAdvances.deallocate()
        origins.deallocate()
    }

    /// CTRunStatus: right to left 1, its glyphs out of their characters'
    /// order 2.
    public var status: UInt32 {
        let inOrder = zip(indices, indices.dropFirst()).allSatisfy { isRightToLeft ? $0 >= $1 : $0 <= $1 }
        return (isRightToLeft ? 1 : 0) | (inOrder ? 0 : 2)
    }

    /// The string's attributes, with the font it is drawn in.
    public var attributes: NSObject? {
        lock.withLock {
            if let madeAttributes { return madeAttributes }
            let dictionary = own?.dictionary.map { Wrapped.Dictionary($0.objcObject) }
            let attributes: NSObject?
            if let font, dictionary?.object(forKey: "NSFont")?.objcObject != font.objcObject {
                let copy = Wrapped.MutableDictionary.empty()
                if let dictionary { copy.addEntries(from: dictionary) }
                copy.set(font, forKey: "NSFont")
                attributes = copy
            } else {
                attributes = dictionary
            }
            madeAttributes = attributes
            return attributes
        }
    }

    /// The glyphs a CFRange names; a length of 0 is to the run's end.
    public func part(_ location: Int, _ length: Int) -> Range<Int> {
        let first = min(max(location, 0), glyphs.count)
        return first ..< (length > 0 ? min(first + min(length, glyphs.count), glyphs.count) : glyphs.count)
    }

    /// Copies the values of some of the glyphs to a caller's buffer.
    public func copy<Element>(_ values: UnsafeMutableBufferPointer<Element>, _ location: Int, _ length: Int,
                              to buffer: UnsafeMutablePointer<Element>?) {
        let part = part(location, length)
        guard let buffer, let base = values.baseAddress, !part.isEmpty else { return }
        buffer.update(from: base + part.lowerBound, count: part.count)
    }

    public func width(_ part: Range<Int>) -> Double { part.reduce(0) { $0 + Double(baseAdvances[$1].width) } }

    /// What some of the glyphs cover, from the line's origin; nil for none.
    public func glyphBounds(_ part: Range<Int>) -> CGRect? {
        guard !isBox || own?.glyph != nil, !part.isEmpty, let entry, let base = glyphs.baseAddress,
              let units = Graphics.unitsPerEm?(entry.cgFont), units > 0 else { return nil }
        var boxes = [CGRect](repeating: CGRect(origin: CGPoint(x: 0, y: 0), size: CGSize(width: 0, height: 0)), count: part.count)
        guard Graphics.glyphBBoxes?(entry.cgFont, base + part.lowerBound, part.count, &boxes) == true else { return nil }
        let scale = CGFloat(size) / CGFloat(units)
        var union: CGRect?
        for (box, index) in zip(boxes, part) where box.size.width > 0 && box.size.height > 0 {
            union = Bounds.union(union, CGRect(origin: CGPoint(x: positions[index].x + box.origin.x * scale,
                                                               y: positions[index].y + box.origin.y * scale),
                                               size: CGSize(width: box.size.width * scale, height: box.size.height * scale)))
        }
        return union
    }

    /// Draws some of the glyphs in the context's fill color, the line's
    /// origin at the context's text position.
    public func draw(_ part: Range<Int>, in context: UnsafeMutableRawPointer) {
        guard !isBox || own?.glyph != nil, let entry, let setFont = Graphics.setFont, let setFontSize = Graphics.setFontSize,
              let showGlyphs = Graphics.showGlyphs else { return }
        // Glyph 0xFFFF draws nothing; nor does what a glyph info's string
        // has after its one glyph.
        let shown = part.filter { glyphs[$0] != 0xFFFF && (own?.glyph == nil || baseAdvances[$0].width != 0) }
        guard !shown.isEmpty else { return }
        setFont(context, entry.cgFont)
        setFontSize(context, CGFloat(size))
        showGlyphs(context, shown.map { glyphs[$0] }, shown.map { positions[$0] }, shown.count)
    }
}

enum Bounds {
    static func union(_ a: CGRect?, _ b: CGRect) -> CGRect {
        guard let a else { return b }
        let left = min(a.origin.x, b.origin.x), bottom = min(a.origin.y, b.origin.y)
        let right = max(a.origin.x + a.size.width, b.origin.x + b.size.width)
        let top = max(a.origin.y + a.size.height, b.origin.y + b.size.height)
        return CGRect(origin: CGPoint(x: left, y: bottom), size: CGSize(width: right - left, height: top - bottom))
    }
}
