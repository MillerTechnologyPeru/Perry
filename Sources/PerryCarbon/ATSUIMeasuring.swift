#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif
import CPerryCarbon
import Graphite2D
import GraphiteCore
import GraphiteText
import Synchronization

// ATSUI's fonts, glyphs and measuring: what a font is called and offers, a
// glyph's metrics and outline, and a layout's bounds, carets, cursor stops,
// line breaks, glyph bounds and highlighting, and styles flattened. The
// answers are Graphite's (ATSUTypesetter, FontNames, SfntGlyphs,
// ATSUStyledText), which follow Mac OS X 10.5.8, from the fonts' own tables
// through FreeType's faces. Here they are given C's shapes: Fixed numbers,
// ATSUI's structures #pragma pack(2), sizes of a pointer and an unsigned
// long being the program's.

private let noErr: Int32 = 0
private let paramErr: Int32 = -50
private let wordSize = MemoryLayout<UInt>.size

private func fixed(_ value: Double) -> Int32 { Int32(clamping: Int((value * 65536).rounded())) }
private func double(_ value: Int32) -> Double { Double(value) / 65536 }

private func put<Value>(_ value: Value, _ pointer: UnsafeMutablePointer<Value>?) {
    pointer?.pointee = value
}

/// Copies bytes into a buffer of `capacity`, as much as fits.
private func copy(_ bytes: [UInt8], into buffer: UnsafeMutableRawPointer?, capacity: Int) {
    guard let buffer, capacity > 0, !bytes.isEmpty else { return }
    bytes.withUnsafeBytes { buffer.copyMemory(from: $0.baseAddress!, byteCount: min(capacity, $0.count)) }
}

// MARK: - Fonts' faces

/// The face of an ATSUFontID, an FMFont here; nil for one that is none.
func atsuFace(_ font: UInt32) -> (any FontFace)? {
    guard atsuIsFont(font), font >= 0x4600_0000, font - 0x4600_0000 < 0x4000 else { return nil }
    let family = Int16(0x4000 + Int(font - 0x4600_0000))
    return fontRegistry(family: family).face(family: family)
}

private let typesetterFonts = Mutex<[UInt64: ATSUTypesetter.Font]>([:])

/// A font at a size, its tables read once.
private func typesetterFont(_ font: UInt32, size: Int32) -> ATSUTypesetter.Font? {
    let key = UInt64(font) << 32 | UInt64(UInt32(bitPattern: size))
    if let found = typesetterFonts.withLock({ $0[key] }) { return found }
    guard let face = atsuFace(font) ?? atsuFace(atsuDefaultFont()) else { return nil }
    let made = ATSUTypesetter.Font(face: face, size: max(1, double(size)))
    typesetterFonts.withLock { $0[key] = made }
    return made
}

private func styleFont(_ style: GraphiteText.ATSUStyle) -> (font: UInt32, size: Int32) {
    let font = style.attributes[GraphiteText.ATSUStyle.Tag.font].map { bytes in bytes.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) } }
    let size = style.attributes[GraphiteText.ATSUStyle.Tag.size].map { bytes in bytes.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) } }
    return (font ?? atsuDefaultFont(), size ?? 13 << 16)
}

private func names(_ font: UInt32) -> FontNames? {
    guard atsuIsFont(font) else { return nil }
    let tag = FourCharCode("name").rawValue
    var length = 0
    guard FMGetFontTable(font, tag, 0, 0, nil, &length) == noErr, length > 0 else {
        return FontNames(table: [])
    }
    // Read the font's name table directly. ATSU font enumeration can visit
    // several faces in one collection without needing their outlines.
    var table = [UInt8](repeating: 0, count: length)
    let status = table.withUnsafeMutableBytes { FMGetFontTable(font, tag, 0, $0.count, $0.baseAddress, nil) }
    return FontNames(table: status == noErr ? table : [])
}

/// A font's full name, Macintosh platform, as a stream names it.
private func fullName(_ font: UInt32) -> [UInt8]? {
    names(font)?.find(code: 4, platform: 1)?.record.bytes ?? names(font)?.find(code: 4)?.record.text.utf8.map { $0 }
}

/// The font with a name: one of the installed fonts whose family starts
/// the name, or the font the name finds.
private func findFont(_ name: [UInt8], code: UInt32, platform: UInt32, script: UInt32, language: UInt32) -> UInt32? {
    let text = String(decoding: name, as: UTF8.self).lowercased()
    let squeezed = text.filter { $0 != " " }
    func matches(_ font: UInt32) -> Bool {
        font != 0 && (names(font)?.contains(name, code: code, platform: platform, script: script, language: language) ?? false)
    }
    for (family, reference) in atsuInstalledFonts() {
        let lowered = family.lowercased()
        guard text.hasPrefix(lowered) || squeezed.hasPrefix(lowered.filter { $0 != " " }) else { continue }
        let font = reference()
        if matches(font) { return font }
    }
    let number = String(decoding: name, as: UTF8.self).withCString { carbon_family_number($0) }
    let own = number == 0 ? 0 : carbon_family_font(number)
    if matches(own) { return own }
    return standIn(String(decoding: name, as: UTF8.self))
}

/// The font that stands in for a name no installed font has, as GetFNum's
/// classic families do (Helvetica is drawn in the family most like it):
/// the family's, in the style its last words name.
private func standIn(_ name: String) -> UInt32? {
    let styles: [String: Int16] = ["bold": 1, "italic": 2, "oblique": 2, "underline": 4, "outline": 8, "shadow": 16,
                                   "condensed": 32, "extended": 64, "regular": 0, "plain": 0, "roman": 0]
    var words = name.split(separator: " ").map(String.init)
    var style: Int16 = 0
    while words.count > 1, let found = styles[words.last!.lowercased()] {
        style |= found
        words.removeLast()
    }
    guard let family = installed.number(of: words.joined(separator: " ")) else { return nil }
    var font: UInt32 = 0
    return carbon_family_instance_font(family, style, &font, nil) && font != 0 ? font : nil
}

// MARK: - Layouts set

private struct Typeset {
    let layout: GraphiteText.ATSUTextLayout<UInt>
    let typesetter: ATSUTypesetter
    var text: GraphiteText.ATSUTextLayout<UInt>.Text { layout.text! }
}

/// The program's characters a layout is of, all `total` of them.
private func characters(_ text: GraphiteText.ATSUTextLayout<UInt>.Text) -> [UInt16] {
    var base = UnsafeRawPointer(bitPattern: text.address)
    if text.isHandle { base = base?.load(as: UnsafeRawPointer?.self) }
    guard let base, text.total > 0 else { return [] }
    return Array(UnsafeBufferPointer(start: base.assumingMemoryBound(to: UInt16.self), count: text.total))
}

/// A layout's text set in its runs' fonts, in lines at its soft breaks.
private func typeset(_ pointer: UnsafeMutableRawPointer?) throws(ATSUError) -> Typeset {
    guard pointer != nil else { throw .parameter }
    guard let layout = atsuLayout(pointer), let text = layout.text else { throw .invalidTextLayout }
    let runs = layout.runs.compactMap { run -> ATSUTypesetter.Run? in
        let style = run.style.flatMap { atsuStyle(key: $0) } ?? GraphiteText.ATSUStyle()
        let (font, size) = styleFont(style)
        return typesetterFont(font, size: size).map { ATSUTypesetter.Run(range: run.start ..< run.end, font: $0) }
    }
    let fallback = typesetterFont(atsuDefaultFont(), size: 13 << 16).map { [ATSUTypesetter.Run(range: text.offset ..< text.end, font: $0)] } ?? []
    let typesetter = ATSUTypesetter(characters: characters(text), range: text.offset ..< text.end, runs: runs.isEmpty ? fallback : runs,
                                    softBreaks: layout.softBreaks, tabs: layout.tabs.map { double($0.position) })
    return Typeset(layout: layout, typesetter: typesetter)
}

/// Runs a call on a layout set, its errors its status.
private func withTypeset(_ pointer: UnsafeMutableRawPointer?, _ body: (Typeset) throws(ATSUError) -> Int32) -> Int32 {
    do throws(ATSUError) { return try body(try typeset(pointer)) } catch { return error.status }
}

