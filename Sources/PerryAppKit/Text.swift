import CPerryGeometry
import Glibc
import PerryCoreTextShared
import PerryObjCInterop

// Text, as AppKit measures and draws it for cells, string drawing and
// attributed strings: runs of one font and color, broken into lines between
// words to fit a width, drawn through CoreGraphics' text functions in the
// current context, upright whether or not its y axis points down. And
// NSStringDrawing, AppKit's additions to NSString and NSAttributedString,
// with NSParagraphStyle for their alignment and line breaks.

/// A piece of text in one style.
struct TextRun {
    var text: String
    var font: NSFont
    var color: NSColor?
    var background: NSColor?
    var underline = false
    var strikethrough = false
    /// The dictionary it was made from, for what else that has.
    var attributes: NSObject?
}

/// The style of a paragraph: NSTextAlignment, as arm64 Macs number it,
/// left 0, center 1, right 2, justified 3, natural 4 (left here); NSLineBreakMode word wrap 0, char
/// wrap 1, clip 2, truncating head 3, tail 4, middle 5.
struct TextStyle {
    var alignment = 4
    var lineBreakMode = 0
    var lineSpacing: CGFloat = 0
    /// Lines at most, 0 for any number.
    var maximumLines = 0
}

enum Text {
    /// A context to measure text in.
    nonisolated(unsafe) private static var scratch: CGRef?
    /// Widths measured, by font and text.
    nonisolated(unsafe) private static var widths: [String: CGFloat] = [:]

    /// The width of `text` in `font`, on one line.
    static func width(_ text: String, font: NSFont) -> CGFloat {
        guard !text.isEmpty else { return 0 }
        let key = "\(font.drawingName)|\(font.drawingSize)|\(text)"
        if let width = widths[key] { return width }
        let width = EngineStrings.isOn ? EngineStrings.width(text, font: font) : measure(text, font: font)
        if widths.count > 8192 { widths = [:] }
        widths[key] = width
        return width
    }

    private static func measure(_ text: String, font: NSFont) -> CGFloat {
        if scratch == nil { scratch = CG.makeContext(size: CGSize(width: 1, height: 1), scale: 1) }
        guard let context = scratch else { return CGFloat(text.count) * font.size * 0.55 }
        CG.saveGState(context)
        defer { CG.restoreGState(context) }
        font.drawingName.withCString { CG.selectFont(context, $0, font.drawingSize, 1) }
        CG.setTextDrawingMode(context, 3) // invisible
        CG.setTextPosition(context, 0, 0)
        show(text, in: context)
        return CG.getTextPosition(context).x
    }

    /// Shows `text`, a tab as a space: the font has no glyph for one, so it
    /// would draw its missing-glyph box. (Tab stops are not laid out here.)
    private static func show(_ text: String, in context: CGRef) {
        var utf8 = Array((text.contains("\t") ? String(text.map { $0 == "\t" ? " " : $0 }) : text).utf8)
        utf8.withUnsafeMutableBufferPointer { buffer in
            buffer.baseAddress!.withMemoryRebound(to: CChar.self, capacity: buffer.count) { CG.showText(context, $0, buffer.count) }
        }
    }

    static func ascent(_ font: NSFont) -> CGFloat { EngineStrings.isOn ? EngineStrings.ascent(font) : (font.size * 0.95).rounded(.up) }
    static func lineHeight(_ font: NSFont) -> CGFloat { EngineStrings.isOn ? EngineStrings.height(font) : (font.size * 1.19).rounded(.up) }

    /// A laid-out line: its pieces, each with its width.
    struct Line {
        var pieces: [(run: TextRun, width: CGFloat)] = []
        var width: CGFloat = 0
        var ascent: CGFloat = 0
        var height: CGFloat = 0
        /// The line as the engine has it, and its colors, when it is the engine's.
        var set: StringLine?
        var ink: RunsInk?
        var text: String { pieces.map(\.run.text).joined() }
    }

    /// The fonts FontConfig has for characters a font's own face lacks, by
    /// the font's drawing name and size and the character; nil when none has it.
    nonisolated(unsafe) private static var fallbackFonts: [String: NSFont?] = [:]

    private static func fallbackFont(for scalar: Unicode.Scalar, from font: NSFont) -> NSFont? {
        let key = "\(font.drawingName)|\(font.drawingSize)|\(scalar.value)"
        if let known = fallbackFonts[key] { return known }
        var found: NSFont?
        if let name = fallbackFontName(for: scalar, in: font.objcObject) { found = NSFont(name: name, size: font.size) }
        if fallbackFonts.count > 1024 { fallbackFonts = [:] }
        fallbackFonts[key] = found
        return found
    }

    /// `runs` with each character above ASCII that its font's face has no
    /// glyph for, as ⎋ is for most, in a run of the font that has it.
    static func withFallbackFonts(_ runs: [TextRun]) -> [TextRun] {
        guard runs.contains(where: { $0.text.unicodeScalars.contains { $0.value > 0x7F } }) else { return runs }
        var result: [TextRun] = []
        for run in runs {
            var text = ""
            var font = run.font
            func flush() {
                guard !text.isEmpty else { return }
                var piece = run
                piece.text = text
                piece.font = font
                result.append(piece)
                text = ""
            }
            for scalar in run.text.unicodeScalars {
                let wanted = scalar.value > 0x7F ? (fallbackFont(for: scalar, from: run.font) ?? run.font) : run.font
                if wanted !== font { flush(); font = wanted }
                text.unicodeScalars.append(scalar)
            }
            flush()
        }
        return result
    }

