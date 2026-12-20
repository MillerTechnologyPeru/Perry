import CPerryGeometry
import Glibc
import PerryCoreTextShared
import PerryObjCInterop
import Synchronization

// Text and images in views: UIFont, which names a font and its size;
// UILabel, which draws its text through CoreGraphics; and UIImageView,
// whose layer shows its image.

final class FontState: ObjectState {
    /// What CoreText's functions know of it.
    let about = FontDescriptionCache()
    var name = "Helvetica" { didSet { drawingName = nil } }
    var pointSize: CGFloat = 17
    var weight: CGFloat = 0 { didSet { drawingName = nil } }
    /// CTFontSymbolicTraits: italic, bold, monospace…
    var traits: UInt32 = 0 { didSet { drawingName = nil } }
    /// A system font's design: "NSCTFontUIFontDesignMonospaced" and the like.
    var design: String? { didSet { drawingName = nil } }
    /// What CoreText's functions give a font besides: its matrix, features
    /// and cascade list.
    var settings = FontSettings()
    /// The font CoreGraphics draws with, once worked out.
    var drawingName: String?
    var textStyle: String?
}

@ObjCClass("UIFont")
open class UIFont: NSObject {
    @ObjCClassMethod("mtui_lightTimeFont") static func lightTimeFont() -> UIFont { systemFont(size: 42, weight: -0.4) }
    @ObjCClassMethod("mtui_thinTimeFont") static func thinTimeFont() -> UIFont { systemFont(size: 42, weight: -0.6) }
    @ObjCClassMethod("mtui_defaultTimeDesignatorFont") static func timeDesignatorFont() -> UIFont { systemFont(size: 17) }
    @ObjCMethod("mtui_fontByAddingTimeFontAttributes")
    final func timerFont() -> UIFont { self }
    @ObjCMethod("_scaledValueForValue:")
    final func scaledValue(_ value: CGFloat) -> CGFloat { value }

    static let states = StateTable<FontState>()
    var state: FontState { UIFont.states[objcObject] }

    /// What tells one font from another.
    struct Key: Hashable {
        var name: String
        var size: CGFloat
        var weight: CGFloat
        var traits: UInt32
        var design: String?
        var textStyle: String? = nil
    }

    /// Every font made, kept for good as UIKit keeps them: asking for the
    /// same font again gives the same object, and apps hold fonts they
    /// never retained.
    nonisolated(unsafe) private static var made: [Key: UIFont] = [:]
    nonisolated(unsafe) private static let madeLock: UnsafeMutablePointer<pthread_mutex_t> = {
        let lock = UnsafeMutablePointer<pthread_mutex_t>.allocate(capacity: 1)
        pthread_mutex_init(lock, nil)
        return lock
    }()

    static func make(name: String, size: CGFloat, weight: CGFloat = 0, traits: UInt32 = 0, design: String? = nil,
                     settings: FontSettings = FontSettings()) -> UIFont {
        // Fonts with settings of their own are the app's to keep.
        guard settings.isEmpty else {
            let font = new(Key(name: name, size: size, weight: weight, traits: traits, design: design))
            font.state.settings = settings
            return font
        }
        return cached(Key(name: name, size: size, weight: weight, traits: traits, design: design))
    }

    private static func cached(_ key: Key) -> UIFont {
        pthread_mutex_lock(madeLock)
        defer { pthread_mutex_unlock(madeLock) }
        if let font = made[key] { return font }
        let font = new(key)
        made[key] = font
        return font
    }

    private static func new(_ key: Key) -> UIFont {
        let font = objCClass.object.allocated().unsafeCast(to: UIFont.self)
        (font.state.name, font.state.pointSize, font.state.weight) = (key.name, key.size, key.weight)
        (font.state.traits, font.state.design) = (key.traits, key.design)
        font.state.textStyle = key.textStyle
        return font
    }