private func range(_ typeset: Typeset, _ offset: UInt, _ length: UInt) throws(ATSUError) -> Range<Int> {
    try typeset.typesetter.characters(offset: UInt32(truncatingIfNeeded: offset), length: UInt32(truncatingIfNeeded: length))
}

/// An offset in the text, its end included.
private func offset(_ typeset: Typeset, _ offset: UInt) throws(ATSUError) -> Int {
    let value = offset == UInt(UInt32.max) ? typeset.text.offset : Int(clamping: offset)
    guard value >= typeset.text.offset, value <= typeset.text.end else { throw .invalidTextRange }
    return value
}

private func movement(_ type: UInt16) throws(ATSUError) -> ATSUTypesetter.CursorMovement {
    guard let movement = ATSUTypesetter.CursorMovement(rawValue: type) else { throw .parameter }
    return movement
}

// MARK: - Fonts

/// OSStatus ATSUFontCount(ItemCount *): the fonts installed.
@c(_ATSUFontCount)
public func ATSUFontCount(_ count: UnsafeMutablePointer<UInt>?) -> Int32 {
    guard let count else { return paramErr }
    count.pointee = UInt(atsuInstalledFonts().count)
    return noErr
}

/// OSStatus ATSUGetFontIDs(ATSUFontID[], ItemCount, ItemCount *): as many
/// fonts as the array holds; the count is all of them.
@c(_ATSUGetFontIDs)
public func ATSUGetFontIDs(_ fonts: UnsafeMutablePointer<UInt32>?, _ capacity: UInt, _ count: UnsafeMutablePointer<UInt>?) -> Int32 {
    let installed = atsuInstalledFonts()
    if let fonts {
        for (index, font) in installed.prefix(Int(capacity)).enumerated() { fonts[index] = font.reference() }
    }
    put(UInt(installed.count), count)
    return noErr
}

/// OSStatus ATSUFindFontFromName(const void *, ByteCount, FontNameCode,
/// FontPlatformCode, FontScriptCode, FontLanguageCode, ATSUFontID *).
@c(_ATSUFindFontFromName)
public func ATSUFindFontFromName(_ name: UnsafeRawPointer?, _ length: UInt, _ code: UInt32, _ platform: UInt32, _ script: UInt32,
                                 _ language: UInt32, _ font: UnsafeMutablePointer<UInt32>?) -> Int32 {
    guard let name, let font else { return paramErr }
    let bytes = Array(UnsafeRawBufferPointer(start: name, count: Int(length)))
    guard let found = findFont(bytes, code: code, platform: platform, script: script, language: language) else {
        font.pointee = 0
        return ATSUError.invalidFont.status
    }
    font.pointee = found
    return noErr
}

/// OSStatus ATSUFONDtoFontID(short, Style, ATSUFontID *): the family's font
/// nearest the style.
@c(_ATSUFONDtoFontID)
public func ATSUFONDtoFontID(_ family: Int16, _ style: UInt8, _ font: UnsafeMutablePointer<UInt32>?) -> Int32 {
    guard let font else { return paramErr }
    font.pointee = 0
    var found: UInt32 = 0
    guard carbon_family_instance_font(family, Int16(style), &found, nil), found != 0 else { return ATSUError.invalidFont.status }
    font.pointee = found
    return noErr
}

/// OSStatus ATSUFontIDtoFOND(ATSUFontID, short *, Style *): the family a
/// font is of, and its style in it.
@c(_ATSUFontIDtoFOND)
public func ATSUFontIDtoFOND(_ font: UInt32, _ family: UnsafeMutablePointer<Int16>?, _ style: UnsafeMutablePointer<UInt8>?) -> Int32 {
    var number: Int16 = 0, intrinsic: Int16 = 0
    guard atsuIsFont(font), FMGetFontFamilyInstanceFromFont(font, &number, &intrinsic) == 0 else { return ATSUError.invalidFont.status }
    put(number, family)
    put(UInt8(truncatingIfNeeded: intrinsic), style)
    return noErr
}

private func withNames(_ font: UInt32, _ body: (FontNames) -> Int32) -> Int32 {
    guard let names = names(font) else { return ATSUError.invalidFont.status }
    return body(names)
}

private func deliver(_ record: FontNames.Record, _ capacity: UInt, _ name: UnsafeMutableRawPointer?, _ length: UnsafeMutablePointer<UInt>?) {
    copy(record.bytes, into: name, capacity: Int(capacity))
    put(UInt(record.bytes.count), length)
}

@c(_ATSUCountFontNames)
public func ATSUCountFontNames(_ font: UInt32, _ count: UnsafeMutablePointer<UInt>?) -> Int32 {
    withNames(font) { names in
        put(UInt(names.records.count), count)
        return noErr
    }
}

/// OSStatus ATSUGetIndFontName(ATSUFontID, ItemCount, ByteCount, Ptr,
/// ByteCount *, FontNameCode *, FontPlatformCode *, FontScriptCode *,
/// FontLanguageCode *).
@c(_ATSUGetIndFontName)
public func ATSUGetIndFontName(_ font: UInt32, _ index: UInt, _ capacity: UInt, _ name: UnsafeMutableRawPointer?, _ length: UnsafeMutablePointer<UInt>?,
                               _ code: UnsafeMutablePointer<UInt32>?, _ platform: UnsafeMutablePointer<UInt32>?,
                               _ script: UnsafeMutablePointer<UInt32>?, _ language: UnsafeMutablePointer<UInt32>?) -> Int32 {
    withNames(font) { names in
        guard index < UInt(names.records.count) else { return ATSUError.noFontName.status }
        let record = names.records[Int(index)]
        deliver(record, capacity, name, length)
        put(UInt32(record.code), code)
        put(UInt32(record.platform), platform)
        put(UInt32(record.script), script)
        put(UInt32(record.language), language)
        return noErr
    }
}

/// OSStatus ATSUFindFontName(ATSUFontID, FontNameCode, FontPlatformCode,
/// FontScriptCode, FontLanguageCode, ByteCount, Ptr, ByteCount *,
/// ItemCount *): the first name that matches.
@c(_ATSUFindFontName)
public func ATSUFindFontName(_ font: UInt32, _ code: UInt32, _ platform: UInt32, _ script: UInt32, _ language: UInt32, _ capacity: UInt,
                             _ name: UnsafeMutableRawPointer?, _ length: UnsafeMutablePointer<UInt>?, _ index: UnsafeMutablePointer<UInt>?) -> Int32 {
    withNames(font) { names in
        guard let found = names.find(code: code, platform: platform, script: script, language: language) else { return ATSUError.noFontName.status }
        deliver(found.record, capacity, name, length)
        put(UInt(found.index), index)
        return noErr
    }
}

// MARK: Features, tracking and variations

private func withTable<Table>(_ font: UInt32, _ tag: FourCharCode, _ make: ([UInt8]?) -> Table, _ body: (Table) -> Int32) -> Int32 {
    guard let face = atsuFace(font) else { return ATSUError.invalidFont.status }
    return body(make(face.table(tag)))
}

@c(_ATSUCountFontFeatureTypes)
public func ATSUCountFontFeatureTypes(_ font: UInt32, _ count: UnsafeMutablePointer<UInt>?) -> Int32 {
    withTable(font, "feat", FontFeatures.init(table:)) { features in
        put(UInt(features.features.count), count)
        return noErr
    }
}

@c(_ATSUGetFontFeatureTypes)
public func ATSUGetFontFeatureTypes(_ font: UInt32, _ capacity: UInt, _ types: UnsafeMutablePointer<UInt16>?, _ count: UnsafeMutablePointer<UInt>?) -> Int32 {
    withTable(font, "feat", FontFeatures.init(table:)) { features in
        if let types { for (index, feature) in features.features.prefix(Int(capacity)).enumerated() { types[index] = feature.type } }
        put(UInt(features.features.count), count)
        return noErr
    }
}

