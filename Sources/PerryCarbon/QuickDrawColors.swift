import CPerryCarbon
import Graphite2D
import GraphiteCore
import Synchronization

// QuickDraw's pixels and colors: reading and setting one pixel, color indexes,
// the highlight and operation colors, device attributes and tables, filling
// from a seed, run-length packing, and what a bitmap or region is made of.

private typealias Color = Graphite2D.RGBColor

private func color(_ value: CPerryCarbon.RGBColor) -> Color { Color(red: value.red, green: value.green, blue: value.blue) }
private func record(_ value: Color) -> CPerryCarbon.RGBColor { CPerryCarbon.RGBColor(red: value.red, green: value.green, blue: value.blue) }

/// The current port's pixels, in its local coordinates.
private func currentPixels() -> PixelBuffer? {
    guard let port = carbon_current_port(), let pixmap = port.pointee.pixmap?.pointee, let base = pixmap.pointee.baseAddr,
          let format = PixelFormat(depth: Int(pixmap.pointee.pixelSize)) else { return nil }
    let bounds = GraphiteCore.Rect(pixmap.pointee.bounds)
    guard !bounds.isEmpty else { return nil }
    return PixelBuffer(wrapping: base, rowBytes: Int(pixmap.pointee.rowBytes & 0x3fff), bounds: bounds, format: format)
}

// MARK: - Pixels

/// void GetCPixel(short h, short v, RGBColor *cPix): black outside the port.
@c(_GetCPixel)
public func GetCPixel(_ h: Int16, _ v: Int16, _ result: UnsafeMutablePointer<CPerryCarbon.RGBColor>?) {
    guard let result else { return }
    result.pointee = record(currentPixels()?.color(at: GraphiteCore.Point(v: v, h: h)) ?? .black)
}

/// void SetCPixel(short h, short v, const RGBColor *cPix).
@c(_SetCPixel)
public func SetCPixel(_ h: Int16, _ v: Int16, _ value: UnsafePointer<CPerryCarbon.RGBColor>?) {
    guard let value, let pixels = currentPixels() else { return }
    let point = GraphiteCore.Point(v: v, h: h)
    guard pixels.bounds.contains(point) else { return }
    pixels.setColor(color(value.pointee), at: point)
    carbon_current_port()?.pointee.drawn = true
}

/// Boolean MacGetPixel(short h, short v): whether the pixel is black.
@c(_GetPixel)
public func GetPixel(_ h: Int16, _ v: Int16) -> UInt8 {
    guard let pixel = currentPixels()?.color(at: GraphiteCore.Point(v: v, h: h)) else { return 0 }
    return pixel == .black ? 1 : 0
}

// MARK: - Colors

private let seeds = Mutex<Int32>(1)

/// long GetCTSeed(void): a seed no table has had.
@c(_GetCTSeed)
public func GetCTSeed() -> Int32 { seeds.withLock { $0 += 1; return $0 } }

/// long Color2Index(const RGBColor *myColor): a direct device's pixel value
/// for the color, 8 bits a part.
@c(_Color2Index)
public func Color2Index(_ value: UnsafePointer<CPerryCarbon.RGBColor>?) -> Int32 {
    guard let value else { return 0 }
    let rgb = value.pointee
    return Int32(bitPattern: UInt32(rgb.red >> 8) << 16 | UInt32(rgb.green >> 8) << 8 | UInt32(rgb.blue >> 8))
}

/// void InvertColor(RGBColor *myColor).
@c(_InvertColor)
public func InvertColor(_ value: UnsafeMutablePointer<CPerryCarbon.RGBColor>?) {
    guard let value else { return }
    value.pointee = CPerryCarbon.RGBColor(red: ~value.pointee.red, green: ~value.pointee.green, blue: ~value.pointee.blue)
}

/// Boolean RealColor(const RGBColor *color): a direct device shows every color.
@c(_RealColor)
public func RealColor(_ value: UnsafePointer<CPerryCarbon.RGBColor>?) -> UInt8 { 1 }

/// void OpColor(const RGBColor *color).
@c(_OpColor)
public func OpColor(_ value: UnsafePointer<CPerryCarbon.RGBColor>?) {
    guard let value else { return }
    carbon_current_port().pointee.opColor = value.pointee
}