    /// `runs` broken into lines no wider than `width` (infinite for no
    /// wrapping): at line endings, then between words, and within a word too
    /// long for a line. Lines past `style.maximumLines` are left out, and
    /// the last shown is cut short with an ellipsis when text was.
    static func layout(_ runs: [TextRun], width: CGFloat, style: TextStyle = TextStyle()) -> [Line] {
        if EngineStrings.isOn, let lines = EngineStrings.layout(runs, width: width, style: style) { return lines }
        let runs = withFallbackFonts(runs)
        var lines: [Line] = []
        var line = Line()
        let wraps = width.isFinite && style.lineBreakMode <= 1
        func finish() {
            if line.pieces.isEmpty, let run = runs.last {
                line.ascent = ascent(run.font)
                line.height = lineHeight(run.font)
            }
            lines.append(line)
            line = Line()
        }
        func append(_ text: String, _ run: TextRun) {
            guard !text.isEmpty else { return }
            var piece = run
            piece.text = text
            let w = self.width(text, font: run.font)
            if let last = line.pieces.indices.last, line.pieces[last].run.font === run.font, line.pieces[last].run.color === run.color,
               line.pieces[last].run.underline == run.underline, line.pieces[last].run.strikethrough == run.strikethrough,
               line.pieces[last].run.background === run.background {
                line.pieces[last].run.text += text
                line.pieces[last].width = self.width(line.pieces[last].run.text, font: run.font)
            } else {
                line.pieces.append((piece, w))
            }
            line.width = line.pieces.reduce(0) { $0 + $1.width }
            line.ascent = max(line.ascent, ascent(run.font))
            line.height = max(line.height, lineHeight(run.font))
        }
        for (run, paragraphs) in zip(runs, LineEndings.lines(ofRuns: runs.map(\.text))) {
            for (index, paragraph) in paragraphs.enumerated() {
                if index > 0 { finish() }
                guard wraps else {
                    append(paragraph, run)
                    continue
                }
                // Words with the spaces after them.
                var words: [String] = []
                var current = ""
                for character in paragraph {
                    current.append(character)
                    if character == " " {
                        words.append(current)
                        current = ""
                    }
                }
                if !current.isEmpty { words.append(current) }
                for word in words {
                    let trimmed = word.trimmingSpaces
                    let fits = line.width + self.width(trimmed, font: run.font) <= width
                    if fits || line.pieces.isEmpty && self.width(trimmed, font: run.font) <= width {
                        append(word, run)
                        continue
                    }
                    if !line.pieces.isEmpty { finish() }
                    if self.width(trimmed, font: run.font) <= width {
                        append(word, run)
                        continue
                    }
                    // Too long for any line: broken between characters.
                    for character in word {
                        if !line.pieces.isEmpty, line.width + self.width(String(character), font: run.font) > width { finish() }
                        append(String(character), run)
                    }
                }
            }
        }
        if !line.pieces.isEmpty || lines.isEmpty { finish() }
        // Trailing spaces take no room at a line's end.
        for index in lines.indices {
            guard let last = lines[index].pieces.indices.last else { continue }
            let text = lines[index].pieces[last].run.text
            let trimmed = String(text.reversed().drop { $0 == " " }.reversed())
            if trimmed != text {
                lines[index].pieces[last].run.text = trimmed
                lines[index].pieces[last].width = self.width(trimmed, font: lines[index].pieces[last].run.font)
                lines[index].width = lines[index].pieces.reduce(0) { $0 + $1.width }
            }
        }
        if style.maximumLines > 0, lines.count > style.maximumLines {
            let cut = lines[style.maximumLines...].map(\.text).joined(separator: " ")
            lines = Array(lines.prefix(style.maximumLines))
            if var last = lines.popLast(), let piece = last.pieces.last {
                last.pieces[last.pieces.count - 1].run.text += " " + cut
                last.pieces[last.pieces.count - 1].width = self.width(last.pieces[last.pieces.count - 1].run.text, font: piece.run.font)
                last.width = last.pieces.reduce(0) { $0 + $1.width }
                lines.append(last)
            }
        }
        // Truncating modes, and wrapped text cut at its last line, end in an
        // ellipsis when they don't fit.
        if width.isFinite, style.lineBreakMode >= 3 || style.maximumLines > 0 {
            for index in lines.indices where lines[index].width > width {
                lines[index] = truncated(lines[index], width: width, mode: style.lineBreakMode)
            }
        }
        return lines
    }

    /// A line cut short with an ellipsis to fit `width`.
    static func truncated(_ line: Line, width: CGFloat, mode: Int) -> Line {
        guard let first = line.pieces.first else { return line }
        let font = first.run.font
        let full = line.text
        let ellipsis = "…"
        func fits(_ text: String) -> Bool { self.width(text, font: font) <= width }
        // A longer cut is never narrower, so the most characters that fit
        // are found by halving: a line can be a whole document's remainder
        // (a license shown in a few lines), far too long to shorten a
        // character at a time.
        let characters = Array(full)
        func longest(_ text: (Int) -> String) -> String {
            var low = 0, high = characters.count
            while low < high {
                let middle = (low + high + 1) / 2
                if fits(text(middle)) { low = middle } else { high = middle - 1 }
            }
            return text(low)
        }
        let result: String
        switch mode {
        case 3:
            result = longest { ellipsis + String(characters[(characters.count - $0)...]) }
        case 5:
            // The head keeps the odd character, as halves of the line do.
            result = longest { String(characters[..<(($0 + 1) / 2)]) + ellipsis + String(characters[(characters.count - $0 / 2)...]) }
        default:
            result = longest { String(characters[..<$0]).trimmingTrailingSpaces + ellipsis }
        }
        var run = first.run
        run.text = result
        var cut = Line()
        cut.pieces = [(run, self.width(result, font: font))]
        (cut.width, cut.ascent, cut.height) = (cut.pieces[0].width, line.ascent, line.height)
        return cut
    }

    /// The size laid-out lines take.
    static func size(_ lines: [Line], style: TextStyle = TextStyle()) -> CGSize {
        let width = lines.map(\.width).max() ?? 0
        if let first = lines.first?.set, let last = lines.last?.set {
            return CGSize(width: width.rounded(.up), height: CGFloat(last.top + last.height - first.top).rounded(.up))
        }
        let height = lines.reduce(0) { $0 + $1.height } + CGFloat(max(0, lines.count - 1)) * style.lineSpacing
        return CGSize(width: width.rounded(.up), height: height.rounded(.up))
    }

