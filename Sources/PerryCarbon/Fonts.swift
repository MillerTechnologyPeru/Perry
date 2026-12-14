import CPerryCarbon
import Graphite2D
import GraphiteCore
import GraphiteText
import Synchronization

// The Font Manager's calls, over Graphite's: what QuickDraw asks of it
// (RealFont, FMSwapFont, FontMetrics, OutlineMetrics), its switches, and Mac
// OS X's own calls, which list the fonts installed and read them. Graphite
// has the answers (FontManager, FontCatalog); here they are given C's shapes,
// and an FMFont is a font of the table in fonts.c.
//
// A family is a QuickDraw font number: a classic one (20 is Times), drawn in
// the installed family of its name or the one most like it, or the number of
// a font activated or found by name. Its fonts are the font files of that
// family's name in the system's font folders.

// MARK: - Families and their fonts

/// The font files installed, by family and style. A file becomes an FMFont
/// when one is asked for, so listing families reads no font.
private let catalog = FontCatalog<FontFinder.Entry>(
    members: fontFinder.fonts.sorted { $0.path < $1.path }.map {
        FontCatalog.Member(font: $0, family: $0.family, style: TextStyle(styleName: $0.style))
    },
    registry: installed,
    number: { name in
        let number = name.withCString { carbon_family_number($0) }
        return number == 0 ? nil : number
    },
    name: { family in
        let own = carbon_family_font(family)
        var name = [CChar](repeating: 0, count: 256)
        guard own != 0, carbon_font_family(own, &name, name.count) else { return nil }
        return String(cString: name)
    })

/// The switches, which are every family's.
private let fontManager = FontManager(fonts: installed)

/// The Font Manager for a family's own fonts.
private func manager(for family: Int16) -> FontManager {
    FontManager(fonts: fontRegistry(family: family))
}

/// A font file's FMFont; 0 for a file that isn't a font any more.
private func reference(_ entry: FontFinder.Entry) -> UInt32 {
    entry.path.withCString { carbon_font_reference($0, Int32(entry.index)) }
}

/// The font file an FMFont is of; nil for a font from memory, or none.
private func entry(of font: UInt32) -> FontFinder.Entry? {
    var path = [CChar](repeating: 0, count: 4097)
    guard carbon_font_file(font, &path, path.count) else { return nil }
    let file = String(cString: path)
    return catalog.members.lazy.map(\.font).first { $0.path == file && reference($0) == font }
}

/// The fonts of a family, each with its style. A font from memory is its
/// family's one font.
private func fonts(of family: Int16) -> [(font: UInt32, style: Int16)] {
    let found = catalog.instances(of: family).compactMap { instance -> (font: UInt32, style: Int16)? in
        let font = reference(instance.font)
        return font == 0 ? nil : (font, Int16(instance.style.rawValue))
    }
    let own = carbon_family_font(family)
    return found.isEmpty && own != 0 ? [(font: own, style: Int16(0))] : found
}

/// The font of a family nearest a style, and the style it has.
private func font(of family: Int16, style: Int16) -> (font: UInt32, style: Int16)? {
    if let instance = catalog.instance(of: family, style: TextStyle(rawValue: UInt8(truncatingIfNeeded: style))) {
        let font = reference(instance.font)
        if font != 0 { return (font, Int16(instance.style.rawValue)) }
    }
    return fonts(of: family).first
}

/// For FMGetFontFromFontFamilyInstance.
@c @implementation
public func carbon_family_instance_font(_ family: Int16, _ style: Int16, _ font: UnsafeMutablePointer<UInt32>?,
                                        _ intrinsic: UnsafeMutablePointer<Int16>?) -> Bool {
    guard let found = PerryCarbon.font(of: family, style: style) else { return false }
    font?.pointee = found.font
    intrinsic?.pointee = found.style
    return true
}

/// ATSUI's fonts: the installed ones, in the catalog's order, each an
/// FMFont when asked for.
func atsuInstalledFonts() -> [(family: String, reference: () -> UInt32)] {
    catalog.members.map { member in (member.family, { reference(member.font) }) }
}

