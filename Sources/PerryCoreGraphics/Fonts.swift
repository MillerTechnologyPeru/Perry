import CPerryGeometry
import CoreGraphicsPrivate
import struct Foundation.Data
import CFontConfig
import CCairo
import CFreeType
import Cairo
import Glibc
import PerryObjCInterop
import SilicaCairo

// CGFont: a font face, by name through FontConfig or from a font file's
// data, loaded by FreeType through Cairo's scaled fonts, as Silica's fonts
// are. Apps that lay text out themselves read its metrics, in font units,
// and its tables, and draw its glyphs by index.

final class FontState {
    let font: CairoFontHandle
    /// The file a font made from data was written to, removed with it
    /// unless the font was registered.
    let file: String?
    /// Whether CTFontManagerRegisterGraphicsFont registered it: its file
    /// stays, for FontConfig to find by name.
    var registered = false
    /// The font this is a copy of, whose file it uses.
    var original: NSObject?

    init(font: CairoFontHandle, file: String? = nil) {
        self.font = font
        self.file = file
    }

    deinit {
        if let file, !registered { unlink(file) }
    }

    var scaled: Cairo.ScaledFont { font.scaledFont }

    /// Its PostScript name: a variable font's says where on its axes it is.
    private(set) lazy var postScriptName: String = {
        if let file = font.file, let variable = FontFiles.variableFont(file.path, file.index & 0xFFFF) {
            return variable.name(at: Dictionary(axes().map { ($0.tag, $0.value) }) { first, _ in first })
        }
        return scaled.postScriptName ?? scaled.fullName
    }()

    /// The face of a file it is; nil without one.
    var face: FontFiles.Face? {
        font.file.map { file in
            FontFiles.Face(name: postScriptName, family: font.familyName, style: "", fullName: scaled.fullName, path: file.path,
                           index: file.index & 0xFFFF, variations: Dictionary(axes().map { ($0.tag, $0.value) }) { first, _ in first })
        }
    }

    /// How far above and below the baseline lines reach, and what goes
    /// between them, as the font's horizontal header gives them. Cairo's
    /// ascent is its tallest glyph's.
    private(set) lazy var lineMetrics: (ascent: Int32, descent: Int32, leading: Int32) = scaled.withUnsafePointer { scaledFont in
        guard let face = cairo_ft_scaled_font_lock_face(scaledFont) else { return (0, 0, 0) }
        defer { cairo_ft_scaled_font_unlock_face(scaledFont) }
        let (ascent, descent) = (Int32(face.pointee.ascender), Int32(face.pointee.descender))
        return (ascent, descent, max(0, Int32(face.pointee.height) - ascent + descent))
    }

    // FreeType leaves units_per_EM at zero for bitmap-only faces, even
    // when their OpenType advances are in the design units of 'head'.
    var unitsPerEm: Int {
        let units = scaled.unitsPerEm
        guard units == 0, let head = table(0x68656164), head.count >= 20 else { return units }
        return Int(head[18]) << 8 | Int(head[19])
    }

    /// FT_LOAD_NO_SCALE skips embedded bitmaps. Measure the active strike
    /// in 26.6 pixels and convert its bearings and size back to font units.
    func bitmapBounds(_ glyphs: UnsafeBufferPointer<UInt16>, _ boxes: UnsafeMutablePointer<CGRect>) -> Bool {
        let em = unitsPerEm
        guard em > 0 else { return false }
        return scaled.withUnsafePointer { scaledFont in
            guard let face = cairo_ft_scaled_font_lock_face(scaledFont) else { return false }
            defer { cairo_ft_scaled_font_unlock_face(scaledFont) }
            guard let size = face.pointee.size?.pointee.metrics, size.x_ppem > 0, size.y_ppem > 0 else { return false }
            let x = CGFloat(em) / (64 * CGFloat(size.x_ppem))
            let y = CGFloat(em) / (64 * CGFloat(size.y_ppem))
            for (index, glyph) in glyphs.enumerated() {
                guard FT_Load_Glyph(face, FT_UInt(glyph), Int32(FT_LOAD_BITMAP_METRICS_ONLY | FT_LOAD_COLOR)) == 0 else { return false }
                let m = face.pointee.glyph.pointee.metrics
                boxes[index] = CGRect(x: CGFloat(m.horiBearingX) * x, y: CGFloat(m.horiBearingY - m.height) * y,
                                      width: CGFloat(m.width) * x, height: CGFloat(m.height) * y)
            }
            return true
        }
    }