/// void HiliteColor(const RGBColor *color).
@c(_HiliteColor)
public func HiliteColor(_ value: UnsafePointer<CPerryCarbon.RGBColor>?) {
    guard let value else { return }
    carbon_current_port().pointee.hiliteColor = value.pointee
}

/// void ColorBit(short whichBit): the plane color QuickDraw drew with a
/// screen of planes, which none of ours has.
@c(_ColorBit)
public func ColorBit(_ bit: Int16) {}

/// void GrafDevice(short device): the device number text goes to.
@c(_GrafDevice)
public func GrafDevice(_ device: Int16) {}

// MARK: - Color search and complement procedures

/// void AddSearch(ColorSearchUPP), AddComp, DelSearch, DelComp: a direct
/// device never asks them, so they are accepted and unused.
@c(_AddSearch)
public func AddSearch(_ procedure: UnsafeRawPointer?) {}

@c(_AddComp)
public func AddComp(_ procedure: UnsafeRawPointer?) {}

@c(_DelSearch)
public func DelSearch(_ procedure: UnsafeRawPointer?) {}

@c(_DelComp)
public func DelComp(_ procedure: UnsafeRawPointer?) {}

/// void SetClientID(short id).
@c(_SetClientID)
public func SetClientID(_ id: Int16) {}

// MARK: - A device's table

private func entries(of device: GDHandle?) -> CTabHandle? {
    device?.pointee?.pointee.gdPMap?.pointee?.pointee.pmTable
}

private func changed(_ table: CTabHandle?) { table?.pointee?.pointee.ctSeed = GetCTSeed() }

/// void SetEntries(short start, short count, CSpecArray aTable): `start` -1
/// has each spec's value as the index.
@c(_SetEntries)
public func SetEntries(_ start: Int16, _ count: Int16, _ specs: UnsafePointer<ColorSpec>?) {
    guard let specs, let table = entries(of: carbon_main_device()), let record = table.pointee else { return }
    for position in 0...Int(max(0, count)) {
        let spec = specs[position]
        let index = start < 0 ? Int(spec.value) : Int(start) + position
        guard index >= 0, index <= Int(record.pointee.ctSize) else { continue }
        UnsafeMutableRawPointer(record).storeBytes(of: ColorSpec(value: Int16(index), rgb: spec.rgb), toByteOffset: 8 + 8 * index, as: ColorSpec.self)
    }
    changed(table)
}

/// void ProtectEntry(short index, Boolean protect) and ReserveEntry: a device
/// of direct pixels has no entries to hold back.
@c(_ProtectEntry)
public func ProtectEntry(_ index: Int16, _ protect: UInt8) {}

@c(_ReserveEntry)
public func ReserveEntry(_ index: Int16, _ reserve: UInt8) {}

/// void SaveEntries(CTabHandle srcTable, CTabHandle resultTable, ReqListRec *selection).
@c(_SaveEntries)
public func SaveEntries(_ source: CTabHandle?, _ result: CTabHandle?, _ selection: UnsafeRawPointer?) {}

/// void RestoreEntries(CTabHandle srcTable, CTabHandle dstTable, ReqListRec *selection).
@c(_RestoreEntries)
public func RestoreEntries(_ source: CTabHandle?, _ destination: CTabHandle?, _ selection: UnsafeRawPointer?) {}

// MARK: - Devices

/// Boolean TestDeviceAttribute(GDHandle gdh, short attribute): a bit of gdFlags.
@c(_TestDeviceAttribute)
public func TestDeviceAttribute(_ device: GDHandle?, _ attribute: Int16) -> UInt8 {
    guard let flags = device?.pointee?.pointee.gdFlags, (0..<16).contains(attribute) else { return 0 }
    return UInt16(bitPattern: flags) >> UInt16(attribute) & 1 == 1 ? 1 : 0
}

/// void SetDeviceAttribute(GDHandle gdh, short attribute, Boolean value).
@c(_SetDeviceAttribute)
public func SetDeviceAttribute(_ device: GDHandle?, _ attribute: Int16, _ value: UInt8) {
    guard let record = device?.pointee, (0..<16).contains(attribute) else { return }
    var flags = UInt16(bitPattern: record.pointee.gdFlags)
    if value != 0 { flags |= 1 << UInt16(attribute) } else { flags &= ~(1 << UInt16(attribute)) }
    record.pointee.gdFlags = Int16(bitPattern: flags)
}

