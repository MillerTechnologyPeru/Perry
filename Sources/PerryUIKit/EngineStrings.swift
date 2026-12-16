import CPerryGeometry
import PerryCoreTextShared
import PerryObjCInterop

// Strings, labels and text views through Core Text's engine: used in place
// of the layout in StringDrawing.swift, StyledText.swift and UILabel.swift
// when PERRY_CORETEXT_ENGINE is 1.

/// The colors attributes have a string drawn in.
struct AttributesInk: StringInk {
    /// For text that names none; nil for the context's own.
    var color: UIColor? = UIColor.black()
    /// Takes the place of every color, as a highlighted label's does.
    var only: UIColor?

    func set(_ part: StringPart, piece: Int, attributes: NSObject?, in context: UnsafeMutableRawPointer) -> Bool {
        let attributes = attributes.map { $0.unsafeCast(to: NSDictionary.self) }
        func color(_ key: String) -> UIColor? { attributes?.object(forKey: key)?.as(UIColor.self) }
        let text = only ?? color("NSColor") ?? self.color
        let wanted: UIColor?
        switch part {
        case .background:
            guard let background = color("NSBackgroundColor") else { return false }
            wanted = background
        case .text: wanted = text
        case .outline:
            if let outline = only ?? color("NSStrokeColor") ?? text { CG.setStrokeColorWithColor(context, outline.state.makeCGColor()) }
            return true
        case .underline: wanted = only ?? color("NSUnderlineColor") ?? text
        case .strikethrough: wanted = only ?? color("NSStrikethroughColor") ?? text
        }
        if let wanted { CG.setFillColorWithColor(context, wanted.state.makeCGColor()) }
        return true
    }

    func lines(piece: Int, attributes: NSObject?) -> (underline: Int, strikethrough: Int) {
        guard let attributes = attributes?.unsafeCast(to: NSDictionary.self) else { return (0, 0) }
        func style(_ key: String) -> Int { attributes.object(forKey: key)?.as(NSNumber.self).map { Int($0.doubleValue()) } ?? 0 }
        let isStruck = UInt32(truncatingIfNeeded: style("NSInlinePresentationIntent")) & InlineIntent.strikethrough != 0
        return (style("NSUnderline"), isStruck ? 1 : style("NSStrikethrough"))
    }
}

enum EngineStrings {
    static var isOn: Bool { CoreTextEngine.isOn }

    /// A string in one style.
    static func text(_ string: String, attributes: NSDictionary?) -> EngineText? {
        EngineText([EngineText.Piece(text: string, font: attributes?.object(forKey: "NSFont"), attributes: attributes)])
    }

    /// An attributed string: `font` is for text that names none, and fonts
    /// are `scale` times their size.
    static func text(_ string: NSObject, font: UIFont? = nil, scale: CGFloat = 1) -> EngineText? {
        EngineText(string.objcObject) { attributes in
            let attributes = attributes?.unsafeCast(to: NSDictionary.self)
            let intent = attributes?.object(forKey: "NSInlinePresentationIntent")?.as(NSNumber.self).map { UInt32(truncatingIfNeeded: Int($0.doubleValue())) } ?? 0
            let changes = intent & (InlineIntent.emphasized | InlineIntent.stronglyEmphasized | InlineIntent.code) != 0
            let own = changes ? StyledRun("", attributes: attributes).font : attributes?.object(forKey: "NSFont")?.as(UIFont.self) ?? font
            return scale == 1 ? own : own.map { $0.withSize(max(1, $0.state.pointSize * scale)) }
        }
    }

    // MARK: Options

    /// What measuring and drawing with options set a string in.
    static func setting(_ size: CGSize, options: Int, context: NSStringDrawingContext?) -> StringSetting {
        var setting = StringSetting(size: size, options: options)
        if let state = context?.state {
            setting.maximumLines = state.maximumNumberOfLines
            if state.maximumNumberOfLines > 0 { setting.cutsLastLine = true }
            setting.wrapsBeforeCutting = state.wrapsForTruncationMode
        }
        return setting
    }