    /// The font file's bytes, read once.
    private(set) lazy var bytes: [UInt8]? = {
        guard let path = font.file?.path, let data = NSData.make(contentsOfFile: path) else { return nil }
        return data.array
    }()

    /// One of the font file's tables, from its table directory (a
    /// collection's, for the face's index in it); nil without it.
    func table(_ tag: UInt32) -> [UInt8]? {
        guard let bytes else { return nil }
        func word(_ offset: Int) -> Int? {
            guard offset >= 0, offset + 4 <= bytes.count else { return nil }
            return Int(bytes[offset]) << 24 | Int(bytes[offset + 1]) << 16 | Int(bytes[offset + 2]) << 8 | Int(bytes[offset + 3])
        }
        var directory = 0
        // 'ttcf': a collection, whose header lists each face's directory.
        if word(0) == 0x7474_6366 {
            guard let offset = word(12 + 4 * ((font.file?.index ?? 0) & 0xFFFF)) else { return nil }
            directory = offset
        }
        guard directory + 6 <= bytes.count else { return nil }
        let count = Int(bytes[directory + 4]) << 8 | Int(bytes[directory + 5])
        for index in 0..<count {
            let record = directory + 12 + index * 16
            guard let name = word(record), let offset = word(record + 8), let length = word(record + 12) else { return nil }
            if UInt32(name) == tag {
                guard offset + length <= bytes.count else { return nil }
                return Array(bytes[offset..<offset + length])
            }
        }
        return nil
    }
}

@ObjCClass("CGFont")
public final class CGFontObject: NSObject {
    static let states = StateTable<FontState>()

    @ObjCMethod("dealloc")
    func dealloc() {
        CGFontObject.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: CGFontObject.objCClass.pointer)
    }

    @ObjCMethod("_cfTypeID") func cfTypeID() -> UInt { TypeIDs.font }
}

enum Fonts {
    static func make(_ state: FontState) -> Ref { makeObject(CGFontObject.objCClass, CGFontObject.states, state) }
    static func state(_ font: Ref?) -> FontState? { CGFontObject.states[font] }

    static func rect(_ x: Int, _ y: Int, _ width: Int, _ height: Int) -> CGRect {
        CGRect(origin: CGPoint(x: CGFloat(x), y: CGFloat(y)), size: CGSize(width: CGFloat(width), height: CGFloat(height)))
    }

    /// The font FontConfig has for a name, matched once: text is drawn by
    /// selecting its font by name each time (CGContextSelectFont), and a
    /// match goes through every font FontConfig knows, which takes a G4 most
    /// of a frame. nil when there is none by the name. A font added since
    /// may match a name differently, so adding one empties this.
    static func named(_ name: String) -> CairoFontHandle? {
        if let known = lock.withLock({ handles[name] }) { return known }
        let font = find(name)
        lock.withLock { handles[name] = .some(font) }
        return font
    }

    /// FontConfig finds a font for most names, and Core Text's names say
    /// exactly which face they mean: a font's own name is its face's.
    private static func find(_ name: String) -> CairoFontHandle? {
        // A name pattern can resolve differently in Cairo and FontConfig.
        // The reported file may match while the scaled face belongs to a
        // different font. Load the same face whose tables Core Text reads.
        if let face = FontFiles.face(named: name),
           let font = CairoFontHandle(file: face.path, index: face.index, variations: face.variations) {
            // A file-only pattern disables embedded bitmaps in Cairo.
            // Use FontConfig's rendering options for a bitmap-only font
            // only if the scaled face itself matches the selected face.
            if font.scaledFont.unitsPerEm == 0,
               let configured = CairoFontHandle(name: face.family),
               configured.file?.path == face.path, configured.file?.index == face.index,
               configured.scaledFont.postScriptName == face.name {
                return configured
            }
            return font
        }
        return CairoFontHandle(named: name)
    }

    static func forgetNames() { lock.withLock { handles.removeAll() } }