// MARK: - Iterators

private let noSuchFont = Int32(MacError.parameter.osErr)

/// What an iterator goes over.
private enum FontIteration {
    case families(FontIterator<Int16>)
    case fonts(FontIterator<FontFinder.Entry>)
    case instances(FontIterator<(font: UInt32, style: Int16)>)
}

private struct FontIterators {
    var open: [UInt32: FontIteration] = [:]
    var last: UInt32 = 0
}

private let iterators = Mutex(FontIterators())

/// An iterator's first two words: a mark, and which iteration it is.
private let iteratorMark: UInt32 = 0x464D_6974      // 'FMit'

private func begin(_ iterator: UnsafeMutableRawPointer?, _ iteration: FontIteration) -> Int32 {
    guard let iterator else { return Int32(MacError.parameter.osErr) }
    let number = iterators.withLock { state -> UInt32 in
        state.last &+= 1
        state.open[state.last] = iteration
        return state.last
    }
    iterator.storeBytes(of: iteratorMark, as: UInt32.self)
    iterator.storeBytes(of: number, toByteOffset: 4, as: UInt32.self)
    return 0
}

private func number(of iterator: UnsafeMutableRawPointer?) -> UInt32? {
    guard let iterator, iterator.load(as: UInt32.self) == iteratorMark else { return nil }
    return iterator.load(fromByteOffset: 4, as: UInt32.self)
}

private func end(_ iterator: UnsafeMutableRawPointer?) -> Int32 {
    guard let iterator, let number = number(of: iterator),
          iterators.withLock({ $0.open.removeValue(forKey: number) }) != nil else { return Int32(MacError.parameter.osErr) }
    iterator.storeBytes(of: 0, as: UInt32.self)
    return 0
}

private func restart(_ iterator: UnsafeMutableRawPointer?, _ iteration: FontIteration) -> Int32 {
    guard let number = number(of: iterator) else { return Int32(MacError.parameter.osErr) }
    return iterators.withLock { state in
        guard state.open[number] != nil else { return Int32(MacError.parameter.osErr) }
        state.open[number] = iteration
        return 0
    }
}

/// The next of an iteration: nil, and the error to give, where there is
/// none.
private func advance<Item>(_ iterator: UnsafeMutableRawPointer?, _ status: inout Int32,
                           _ next: (inout FontIteration) -> Item?) -> Item? {
    status = Int32(MacError.parameter.osErr)
    guard let number = number(of: iterator) else { return nil }
    return iterators.withLock { state in
        guard var iteration = state.open[number] else { return nil }
        let item = next(&iteration)
        state.open[number] = iteration
        status = item == nil ? FontManager.iterationCompleted : 0
        return item
    }
}

/// Every installed font file.
private func allFonts() -> FontIteration { .fonts(FontIterator(catalog.fonts)) }

/// OSStatus FMCreateFontFamilyIterator(const FMFilter *, void *refCon,
/// OptionBits, FMFontFamilyIterator *): over every family installed,
/// whatever the scope asked for, a filter not applied.
@c(_FMCreateFontFamilyIterator)
public func FMCreateFontFamilyIterator(_ filter: UnsafeRawPointer?, _ refCon: UnsafeMutableRawPointer?, _ options: UInt32,
                                       _ iterator: UnsafeMutableRawPointer?) -> Int32 {
    begin(iterator, .families(FontIterator(catalog.families)))
}

@c(_FMDisposeFontFamilyIterator)
public func FMDisposeFontFamilyIterator(_ iterator: UnsafeMutableRawPointer?) -> Int32 { end(iterator) }

@c(_FMResetFontFamilyIterator)
public func FMResetFontFamilyIterator(_ filter: UnsafeRawPointer?, _ refCon: UnsafeMutableRawPointer?, _ options: UInt32,
                                      _ iterator: UnsafeMutableRawPointer?) -> Int32 {
    restart(iterator, .families(FontIterator(catalog.families)))
}