    @ObjCMethod("dealloc")
    func dealloc() {
        UIFont.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: UIFont.objCClass.pointer)
    }

    /// From a nib: the font's name and size, or the system font. A text
    /// style's font, archived with no size, takes the style's, else the size
    /// it was designed at.
    @ObjCMethod("initWithCoder:")
    func initialize(coder: NSObject) -> Self {
        let decoded = Coder(coder: coder)
        let traits = decoded.integer("UIFontTraits")
        let size: CGFloat = decoded.double("UIFontPointSize")
        state.pointSize = size > 0 ? size
            : decoded.string("UIIBTextStyle").flatMap { UIFont.textStyleSizes[$0] }
            ?? (decoded.double("NSSize") > 0 ? decoded.double("NSSize") : 17)
        if decoded.bool("UISystemFont") || decoded.string("UIFontName")?.hasPrefix(".") == true {
            state.name = ".SFUI-Regular"
            state.weight = traits & 2 != 0 || decoded.string("UIFontName")?.contains("Bold") == true
                || decoded.string("UIFontName")?.contains("Semibold") == true ? 0.4 : 0
        } else {
            state.name = decoded.string("UIFontName") ?? "Helvetica"
        }
        return self
    }

    @ObjCClassMethod("systemFontOfSize:") static func systemFont(size: CGFloat) -> UIFont { make(name: ".SFUI-Regular", size: size) }
    @ObjCClassMethod("boldSystemFontOfSize:") static func boldSystemFont(size: CGFloat) -> UIFont { make(name: ".SFUI-Semibold", size: size, weight: 0.4) }
    @ObjCClassMethod("italicSystemFontOfSize:") static func italicSystemFont(size: CGFloat) -> UIFont {
        make(name: ".SFUI-RegularItalic", size: size, traits: italicTrait)
    }

    @ObjCClassMethod("systemFontOfSize:weight:")
    static func systemFont(size: CGFloat, weight: CGFloat) -> UIFont { make(name: ".SFUI-Regular", size: size, weight: weight) }

    @ObjCClassMethod("monospacedSystemFontOfSize:weight:")
    static func monospacedSystemFont(size: CGFloat, weight: CGFloat) -> UIFont {
        make(name: "Courier", size: size, weight: weight, traits: monoSpaceTrait)
    }

    @ObjCClassMethod("monospacedDigitSystemFontOfSize:weight:")
    static func monospacedDigitSystemFont(size: CGFloat, weight: CGFloat) -> UIFont { make(name: ".SFUI-Regular", size: size, weight: weight) }

    @ObjCClassMethod("fontWithName:size:")
    static func font(name: String, size: CGFloat) -> UIFont? {
        CTFontCreateWithName(name.objCArgument(), size, nil).flatMap { NSObject(objcObject: $0, ownership: .adopt).as(UIFont.self) }
    }

    /// The families an app can name: those there are, the app's among them,
    /// and the system's most used, which others are drawn for.
    static let families = ["Helvetica", "Helvetica Neue", "Arial", "Times New Roman", "Courier", "Courier New"]

    @ObjCClassMethod("familyNames")
    static func familyNames() -> NSArray {
        let installed = installedFamilies()
        return NSMutableArray.of((families.filter { !installed.contains($0) } + installed).map { NSObject.nibString($0, mutable: false) })
    }

    @ObjCClassMethod("fontNamesForFamilyName:")
    static func fontNames(forFamilyName family: String) -> NSArray {
        let installed = installedFonts(ofFamily: family)
        let names = installed.isEmpty && families.contains(family) ? [family.filter { $0 != " " }] : installed
        return NSMutableArray.of(names.map { NSObject.nibString($0, mutable: false) })
    }

    /// Text styles' sizes at the default content size.
    static let textStyleSizes: [String: CGFloat] = [
        "UICTFontTextStyleTitle0": 34, "UICTFontTextStyleTitle1": 28, "UICTFontTextStyleTitle2": 22,
        "UICTFontTextStyleTitle3": 20, "UICTFontTextStyleHeadline": 17, "UICTFontTextStyleSubhead": 15,
        "UICTFontTextStyleBody": 17, "UICTFontTextStyleCallout": 16, "UICTFontTextStyleFootnote": 13,
        "UICTFontTextStyleCaption1": 12, "UICTFontTextStyleCaption2": 11,
    ]

    private static func desktopPointSize(_ size: CGFloat) -> CGFloat {
        MainProgram.isMac ? (size * 0.77).rounded() : size
    }

    /// Text styles at their default sizes.
    @ObjCClassMethod("preferredFontForTextStyle:")
    static func preferredFont(textStyle: String) -> UIFont {
        preferredFont(textStyle: textStyle, compatibleWith: nil)
    }

    /// Text styles at the sizes of the traits' content size category.
    @ObjCClassMethod("preferredFontForTextStyle:compatibleWithTraitCollection:")
    static func preferredFont(textStyle: String, compatibleWith traits: UITraitCollection?) -> UIFont {
        let size = desktopPointSize(textStyleSize(textStyle, category: traits?.preferredContentSizeCategory()))
        let weight: CGFloat = textStyle == "UICTFontTextStyleHeadline" ? 0.3 : 0
        return cached(Key(name: ".SFUI-Regular", size: size, weight: weight, traits: 0,
                          design: nil, textStyle: textStyle))
    }

    /// The standard sizes can be configured for the active interface idiom.
    private static let standardSizes = Mutex((system: CGFloat(14), label: CGFloat(17),
                                              button: CGFloat(18), smallSystem: CGFloat(12)))

    @ObjCClassMethod("systemFontSize") static func systemFontSize() -> CGFloat { standardSizes.withLock { $0.system } }
    @ObjCClassMethod("labelFontSize") static func labelFontSize() -> CGFloat { standardSizes.withLock { $0.label } }
    @ObjCClassMethod("buttonFontSize") static func buttonFontSize() -> CGFloat { standardSizes.withLock { $0.button } }
    @ObjCClassMethod("smallSystemFontSize") static func smallSystemFontSize() -> CGFloat { standardSizes.withLock { $0.smallSystem } }

    @ObjCClassMethod("_setSystemFontSize:") static func setSystemFontSize(_ size: CGFloat) { standardSizes.withLock { $0.system = size } }
    @ObjCClassMethod("_setLabelFontSize:") static func setLabelFontSize(_ size: CGFloat) { standardSizes.withLock { $0.label = size } }
    @ObjCClassMethod("_setButtonFontSize:") static func setButtonFontSize(_ size: CGFloat) { standardSizes.withLock { $0.button = size } }
    @ObjCClassMethod("_setSmallSystemFontSize:") static func setSmallSystemFontSize(_ size: CGFloat) { standardSizes.withLock { $0.smallSystem = size } }

    @ObjCMethod("fontName") func fontName() -> String { state.name }
    @ObjCMethod("familyName") func familyName() -> String { fontFamily(objcObject) ?? state.name }
    @ObjCMethod("pointSize") func pointSize() -> CGFloat { state.pointSize }
    // The face's, but for the system font, whose own face isn't here: these
    // are San Francisco's, for the one it is drawn in.
    @ObjCMethod("ascender") func ascender() -> CGFloat { CTFontGetAscent(objcObject) }
    @ObjCMethod("descender") func descender() -> CGFloat { -CTFontGetDescent(objcObject) }
    @ObjCMethod("lineHeight") func lineHeight() -> CGFloat { isSystem ? state.pointSize * 1.19 : ascender() - descender() + leading() }
    @ObjCMethod("capHeight") func capHeight() -> CGFloat { CTFontGetCapHeight(objcObject) }
    @ObjCMethod("xHeight") func xHeight() -> CGFloat { CTFontGetXHeight(objcObject) }
    @ObjCMethod("leading") func leading() -> CGFloat { CTFontGetLeading(objcObject) }

    @ObjCMethod("fontWithSize:")
    func withSize(_ size: CGFloat) -> UIFont {
        UIFont.make(name: state.name, size: size, weight: state.weight, traits: state.traits, design: state.design, settings: state.settings)
    }

    /// Rebuilds preferred fonts at the requested Dynamic Type category.
    /// Fonts created at a fixed size retain that size.
    @ObjCMethod("_fontAdjustedForContentSizeCategoryCompatibleWithTraitCollection:")
    final func adjustedForContentSizeCategory(compatibleWith traits: UITraitCollection?) -> UIFont {
        guard let style = state.textStyle else { return self }
        return UIFont.preferredFont(textStyle: style, compatibleWith: traits)
    }

    @ObjCMethod("_bodyLeading")
    final func bodyLeading() -> CGFloat { lineHeight() + leading() }

    /// The font's descriptor: its name, size, weight, traits and design.
    @ObjCMethod("fontDescriptor")
    func fontDescriptor() -> UnsafeMutableRawPointer? { ObjCRuntime.autorelease(CTFontCopyFontDescriptor(objcObject)) }

    /// The font a descriptor names, at `size`, or the descriptor's size when 0.
    @ObjCClassMethod("fontWithDescriptor:size:")
    static func font(descriptor: UnsafeMutableRawPointer?, size: CGFloat) -> UnsafeMutableRawPointer? {
        ObjCRuntime.autorelease(CTFontCreateWithFontDescriptor(descriptor, size, nil))
    }

    /// Equal fonts draw the same: the same name, size, weight, traits and
    /// design. (Attributed strings merge runs whose fonts are equal.)
    @ObjCMethod("isEqual:")
    func isEqual(_ other: NSObject?) -> Bool {
        guard let other = other?.as(UIFont.self) else { return false }
        return other.state.name == state.name && other.state.pointSize == state.pointSize
            && other.state.weight == state.weight && other.state.traits == state.traits && other.state.design == state.design
            && other.state.settings.isSame(as: state.settings)
    }

    @ObjCMethod("hash") func hash() -> UInt { UInt(bitPattern: state.name.hashValue) ^ UInt(state.pointSize) }

    /// A UIFont is a CTFont, as on Darwin.
    @ObjCMethod("_cfTypeID") func cfTypeID() -> UInt { CoreTextTypeIDs.font }
    @ObjCMethod("copyWithZone:") func copy(zone: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer { ObjCRuntime.retain(objcObject)! }

    var nameIsBold: Bool { state.name.contains("Bold") || state.name.contains("Semibold") }
    var nameIsItalic: Bool { state.name.contains("Italic") || state.name.contains("Oblique") }
    var isBold: Bool { state.weight >= 0.3 || state.traits & boldTrait != 0 || nameIsBold }
    var isItalic: Bool { state.traits & italicTrait != 0 || nameIsItalic }

    var isMonospaced: Bool {
        state.design == "NSCTFontUIFontDesignMonospaced" || state.traits & monoSpaceTrait != 0
            || ["Courier", "Menlo", "SFMono", "Monaco"].contains { state.name.contains($0) }
    }

    /// Whether it is the system's font.
    var isSystem: Bool { state.name.hasPrefix(".") }

    /// Whether there is a font of its name, the app's or FontConfig's.
    private var isInstalled: Bool { state.settings.drawingName != nil || hasFont(state.name) }

    /// Whether it is one of iOS's own, which another's face is drawn for.
    var isStandIn: Bool { !isSystem && !isInstalled && StandInFonts.family(state.name) != nil }

    /// The font CoreGraphics draws with, as FontConfig names it
    /// ("Family-Style"): for the system font, the system family (Inter or
    /// DejaVu Sans), and for monospaced fonts DejaVu Sans Mono, bold and
    /// italic as the font is; other fonts by their names.
    var drawingName: String {
        let state = state
        if let name = state.settings.drawingName ?? state.drawingName { return name }
        let name: String
        if isSystem || isMonospaced && !isInstalled {
            let family = isMonospaced ? "DejaVu Sans Mono" : DrawnFonts.systemFamily
            let style = (isBold ? "Bold" : "") + (isItalic ? (family == "Inter" ? "Italic" : "Oblique") : "")
            name = style.isEmpty ? family : family + "-" + style
        } else if !isInstalled {
            // An app may register it yet.
            guard isBold && !nameIsBold || isItalic && !nameIsItalic else { return state.name }
            return state.name.prefix { $0 != "-" } + "-" + (isBold ? "Bold" : "") + (isItalic ? "Italic" : "")
        } else {
            name = state.name
        }
        state.drawingName = name
        return name
    }
}

