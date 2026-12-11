import CPerryCarbon
import Graphite2D
import GraphiteCore
import GraphiteText
import Synchronization

// The Font Manager: what QuickDraw asked of it (RealFont, FMSwapFont,
// FontMetrics, OutlineMetrics), its switches, and Mac OS X's own calls, which
// list the fonts installed and read them.
//
// A family is a QuickDraw font number: a classic one (20 is Times), drawn in
// the installed family of its name or the one most like it, or the number of
// a font activated or found by name. Its fonts are the font files of that
// family's name in the system's font folders, each an FMFont with the style
// its file says it has.

// MARK: - Families and their fonts

/// A font file's style, as QuickDraw's: bold (1) and italic (2).
private func style(of entry: FontFinder.Entry) -> Int16 {
    let words = entry.style.lowercased()
    var style: Int16 = 0
    if words.contains("bold") || words.contains("black") || words.contains("heavy") { style |= 1 }
    if words.contains("italic") || words.contains("oblique") { style |= 2 }
    return style
}

/// The name of the installed family a font number is drawn in; nil for a
/// number with no family, or one drawn in the built-in font.
private func installedFamily(_ family: Int16) -> String? {
    let own = carbon_family_font(family)
    if own != 0 {
        var name = [CChar](repeating: 0, count: 256)
        guard carbon_font_family(own, &name, name.count) else { return nil }
        return String(cString: name)
    }
    guard installed.name(of: family) != nil else { return nil }
    return (installed.face(family: family) as? FreeTypeFace)?.familyName
}

/// The fonts of a family: each font file's face of the family's name, and
/// its style. A font from memory is its family's one font.
private func fonts(of family: Int16) -> [(font: UInt32, style: Int16)] {
    guard let name = installedFamily(family)?.lowercased() else { return [] }
    // One font a style: the first file of it, by path.
    var found: [(font: UInt32, style: Int16)] = []
    for entry in fontFinder.fonts.filter({ $0.family.lowercased() == name }).sorted(by: { $0.path < $1.path }) {
        let has = style(of: entry)
        guard !found.contains(where: { $0.style == has }) else { continue }
        let font = entry.path.withCString { carbon_font_reference($0, Int32(entry.index)) }
        if font != 0 { found.append((font, has)) }
    }
    let own = carbon_family_font(family)
    if found.isEmpty, own != 0 { found.append((own, 0)) }
    return found.sorted { $0.style < $1.style }
}

/// Whether a font number is a family's.
private func isFamily(_ family: Int16) -> Bool {
    carbon_family_font(family) != 0 || installed.name(of: family) != nil
}