/// OSStatus FMGetNextFontFamily(FMFontFamilyIterator *, FMFontFamily *):
/// kFMIterationCompleted after the last.
@c(_FMGetNextFontFamily)
public func FMGetNextFontFamily(_ iterator: UnsafeMutableRawPointer?, _ family: UnsafeMutablePointer<Int16>?) -> Int32 {
    var status: Int32 = 0
    let found = advance(iterator, &status) { iteration -> Int16? in
        guard case .families(var families) = iteration else { return nil }
        defer { iteration = .families(families) }
        return families.next()
    }
    if let found { family?.pointee = found }
    return status
}

/// OSStatus FMCreateFontIterator(const FMFilter *, void *refCon, OptionBits,
/// FMFontIterator *): over every font installed.
@c(_FMCreateFontIterator)
public func FMCreateFontIterator(_ filter: UnsafeRawPointer?, _ refCon: UnsafeMutableRawPointer?, _ options: UInt32,
                                 _ iterator: UnsafeMutableRawPointer?) -> Int32 {
    begin(iterator, allFonts())
}

@c(_FMDisposeFontIterator)
public func FMDisposeFontIterator(_ iterator: UnsafeMutableRawPointer?) -> Int32 { end(iterator) }

@c(_FMResetFontIterator)
public func FMResetFontIterator(_ filter: UnsafeRawPointer?, _ refCon: UnsafeMutableRawPointer?, _ options: UInt32,
                                _ iterator: UnsafeMutableRawPointer?) -> Int32 {
    restart(iterator, allFonts())
}

@c(_FMGetNextFont)
public func FMGetNextFont(_ iterator: UnsafeMutableRawPointer?, _ font: UnsafeMutablePointer<UInt32>?) -> Int32 {
    var status: Int32 = 0
    let found = advance(iterator, &status) { iteration -> UInt32? in
        guard case .fonts(var files) = iteration else { return nil }
        defer { iteration = .fonts(files) }
        // A file that isn't a font any more is passed over.
        while let file = files.next() {
            let font = reference(file)
            if font != 0 { return font }
        }
        return nil
    }
    if let found { font?.pointee = found }
    return status
}

/// OSStatus FMCreateFontFamilyInstanceIterator(FMFontFamily,
/// FMFontFamilyInstanceIterator *): over a family's fonts, each with its
/// style and, being an outline font, a size of 0.
@c(_FMCreateFontFamilyInstanceIterator)
public func FMCreateFontFamilyInstanceIterator(_ family: Int16, _ iterator: UnsafeMutableRawPointer?) -> Int32 {
    guard catalog.isFamily(family) else { return FontManager.invalidFontFamily }
    return begin(iterator, .instances(FontIterator(fonts(of: family))))
}

@c(_FMDisposeFontFamilyInstanceIterator)
public func FMDisposeFontFamilyInstanceIterator(_ iterator: UnsafeMutableRawPointer?) -> Int32 { end(iterator) }

@c(_FMResetFontFamilyInstanceIterator)
public func FMResetFontFamilyInstanceIterator(_ family: Int16, _ iterator: UnsafeMutableRawPointer?) -> Int32 {
    guard catalog.isFamily(family) else { return FontManager.invalidFontFamily }
    return restart(iterator, .instances(FontIterator(fonts(of: family))))
}

@c(_FMGetNextFontFamilyInstance)
public func FMGetNextFontFamilyInstance(_ iterator: UnsafeMutableRawPointer?, _ font: UnsafeMutablePointer<UInt32>?,
                                        _ style: UnsafeMutablePointer<Int16>?, _ size: UnsafeMutablePointer<Int16>?) -> Int32 {
    var status: Int32 = 0
    let found = advance(iterator, &status) { iteration -> (font: UInt32, style: Int16)? in
        guard case .instances(var instances) = iteration else { return nil }
        defer { iteration = .instances(instances) }
        return instances.next()
    }
    if let found {
        font?.pointee = found.font
        style?.pointee = found.style
        size?.pointee = 0
    }
    return status
}