@c(_ATSUCountFontFeatureSelectors)
public func ATSUCountFontFeatureSelectors(_ font: UInt32, _ type: UInt16, _ count: UnsafeMutablePointer<UInt>?) -> Int32 {
    withTable(font, "feat", FontFeatures.init(table:)) { features in
        put(UInt(features.feature(type)?.selectors.count ?? 0), count)
        return noErr
    }
}

/// OSStatus ATSUGetFontFeatureSelectors(ATSUFontID, ATSUFontFeatureType,
/// ItemCount, ATSUFontFeatureSelector[], Boolean[], ItemCount *, Boolean *).
@c(_ATSUGetFontFeatureSelectors)
public func ATSUGetFontFeatureSelectors(_ font: UInt32, _ type: UInt16, _ capacity: UInt, _ selectors: UnsafeMutablePointer<UInt16>?,
                                        _ defaults: UnsafeMutablePointer<UInt8>?, _ count: UnsafeMutablePointer<UInt>?,
                                        _ exclusive: UnsafeMutablePointer<UInt8>?) -> Int32 {
    withTable(font, "feat", FontFeatures.init(table:)) { features in
        let feature = features.feature(type)
        for (index, selector) in (feature?.selectors ?? []).prefix(Int(capacity)).enumerated() {
            selectors?[index] = selector.selector
            defaults?[index] = selector.isDefault ? 1 : 0
        }
        put(UInt(feature?.selectors.count ?? 0), count)
        put(feature?.isExclusive == true ? 1 : 0, exclusive)
        return noErr
    }
}

@c(_ATSUGetFontFeatureNameCode)
public func ATSUGetFontFeatureNameCode(_ font: UInt32, _ type: UInt16, _ selector: UInt16, _ code: UnsafeMutablePointer<UInt32>?) -> Int32 {
    withTable(font, "feat", FontFeatures.init(table:)) { features in
        guard let found = features.nameCode(type: type, selector: selector) else { return ATSUError.notSet.status }
        put(UInt32(found), code)
        return noErr
    }
}

@c(_ATSUCountFontTracking)
public func ATSUCountFontTracking(_ font: UInt32, _ orientation: UInt16, _ count: UnsafeMutablePointer<UInt>?) -> Int32 {
    withTable(font, "trak", FontTracking.init(table:)) { tracking in
        put(UInt(tracking.settings(vertical: orientation == 1).count), count)
        return noErr
    }
}

@c(_ATSUGetIndFontTracking)
public func ATSUGetIndFontTracking(_ font: UInt32, _ orientation: UInt16, _ index: UInt, _ value: UnsafeMutablePointer<Int32>?,
                                   _ code: UnsafeMutablePointer<UInt32>?) -> Int32 {
    withTable(font, "trak", FontTracking.init(table:)) { tracking in
        let settings = tracking.settings(vertical: orientation == 1)
        guard index < UInt(settings.count) else { return ATSUError.notSet.status }
        put(settings[Int(index)].value, value)
        put(UInt32(settings[Int(index)].nameCode), code)
        return noErr
    }
}

@c(_ATSUCountFontVariations)
public func ATSUCountFontVariations(_ font: UInt32, _ count: UnsafeMutablePointer<UInt>?) -> Int32 {
    withTable(font, "fvar", FontVariations.init(table:)) { variations in
        put(UInt(variations.axes.count), count)
        return noErr
    }
}

/// OSStatus ATSUGetIndFontVariation(ATSUFontID, ItemCount,
/// ATSUFontVariationAxis *, ATSUFontVariationValue * minimum, * maximum,
/// * default).
@c(_ATSUGetIndFontVariation)
public func ATSUGetIndFontVariation(_ font: UInt32, _ index: UInt, _ axis: UnsafeMutablePointer<UInt32>?, _ minimum: UnsafeMutablePointer<Int32>?,
                                    _ maximum: UnsafeMutablePointer<Int32>?, _ defaultValue: UnsafeMutablePointer<Int32>?) -> Int32 {
    withTable(font, "fvar", FontVariations.init(table:)) { variations in
        guard index < UInt(variations.axes.count) else { return ATSUError.notSet.status }
        let found = variations.axes[Int(index)]
        put(found.tag, axis)
        put(found.minimum, minimum)
        put(found.maximum, maximum)
        put(found.defaultValue, defaultValue)
        return noErr
    }
}

@c(_ATSUGetFontVariationNameCode)
public func ATSUGetFontVariationNameCode(_ font: UInt32, _ axis: UInt32, _ code: UnsafeMutablePointer<UInt32>?) -> Int32 {
    withTable(font, "fvar", FontVariations.init(table:)) { variations in
        guard let found = variations.axes.first(where: { $0.tag == axis }) else { return ATSUError.notSet.status }
        put(UInt32(found.nameCode), code)
        return noErr
    }
}

@c(_ATSUCountFontInstances)
public func ATSUCountFontInstances(_ font: UInt32, _ count: UnsafeMutablePointer<UInt>?) -> Int32 {
    withTable(font, "fvar", FontVariations.init(table:)) { variations in
        put(UInt(variations.instances.count), count)
        return noErr
    }
}

/// OSStatus ATSUGetFontInstance(ATSUFontID, ItemCount, ItemCount,
/// ATSUFontVariationAxis[], ATSUFontVariationValue[], ItemCount *).
@c(_ATSUGetFontInstance)
public func ATSUGetFontInstance(_ font: UInt32, _ index: UInt, _ capacity: UInt, _ axes: UnsafeMutablePointer<UInt32>?,
                                _ values: UnsafeMutablePointer<Int32>?, _ count: UnsafeMutablePointer<UInt>?) -> Int32 {
    withTable(font, "fvar", FontVariations.init(table:)) { variations in
        guard index < UInt(variations.instances.count) else { return ATSUError.notSet.status }
        let instance = variations.instances[Int(index)]
        for (position, value) in instance.values.prefix(Int(capacity)).enumerated() {
            axes?[position] = variations.axes[position].tag
            values?[position] = value
        }
        put(UInt(instance.values.count), count)
        return noErr
    }
}

@c(_ATSUGetFontInstanceNameCode)
public func ATSUGetFontInstanceNameCode(_ font: UInt32, _ index: UInt, _ code: UnsafeMutablePointer<UInt32>?) -> Int32 {
    withTable(font, "fvar", FontVariations.init(table:)) { variations in
        guard index < UInt(variations.instances.count) else { return ATSUError.notSet.status }
        put(UInt32(variations.instances[Int(index)].nameCode), code)
        return noErr
    }
}

// MARK: - Glyphs

/// A style's font, its glyphs and its size in points.
private func styleGlyphs(_ pointer: UnsafeMutableRawPointer?) throws(ATSUError) -> (glyphs: SfntGlyphs?, size: Double, face: any FontFace) {
    guard pointer != nil else { throw .parameter }
    guard let style = atsuStyle(pointer) else { throw .invalidStyle }
    let (font, size) = styleFont(style)
    guard let face = atsuFace(font) ?? atsuFace(atsuDefaultFont()) else { throw .invalidFont }
    return (SfntGlyphs { face.table($0) }, max(1, double(size)), face)
}

private func glyphIDs(_ count: UInt, _ glyphs: UnsafePointer<UInt16>?, _ stride: UInt) -> [UInt16] {
    guard let glyphs, count > 0 else { return [] }
    let step = stride == 0 ? 2 : Int(stride)
    return (0 ..< Int(count)).map { UnsafeRawPointer(glyphs).loadUnaligned(fromByteOffset: $0 * step, as: UInt16.self) }
}

/// OSStatus ATSUGetNativeCurveType(ATSUStyle, ATSCurveType *):
/// kATSQuadCurveType (2) for TrueType's outlines, kATSCubicCurveType (1)
/// for others'.
@c(_ATSUGetNativeCurveType)
public func ATSUGetNativeCurveType(_ pointer: UnsafeMutableRawPointer?, _ type: UnsafeMutablePointer<UInt16>?) -> Int32 {
    do throws(ATSUError) {
        let found = try styleGlyphs(pointer)
        put(found.face.table("glyf") == nil && found.face.table("CFF ") != nil ? 1 : 2, type)
        return noErr
    } catch { return error.status }
}