    static func size(_ runs: [TextRun], width: CGFloat = .infinity, style: TextStyle = TextStyle()) -> CGSize {
        size(layout(runs, width: width, style: style), style: style)
    }

    /// Draws laid-out lines from the top of `rect` in the current context,
    /// aligned in its width.
    static func draw(_ lines: [Line], in rect: CGRect, style: TextStyle = TextStyle()) {
        guard let context = NSGraphicsContext.currentCG else { return }
        if lines.first?.set != nil { return EngineStrings.draw(lines, in: rect, style: style, context: context) }
        let flipped = NSGraphicsContext.current?.flipped ?? false
        var top: CGFloat = 0
        for line in lines {
            let x: CGFloat
            switch style.alignment {
            case 1: x = rect.minX + ((rect.width - line.width) / 2).rounded()
            case 2: x = rect.maxX - line.width
            default: x = rect.minX
            }
            var position = x
            let baseline = top + line.ascent
            for piece in line.pieces {
                let y = flipped ? rect.minY + baseline : rect.maxY - baseline
                draw(piece.run, at: CGPoint(x: position, y: y), width: piece.width, lineTop: flipped ? rect.minY + top : rect.maxY - top,
                     lineHeight: line.height, flipped: flipped, context: context)
                position += piece.width
            }
            top += line.height + style.lineSpacing
        }
    }

    /// Draws a run with its baseline at `point`.
    private static func draw(_ run: TextRun, at point: CGPoint, width: CGFloat, lineTop: CGFloat, lineHeight: CGFloat, flipped: Bool,
                             context: CGRef) {
        CG.saveGState(context)
        defer { CG.restoreGState(context) }
        if let background = run.background {
            CG.setFill(context, background)
            CG.fillRect(context, CGRect(x: point.x, y: flipped ? lineTop : lineTop - lineHeight, width: width, height: lineHeight))
        }
        let color = run.color ?? NSColor.textColor()
        CG.setFill(context, color)
        run.font.drawingName.withCString { CG.selectFont(context, $0, run.font.drawingSize, 1) }
        CG.setTextDrawingMode(context, 0)
        CG.setTextMatrix(context, CGAffineTransform(a: 1, b: 0, c: 0, d: flipped ? -1 : 1, tx: 0, ty: 0))
        CG.setTextPosition(context, point.x, point.y)
        if run.text != "\t" { show(run.text, in: context) }
        let thickness = max(1, run.font.size / 14)
        if run.underline {
            let y = flipped ? point.y + thickness * 1.5 : point.y - thickness * 2.5
            CG.fillRect(context, CGRect(x: point.x, y: y, width: width, height: thickness))
        }
        if run.strikethrough {
            let middle = run.font.size * 0.3
            CG.fillRect(context, CGRect(x: point.x, y: flipped ? point.y - middle : point.y + middle - thickness, width: width, height: thickness))
        }
    }

    static func draw(_ runs: [TextRun], in rect: CGRect, style: TextStyle = TextStyle()) {
        draw(layout(runs, width: rect.width > 0 ? rect.width : .infinity, style: style), in: rect, style: style)
    }

    /// Without usesLineFragmentOrigin the origin is the first baseline,
    /// even when the caller supplies a zero-sized rectangle for a glyph.
    static func drawOnBaseline(_ lines: [Line], in rect: CGRect, style: TextStyle) {
        guard let first = lines.first else { return }
        let flipped = NSGraphicsContext.current?.flipped ?? false
        let top = rect.origin.y + (flipped ? -first.ascent : first.ascent)
        let box = CGRect(x: rect.origin.x, y: top, width: rect.width, height: 0)
        draw([first], in: box, style: style)
    }

    /// Fixed-width nib labels and check boxes are sized for the Mac system
    /// font. Fit a slightly wider fallback face before truncating the title.
    static func drawFittingTitle(_ runs: [TextRun], in rect: CGRect, style: TextStyle) {
        if rect.width > 0, let context = NSGraphicsContext.currentCG,
           runs.allSatisfy({ $0.font.drawingName.hasPrefix("DejaVu Sans") }) {
            let lines = layout(runs, width: .infinity, style: style)
            if let line = lines.first, lines.count == 1,
               line.width > rect.width, rect.width >= line.width * 0.92 {
                CG.saveGState(context)
                defer { CG.restoreGState(context) }
                CG.translateCTM(context, rect.minX, 0)
                CG.scaleCTM(context, rect.width / line.width, 1)
                draw(lines, in: CGRect(x: 0, y: rect.minY, width: line.width, height: rect.height), style: style)
                return
            }
        }
        draw(runs, in: rect, style: style)
    }

    // MARK: Attributed strings

    /// The runs of an NSAttributedString, in its fonts and colors (`font`
    /// and `color` where it has none), and its first paragraph style.
    static func runs(_ attributed: NSObject, font: NSFont, color: NSColor?) -> (runs: [TextRun], paragraph: NSObject?) {
        guard let stringObject = Send.object(attributed.objcObject, "string") else { return ([], nil) }
        let string = String(objCArgument: stringObject)
        let units = Array(string.utf16)
        var runs: [TextRun] = []
        var paragraph: NSObject?
        var location = 0
        typealias AttributesAt = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UInt, UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?
        let attributesAt = unsafeBitCast(ObjCRuntime.msgSend, to: AttributesAt.self)
        while location < units.count {
            var range = NSRange(location: 0, length: 0)
            let attributes = attributesAt(attributed.objcObject, ObjCRuntime.selector("attributesAtIndex:effectiveRange:"), UInt(location), &range)
                .map(NSObject.init)?.as(NSDictionary.self)
            let end = min(units.count, max(location + 1, Int(range.location + range.length)))
            let text = String(decoding: units[location..<end], as: UTF16.self)
            var run = TextRun(text: text, font: font, color: color)
            if let attributes { style(&run, attributes, paragraph: &paragraph) }
            runs.append(run)
            location = end
        }
        return (runs, paragraph)
    }