    private static let lock = Lock()
    nonisolated(unsafe) private static var handles: [String: CairoFontHandle?] = [:]

    /// Where fonts made from data are written for FreeType to open.
    static var directory: String {
        getenv("PERRY_TMP").map { String(cString: $0) } ?? "/tmp"
    }

    /// Adds the user's own fonts (~/.local/share/fonts and ~/.fonts) to the
    /// ones FontConfig chooses from. It looks for them in HOME, which the
    /// loader sets to the app's container, so they are found from the home
    /// directory the system has for the user.
    static func addUserFonts() {
        guard let user = getpwuid(getuid()), let directory = user.pointee.pw_dir else { return }
        let home = String(cString: directory)
        for fonts in [home + "/.local/share/fonts", home + "/.fonts"] where access(fonts, F_OK) == 0 {
            FontFiles.add(fonts, isDirectory: true)
        }
    }
}

@c(_CGFontGetTypeID) public func CGFontGetTypeID() -> UInt { TypeIDs.font }

/// For the other libraries that add fonts to FontConfig's (Carbon's
/// activation): names may match other fonts now.
@c(perry_cgfont_forget_names)
public func perryCGFontForgetNames() { Fonts.forgetNames() }

/// Adds a font made from data to the fonts FontConfig chooses from, so text
/// drawn in its name uses it: CTFontManagerRegisterGraphicsFont, which
/// UIKit's CoreText calls this for. A font made from a name is already
/// among them.
@c(_perry_cgfont_register)
public func perryCGFontRegister(_ font: Ref?) -> Bool {
    guard let state = Fonts.state(font) else { return false }
    guard let file = state.file else { return true }
    state.registered = true
    _ = FontFiles.setRegistered(file, true)
    return true
}

/// Takes a font perry_cgfont_register added away again; false if it wasn't.
/// Its file stays, as fonts made by its name may still be drawn.
@c(_perry_cgfont_unregister)
public func perryCGFontUnregister(_ font: Ref?) -> Bool {
    guard let file = Fonts.state(font)?.file else { return false }
    return FontFiles.setRegistered(file, false) == 0
}

/// A font by its PostScript or full name; nil when there is none by it.
@c(_CGFontCreateWithFontName)
public func CGFontCreateWithFontName(_ name: Ref?) -> Ref? {
    guard let name, let font = Fonts.named(String(objCArgument: name)) else { return nil }
    return Fonts.make(FontState(font: font))
}

/// On Mac OS X the platform font is a pointer to an ATSFontRef.
@c(_CGFontCreateWithPlatformFont)
public func CGFontCreateWithPlatformFont(_ platformFont: UnsafePointer<UInt32>?) -> Ref? {
    typealias FontName = @convention(c) (UInt32, UnsafeMutablePointer<CChar>, Int) -> Bool
    let carbon = "/System/Library/Frameworks/Carbon.framework/Carbon"
    guard let platformFont,
          let symbol = carbon.withCString({ providerSymbolLookup?($0, "perry_ats_font_postscript_name") }) else { return nil }
    var name = [CChar](repeating: 0, count: 256)
    guard unsafeBitCast(symbol, to: FontName.self)(platformFont.pointee, &name, name.count),
          let font = Fonts.named(String(cString: name)) else { return nil }
    return Fonts.make(FontState(font: font))
}

/// A font from a font file's bytes (TrueType, OpenType), written out for
/// FreeType to open; nil when they are not a font.
@c(_CGFontCreateWithDataProvider)
public func CGFontCreateWithDataProvider(_ provider: Ref?) -> Ref? {
    guard let bytes = DataProviders.bytes(provider), !bytes.isEmpty else { return nil }
    guard let path = FontFiles.write(bytes) else { return nil }
    guard let font = CairoFontHandle(file: path) else {
        unlink(path)
        return nil
    }
    return Fonts.make(FontState(font: font, file: path))
}

@c(_CGFontRetain) public func CGFontRetain(_ font: Ref?) -> Ref? { ObjCRuntime.retain(font) }
@c(_CGFontRelease) public func CGFontRelease(_ font: Ref?) { ObjCRuntime.release(font) }