/// iOS's own fonts, which another's face is drawn for here: the families, by
/// the names of their fonts.
enum StandInFonts {
    private static let families = [
        "Academy Engraved LET", "American Typewriter", "Apple Color Emoji", "Apple SD Gothic Neo", "Apple Symbols", "Arial", "Arial Hebrew",
        "Arial Rounded MT Bold", "Avenir", "Avenir Next", "Avenir Next Condensed", "Baskerville", "Bodoni 72", "Bradley Hand", "Chalkboard SE",
        "Chalkduster", "Charter", "Cochin", "Copperplate", "Courier", "Courier New", "Damascus", "Devanagari Sangam MN", "Didot", "DIN Alternate",
        "DIN Condensed", "Euphemia UCAS", "Farah", "Futura", "Galvji", "Geeza Pro", "Georgia", "Gill Sans", "Helvetica", "Helvetica Neue",
        "Hiragino Maru Gothic ProN", "Hiragino Mincho ProN", "Hiragino Sans", "Hoefler Text", "Impact", "Iowan Old Style", "Kailasa", "Kefa",
        "Kohinoor Bangla", "Kohinoor Devanagari", "Marker Felt", "Menlo", "Monaco", "New York", "Noteworthy", "Optima", "Palatino", "Papyrus",
        "Party LET", "PingFang HK", "PingFang SC", "PingFang TC", "Rockwell", "Savoye LET", "SF Mono", "SF Pro", "Snell Roundhand", "STIX Two Text",
        "Symbol", "Tamil Sangam MN", "Thonburi", "Times New Roman", "Trebuchet MS", "Verdana", "Zapf Dingbats", "Zapfino",
    ]

    /// Each family by its name without spaces, the longest first.
    private static let byPrefix = families.map { (prefix: $0.filter { $0 != " " }, family: $0) }.sorted { $0.prefix.utf8.count > $1.prefix.utf8.count }

