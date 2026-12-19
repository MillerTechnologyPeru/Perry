import CPerryGeometry
import PerryCoreTextShared
import PerryObjCInterop

// Strings, cells and text views through Core Text's engine: used in place of
// the layout in Text.swift when PERRY_CORETEXT_ENGINE is 1.

/// The colors attributes have a string drawn in, black for text that names
/// none.
struct AttributesInk: StringInk {
    func set(_ part: StringPart, piece: Int, attributes: NSObject?, in context: UnsafeMutableRawPointer) -> Bool {
        let attributes = attributes.map { $0.unsafeCast(to: NSDictionary.self) }
        func color(_ key: String) -> NSColor? { attributes?.object(forKey: key)?.as(NSColor.self) }
        let text = color("NSColor") ?? (attributes?.object(forKey: "NSLink") != nil ? NSColor.linkColor() : NSColor.blackColor())
        switch part {
        case .background:
            guard let background = color("NSBackgroundColor") else { return false }
            CG.setFill(context, background)
        case .text: CG.setFill(context, text)
        case .outline: CG.setStroke(context, color("NSStrokeColor") ?? text)
        case .underline: CG.setFill(context, color("NSUnderlineColor") ?? text)
        case .strikethrough: CG.setFill(context, color("NSStrikethroughColor") ?? text)
        }
        return true
    }

    func lines(piece: Int, attributes: NSObject?) -> (underline: Int, strikethrough: Int) { Self.lines(attributes) }

    static func lines(_ attributes: NSObject?) -> (underline: Int, strikethrough: Int) {
        guard let attributes = attributes?.unsafeCast(to: NSDictionary.self) else { return (0, 0) }
        func style(_ key: String) -> Int? { attributes.object(forKey: key).map { Send.integer($0.objcObject, "integerValue") } }
        return (style("NSUnderline") ?? (attributes.object(forKey: "NSLink") != nil ? 1 : 0), style("NSStrikethrough") ?? 0)
    }
}

/// The colors of runs a cell or a text view has.
struct RunsInk: StringInk {
    var runs: [TextRun]
    var drawsBackground = true

    func set(_ part: StringPart, piece: Int, attributes: NSObject?, in context: UnsafeMutableRawPointer) -> Bool {
        guard runs.indices.contains(piece) else { return false }
        let run = runs[piece], text = run.color ?? NSColor.textColor()
        let attributes = run.attributes?.as(NSDictionary.self)
        func color(_ key: String) -> NSColor? { attributes?.object(forKey: key)?.as(NSColor.self) }
        switch part {
        case .background:
            guard drawsBackground, let background = run.background else { return false }
            CG.setFill(context, background)
        case .text: CG.setFill(context, text)
        case .outline: CG.setStroke(context, color("NSStrokeColor") ?? text)
        case .underline: CG.setFill(context, color("NSUnderlineColor") ?? text)
        case .strikethrough: CG.setFill(context, color("NSStrikethroughColor") ?? text)
        }
        return true
    }

    func lines(piece: Int, attributes: NSObject?) -> (underline: Int, strikethrough: Int) {
        guard runs.indices.contains(piece) else { return (0, 0) }
        let run = runs[piece], styles = AttributesInk.lines(run.attributes)
        return (run.underline ? max(styles.underline, 1) : 0, run.strikethrough ? max(styles.strikethrough, 1) : 0)
    }
}

/// What measuring a string may do, and, after, what it came to. Strings
/// aren't made smaller to fit.
@ObjCClass("NSStringDrawingContext")
open class NSStringDrawingContext: NSObject {
    var scale: CGFloat = 0
    var total: CGRect = .zero
    var wraps = false
    var wantsBaseline = false, wantsLineHeight = false, wantsScaledBaseline = false
    var wantsLineFragments = false, caches = false
    var maximumLines = 0
    var renderers: UInt = 0
    var storedLayout: NSObject?
    var linkProvider: ObjCBlock?
    var baseline: CGFloat = 0, firstBaseline: CGFloat = 0, lineHeight: CGFloat = 0, scaledBaseline: CGFloat = 0

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("minimumScaleFactor") func minimumScaleFactor() -> CGFloat { scale }
    @ObjCMethod("setMinimumScaleFactor:") func setMinimumScaleFactor(_ factor: CGFloat) { scale = factor }
    @ObjCMethod("totalBounds") func totalBounds() -> CGRect { total }
    @ObjCMethod("actualScaleFactor") func actualScaleFactor() -> CGFloat { 1 }