@c(_CGFontCopyFullName)
public func CGFontCopyFullName(_ font: Ref?) -> Ref? { Fonts.state(font).flatMap { $0.scaled.fullName.objCOwnedReturnValue() } }

@c(_CGFontCopyPostScriptName)
public func CGFontCopyPostScriptName(_ font: Ref?) -> Ref? {
    Fonts.state(font)?.postScriptName.objCOwnedReturnValue()
}

// Metrics, in the font's units.

@c(_CGFontGetUnitsPerEm) public func CGFontGetUnitsPerEm(_ font: Ref?) -> Int32 { Int32(Fonts.state(font)?.unitsPerEm ?? 0) }
@c(_CGFontGetAscent) public func CGFontGetAscent(_ font: Ref?) -> Int32 { Fonts.state(font)?.lineMetrics.ascent ?? 0 }
@c(_CGFontGetDescent) public func CGFontGetDescent(_ font: Ref?) -> Int32 { Fonts.state(font)?.lineMetrics.descent ?? 0 }
@c(_CGFontGetLeading) public func CGFontGetLeading(_ font: Ref?) -> Int32 { Fonts.state(font)?.lineMetrics.leading ?? 0 }
@c(_CGFontGetCapHeight) public func CGFontGetCapHeight(_ font: Ref?) -> Int32 { Int32(Fonts.state(font)?.scaled.capHeight ?? 0) }
@c(_CGFontGetXHeight) public func CGFontGetXHeight(_ font: Ref?) -> Int32 { Int32(Fonts.state(font)?.scaled.xHeight ?? 0) }
@c(_CGFontGetNumberOfGlyphs) public func CGFontGetNumberOfGlyphs(_ font: Ref?) -> Int { Fonts.state(font)?.scaled.glyphCount ?? 0 }

@DarwinC("_CGFontGetFontBBox")
public func CGFontGetFontBBox(_ font: Ref?) -> CGRect {
    guard let box = Fonts.state(font)?.scaled.fontBBox else { return Fonts.rect(0, 0, 0, 0) }
    return Fonts.rect(box.x, box.y, box.width, box.height)
}

/// CoreGraphics returns the four-byte tags as pointer-sized values in
/// a CFArray without object callbacks. Clients cast each value to UInt32.
@c(_CGFontCopyTableTags)
public func CGFontCopyTableTags(_ font: Ref?) -> Ref? {
    guard let tags = Fonts.state(font)?.tags(),
          let symbol = providerSymbolLookup?("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation", "_CFArrayCreate") else { return nil }
    typealias Create = @convention(c) (UnsafeRawPointer?, UnsafePointer<UnsafeRawPointer?>?, Int, UnsafeRawPointer?) -> Ref?
    let values = tags.map { UnsafeRawPointer(bitPattern: UInt($0)) }
    return unsafeBitCast(symbol, to: Create.self)(nil, values, values.count, nil)
}

/// One of the font file's tables ('cmap', 'head'…), as data; nil without it.
@c(_CGFontCopyTableForTag)
public func CGFontCopyTableForTag(_ font: Ref?, _ tag: UInt32) -> Ref? {
    guard let table = Fonts.state(font)?.table(tag) else { return nil }
    return NSData.of(table).objCOwnedReturnValue()
}

/// Held while Cairo draws or measures glyphs: its glyph caches fail when
/// several threads do at once, as Chromium's raster threads do.
let glyphLock = Lock()

/// The glyphs' bounding boxes, in the font's units.
@c(_CGFontGetGlyphBBoxes)
public func CGFontGetGlyphBBoxes(_ font: Ref?, _ glyphs: UnsafePointer<UInt16>?, _ count: Int, _ boxes: UnsafeMutablePointer<CGRect>?) -> Bool {
    guard let state = Fonts.state(font), let glyphs, let boxes, count >= 0 else { return false }
    return glyphLock.withLock {
        let buffer = UnsafeBufferPointer(start: glyphs, count: count)
        if state.scaled.unitsPerEm == 0 { return state.bitmapBounds(buffer, boxes) }
        let found = state.scaled.boundingBoxes(for: Array(buffer))
        guard found.count == count else { return false }
        for (index, box) in found.enumerated() { boxes[index] = Fonts.rect(box.x, box.y, box.width, box.height) }
        return true
    }
}