// MARK: - Families

/// FMFontFamily FMGetFontFamilyFromName(ConstStr255Param):
/// kInvalidFontFamily (-1) for a name with no family.
@c(_FMGetFontFamilyFromName)
public func FMGetFontFamilyFromName(_ name: UnsafePointer<UInt8>?) -> Int16 {
    guard let name, name.pointee > 0 else { return -1 }
    return catalog.number(ofFamilyNamed: MacRoman.decode(UnsafeBufferPointer(start: name + 1, count: Int(name.pointee)))) ?? -1
}

/// The fonts never change while a program runs: one generation.
private let generation: UInt32 = 1

@c(_FMGetGeneration) public func FMGetGeneration() -> UInt32 { generation }

@c(_FMGetFontFamilyGeneration)
public func FMGetFontFamilyGeneration(_ family: Int16, _ result: UnsafeMutablePointer<UInt32>?) -> Int32 {
    guard catalog.isFamily(family) else { return FontManager.invalidFontFamily }
    result?.pointee = generation
    return 0
}

/// OSStatus FMGetFontFamilyResource(FMFontFamily, FMFontStyle, FMFontSize,
/// ByteCount, void *, ByteCount *): a family's 'FOND' resource, which the
/// font files here haven't.
@c(_FMGetFontFamilyResource)
public func FMGetFontFamilyResource(_ family: Int16, _ style: Int16, _ size: Int16, _ bufferSize: Int, _ buffer: UnsafeMutableRawPointer?,
                                    _ actual: UnsafeMutablePointer<Int>?) -> Int32 {
    actual?.pointee = 0
    guard catalog.isFamily(family) else { return FontManager.invalidFontFamily }
    return Int32(MacError.resourceNotFound.osErr)
}

/// OSStatus FMFontGetCGFontRefFromFontFamilyInstance(FMFontFamily,
/// FMFontStyle, CGFontRef *, FMFontStyle *): the caller's to release.
@c(_FMFontGetCGFontRefFromFontFamilyInstance)
public func FMFontGetCGFontRefFromFontFamilyInstance(_ family: Int16, _ style: Int16, _ result: UnsafeMutablePointer<UnsafeMutableRawPointer?>?,
                                                     _ intrinsic: UnsafeMutablePointer<Int16>?) -> Int32 {
    result?.pointee = nil
    // memFullErr is what Mac OS X 10.5 gives a family that is none.
    guard catalog.isFamily(family) else { return Int32(MacError.memoryFull.osErr) }
    guard let found = font(of: family, style: style), let made = carbon_font_cgfont(found.font) else { return FontManager.invalidFont }
    result?.pointee = made
    intrinsic?.pointee = found.style
    return 0
}

// MARK: - Fonts

private func tables(of font: UInt32) -> (data: UnsafeRawBufferPointer, directory: Int)? {
    var data: UnsafePointer<UInt8>?
    var length = 0
    var directory: UInt32 = 0
    guard carbon_font_tables(font, &data, &length, &directory), let data, Int(directory) + 12 <= length else { return nil }
    return (UnsafeRawBufferPointer(start: data, count: length), Int(directory))
}

private func big16(_ bytes: UnsafeRawBufferPointer, _ at: Int) -> Int { Int(bytes[at]) << 8 | Int(bytes[at + 1]) }
private func big32(_ bytes: UnsafeRawBufferPointer, _ at: Int) -> UInt32 {
    UInt32(bytes[at]) << 24 | UInt32(bytes[at + 1]) << 16 | UInt32(bytes[at + 2]) << 8 | UInt32(bytes[at + 3])
}

@c(_FMGetFontGeneration)
public func FMGetFontGeneration(_ font: UInt32, _ result: UnsafeMutablePointer<UInt32>?) -> Int32 {
    guard tables(of: font) != nil else { return noSuchFont }
    result?.pointee = generation
    return 0
}

