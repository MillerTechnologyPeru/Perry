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

    func paragraph(_ style: NSObject) -> EngineParagraph {
        guard let style = style.as(NSParagraphStyle.self) else { return EngineParagraph(tabStops: nil, tabInterval: 0, direction: -1) }
        let stops = style.tabStops?.as(NSArray.self)?.elements.compactMap { $0.as(NSTextTab.self) }.map {
            EngineParagraph.Tab(location: Double($0.location), alignment: $0.alignment, options: $0.options)
        }
        return EngineParagraph(tabStops: stops, tabInterval: Double(style.defaultTabInterval), direction: style.baseWritingDirection)
    }

    /// Mac apps have no run delegates yet.
    func delegate(_ object: NSObject) -> (width: Double, metrics: EngineMetrics)? { nil }

    func glyphInfo(_ object: NSObject) -> (glyph: UInt16, baseString: String)? {
        object.as(CTGlyphInfo.self).map { ($0.glyph, $0.baseString) }
    }
}

extension CoreText {
    /// An attributed string for the engine, when it is on.
    static func engineText(_ string: UnsafeMutableRawPointer, options: UnsafeMutableRawPointer? = nil) -> EngineText? {
        CoreTextEngine.isOn ? EngineText(string, options: options) : nil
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
    /// one, or the context's own when the text says so.
    static func draw(_ run: EngineRun, _ part: Range<Int>, in context: UnsafeMutableRawPointer) {
        let attributes = run.attributes?.as(NSDictionary.self)
        CG.saveGState(context)
        if attributes?.object(forKey: "CTForegroundColorFromContext") == nil {
            if let cgColor = attributes?.object(forKey: "CTForegroundColor") {
                CG.setFillColorWithColor(context, cgColor.objcObject)
            } else {
                CG.setFill(context, attributes?.object(forKey: "NSColor")?.as(NSColor.self) ?? .blackColor())
            }
        }
        run.draw(part, in: context)
        CG.restoreGState(context)
    }
}