/// The glyphs' advances, in the font's units.
@c(_CGFontGetGlyphAdvances)
public func CGFontGetGlyphAdvances(_ font: Ref?, _ glyphs: UnsafePointer<UInt16>?, _ count: Int, _ advances: UnsafeMutablePointer<Int32>?) -> Bool {
    guard let state = Fonts.state(font), let glyphs, let advances, count >= 0 else { return false }
    let found = glyphLock.withLock { state.scaled.advances(for: Array(UnsafeBufferPointer(start: glyphs, count: count))) }
    guard found.count == count else { return false }
    for (index, advance) in found.enumerated() { advances[index] = Int32(advance) }
    return true
}

// MARK: - Characters and outlines, for CoreText

/// The glyph of a Unicode scalar in the font's character map; 0 without one.
@c(_perry_cgfont_glyph_for_character)
public func perryCGFontGlyphForCharacter(_ font: Ref?, _ character: UInt32) -> UInt16 {
    guard let state = Fonts.state(font) else { return 0 }
    return glyphLock.withLock { UInt16(truncatingIfNeeded: state.scaled[UInt(character)]) }
}

@c(_CGFontGetGlyphsForUnichars)
public func CGFontGetGlyphsForUnichars(_ font: Ref?, _ characters: UnsafePointer<UInt16>?,
                                        _ glyphs: UnsafeMutablePointer<UInt16>?, _ count: Int) -> Bool {
    guard let characters, let glyphs, count > 0 else { return false }
    var allFound = true
    var index = 0
    while index < count {
        var scalar = UInt32(characters[index])
        let isPair = (0xD800..<0xDC00).contains(scalar) && index + 1 < count &&
            (0xDC00..<0xE000).contains(characters[index + 1])
        if isPair { scalar = 0x10000 + ((scalar - 0xD800) << 10) + (UInt32(characters[index + 1]) - 0xDC00) }
        let glyph = perryCGFontGlyphForCharacter(font, scalar)
        glyphs[index] = glyph
        if glyph == 0 { allFound = false }
        if isPair { glyphs[index + 1] = 0 }
        index += isPair ? 2 : 1
    }
    return allFound
}

@c(_CGFontGetGlyphsForUnicodes)
public func CGFontGetGlyphsForUnicodes(_ font: Ref?, _ characters: UnsafePointer<UInt16>?,
                                        _ glyphs: UnsafeMutablePointer<UInt16>?, _ count: Int) -> Bool {
    CGFontGetGlyphsForUnichars(font, characters, glyphs, count)
}

/// The glyph of a PostScript glyph name ("A", "uni4E2D"), from the face's
/// post or CFF names; 0 without one.
@c(_CGFontGetGlyphWithGlyphName)
public func CGFontGetGlyphWithGlyphName(_ font: Ref?, _ name: Ref?) -> UInt16 {
    guard let state = Fonts.state(font), let name else { return 0 }
    let glyphName = String(objCArgument: name)
    return state.scaled.withUnsafePointer { scaledFont in
        guard let face = cairo_ft_scaled_font_lock_face(scaledFont) else { return 0 }
        defer { cairo_ft_scaled_font_unlock_face(scaledFont) }
        return UInt16(truncatingIfNeeded: glyphName.withCString { FT_Get_Name_Index(face, $0) })
    }
}

/// A glyph's PostScript name (+1); nil for one past the font's last.
@c(_CGFontCopyGlyphNameForGlyph)
public func CGFontCopyGlyphNameForGlyph(_ font: Ref?, _ glyph: UInt16) -> Ref? {
    guard let state = Fonts.state(font), Int(glyph) < state.scaled.glyphCount else { return nil }
    let name: String? = state.scaled.withUnsafePointer { scaledFont in
        guard let face = cairo_ft_scaled_font_lock_face(scaledFont) else { return nil }
        defer { cairo_ft_scaled_font_unlock_face(scaledFont) }
        var buffer = [CChar](repeating: 0, count: 128)
        guard FT_Get_Glyph_Name(face, FT_UInt(glyph), &buffer, FT_UInt(buffer.count)) == 0, buffer[0] != 0 else { return nil }
        return String(cString: buffer)
    }
    return name?.objCOwnedReturnValue()
}