/// OSStatus FMGetFontFormat(FMFont, FourCharCode *): 'true' for TrueType
/// outlines, 'typ1' for PostScript ones.
@c(_FMGetFontFormat)
public func FMGetFontFormat(_ font: UInt32, _ format: UnsafeMutablePointer<UInt32>?) -> Int32 {
    guard let (data, directory) = tables(of: font) else { return noSuchFont }
    format?.pointee = FontManager.format(scalerType: FourCharCode(rawValue: big32(data, directory))).rawValue
    return 0
}

/// OSStatus FMGetFontTableDirectory(FMFont, ByteCount, void *, ByteCount *):
/// the font's table directory, as much as fits, and its whole size.
@c(_FMGetFontTableDirectory)
public func FMGetFontTableDirectory(_ font: UInt32, _ length: Int, _ buffer: UnsafeMutableRawPointer?, _ actual: UnsafeMutablePointer<Int>?) -> Int32 {
    actual?.pointee = 0
    guard let (data, directory) = tables(of: font) else { return noSuchFont }
    let size = 12 + big16(data, directory + 4) * 16
    guard directory + size <= data.count else { return FontManager.fontTableAccess }
    actual?.pointee = size
    if let buffer { buffer.copyMemory(from: data.baseAddress! + directory, byteCount: min(size, max(length, 0))) }
    return 0
}

/// OSStatus FMGetFontTable(FMFont, FourCharCode, ByteOffset, ByteCount,
/// void *, ByteCount *): a table's bytes from an offset, and its whole
/// size; paramErr, and nothing copied, for more bytes than it has there.
@c(_FMGetFontTable)
public func FMGetFontTable(_ font: UInt32, _ tag: UInt32, _ offset: Int, _ length: Int, _ buffer: UnsafeMutableRawPointer?,
                           _ actual: UnsafeMutablePointer<Int>?) -> Int32 {
    actual?.pointee = 0
    guard let (data, directory) = tables(of: font) else { return noSuchFont }
    let count = big16(data, directory + 4)
    guard directory + 12 + count * 16 <= data.count else { return FontManager.fontTableAccess }
    for index in 0 ..< count {
        let record = directory + 12 + index * 16
        guard big32(data, record) == tag else { continue }
        let start = Int(big32(data, record + 8)), extent = Int(big32(data, record + 12))
        guard start + extent <= data.count else { return FontManager.fontTableAccess }
        actual?.pointee = extent
        guard let buffer else { return 0 }
        guard let wanted = try? FontManager.tableRange(size: extent, offset: offset, length: length) else { return Int32(MacError.parameter.osErr) }
        if !wanted.isEmpty { buffer.copyMemory(from: data.baseAddress! + start + wanted.lowerBound, byteCount: wanted.count) }
        return 0
    }
    return FontManager.fontTableAccess
}

/// A font's file as an FSSpec.
private func container(of font: UInt32, _ spec: UnsafeMutablePointer<FSSpec>?) -> Int32 {
    var path = [CChar](repeating: 0, count: 4097)
    guard carbon_font_file(font, &path, path.count) else { return FontManager.fontContainerAccess }
    store(fileSystem.spec(forPath: String(cString: path)), in: spec)
    return 0
}

@c(_FMGetFontContainer)
public func FMGetFontContainer(_ font: UInt32, _ spec: UnsafeMutablePointer<FSSpec>?) -> Int32 {
    guard tables(of: font) != nil else { return noSuchFont }
    return container(of: font, spec)
}

@c(_FMGetFontContainerFromFontFamilyInstance)
public func FMGetFontContainerFromFontFamilyInstance(_ family: Int16, _ style: Int16, _ size: Int16, _ spec: UnsafeMutablePointer<FSSpec>?) -> Int32 {
    guard catalog.isFamily(family) else { return FontManager.invalidFontFamily }
    guard let found = font(of: family, style: style) else { return FontManager.fontContainerAccess }
    return container(of: found.font, spec)
}

