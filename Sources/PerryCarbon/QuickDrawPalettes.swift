#if canImport(Glibc)
import Glibc
#endif
import CPerryCarbon
import Synchronization

// The Palette Manager, over Perry's palettes: a count and each entry's color,
// usage and tolerance. A window keeps the palette it was given.

/// A palette is a count, then each entry's color, usage and tolerance, in 10 bytes.
private struct Entry { var color: CPerryCarbon.RGBColor; var usage: Int16; var tolerance: Int16 }

private typealias PaletteHandle = UnsafeMutablePointer<UnsafeMutableRawPointer?>

private func count(_ palette: UnsafeMutableRawPointer) -> Int { Int(palette.load(as: Int16.self)) }

private func read(_ palette: UnsafeMutableRawPointer, _ index: Int) -> Entry {
    (palette + 2 + 10 * index).loadUnaligned(as: Entry.self)
}

private func write(_ value: Entry, _ palette: UnsafeMutableRawPointer, _ index: Int) {
    (palette + 2 + 10 * index).storeBytes(of: value, as: Entry.self)
}

private struct State {
    var windows: [UInt: UInt] = [:]
    var updates: [UInt: Int16] = [:]
}

private let state = Mutex(State())

private func palette(of window: WindowRef?) -> PaletteHandle? {
    guard let window else { return nil }
    return state.withLock { $0.windows[UInt(bitPattern: window)] }.flatMap { PaletteHandle(bitPattern: $0) }
}

private func entry(_ palette: PaletteHandle?, _ index: Int16) -> UnsafeMutableRawPointer? {
    guard let record = palette?.pointee, index >= 0, Int(index) < count(record) else { return nil }
    return record
}

/// void InitPalettes(void), ActivatePalette(WindowRef), RestoreDeviceClut(GDHandle):
/// the screen shows every color, so there is nothing to load.
@c(_InitPalettes)
public func InitPalettes() {}

@c(_ActivatePalette)
public func ActivatePalette(_ window: WindowRef?) {}

@c(_RestoreDeviceClut)
public func RestoreDeviceClut(_ device: GDHandle?) {}

/// void SetPalette(WindowRef dstWindow, PaletteHandle srcPalette, Boolean cUpdates).
@c(_SetPalette)
public func SetPalette(_ window: WindowRef?, _ palette: UnsafeMutableRawPointer?, _ updates: UInt8) {
    NSetPalette(window, palette, Int16(updates))
}

/// void NSetPalette(WindowRef dstWindow, PaletteHandle srcPalette, short nCUpdates).
@c(_NSetPalette)
public func NSetPalette(_ window: WindowRef?, _ palette: UnsafeMutableRawPointer?, _ updates: Int16) {
    guard let window else { return }
    state.withLock {
        if let palette { $0.windows[UInt(bitPattern: window)] = UInt(bitPattern: palette); $0.updates[UInt(bitPattern: palette)] = updates }
        else { $0.windows[UInt(bitPattern: window)] = nil }
    }
}

/// PaletteHandle GetPalette(WindowRef srcWindow).
@c(_GetPalette)
public func GetPalette(_ window: WindowRef?) -> UnsafeMutableRawPointer? { palette(of: window).map { UnsafeMutableRawPointer($0) } }

/// void SetPaletteUpdates(PaletteHandle p, short updates), GetPaletteUpdates.
@c(_SetPaletteUpdates)
public func SetPaletteUpdates(_ palette: UnsafeMutableRawPointer?, _ updates: Int16) {
    guard let palette else { return }
    state.withLock { $0.updates[UInt(bitPattern: palette)] = updates }
}

@c(_GetPaletteUpdates)
public func GetPaletteUpdates(_ palette: UnsafeMutableRawPointer?) -> Int16 {
    guard let palette else { return 0 }
    return state.withLock { $0.updates[UInt(bitPattern: palette)] ?? 0 }
}