    /// The font, colors and lines an attributes dictionary names.
    static func style(_ run: inout TextRun, _ attributes: NSDictionary, paragraph: inout NSObject?) {
        if run.attributes == nil { run.attributes = attributes }
        if let font = attributes.object(forKey: "NSFont")?.as(NSFont.self) { run.font = font }
        if let color = attributes.object(forKey: "NSColor")?.as(NSColor.self) { run.color = color }
        if let background = attributes.object(forKey: "NSBackgroundColor")?.as(NSColor.self) { run.background = background }
        if let underline = attributes.object(forKey: "NSUnderline") { run.underline = Send.integer(underline.objcObject, "integerValue") != 0 }
        if let strike = attributes.object(forKey: "NSStrikethrough") { run.strikethrough = Send.integer(strike.objcObject, "integerValue") != 0 }
        if attributes.object(forKey: "NSLink") != nil {
            if attributes.object(forKey: "NSColor") == nil { run.color = NSColor.linkColor() }
            run.underline = true
        }
        if paragraph == nil { paragraph = attributes.object(forKey: "NSParagraphStyle") }
    }

    /// A paragraph style's alignment and line breaks.
    static func style(_ paragraph: NSObject?, into style: inout TextStyle) {
        guard let paragraph else { return }
        // As the program numbers it.
        style.alignment = Alignment.app(Send.integer(paragraph.objcObject, "alignment"))
        style.lineBreakMode = Send.integer(paragraph.objcObject, "lineBreakMode")
        style.lineSpacing = CGFloat(Send.double(paragraph.objcObject, "lineSpacing"))
    }

    /// The runs and style of a string with attributes.
    static func runs(_ string: String, attributes: NSObject?) -> (runs: [TextRun], style: TextStyle) {
        var run = TextRun(text: string, font: NSFont(name: "Helvetica", size: 12), color: NSColor.blackColor())
        var paragraph: NSObject?
        if let attributes = attributes?.as(NSDictionary.self) { self.style(&run, attributes, paragraph: &paragraph) }
        var style = TextStyle()
        self.style(paragraph, into: &style)
        return ([run], style)
    }
}

/// Foundation's NSRange.
typealias NSRange = PerryRange

extension PerryRange: ObjCStructure {
    public typealias ObjCType = PerryRange
    public static var objCTypeEncoding: String { "{_NSRange=QQ}" }
}

extension String {
    var trimmingSpaces: String { String(drop { $0 == " " }.reversed().drop { $0 == " " }.reversed()) }
    var trimmingTrailingSpaces: String { String(reversed().drop { $0 == " " }.reversed()) }
}

extension Send {
    static func integer(_ receiver: Object?, _ selector: String) -> Int {
        guard let receiver else { return 0 }
        typealias F = @convention(c) (Object, Selector) -> Int
        return unsafeBitCast(ObjCRuntime.msgSend, to: F.self)(receiver, ObjCRuntime.selector(selector))
    }

    static func double(_ receiver: Object?, _ selector: String) -> Double {
        guard let receiver else { return 0 }
        typealias F = @convention(c) (Object, Selector) -> Double
        return unsafeBitCast(ObjCRuntime.msgSend, to: F.self)(receiver, ObjCRuntime.selector(selector))
    }
}

// MARK: - NSStringDrawing

/// NSStringDrawingOptions: uses line fragment origin 1 (wrapping in the
/// rectangle's width; otherwise one line, from the baseline).
private let usesLineFragmentOrigin: UInt = 1

@ObjCWrapper("NSString")
class NSString: NSObject {}

@ObjCCategory("NSStringDrawing")
extension NSString {
    @ObjCMethod("_sizeWithSize:attributes:")
    func size(within size: CGSize, attributes: NSObject?) -> CGSize {
        boundingRect(with: size, options: usesLineFragmentOrigin, attributes: attributes).size
    }

    @ObjCMethod("sizeWithAttributes:")
    func size(withAttributes attributes: NSObject?) -> CGSize {
        if EngineStrings.isOn { return EngineStrings.size(EngineStrings.text(stringValue, attributes: attributes)) }
        let (runs, style) = Text.runs(stringValue, attributes: attributes)
        return Text.size(runs, style: style)
    }

    @ObjCMethod("drawAtPoint:withAttributes:")
    func draw(at point: CGPoint, withAttributes attributes: NSObject?) {
        if EngineStrings.isOn { return EngineStrings.draw(EngineStrings.text(stringValue, attributes: attributes), at: point) }
        let (runs, style) = Text.runs(stringValue, attributes: attributes)
        let lines = Text.layout(runs, width: .infinity, style: style)
        let size = Text.size(lines, style: style)
        // The point is the text's origin: its top left in a flipped view,
        // its bottom left otherwise.
        let flipped = NSGraphicsContext.current?.flipped ?? false
        Text.draw(lines, in: CGRect(x: point.x, y: flipped ? point.y : point.y, width: size.width, height: size.height), style: style)
    }

    @ObjCMethod("drawInRect:withAttributes:")
    func draw(in rect: CGRect, withAttributes attributes: NSObject?) {
        if EngineStrings.isOn { return EngineStrings.draw(EngineStrings.text(stringValue, attributes: attributes), in: rect) }
        let (runs, style) = Text.runs(stringValue, attributes: attributes)
        Text.draw(runs, in: rect, style: style)
    }

    @ObjCMethod("drawWithRect:options:attributes:")
    func draw(with rect: CGRect, options: UInt, attributes: NSObject?) {
        draw(with: rect, options: options, attributes: attributes, context: nil)
    }

    @ObjCMethod("drawWithRect:options:attributes:context:")
    func draw(with rect: CGRect, options: UInt, attributes: NSObject?, context: NSObject?) {
        if EngineStrings.isOn { return EngineStrings.draw(EngineStrings.text(stringValue, attributes: attributes), in: rect, options: options) }
        var (runs, style) = Text.runs(stringValue, attributes: attributes)
        if options & usesLineFragmentOrigin == 0 {
            style.maximumLines = 1
            let lines = Text.layout(runs, width: rect.width > 0 ? rect.width : .infinity, style: style)
            Text.drawOnBaseline(lines, in: rect, style: style)
        } else {
            Text.draw(runs, in: rect, style: style)
        }
    }