/// The font of a family nearest a style: the one with its bold and italic,
/// else the plain one, else any.
private func font(of family: Int16, style: Int16) -> (font: UInt32, style: Int16)? {
    let all = fonts(of: family)
    return all.first { $0.style == style & 3 } ?? all.first { $0.style == 0 } ?? all.first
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

/// A family's number by its name: a classic one, or that of an installed
/// font; 0 for a name with no font.
private func familyNumber(_ name: String) -> Int16 {
    installed.number(of: name) ?? name.withCString { carbon_family_number($0) }
}

/// The classic families that have a font here, by number.
private func classicFamilies() -> [Int16] {
    FontRegistry.classicFamilies.keys.sorted().filter { installedFamily($0) != nil }
}

/// Every family's number: the classic ones, then each installed family's
/// in the order of their names.
private func allFamilies() -> [Int16] {
    var seen = Set<String>(), numbers = classicFamilies()
    var listed = Set(numbers)
    for entry in fontFinder.fonts.sorted(by: { $0.family.lowercased() < $1.family.lowercased() }) {
        guard seen.insert(entry.family.lowercased()).inserted else { continue }
        let number = familyNumber(entry.family)
        if number != 0, listed.insert(number).inserted { numbers.append(number) }
    }
    return numbers
}

/// Every installed font.
private func allFonts() -> [UInt32] {
    fontFinder.fonts.compactMap { entry in
        let font = entry.path.withCString { carbon_font_reference($0, Int32(entry.index)) }
        return font == 0 ? nil : font
    }
}

// MARK: - Iterators

private let kFMIterationCompleted: Int32 = -980
private let kFMInvalidFontFamilyErr: Int32 = -981
private let kFMInvalidFontErr: Int32 = -982
/// What Mac OS X 10.5 answers for an FMFont that is none.
private let noSuchFont = Int32(MacError.parameter.osErr)
private let kFMFontTableAccessErr: Int32 = -984
private let kFMFontContainerAccessErr: Int32 = -985

/// What an iterator goes over, and how far it has gone.
private struct FontIteration {
    var families: [Int16] = []
    var fonts: [(font: UInt32, style: Int16)] = []
    var next = 0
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

/// The next of an iteration, or the error to give.
private func advance<Item>(_ iterator: UnsafeMutableRawPointer?, _ item: (FontIteration) -> Item?) -> Result<Item, MacStatus> {
    guard let number = number(of: iterator) else { return .failure(MacStatus(Int32(MacError.parameter.osErr))) }
    return iterators.withLock { state in
        guard let iteration = state.open[number] else { return .failure(MacStatus(Int32(MacError.parameter.osErr))) }
        guard let found = item(iteration) else { return .failure(MacStatus(kFMIterationCompleted)) }
        state.open[number]?.next += 1
        return .success(found)
    }
}

private struct MacStatus: Error {
    var status: Int32
    init(_ status: Int32) { self.status = status }
}

/// OSStatus FMCreateFontFamilyIterator(const FMFilter *, void *refCon,
/// OptionBits, FMFontFamilyIterator *): over every family installed,
/// whatever the scope asked for, a filter not applied.
@c(_FMCreateFontFamilyIterator)
public func FMCreateFontFamilyIterator(_ filter: UnsafeRawPointer?, _ refCon: UnsafeMutableRawPointer?, _ options: UInt32,
                                       _ iterator: UnsafeMutableRawPointer?) -> Int32 {
    begin(iterator, FontIteration(families: allFamilies()))
}

@c(_FMDisposeFontFamilyIterator)
public func FMDisposeFontFamilyIterator(_ iterator: UnsafeMutableRawPointer?) -> Int32 { end(iterator) }

@c(_FMResetFontFamilyIterator)
public func FMResetFontFamilyIterator(_ filter: UnsafeRawPointer?, _ refCon: UnsafeMutableRawPointer?, _ options: UInt32,
                                      _ iterator: UnsafeMutableRawPointer?) -> Int32 {
    restart(iterator, FontIteration(families: allFamilies()))
}

/// OSStatus FMGetNextFontFamily(FMFontFamilyIterator *, FMFontFamily *):
/// kFMIterationCompleted after the last.
@c(_FMGetNextFontFamily)
public func FMGetNextFontFamily(_ iterator: UnsafeMutableRawPointer?, _ family: UnsafeMutablePointer<Int16>?) -> Int32 {
    switch advance(iterator, { $0.next < $0.families.count ? $0.families[$0.next] : nil }) {
    case .success(let found):
        family?.pointee = found
        return 0
    case .failure(let error): return error.status
    }
}

/// OSStatus FMCreateFontIterator(const FMFilter *, void *refCon, OptionBits,
/// FMFontIterator *): over every font installed.
@c(_FMCreateFontIterator)
public func FMCreateFontIterator(_ filter: UnsafeRawPointer?, _ refCon: UnsafeMutableRawPointer?, _ options: UInt32,
                                 _ iterator: UnsafeMutableRawPointer?) -> Int32 {
    begin(iterator, FontIteration(fonts: allFonts().map { ($0, 0) }))
}

@c(_FMDisposeFontIterator)
public func FMDisposeFontIterator(_ iterator: UnsafeMutableRawPointer?) -> Int32 { end(iterator) }

@c(_FMResetFontIterator)
public func FMResetFontIterator(_ filter: UnsafeRawPointer?, _ refCon: UnsafeMutableRawPointer?, _ options: UInt32,
                                _ iterator: UnsafeMutableRawPointer?) -> Int32 {
    restart(iterator, FontIteration(fonts: allFonts().map { ($0, 0) }))
}

@c(_FMGetNextFont)
public func FMGetNextFont(_ iterator: UnsafeMutableRawPointer?, _ font: UnsafeMutablePointer<UInt32>?) -> Int32 {
    switch advance(iterator, { $0.next < $0.fonts.count ? $0.fonts[$0.next].font : nil }) {
    case .success(let found):
        font?.pointee = found
        return 0
    case .failure(let error): return error.status
    }
}

/// OSStatus FMCreateFontFamilyInstanceIterator(FMFontFamily,
/// FMFontFamilyInstanceIterator *): over a family's fonts, each with its
/// style and, being an outline font, a size of 0.
@c(_FMCreateFontFamilyInstanceIterator)
public func FMCreateFontFamilyInstanceIterator(_ family: Int16, _ iterator: UnsafeMutableRawPointer?) -> Int32 {
    guard isFamily(family) else { return kFMInvalidFontFamilyErr }
    return begin(iterator, FontIteration(fonts: fonts(of: family)))
}

@c(_FMDisposeFontFamilyInstanceIterator)
public func FMDisposeFontFamilyInstanceIterator(_ iterator: UnsafeMutableRawPointer?) -> Int32 { end(iterator) }

@c(_FMResetFontFamilyInstanceIterator)
public func FMResetFontFamilyInstanceIterator(_ family: Int16, _ iterator: UnsafeMutableRawPointer?) -> Int32 {
    guard isFamily(family) else { return kFMInvalidFontFamilyErr }
    return restart(iterator, FontIteration(fonts: fonts(of: family)))
}

@c(_FMGetNextFontFamilyInstance)
public func FMGetNextFontFamilyInstance(_ iterator: UnsafeMutableRawPointer?, _ font: UnsafeMutablePointer<UInt32>?,
                                        _ style: UnsafeMutablePointer<Int16>?, _ size: UnsafeMutablePointer<Int16>?) -> Int32 {
    switch advance(iterator, { $0.next < $0.fonts.count ? $0.fonts[$0.next] : nil }) {
    case .success(let found):
        font?.pointee = found.font
        style?.pointee = found.style
        size?.pointee = 0
        return 0
    case .failure(let error): return error.status
    }
}

// MARK: - Families

/// FMFontFamily FMGetFontFamilyFromName(ConstStr255Param):
/// kInvalidFontFamily (-1) for a name with no family.
@c(_FMGetFontFamilyFromName)
public func FMGetFontFamilyFromName(_ name: UnsafePointer<UInt8>?) -> Int16 {
    guard let name, name.pointee > 0 else { return -1 }
    let number = familyNumber(MacRoman.decode(UnsafeBufferPointer(start: name + 1, count: Int(name.pointee))))
    return number == 0 ? -1 : number
}

/// The fonts never change while a program runs: one generation.
private let generation: UInt32 = 1

@c(_FMGetGeneration) public func FMGetGeneration() -> UInt32 { generation }

@c(_FMGetFontFamilyGeneration)
public func FMGetFontFamilyGeneration(_ family: Int16, _ result: UnsafeMutablePointer<UInt32>?) -> Int32 {
    guard isFamily(family) else { return kFMInvalidFontFamilyErr }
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
    guard isFamily(family) else { return kFMInvalidFontFamilyErr }
    return Int32(MacError.resourceNotFound.osErr)
}

/// OSStatus FMFontGetCGFontRefFromFontFamilyInstance(FMFontFamily,
/// FMFontStyle, CGFontRef *, FMFontStyle *): the caller's to release.
@c(_FMFontGetCGFontRefFromFontFamilyInstance)
public func FMFontGetCGFontRefFromFontFamilyInstance(_ family: Int16, _ style: Int16, _ result: UnsafeMutablePointer<UnsafeMutableRawPointer?>?,
                                                     _ intrinsic: UnsafeMutablePointer<Int16>?) -> Int32 {
    result?.pointee = nil
    // memFullErr is what Mac OS X 10.5 gives a family that is none.
    guard isFamily(family) else { return Int32(MacError.memoryFull.osErr) }
    guard let found = font(of: family, style: style), let made = carbon_font_cgfont(found.font) else { return kFMInvalidFontErr }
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
    format?.pointee = big32(data, directory) == 0x4F54_544F ? 0x7479_7031 : 0x7472_7565     // 'OTTO': 'typ1', else 'true'
    return 0
}

/// OSStatus FMGetFontTableDirectory(FMFont, ByteCount, void *, ByteCount *):
/// the font's table directory, as much as fits, and its whole size.
@c(_FMGetFontTableDirectory)
public func FMGetFontTableDirectory(_ font: UInt32, _ length: Int, _ buffer: UnsafeMutableRawPointer?, _ actual: UnsafeMutablePointer<Int>?) -> Int32 {
    actual?.pointee = 0
    guard let (data, directory) = tables(of: font) else { return noSuchFont }
    let size = 12 + big16(data, directory + 4) * 16
    guard directory + size <= data.count else { return kFMFontTableAccessErr }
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
    guard directory + 12 + count * 16 <= data.count else { return kFMFontTableAccessErr }
    for index in 0 ..< count {
        let record = directory + 12 + index * 16
        guard big32(data, record) == tag else { continue }
        let start = Int(big32(data, record + 8)), extent = Int(big32(data, record + 12))
        guard start + extent <= data.count else { return kFMFontTableAccessErr }
        actual?.pointee = extent
        guard let buffer else { return 0 }
        guard offset >= 0, length >= 0, offset + length <= extent else { return Int32(MacError.parameter.osErr) }
        if length > 0 { buffer.copyMemory(from: data.baseAddress! + start + offset, byteCount: length) }
        return 0
    }
    return kFMFontTableAccessErr
}

/// A font's file as an FSSpec.
private func container(of font: UInt32, _ spec: UnsafeMutablePointer<FSSpec>?) -> Int32 {
    var path = [CChar](repeating: 0, count: 4097)
    guard carbon_font_file(font, &path, path.count) else { return kFMFontContainerAccessErr }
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
    guard isFamily(family) else { return kFMInvalidFontFamilyErr }
    guard let found = font(of: family, style: style) else { return kFMFontContainerAccessErr }
    return container(of: found.font, spec)
}

/// OSStatus FMGetFontFamilyInstanceFromFont(FMFont, FMFontFamily *,
/// FMFontStyle *): the family a font is of, and the style it has in it.
@c(_FMGetFontFamilyInstanceFromFont)
public func FMGetFontFamilyInstanceFromFont(_ font: UInt32, _ family: UnsafeMutablePointer<Int16>?, _ style: UnsafeMutablePointer<Int16>?) -> Int32 {
    var name = [CChar](repeating: 0, count: 256)
    guard carbon_font_family(font, &name, name.count) else { return noSuchFont }
    // The classic number a family of the name has, if it has one.
    // or that is drawn in the family: Times before New York, where both are.
    let own = carbon_font_family_number(font)
    let named = String(cString: name)
    let number = installed.number(of: named) ?? classicFamilies().last { installedFamily($0)?.lowercased() == named.lowercased() } ?? own
    var path = [CChar](repeating: 0, count: 4097)
    var has: Int16 = 0
    if carbon_font_file(font, &path, path.count) {
        let file = String(cString: path)
        if let entry = fontFinder.fonts.first(where: { $0.path == file && carbon_font_reference($0.path, Int32($0.index)) == font }) {
            has = PerryCarbon.style(of: entry)
        }
    }
    family?.pointee = number
    style?.pointee = has
    return 0
}

// MARK: - The switches

private struct FontSwitches {
    var outlinePreferred = false
    var preserveGlyph = false
    var fractEnable = false
    var scaleDisable = false
    var antiAliased = true
    var antiAliasMinimum: Int16 = 12
}

private let switches = Mutex(FontSwitches())

/// void SetOutlinePreferred(Boolean): every font here is an outline one.
@c(_SetOutlinePreferred) public func SetOutlinePreferred(_ preferred: UInt8) { switches.withLock { $0.outlinePreferred = preferred != 0 } }
@c(_GetOutlinePreferred) public func GetOutlinePreferred() -> UInt8 { switches.withLock { $0.outlinePreferred ? 1 : 0 } }

/// void SetPreserveGlyph(Boolean): glyphs are never squeezed to a line's
/// height here.
@c(_SetPreserveGlyph) public func SetPreserveGlyph(_ preserve: UInt8) { switches.withLock { $0.preserveGlyph = preserve != 0 } }
@c(_GetPreserveGlyph) public func GetPreserveGlyph() -> UInt8 { switches.withLock { $0.preserveGlyph ? 1 : 0 } }

/// void SetFractEnable(Boolean) and SetFScaleDisable(Boolean): kept; text
/// is measured in whole pixels and fonts are drawn at the size asked.
@c(_SetFractEnable) public func SetFractEnable(_ enable: UInt8) { switches.withLock { $0.fractEnable = enable != 0 } }
@c(_SetFScaleDisable) public func SetFScaleDisable(_ disable: UInt8) { switches.withLock { $0.scaleDisable = disable != 0 } }

/// OSStatus SetAntiAliasedTextEnabled(Boolean, SInt16 minFontSize).
@c(_SetAntiAliasedTextEnabled)
public func SetAntiAliasedTextEnabled(_ enable: UInt8, _ minimum: Int16) -> Int32 {
    switches.withLock {
        $0.antiAliased = enable != 0
        $0.antiAliasMinimum = minimum
    }
    return 0
}

@c(_IsAntiAliasedTextEnabled)
public func IsAntiAliasedTextEnabled(_ minimum: UnsafeMutablePointer<Int16>?) -> UInt8 {
    switches.withLock {
        minimum?.pointee = $0.antiAliasMinimum
        return $0.antiAliased ? 1 : 0
    }
}

@c(_GetDefFontSize) public func GetDefFontSize() -> Int16 { LMGetSysFontSize() == 0 ? 12 : LMGetSysFontSize() }
@c(_GetAppFont) public func GetAppFont() -> Int16 { LMGetApFontID() }

// MARK: - What QuickDraw asks

/// A port to measure a family's text with.
private func measuring(family: Int16, size: Int16, face: Int16) -> Graphite2D.Port {
    let port = Graphite2D.Port(portRect: .zero)
    port.text = TextSettings(font: family, face: UInt8(truncatingIfNeeded: face), size: size, mode: .srcOr)
    return port
}

/// One to measure the current port's text with.
private func measuringCurrent() -> Graphite2D.Port {
    let record = carbon_current_port().pointee
    return measuring(family: record.textFont, size: record.textSize, face: record.textFace)
}

/// The face a family is drawn in.
private func face(of family: Int16) -> any FontFace {
    fontRegistry(family: family).face(family: family)
}

/// Boolean RealFont(short fontNum, short size): whether a family has the
/// size: any, for an outline font.
@c(_RealFont)
public func RealFont(_ family: Int16, _ size: Int16) -> UInt8 {
    guard isFamily(family) else { return 0 }
    let face = face(of: family)
    if let strike = face.strikeSize { return strike == Int(size) ? 1 : 0 }
    return 1
}

/// Boolean IsOutline(Point numer, Point denom): whether the current port's
/// text is drawn from outlines.
@c(_IsOutline)
public func IsOutline(_ numer: Point, _ denom: Point) -> UInt8 {
    face(of: carbon_current_port().pointee.textFont).strikeSize == nil ? 1 : 0
}

/// OSErr FetchFontInfo(SInt16 fontID, SInt16 fontSize, SInt16 fontStyle,
/// FontInfo *): GetFontInfo for a font that isn't a port's.
@c(_FetchFontInfo)
public func FetchFontInfo(_ family: Int16, _ size: Int16, _ style: Int16, _ info: UnsafeMutablePointer<FontInfo>?) -> Int16 {
    guard let info else { return MacError.parameter.osErr }
    let port = measuring(family: family, size: size, face: style)
    let metrics = port.fontInfo(fonts: fontRegistry(family: family))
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

/// A WidthTable for a port's text: each character's width, and what was
/// asked for.
private func widthTable(_ port: Graphite2D.Port, numer: Point, denom: Point) -> [UInt8] {
    let registry = fontRegistry(family: port.text.font)
    var bytes: [UInt8] = []
    func put<Value: FixedWidthInteger>(_ value: Value) { withUnsafeBytes(of: value) { bytes.append(contentsOf: $0) } }
    for character in 0 ..< 256 {
        put(Int32(port.textWidth(macRoman: [UInt8(character)], fonts: registry)) << 16)
    }
    put(Int(0))                                     // tabFont
    put(Int(0)); put(Int(0))                        // sExtra, style
    put(port.text.font); put(port.text.size); put(Int16(port.text.face)); put(Int16(0))
    put(numer.v); put(numer.h); put(denom.v); put(denom.h)
    put(port.text.font)                             // aFID
    put(Int(0))                                     // fHand
    put(UInt8(0)); put(port.text.face)              // usedFam, aFace
    put(Int16(0x0100)); put(Int16(0x0100)); put(Int16(0x0100)); put(Int16(0x0100))
    put(port.text.size <= 0 ? Int16(12) : port.text.size)
    put(Int16(2048))                                // tabSize: the handle's, as Mac OS X has it
    bytes.append(contentsOf: [UInt8](repeating: 0, count: max(0, 2048 - bytes.count)))
    return bytes
}

/// A handle of the Font Manager's own, given the bytes.
private func answer(_ keyPath: WritableKeyPath<FontAnswers, UInt> & Sendable, _ bytes: [UInt8]) -> UnsafeMutableRawPointer? {
    let handle = answers.withLock { state -> UInt in
        if let handle = UnsafeMutableRawPointer(bitPattern: state[keyPath: keyPath]), Handles.set(handle, to: bytes) { return state[keyPath: keyPath] }
        state[keyPath: keyPath] = UInt(bitPattern: Handles.make(bytes))
        return state[keyPath: keyPath]
    }
    return UnsafeMutableRawPointer(bitPattern: handle)
}

/// void FontMetrics(FMetricRecPtr): the current port's font's measures in
/// Fixed, and its width table.
@c(_FontMetrics)
public func FontMetrics(_ record: UnsafeMutableRawPointer?) {
    guard let record else { return }
    let port = measuringCurrent()
    let metrics = port.fontInfo(fonts: fontRegistry(family: port.text.font))
    for (index, value) in [metrics.ascent, metrics.descent, metrics.leading, metrics.widMax].enumerated() {
        record.storeBytes(of: Int32(value) << 16, toByteOffset: index * 4, as: Int32.self)
    }
    let one = Point(v: 1, h: 1)
    record.storeBytes(of: answer(\.widths, widthTable(port, numer: one, denom: one)), toByteOffset: 16, as: UnsafeMutableRawPointer?.self)
}

/// FMOutPtr FMSwapFont(const FMInput *): what QuickDraw needs to draw a
/// family at a size in a style: the pixels each style adds, and the font's
/// measures.
@c(_FMSwapFont)
public func FMSwapFont(_ input: UnsafeRawPointer?) -> UnsafeMutableRawPointer? {
    guard let input else { return nil }
    let family = input.loadUnaligned(as: Int16.self), size = input.loadUnaligned(fromByteOffset: 2, as: Int16.self)
    let face = input.load(fromByteOffset: 4, as: UInt8.self)
    let port = measuring(family: family, size: size, face: Int16(face))
    let metrics = port.fontInfo(fonts: fontRegistry(family: family))
    // What the family's own font of the style hasn't is QuickDraw's to make.
    let has = PerryCarbon.font(of: family, style: Int16(face))?.style ?? 0
    let made = face & ~UInt8(truncatingIfNeeded: has & 3)
    let style = TextStyle(rawValue: made)
    var extra = style.contains(.outline) && style.contains(.shadow) ? 3 : style.contains(.outline) || style.contains(.shadow) ? 2 : 0
    if style.contains(.bold) { extra += 1 }
    if style.contains(.condense) { extra -= 2 }
    if style.contains(.extend) { extra += 2 }
    var bytes: [UInt8] = [0, 0]                                                       // errNum
    withUnsafeBytes(of: UnsafeMutableRawPointer?.none) { bytes.append(contentsOf: $0) } // fontHandle: none, as on Mac OS X
    bytes.append(style.contains(.bold) ? 1 : 0)                                        // boldPixels
    bytes.append(0)                                                                    // italicPixels
    bytes.append(contentsOf: style.contains(.underline) ? [1, 1, 1] : [0, 0, 0])       // ulOffset, ulShadow, ulThick
    bytes.append((style.contains(.shadow) ? 2 : 0) + (style.contains(.outline) ? 1 : 0)) // shadowPixels
    bytes.append(UInt8(bitPattern: Int8(clamping: extra)))
    bytes.append(UInt8(clamping: metrics.ascent))
    bytes.append(UInt8(clamping: metrics.descent))
    bytes.append(UInt8(clamping: metrics.widMax))
    bytes.append(UInt8(bitPattern: Int8(clamping: metrics.leading)))
    bytes.append(made)                                                                 // curStyle
    // The scale left to QuickDraw, in 256ths: none, the font being made at the size.
    for _ in 0 ..< 4 { withUnsafeBytes(of: Int16(0x0100)) { bytes.append(contentsOf: $0) } }
    let output = answers.withLock { state -> UInt in
        if state.output == 0 { state.output = UInt(bitPattern: UnsafeMutableRawPointer.allocate(byteCount: 64, alignment: 8)) }
        return state.output
    }
    guard let record = UnsafeMutableRawPointer(bitPattern: output) else { return nil }
    bytes.withUnsafeBytes { record.copyMemory(from: $0.baseAddress!, byteCount: $0.count) }
    return record
}

/// The size text is drawn at once scaled.
private func scaledSize(_ size: Int16, _ numer: Point, _ denom: Point) -> Int {
    let asked = size <= 0 ? 12 : Int(size)
    guard denom.v != 0, numer.v > 0 else { return asked }
    return max(1, asked * Int(numer.v) / Int(denom.v))
}

/// Each character's glyph, where there is one.
private func glyphs(_ text: UnsafeRawPointer, _ count: Int, family: Int16, size: Int) -> [GlyphMetrics?] {
    let face = face(of: family)
    let decoded = MacRoman.decode(UnsafeBufferPointer(start: text.assumingMemoryBound(to: UInt8.self), count: count))
    return decoded.unicodeScalars.map { face.glyphMetrics(for: $0, size: size) }
}

/// OSErr OutlineMetrics(short byteCount, const void *textPtr, Point numer,
/// Point denom, short *yMax, short *yMin, FixedPtr awArray, FixedPtr
/// lsbArray, RectPtr boundsArray): each character's advance, left side
/// bearing and box, and the highest and lowest of them. A box is measured
/// up from the baseline and from the glyph's left edge: its top is the
/// glyph's lowest row, its bottom the highest, its left 0. An error for a font that isn't an outline one.
@c(_OutlineMetrics)
public func OutlineMetrics(_ count: Int16, _ text: UnsafeRawPointer?, _ numer: Point, _ denom: Point, _ yMax: UnsafeMutablePointer<Int16>?,
                           _ yMin: UnsafeMutablePointer<Int16>?, _ advances: UnsafeMutablePointer<Int32>?, _ bearings: UnsafeMutablePointer<Int32>?,
                           _ bounds: UnsafeMutablePointer<Rect>?) -> Int16 {
    guard let text, count >= 0 else { return MacError.parameter.osErr }
    let record = carbon_current_port().pointee
    guard IsOutline(numer, denom) != 0 else { return MacError.parameter.osErr }
    var highest = 0, lowest = 0
    let all = glyphs(text, Int(count), family: record.textFont, size: scaledSize(record.textSize, numer, denom))
    for (index, glyph) in all.enumerated() {
        let glyph = glyph ?? GlyphMetrics(advance: 0, leftSideBearing: 0, top: 0, width: 0, height: 0)
        let top = Int(glyph.top.rounded(.up)), bottom = Int((glyph.top - glyph.height).rounded(.down))
        let right = Int(glyph.width.rounded(.up))
        highest = index == 0 ? top : max(highest, top)
        lowest = index == 0 ? bottom : min(lowest, bottom)
        advances?[index] = Int32(clamping: Int((glyph.advance * 65536).rounded()))
        bearings?[index] = Int32(clamping: Int(glyph.leftSideBearing.rounded())) << 16
        bounds?[index] = Rect(top: Int16(clamping: bottom), left: 0, bottom: Int16(clamping: top), right: Int16(clamping: right))
    }
    yMax?.pointee = Int16(clamping: highest)
    yMin?.pointee = Int16(clamping: lowest)
    return 0
}

/// void QDTextBounds(short byteCount, const void *textAddr, Rect *bounds):
/// the box the current port's text would ink, from a pen at (0, 0).
@c(_QDTextBounds)
public func QDTextBounds(_ count: Int16, _ text: UnsafeRawPointer?, _ bounds: UnsafeMutablePointer<Rect>?) {
    guard let bounds else { return }
    bounds.pointee = Rect(top: 0, left: 0, bottom: 0, right: 0)
    guard let text, count > 0 else { return }
    let record = carbon_current_port().pointee
    var pen = 0.0, box: (top: Double, left: Double, bottom: Double, right: Double)?
    for glyph in glyphs(text, Int(count), family: record.textFont, size: record.textSize <= 0 ? 12 : Int(record.textSize)) {
        guard let glyph else { continue }
        if glyph.width > 0, glyph.height > 0 {
            let top = -glyph.top, left = pen + glyph.leftSideBearing.rounded()
            let bottom = top + glyph.height, right = left + glyph.width
            box = box.map { (min($0.top, top), min($0.left, left), max($0.bottom, bottom), max($0.right, right)) } ?? (top, left, bottom, right)
        }
        pen += glyph.advance
    }
    guard let box else { return }
    bounds.pointee = Rect(top: Int16(clamping: Int(box.top.rounded(.down))), left: Int16(clamping: Int(box.left.rounded(.down))),
                          bottom: Int16(clamping: Int(box.bottom.rounded(.up))), right: Int16(clamping: Int(box.right.rounded(.up))))
}
