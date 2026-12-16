import CPerryGeometry
import PerryCoreTextShared
import PerryObjCInterop

// CoreText's shared engine in iOS apps (PERRY_CORETEXT_ENGINE=1): its fonts
// are UIFonts, and its paragraph styles UIKit's.

/// Its lookup is the loader's, which any thread may call.
struct UIKitCoreTextHost: CoreTextHost, @unchecked Sendable {
    let lookup: (String, String) -> UnsafeMutableRawPointer?

    func symbol(_ library: String, _ name: String) -> UnsafeMutableRawPointer? { lookup(library, name) }

    func font(_ object: NSObject?) -> (font: NSObject, size: Double) {
        let font = object?.as(UIFont.self) ?? UIFont.make(name: "Helvetica", size: 12)
        return (font, Double(font.state.pointSize))
    }

    func face(of font: NSObject) -> UnsafeMutableRawPointer? { font.as(UIFont.self).flatMap(CTFonts.face) }

    func font(named name: String, insteadOf font: NSObject) -> NSObject {
        UIFont.make(name: name, size: font.as(UIFont.self)?.state.pointSize ?? 12)
    }

    func metrics(of font: NSObject) -> EngineMetrics {
        guard let font = font.as(UIFont.self) else { return EngineMetrics(ascent: 0, descent: 0, leading: 0) }
        return EngineMetrics(ascent: Double(font.ascender()), descent: Double(-font.descender()), leading: Double(font.leading()))
    }

    func name(of font: NSObject) -> String { font.as(UIFont.self)?.state.name ?? "" }

    func paragraph(_ style: NSObject) -> EngineParagraph {
        if let style = style.as(NSParagraphStyle.self) { return style.engineParagraph }
        var paragraph = EngineParagraph()
        (paragraph.tabs, paragraph.tabInterval) = (TabStops.array(style), Double(TabStops.of(style).interval))
        return paragraph
    }

    func tab(_ object: NSObject) -> EngineParagraph.Tab? {
        object.as(NSTextTab.self).map { .init(location: Double($0.location), alignment: $0.alignment, options: $0.options) } ?? TabStops.tab(object)
    }

    func tab(_ tab: EngineParagraph.Tab) -> NSObject { NSTextTab.make(tab) }

    func delegate(_ object: NSObject) -> (width: Double, metrics: EngineMetrics)? { CTRunDelegate.callbacks(object)?.measure() }

    func glyphInfo(_ object: NSObject) -> (glyph: UInt16, baseString: String)? {
        object.as(CTGlyphInfo.self).map { ($0.glyph, $0.baseString) }
    }
}

extension TabStops {
    /// Another provider's NSTextTab.
    static func tab(_ tab: NSObject) -> EngineParagraph.Tab? {
        typealias Alignment = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer) -> Int
        typealias Options = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer) -> UnsafeMutableRawPointer?
        typealias Location = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer) -> CGFloat
        guard tab.responds(to: "initWithTextAlignment:location:options:") else { return nil }
        let location = unsafeBitCast(ObjCRuntime.msgSend, to: Location.self)(tab.objcObject, ObjCRuntime.selector("location"))
        let alignment = unsafeBitCast(ObjCRuntime.msgSend, to: Alignment.self)(tab.objcObject, ObjCRuntime.selector("alignment"))
        let options = unsafeBitCast(ObjCRuntime.msgSend, to: Options.self)(tab.objcObject, ObjCRuntime.selector("options"))
        return EngineParagraph.Tab(location: Double(location), alignment: AppTextAlignment.convert(alignment), options: options.map(NSObject.init))
    }
}

extension Typesetting {
    /// The string of a framesetter or typesetter shaped, when the engine is
    /// on: once, and kept with the object.
    static func engineText(_ object: UnsafeMutableRawPointer?, options: UnsafeMutableRawPointer? = nil) -> EngineText? {
        guard CoreTextEngine.isOn, let (state, string) = state(object) else { return nil }
        if state.engineText == nil { state.engineText = EngineText(string.objcObject, options: options) }
        return state.engineText
    }

    static func engineLine(_ line: UnsafeMutableRawPointer?) -> EngineLine? { state(line)?.state.engineLine }

    /// A new CTLine of an engine's line of `string`, +1.
    static func make(_ engine: EngineLine, _ string: NSAttributedString) -> UnsafeMutableRawPointer {
        let line = make(CTLine.objCClass, string)
        let state = states[line]
        (state.engineLine, state.range) = (engine, (engine.range.lowerBound, engine.range.count))
        return line
    }

    /// Draws some of an engine's run, the line's origin at the context's
    /// text position, in its text's color, black without one, or the
    /// context's own when the text says so. Outlines and lines under it have
    /// the same color, if the text gives them none.
    static func draw(_ run: EngineRun, _ part: Range<Int>, in context: UnsafeMutableRawPointer) {
        let attributes = run.attributes?.as(NSDictionary.self)
        let (color, fromContext) = LineSegments.color(attributes)
        func setStrokeColor(_ keys: String..., or other: UIColor?) {
            for key in keys {
                guard let color = attributes?.object(forKey: key) else { continue }
                let own = color.as(UIColor.self) ?? UIColor.color(UIColor.objCClass, cgColor: color.objcObject)
                return withExtendedLifetime(own) { CG.setStrokeColorWithColor(context, own.state.makeCGColor()) }
            }
            if let other { withExtendedLifetime(other) { CG.setStrokeColorWithColor(context, other.state.makeCGColor()) } }
        }
        CG.saveGState(context)
        defer { CG.restoreGState(context) }
        if !fromContext, let color {
            withExtendedLifetime(color) { CG.setFillColorWithColor(context, color.state.makeCGColor()) }
        }
        if run.isUnderlined {
            setStrokeColor("CTUnderlineColor", "NSUnderlineColor", or: fromContext ? nil : color)
            run.drawUnderline(part, in: context)
        }
        if run.strokeWidth != 0 { setStrokeColor("CTStrokeColor", "NSStrokeColor", or: color ?? .black()) }
        run.draw(part, in: context)
    }

