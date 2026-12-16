import CPerryGeometry
import PerryCoreTextShared
import PerryObjCInterop

// Core Text's shared engine in Mac apps (PERRY_CORETEXT_ENGINE=1): its fonts
// are NSFonts, and its paragraph styles AppKit's.

struct AppKitCoreTextHost: CoreTextHost {
    func symbol(_ library: String, _ name: String) -> UnsafeMutableRawPointer? { Symbols.symbol(library, name) }

    // MARK: Fonts

    func describe(_ font: NSObject) -> FontDescription? {
        guard let font = font.as(NSFont.self) else { return nil }
        return font.about.description { describe(font) }
    }

    private func describe(_ font: NSFont) -> FontDescription {
        var about = FontDescription(name: font.name, size: Double(font.size), drawingName: font.drawingName, drawingSize: Double(font.drawingSize))
        about.settings = font.settings
        about.isSystem = font.name.hasPrefix(".")
        guard about.isSystem || font.isStandIn else { return about }
        let style = [font.bold ? "Bold" : nil, font.italic ? "Italic" : nil].compactMap { $0 }.joined(separator: " ")
        if about.isSystem {
            let style = style.isEmpty ? "Regular" : style
            about.names = (".AppleSystemUIFont", style, "System Font " + style)
        } else {
            let family = font.familyName()
            about.names = (family, style.isEmpty ? "Regular" : style, style.isEmpty ? family : family + " " + style)
        }
        let (bold, italic, isSystem, isFixedPitch) = (font.bold, font.italic, about.isSystem, font.isFixedPitch())
        about.traits = { face in
            var traits = face
            if bold, traits.symbolic & FontTraits.bold == 0 { (traits.symbolic, traits.weight) = (traits.symbolic | FontTraits.bold, 0.4) }
            if italic, traits.symbolic & FontTraits.italic == 0 {
                (traits.symbolic, traits.slant) = (traits.symbolic | FontTraits.italic, FontTraits.italicSlant)
            }
            if isFixedPitch { traits.symbolic |= FontTraits.monoSpace }
            if isSystem { traits.symbolic |= FontTraits.uiOptimized }
            return traits
        }
        let (capHeight, xHeight) = (Double(font.capHeight()), Double(font.xHeight()))
        about.metrics = { face in
            var metrics = face
            (metrics.capHeight, metrics.xHeight) = (capHeight, xHeight)
            return metrics
        }
        return about
    }

    func font(named name: String, size: Double, settings: FontSettings) -> NSObject {
        let font = NSFont(name: name, size: CGFloat(size))
        font.settings = settings
        return font
    }

    func font(_ font: NSObject, size: Double, settings: FontSettings) -> NSObject {
        guard let copy = font.as(NSFont.self)?.with(size: CGFloat(size)) else { return font }
        copy.settings = settings
        return copy
    }

    func font(_ font: NSObject, traits: UInt32, size: Double) -> NSObject {
        font.as(NSFont.self)?.with(bold: traits & FontTraits.bold != 0, italic: traits & FontTraits.italic != 0, size: CGFloat(size)) ?? font
    }

    func systemFont(size: Double, bold: Bool, italic: Bool) -> NSObject {
        NSFont.system(size: CGFloat(size), weight: bold ? 0.4 : 0).with(italic: italic)
    }

    func font(descriptor: NSObject, size: Double) -> NSObject {
        CTFontDescriptor.make(attributes(descriptor: descriptor)?.objcObject).font(size: CGFloat(size))
    }

    func standsIn(for name: String) -> Bool { NSFont(name: name, size: 12).isStandIn }

    // MARK: Descriptors

    func descriptor(attributes: NSObject) -> NSObject { CTFontDescriptor.make(attributes.objcObject) }

    /// Those made without any have none to say.
    func attributes(descriptor: NSObject) -> NSObject? {
        if let descriptor = descriptor.as(CTFontDescriptor.self) { return descriptor.attributes ?? NSMutableDictionary.empty() }
        return descriptor.as(NSFontDescriptor.self)?.fontAttributes()
    }

    func isSystem(descriptor: NSObject) -> Bool {
        let attributes = attributes(descriptor: descriptor)?.as(NSDictionary.self)
        return [FontKeys.name, FontKeys.family].contains { attributes?.object(forKey: $0)?.stringValue.hasPrefix(".") == true }
    }

    func attribute(_ key: String, descriptor: NSObject) -> NSObject? { nil }

    func attributes(font: NSObject) -> NSObject {
        let attributes = NSMutableDictionary.empty()
        guard let font = font.as(NSFont.self) else { return attributes }
        attributes.set(NSObject(objCReturnValue: font.name.objCReturnValue()), forKey: FontKeys.name)
        attributes.set(NSNumber.make(double: Double(font.size)), forKey: FontKeys.size)
        // The name of these says nothing of a style set apart from it.
        let named = NSFont(name: font.name, size: font.size)
        if font.isStandIn || font.name.hasPrefix("."), font.bold != named.bold || font.italic != named.italic {
            let traits = NSMutableDictionary.empty()
            let symbolic = (font.italic ? FontTraits.italic : 0) | (font.bold ? FontTraits.bold : 0)
            traits.set(NSNumber.make(unsignedInt: symbolic), forKey: "NSCTFontSymbolicTrait")
            attributes.set(traits, forKey: FontKeys.traits)
        }
        return attributes
    }

    #if arch(x86_64) || arch(arm64)
    func platformFont(_ number: UInt32) -> String? { ATSFaces.name(number) }
    func platformFont(named name: String) -> UInt32 { installedFont(name).map(ATSFaces.register) ?? 0 }
    #endif

    // MARK: Text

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