/// GDHandle GetMaxDevice(const Rect *globalRect): the one screen.
@c(_GetMaxDevice)
public func GetMaxDevice(_ rect: UnsafePointer<Rect>?) -> GDHandle? { carbon_main_device() }

/// CGDirectDisplayID QDGetCGDirectDisplayID(GDHandle inGDevice).
@c(_QDGetCGDirectDisplayID)
public func QDGetCGDirectDisplayID(_ device: GDHandle?) -> UInt32 { 1 }

// MARK: - A port's own state

/// void QDSetPatternOrigin(Point origin), QDGetPatternOrigin.
@c(_QDSetPatternOrigin)
public func QDSetPatternOrigin(_ origin: Point) { carbon_current_port().pointee.patternOrigin = origin }

@c(_QDGetPatternOrigin)
public func QDGetPatternOrigin(_ origin: UnsafeMutablePointer<Point>?) {
    origin?.pointee = carbon_current_port().pointee.patternOrigin
}

/// Boolean QDIsPortBuffered(CGrafPtr port): QuickDraw draws straight to pixels.
@c(_QDIsPortBuffered)
public func QDIsPortBuffered(_ port: CGrafPtr?) -> UInt8 { 0 }

@c(_QDIsPortBufferDirty)
public func QDIsPortBufferDirty(_ port: CGrafPtr?) -> UInt8 { 0 }

/// OSStatus QDGetDirtyRegion(CGrafPtr port, RgnHandle rgn): nothing is held back.
@c(_QDGetDirtyRegion)
public func QDGetDirtyRegion(_ port: CGrafPtr?, _ region: RgnHandle?) -> Int32 {
    Regions.store(Graphite2D.Region(), in: region)
    return 0
}

@c(_QDSetDirtyRegion)
public func QDSetDirtyRegion(_ port: CGrafPtr?, _ region: RgnHandle?) -> Int32 { 0 }

@c(_QDAddRectToDirtyRegion)
public func QDAddRectToDirtyRegion(_ port: CGrafPtr?, _ rect: UnsafePointer<Rect>?) -> Int32 { 0 }

@c(_QDAddRegionToDirtyRegion)
public func QDAddRegionToDirtyRegion(_ port: CGrafPtr?, _ region: RgnHandle?) -> Int32 { 0 }

private let textFlags = Mutex<UInt32>(0)

/// UInt32 QDSwapTextFlags(UInt32 newFlags): the old.
@c(_QDSwapTextFlags)
public func QDSwapTextFlags(_ flags: UInt32) -> UInt32 { textFlags.withLock { let old = $0; $0 = flags; return old } }

@c(_QDSwapPortTextFlags)
public func QDSwapPortTextFlags(_ port: CGrafPtr?, _ flags: UInt32) -> UInt32 { QDSwapTextFlags(flags) }

/// void QDDisplayWaitCursor(Boolean forceWaitCursor).
@c(_QDDisplayWaitCursor)
public func QDDisplayWaitCursor(_ force: UInt8) {}

/// void ObscureCursor(void) and ShieldCursor: the cursor is the system's.
@c(_ObscureCursor)
public func ObscureCursor() {}

@c(_ShieldCursor)
public func ShieldCursor(_ rect: UnsafePointer<Rect>?, _ offset: Point) {}

// MARK: - Seed fills

private func bits(_ base: UnsafeRawPointer, rowBytes: Int, column: Int, row: Int) -> Bool {
    base.load(fromByteOffset: row * rowBytes + column / 8, as: UInt8.self) & (0x80 >> UInt8(column % 8)) != 0
}

private func store(_ mask: FillMask, into base: UnsafeMutableRawPointer, rowBytes: Int) {
    for row in 0..<mask.height {
        for byte in 0..<(mask.width + 7) / 8 {
            var value: UInt8 = 0
            for bit in 0..<8 where mask[byte * 8 + bit, row] { value |= 0x80 >> UInt8(bit) }
            base.storeBytes(of: value, toByteOffset: row * rowBytes + byte, as: UInt8.self)
        }
    }
}