/// A glyph's outline, in the font's units times `scale`, y up, through the
/// transform: CTFontCreatePathForGlyph. nil for a glyph without one.
@c(_perry_cgfont_create_path_for_glyph)
public func perryCGFontCreatePathForGlyph(_ font: Ref?, _ glyph: UInt16, _ scale: CGFloat,
                                          _ transform: UnsafePointer<CPerryGeometry.CGAffineTransform>?) -> Ref? {
    guard let state = Fonts.state(font) else { return nil }
    let commands: [PathCommand]? = state.scaled.withUnsafePointer { scaledFont in
        guard let face = cairo_ft_scaled_font_lock_face(scaledFont) else { return nil }
        defer { cairo_ft_scaled_font_unlock_face(scaledFont) }
        guard FT_Load_Glyph(face, FT_UInt(glyph), Int32(FT_LOAD_NO_SCALE)) == 0,
              face.pointee.glyph.pointee.format == FT_GLYPH_FORMAT_OUTLINE else { return nil }
        return Fonts.decompose(face.pointee.glyph.pointee.outline, scale: Double(scale))
    }
    guard let commands else { return nil }
    let path = Paths.make()
    Paths.append(path, transform, commands)
    return path
}

/// A glyph's outline for a font of size 1, through the text transform, as a
/// path the caller releases. cairo's Quartz fonts, Firefox's among them, look
/// this up by name, and make no font without it.
@c(_CGFontGetGlyphPath)
public func CGFontGetGlyphPath(_ font: Ref?, _ transform: UnsafePointer<CPerryGeometry.CGAffineTransform>?, _ unused: Int32,
                               _ glyph: UInt16) -> Ref? {
    let em = CGFontGetUnitsPerEm(font)
    guard em > 0 else { return nil }
    return perryCGFontCreatePathForGlyph(font, glyph, 1 / CGFloat(em), transform)
}

extension Fonts {
    /// An outline's contours as path commands, as FT_Outline_Decompose
    /// walks them: on-curve points, quadratic (conic) control points with
    /// implied on-curve midpoints between two in a row, and cubic pairs.
    static func decompose(_ outline: FT_Outline, scale: Double) -> [PathCommand] {
        var commands: [PathCommand] = []
        guard let points = outline.points, let tags = outline.tags, let contours = outline.contours else { return [] }
        func point(_ i: Int) -> (Double, Double) { (Double(points[i].x) * scale, Double(points[i].y) * scale) }
        func kind(_ i: Int) -> UInt8 { UInt8(truncatingIfNeeded: tags[i]) & 3 }   // 1 on, 0 conic, 2 cubic
        var first = 0
        for c in 0..<Int(outline.n_contours) {
            let last = Int(contours[c])
            defer { first = last + 1 }
            guard last >= first else { continue }
            var start = point(first), index = first
            if kind(first) == 0 {
                // Starts off the curve: from the last point if it is on, else their midpoint.
                if kind(last) == 1 { start = point(last) } else {
                    let l = point(last)
                    start = ((start.0 + l.0) / 2, (start.1 + l.1) / 2)
                }
                index -= 1
            }
            commands.append(.move(start.0, start.1))
            var i = index + 1
            var pending: (Double, Double)?
            while i <= last {
                let p = point(i)
                switch kind(i) {
                case 1:
                    if let control = pending { commands.append(.quad(control.0, control.1, p.0, p.1)); pending = nil }
                    else { commands.append(.line(p.0, p.1)) }
                    i += 1
                case 0:
                    if let control = pending {
                        let mid = ((control.0 + p.0) / 2, (control.1 + p.1) / 2)
                        commands.append(.quad(control.0, control.1, mid.0, mid.1))
                    }
                    pending = p
                    i += 1
                default:
                    // Two cubic controls, then an on-curve point (the start, past the end).
                    let second = i + 1 <= last ? point(i + 1) : start
                    let end = i + 2 <= last ? point(i + 2) : start
                    commands.append(.curve(p.0, p.1, second.0, second.1, end.0, end.1))
                    i += 3
                }
            }
            if let control = pending { commands.append(.quad(control.0, control.1, start.0, start.1)) }
            commands.append(.close)
        }
        return commands
    }
}