/// OSStatus ATSUGlyphGetIdealMetrics(ATSUStyle, ItemCount, GlyphID[],
/// ByteOffset, ATSGlyphIdealMetrics[]): each a Float32Point advance, side
/// bearing and other side bearing.
@c(_ATSUGlyphGetIdealMetrics)
public func ATSUGlyphGetIdealMetrics(_ pointer: UnsafeMutableRawPointer?, _ count: UInt, _ glyphs: UnsafePointer<UInt16>?, _ stride: UInt,
                                     _ metrics: UnsafeMutablePointer<Float>?) -> Int32 {
    do throws(ATSUError) {
        let found = try styleGlyphs(pointer)
        guard count == 0 || (glyphs != nil && metrics != nil) else { return paramErr }
        for (index, glyph) in glyphIDs(count, glyphs, stride).enumerated() {
            let ideal = found.glyphs?.idealMetrics(glyph, size: found.size)
            let values = [ideal?.advance ?? 0, 0, ideal?.sideBearing ?? 0, 0, ideal?.otherSideBearing ?? 0, 0]
            for (field, value) in values.enumerated() { metrics![index * 6 + field] = Float(value) }
        }
        return noErr
    } catch { return error.status }
}

/// OSStatus ATSUGlyphGetScreenMetrics(ATSUStyle, ItemCount, GlyphID[],
/// ByteOffset, Boolean, Boolean, ATSGlyphScreenMetrics[]): each the device
/// advance and top left (Float32Points), the height and width (UInt32s),
/// and the side bearings (Float32Points), in whole pixels where the device
/// has them.
@c(_ATSUGlyphGetScreenMetrics)
public func ATSUGlyphGetScreenMetrics(_ pointer: UnsafeMutableRawPointer?, _ count: UInt, _ glyphs: UnsafePointer<UInt16>?, _ stride: UInt,
                                      _ forcingAntiAlias: UInt8, _ antiAlias: UInt8, _ metrics: UnsafeMutableRawPointer?) -> Int32 {
    do throws(ATSUError) {
        let found = try styleGlyphs(pointer)
        guard count == 0 || (glyphs != nil && metrics != nil) else { return paramErr }
        for (index, glyph) in glyphIDs(count, glyphs, stride).enumerated() {
            let base = metrics! + index * 40
            base.initializeMemory(as: UInt8.self, repeating: 0, count: 40)
            guard let screen = found.glyphs?.screenMetrics(glyph, size: found.size, wholePixels: true) else { continue }
            base.storeBytes(of: Float(screen.advance), as: Float.self)
            base.storeBytes(of: Float(screen.left), toByteOffset: 8, as: Float.self)
            base.storeBytes(of: Float(screen.top), toByteOffset: 12, as: Float.self)
            base.storeBytes(of: UInt32(screen.height), toByteOffset: 16, as: UInt32.self)
            base.storeBytes(of: UInt32(screen.width), toByteOffset: 20, as: UInt32.self)
            base.storeBytes(of: Float(screen.sideBearing), toByteOffset: 24, as: Float.self)
            base.storeBytes(of: Float(screen.otherSideBearing), toByteOffset: 32, as: Float.self)
        }
        return noErr
    } catch { return error.status }
}

/// OSStatus ATSUGlyphGetCurvePaths(ATSUStyle, GlyphID, ByteCount *,
/// ATSUCurvePaths *): the size, with no buffer; the paths, with one big
/// enough.
@c(_ATSUGlyphGetCurvePaths)
public func ATSUGlyphGetCurvePaths(_ pointer: UnsafeMutableRawPointer?, _ glyph: UInt16, _ size: UnsafeMutablePointer<UInt>?,
                                   _ paths: UnsafeMutableRawPointer?) -> Int32 {
    do throws(ATSUError) {
        let found = try styleGlyphs(pointer)
        guard let size else { return paramErr }
        guard let bytes = found.glyphs?.curvePaths(glyph, size: found.size, bigEndian: atsuFormat.bigEndian) else { return ATSUError.invalidFont.status }
        if let paths {
            guard size.pointee >= UInt(bytes.count) else {
                size.pointee = UInt(bytes.count)
                return paramErr
            }
            copy(bytes, into: paths, capacity: bytes.count)
        }
        size.pointee = UInt(bytes.count)
        return noErr
    } catch { return error.status }
}

/// A glyph's contours in points, y down, a quadratic curve's points
/// filled in between two control points.
private struct OutlinePoint {
    var x: Double
    var y: Double
    var onCurve: Bool
}

private func contours(_ pointer: UnsafeMutableRawPointer?, _ glyph: UInt16) throws(ATSUError) -> [[OutlinePoint]] {
    let found = try styleGlyphs(pointer)
    guard let contours = found.glyphs?.contours(glyph) else { throw .invalidFont }
    let scale = found.size / Double(found.glyphs!.unitsPerEm)
    return contours.map { contour in
        var filled: [OutlinePoint] = []
        for (index, point) in contour.enumerated() {
            let scaled = OutlinePoint(x: point.x * scale, y: -point.y * scale, onCurve: point.onCurve)
            if index > 0, !scaled.onCurve, let last = filled.last, !last.onCurve {
                filled.append(OutlinePoint(x: (last.x + scaled.x) / 2, y: (last.y + scaled.y) / 2, onCurve: true))
            }
            filled.append(scaled)
        }
        // Start on the curve.
        if let first = filled.firstIndex(where: \.onCurve) { filled = Array(filled[first...] + filled[..<first]) }
        if let first = filled.first, let last = filled.last, !first.onCurve, !last.onCurve {
            filled.insert(OutlinePoint(x: (last.x + first.x) / 2, y: (last.y + first.y) / 2, onCurve: true), at: 0)
        }
        return filled
    }
}

/// Each segment of a contour: a line, or a quadratic curve through a
/// control point.
private func segments(_ contour: [OutlinePoint], _ body: (OutlinePoint, OutlinePoint?, OutlinePoint) -> Int32) -> Int32 {
    guard var start = contour.first else { return noErr }
    var index = 1
    while index <= contour.count {
        let point = contour[index % contour.count]
        if point.onCurve {
            if index < contour.count || (point.x, point.y) != (start.x, start.y) {
                let status = body(start, nil, point)
                if status != noErr { return status }
            }
            start = point
            index += 1
        } else {
            let end = contour[(index + 1) % contour.count]
            let status = body(start, point, end)
            if status != noErr { return status }
            start = end
            index += 2
        }
    }
    return noErr
}

private typealias PathCallback = @convention(c) (UnsafeMutableRawPointer?) -> Int32
private typealias PointCallback = @convention(c) (UnsafePointer<carbon_float32_point>?, UnsafeMutableRawPointer?) -> Int32
private typealias LineCallback = @convention(c) (UnsafePointer<carbon_float32_point>?, UnsafePointer<carbon_float32_point>?, UnsafeMutableRawPointer?) -> Int32
private typealias QuadraticCallback = @convention(c) (UnsafePointer<carbon_float32_point>?, UnsafePointer<carbon_float32_point>?,
                                                      UnsafePointer<carbon_float32_point>?, UnsafeMutableRawPointer?) -> Int32

private func point(_ point: OutlinePoint) -> carbon_float32_point { carbon_float32_point(x: Float(point.x), y: Float(point.y)) }