    static func bounds(_ text: EngineText?, _ size: CGSize, options: Int, context: NSStringDrawingContext? = nil) -> CGRect {
        guard let text else { return .zero }
        let setting = setting(size, options: options, context: context)
        let layout = StringLayout(text, setting), bounds = layout.bounds(setting)
        report(layout, bounds, to: context)
        return bounds
    }

    static func size(_ text: EngineText?) -> CGSize { bounds(text, .zero, options: 1).size }

    static func draw(_ text: EngineText?, in rect: CGRect, options: Int, context: NSStringDrawingContext? = nil, backgroundLeading: Bool = false,
                     ink: AttributesInk = AttributesInk()) {
        guard let text, let current = Graphics.current else { return }
        let setting = setting(rect.size, options: options, context: context), layout = StringLayout(text, setting)
        report(layout, layout.bounds(setting), to: context)
        layout.draw(in: current, rect: rect, setting, flipped: true, backgroundLeading: backgroundLeading, ink: ink)
    }

    static func draw(_ text: EngineText?, at point: CGPoint, ink: AttributesInk = AttributesInk()) {
        draw(text, in: CGRect(origin: point, size: .zero), options: 1, backgroundLeading: true, ink: ink)
    }

    /// `drawInRect:`: nothing in a rectangle without room.
    static func draw(_ text: EngineText?, in rect: CGRect) {
        guard rect.width > 0, rect.height > 0 else { return }
        draw(text, in: rect, options: 1, backgroundLeading: true)
    }

    private static func report(_ layout: StringLayout, _ bounds: CGRect, to context: NSStringDrawingContext?) {
        guard let state = context?.state else { return }
        (state.numberOfLineFragments, state.hasTruncatedRanges) = (layout.lines.count, layout.isCut || layout.lines.contains(where: \.isCut))
        (state.actualScaleFactor, state.totalBounds) = (1, bounds)
        state.firstBaselineOffset = CGFloat(layout.lines.first?.baseline ?? 0)
        state.baselineOffset = CGFloat(layout.lines.last?.baseline ?? 0)
    }

    // MARK: One line

    private static func line(_ text: String, font: UIFont) -> StringLayout? {
        var setting = StringSetting()
        setting.isOneLine = true
        return StringLayout.cached(text, font: font, setting)
    }

    static func width(_ text: String, font: UIFont) -> CGFloat { text.isEmpty ? 0 : CGFloat(line(text, font: font)?.width ?? 0) }

    static func height(_ font: UIFont) -> CGFloat {
        let metrics = StringLayout.metrics(of: font)
        return CGFloat(metrics.ascent + metrics.descent)
    }

    static func ascent(_ font: UIFont) -> CGFloat { CGFloat(StringLayout.metrics(of: font).ascent) }

    /// Draws a line with its top left at a point.
    static func draw(_ text: String, at point: CGPoint, font: UIFont, color: UIColor?, in context: CGRef) {
        line(text, font: font)?.draw(in: context, at: point, flipped: true, ink: AttributesInk(color: color))
    }

    /// The lines text takes in a width, without what ends them.
    static func lines(_ text: String, font: UIFont, width: CGFloat) -> [String] {
        guard let layout = StringLayout.cached(text, font: font, StringSetting(width: Double(width))) else { return [text] }
        let units = Array(text.utf16)
        return layout.lines.map { line in
            var end = line.range.upperBound
            while end > line.range.lowerBound, [0x20, 0x0A, 0x0D, 0x2028, 0x2029].contains(units[end - 1]) { end -= 1 }
            return String(decoding: units[line.range.lowerBound ..< end], as: UTF16.self)
        }
    }
}

// MARK: - UILabel

