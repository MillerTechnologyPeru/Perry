import CPerryGeometry
import PerryObjCInterop
import SwiftText

// How AppKit and UIKit set strings and labels: lines of shaped text, one
// under another on whole points. It is close to a CTFrame, but that each
// line's ascent and descent are rounded by themselves, the space fonts ask
// for between lines counts only when it is asked for, and text too long for
// its room is first drawn a little tighter, then cut.

/// What a string is set in, and how.
public struct StringSetting: Hashable {
    /// The room there is; 0, or less, for any.
    public var width = 0.0
    public var height = 0.0

    /// Lines at most, 0 for any number.
    public var maximumLines = 0

    /// Whether the last line that fits ends in an ellipsis when there is
    /// more, NSStringDrawingTruncatesLastVisibleLine's.
    public var cutsLastLine = false

    /// Whether the space fonts ask for after a line counts,
    /// NSStringDrawingUsesFontLeading's.
    public var usesLeading = false

    /// Whether it is the first paragraph on one line, as strings drawn from
    /// their baseline are.
    public var isOneLine = false

    /// Whether modes that cut text do so only at the last line there is room
    /// for, as a label of several lines does, and the rest wraps.
    public var wrapsBeforeCutting = false

    /// What takes the place of what paragraph styles say: an
    /// NSLineBreakMode, an alignment as iOS numbers them, and the points
    /// between lines.
    public var lineBreakMode: Int?
    public var alignment: Int?
    public var lineSpacing: Double?

    public init(width: Double = 0, height: Double = 0) { (self.width, self.height) = (width, height) }
}

/// What gives the colors a string is drawn in.
public protocol StringInk {
    /// Sets the context's fill color, and for outlines its stroke color, for
    /// a part of one of the string's runs; false for none.
    func set(_ part: StringPart, piece: Int, attributes: NSObject?, in context: UnsafeMutableRawPointer) -> Bool

    /// A run's NSUnderlineStyles.
    func lines(piece: Int, attributes: NSObject?) -> (underline: Int, strikethrough: Int)
}

public enum StringPart { case background, text, outline, underline, strikethrough }

extension StringInk {
    public func lines(piece: Int, attributes: NSObject?) -> (underline: Int, strikethrough: Int) {
        func style(_ key: String) -> Int {
            attributes.flatMap { Wrapped.Dictionary($0.objcObject).object(forKey: key) }.map { Wrapped.Number($0.objcObject).integerValue() } ?? 0
        }
        return (style("NSUnderline"), style("NSStrikethrough"))
    }
}

/// One line of a string.
public struct StringLine: @unchecked Sendable {
    /// Lines of the string, or of what stands for text left out, from the
    /// left: more than one if it was cut.
    struct Part {
        var line: EngineLine
        var x = 0.0
    }
    var parts: [Part] = []

    /// The characters it has, with what ends it.
    public internal(set) var range: Range<Int>

    /// Where its text starts, and how wide that is, without the spaces at
    /// its end and with as many of them as there is room for.
    public internal(set) var x = 0.0
    public internal(set) var width = 0.0
    public internal(set) var usedWidth = 0.0

    /// From the top of the string.
    public internal(set) var top = 0.0
    public internal(set) var ascent = 0.0
    public internal(set) var descent = 0.0
    /// What its fonts ask for after it, whether or not that counts.
    public internal(set) var leading = 0.0

    public var height: Double { ascent + descent }
    public var baseline: Double { top + ascent }

    /// Where the caret before a character is, from where the line starts.
    public func caret(at index: Int) -> Double {
        guard parts.count == 1, let part = parts.first else { return index >= range.upperBound ? width : 0 }
        return part.x + part.line.caret(at: min(max(index, range.lowerBound), range.upperBound)).primary
    }

    /// The character boundary nearest to an x from where the line starts.
    public func index(at x: Double) -> Int {
        guard parts.count == 1, let part = parts.first else { return range.lowerBound }
        let index = part.line.index(at: x - part.x)
        return index < 0 ? range.lowerBound : index
    }

    /// Whether the line has some other text in place of some of its own.
    public var isCut: Bool { parts.count > 1 }
}