/// OSStatus ATSUGlyphGetQuadraticPaths(ATSUStyle, GlyphID,
/// ATSQuadraticNewPathUPP, ATSQuadraticLineUPP, ATSQuadraticCurveUPP,
/// ATSQuadraticClosePathUPP, void *, OSStatus *): the outline told to the
/// callbacks, a contour at a time; the first status one gives back that
/// isn't noErr stops it.
@c(_ATSUGlyphGetQuadraticPaths)
public func ATSUGlyphGetQuadraticPaths(_ pointer: UnsafeMutableRawPointer?, _ glyph: UInt16, _ newPath: UnsafeRawPointer?, _ line: UnsafeRawPointer?,
                                       _ curve: UnsafeRawPointer?, _ closePath: UnsafeRawPointer?, _ data: UnsafeMutableRawPointer?,
                                       _ result: UnsafeMutablePointer<Int32>?) -> Int32 {
    do throws(ATSUError) {
        let contours = try contours(pointer, glyph)
        guard let newPath, let line, let curve, let closePath else { return paramErr }
        let begin = unsafeBitCast(newPath, to: PathCallback.self), close = unsafeBitCast(closePath, to: PathCallback.self)
        let lineTo = unsafeBitCast(line, to: LineCallback.self), curveTo = unsafeBitCast(curve, to: QuadraticCallback.self)
        var status = noErr
        for contour in contours where status == noErr {
            status = begin(data)
            if status == noErr {
                status = segments(contour) { start, control, end in
                    var from = point(start), to = point(end)
                    guard let control else { return lineTo(&from, &to, data) }
                    var through = point(control)
                    return curveTo(&from, &through, &to, data)
                }
            }
            if status == noErr { status = close(data) }
        }
        put(status, result)
        return noErr
    } catch { return error.status }
}

/// OSStatus ATSUGlyphGetCubicPaths(ATSUStyle, GlyphID, ATSCubicMoveToUPP,
/// ATSCubicLineToUPP, ATSCubicCurveToUPP, ATSCubicClosePathUPP, void *,
/// OSStatus *): the outline as cubic curves, each quadratic one raised.
@c(_ATSUGlyphGetCubicPaths)
public func ATSUGlyphGetCubicPaths(_ pointer: UnsafeMutableRawPointer?, _ glyph: UInt16, _ moveTo: UnsafeRawPointer?, _ lineTo: UnsafeRawPointer?,
                                   _ curveTo: UnsafeRawPointer?, _ closePath: UnsafeRawPointer?, _ data: UnsafeMutableRawPointer?,
                                   _ result: UnsafeMutablePointer<Int32>?) -> Int32 {
    do throws(ATSUError) {
        let contours = try contours(pointer, glyph)
        guard let moveTo, let lineTo, let curveTo, let closePath else { return paramErr }
        let move = unsafeBitCast(moveTo, to: PointCallback.self), line = unsafeBitCast(lineTo, to: PointCallback.self)
        let curve = unsafeBitCast(curveTo, to: QuadraticCallback.self), close = unsafeBitCast(closePath, to: PathCallback.self)
        var status = noErr
        for contour in contours where status == noErr {
            guard let first = contour.first else { continue }
            var start = point(first)
            status = move(&start, data)
            if status == noErr {
                status = segments(contour) { from, control, end in
                    var to = point(end)
                    guard let control else { return line(&to, data) }
                    var one = carbon_float32_point(x: Float(from.x + 2 * (control.x - from.x) / 3), y: Float(from.y + 2 * (control.y - from.y) / 3))
                    var two = carbon_float32_point(x: Float(end.x + 2 * (control.x - end.x) / 3), y: Float(end.y + 2 * (control.y - end.y) / 3))
                    return curve(&one, &two, &to, data)
                }
            }
            if status == noErr { status = close(data) }
        }
        put(status, result)
        return noErr
    } catch { return error.status }
}

/// OSStatus ATSUGetGlyphInfo(ATSUTextLayout, UniCharArrayOffset,
/// UniCharCount, ByteCount *, ATSUGlyphInfoArray *): the layout, the glyph
/// count, then each glyph's ID, flags, character, style, deltaY, ideal x,
/// screen x and caret x. With no array, the size it takes; one too small is
/// -210.
@c(_ATSUGetGlyphInfo)
public func ATSUGetGlyphInfo(_ pointer: UnsafeMutableRawPointer?, _ offset: UInt, _ length: UInt, _ size: UnsafeMutablePointer<UInt>?,
                             _ info: UnsafeMutableRawPointer?) -> Int32 {
    withTypeset(pointer) { typeset throws(ATSUError) in
        guard let size else { return paramErr }
        let glyphs = typeset.typesetter.glyphInfo(of: try range(typeset, offset, length))
        let stride = 20 + 2 * wordSize, needed = 2 * wordSize + glyphs.count * stride
        guard let info else {
            size.pointee = UInt(needed)
            return noErr
        }
        guard size.pointee >= UInt(needed) else { return ATSUError.bufferTooSmall.status }
        info.storeBytes(of: UInt(bitPattern: pointer), as: UInt.self)
        info.storeBytes(of: UInt(glyphs.count), toByteOffset: wordSize, as: UInt.self)
        let runs = typeset.layout.runs
        for (index, glyph) in glyphs.enumerated() {
            let base = info + 2 * wordSize + index * stride
            let style = runs.first { $0.start <= glyph.offset && glyph.offset < $0.end }?.style ?? runs.last?.style ?? 0
            base.storeBytes(of: glyph.glyphID, as: UInt16.self)
            base.storeBytes(of: UInt16(0), toByteOffset: 2, as: UInt16.self)
            base.storeBytes(of: glyph.flags, toByteOffset: 4, as: UInt32.self)
            base.storeBytes(of: UInt(glyph.offset), toByteOffset: 8, as: UInt.self)
            base.storeBytes(of: style, toByteOffset: 8 + wordSize, as: UInt.self)
            base.storeBytes(of: Float(0), toByteOffset: 8 + 2 * wordSize, as: Float.self)
            base.storeBytes(of: Float(glyph.idealX), toByteOffset: 12 + 2 * wordSize, as: Float.self)
            base.storeBytes(of: Int16(clamping: glyph.screenX), toByteOffset: 16 + 2 * wordSize, as: Int16.self)
            base.storeBytes(of: Int16(clamping: glyph.caretX), toByteOffset: 18 + 2 * wordSize, as: Int16.self)
        }
        size.pointee = UInt(needed)
        return noErr
    }
}

/// OSStatus ATSUDrawGlyphInfo(ATSUGlyphInfoArray *, Float32Point): the
/// layout's characters the glyphs are of, drawn at a point.
@c(_ATSUDrawGlyphInfo)
public func ATSUDrawGlyphInfo(_ info: UnsafeMutableRawPointer?, _ location: carbon_float32_point) -> Int32 {
    guard let info else { return paramErr }
    let layout = UnsafeMutableRawPointer(bitPattern: info.load(as: UInt.self))
    let count = info.load(fromByteOffset: wordSize, as: UInt.self)
    guard count > 0 else { return noErr }
    let stride = 20 + 2 * wordSize
    let offsets = (0 ..< Int(count)).map { info.load(fromByteOffset: 2 * wordSize + $0 * stride + 8, as: UInt.self) }
    let first = offsets.min()!, last = offsets.max()!
    return carbon_atsu_draw_text(layout, UInt32(first), UInt32(last - first + 1), fixed(Double(location.x)), fixed(Double(location.y)))
}

// MARK: - Measuring

private func deliver(_ bounds: ATSUTypesetter.Bounds, _ before: UnsafeMutablePointer<Int32>?, _ after: UnsafeMutablePointer<Int32>?,
                     _ ascent: UnsafeMutablePointer<Int32>?, _ descent: UnsafeMutablePointer<Int32>?) {
    put(fixed(bounds.before), before)
    put(fixed(bounds.after), after)
    put(fixed(bounds.ascent), ascent)
    put(fixed(bounds.descent), descent)
}

/// OSStatus ATSUGetUnjustifiedBounds(ATSUTextLayout, UniCharArrayOffset,
/// UniCharCount, ATSUTextMeasurement * before, * after, * ascent,
/// * descent).
@c(_ATSUGetUnjustifiedBounds)
public func ATSUGetUnjustifiedBounds(_ pointer: UnsafeMutableRawPointer?, _ offset: UInt, _ length: UInt, _ before: UnsafeMutablePointer<Int32>?,
                                     _ after: UnsafeMutablePointer<Int32>?, _ ascent: UnsafeMutablePointer<Int32>?,
                                     _ descent: UnsafeMutablePointer<Int32>?) -> Int32 {
    withTypeset(pointer) { typeset throws(ATSUError) in
        deliver(typeset.typesetter.bounds(of: try range(typeset, offset, length)), before, after, ascent, descent)
        return noErr
    }
}