/// void CopyPalette(PaletteHandle srcPalette, PaletteHandle dstPalette,
/// short srcEntry, short dstEntry, short dstLength): dstLength + 1 entries.
@c(_CopyPalette)
public func CopyPalette(_ source: UnsafeMutableRawPointer?, _ destination: UnsafeMutableRawPointer?, _ sourceEntry: Int16, _ destinationEntry: Int16, _ length: Int16) {
    guard let from = source.flatMap({ PaletteHandle(bitPattern: UInt(bitPattern: $0)) })?.pointee,
          let to = destination.flatMap({ PaletteHandle(bitPattern: UInt(bitPattern: $0)) })?.pointee else { return }
    for offset in 0...Int(max(0, length)) {
        let a = Int(sourceEntry) + offset, b = Int(destinationEntry) + offset
        guard a >= 0, b >= 0, a < count(from), b < count(to) else { continue }
        write(read(from, a), to, b)
    }
}

/// void GetEntryColor(PaletteHandle srcPalette, short srcEntry, RGBColor *dstRGB).
@c(_GetEntryColor)
public func GetEntryColor(_ palette: UnsafeMutableRawPointer?, _ index: Int16, _ color: UnsafeMutablePointer<CPerryCarbon.RGBColor>?) {
    guard let color, let record = entry(palette.flatMap { PaletteHandle(bitPattern: UInt(bitPattern: $0)) }, index) else { return }
    color.pointee = read(record, Int(index)).color
}

/// void GetEntryUsage(PaletteHandle srcPalette, short srcEntry, short *dstUsage, short *dstTolerance).
@c(_GetEntryUsage)
public func GetEntryUsage(_ palette: UnsafeMutableRawPointer?, _ index: Int16, _ usage: UnsafeMutablePointer<Int16>?, _ tolerance: UnsafeMutablePointer<Int16>?) {
    guard let record = entry(palette.flatMap { PaletteHandle(bitPattern: UInt(bitPattern: $0)) }, index) else { return }
    let value = read(record, Int(index))
    usage?.pointee = value.usage
    tolerance?.pointee = value.tolerance
}

/// void SetEntryUsage(PaletteHandle dstPalette, short dstEntry, short srcUsage, short srcTolerance).
@c(_SetEntryUsage)
public func SetEntryUsage(_ palette: UnsafeMutableRawPointer?, _ index: Int16, _ usage: Int16, _ tolerance: Int16) {
    guard let record = entry(palette.flatMap { PaletteHandle(bitPattern: UInt(bitPattern: $0)) }, index) else { return }
    var value = read(record, Int(index))
    value.usage = usage
    value.tolerance = tolerance
    write(value, record, Int(index))
}

/// void Palette2CTab(PaletteHandle srcPalette, CTabHandle dstCTab): the table is made as large as the palette.
@c(_Palette2CTab)
public func Palette2CTab(_ palette: UnsafeMutableRawPointer?, _ table: CTabHandle?) {
    guard let table, let record = palette.flatMap({ PaletteHandle(bitPattern: UInt(bitPattern: $0)) })?.pointee else { return }
    let count = count(record)
    guard count > 0, let memory = realloc(table.pointee, 8 + 8 * count) else { return }
    table.pointee = memory.assumingMemoryBound(to: ColorTable.self)
    memory.assumingMemoryBound(to: ColorTable.self).pointee.ctSize = Int16(count - 1)
    for index in 0..<count {
        let value = read(record, index)
        (memory + 8 + 8 * index).storeBytes(of: ColorSpec(value: Int16(index), rgb: value.color), as: ColorSpec.self)
    }
}

/// void MacResizePalette(PaletteHandle p, short size): new entries are black.
@c(_MacResizePalette)
public func MacResizePalette(_ palette: UnsafeMutableRawPointer?, _ size: Int16) {
    guard let palette, let handle = PaletteHandle(bitPattern: UInt(bitPattern: palette)), let record = handle.pointee, size >= 0 else { return }
    let wanted = min(Int(size), 256)
    guard let grown = realloc(record, 2 + 10 * max(wanted, 1)) else { return }
    handle.pointee = grown
    for index in count(grown)..<max(count(grown), wanted) {
        write(Entry(color: CPerryCarbon.RGBColor(red: 0, green: 0, blue: 0), usage: 0, tolerance: 0), grown, index)
    }
    grown.storeBytes(of: Int16(wanted), as: Int16.self)
}

private func setColor(_ color: CPerryCarbon.RGBColor, at index: Int16, in palette: PaletteHandle) {
    guard let record = entry(palette, index) else { return }
    var value = read(record, Int(index))
    value.color = color
    write(value, record, Int(index))
}