public struct StringLayout: @unchecked Sendable {
    public let lines: [StringLine]

    /// Whether text was left out.
    public let isCut: Bool

    /// What the lines take, with their indents but for the least.
    public let width: Double
    public let height: Double

    /// How wide what it was set in is; 0 for any width.
    private let room: Double

    public init(_ text: EngineText, _ setting: StringSetting = StringSetting()) {
        var setter = Setter(text: text, setting: setting)
        setter.set()
        lines = setter.lines
        isCut = setter.isCut
        room = setting.width > 0 ? setting.width : 0
        let left = lines.map(\.x).min() ?? 0
        width = lines.map { $0.x + $0.usedWidth - left }.max() ?? 0
        height = lines.last.map { $0.top + $0.height + (setting.usesLeading ? $0.leading : 0) } ?? 0
    }

    /// How a font's lines stand on whole points.
    public static func metrics(of font: NSObject) -> EngineMetrics {
        ProviderFont(font).map(LineMetrics.init(string:))?.engine ?? EngineMetrics(ascent: 0, descent: 0, leading: 0)
    }

    /// A font's own, as they are.
    public static func faceMetrics(of font: NSObject) -> EngineMetrics? { ProviderFont(font)?.engineMetrics }

    /// Draws the lines with their top left at a point. Lines that go past the
    /// room they have are cut off there.
    public func draw(in context: UnsafeMutableRawPointer, at origin: CGPoint, flipped: Bool, backgroundLeading: Bool = false, ink: any StringInk) {
        Graphics.saveGState?(context)
        defer { Graphics.restoreGState?(context) }
        if room > 0, lines.contains(where: { $0.x < -0.01 || $0.x + $0.width > room + 0.01 }) {
            let tall = CGFloat(1_000_000)
            Graphics.clipToRect?(context, CGRect(origin: CGPoint(x: origin.x, y: origin.y - tall), size: CGSize(width: CGFloat(room), height: tall * 2)))
        }
        for line in lines {
            let y = flipped ? Double(origin.y) + line.baseline : Double(origin.y) - line.baseline
            line.draw(in: context, at: CGPoint(x: origin.x + CGFloat(line.x), y: CGFloat(y)), flipped: flipped, backgroundLeading: backgroundLeading, ink: ink)
        }
    }
}

// MARK: - Cache

extension StringLayout {
    private struct Key: Hashable {
        var text: String
        var font: String
        var drawingName: String
        var size: Double
        var drawingSize: Double
        var setting: StringSetting
        /// A font an app registers changes what others are drawn in.
        var generation: Int
    }

    private static let lock = Lock()
    nonisolated(unsafe) private static var kept: [Key: StringLayout] = [:]

    /// A text in one font, as it was set lately if it was: labels are
    /// measured and drawn over and over.
    public static func cached(_ text: String, font: NSObject, _ setting: StringSetting) -> StringLayout? {
        func make() -> StringLayout? { EngineText([EngineText.Piece(text: text, font: font)]).map { StringLayout($0, setting) } }
        guard let provider = ProviderFont(font) else { return make() }
        let about = provider.about, settings = about.settings
        guard settings.matrix == nil, settings.features.isEmpty, settings.cascade == nil else { return make() }
        let key = Key(text: text, font: about.name, drawingName: about.drawingName, size: about.size, drawingSize: about.drawingSize, setting: setting,
                      generation: Graphics.fontGeneration?() ?? 0)
        if let layout = lock.withLock({ kept[key] }) { return layout }
        guard let layout = make() else { return nil }
        lock.withLock {
            if kept.count >= 512 { kept = [:] }
            kept[key] = layout
        }
        return layout
    }
}

// MARK: - NSStringDrawingOptions

extension StringSetting {
    /// What a string is set in by NSString's and NSAttributedString's
    /// methods that measure and draw with options.
    public init(size: CGSize, options: Int) {
        self.init(width: Double(size.width), height: Double(size.height))
        (isOneLine, usesLeading, cutsLastLine) = (options & 1 == 0, options & 2 != 0, options & 32 != 0)
    }
}