    /// Draws an engine's line and leaves the text position after it, as
    /// CTLineDraw does.
    static func draw(_ line: EngineLine, in context: UnsafeMutableRawPointer) {
        let position = CG.getTextPosition(context)
        for run in line.runs { draw(run, run.glyphs.indices, in: context) }
        CG.setTextPosition(context, position.x + CGFloat(line.width), position.y)
    }

    /// What glyphs cover, moved by the context's text position; nothing for
    /// no glyphs.
    static func image(_ bounds: CGRect?, in context: UnsafeMutableRawPointer?) -> CGRect {
        guard let bounds else { return .zero }
        let origin = context.map { CG.getTextPosition($0) } ?? .zero
        return CGRect(x: origin.x + bounds.origin.x, y: origin.y + bounds.origin.y, width: bounds.size.width, height: bounds.size.height)
    }
}

// MARK: - Glyph infos

/// A glyph info: the glyph that stands for its base string where an
/// attributed string gives it as kCTGlyphInfoAttributeName, which the
/// engine's lines draw.
@ObjCClass("__NSCFGlyphInfo")
final class CTGlyphInfo: NSObject {
    var glyph: UInt16 = 0
    var name: NSObject?
    var baseString = ""
    var characterIdentifier: UInt16 = 0
    var collection: UInt16 = 0

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("_cfTypeID") func cfTypeID() -> UInt { CTGlyphInfoGetTypeID() }
    @ObjCMethod("copyWithZone:") func copy(zone: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer { ObjCRuntime.retain(objcObject)! }

    static func info(_ object: UnsafeMutableRawPointer?) -> CTGlyphInfo? {
        object.flatMap { NSObject(objCArgument: $0).as(CTGlyphInfo.self) }
    }

    static func make(glyph: UInt16, baseString: UnsafeMutableRawPointer?) -> CTGlyphInfo {
        let info = CTGlyphInfo()
        info.glyph = glyph
        info.baseString = baseString.map { String(objCArgument: $0) } ?? ""
        return info
    }

    /// The glyph a name gives in the font: only names of characters, such as
    /// "uni0041", "u1F600" and "A", as Perry reads no glyph names from fonts.
    static func glyphNamed(_ name: String, in font: UIFont?) -> UInt16 {
        var scalar: UInt32?
        if name.hasPrefix("uni"), name.count == 7 {
            scalar = UInt32(name.dropFirst(3), radix: 16)
        } else if name.hasPrefix("u"), (5...7).contains(name.count) {
            scalar = UInt32(name.dropFirst(), radix: 16)
        } else if name.unicodeScalars.count == 1 {
            scalar = name.unicodeScalars.first?.value
        }
        guard let scalar, let font, let face = CTFonts.face(font), let lookup = CTFonts.glyphForCharacter else { return 0 }
        return lookup(face, scalar)
    }
}

@c(_CTGlyphInfoCreateWithGlyph)
public func CTGlyphInfoCreateWithGlyph(_ glyph: UInt16, _ font: UnsafeMutableRawPointer?, _ baseString: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    CTGlyphInfo.make(glyph: glyph, baseString: baseString).objCOwnedReturnValue()
}

/// NULL for a name the font has no glyph for, as on Darwin.
@c(_CTGlyphInfoCreateWithGlyphName)
public func CTGlyphInfoCreateWithGlyphName(_ glyphName: UnsafeMutableRawPointer?, _ font: UnsafeMutableRawPointer?,
                                           _ baseString: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let glyphName else { return nil }
    let glyph = CTGlyphInfo.glyphNamed(String(objCArgument: glyphName), in: CTFonts.font(font))
    guard glyph != 0 else { return nil }
    let info = CTGlyphInfo.make(glyph: glyph, baseString: baseString)
    info.name = NSObject(glyphName)
    return info.objCOwnedReturnValue()
}

/// A character identifier is a glyph in kCTCharacterCollectionIdentityMapping
/// (0); in Adobe's collections, which Perry has no tables for, it has none.
@c(_CTGlyphInfoCreateWithCharacterIdentifier)
public func CTGlyphInfoCreateWithCharacterIdentifier(_ cid: UInt16, _ collection: UInt16,
                                                     _ baseString: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    let info = CTGlyphInfo.make(glyph: collection == 0 ? cid : 0, baseString: baseString)
    (info.characterIdentifier, info.collection) = (cid, collection)
    return info.objCOwnedReturnValue()
}

@c(_CTGlyphInfoGetGlyph)
public func CTGlyphInfoGetGlyph(_ glyphInfo: UnsafeMutableRawPointer?) -> UInt16 { CTGlyphInfo.info(glyphInfo)?.glyph ?? 0 }

@c(_CTGlyphInfoGetGlyphName)
public func CTGlyphInfoGetGlyphName(_ glyphInfo: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? { CTGlyphInfo.info(glyphInfo)?.name?.objcObject }

@c(_CTGlyphInfoGetCharacterIdentifier)
public func CTGlyphInfoGetCharacterIdentifier(_ glyphInfo: UnsafeMutableRawPointer?) -> UInt16 {
    CTGlyphInfo.info(glyphInfo)?.characterIdentifier ?? 0
}

@c(_CTGlyphInfoGetCharacterCollection)
public func CTGlyphInfoGetCharacterCollection(_ glyphInfo: UnsafeMutableRawPointer?) -> UInt16 { CTGlyphInfo.info(glyphInfo)?.collection ?? 0 }