// MARK: - Drawing glyphs

@c(_CGContextSetFont)
public func CGContextSetFont(_ context: Ref?, _ font: Ref?) {
    guard let state = Fonts.state(font) else { return }
    Contexts.canvas(context)?.setFont(state.font)
    Contexts.canvas(context)?.holdFont(font)
}

/// Private: the font the context draws glyphs with, not retained for the
/// caller. Xcode 2's editor gutter maps its line numbers' digits with it.
@c(_CGContextGetFont)
public func CGContextGetFont(_ context: Ref?) -> Ref? { Contexts.canvas(context)?.currentFont }

/// Glyphs by index from the text position, each after the last's advance.
@c(_CGContextShowGlyphs)
public func CGContextShowGlyphs(_ context: Ref?, _ glyphs: UnsafePointer<UInt16>?, _ count: Int) {
    guard let glyphs, count > 0 else { return }
    let indexes = Array(UnsafeBufferPointer(start: glyphs, count: count))
    Contexts.paint(context) { $0.showGlyphs(indexes) }
}

@DarwinC("_CGContextShowGlyphsAtPoint")
public func CGContextShowGlyphsAtPoint(_ context: Ref?, _ x: CGFloat, _ y: CGFloat, _ glyphs: UnsafePointer<UInt16>?, _ count: Int) {
    CGContextSetTextPosition(context, x, y)
    CGContextShowGlyphs(context, glyphs, count)
}

/// Draws glyphs using caller-provided advances and moves the text position
/// to the end of the run.
@c(_CGContextShowGlyphsWithAdvances)
public func CGContextShowGlyphsWithAdvances(_ context: Ref?, _ glyphs: UnsafePointer<UInt16>?,
                                           _ advances: UnsafePointer<CGSize>?, _ count: Int) {
    guard let glyphs, let advances, count > 0 else { return }
    let indexes = Array(UnsafeBufferPointer(start: glyphs, count: count))
    let steps = (0..<count).map { (Double(advances[$0].width), Double(advances[$0].height)) }
    Contexts.paint(context) { $0.showGlyphs(indexes, advancingBy: steps) }
}

/// Private: as CGContextShowGlyphsWithAdvances, the advances in device
/// space.
@c(_CGContextShowGlyphsWithDeviceAdvances)
public func CGContextShowGlyphsWithDeviceAdvances(_ context: Ref?, _ glyphs: UnsafePointer<UInt16>?,
                                                 _ advances: UnsafePointer<CGSize>?, _ count: Int) {
    guard let advances, count > 0 else { return }
    let converted = (0..<count).map { CGContextConvertSizeToUserSpace(context, advances[$0]) }
    converted.withUnsafeBufferPointer { CGContextShowGlyphsWithAdvances(context, glyphs, $0.baseAddress, count) }
}

/// Glyphs by index, each at its own position in text space.
@c(_CGContextShowGlyphsAtPositions)
public func CGContextShowGlyphsAtPositions(_ context: Ref?, _ glyphs: UnsafePointer<UInt16>?, _ positions: UnsafePointer<CGPoint>?, _ count: Int) {
    guard let glyphs, let positions, count > 0 else { return }
    if let context, let delegate = Contexts.state(context)?.delegate {
        delegate.drawGlyphs(context, glyphs: glyphs, positions: positions, count: count)
        return
    }
    let indexes = Array(UnsafeBufferPointer(start: glyphs, count: count))
    let points = (0..<count).map { (Double(positions[$0].x), Double(positions[$0].y)) }
    Contexts.paint(context) { $0.showGlyphs(indexes, at: points) }
}

// Glyphs are placed and smoothed as Cairo does, whatever is asked.