extension StringLayout {
    /// The rectangle a string takes, from its first baseline if it was drawn
    /// from that.
    public func bounds(_ setting: StringSetting) -> CGRect {
        let line = lines.first
        let below = setting.isOneLine ? (line?.descent ?? 0) + (setting.usesLeading ? line?.leading ?? 0 : 0) : 0
        return CGRect(origin: CGPoint(x: 0, y: CGFloat(-below)), size: CGSize(width: CGFloat(width), height: CGFloat(height)))
    }

    /// Draws a string as it was set in a rectangle: from its top, or on one
    /// line with its baseline at the rectangle's origin.
    public func draw(in context: UnsafeMutableRawPointer, rect: CGRect, _ setting: StringSetting, flipped: Bool, backgroundLeading: Bool = false,
                     ink: any StringInk) {
        var top = flipped || setting.isOneLine ? rect.origin.y : rect.origin.y + rect.size.height
        if setting.isOneLine { top -= CGFloat((flipped ? 1 : -1) * (lines.first?.ascent ?? 0)) }
        draw(in: context, at: CGPoint(x: rect.origin.x, y: top), flipped: flipped, backgroundLeading: backgroundLeading, ink: ink)
    }
}

// MARK: - Setting

private extension LineMetrics {
    /// A font's, each on whole points. The Mac's oldest fonts stand a fifth
    /// of their height further apart, as in frames, and nothing of the
    /// system's goes past its line.
    init(string font: ProviderFont) {
        let metrics = font.engineMetrics
        let ascent = metrics.ascent.rounded(), descent = font.about.isSystem ? (metrics.descent - 1e-6).rounded(.up) : metrics.descent.rounded()
        let isOld = EngineText.ascentInFrames(of: font, metrics) > 0
        self.init(ascent: ascent + (isOld ? ((ascent + descent) * 0.2).rounded() : 0), descent: descent, leading: metrics.leading)
    }

    var engine: EngineMetrics { EngineMetrics(ascent: ascent, descent: descent, leading: leading) }

    mutating func cover(_ other: LineMetrics) {
        (ascent, descent, leading) = (max(ascent, other.ascent), max(descent, other.descent), max(leading, other.leading))
    }
}

/// Sets a string line by line.
private struct Setter {
    let text: EngineText
    let setting: StringSetting
    var lines: [StringLine] = []
    var isCut = false

    /// How much of its font's size a character may be moved nearer the one
    /// before it when text is too wide.
    static let tightest = 0.03

    private var units: [UInt16] { text.typesetter.text.units }
    private var width: Double { setting.width > 0 && setting.width < 1e6 ? setting.width : .infinity }
    private var height: Double { setting.height > 0 && setting.height < 1e6 ? setting.height : .infinity }

    init(text: EngineText, setting: StringSetting) { (self.text, self.setting) = (text, setting) }

    /// The paragraph a line is in.
    private struct Place {
        var style: ParagraphStyle
        var tightens: Bool
        var isFirst: Bool
        var indent: Double
        /// From the indent to where lines end.
        var room: Double
    }

    private func place(at start: Int) -> Place {
        // The line after a newline at the end is as the newline is.
        let attributes = text.attributes(at: start)
        var paragraph = attributes?.paragraph ?? ParagraphStyle()
        if let mode = setting.lineBreakMode { paragraph.breaking = EngineParagraph.breaking(mode) }
        if let alignment = setting.alignment { paragraph.alignment = EngineParagraph.alignment(alignment) }
        if let spacing = setting.lineSpacing { paragraph.lineSpacing = spacing }
        let isFirst = text.startsParagraph(at: start)
        let indent = isFirst ? paragraph.firstLineIndent : paragraph.indent, tail = paragraph.tailIndent
        return Place(style: paragraph, tightens: attributes?.tightens ?? true, isFirst: isFirst, indent: indent,
                     room: max(0, (tail > 0 ? tail : width + tail) - indent))
    }