/// OSStatus FMGetFontFamilyInstanceFromFont(FMFont, FMFontFamily *,
/// FMFontStyle *): the family a font is of, and the style it has in it.
@c(_FMGetFontFamilyInstanceFromFont)
public func FMGetFontFamilyInstanceFromFont(_ font: UInt32, _ family: UnsafeMutablePointer<Int16>?, _ style: UnsafeMutablePointer<Int16>?) -> Int32 {
    guard tables(of: font) != nil else { return noSuchFont }
    // A font from memory is the one font of its own family.
    let instance = entry(of: font).flatMap { catalog.instance(of: $0) }
    family?.pointee = instance?.family ?? carbon_font_family_number(font)
    style?.pointee = Int16(instance?.style.rawValue ?? 0)
    return 0
}

// MARK: - The switches

/// void SetOutlinePreferred(Boolean): every font here is an outline one.
@c(_SetOutlinePreferred) public func SetOutlinePreferred(_ preferred: UInt8) { fontManager.outlinePreferred = preferred != 0 }
@c(_GetOutlinePreferred) public func GetOutlinePreferred() -> UInt8 { fontManager.outlinePreferred ? 1 : 0 }

/// void SetPreserveGlyph(Boolean): glyphs are never squeezed to a line's
/// height here.
@c(_SetPreserveGlyph) public func SetPreserveGlyph(_ preserve: UInt8) { fontManager.preserveGlyph = preserve != 0 }
@c(_GetPreserveGlyph) public func GetPreserveGlyph() -> UInt8 { fontManager.preserveGlyph ? 1 : 0 }

/// void SetFractEnable(Boolean) and SetFScaleDisable(Boolean): kept; text
/// is measured in whole pixels and fonts are drawn at the size asked.
@c(_SetFractEnable) public func SetFractEnable(_ enable: UInt8) { fontManager.fractionalWidths = enable != 0 }
@c(_SetFScaleDisable) public func SetFScaleDisable(_ disable: UInt8) { fontManager.scalingDisabled = disable != 0 }

/// OSStatus SetAntiAliasedTextEnabled(Boolean, SInt16 minFontSize).
@c(_SetAntiAliasedTextEnabled)
public func SetAntiAliasedTextEnabled(_ enable: UInt8, _ minimum: Int16) -> Int32 {
    fontManager.setAntiAliasing(enabled: enable != 0, minimumSize: minimum)
    return 0
}

@c(_IsAntiAliasedTextEnabled)
public func IsAntiAliasedTextEnabled(_ minimum: UnsafeMutablePointer<Int16>?) -> UInt8 {
    let (enabled, size) = fontManager.antiAliasing
    minimum?.pointee = size
    return enabled ? 1 : 0
}

@c(_GetDefFontSize) public func GetDefFontSize() -> Int16 { LMGetSysFontSize() == 0 ? 12 : LMGetSysFontSize() }
@c(_GetAppFont) public func GetAppFont() -> Int16 { LMGetApFontID() }

// MARK: - What QuickDraw asks

/// The current port's font, size and style.
private func currentText() -> (family: Int16, size: Int16, style: TextStyle) {
    let record = carbon_current_port().pointee
    return (record.textFont, record.textSize, TextStyle(rawValue: UInt8(truncatingIfNeeded: record.textFace)))
}

/// Boolean RealFont(short fontNum, short size): whether a family has the
/// size: any, for an outline font.
@c(_RealFont)
public func RealFont(_ family: Int16, _ size: Int16) -> UInt8 {
    guard catalog.isFamily(family) else { return 0 }
    return carbon_family_font(family) != 0 || manager(for: family).realFont(family: family, size: size) ? 1 : 0
}

/// Boolean IsOutline(Point numer, Point denom): whether the current port's
/// text is drawn from outlines.
@c(_IsOutline)
public func IsOutline(_ numer: Point, _ denom: Point) -> UInt8 {
    let family = currentText().family
    return manager(for: family).isOutline(family: family) ? 1 : 0
}

