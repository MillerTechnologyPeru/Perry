import CPerryGeometry
import PerryCoreTextShared
import PerryObjCInterop

// Core Text's shared engine in Mac apps (PERRY_CORETEXT_ENGINE=1): its fonts
// are NSFonts, and its paragraph styles AppKit's.

struct AppKitCoreTextHost: CoreTextHost {
    func symbol(_ library: String, _ name: String) -> UnsafeMutableRawPointer? { Symbols.symbol(library, name) }

    func font(_ object: NSObject?) -> (font: NSObject, size: Double) {
        let font = object?.as(NSFont.self) ?? NSFont(name: "Helvetica", size: 12)
        return (font, Double(font.drawingSize))
    }

    func face(of font: NSObject) -> UnsafeMutableRawPointer? { font.as(NSFont.self).flatMap(CoreText.face) }

    func font(named name: String, insteadOf font: NSObject) -> NSObject {
        NSFont(name: name, size: font.as(NSFont.self)?.drawingSize ?? 12)
    }

    func metrics(of font: NSObject) -> EngineMetrics {
        EngineMetrics(ascent: Double(CTFontGetAscent(font.objcObject)), descent: Double(CTFontGetDescent(font.objcObject)),
                      leading: Double(CTFontGetLeading(font.objcObject)))
    }

    func name(of font: NSObject) -> String { font.as(NSFont.self)?.name ?? "" }

    func paragraph(_ style: NSObject) -> EngineParagraph { style.as(NSParagraphStyle.self)?.engineParagraph ?? EngineParagraph() }

    func tab(_ object: NSObject) -> EngineParagraph.Tab? {
        object.as(NSTextTab.self).map { .init(location: Double($0.location), alignment: $0.alignment, options: $0.options) }
    }

    func tab(_ tab: EngineParagraph.Tab) -> NSObject { NSTextTab.make(tab) }

    func delegate(_ object: NSObject) -> (width: Double, metrics: EngineMetrics)? { CTRunDelegate.callbacks(object)?.measure() }

    func glyphInfo(_ object: NSObject) -> (glyph: UInt16, baseString: String)? {
        object.as(CTGlyphInfo.self).map { ($0.glyph, $0.baseString) }
    }
}

extension CoreText {
    /// An attributed string for the engine, when it is on, or the string has
    /// run delegates, which nothing else here makes room for.
    static func engineText(_ string: UnsafeMutableRawPointer, options: UnsafeMutableRawPointer? = nil) -> EngineText? {
        CoreTextEngine.isOn || hasRunDelegate(string) ? EngineText(string, options: options) : nil
    }

    private static func hasRunDelegate(_ string: UnsafeMutableRawPointer) -> Bool {
        // Any character can have one, so only apps that make them are looked at.
        guard CTRunDelegate.wereMade else { return false }
        let units = CTLine.units(string)
        return CTLine.attributeRuns(of: string, units: units, in: 0..<units.count).contains {
            CTRunDelegate.callbacks($0.attributes?.object(forKey: "CTRunDelegate")) != nil
        }
    }

    /// What glyphs cover, moved by the context's text position, as Core
    /// Text gives it; nothing for no glyphs.
    static func image(_ bounds: CGRect?, in context: UnsafeMutableRawPointer?) -> CGRect {
        guard let bounds else { return .zero }
        guard let context, CG.ready else { return bounds }
        let origin = CG.getTextPosition(context)
        return CGRect(x: origin.x + bounds.origin.x, y: origin.y + bounds.origin.y, width: bounds.size.width, height: bounds.size.height)
    }

    /// Draws an engine's run, the line's origin at the context's text
    /// position, in its text's color: a CGColor or an NSColor, black without
    /// one, or the context's own when the text says so. Outlines and lines
    /// under it have the same color, if the text gives them none.
    static func draw(_ run: EngineRun, _ part: Range<Int>, in context: UnsafeMutableRawPointer) {
        let attributes = run.attributes?.as(NSDictionary.self)
        /// The first color the text has of some keys.
        func color(_ keys: String...) -> NSObject? { keys.lazy.compactMap { attributes?.object(forKey: $0) }.first }
        func setStrokeColor(_ color: NSObject) {
            if let color = color.as(NSColor.self) {
                withExtendedLifetime(color) { CG.setStrokeColorWithColor(context, color.cgColorRef) }
            } else {
                CG.setStrokeColorWithColor(context, color.objcObject)
            }
        }
        let fromContext = attributes?.object(forKey: "CTForegroundColorFromContext") != nil
        let own = fromContext ? nil : color("CTForegroundColor", "NSColor")
        CG.saveGState(context)
        if !fromContext {
            if let own, own.as(NSColor.self) == nil {
                CG.setFillColorWithColor(context, own.objcObject)
            } else {
                CG.setFill(context, own?.as(NSColor.self) ?? .blackColor())
            }
        }
        if run.isUnderlined {
            if let color = color("CTUnderlineColor", "NSUnderlineColor") ?? (fromContext ? nil : own ?? NSColor.blackColor()) { setStrokeColor(color) }
            run.drawUnderline(part, in: context)
        }
        if run.strokeWidth != 0 { setStrokeColor(color("CTStrokeColor", "NSStrokeColor") ?? own ?? NSColor.blackColor()) }
        run.draw(part, in: context)
        CG.restoreGState(context)
    }

    /// Draws an engine's line and leaves the text position after it, as
    /// CTLineDraw does.
    static func draw(_ line: EngineLine, in context: UnsafeMutableRawPointer) {
        let position = CG.getTextPosition(context)
        for run in line.runs { draw(run, run.glyphs.indices, in: context) }
        CG.setTextPosition(context, position.x + CGFloat(line.width), position.y)
    }
}