    mutating func set() {
        var start = 0, top = 0.0, spacing = 0.0
        while true {
            let place = place(at: start)
            if place.isFirst, !lines.isEmpty { top += spacing + place.style.spacingBefore }
            var line = line(from: start, place)
            line.top = top
            let bottom = top + line.height + (setting.usesLeading ? line.leading : 0)
            if !lines.isEmpty, bottom > height + 1e-6 { return cutLast() }
            lines.append(line)
            start = line.range.upperBound
            if setting.isOneLine { return }
            guard start < text.count || !line.range.isEmpty && endsInBreak else { return }
            if setting.maximumLines > 0, lines.count == setting.maximumLines { return cutLast() }
            top = bottom + place.style.lineSpacing
            spacing = place.style.spacing
            // The empty line after a last newline.
            if start == text.count { return setEmpty(at: top, spacing) }
        }
    }

    private var endsInBreak: Bool { units.last.map { [0x0A, 0x0D, 0x2028, 0x2029].contains($0) } ?? false }

    private mutating func setEmpty(at top: Double, _ spacing: Double) {
        let place = place(at: text.count - 1)
        var line = StringLine(range: text.count ..< text.count)
        measure(&line, place, text.count - 1 ..< text.count)
        line.x = aligned(line, place)
        line.top = top + (text.startsParagraph(at: text.count) ? spacing + place.style.spacingBefore : 0)
        if line.top + line.height + (setting.usesLeading ? line.leading : 0) > height + 1e-6 { return cutLast() }
        lines.append(line)
    }

    /// Where a line that starts at an index ends if it has all the room it
    /// needs: after what ends its line or paragraph.
    private func lineEnd(from start: Int) -> Int {
        for index in start ..< text.count where (0x0A ... 0x0D).contains(units[index]) || [0x85, 0x2028, 0x2029].contains(units[index]) {
            return units[index] == 0x0D && index + 1 < text.count && units[index + 1] == 0x0A ? index + 2 : index + 1
        }
        return text.count
    }

    private func line(from start: Int, _ place: Place) -> StringLine {
        let typesetter = text.typesetter
        guard start < text.count else {
            var line = StringLine(range: start ..< start)
            measure(&line, place, start ..< start)
            return line
        }
        var line = StringLine(range: start ..< lineEnd(from: start))
        var cuts: Typesetter.Truncation?
        switch place.style.breaking {
        case .words, .characters:
            if width.isFinite, !setting.isOneLine {
                line.range = start ..< (place.style.breaking == .words ? typesetter.lineBreak(from: start, width: place.room, offset: place.indent)
                    : typesetter.clusterBreak(from: start, width: place.room, offset: place.indent))
            }
            // A label's only line ends at a character.
            if width.isFinite, setting.isOneLine, setting.wrapsBeforeCutting, place.style.breaking == .characters {
                line.range = start ..< typesetter.clusterBreak(from: start, width: place.room, offset: place.indent)
            }
        case _ where setting.wrapsBeforeCutting && !setting.isOneLine:
            if width.isFinite { line.range = start ..< typesetter.lineBreak(from: start, width: place.room, offset: place.indent) }
        case .clipped: break
        case .truncated(let truncation): if width.isFinite { cuts = truncation }
        }
        var whole = text.line(line.range, offset: place.indent)
        if place.style.alignment == .justified, width.isFinite, cuts == nil, !setting.isOneLine, line.range.upperBound < text.count,
           !text.startsParagraph(at: line.range.upperBound), whole.contentWidth > 0, whole.contentWidth <= place.room + 1e-6 {
            whole = whole.justified(factor: 1, width: place.room)
        }
        if let cuts {
            line.parts = cut(whole, to: place.room, at: cuts, place)
        } else {
            line.parts = [StringLine.Part(line: whole)]
        }
        fill(&line, place)
        return line
    }

    /// Says how wide and tall a line is, and where it goes.
    private func fill(_ line: inout StringLine, _ place: Place) {
        if line.parts.count == 1, let whole = line.parts.first?.line, !whole.isTightened {
            line.width = whole.contentWidth
            line.usedWidth = whole.isRightToLeft ? line.width : min(whole.width, max(line.width, place.room))
        } else {
            line.width = line.parts.last.map { $0.x + $0.line.contentWidth } ?? 0
            line.usedWidth = line.width
        }
        if width.isFinite { line.usedWidth = min(line.usedWidth, place.room) }
        measure(&line, place, line.range)
        line.x = aligned(line, place)
    }