    /// The family of a font or family name.
    static func family(_ name: String) -> String? {
        let name = name.filter { $0 != " " }
        return byPrefix.first { name.hasPrefix($0.prefix) }?.family
    }

    static func style(bold: Bool, italic: Bool) -> String? { bold ? (italic ? "Bold Italic" : "Bold") : italic ? "Italic" : nil }

    static func names(_ name: String, bold: Bool, italic: Bool) -> (family: String, style: String, fullName: String) {
        let family = family(name) ?? name
        guard let style = style(bold: bold, italic: italic) else { return (family, "Regular", family) }
        return (family, style, family + " " + style)
    }
}

// MARK: - Measuring and drawing text

enum Text {
    /// A context to measure text in.
    nonisolated(unsafe) private static var scratch: CGRef?

    private struct WidthKey: Hashable {
        var font: String
        var pointSize: CGFloat
        var text: String
    }

    /// Widths measured, by font and text.
    nonisolated(unsafe) private static var widths: [WidthKey: CGFloat] = [:]

    /// The width of `text` in `font`, on one line.
    static func width(_ text: String, font: UIFont) -> CGFloat {
        if EngineStrings.isOn { return EngineStrings.width(text, font: font) }
        let key = WidthKey(font: font.drawingName, pointSize: font.state.pointSize, text: text)
        return lock.withLock {
            if let width = widths[key] { return width }
            let width = measure(text, font: font)
            if widths.count > 4096 { widths = [:] }
            widths[key] = width
            return width
        }
    }

    /// Text is measured and drawn by one thread at a time: apps lay text
    /// out on threads of their own, and the measuring context is shared.
    static let lock = Lock()

    private static func measure(_ text: String, font: UIFont) -> CGFloat {
        if scratch == nil { scratch = CG.makeContext(size: CGSize(width: 1, height: 1), scale: 1, opaque: false) }
        guard let context = scratch else { return 0 }
        CG.saveGState(context)
        defer { CG.restoreGState(context) }
        font.drawingName.withCString { CG.selectFont(context, $0, font.state.pointSize, 1) }
        CG.setTextDrawingMode(context, 3) // invisible
        CG.setTextPosition(context, 0, 0)
        var utf8 = Array(text.utf8)
        utf8.withUnsafeMutableBufferPointer { buffer in
            buffer.baseAddress!.withMemoryRebound(to: CChar.self, capacity: buffer.count) { CG.showText(context, $0, buffer.count) }
        }
        return CG.getTextPosition(context).x
    }

    /// The size of `text` on one line.
    static func size(_ text: String, font: UIFont) -> CGSize {
        CGSize(width: (width(text, font: font)).rounded(.up), height: lineHeight(font))
    }

    static func lineHeight(_ font: UIFont) -> CGFloat {
        EngineStrings.isOn ? EngineStrings.height(font) : font.lineHeight().rounded(.up)
    }

    /// How far a line's baseline is under its top.
    static func ascent(_ font: UIFont) -> CGFloat { EngineStrings.isOn ? EngineStrings.ascent(font) : font.ascender() }

    /// `text` broken into lines no wider than `width`: at its line endings, then
    /// between words, and within a word too long for a line. With `limit`
    /// lines at most (0 for any number), the last shown ends in an ellipsis
    /// if text was left out.
    static func lines(_ text: String, font: UIFont, width: CGFloat, limit: Int) -> [String] {
        if EngineStrings.isOn, limit == 0 { return EngineStrings.lines(text, font: font, width: width) }
        var lines: [String] = []
        for paragraph in LineEndings.lines(of: text) {
            var line = ""
            for word in paragraph.split(separator: " ", omittingEmptySubsequences: false) {
                let candidate = line.isEmpty ? String(word) : line + " " + word
                if self.width(candidate, font: font) <= width || line.isEmpty && word.isEmpty {
                    line = candidate
                    continue
                }
                if !line.isEmpty { lines.append(line) }
                // A word wider than the line is broken between characters.
                line = ""
                for character in word {
                    if !line.isEmpty, self.width(line + String(character), font: font) > width {
                        lines.append(line)
                        line = ""
                    }
                    line.append(character)
                }
            }
            lines.append(line)
        }
        guard limit > 0, lines.count > limit else { return lines }
        var shown = Array(lines.prefix(limit))
        shown[limit - 1] = truncated(lines[limit - 1] + " " + lines[limit...].joined(separator: " "), font: font, width: width)
        return shown
    }

    /// `text` cut short with an ellipsis to fit `width`, if it does not.
    static func truncated(_ text: String, font: UIFont, width: CGFloat) -> String {
        guard self.width(text, font: font) > width else { return text }
        var kept = Substring(text)
        while !kept.isEmpty, self.width(kept.trimmingSuffixSpaces() + "…", font: font) > width { kept = kept.dropLast() }
        return kept.trimmingSuffixSpaces() + "…"
    }

    /// Draws one line of `text` in the current context with its top left
    /// at `point`, in `color`, or the context's fill color; filled, unless
    /// `keepingMode` leaves the context's text drawing mode (as stroking).
    static func draw(_ text: String, at point: CGPoint, font: UIFont, color: UIColor?, keepingMode: Bool = false) {
        guard let context = Graphics.current else { return }
        CG.saveGState(context)
        defer { CG.restoreGState(context) }
        if EngineStrings.isOn {
            if !keepingMode { CG.setTextDrawingMode(context, 0) }
            return EngineStrings.draw(text, at: point, font: font, color: color, in: context)
        }
        font.drawingName.withCString { CG.selectFont(context, $0, font.state.pointSize, 1) }
        if let color { CG.setFillColorWithColor(context, color.state.makeCGColor()) }
        if !keepingMode { CG.setTextDrawingMode(context, 0) }
        // Glyphs are drawn upright in UIKit's flipped coordinates.
        CG.setTextMatrix(context, CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: 0))
        CG.setTextPosition(context, point.x, point.y + font.ascender())
        var utf8 = Array(text.utf8)
        lock.withLock {
            utf8.withUnsafeMutableBufferPointer { buffer in
                buffer.baseAddress!.withMemoryRebound(to: CChar.self, capacity: buffer.count) { CG.showText(context, $0, buffer.count) }
            }
        }
    }
}