/// OSStatus ATSUMeasureText: ATSUGetUnjustifiedBounds' older name.
@c(_ATSUMeasureText)
public func ATSUMeasureText(_ pointer: UnsafeMutableRawPointer?, _ offset: UInt, _ length: UInt, _ before: UnsafeMutablePointer<Int32>?,
                            _ after: UnsafeMutablePointer<Int32>?, _ ascent: UnsafeMutablePointer<Int32>?,
                            _ descent: UnsafeMutablePointer<Int32>?) -> Int32 {
    ATSUGetUnjustifiedBounds(pointer, offset, length, before, after, ascent, descent)
}

/// OSStatus ATSUMeasureTextImage(ATSUTextLayout, UniCharArrayOffset,
/// UniCharCount, ATSUTextMeasurement, ATSUTextMeasurement, Rect *): the
/// pixels the characters' ink covers, the first line's baseline at the
/// point; an empty rectangle for none.
@c(_ATSUMeasureTextImage)
public func ATSUMeasureTextImage(_ pointer: UnsafeMutableRawPointer?, _ offset: UInt, _ length: UInt, _ x: Int32, _ y: Int32,
                                 _ box: UnsafeMutablePointer<CPerryCarbon.Rect>?) -> Int32 {
    withTypeset(pointer) { typeset throws(ATSUError) in
        guard let box else { return paramErr }
        let found = typeset.typesetter.inkBounds(of: try range(typeset, offset, length), origin: (Int(x >> 16), Int(y >> 16)))
        box.pointee = CPerryCarbon.Rect(top: found?.top ?? 0, left: found?.left ?? 0, bottom: found?.bottom ?? 0, right: found?.right ?? 0)
        return noErr
    }
}

/// OSStatus ATSUGetGlyphBounds(ATSUTextLayout, ATSUTextMeasurement,
/// ATSUTextMeasurement, UniCharArrayOffset, UniCharCount, UInt16,
/// ItemCount, ATSTrapezoid[], ItemCount *): a trapezoid a line, as many as
/// the array holds; the count is all of them.
@c(_ATSUGetGlyphBounds)
public func ATSUGetGlyphBounds(_ pointer: UnsafeMutableRawPointer?, _ x: Int32, _ y: Int32, _ offset: UInt, _ length: UInt, _ type: UInt16,
                               _ capacity: UInt, _ trapezoids: UnsafeMutablePointer<Int32>?, _ count: UnsafeMutablePointer<UInt>?) -> Int32 {
    // Measuring lays the text out, which is when Mac OS X calls the program.
    adjustLayout(pointer)
    return withTypeset(pointer) { typeset throws(ATSUError) in
        guard type <= 2 else { return paramErr }
        let found = typeset.typesetter.glyphBounds(of: try range(typeset, offset, length), origin: (double(x), double(y)), fractional: type == 2)
        if let trapezoids {
            for (index, trapezoid) in found.prefix(Int(capacity)).enumerated() {
                let corners = [trapezoid.upperLeft, trapezoid.upperRight, trapezoid.lowerRight, trapezoid.lowerLeft]
                for (corner, point) in corners.enumerated() {
                    trapezoids[index * 8 + corner * 2] = fixed(point.x)
                    trapezoids[index * 8 + corner * 2 + 1] = fixed(point.y)
                }
            }
        }
        put(UInt(found.count), count)
        return noErr
    }
}

// MARK: Carets and offsets

private func deliver(_ caret: ATSUTypesetter.Caret, _ main: UnsafeMutablePointer<Int32>?, _ second: UnsafeMutablePointer<Int32>?,
                     _ split: UnsafeMutablePointer<UInt8>?) {
    for target in [main, second] {
        target?[0] = fixed(caret.x)
        target?[1] = fixed(caret.y)
        target?[2] = fixed(caret.deltaX)
        target?[3] = fixed(caret.deltaY)
    }
    put(0, split)
}

/// OSStatus ATSUOffsetToPosition(ATSUTextLayout, UniCharArrayOffset,
/// Boolean, ATSUCaret *, ATSUCaret *, Boolean *): an offset's caret, from
/// its line's start and baseline. Left to right, a caret is never split.
@c(_ATSUOffsetToPosition)
public func ATSUOffsetToPosition(_ pointer: UnsafeMutableRawPointer?, _ offset: UInt, _ isLeading: UInt8, _ main: UnsafeMutablePointer<Int32>?,
                                 _ second: UnsafeMutablePointer<Int32>?, _ split: UnsafeMutablePointer<UInt8>?) -> Int32 {
    withTypeset(pointer) { typeset throws(ATSUError) in
        deliver(typeset.typesetter.caret(at: try PerryCarbon.offset(typeset, offset)), main, second, split)
        return noErr
    }
}

@c(_ATSUOffsetToCursorPosition)
public func ATSUOffsetToCursorPosition(_ pointer: UnsafeMutableRawPointer?, _ offset: UInt, _ isLeading: UInt8, _ type: UInt16,
                                       _ main: UnsafeMutablePointer<Int32>?, _ second: UnsafeMutablePointer<Int32>?,
                                       _ split: UnsafeMutablePointer<UInt8>?) -> Int32 {
    withTypeset(pointer) { typeset throws(ATSUError) in
        _ = try movement(type)
        deliver(typeset.typesetter.caret(at: try PerryCarbon.offset(typeset, offset)), main, second, split)
        return noErr
    }
}

/// The baseline of the line an offset is on, as a point on it is asked for:
/// the primary offset is the line's on the way in.
private func lineBaseline(_ typeset: Typeset, _ offset: UnsafeMutablePointer<UInt>?) -> Double {
    let start = offset.map { Int(clamping: $0.pointee) } ?? typeset.text.offset
    let clamped = min(max(start, typeset.text.offset), typeset.text.end)
    return typeset.typesetter.lines[typeset.typesetter.lineIndex(of: clamped)].baseline
}

private func deliver(_ hit: ATSUTypesetter.Hit, _ primary: UnsafeMutablePointer<UInt>?, _ isLeading: UnsafeMutablePointer<UInt8>?,
                     _ secondary: UnsafeMutablePointer<UInt>?) {
    put(UInt(hit.primary), primary)
    put(hit.isLeading ? 1 : 0, isLeading)
    put(UInt(hit.secondary), secondary)
}

/// OSStatus ATSUPositionToOffset(ATSUTextLayout, ATSUTextMeasurement,
/// ATSUTextMeasurement, UniCharArrayOffset *, Boolean *,
/// UniCharArrayOffset *): the character a point on a line is over; the
/// primary offset is in the line on the way in.
@c(_ATSUPositionToOffset)
public func ATSUPositionToOffset(_ pointer: UnsafeMutableRawPointer?, _ x: Int32, _ y: Int32, _ primary: UnsafeMutablePointer<UInt>?,
                                 _ isLeading: UnsafeMutablePointer<UInt8>?, _ secondary: UnsafeMutablePointer<UInt>?) -> Int32 {
    withTypeset(pointer) { typeset in
        deliver(typeset.typesetter.hit(x: double(x), y: lineBaseline(typeset, primary)), primary, isLeading, secondary)
        return noErr
    }
}

@c(_ATSUPositionToCursorOffset)
public func ATSUPositionToCursorOffset(_ pointer: UnsafeMutableRawPointer?, _ x: Int32, _ y: Int32, _ type: UInt16,
                                       _ primary: UnsafeMutablePointer<UInt>?, _ isLeading: UnsafeMutablePointer<UInt8>?,
                                       _ secondary: UnsafeMutablePointer<UInt>?) -> Int32 {
    withTypeset(pointer) { typeset throws(ATSUError) in
        let hit = typeset.typesetter.hit(x: double(x), y: lineBaseline(typeset, primary), movement: try movement(type))
        deliver(hit, primary, isLeading, secondary)
        return noErr
    }
}