/// OSErr FetchFontInfo(SInt16 fontID, SInt16 fontSize, SInt16 fontStyle,
/// FontInfo *): GetFontInfo for a font that isn't a port's.
@c(_FetchFontInfo)
public func FetchFontInfo(_ family: Int16, _ size: Int16, _ style: Int16, _ info: UnsafeMutablePointer<FontInfo>?) -> Int16 {
    guard let info else { return MacError.parameter.osErr }
    let metrics = manager(for: family).fontInfo(family: family, size: size, style: TextStyle(rawValue: UInt8(truncatingIfNeeded: style)))
    info.pointee = FontInfo(ascent: metrics.ascent, descent: metrics.descent, widMax: metrics.widMax, leading: metrics.leading)
    return 0
}

/// The Font Manager's width table for the last font asked about, and the
/// record FMSwapFont answers with.
private struct FontAnswers {
    var widths: UInt = 0
    var output: UInt = 0
}

private let answers = Mutex(FontAnswers())

/// A width table as a program here reads it: C's WidthTable, in a handle
/// the size Mac OS X's is.
private func bytes(of table: FontManager.WidthTable) -> [UInt8] {
    var bytes: [UInt8] = []
    func put<Value: FixedWidthInteger>(_ value: Value) { withUnsafeBytes(of: value) { bytes.append(contentsOf: $0) } }
    for width in table.widths { put(width.rawValue) }
    put(Int(0))                                     // tabFont
    put(Int(0)); put(Int(0))                        // sExtra, style
    put(table.family); put(table.size); put(Int16(table.style.rawValue)); put(Int16(0))
    put(table.numer.v); put(table.numer.h); put(table.denom.v); put(table.denom.h)
    put(table.family)                               // aFID
    put(Int(0))                                     // fHand
    put(UInt8(0)); put(table.style.rawValue)        // usedFam, aFace
    for _ in 0 ..< 4 { put(Int16(0x0100)) }         // vOutput, hOutput, vFactor, hFactor
    put(table.size <= 0 ? Int16(12) : table.size)   // aSize
    put(Int16(FontManager.WidthTable.handleSize))   // tabSize
    return bytes + [UInt8](repeating: 0, count: max(0, FontManager.WidthTable.handleSize - bytes.count))
}

/// void FontMetrics(FMetricRecPtr): the current port's font's measures in
/// Fixed, and its width table.
@c(_FontMetrics)
public func FontMetrics(_ record: UnsafeMutableRawPointer?) {
    guard let record else { return }
    let (family, size, style) = currentText()
    let manager = manager(for: family)
    let metrics = manager.fontInfo(family: family, size: size, style: style)
    for (index, value) in [metrics.ascent, metrics.descent, metrics.leading, metrics.widMax].enumerated() {
        record.storeBytes(of: Int32(value) << 16, toByteOffset: index * 4, as: Int32.self)
    }
    let table = bytes(of: manager.widthTable(family: family, size: size, style: style))
    let handle = answers.withLock { state -> UInt in
        if let handle = UnsafeMutableRawPointer(bitPattern: state.widths), Handles.set(handle, to: table) { return state.widths }
        state.widths = UInt(bitPattern: Handles.make(table))
        return state.widths
    }
    record.storeBytes(of: UnsafeMutableRawPointer(bitPattern: handle), toByteOffset: 16, as: UnsafeMutableRawPointer?.self)
}