// MARK: - UILabel

final class LabelState: ObjectState {
    var text: String?
    var attributedText: NSObject?
    var font: UIFont?
    var textColor: UIColor?
    var highlightedTextColor: UIColor?
    /// NSTextAlignment: natural 4.
    var textAlignment = 4
    var numberOfLines = 1
    var lineBreakMode = 4
    var adjustsFontSizeToFitWidth = false
    var minimumScaleFactor: CGFloat = 0
    /// UIBaselineAdjustment: align baselines 0.
    var baselineAdjustment = 0
    var shadowColor: UIColor?
    var shadowOffset = CGSize(width: 0, height: -1)
    var allowsDefaultTighteningForTruncation = false
    var adjustsFontForContentSizeCategory = false
    var highlighted = false
    var enabled = true
    var preferredMaxLayoutWidth: CGFloat = 0
}

@ObjCClass("UILabel")
open class UILabel: UIView {
    @ObjCMethod("_firstBaselineOffsetFromTop")
    final func firstBaselineFromTop() -> CGFloat { Text.ascent(font) }
    @ObjCMethod("_firstLineBaseline") final func firstLineBaseline() -> CGFloat {
        if EngineStrings.isOn { return state.bounds.midY + engineBaselines(width: state.bounds.width).first }
        let count = max(1, lines(width: state.bounds.width).count)
        return state.bounds.midY - CGFloat(count) * Text.lineHeight(font) / 2 + font.ascender()
    }
    @ObjCMethod("_lastLineBaseline") final func lastLineBaseline() -> CGFloat {
        if EngineStrings.isOn { return state.bounds.midY + engineBaselines(width: state.bounds.width).last }
        return firstLineBaseline() + CGFloat(max(0, lines(width: state.bounds.width).count - 1)) * Text.lineHeight(font)
    }

    static let labelStates = StateTable<LabelState>()
    var label: LabelState { UILabel.labelStates[objcObject] }

    @ObjCMethod("initWithFrame:")
    override func initialize(frame: CGRect) -> Self {
        _ = super.initialize(frame: frame)
        state.userInteractionEnabled = false
        state.contentMode = 7
        return self
    }

    @ObjCMethod("initWithCoder:")
    override func initialize(coder: NSObject) -> Self {
        _ = super.initialize(coder: coder)
        let decoded = Coder(coder: coder)
        let label = label
        label.text = decoded.string("UIText")
        if let attributed = decoded.object("UIAttributedText") {
            label.attributedText = attributed
            label.text = attributed.sendString() ?? label.text
        }
        label.font = decoded.object("UIFont")?.as(UIFont.self)
        label.textColor = decoded.object("UITextColor")?.as(UIColor.self)
        label.highlightedTextColor = decoded.object("UIHighlightedColor")?.as(UIColor.self)
        if decoded.has("UITextAlignment") { label.textAlignment = decoded.integer("UITextAlignment") }
        if decoded.has("UINumberOfLines") { label.numberOfLines = decoded.integer("UINumberOfLines") }
        if decoded.has("UILineBreakMode") { label.lineBreakMode = decoded.integer("UILineBreakMode") }
        if decoded.has("UIPreferredMaxLayoutWidth") { label.preferredMaxLayoutWidth = decoded.double("UIPreferredMaxLayoutWidth") }
        label.adjustsFontSizeToFitWidth = decoded.bool("UIAdjustsFontSizeToFit")
        return self
    }

    @ObjCMethod("dealloc")
    override func dealloc() {
        UILabel.labelStates.remove(objcObject)
        super.dealloc()
    }

    /// The attributes of an attributed text's first run: the text is drawn in one style, that one, with the
    /// label's own font and color where the run names none.
    private var firstAttributes: NSDictionary? {
        guard let attributed = label.attributedText, attributed.responds(to: "attributesAtIndex:effectiveRange:") else { return nil }
        let string = attributed.unsafeCast(to: NSAttributedString.self)
        return string.length() > 0 ? string.attributes(at: 0, effectiveRange: nil) : nil
    }

    /// Whether an attributed text's paragraph style says how it is aligned.
    var hasParagraphStyle: Bool { firstAttributes?.object(forKey: "NSParagraphStyle") != nil }

    var font: UIFont { firstAttributes?.object(forKey: "NSFont")?.as(UIFont.self) ?? label.font ?? UIFont.systemFont(size: 17) }

    /// NSTextAlignment, from the attributed text's paragraph style when it has one.
    var alignment: Int {
        firstAttributes?.object(forKey: "NSParagraphStyle")?.as(NSParagraphStyle.self)?.state.alignment ?? label.textAlignment
    }

    @ObjCMethod("text") func text() -> String? { label.text }

    /// Plain text replaces an attributed one.
    /// The same text again changes nothing, as on iOS, so a layout that
    /// sets it doesn't ask for another.
    @ObjCMethod("setText:")
    func setText(_ text: String?) {
        if label.attributedText == nil, label.text == text { return }
        label.attributedText = nil
        setPlainText(text)
    }

    private func setPlainText(_ text: String?) {
        label.text = text
        setNeedsDisplay()
        superviewNeedsLayout()
    }

    /// The attributed text set, or as on iOS the plain text with the
    /// label's font, color and alignment, which apps measure the label by.
    @ObjCMethod("attributedText")
    func attributedText() -> NSObject? {
        if let attributed = label.attributedText { return attributed }
        guard let text = label.text else { return nil }
        let attributes = NSMutableDictionary.empty()
        attributes.set(font, forKey: "NSFont")
        attributes.set(textColor(), forKey: "NSColor")
        let paragraph = NSMutableParagraphStyle.objCClass.object.newInstance().unsafeCast(to: NSMutableParagraphStyle.self)
        paragraph.setAlignment(label.textAlignment)
        paragraph.setLineBreakMode(label.lineBreakMode)
        attributes.set(paragraph, forKey: "NSParagraphStyle")
        return ObjCClass(named: "NSAttributedString").object.allocated().sendInitialize(string: text, attributes: attributes)
    }