extension UILabel {
    /// The label's text set in a width, and a height for one of several
    /// lines: 0 for any. Nil for a label without text.
    func layout(width: CGFloat, height: CGFloat = 0, scale: CGFloat = 1) -> StringLayout? {
        guard let string = label.text, !string.isEmpty else { return nil }
        var text: EngineText?
        var setting = StringSetting(width: Double(width), height: Double(height))
        if let attributed = label.attributedText, attributed.responds(to: "attributesAtIndex:effectiveRange:") {
            text = EngineStrings.text(attributed, font: label.font ?? UIFont.systemFont(size: 17), scale: scale)
            if !hasParagraphStyle { setting.alignment = label.textAlignment }
        } else {
            setting.alignment = label.textAlignment
        }
        setting.lineBreakMode = label.lineBreakMode
        setting.wrapsBeforeCutting = true
        if label.numberOfLines == 1 {
            (setting.isOneLine, setting.height) = (true, 0)
        } else {
            setting.maximumLines = label.numberOfLines
            setting.cutsLastLine = label.lineBreakMode >= 2
        }
        if let text { return StringLayout(text, setting) }
        return StringLayout.cached(string, font: scale == 1 ? font : font.withSize(max(1, font.state.pointSize * scale)), setting)
    }

    func engineSize(thatFits size: CGSize) -> CGSize {
        let isOneLine = label.numberOfLines == 1
        return engineSize(layout(width: isOneLine ? 0 : size.width > 0 ? size.width : label.preferredMaxLayoutWidth))
    }

    func engineSize(_ layout: StringLayout?) -> CGSize {
        guard let layout else { return .zero }
        // Whole pixels, so that a frame on them has room for the text.
        func wholePixels(_ length: Double) -> CGFloat { (CGFloat(length) / Screen.pixel - 0.001).rounded(.up) * Screen.pixel }
        return CGSize(width: wholePixels(layout.width), height: wholePixels(layout.height))
    }

    /// Draws the lines centered vertically as a block.
    func engineDraw(in rect: CGRect) {
        guard let context = Graphics.current, rect.width > 0, var layout = layout(width: rect.width, height: rect.height) else { return }
        if label.numberOfLines == 1, label.adjustsFontSizeToFitWidth, let natural = self.layout(width: 0)?.width, natural > Double(rect.width) {
            let scale = max(min(1, label.minimumScaleFactor), (rect.width - 1) / CGFloat(natural))
            layout = self.layout(width: rect.width, scale: scale) ?? layout
        }
        var ink = AttributesInk(color: label.textColor ?? UIColor.label())
        if label.highlighted { ink.only = label.highlightedTextColor }
        layout.draw(in: context, at: CGPoint(x: rect.minX, y: rect.midY - CGFloat(layout.height) / 2), flipped: true, ink: ink)
    }

    /// Where the first and last lines' baselines are from the middle of a
    /// label of some width.
    func engineBaselines(width: CGFloat) -> (first: CGFloat, last: CGFloat) {
        guard let layout = layout(width: max(width, 1)), let first = layout.lines.first, let last = layout.lines.last else {
            let ascent = Text.ascent(font) - Text.lineHeight(font) / 2
            return (ascent, ascent)
        }
        return (CGFloat(first.baseline - layout.height / 2), CGFloat(last.baseline - layout.height / 2))
    }
}

// MARK: - UITextView

extension UITextView {
    /// The view's text set between its insets.
    func layout(width: CGFloat) -> StringLayout? {
        let inset = textState.textContainerInset, padding = textState.lineFragmentPadding
        var setting = StringSetting(width: Double(max(1, width - inset.left - inset.right - 2 * padding)))
        (setting.usesLeading, setting.alignment) = (true, textState.textAlignment)
        return StringLayout.cached(textState.text, font: font, setting)
    }

    func engineDraw(in bounds: CGRect) {
        guard let context = Graphics.current, let layout = layout(width: bounds.width) else { return }
        layout.draw(in: context, at: CGPoint(x: textState.textContainerInset.left + textState.lineFragmentPadding, y: textState.textContainerInset.top),
                    flipped: true, ink: AttributesInk(color: textState.textColor ?? UIColor.label()))
    }
}