/// void SeedFill(const void *srcPtr, void *dstPtr, short srcRow, short dstRow,
/// short height, short words, short seedH, short seedV).
@c(_SeedFill)
public func SeedFill(_ source: UnsafeRawPointer?, _ destination: UnsafeMutableRawPointer?, _ sourceRow: Int16, _ destinationRow: Int16,
                     _ height: Int16, _ words: Int16, _ seedH: Int16, _ seedV: Int16) {
    guard let source, let destination else { return }
    let mask = FillMask.seeded(width: Int(words) * 16, height: Int(height), column: Int(seedH), row: Int(seedV)) {
        bits(source, rowBytes: Int(sourceRow), column: $0, row: $1)
    }
    store(mask, into: destination, rowBytes: Int(destinationRow))
}

/// void CalcMask(const void *srcPtr, void *dstPtr, short srcRow, short dstRow, short height, short words).
@c(_CalcMask)
public func CalcMask(_ source: UnsafeRawPointer?, _ destination: UnsafeMutableRawPointer?, _ sourceRow: Int16, _ destinationRow: Int16,
                     _ height: Int16, _ words: Int16) {
    guard let source, let destination else { return }
    let mask = FillMask.enclosed(width: Int(words) * 16, height: Int(height)) {
        bits(source, rowBytes: Int(sourceRow), column: $0, row: $1)
    }
    store(mask, into: destination, rowBytes: Int(destinationRow))
}

/// The pixels of a BitMap or PixMap's data as a color for each, in its bounds.
private func pixelColor(_ map: UnsafeRawPointer, column: Int, row: Int) -> Color {
    let record = map.load(as: PixMap.self)
    guard let base = record.baseAddr, let format = PixelFormat(depth: Int(record.pixelSize == 0 ? 1 : record.pixelSize)) else { return .white }
    let buffer = PixelBuffer(wrapping: base, rowBytes: Int(record.rowBytes) & 0x3fff, bounds: GraphiteCore.Rect(record.bounds), format: format)
    return buffer.color(at: GraphiteCore.Point(v: Int16(row) &+ record.bounds.top, h: Int16(column) &+ record.bounds.left)) ?? .white
}

/// void SeedCFill(const BitMap *srcBits, const BitMap *dstBits, const Rect *srcRect,
/// const Rect *dstRect, short seedH, short seedV, ColorSearchUPP matchProc, long matchData):
/// the pixels of the seed's color reached from it, as bits in the destination.
@c(_SeedCFill)
public func SeedCFill(_ source: UnsafeRawPointer?, _ destination: UnsafeRawPointer?, _ sourceRect: UnsafePointer<Rect>?,
                      _ destinationRect: UnsafePointer<Rect>?, _ seedH: Int16, _ seedV: Int16, _ proc: UnsafeRawPointer?, _ data: Int32) {
    guard let source, let destination, let sourceRect else { return }
    let rect = GraphiteCore.Rect(sourceRect.pointee)
    let seed = pixelColor(source, column: Int(seedH) - Int(rect.left), row: Int(seedV) - Int(rect.top))
    let mask = FillMask.seeded(width: rect.width, height: rect.height, column: Int(seedH) - Int(rect.left), row: Int(seedV) - Int(rect.top)) {
        pixelColor(source, column: $0 + Int(rect.left), row: $1 + Int(rect.top)) != seed
    }
    storeMask(mask, into: destination)
}

/// void CalcCMask(const BitMap *srcBits, const BitMap *dstBits, const Rect *srcRect,
/// const Rect *dstRect, const RGBColor *seedRGB, ColorSearchUPP matchProc, long matchData).
@c(_CalcCMask)
public func CalcCMask(_ source: UnsafeRawPointer?, _ destination: UnsafeRawPointer?, _ sourceRect: UnsafePointer<Rect>?,
                      _ destinationRect: UnsafePointer<Rect>?, _ seed: UnsafePointer<CPerryCarbon.RGBColor>?, _ proc: UnsafeRawPointer?, _ data: Int32) {
    guard let source, let destination, let sourceRect, let seed else { return }
    let rect = GraphiteCore.Rect(sourceRect.pointee)
    let boundary = color(seed.pointee)
    let mask = FillMask.enclosed(width: rect.width, height: rect.height) {
        pixelColor(source, column: $0 + Int(rect.left), row: $1 + Int(rect.top)) == boundary
    }
    storeMask(mask, into: destination)
}

private func storeMask(_ mask: FillMask, into map: UnsafeRawPointer) {
    let target = map.load(as: BitMap.self)
    guard let base = target.baseAddr else { return }
    store(mask, into: base, rowBytes: Int(target.rowBytes) & 0x3fff)
}