    /// Its string becomes the text.
    @ObjCMethod("setAttributedText:")
    func setAttributedText(_ text: NSObject?) {
        if let text, let current = label.attributedText,
           current.objcObject == text.objcObject || current.sendIsEqual(text) { return }
        label.attributedText = text
        setPlainText(text?.sendString())
    }

    @ObjCMethod("font") func fontObject() -> UIFont { font }
    @ObjCMethod("setFont:") func setFont(_ font: UIFont?) {
        if let font, let current = label.font, current.objcObject == font.objcObject || current.sendIsEqual(font) { return }
        label.font = font
        setNeedsDisplay()
        superviewNeedsLayout()
    }
    @ObjCMethod("textColor")
    func textColor() -> UIColor { firstAttributes?.object(forKey: "NSColor")?.as(UIColor.self) ?? label.textColor ?? UIColor.label() }
    @ObjCMethod("setTextColor:") func setTextColor(_ color: UIColor?) { label.textColor = color; setNeedsDisplay() }
    @ObjCMethod("highlightedTextColor") func highlightedTextColor() -> UIColor? { label.highlightedTextColor }
    @ObjCMethod("setHighlightedTextColor:") func setHighlightedTextColor(_ color: UIColor?) { label.highlightedTextColor = color }
    @ObjCMethod("textAlignment") func textAlignment() -> Int { AppTextAlignment.convert(label.textAlignment) }
    @ObjCMethod("setTextAlignment:") func setAppTextAlignment(_ alignment: Int) { setTextAlignment(AppTextAlignment.convert(alignment)) }
    func setTextAlignment(_ alignment: Int) { label.textAlignment = alignment; setNeedsDisplay() }
    @ObjCMethod("numberOfLines") func numberOfLines() -> Int { label.numberOfLines }
    @ObjCMethod("setNumberOfLines:") func setNumberOfLines(_ lines: Int) {
        guard lines != label.numberOfLines else { return }
        label.numberOfLines = lines
        setNeedsDisplay()
        superviewNeedsLayout()
    }
    @ObjCMethod("lineBreakMode") func lineBreakMode() -> Int { label.lineBreakMode }
    @ObjCMethod("setLineBreakMode:") func setLineBreakMode(_ mode: Int) { label.lineBreakMode = mode }
    @ObjCMethod("adjustsFontSizeToFitWidth") func adjustsFontSizeToFitWidth() -> Bool { label.adjustsFontSizeToFitWidth }
    @ObjCMethod("setAdjustsFontSizeToFitWidth:") func setAdjustsFontSizeToFitWidth(_ adjusts: Bool) { label.adjustsFontSizeToFitWidth = adjusts }
    @ObjCMethod("minimumScaleFactor") func minimumScaleFactor() -> CGFloat { label.minimumScaleFactor }
    @ObjCMethod("setMinimumScaleFactor:") func setMinimumScaleFactor(_ factor: CGFloat) { label.minimumScaleFactor = factor }
    /// iOS 6's minimum size, as a scale of the font's.
    @ObjCMethod("minimumFontSize")
    func minimumFontSize() -> CGFloat { label.minimumScaleFactor * (label.font?.state.pointSize ?? 17) }
    @ObjCMethod("setMinimumFontSize:")
    func setMinimumFontSize(_ size: CGFloat) { label.minimumScaleFactor = size / max(label.font?.state.pointSize ?? 17, 1) }
    @ObjCMethod("baselineAdjustment") func baselineAdjustment() -> Int { label.baselineAdjustment }
    @ObjCMethod("setBaselineAdjustment:") func setBaselineAdjustment(_ adjustment: Int) { label.baselineAdjustment = adjustment }
    /// The shadow is kept but not drawn.
    @ObjCMethod("shadowColor") func shadowColor() -> UIColor? { label.shadowColor }
    @ObjCMethod("setShadowColor:") func setShadowColor(_ color: UIColor?) { label.shadowColor = color }
    @ObjCMethod("shadowOffset") func shadowOffset() -> CGSize { label.shadowOffset }
    @ObjCMethod("setShadowOffset:") func setShadowOffset(_ offset: CGSize) { label.shadowOffset = offset }
    @ObjCMethod("allowsDefaultTighteningForTruncation")
    func allowsDefaultTighteningForTruncation() -> Bool { label.allowsDefaultTighteningForTruncation }
    @ObjCMethod("setAllowsDefaultTighteningForTruncation:")
    func setAllowsDefaultTighteningForTruncation(_ allows: Bool) { label.allowsDefaultTighteningForTruncation = allows }
    @ObjCMethod("adjustsFontForContentSizeCategory")
    func adjustsFontForContentSizeCategory() -> Bool { label.adjustsFontForContentSizeCategory }
    @ObjCMethod("setAdjustsFontForContentSizeCategory:")
    func setAdjustsFontForContentSizeCategory(_ adjusts: Bool) { label.adjustsFontForContentSizeCategory = adjusts }
    @ObjCMethod("isHighlighted") func isHighlighted() -> Bool { label.highlighted }
    @ObjCMethod("setHighlighted:")
    func setHighlighted(_ highlighted: Bool) {
        guard highlighted != label.highlighted else { return }
        label.highlighted = highlighted
        setNeedsDisplay()
    }
    @ObjCMethod("isEnabled") func isEnabled() -> Bool { label.enabled }
    @ObjCMethod("setEnabled:") func setEnabled(_ enabled: Bool) { label.enabled = enabled }
    @ObjCMethod("preferredMaxLayoutWidth") func preferredMaxLayoutWidth() -> CGFloat { label.preferredMaxLayoutWidth }
    @ObjCMethod("setPreferredMaxLayoutWidth:") func setPreferredMaxLayoutWidth(_ width: CGFloat) { label.preferredMaxLayoutWidth = width }