/// void AnimateEntry(WindowRef dstWindow, short dstEntry, const RGBColor *srcRGB).
@c(_AnimateEntry)
public func AnimateEntry(_ window: WindowRef?, _ index: Int16, _ color: UnsafePointer<CPerryCarbon.RGBColor>?) {
    guard let color, let handle = palette(of: window) else { return }
    setColor(color.pointee, at: index, in: handle)
}

/// void MacAnimatePalette(WindowRef dstWindow, CTabHandle srcCTab, short srcIndex, short dstEntry, short dstLength).
@c(_MacAnimatePalette)
public func MacAnimatePalette(_ window: WindowRef?, _ table: CTabHandle?, _ source: Int16, _ destination: Int16, _ length: Int16) {
    guard let handle = palette(of: window), let record = table?.pointee else { return }
    for offset in 0...Int(max(0, length)) {
        let from = Int(source) + offset
        guard from >= 0, from <= Int(record.pointee.ctSize) else { continue }
        setColor(UnsafeRawPointer(record).loadUnaligned(fromByteOffset: 8 + 8 * from, as: ColorSpec.self).rgb,
                 at: Int16(Int(destination) + offset), in: handle)
    }
}

/// void PmForeColor(short dstEntry), PmBackColor: the current port's window's palette entry as the color.
@c(_PmForeColor)
public func PmForeColor(_ index: Int16) {
    guard let color = color(index) else { return }
    carbon_current_port().pointee.foreground = color
}

@c(_PmBackColor)
public func PmBackColor(_ index: Int16) {
    guard let color = color(index) else { return }
    carbon_current_port().pointee.background = color
}

private func color(_ index: Int16) -> CPerryCarbon.RGBColor? {
    guard let handle = palette(of: carbon_current_port().pointee.window), let record = entry(handle, index) else { return nil }
    return read(record, Int(index)).color
}

/// SInt32 Entry2Index(short entry): a direct device's index is the entry.
@c(_Entry2Index)
public func Entry2Index(_ entry: Int16) -> Int32 { Int32(entry) }

/// void SaveFore(ColorSpec *c), SaveBack, RestoreFore, RestoreBack.
@c(_SaveFore)
public func SaveFore(_ spec: UnsafeMutablePointer<ColorSpec>?) { spec?.pointee = ColorSpec(value: 0, rgb: carbon_current_port().pointee.foreground) }

@c(_SaveBack)
public func SaveBack(_ spec: UnsafeMutablePointer<ColorSpec>?) { spec?.pointee = ColorSpec(value: 0, rgb: carbon_current_port().pointee.background) }

@c(_RestoreFore)
public func RestoreFore(_ spec: UnsafePointer<ColorSpec>?) { if let spec { carbon_current_port().pointee.foreground = spec.pointee.rgb } }

@c(_RestoreBack)
public func RestoreBack(_ spec: UnsafePointer<ColorSpec>?) { if let spec { carbon_current_port().pointee.background = spec.pointee.rgb } }

/// OSErr SetDepth(GDHandle gd, short depth, short whichFlags, short flags): the screen is 32 bits.
@c(_SetDepth)
public func SetDepth(_ device: GDHandle?, _ depth: Int16, _ whichFlags: Int16, _ flags: Int16) -> Int16 { depth == 32 ? 0 : -157 }

/// short HasDepth(GDHandle gd, short depth, short whichFlags, short flags).
@c(_HasDepth)
public func HasDepth(_ device: GDHandle?, _ depth: Int16, _ whichFlags: Int16, _ flags: Int16) -> Int16 { depth == 32 ? 1 : 0 }

/// short PMgrVersion(void).
@c(_PMgrVersion)
public func PMgrVersion() -> Int16 { 2 }

/// Boolean GetGray(GDHandle device, const RGBColor *backGround, RGBColor *foreGround):
/// a gray apart from the background.
@c(_GetGray)
public func GetGray(_ device: GDHandle?, _ background: UnsafePointer<CPerryCarbon.RGBColor>?, _ foreground: UnsafeMutablePointer<CPerryCarbon.RGBColor>?) -> UInt8 {
    guard let background, let foreground else { return 0 }
    let lightness = (Int(background.pointee.red) + Int(background.pointee.green) + Int(background.pointee.blue)) / 3
    let level: UInt16 = lightness < 0x8000 ? 0xC000 : 0x4000
    foreground.pointee = CPerryCarbon.RGBColor(red: level, green: level, blue: level)
    return 1
}