private func move(_ pointer: UnsafeMutableRawPointer?, _ old: UInt, _ type: UInt16, _ new: UnsafeMutablePointer<UInt>?, forward: Bool) -> Int32 {
    withTypeset(pointer) { typeset throws(ATSUError) in
        let movement = try movement(type)
        let from = try offset(typeset, old)
        guard let new else { return paramErr }
        let to = forward ? typeset.typesetter.next(after: from, movement: movement) : typeset.typesetter.previous(before: from, movement: movement)
        new.pointee = UInt(to)
        return noErr
    }
}

@c(_ATSUNextCursorPosition)
public func ATSUNextCursorPosition(_ pointer: UnsafeMutableRawPointer?, _ old: UInt, _ type: UInt16, _ new: UnsafeMutablePointer<UInt>?) -> Int32 {
    move(pointer, old, type, new, forward: true)
}

@c(_ATSUPreviousCursorPosition)
public func ATSUPreviousCursorPosition(_ pointer: UnsafeMutableRawPointer?, _ old: UInt, _ type: UInt16, _ new: UnsafeMutablePointer<UInt>?) -> Int32 {
    move(pointer, old, type, new, forward: false)
}

/// Left to right, rightward is next.
@c(_ATSURightwardCursorPosition)
public func ATSURightwardCursorPosition(_ pointer: UnsafeMutableRawPointer?, _ old: UInt, _ type: UInt16, _ new: UnsafeMutablePointer<UInt>?) -> Int32 {
    move(pointer, old, type, new, forward: true)
}

@c(_ATSULeftwardCursorPosition)
public func ATSULeftwardCursorPosition(_ pointer: UnsafeMutableRawPointer?, _ old: UInt, _ type: UInt16, _ new: UnsafeMutablePointer<UInt>?) -> Int32 {
    move(pointer, old, type, new, forward: false)
}

// MARK: - Line breaking

/// A width asked for: kATSUUseLineControlWidth is the line's width control,
/// or the layout's; no width, or none set, is no limit.
private func width(_ typeset: Typeset, _ width: Int32, line start: Int) -> Double? {
    var value = width
    if width == 0x7FFF_FFFF {
        let own = typeset.layout.lineControls[start]?[ATSULayoutControl.lineWidth] ?? typeset.layout.controls[ATSULayoutControl.lineWidth]
        value = own.map { bytes in bytes.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) } } ?? 0
    }
    return value > 0 ? double(value) : nil
}

/// OSStatus ATSUBreakLine(ATSUTextLayout, UniCharArrayOffset,
/// ATSUTextMeasurement, Boolean, UniCharArrayOffset *): where the line from
/// an offset breaks; kATSULineBreakInWord (-8808) where it breaks in a word.
/// Kept, the break is a soft break of the layout's.
@c(_ATSUBreakLine)
public func ATSUBreakLine(_ pointer: UnsafeMutableRawPointer?, _ start: UInt, _ lineWidth: Int32, _ store: UInt8,
                          _ lineBreak: UnsafeMutablePointer<UInt>?) -> Int32 {
    withTypeset(pointer) { typeset throws(ATSUError) in
        let from = try offset(typeset, start)
        let result = typeset.typesetter.breakLine(from: from, width: width(typeset, lineWidth, line: from))
        if store != 0, result.offset > from, result.offset < typeset.text.end {
            _ = atsuWithLayout(pointer) { layout throws(ATSUError) in try layout.setSoftBreak(at: UInt32(result.offset)) }
            if let structure = pointer?.assumingMemoryBound(to: atsu_layout.self) {
                structure.pointee.soft_break_start = UInt32(from)
                structure.pointee.soft_break_end = UInt32(result.offset)
            }
        }
        put(UInt(result.offset), lineBreak)
        return result.inWord ? ATSUError.lineBreakInWord.status : noErr
    }
}

/// OSStatus ATSUBatchBreakLines(ATSUTextLayout, UniCharArrayOffset,
/// UniCharCount, ATSUTextMeasurement, ItemCount *): the range broken into
/// lines; the count is its soft breaks.
@c(_ATSUBatchBreakLines)
public func ATSUBatchBreakLines(_ pointer: UnsafeMutableRawPointer?, _ start: UInt, _ length: UInt, _ lineWidth: Int32,
                                _ count: UnsafeMutablePointer<UInt>?) -> Int32 {
    withTypeset(pointer) { typeset throws(ATSUError) in
        let characters = try range(typeset, start, length)
        let offset = UInt32(truncatingIfNeeded: start), length = UInt32(truncatingIfNeeded: length)
        let kept = try typeset.layout.keptBreaks(offset: offset, length: length)
        let breaks = typeset.typesetter.batchBreaks(in: characters, width: width(typeset, lineWidth, line: characters.lowerBound), kept: kept)
        var result: [Int] = []
        let status = atsuWithLayout(pointer) { layout throws(ATSUError) in result = try layout.batchBreaks(breaks, offset: offset, length: length) }
        put(UInt(result.count), count)
        return status
    }
}

@c(_ATSUSetSoftLineBreak)
public func ATSUSetSoftLineBreak(_ pointer: UnsafeMutableRawPointer?, _ offset: UInt) -> Int32 {
    atsuWithLayout(pointer) { layout throws(ATSUError) in
        guard offset <= UInt(UInt32.max) else { throw .invalidTextRange }
        try layout.setSoftBreak(at: UInt32(offset))
    }
}

/// OSStatus ATSUGetSoftLineBreaks(ATSUTextLayout, UniCharArrayOffset,
/// UniCharCount, ItemCount, UniCharArrayOffset[], ItemCount *): as many as
/// the array holds; the count is all of them.
@c(_ATSUGetSoftLineBreaks)
public func ATSUGetSoftLineBreaks(_ pointer: UnsafeMutableRawPointer?, _ offset: UInt, _ length: UInt, _ capacity: UInt,
                                  _ breaks: UnsafeMutablePointer<UInt>?, _ count: UnsafeMutablePointer<UInt>?) -> Int32 {
    guard pointer != nil else { return paramErr }
    guard let layout = atsuLayout(pointer) else { return ATSUError.invalidTextLayout.status }
    do throws(ATSUError) {
        let found = try layout.softBreaks(offset: UInt32(truncatingIfNeeded: offset), length: UInt32(truncatingIfNeeded: length))
        if let breaks { for (index, value) in found.prefix(Int(capacity)).enumerated() { breaks[index] = UInt(value) } }
        put(UInt(found.count), count)
        return noErr
    } catch { return error.status }
}

@c(_ATSUClearSoftLineBreaks)
public func ATSUClearSoftLineBreaks(_ pointer: UnsafeMutableRawPointer?, _ offset: UInt, _ length: UInt) -> Int32 {
    atsuWithLayout(pointer) { layout throws(ATSUError) in
        try layout.clearSoftBreaks(offset: UInt32(truncatingIfNeeded: offset), length: UInt32(truncatingIfNeeded: length))
    }
}

// MARK: - Highlighting

/// kInvertHighlighting 0, kRedrawHighlighting 1, by layout.
private let highlightingMethods = Mutex<[UInt: UInt32]>([:])

/// The region highlighting the characters covers; nil for none.
private func highlight(_ typeset: Typeset, _ x: Int32, _ y: Int32, _ offset: UInt, _ length: UInt) throws(ATSUError) -> Graphite2D.Region? {
    let rects = typeset.typesetter.highlight(of: try range(typeset, offset, length), origin: (double(x), double(y)))
    guard !rects.isEmpty else { return nil }
    return rects.reduce(Graphite2D.Region()) { $0.union(Graphite2D.Region(rect: $1)) }
}

/// OSStatus ATSUGetTextHighlight(ATSUTextLayout, ATSUTextMeasurement,
/// ATSUTextMeasurement, UniCharArrayOffset, UniCharCount, RgnHandle): no
/// characters leave the region as it was.
@c(_ATSUGetTextHighlight)
public func ATSUGetTextHighlight(_ pointer: UnsafeMutableRawPointer?, _ x: Int32, _ y: Int32, _ offset: UInt, _ length: UInt,
                                 _ region: RgnHandle?) -> Int32 {
    withTypeset(pointer) { typeset throws(ATSUError) in
        guard let region else { return paramErr }
        if let found = try highlight(typeset, x, y, offset, length) { Regions.store(found, in: region) }
        return noErr
    }
}