// MARK: - Bitmaps and regions

/// OSErr BitMapToRegion(RgnHandle region, const BitMap *bMap): the black pixels.
@c(_BitMapToRegion)
public func BitMapToRegion(_ region: RgnHandle?, _ map: UnsafePointer<BitMap>?) -> Int16 {
    guard let region, let map, let base = map.pointee.baseAddr else { return -2 }   // QDError: no bitmap
    let bounds = GraphiteCore.Rect(map.pointee.bounds)
    let stride = Int(map.pointee.rowBytes) & 0x3fff
    var result = Graphite2D.Region()
    for row in 0..<max(0, bounds.height) {
        var column = 0
        while column < bounds.width {
            guard bits(base, rowBytes: stride, column: column, row: row) else { column += 1; continue }
            let start = column
            while column < bounds.width, bits(base, rowBytes: stride, column: column, row: row) { column += 1 }
            let top = Int16(row) &+ bounds.top
            result = result.union(Graphite2D.Region(rect: GraphiteCore.Rect(
                top: top, left: Int16(start) &+ bounds.left, bottom: top &+ 1, right: Int16(column) &+ bounds.left)))
        }
    }
    Regions.store(result, in: region)
    return 0
}

/// OSStatus QDRegionToRects(RgnHandle rgn, QDRegionParseDirection dir,
/// RegionToRectsUPP proc, void *userData): calls the procedure with an init
/// message, each rectangle and a term message.
@c(_QDRegionToRects)
public func QDRegionToRects(_ region: RgnHandle?, _ direction: Int32, _ proc: UnsafeRawPointer?, _ data: UnsafeMutableRawPointer?) -> Int32 {
    guard let region, let proc else { return -50 }
    typealias Callback = @convention(c) (UInt16, RgnHandle?, UnsafePointer<Rect>?, UnsafeMutableRawPointer?) -> Int32
    let callback = unsafeBitCast(proc, to: Callback.self)
    let rectangles = Regions.load(region).rectangles
    var status = callback(1, region, nil, data)   // kQDRegionToRectsMsgInit
    guard status == 0 else { return status }
    for rectangle in rectangles {
        var rect = Rect(top: rectangle.top, left: rectangle.left, bottom: rectangle.bottom, right: rectangle.right)
        status = callback(2, region, &rect, data)   // Parse
        if status != 0 { break }
    }
    let end = callback(3, region, nil, data)   // Term
    return status != 0 ? status : end
}

// MARK: - PackBits

/// void PackBits(Ptr *srcPtr, Ptr *dstPtr, short srcBytes): both pointers move on.
@c(_PackBits)
public func PackBits(_ source: UnsafeMutablePointer<UnsafeMutableRawPointer?>?, _ destination: UnsafeMutablePointer<UnsafeMutableRawPointer?>?, _ count: Int16) {
    guard let source, let destination, let from = source.pointee, let to = destination.pointee, count > 0 else { return }
    let packed = PackBits.pack(UnsafeRawBufferPointer(start: from, count: Int(count)))
    packed.withUnsafeBytes { to.copyMemory(from: $0.baseAddress!, byteCount: $0.count) }
    source.pointee = from + Int(count)
    destination.pointee = to + packed.count
}

/// void UnpackBits(Ptr *srcPtr, Ptr *dstPtr, short dstBytes): both pointers move on.
@c(_UnpackBits)
public func UnpackBits(_ source: UnsafeMutablePointer<UnsafeMutableRawPointer?>?, _ destination: UnsafeMutablePointer<UnsafeMutableRawPointer?>?, _ count: Int16) {
    guard let source, let destination, var from = source.pointee, var to = destination.pointee else { return }
    var remaining = Int(count)
    while remaining > 0 {
        let control = Int(Int8(bitPattern: from.load(as: UInt8.self)))
        from += 1
        if control >= 0 {
            let length = min(control + 1, remaining)
            to.copyMemory(from: from, byteCount: length)
            from += control + 1
            to += length
            remaining -= length
        } else if control != -128 {
            let value = from.load(as: UInt8.self)
            from += 1
            let length = min(1 - control, remaining)
            to.initializeMemory(as: UInt8.self, repeating: value, count: length)
            to += length
            remaining -= length
        }
    }
    source.pointee = from
    destination.pointee = to
}