    /// The lines the text takes at `width`: one, shortened with an
    /// ellipsis in the truncating line break modes, unless the label has
    /// more lines.
    func lines(width: CGFloat) -> [String] {
        guard let text = label.text, !text.isEmpty else { return [] }
        if label.numberOfLines == 1 {
            let line = text.replacingNewlines()
            return [(3...5).contains(label.lineBreakMode) ? Text.truncated(line, font: font, width: width) : line]
        }
        return Text.lines(text, font: font, width: width, limit: label.numberOfLines)
    }

    /// The text's size: on one line, or wrapped at the width given (else
    /// the preferred maximum width) when the label has more lines.
    @ObjCMethod("sizeThatFits:")
    override func sizeThatFits(_ size: CGSize) -> CGSize {
        if EngineStrings.isOn { return engineSize(thatFits: size) }
        guard let text = label.text, !text.isEmpty else { return .zero }
        // Widths are whole pixels, rounded up: a layout that puts frames on
        // pixels would else make the label a little narrower than its text
        // where a pixel is not a whole point, and its last word would wrap.
        func wholePixels(_ width: CGFloat) -> CGFloat { (width / Screen.pixel - 0.001).rounded(.up) * Screen.pixel }
        guard label.numberOfLines != 1 else {
            let size = Text.size(text.replacingNewlines(), font: font)
            return CGSize(width: wholePixels(size.width), height: size.height)
        }
        let width = size.width > 0 ? size.width : label.preferredMaxLayoutWidth > 0 ? label.preferredMaxLayoutWidth : .greatestFiniteMagnitude
        let lines = lines(width: width)
        let widest = wholePixels(lines.map { Text.width($0, font: font).rounded(.up) }.max() ?? 0)
        return CGSize(width: min(widest, width), height: CGFloat(lines.count) * Text.lineHeight(font))
    }

    @ObjCMethod("intrinsicContentSize") func intrinsicContentSize() -> CGSize { sizeThatFits(.zero) }

    /// What the text takes of a rectangle, in as many lines as given, from
    /// its top left.
    @ObjCMethod("textRectForBounds:limitedToNumberOfLines:")
    func textRect(forBounds bounds: CGRect, limitedToNumberOfLines lines: Int) -> CGRect {
        let own = label.numberOfLines
        label.numberOfLines = lines
        defer { label.numberOfLines = own }
        let size: CGSize
        if EngineStrings.isOn {
            size = engineSize(layout(width: bounds.width, height: bounds.height))
        } else {
            let fitting = sizeThatFits(bounds.size)
            size = CGSize(width: min(fitting.width, bounds.width), height: min(fitting.height, bounds.height))
        }
        return CGRect(origin: bounds.origin, size: size)
    }

    @ObjCMethod("drawRect:")
    override func draw(_ rect: CGRect) { sendDrawText(in: state.bounds) }

    /// The lines centered vertically as a block, each placed by the alignment.
    @ObjCMethod("drawTextInRect:")
    func drawText(in rect: CGRect) {
        if EngineStrings.isOn { return engineDraw(in: rect) }
        var font = self.font
        var lines = lines(width: rect.width)
        if label.numberOfLines == 1, label.adjustsFontSizeToFitWidth, rect.width > 0,
           let text = label.text?.replacingNewlines() {
            let width = Text.width(text, font: font)
            if width > rect.width {
                let factor = max(min(1, label.minimumScaleFactor), (rect.width - 1) / width)
                font = font.withSize(max(1, font.state.pointSize * factor))
                lines = factor <= label.minimumScaleFactor ? [Text.truncated(text, font: font, width: rect.width)] : [text]
            }
        }
        guard !lines.isEmpty else { return }
        let lineHeight = Text.lineHeight(font)
        // As many whole lines as fit, when the label is too short for all.
        let shown = label.numberOfLines == 1 ? lines : Array(lines.prefix(max(1, Int((rect.height + 0.5) / lineHeight))))
        var y = rect.midY - CGFloat(shown.count) * lineHeight / 2
        let color = label.highlighted ? (label.highlightedTextColor ?? textColor()) : textColor()
        for line in shown {
            let width = Text.width(line, font: font).rounded(.up)
            let x: CGFloat
            switch alignment {
            case 1: x = rect.midX - width / 2
            case 2: x = rect.maxX - width
            default: x = rect.minX
            }
            Text.draw(line, at: CGPoint(x: x, y: y), font: font, color: color)
            y += lineHeight
        }
    }
}

extension NSObject {
    @ObjCMethod("string") func sendString() -> String?
    @ObjCMethod("drawTextInRect:") func sendDrawText(in rect: CGRect)
}

// MARK: - UIImageView

final class ImageViewState: ObjectState {
    var image: UIImage?
    var highlightedImage: UIImage?
    var highlighted = false
    /// The frames of an animation, shown in turn while it runs.
    var animationImages: [UIImage] = []
    var highlightedAnimationImages: [UIImage] = []
    /// How long one pass takes; 0 is a thirtieth of a second a frame.
    var animationDuration = 0.0
    /// How many passes; 0 repeats without end.
    var animationRepeatCount = 0
    var animating = false
    var animationStart = 0.0
    /// The frame showing, so the layer changes only when the frame does.
    var animationFrame = -1
}

@ObjCClass("UIImageView")
open class UIImageView: UIView {
    static let imageStates = StateTable<ImageViewState>()
    var imageState: ImageViewState { UIImageView.imageStates[objcObject] }

    @ObjCMethod("initWithFrame:")
    override func initialize(frame: CGRect) -> Self {
        _ = super.initialize(frame: frame)
        state.userInteractionEnabled = false
        return self
    }

    /// The image's size.
    @ObjCMethod("initWithImage:")
    func initialize(image: UIImage?) -> NSObject {
        let view = initializeView(frame: CGRect(origin: .zero, size: image?.state.size ?? .zero)).unsafeCast(to: UIImageView.self)
        view.setImage(image)
        return view
    }

    @ObjCMethod("initWithCoder:")
    override func initialize(coder: NSObject) -> Self {
        _ = super.initialize(coder: coder)
        let decoded = Coder(coder: coder)
        imageState.highlightedImage = decoded.object("UIHighlightedImage")?.as(UIImage.self)
        setImage(decoded.object("UIImage")?.as(UIImage.self))
        return self
    }