    private func aligned(_ line: StringLine, _ place: Place) -> Double {
        guard width.isFinite else { return place.indent }
        let flush = switch place.style.alignment {
        case .center: 0.5
        case .right: 1.0
        case .left, .natural, .justified: 0.0
        }
        return place.indent + (place.room - line.width) * flush
    }

    /// How far a line reaches from its baseline, by its own fonts or if it
    /// has no glyphs the font of some characters, and its paragraph.
    private func measure(_ line: inout StringLine, _ place: Place, _ characters: Range<Int>) {
        var metrics: LineMetrics?
        func cover(_ font: NSObject?, _ attributes: EngineText.Attributes?) {
            var own = LineMetrics(string: ProviderFont(attribute: font))
            if let attributes, attributes.isBox {
                own = LineMetrics(ascent: attributes.metrics.ascent.rounded(), descent: attributes.metrics.descent.rounded(), leading: 0)
            }
            if let offset = attributes?.baselineOffset { (own.ascent, own.descent) = (own.ascent + offset, own.descent - offset) }
            if metrics == nil { metrics = own } else { metrics?.cover(own) }
        }
        for run in line.parts.lazy.flatMap(\.line.runs) { cover(run.font, run.own) }
        if metrics == nil {
            let attributes = text.attributes(at: characters.lowerBound)
            cover(attributes?.font, attributes)
        }
        guard let metrics else { return }
        let height = metrics.ascent + metrics.descent
        var limited = place.style.lineHeightMultiple > 0 ? height * place.style.lineHeightMultiple : height
        if place.style.maximumLineHeight > 0 { limited = min(limited, place.style.maximumLineHeight) }
        limited = max(limited, place.style.minimumLineHeight)
        // What is added or taken is above the text.
        (line.ascent, line.descent, line.leading) = (metrics.ascent + limited - height, metrics.descent, metrics.leading)
    }

    // MARK: Cutting

    /// There is more than fits: the last line has the rest of its paragraph,
    /// cut, if lines are to be.
    private mutating func cutLast() {
        isCut = true
        guard setting.cutsLastLine, var last = lines.last, width.isFinite else { return }
        let start = last.range.lowerBound, place = place(at: start)
        var truncation = Typesetter.Truncation.end
        if case .truncated(let own) = place.style.breaking { truncation = own }
        let end = lineEnd(from: start)
        last.range = start ..< end
        let top = last.top
        let whole = text.line(last.range, offset: place.indent)
        last.parts = place.style.breaking == .clipped ? [StringLine.Part(line: whole)]
            : cut(whole, to: place.room, at: truncation, place, isLast: end == text.count)
        fill(&last, place)
        last.top = top
        lines[lines.count - 1] = last
    }