private func withHighlight(_ pointer: UnsafeMutableRawPointer?, _ x: Int32, _ y: Int32, _ offset: UInt, _ length: UInt,
                           _ draw: (RgnHandle?) -> Void) -> Int32 {
    withTypeset(pointer) { typeset throws(ATSUError) in
        guard let found = try highlight(typeset, x, y, offset, length), let region = NewRgn() else { return noErr }
        Regions.store(found, in: region)
        draw(region)
        DisposeRgn(region)
        return noErr
    }
}

@c(_ATSUHighlightText)
public func ATSUHighlightText(_ pointer: UnsafeMutableRawPointer?, _ x: Int32, _ y: Int32, _ offset: UInt, _ length: UInt) -> Int32 {
    withHighlight(pointer, x, y, offset, length) { InvertRgn($0) }
}

/// Inverted again, or with kRedrawHighlighting erased and drawn again.
@c(_ATSUUnhighlightText)
public func ATSUUnhighlightText(_ pointer: UnsafeMutableRawPointer?, _ x: Int32, _ y: Int32, _ offset: UInt, _ length: UInt) -> Int32 {
    let method = highlightingMethods.withLock { $0[UInt(bitPattern: pointer)] } ?? 0
    return withHighlight(pointer, x, y, offset, length) { region in
        guard method == 1 else { return InvertRgn(region) }
        EraseRgn(region)
        _ = carbon_atsu_draw_text(pointer, UInt32(truncatingIfNeeded: offset), UInt32(truncatingIfNeeded: length), x, y)
    }
}

/// A highlight's outline, as an inactive window shows it.
@c(_ATSUHighlightInactiveText)
public func ATSUHighlightInactiveText(_ pointer: UnsafeMutableRawPointer?, _ x: Int32, _ y: Int32, _ offset: UInt, _ length: UInt) -> Int32 {
    withHighlight(pointer, x, y, offset, length) { FrameRgn($0) }
}

@c(_ATSUSetHighlightingMethod)
public func ATSUSetHighlightingMethod(_ pointer: UnsafeMutableRawPointer?, _ method: UInt32, _ data: UnsafeRawPointer?) -> Int32 {
    guard pointer != nil else { return paramErr }
    guard atsuLayout(pointer) != nil else { return ATSUError.invalidTextLayout.status }
    guard method <= 1 else { return paramErr }
    highlightingMethods.withLock { $0[UInt(bitPattern: pointer)] = method }
    return noErr
}

// MARK: - Flattening

private func flattenedFont(_ name: ATSUFlattenedFontName) -> UInt32? {
    findFont(name.name, code: name.code, platform: name.platform, script: name.script, language: name.language)
        ?? findFont(name.name, code: name.code, platform: FontNames.any, script: FontNames.any, language: FontNames.any)
}

/// OSStatus ATSUFlattenStyleRunsToStream(ATSUFlattenedDataStreamFormat,
/// ATSUFlattenStyleRunOptions, ItemCount, const ATSUStyleRunInfo[],
/// ItemCount, const ATSUStyle[], ByteCount, void *, ByteCount *): with no
/// buffer, the size; a buffer too small is -8903, with the size.
@c(_ATSUFlattenStyleRunsToStream)
public func ATSUFlattenStyleRunsToStream(_ format: UInt32, _ options: UInt32, _ runCount: UInt, _ runs: UnsafePointer<UInt>?,
                                         _ styleCount: UInt, _ styles: UnsafePointer<UnsafeMutableRawPointer?>?, _ capacity: UInt,
                                         _ data: UnsafeMutableRawPointer?, _ actual: UnsafeMutablePointer<UInt>?) -> Int32 {
    guard format == ATSUStyledText.format else { return ATSUError.unsupportedStreamFormat.status }
    guard (runCount == 0 || runs != nil), (styleCount == 0 || styles != nil) else { return paramErr }
    let infos = (0 ..< Int(runCount)).map { ATSUStyledText.Run(length: UInt32(truncatingIfNeeded: runs![$0 * 2]), style: UInt32(truncatingIfNeeded: runs![$0 * 2 + 1])) }
    var objects: [GraphiteText.ATSUStyle] = []
    for index in 0 ..< Int(styleCount) {
        guard let style = atsuStyle(styles![index]) else { return ATSUError.invalidStyle.status }
        objects.append(style)
    }
    let bytes = ATSUStyledText.flatten(runs: infos, styles: objects, format: atsuFormat, fontName: fullName)
    put(UInt(bytes.count), actual)
    guard let data else { return noErr }
    guard capacity >= UInt(bytes.count) else { return ATSUError.streamBufferTooSmall.status }
    copy(bytes, into: data, capacity: bytes.count)
    return noErr
}

/// OSStatus ATSUUnflattenStyleRunsFromStream(ATSUFlattenedDataStreamFormat,
/// ATSUUnFlattenStyleRunOptions, ByteCount, const void *, ItemCount,
/// ItemCount, ATSUStyleRunInfo[], ATSUStyle[], ItemCount *, ItemCount *):
/// the runs, and the styles made what the stream's are, as many as the
/// arrays hold; the counts are all of them.
@c(_ATSUUnflattenStyleRunsFromStream)
public func ATSUUnflattenStyleRunsFromStream(_ format: UInt32, _ options: UInt32, _ size: UInt, _ data: UnsafeRawPointer?,
                                             _ runCapacity: UInt, _ styleCapacity: UInt, _ runs: UnsafeMutablePointer<UInt>?,
                                             _ styles: UnsafePointer<UnsafeMutableRawPointer?>?, _ runCount: UnsafeMutablePointer<UInt>?,
                                             _ styleCount: UnsafeMutablePointer<UInt>?) -> Int32 {
    guard format == ATSUStyledText.format else { return ATSUError.unsupportedStreamFormat.status }
    guard let data else { return paramErr }
    let bytes = Array(UnsafeRawBufferPointer(start: data, count: Int(size)))
    do throws(ATSUError) {
        let found = try ATSUStyledText.unflatten(bytes, format: atsuFormat, font: flattenedFont)
        if let runs {
            for (index, run) in found.runs.prefix(Int(runCapacity)).enumerated() {
                runs[index * 2] = UInt(run.length)
                runs[index * 2 + 1] = UInt(run.style)
            }
        }
        if let styles {
            for (index, style) in found.styles.prefix(Int(styleCapacity)).enumerated() {
                let status = atsuReplaceStyle(styles[index], with: style)
                if status != noErr { return status }
            }
        }
        put(UInt(found.runs.count), runCount)
        put(UInt(found.styles.count), styleCount)
        return noErr
    } catch { return error.status }
}

/// OSStatus ATSUCopyToHandle(ATSUStyle, Handle): the style, flattened.
@c(_ATSUCopyToHandle)
public func ATSUCopyToHandle(_ pointer: UnsafeMutableRawPointer?, _ handle: UnsafeMutableRawPointer?) -> Int32 {
    guard let handle else { return paramErr }
    guard pointer != nil else { return paramErr }
    guard let style = atsuStyle(pointer) else { return ATSUError.invalidStyle.status }
    return Handles.set(handle, to: style.handleBytes(format: atsuFormat, fontName: fullName)) ? noErr : -108
}

/// OSStatus ATSUPasteFromHandle(ATSUStyle, Handle): the style a handle
/// holds becomes this one.
@c(_ATSUPasteFromHandle)
public func ATSUPasteFromHandle(_ pointer: UnsafeMutableRawPointer?, _ handle: UnsafeMutableRawPointer?) -> Int32 {
    guard let handle else { return paramErr }
    guard pointer != nil else { return paramErr }
    guard var style = atsuStyle(pointer) else { return ATSUError.invalidStyle.status }
    do throws(ATSUError) {
        try style.paste(handle: Handles.bytes(handle), format: atsuFormat, font: flattenedFont)
    } catch { return error.status }
    return atsuReplaceStyle(pointer, with: style)
}