@c(_CGContextSetAllowsFontSubpixelPositioning) public func CGContextSetAllowsFontSubpixelPositioning(_ context: Ref?, _ value: Bool) {}
@c(_CGContextSetShouldSubpixelPositionFonts) public func CGContextSetShouldSubpixelPositionFonts(_ context: Ref?, _ value: Bool) {}
@c(_CGContextSetAllowsFontSubpixelQuantization) public func CGContextSetAllowsFontSubpixelQuantization(_ context: Ref?, _ value: Bool) {}
@c(_CGContextSetShouldSubpixelQuantizeFonts) public func CGContextSetShouldSubpixelQuantizeFonts(_ context: Ref?, _ value: Bool) {}
@c(_CGContextSetAllowsFontSmoothing) public func CGContextSetAllowsFontSmoothing(_ context: Ref?, _ value: Bool) {}
@c(_CGContextSetShouldSmoothFonts) public func CGContextSetShouldSmoothFonts(_ context: Ref?, _ value: Bool) {}

// MARK: - Images from encoded data

/// Decodes PNG data with the shared CoreGraphics pixel layout.
@c(_CGImageCreateWithPNGDataProvider)
public func CGImageCreateWithPNGDataProvider(_ provider: Ref?, _ decode: UnsafePointer<CGFloat>?, _ interpolate: Bool, _ intent: Int32) -> Ref? {
    guard let bytes = DataProviders.bytes(provider), let png = PNGImage(data: Data(bytes)) else { return nil }
    let space = ColorSpaces.make(ColorSpaceState(descriptor: png.space))
    let decoded = DataProviders.make(Array(png.data))
    defer {
        ObjCRuntime.release(space)
        ObjCRuntime.release(decoded)
    }
    let layout = png.layout
    let image = createProviderImage(width: layout.width, height: layout.height, bits: layout.bitsPerComponent,
                                    pixelBits: layout.bitsPerPixel, row: layout.bytesPerRow, space: space,
                                    info: layout.bitmapInfo, provider: decoded, decode: decode, interpolate: interpolate,
                                    intent: intent)
    Images.state(image)?.typeIdentifier = "public.png"
    return image
}

/// An image from JPEG data.
@c(_CGImageCreateWithJPEGDataProvider)
public func CGImageCreateWithJPEGDataProvider(_ provider: Ref?, _ decode: UnsafePointer<CGFloat>?, _ interpolate: Bool, _ intent: Int32) -> Ref? {
    if let bytes = DataProviders.bytes(provider), let jpeg = JPEGImage(data: Data(bytes)) {
        let space = ColorSpaces.make(ColorSpaceState(descriptor: jpeg.space))
        let decoded = DataProviders.make(Array(jpeg.data))
        defer {
            ObjCRuntime.release(space)
            ObjCRuntime.release(decoded)
        }
        let layout = jpeg.layout
        let image = createProviderImage(width: layout.width, height: layout.height, bits: layout.bitsPerComponent,
                                        pixelBits: layout.bitsPerPixel, row: layout.bytesPerRow, space: space,
                                        info: layout.bitmapInfo, provider: decoded, decode: decode, interpolate: interpolate,
                                        intent: intent)
        Images.state(image)?.typeIdentifier = "public.jpeg"
        return image
    }
    // Preserve ImageIO's existing support for codecs outside the shared decoder's sample formats.
    guard let source = CGImageSourceCreateWithDataProvider(provider, nil) else { return nil }
    defer { ObjCRuntime.release(source) }
    return CGImageSourceCreateImageAtIndex(source, 0, nil)
}

/// Legacy WebKit requests transformed advances in device space. As with
/// CTFont, use the face's design metrics without screen hinting.
@c(_CGFontGetGlyphAdvancesForStyle)
public func CGFontGetGlyphAdvancesForStyle(_ font: Ref?, _ matrix: UnsafePointer<CGAffineTransform>?,
                                           _ style: UInt32, _ glyphs: UnsafePointer<UInt16>?,
                                           _ count: Int, _ advances: UnsafeMutablePointer<CGSize>?) -> Bool {
    guard let advances, count > 0 else { return count == 0 }
    let em = CGFontGetUnitsPerEm(font)
    guard em > 0 else { return false }
    var widths = [Int32](repeating: 0, count: count)
    guard CGFontGetGlyphAdvances(font, glyphs, count, &widths) else { return false }
    for i in 0..<count {
        let width = CGFloat(widths[i]) / CGFloat(em)
        advances[i] = CGSize(width: width * (matrix?.pointee.a ?? 1), height: width * (matrix?.pointee.b ?? 0))
    }
    return true
}