    // Private to AppKit, which SwiftUI uses.
    @ObjCMethod("wrapsForTruncationMode") func wrapsForTruncationMode() -> Bool { wraps }
    @ObjCMethod("setWrapsForTruncationMode:") func setWrapsForTruncationMode(_ value: Bool) { wraps = value }
    @ObjCMethod("wantsBaselineOffset") func wantsBaselineOffset() -> Bool { wantsBaseline }
    @ObjCMethod("setWantsBaselineOffset:") func setWantsBaselineOffset(_ value: Bool) { wantsBaseline = value }
    @ObjCMethod("wantsScaledLineHeight") func wantsScaledLineHeight() -> Bool { wantsLineHeight }
    @ObjCMethod("setWantsScaledLineHeight:") func setWantsScaledLineHeight(_ value: Bool) { wantsLineHeight = value }
    @ObjCMethod("wantsScaledBaselineOffset") func wantsScaledBaselineOffset() -> Bool { wantsScaledBaseline }
    @ObjCMethod("setWantsScaledBaselineOffset:") func setWantsScaledBaselineOffset(_ value: Bool) { wantsScaledBaseline = value }
    @ObjCMethod("wantsNumberOfLineFragments") func wantsNumberOfLineFragments() -> Bool { wantsLineFragments }
    @ObjCMethod("setWantsNumberOfLineFragments:") func setWantsNumberOfLineFragments(_ value: Bool) { wantsLineFragments = value }
    @ObjCMethod("cachesLayout") func cachesLayout() -> Bool { caches }
    @ObjCMethod("setCachesLayout:") func setCachesLayout(_ value: Bool) { caches = value }
    @ObjCMethod("maximumNumberOfLines") func maximumNumberOfLines() -> Int { maximumLines }
    @ObjCMethod("setMaximumNumberOfLines:") func setMaximumNumberOfLines(_ value: Int) { maximumLines = value }
    @ObjCMethod("activeRenderers") func activeRenderers() -> UInt { renderers }
    @ObjCMethod("setActiveRenderers:") func setActiveRenderers(_ value: UInt) { renderers = value }
    @ObjCMethod("baselineOffset") func baselineOffset() -> CGFloat { baseline }
    @ObjCMethod("setBaselineOffset:") func setBaselineOffset(_ value: CGFloat) { baseline = value }
    @ObjCMethod("firstBaselineOffset") func firstBaselineOffset() -> CGFloat { firstBaseline }
    @ObjCMethod("setFirstBaselineOffset:") func setFirstBaselineOffset(_ value: CGFloat) { firstBaseline = value }
    @ObjCMethod("scaledLineHeight") func scaledLineHeight() -> CGFloat { lineHeight }
    @ObjCMethod("setScaledLineHeight:") func setScaledLineHeight(_ value: CGFloat) { lineHeight = value }
    @ObjCMethod("scaledBaselineOffset") func scaledBaselineOffset() -> CGFloat { scaledBaseline }
    @ObjCMethod("setScaledBaselineOffset:") func setScaledBaselineOffset(_ value: CGFloat) { scaledBaseline = value }
    @ObjCMethod("layout") func layout() -> NSObject? { storedLayout }
    @ObjCMethod("setLayout:") func setLayout(_ layout: NSObject?) { storedLayout = layout }
    @ObjCMethod("numberOfLineFragments") func numberOfLineFragments() -> Int { 0 }
    @ObjCMethod("hasTruncatedRanges") func hasTruncatedRanges() -> Bool { false }
    @ObjCMethod("linkTextAttributesProvider") func linkTextAttributesProvider() -> ObjCBlock? { linkProvider }
    @ObjCMethod("setLinkTextAttributesProvider:")
    func setLinkTextAttributesProvider(_ provider: ObjCBlock?) { linkProvider = provider }
}

enum EngineStrings {
    static var isOn: Bool { CoreTextEngine.isOn }

    // MARK: NSStringDrawing

    /// A string in one style.
    static func text(_ string: String, attributes: NSObject?) -> EngineText? {
        let font = attributes?.as(NSDictionary.self)?.object(forKey: "NSFont")
        return EngineText([EngineText.Piece(text: string, font: font, attributes: attributes)])
    }

    static func text(_ string: NSObject) -> EngineText? { EngineText(string.objcObject) }

    static func bounds(_ text: EngineText?, _ size: CGSize, options: UInt, context: NSObject? = nil) -> CGRect {
        guard let text else { return .zero }
        let drawing = context?.as(NSStringDrawingContext.self)
        var setting = StringSetting(size: size, options: Int(bitPattern: options))
        setting.wrapsBeforeCutting = drawing?.wraps ?? false
        let bounds = StringLayout(text, setting).bounds(setting)
        drawing?.total = bounds
        return bounds
    }

    static func size(_ text: EngineText?) -> CGSize { bounds(text, .zero, options: 1).size }

    static func draw(_ text: EngineText?, in rect: CGRect, options: UInt, backgroundLeading: Bool = false) {
        guard CG.ready, let text, let context = NSGraphicsContext.currentCG else { return }
        let setting = StringSetting(size: rect.size, options: Int(bitPattern: options))
        StringLayout(text, setting).draw(in: context, rect: rect, setting, flipped: NSGraphicsContext.current?.flipped ?? false,
                                         backgroundLeading: backgroundLeading, ink: AttributesInk())
    }