    @ObjCMethod("boundingRectWithSize:options:attributes:")
    func boundingRect(with size: CGSize, options: UInt, attributes: NSObject?) -> CGRect {
        boundingRect(with: size, options: options, attributes: attributes, context: nil)
    }

    @ObjCMethod("boundingRectWithSize:options:attributes:context:")
    func boundingRect(with size: CGSize, options: UInt, attributes: NSObject?, context: NSObject?) -> CGRect {
        if EngineStrings.isOn { return EngineStrings.bounds(EngineStrings.text(stringValue, attributes: attributes), size, options: options, context: context) }
        let (runs, style) = Text.runs(stringValue, attributes: attributes)
        let width = options & usesLineFragmentOrigin != 0 && size.width > 0 ? size.width : .infinity
        return CGRect(origin: .zero, size: Text.size(runs, width: width, style: style))
    }
}

@ObjCWrapper("NSAttributedString")
class NSAttributedString: NSObject {}

@ObjCCategory("NSStringDrawing")
extension NSAttributedString {
    private func laidOut(width: CGFloat) -> (lines: [Text.Line], style: TextStyle) {
        let (runs, paragraph) = Text.runs(self, font: NSFont(name: "Helvetica", size: 12), color: NSColor.blackColor())
        var style = TextStyle()
        Text.style(paragraph, into: &style)
        return (Text.layout(runs, width: width, style: style), style)
    }

    @ObjCMethod("size")
    func attributedSize() -> CGSize {
        if EngineStrings.isOn { return EngineStrings.size(EngineStrings.text(self)) }
        let (lines, style) = laidOut(width: .infinity)
        return Text.size(lines, style: style)
    }

    @ObjCMethod("drawAtPoint:")
    func draw(at point: CGPoint) {
        if EngineStrings.isOn { return EngineStrings.draw(EngineStrings.text(self), at: point) }
        let (lines, style) = laidOut(width: .infinity)
        let size = Text.size(lines, style: style)
        Text.draw(lines, in: CGRect(origin: point, size: size), style: style)
    }

    @ObjCMethod("drawInRect:")
    func draw(in rect: CGRect) {
        if EngineStrings.isOn { return EngineStrings.draw(EngineStrings.text(self), in: rect) }
        let (lines, style) = laidOut(width: rect.width > 0 ? rect.width : .infinity)
        Text.draw(lines, in: rect, style: style)
    }

    @ObjCMethod("drawWithRect:options:") func draw(with rect: CGRect, options: UInt) { draw(with: rect, options: options, context: nil) }
    @ObjCMethod("drawWithRect:options:context:") func draw(with rect: CGRect, options: UInt, context: NSObject?) {
        if EngineStrings.isOn { return EngineStrings.draw(EngineStrings.text(self), in: rect, options: options) }
        if options & usesLineFragmentOrigin == 0 {
            let (lines, style) = laidOut(width: .infinity)
            Text.drawOnBaseline(lines, in: rect, style: style)
        } else {
            draw(in: rect)
        }
    }

    @ObjCMethod("boundingRectWithSize:options:")
    func boundingRect(with size: CGSize, options: UInt) -> CGRect { boundingRect(with: size, options: options, context: nil) }

    @ObjCMethod("boundingRectWithSize:options:context:")
    func boundingRect(with size: CGSize, options: UInt, context: NSObject?) -> CGRect {
        if EngineStrings.isOn { return EngineStrings.bounds(EngineStrings.text(self), size, options: options, context: context) }
        let width = options & usesLineFragmentOrigin != 0 && size.width > 0 ? size.width : .infinity
        let (lines, style) = laidOut(width: width)
        return CGRect(origin: .zero, size: Text.size(lines, style: style))
    }
}

@ObjCCategory("NSAttributedStringKitAdditions")
extension NSAttributedString {
    /// A copy of the attributes of the character at `index`; none past the end,
    /// where AppKit raises (an editor asks of the empty text it starts with).
    private func attributesCopy(at index: UInt) -> NSMutableDictionary {
        let result = NSMutableDictionary.empty()
        guard index < UInt(max(0, Send.integer(objcObject, "length"))) else { return result }
        typealias AttributesAt = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UInt, UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?
        let attributes = unsafeBitCast(ObjCRuntime.msgSend, to: AttributesAt.self)(objcObject, ObjCRuntime.selector("attributesAtIndex:effectiveRange:"),
                                                                                    index, nil)
        Send.void(result.objcObject, "addEntriesFromDictionary:", attributes)
        return result
    }

    /// The character attributes at the range's start: all but the paragraph's.
    @ObjCMethod("fontAttributesInRange:")
    func fontAttributes(in range: NSRange) -> NSObject {
        let attributes = attributesCopy(at: range.location)
        Send.void(attributes.objcObject, "removeObjectForKey:", "NSParagraphStyle".objCArgument())
        return attributes
    }

    /// The paragraph attributes at the range's start: its paragraph style.
    @ObjCMethod("rulerAttributesInRange:")
    func rulerAttributes(in range: NSRange) -> NSObject {
        let result = NSMutableDictionary.empty()
        if let style = attributesCopy(at: range.location).object(forKey: "NSParagraphStyle") { result.set(style, forKey: "NSParagraphStyle") }
        return result
    }
}

// AppKit typed streams store only the float fields selected by a bit mask.
private func decodeTextStyleFloats(_ decoded: Coder, mask: UInt16, count: Int) -> [Float] {
    var packed = [Float](repeating: 0, count: mask.nonzeroBitCount)
    if !packed.isEmpty {
        let type = "[\(packed.count)f]"
        packed.withUnsafeMutableBytes { bytes in
            type.withCString { decoded.coder.sendDecodeValue(ofObjCType: $0, at: bytes.baseAddress!) }
        }
    }
    var values = packed.makeIterator()
    return (0..<count).map { mask & (1 << $0) != 0 ? values.next()! : 0 }
}