    /// A line as it is if it fits, else a little tighter, else with an
    /// ellipsis in place of some of its text. One that isn't the last text
    /// always has one.
    private func cut(_ whole: EngineLine, to room: Double, at truncation: Typesetter.Truncation, _ place: Place, isLast: Bool = true) -> [StringLine.Part] {
        let natural = whole.contentWidth
        if isLast, natural <= room + 1e-6 { return [StringLine.Part(line: whole)] }
        // Text of both directions, and tabs, aren't drawn tighter.
        guard whole.isPlain else {
            let index = truncation == .start ? whole.range.lowerBound : max(whole.range.lowerBound, whole.range.upperBound - 1)
            let token = text.ellipsis(at: index)
            return [StringLine.Part(line: whole.truncated(width: room, type: truncation == .start ? 0 : truncation == .end ? 1 : 2, token: token) ?? whole)]
        }
        let spread = Spread(whole, text)
        if isLast, place.tightens, spread.total > 0, (natural - room) / spread.total <= Self.tightest {
            whole.tighten { spread.shift(at: $0) * (natural - room) / spread.total }
            return [StringLine.Part(line: whole)]
        }

        let start = whole.range.lowerBound, stops = spread.stops, end = stops.count - 1
        /// The room some text at the start takes, and some at the end.
        func shift(_ stop: Int) -> Double { tightness * spread.shift(at: stops[stop]) }
        var tightness = 0.0
        func head(_ stop: Int) -> Double { whole.caret(at: stops[stop]).primary - shift(stop) }
        func tail(_ stop: Int) -> Double {
            stop == end ? 0 : natural - tightness * spread.total - head(stop)
        }
        func ellipsis(_ stop: Int) -> EngineLine? { text.ellipsis(at: stops[min(max(stop, 0), max(end - 1, 0))]) }
        func trimmed(_ stop: Int) -> Int {
            var stop = stop
            while stop > 0, spread.isSpace(at: stops[stop - 1]) { stop -= 1 }
            return stop
        }

        guard let wide = ellipsis(truncation == .start ? 0 : end - 1)?.width else { return [StringLine.Part(line: whole)] }
        var left = end, right = end
        if truncation != .end || head(end) + wide > room + 1e-6 {
            tightness = place.tightens ? Self.tightest : 0
            switch truncation {
            case .end:
                while left > 0, head(trimmed(left)) + wide > room + 1e-6 { left -= 1 }
            case .start:
                (left, right) = (0, 0)
                while right < end, spread.isSpace(at: stops[right]) || tail(right) + wide > room + 1e-6 { right += 1 }
            case .middle:
                left = 0
                // A character at a time from the side that has less.
                func fits(_ left: Int, _ right: Int) -> Bool { left <= right && head(left) + tail(right) + wide <= room + 1e-6 }
                while left < right {
                    if tail(right) <= head(left), right > 0, fits(left, right - 1) { right -= 1 }
                    else if fits(left + 1, right) { left += 1 }
                    else if right > 0, fits(left, right - 1) { right -= 1 }
                    else { break }
                }
                while right < end, spread.isSpace(at: stops[right]) { right += 1 }
            }
        }
        left = trimmed(left)
        var parts: [StringLine.Part] = []
        let tight = tightness
        if left > 0 {
            let line = text.line(start ..< stops[left], offset: place.indent)
            if tight > 0 { line.tighten { tight * spread.shift(at: $0) } }
            parts.append(StringLine.Part(line: line))
        }
        var x = head(left)
        if let token = ellipsis(truncation == .start ? right - 1 : left) {
            parts.append(StringLine.Part(line: token, x: x))
            x += token.width
        }
        if right < end {
            let line = text.line(stops[right] ..< whole.range.upperBound, offset: place.indent)
            let before = spread.shift(at: stops[right])
            if tight > 0 { line.tighten { tight * (spread.shift(at: $0) - before) } }
            parts.append(StringLine.Part(line: line, x: x))
        }
        return parts
    }

    /// How much nearer the start of a line each of its characters is when
    /// each is as much nearer the one before it as its font's size. A word's
    /// last character is half of that nearer, and the space after it half of
    /// it further.
    private struct Spread {
        /// Where the characters start, and where the last that isn't a space
        /// ends.
        private(set) var stops: [Int] = []
        private var shifts: [Double] = []
        private var spaces: [Bool] = []
        private(set) var total = 0.0

        init(_ line: EngineLine, _ text: EngineText) {
            let units = text.typesetter.text.units
            func isSpace(_ index: Int) -> Bool { index < units.count && [0x20, 0x0A, 0x0B, 0x0C, 0x0D, 0x85, 0x2028, 0x2029].contains(units[index]) }
            var stop = line.range.lowerBound, end = line.range.upperBound
            while end > stop, isSpace(end - 1) { end -= 1 }
            var sizes: [Double] = []
            while stop < end {
                stops.append(stop)
                sizes.append(text.size(at: stop))
                stop = max(stop + 1, text.typesetter.clusterBreak(from: stop, width: -1))
            }
            spaces = stops.map(isSpace)
            stops.append(end)
            spaces.append(true)
            var sum = 0.0
            for (index, size) in sizes.enumerated() {
                let endsWord = !spaces[index] && index + 1 < sizes.count && spaces[index + 1]
                let followsWord = spaces[index] && index > 0 && !spaces[index - 1]
                shifts.append(index == 0 ? 0 : sum + (endsWord ? size / 2 : followsWord ? -size / 2 : 0))
                if index + 1 < sizes.count { total += size }
                sum += size
            }
            shifts.append(total)
        }