    /// The point is the text's top left in a flipped view, its bottom left
    /// otherwise.
    static func draw(_ text: EngineText?, at point: CGPoint) {
        guard CG.ready, let text, let context = NSGraphicsContext.currentCG else { return }
        let layout = StringLayout(text), flipped = NSGraphicsContext.current?.flipped ?? false
        layout.draw(in: context, at: CGPoint(x: point.x, y: flipped ? point.y : point.y + CGFloat(layout.height)), flipped: flipped,
                    backgroundLeading: true, ink: AttributesInk())
    }

    /// `drawInRect:`: nothing in a rectangle without room.
    static func draw(_ text: EngineText?, in rect: CGRect) {
        guard rect.width > 0, rect.height > 0 else { return }
        draw(text, in: rect, options: 1, backgroundLeading: true)
    }

    // MARK: Text

    static func height(_ font: NSFont) -> CGFloat {
        let metrics = StringLayout.metrics(of: font)
        return CGFloat(metrics.ascent + metrics.descent)
    }

    static func ascent(_ font: NSFont) -> CGFloat { CGFloat(StringLayout.metrics(of: font).ascent) }

    static func width(_ text: String, font: NSFont) -> CGFloat {
        guard let text = EngineText([EngineText.Piece(text: text, font: font)]) else { return 0 }
        return CGFloat(text.line().width)
    }

    /// Text.layout's lines. Paragraph styles are the runs' own if `style` is
    /// nil, but for what it has in common for all lines.
    static func layout(_ runs: [TextRun], width: CGFloat, style: TextStyle, usesLeading: Bool = false, ownStyles: Bool = false) -> [Text.Line]? {
        guard let text = EngineText(runs.map { EngineText.Piece(text: $0.text, font: $0.font, attributes: $0.attributes) }) else { return nil }
        var setting = StringSetting(width: width.isFinite ? Double(max(width, 1)) : 0)
        (setting.maximumLines, setting.cutsLastLine, setting.usesLeading) = (style.maximumLines, style.maximumLines > 0, usesLeading)
        if !ownStyles {
            (setting.alignment, setting.lineBreakMode, setting.lineSpacing) = (style.alignment, style.lineBreakMode, Double(style.lineSpacing))
        }
        let ink = RunsInk(runs: runs)
        var starts: [Int] = [], count = 0
        for run in runs {
            starts.append(count)
            count += run.text.utf16.count
        }
        let units = runs.flatMap { Array($0.text.utf16) }
        return StringLayout(text, setting).lines.map { line in
            var made = Text.Line()
            (made.set, made.ink) = (line, ink)
            (made.width, made.ascent) = (CGFloat(line.width), CGFloat(line.ascent))
            made.height = CGFloat(line.height + (usesLeading ? line.leading : 0))
            var end = line.range.upperBound
            while end > line.range.lowerBound, [0x0A, 0x0D, 0x2028, 0x2029].contains(units[end - 1]) { end -= 1 }
            for (index, run) in runs.enumerated() {
                let part = max(starts[index], line.range.lowerBound) ..< min(starts[index] + run.text.utf16.count, end).clamped(from: max(starts[index], line.range.lowerBound))
                guard !part.isEmpty else { continue }
                var piece = run
                piece.text = String(decoding: units[part], as: UTF16.self)
                made.pieces.append((piece, CGFloat(abs(line.caret(at: part.upperBound) - line.caret(at: part.lowerBound)))))
            }
            return made
        }
    }

    /// Text.draw's lines, aligned in a rectangle.
    static func draw(_ lines: [Text.Line], in rect: CGRect, style: TextStyle, context: CGRef) {
        let flipped = NSGraphicsContext.current?.flipped ?? false
        guard CG.ready, let first = lines.first?.set?.top else { return }
        CG.saveGState(context)
        defer { CG.restoreGState(context) }
        if style.lineBreakMode == 2, lines.contains(where: { $0.width > rect.width + 0.01 }) { CG.clipToRect(context, rect) }
        for line in lines {
            guard let set = line.set, var ink = line.ink else { continue }
            ink.drawsBackground = line.pieces.contains { $0.run.background != nil }
            let x: CGFloat = switch style.alignment {
            case 1: rect.minX + (rect.width - line.width) / 2
            case 2: rect.maxX - line.width
            default: rect.minX
            }
            let baseline = CGFloat(set.baseline - first)
            set.draw(in: context, at: CGPoint(x: x, y: flipped ? rect.minY + baseline : rect.maxY - baseline), flipped: flipped, ink: ink)
        }
    }
}

private extension Int {
    func clamped(from low: Int) -> Int { Swift.max(self, low) }
}