private func encodeTextStyleFloats(_ encoder: Encoder, _ values: [Float]) {
    guard !values.isEmpty else { return }
    typealias Encode = @convention(c) (
        UnsafeMutableRawPointer, UnsafeRawPointer, UnsafePointer<CChar>, UnsafeRawPointer
    ) -> Void
    let encode = unsafeBitCast(ObjCRuntime.msgSend, to: Encode.self)
    "[\(values.count)f]".withCString { type in
        values.withUnsafeBytes {
            encode(encoder.coder.objcObject, ObjCRuntime.selector("encodeValueOfObjCType:at:"), type, $0.baseAddress!)
        }
    }
}

// MARK: - NSParagraphStyle

@ObjCClass("NSParagraphStyle")
open class NSParagraphStyle: NSObject {
    var alignment = 4
    var lineBreakMode = 0
    var lineBreakStrategy: UInt = 0
    var lineSpacing: CGFloat = 0
    var paragraphSpacing: CGFloat = 0
    var paragraphSpacingBefore: CGFloat = 0
    var firstLineHeadIndent: CGFloat = 0
    var headIndent: CGFloat = 0
    var tailIndent: CGFloat = 0
    var minimumLineHeight: CGFloat = 0
    var maximumLineHeight: CGFloat = 0
    var lineHeightMultiple: CGFloat = 0
    var baseWritingDirection = -1
    var hyphenationFactor: Float = 0
    var tighteningFactorForTruncation: Float = 0
    var allowsDefaultTighteningForTruncation = true
    var tabStops: NSObject?
    var textBlocks: NSObject?
    var textLists: NSObject?
    var defaultTabInterval: CGFloat = 0
    // Core Text's alone.
    var minimumLineSpacing: CGFloat = 0
    var maximumLineSpacing = CGFloat(EngineParagraph.noMaximum)
    var lineBounds: UInt = 0

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) {
        super.init()
        guard let coder else { return }
        let decoded = Coder(coder: coder)
        if decoded.isKeyed {
            if decoded.has("NSAlignment") { alignment = Alignment.fromArchive(decoded.integer("NSAlignment")) }
            lineBreakMode = decoded.integer("NSLineBreakMode")
            for (name, field) in Self.archivedLengths {
                self[keyPath: field] = decoded.double(name)
            }
            if decoded.has("NSWritingDirection") { baseWritingDirection = decoded.integer("NSWritingDirection") }
            hyphenationFactor = decoded.double("NSHyphenationFactor")
            if decoded.has("NSAllowsDefaultTighteningForTruncation") {
                allowsDefaultTighteningForTruncation = decoded.bool("NSAllowsDefaultTighteningForTruncation")
            }
            tabStops = decoded.object("NSTabStops")
            textBlocks = decoded.object("NSTextBlocks")
            textLists = decoded.object("NSTextLists")
        } else {
            alignment = Alignment.fromArchive(Int(decoded.value("C", UInt8(0))))
            lineBreakMode = Int(decoded.value("C", UInt8(0)))
            tabStops = decoded.nextObject()
            let mask = decoded.value("S", UInt16(0))
            let fields = decodeTextStyleFloats(decoded, mask: mask, count: Self.archivedLengths.count + 1)
            for (index, entry) in Self.archivedLengths.enumerated() {
                self[keyPath: entry.1] = CGFloat(fields[index])
            }
            hyphenationFactor = fields[Self.archivedLengths.count]
        }
    }

    // Order of the floating point fields in an AppKit typed stream.
    nonisolated(unsafe) private static let archivedLengths: [(String, ReferenceWritableKeyPath<NSParagraphStyle, CGFloat>)] = [
        ("NSLineSpacing", \.lineSpacing),
        ("NSParagraphSpacing", \.paragraphSpacing),
        ("NSHeadIndent", \.headIndent),
        ("NSTailIndent", \.tailIndent),
        ("NSFirstLineHeadIndent", \.firstLineHeadIndent),
        ("NSMinLineHeight", \.minimumLineHeight),
        ("NSMaxLineHeight", \.maximumLineHeight),
        ("NSLineHeightMultiple", \.lineHeightMultiple),
        ("NSParagraphSpacingBefore", \.paragraphSpacingBefore),
        ("NSDefaultTabInterval", \.defaultTabInterval),
    ]

    @ObjCMethod("encodeWithCoder:")
    func encode(with coder: NSObject?) {
        guard let coder else { return }
        let encoder = Encoder(coder: coder)
        if encoder.isKeyed {
            encoder.integer(Alignment.fromArchive(alignment), "NSAlignment")
            encoder.integer(lineBreakMode, "NSLineBreakMode")
            for (name, field) in Self.archivedLengths {
                encoder.double(Double(self[keyPath: field]), name)
            }
            encoder.integer(baseWritingDirection, "NSWritingDirection")
            encoder.double(Double(hyphenationFactor), "NSHyphenationFactor")
            encoder.bool(allowsDefaultTighteningForTruncation, "NSAllowsDefaultTighteningForTruncation")
            encoder.object(tabStops, "NSTabStops")
            encoder.object(textBlocks, "NSTextBlocks")
            encoder.object(textLists, "NSTextLists")
        } else {
            encoder.value("C", UInt8(truncatingIfNeeded: Alignment.fromArchive(alignment)))
            encoder.value("C", UInt8(truncatingIfNeeded: lineBreakMode))
            encoder.nextObject(tabStops)
            let fields = Self.archivedLengths.map { Float(self[keyPath: $0.1]) } + [hyphenationFactor]
            var mask: UInt16 = 0
            var values: [Float] = []
            for (index, value) in fields.enumerated() where value != 0 {
                mask |= 1 << index
                values.append(value)
            }
            encoder.value("S", mask)
            encodeTextStyleFloats(encoder, values)
        }
    }

    @ObjCClassMethod("defaultParagraphStyle") static func defaultParagraphStyle() -> NSParagraphStyle { NSParagraphStyle() }
    @ObjCClassMethod("defaultWritingDirectionForLanguage:") static func defaultWritingDirection(forLanguage language: String?) -> Int { 0 }

    func copyValues(to copy: NSParagraphStyle) {
        (copy.alignment, copy.lineBreakMode, copy.lineSpacing, copy.paragraphSpacing) = (alignment, lineBreakMode, lineSpacing, paragraphSpacing)
        copy.lineBreakStrategy = lineBreakStrategy
        (copy.paragraphSpacingBefore, copy.firstLineHeadIndent, copy.headIndent, copy.tailIndent) =
            (paragraphSpacingBefore, firstLineHeadIndent, headIndent, tailIndent)
        (copy.minimumLineHeight, copy.maximumLineHeight, copy.lineHeightMultiple) = (minimumLineHeight, maximumLineHeight, lineHeightMultiple)
        copy.tighteningFactorForTruncation = tighteningFactorForTruncation
        (copy.baseWritingDirection, copy.hyphenationFactor, copy.tabStops, copy.defaultTabInterval) =
            (baseWritingDirection, hyphenationFactor, tabStops, defaultTabInterval)
        (copy.textBlocks, copy.textLists) = (textBlocks, textLists)
        (copy.minimumLineSpacing, copy.maximumLineSpacing, copy.lineBounds) = (minimumLineSpacing, maximumLineSpacing, lineBounds)
        copy.allowsDefaultTighteningForTruncation = allowsDefaultTighteningForTruncation
    }

    @ObjCMethod("copyWithZone:")
    func copy(zone: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer {
        let copy = NSParagraphStyle()
        copyValues(to: copy)
        return ObjCRuntime.retain(copy.objcObject)!
    }

    @ObjCMethod("mutableCopyWithZone:")
    func mutableCopy(zone: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer {
        let copy = NSMutableParagraphStyle()
        copyValues(to: copy)
        return ObjCRuntime.retain(copy.objcObject)!
    }

    @ObjCMethod("_cfTypeID") func cfTypeID() -> UInt { CoreTextTypeIDs.paragraphStyle }
    @ObjCMethod("alignment") func styleAlignment() -> Int { Alignment.app(alignment) }
    @ObjCMethod("lineBreakMode") func styleLineBreakMode() -> Int { lineBreakMode }
    @ObjCMethod("lineBreakStrategy") func styleLineBreakStrategy() -> UInt { lineBreakStrategy }
    @ObjCMethod("lineSpacing") func styleLineSpacing() -> CGFloat { lineSpacing }
    @ObjCMethod("paragraphSpacing") func styleParagraphSpacing() -> CGFloat { paragraphSpacing }
    @ObjCMethod("paragraphSpacingBefore") func styleParagraphSpacingBefore() -> CGFloat { paragraphSpacingBefore }
    @ObjCMethod("firstLineHeadIndent") func styleFirstLineHeadIndent() -> CGFloat { firstLineHeadIndent }
    @ObjCMethod("headIndent") func styleHeadIndent() -> CGFloat { headIndent }
    @ObjCMethod("tailIndent") func styleTailIndent() -> CGFloat { tailIndent }
    @ObjCMethod("minimumLineHeight") func styleMinimumLineHeight() -> CGFloat { minimumLineHeight }
    @ObjCMethod("maximumLineHeight") func styleMaximumLineHeight() -> CGFloat { maximumLineHeight }
    @ObjCMethod("lineHeightMultiple") func styleLineHeightMultiple() -> CGFloat { lineHeightMultiple }
    @ObjCMethod("baseWritingDirection") func styleBaseWritingDirection() -> Int { baseWritingDirection }
    @ObjCMethod("hyphenationFactor") func styleHyphenationFactor() -> Float { hyphenationFactor }
    @ObjCMethod("tighteningFactorForTruncation") func styleTighteningFactor() -> Float { tighteningFactorForTruncation }
    @ObjCMethod("allowsDefaultTighteningForTruncation") func styleAllowsTightening() -> Bool { allowsDefaultTighteningForTruncation }
    @ObjCMethod("tabStops") func styleTabStops() -> NSObject { tabStops ?? NSMutableArray.empty() }
    @ObjCMethod("defaultTabInterval") func styleDefaultTabInterval() -> CGFloat { defaultTabInterval }
    @ObjCMethod("textBlocks") func textBlocksValue() -> NSObject { textBlocks ?? NSMutableArray.empty() }
    @ObjCMethod("textLists") func textListsValue() -> NSObject { textLists ?? NSMutableArray.empty() }
    @ObjCMethod("headerLevel") func headerLevel() -> Int { 0 }
}

@ObjCClass("NSMutableParagraphStyle")
open class NSMutableParagraphStyle: NSParagraphStyle {
    @ObjCMethod("setAlignment:") func setAlignment(_ value: Int) { alignment = Alignment.app(value) }
    @ObjCMethod("setLineBreakMode:") func setLineBreakMode(_ value: Int) { lineBreakMode = value }
    @ObjCMethod("setLineBreakStrategy:") func setLineBreakStrategy(_ value: UInt) { lineBreakStrategy = value }
    @ObjCMethod("setLineSpacing:") func setLineSpacing(_ value: CGFloat) { lineSpacing = value }
    @ObjCMethod("setParagraphSpacing:") func setParagraphSpacing(_ value: CGFloat) { paragraphSpacing = value }
    @ObjCMethod("setParagraphSpacingBefore:") func setParagraphSpacingBefore(_ value: CGFloat) { paragraphSpacingBefore = value }
    @ObjCMethod("setFirstLineHeadIndent:") func setFirstLineHeadIndent(_ value: CGFloat) { firstLineHeadIndent = value }
    @ObjCMethod("setHeadIndent:") func setHeadIndent(_ value: CGFloat) { headIndent = value }
    @ObjCMethod("setTailIndent:") func setTailIndent(_ value: CGFloat) { tailIndent = value }
    @ObjCMethod("setMinimumLineHeight:") func setMinimumLineHeight(_ value: CGFloat) { minimumLineHeight = value }
    @ObjCMethod("setMaximumLineHeight:") func setMaximumLineHeight(_ value: CGFloat) { maximumLineHeight = value }
    @ObjCMethod("setLineHeightMultiple:") func setLineHeightMultiple(_ value: CGFloat) { lineHeightMultiple = value }
    @ObjCMethod("setBaseWritingDirection:") func setBaseWritingDirection(_ value: Int) { baseWritingDirection = value }
    @ObjCMethod("setHyphenationFactor:") func setHyphenationFactor(_ value: Float) { hyphenationFactor = value }
    @ObjCMethod("setTighteningFactorForTruncation:") func setTighteningFactor(_ value: Float) { tighteningFactorForTruncation = value }
    @ObjCMethod("setAllowsDefaultTighteningForTruncation:") func setAllowsTightening(_ value: Bool) { allowsDefaultTighteningForTruncation = value }
    @ObjCMethod("addTabStop:") func addTabStop(_ stop: NSTextTab?) {
        guard let stop else { return }
        var stops = tabStops?.as(NSArray.self)?.elements ?? []
        let index = stops.firstIndex { ($0.as(NSTextTab.self)?.location ?? 0) > stop.location } ?? stops.count
        stops.insert(stop, at: index)
        tabStops = NSMutableArray.of(stops)
    }
    @ObjCMethod("removeTabStop:") func removeTabStop(_ stop: NSTextTab?) {
        guard let stop, let stops = tabStops?.as(NSArray.self)?.elements else { return }
        tabStops = NSMutableArray.of(stops.filter { !Send.bool($0.objcObject, "isEqual:", stop.objcObject) })
    }
    @ObjCMethod("setTabStops:") func setTabStops(_ value: NSObject?) { tabStops = value }
    @ObjCMethod("setTextBlocks:") func setTextBlocks(_ value: NSObject?) { textBlocks = value }
    @ObjCMethod("setTextLists:") func setTextLists(_ value: NSObject?) { textLists = value }
    @ObjCMethod("setDefaultTabInterval:") func setDefaultTabInterval(_ value: CGFloat) { defaultTabInterval = value }
    @ObjCMethod("setParagraphStyle:")
    func setParagraphStyle(_ other: NSParagraphStyle?) { other?.copyValues(to: self) }
}

/// Applies the shadow to the current graphics state.
@ObjCClass("NSShadow")
open class NSShadow: NSObject {
    @ObjCClassMethod("shadow")
    static func shadow(_ cls: ObjCClass) -> NSShadow? {
        cls.object.allocated().initialized().as(NSShadow.self)
    }

    var offset = CGSize.zero
    var blurRadius: CGFloat = 0
    var color: NSObject? = NSColor(white: 0, alpha: 1.0 / 3)

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("copyWithZone:")
    func copy(zone: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer {
        let copy = NSShadow()
        copy.offset = offset
        copy.blurRadius = blurRadius
        copy.color = color
        return ObjCRuntime.retain(copy.objcObject)!
    }

    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) {
        super.init()
        guard let coder else { return }
        let decoded = Coder(coder: coder)
        if decoded.isKeyed {
            offset = CGSize(width: decoded.double("NSShadowHoriz"), height: decoded.double("NSShadowVert"))
            blurRadius = decoded.double("NSShadowBlurRadius")
            if decoded.has("NSShadowColor") { color = decoded.object("NSShadowColor") }
        } else {
            let mask = decoded.value("S", UInt16(0))
            if mask & 0x8000 != 0 { _ = decoded.nextObject() }
            if mask & 0x4000 != 0 { color = decoded.nextObject() }
            let fields = decodeTextStyleFloats(decoded, mask: mask & 0x3fff, count: 3)
            offset = CGSize(width: CGFloat(fields[0]), height: CGFloat(fields[1]))
            blurRadius = CGFloat(fields[2])
        }
    }

    @ObjCMethod("encodeWithCoder:")
    func encode(with coder: NSObject?) {
        guard let coder else { return }
        let encoder = Encoder(coder: coder)
        if encoder.isKeyed {
            encoder.double(Double(offset.width), "NSShadowHoriz")
            encoder.double(Double(offset.height), "NSShadowVert")
            encoder.double(Double(blurRadius), "NSShadowBlurRadius")
            Send.void(coder.objcObject, "encodeObject:forKey:", color?.objcObject, "NSShadowColor".objCArgument())
        } else {
            let fields = [Float(offset.width), Float(offset.height), Float(blurRadius)]
            var mask: UInt16 = 0x4000
            var values: [Float] = []
            for (index, value) in fields.enumerated() where value != 0 {
                mask |= 1 << index
                values.append(value)
            }
            encoder.value("S", mask)
            encoder.nextObject(color)
            encodeTextStyleFloats(encoder, values)
        }
    }

    @ObjCMethod("shadowOffset") func shadowOffset() -> CGSize { offset }
    @ObjCMethod("setShadowOffset:") func setShadowOffset(_ value: CGSize) { offset = value }
    @ObjCMethod("shadowBlurRadius") func shadowBlurRadius() -> CGFloat { blurRadius }
    @ObjCMethod("setShadowBlurRadius:") func setShadowBlurRadius(_ value: CGFloat) { blurRadius = value }
    @ObjCMethod("shadowColor") func shadowColor() -> NSObject? { color }
    @ObjCMethod("setShadowColor:") func setShadowColor(_ value: NSObject?) { color = value }
    @ObjCMethod("set") func set() {
        guard let context = NSGraphicsContext.currentCG else { return }
        let shadowColor = color?.as(NSColor.self)
        withExtendedLifetime(shadowColor) {
            CG.setShadowWithColor(context, offset, max(0, blurRadius), shadowColor?.cgColorRef)
        }
    }
}