        private func position(_ index: Int) -> Int {
            var low = 0, high = stops.count - 1
            while low < high {
                let middle = (low + high + 1) / 2
                if stops[middle] <= index { low = middle } else { high = middle - 1 }
            }
            return low
        }

        func shift(at index: Int) -> Double { shifts[position(index)] }
        func isSpace(at index: Int) -> Bool { spaces[position(index)] }
    }
}

// MARK: - Drawing

extension StringLine {
    /// Draws the line with its start on its baseline at a point.
    public func draw(in context: UnsafeMutableRawPointer, at origin: CGPoint, flipped: Bool, backgroundLeading: Bool = false, ink: any StringInk) {
        Graphics.setTextMatrix?(context, CGAffineTransform(a: 1, b: 0, c: 0, d: flipped ? -1 : 1, tx: 0, ty: 0))
        let up: Double = flipped ? -1 : 1
        let matrix = Graphics.getCTM?(context)
        let scale = matrix.map { abs(Double($0.a * $0.d - $0.b * $0.c)).squareRoot() } ?? 1, pixels = scale > 0 ? scale : 1
        /// A box from a distance above the baseline to one below it.
        func fill(_ left: Double, _ right: Double, above: Double, below: Double) {
            guard right > left else { return }
            let y = Double(origin.y)
            let low = min(y + up * above, y - up * below)
            Graphics.fillRect?(context, CGRect(origin: CGPoint(x: origin.x + CGFloat(left), y: CGFloat(low)),
                                               size: CGSize(width: CGFloat(right - left), height: CGFloat(above + below))))
        }
        for part in parts {
            for run in part.line.runs where ink.set(.background, piece: run.piece, attributes: run.own?.dictionary, in: context) {
                let (left, right) = run.extent
                fill(part.x + left, min(part.x + right, usedWidth), above: ascent, below: descent + (backgroundLeading ? leading : 0))
            }
        }
        for part in parts {
            let end = part.x + part.line.contentWidth
            for run in part.line.runs {
                let attributes = run.own?.dictionary, offset = run.own?.baselineOffset ?? 0
                if ink.set(.text, piece: run.piece, attributes: attributes, in: context) {
                    Graphics.saveGState?(context)
                    if run.strokeWidth != 0 { _ = ink.set(.outline, piece: run.piece, attributes: attributes, in: context) }
                    Graphics.setTextPosition?(context, origin.x + CGFloat(part.x), origin.y + CGFloat(up * offset))
                    run.draw(run.glyphs.indices, in: context)
                    Graphics.restoreGState?(context)
                }
                let styles = ink.lines(piece: run.piece, attributes: attributes)
                let (left, right) = run.extent
                func rule(_ style: Int, _ place: (position: Double, thickness: Double), _ kind: StringPart) {
                    guard style & 0xFF != 0, ink.set(kind, piece: run.piece, attributes: attributes, in: context) else { return }
                    // On whole pixels, centered where the font has it, but one
                    // under the text no nearer than it is thick. A double one
                    // is two thinner ones, as far apart as they are thick.
                    func whole(_ length: Double) -> Double { max(1, (length * pixels - 1e-3).rounded(.up)) }
                    let single = whole(place.thickness), isDouble = style & 0xFF == 9
                    let thickness = isDouble ? max(1, (place.thickness * pixels * 0.75).rounded(.down)) : style & 0xFF == 2 ? whole(place.thickness * 2) : single
                    let center = abs(place.position) * pixels, half = (isDouble ? 3 : 1) * thickness / 2
                    var top = place.position > 0 ? (center + half + 1e-6).rounded() : -(center - half + 1e-6).rounded()
                    if kind == .underline { top = min(top, -single) }
                    for line in 0 ..< (isDouble ? 2 : 1) {
                        let above = offset + (top - Double(line) * 2 * thickness) / pixels
                        fill(part.x + left, min(part.x + right, end), above: above, below: thickness / pixels - above)
                    }
                }
                rule(styles.underline, run.underline, .underline)
                rule(styles.strikethrough, run.strikethrough, .strikethrough)
            }
        }
    }
}