/// FMOutPtr FMSwapFont(const FMInput *): what QuickDraw needs to draw a
/// family at a size in a style: the pixels each style adds, and the font's
/// measures. The record is the Font Manager's, overwritten by the next call.
@c(_FMSwapFont)
public func FMSwapFont(_ input: UnsafeRawPointer?) -> UnsafeMutableRawPointer? {
    guard let input else { return nil }
    let family = input.loadUnaligned(as: Int16.self), size = input.loadUnaligned(fromByteOffset: 2, as: Int16.self)
    let style = TextStyle(rawValue: input.load(fromByteOffset: 4, as: UInt8.self))
    let output = manager(for: family).swapFont(family: family, size: size, style: style)
    var bytes: [UInt8] = [0, 0]                                                         // errNum
    withUnsafeBytes(of: UnsafeMutableRawPointer?.none) { bytes.append(contentsOf: $0) } // fontHandle: none, as on Mac OS X
    bytes += [output.boldPixels, output.italicPixels, output.underlineOffset, output.underlineShadow, output.underlineThickness,
              output.shadowPixels, UInt8(bitPattern: output.extra), output.ascent, output.descent, output.widMax,
              UInt8(bitPattern: output.leading), output.curStyle.rawValue]
    for value in [output.numer.v, output.numer.h, output.denom.v, output.denom.h] {
        withUnsafeBytes(of: value) { bytes.append(contentsOf: $0) }
    }
    let address = answers.withLock { state -> UInt in
        if state.output == 0 { state.output = UInt(bitPattern: UnsafeMutableRawPointer.allocate(byteCount: 64, alignment: 8)) }
        return state.output
    }
    guard let record = UnsafeMutableRawPointer(bitPattern: address) else { return nil }
    bytes.withUnsafeBytes { record.copyMemory(from: $0.baseAddress!, byteCount: $0.count) }
    return record
}

/// OSErr OutlineMetrics(short byteCount, const void *textPtr, Point numer,
/// Point denom, short *yMax, short *yMin, FixedPtr awArray, FixedPtr
/// lsbArray, RectPtr boundsArray): each character's advance, left side
/// bearing and box, and the highest and lowest of them. An error for a font
/// that isn't an outline one.
@c(_OutlineMetrics)
public func OutlineMetrics(_ count: Int16, _ text: UnsafeRawPointer?, _ numer: Point, _ denom: Point, _ yMax: UnsafeMutablePointer<Int16>?,
                           _ yMin: UnsafeMutablePointer<Int16>?, _ advances: UnsafeMutablePointer<Int32>?, _ bearings: UnsafeMutablePointer<Int32>?,
                           _ bounds: UnsafeMutablePointer<Rect>?) -> Int16 {
    guard let text, count >= 0 else { return MacError.parameter.osErr }
    let (family, size, _) = currentText()
    let characters = MacRoman.decode(UnsafeBufferPointer(start: text.assumingMemoryBound(to: UInt8.self), count: Int(count))).unicodeScalars
    guard let metrics = manager(for: family).outlineMetrics(characters, family: family, size: size,
                                                           numer: GraphiteCore.Point(v: numer.v, h: numer.h),
                                                           denom: GraphiteCore.Point(v: denom.v, h: denom.h)) else { return MacError.parameter.osErr }
    for index in metrics.bounds.indices {
        advances?[index] = metrics.advances[index].rawValue
        bearings?[index] = metrics.leftSideBearings[index].rawValue
        let box = metrics.bounds[index]
        bounds?[index] = Rect(top: box.top, left: box.left, bottom: box.bottom, right: box.right)
    }
    yMax?.pointee = metrics.yMax
    yMin?.pointee = metrics.yMin
    return 0
}

/// void QDTextBounds(short byteCount, const void *textAddr, Rect *bounds):
/// the box the current port's text would ink, from a pen at (0, 0).
@c(_QDTextBounds)
public func QDTextBounds(_ count: Int16, _ text: UnsafeRawPointer?, _ bounds: UnsafeMutablePointer<Rect>?) {
    guard let bounds else { return }
    bounds.pointee = Rect(top: 0, left: 0, bottom: 0, right: 0)
    guard let text, count > 0 else { return }
    let (family, size, _) = currentText()
    let characters = MacRoman.decode(UnsafeBufferPointer(start: text.assumingMemoryBound(to: UInt8.self), count: Int(count))).unicodeScalars
    let box = manager(for: family).textBounds(characters, family: family, size: size)
    bounds.pointee = Rect(top: box.top, left: box.left, bottom: box.bottom, right: box.right)
}