    @ObjCMethod("dealloc")
    override func dealloc() {
        Frames.remove(imageState)
        UIImageView.imageStates.remove(objcObject)
        super.dealloc()
    }

    // MARK: Animation

    @ObjCMethod("animationImages")
    func animationImages() -> NSArray? { imageState.animationImages.isEmpty ? nil : NSMutableArray.of(imageState.animationImages) }
    @ObjCMethod("setAnimationImages:")
    func setAnimationImages(_ images: NSArray?) {
        imageState.animationImages = images?.elements.compactMap { $0.as(UIImage.self) } ?? []
        if imageState.animating { stopAnimating() }
    }

    @ObjCMethod("highlightedAnimationImages")
    func highlightedAnimationImages() -> NSArray? {
        imageState.highlightedAnimationImages.isEmpty ? nil : NSMutableArray.of(imageState.highlightedAnimationImages)
    }
    @ObjCMethod("setHighlightedAnimationImages:")
    func setHighlightedAnimationImages(_ images: NSArray?) {
        imageState.highlightedAnimationImages = images?.elements.compactMap { $0.as(UIImage.self) } ?? []
    }

    @ObjCMethod("animationDuration") func animationDuration() -> Double { imageState.animationDuration }
    @ObjCMethod("setAnimationDuration:") func setAnimationDuration(_ duration: Double) { imageState.animationDuration = max(duration, 0) }
    @ObjCMethod("animationRepeatCount") func animationRepeatCount() -> Int { imageState.animationRepeatCount }
    @ObjCMethod("setAnimationRepeatCount:") func setAnimationRepeatCount(_ count: Int) { imageState.animationRepeatCount = max(count, 0) }
    @ObjCMethod("isAnimating") func isAnimating() -> Bool { imageState.animating }

    /// The frames being animated: the highlighted ones while highlighted,
    /// if there are any.
    private var animationFrames: [UIImage] {
        let s = imageState
        return s.highlighted && !s.highlightedAnimationImages.isEmpty ? s.highlightedAnimationImages : s.animationImages
    }

    /// Shows the animation's images in turn, from the first, until it has
    /// repeated as often as asked or is stopped.
    @ObjCMethod("startAnimating")
    func startAnimating() {
        let s = imageState
        guard !animationFrames.isEmpty else { return }
        s.animating = true
        s.animationStart = Clock.now
        s.animationFrame = -1
        let object = objcObject
        Frames.add(s, framesPerSecond: 60) { time in
            UIImageView(objcObject: object, ownership: .retain).animate(at: time)
        }
        animate(at: s.animationStart)
    }

    /// Stops the animation, and shows the view's image again.
    @ObjCMethod("stopAnimating")
    func stopAnimating() {
        let s = imageState
        guard s.animating else { return }
        s.animating = false
        Frames.remove(s)
        showImage()
    }

    private func animate(at time: Double) {
        let s = imageState, frames = animationFrames
        guard s.animating, !frames.isEmpty else { return }
        let duration = s.animationDuration > 0 ? s.animationDuration : Double(frames.count) / 30
        let elapsed = max(time - s.animationStart, 0)
        if s.animationRepeatCount > 0, elapsed >= duration * Double(s.animationRepeatCount) {
            stopAnimating()
            return
        }
        let frame = min(Int(elapsed.truncatingRemainder(dividingBy: duration) / duration * Double(frames.count)), frames.count - 1)
        guard frame != s.animationFrame else { return }
        s.animationFrame = frame
        show(frames[frame])
        Display.markDirty()
    }

    @ObjCMethod("image") func image() -> UIImage? { imageState.image }

    @ObjCMethod("setImage:")
    func setImage(_ image: UIImage?) {
        imageState.image = image
        showImage()
    }

    @ObjCMethod("highlightedImage") func highlightedImage() -> UIImage? { imageState.highlightedImage }
    @ObjCMethod("setHighlightedImage:") func setHighlightedImage(_ image: UIImage?) { imageState.highlightedImage = image }
    @ObjCMethod("isHighlighted") func isHighlighted() -> Bool { imageState.highlighted }
    @ObjCMethod("setHighlighted:") func setHighlighted(_ highlighted: Bool) {
        imageState.highlighted = highlighted
        showImage()
    }

    @ObjCMethod("setContentMode:")
    override func setContentMode(_ mode: Int) {
        state.contentMode = mode
        showImage()
    }

    @ObjCMethod("tintColorDidChange")
    override func tintColorDidChange() { showImage() }

    @ObjCMethod("sizeThatFits:")
    override func sizeThatFits(_ size: CGSize) -> CGSize { imageState.image?.state.size ?? .zero }

    @ObjCMethod("intrinsicContentSize") func intrinsicContentSize() -> CGSize { imageState.image?.state.size ?? CGSize(width: -1, height: -1) }

    /// The layer shows the image, placed by the content mode.
    /// A template image shows in the tint color.
    private func showImage() {
        // An animation's frames show in place of the image while it runs.
        guard !imageState.animating else { return }
        show(imageState.highlighted ? (imageState.highlightedImage ?? imageState.image) : imageState.image)
    }

    /// Puts an image in the layer, by the content mode.
    private func show(_ image: UIImage?) {
        var image = image
        if let template = image, template.state.renderingMode == 2 { image = template.withTintColor(tintColor()) }
        let geometry = state.geometry!
        geometry.contents = image.flatMap { $0.state.cgImage.map { NSObject($0) } }
        geometry.contentsScale = image?.state.scale ?? 1
        let gravities = ["resize", "resizeAspect", "resizeAspectFill", "resize", "center", "top", "bottom", "left", "right",
                         "topLeft", "topRight", "bottomLeft", "bottomRight"]
        geometry.contentsGravity = gravities.indices.contains(state.contentMode) ? gravities[state.contentMode] : "resize"
    }
}

extension StringProtocol {
    func trimmingSuffixSpaces() -> String {
        var text = String(self)
        while text.last == " " { text.removeLast() }
        return text
    }

    func replacingNewlines() -> String { LineEndings.lines(of: String(self)).joined(separator: " ") }
}
