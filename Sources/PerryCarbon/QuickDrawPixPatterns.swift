#if canImport(Glibc)
import Glibc
#endif
import CPerryCarbon
import Graphite2D
import GraphiteCore

// QuickDraw's pixel maps and pixel patterns: making them, copying them,
// reading them from 'ppat' resources, drawing with them, and the pen and
// background patterns of a port. A pattern of colors draws as a tile of its
// pixels, repeating from the port's origin.

private typealias Color = Graphite2D.RGBColor

// MARK: - Handles of records

func makeHandle<T>(_ record: UnsafeMutablePointer<T>) -> UnsafeMutablePointer<UnsafeMutablePointer<T>?> {
    let handle = malloc(MemoryLayout<UnsafeMutablePointer<T>?>.size)!.assumingMemoryBound(to: UnsafeMutablePointer<T>?.self)
    handle.initialize(to: record)
    return handle
}

func zeroed<T>(_ type: T.Type, extra: Int = 0) -> UnsafeMutablePointer<T>? {
    guard let memory = calloc(1, MemoryLayout<T>.size + extra) else { return nil }
    return memory.assumingMemoryBound(to: T.self)
}

private func freeHandle<T>(_ handle: UnsafeMutablePointer<UnsafeMutablePointer<T>?>?) {
    guard let handle else { return }
    free(handle.pointee)
    free(handle)
}

// MARK: - Color tables

private func copyColorTable(_ table: CTabHandle?) -> CTabHandle? {
    guard let table, let record = table.pointee else { return nil }
    let size = 8 + 8 * (Int(record.pointee.ctSize) + 1)
    guard let memory = malloc(size) else { return nil }
    memory.copyMemory(from: record, byteCount: size)
    return makeHandle(memory.assumingMemoryBound(to: CPerryCarbon.ColorTable.self))
}

private func tableColor(_ table: CTabHandle?, _ index: Int) -> Color {
    guard let record = table?.pointee, index >= 0, index <= Int(record.pointee.ctSize) else { return Color(red: 0, green: 0, blue: 0) }
    let spec = UnsafeRawPointer(record).loadUnaligned(fromByteOffset: 8 + 8 * index, as: ColorSpec.self)
    return Color(red: spec.rgb.red, green: spec.rgb.green, blue: spec.rgb.blue)
}

// MARK: - Pixel maps

/// PixMapHandle NewPixMap(void): a 1-bit map of no size.
@c(_NewPixMap)
public func NewPixMap() -> PixMapHandle? {
    guard let record = zeroed(PixMap.self) else { return nil }
    record.pointee.rowBytes = Int16(bitPattern: 0x8000)
    record.pointee.hRes = 72 << 16
    record.pointee.vRes = 72 << 16
    record.pointee.pixelSize = 1
    record.pointee.cmpCount = 1
    record.pointee.cmpSize = 1
    record.pointee.pmTable = carbon_ctable_new(1)
    return makeHandle(record)
}

/// void DisposePixMap(PixMapHandle pm): the map and its table, not its pixels.
@c(_DisposePixMap)
public func DisposePixMap(_ map: PixMapHandle?) {
    guard let map else { return }
    carbon_ctable_dispose(map.pointee?.pointee.pmTable)
    freeHandle(map)
}

/// void CopyPixMap(PixMapHandle srcPM, PixMapHandle dstPM): the record, with a
/// table of its own.
@c(_CopyPixMap)
public func CopyPixMap(_ source: PixMapHandle?, _ destination: PixMapHandle?) {
    guard let source, let destination, let from = source.pointee, let to = destination.pointee else { return }
    carbon_ctable_dispose(to.pointee.pmTable)
    to.pointee = from.pointee
    to.pointee.pmTable = copyColorTable(from.pointee.pmTable)
}

// MARK: - From pixels to a tile

private func tile(of map: PixMapHandle?, data: Handle?) -> PixelTile? {
    guard let pixmap = map?.pointee?.pointee, let bytes = data?.pointee else { return nil }
    let width = Int(pixmap.bounds.right) - Int(pixmap.bounds.left)
    let height = Int(pixmap.bounds.bottom) - Int(pixmap.bounds.top)
    let stride = Int(pixmap.rowBytes) & 0x3fff
    let depth = Int(pixmap.pixelSize)
    guard width > 0, height > 0, width <= 256, height <= 256, [1, 2, 4, 8, 16, 32].contains(depth) else { return nil }
    let memory = UnsafeRawPointer(bytes)
    var colors = [Color]()
    colors.reserveCapacity(width * height)
    for row in 0..<height {
        let line = memory + row * stride
        for column in 0..<width {
            switch depth {
            case 32:
                let at = line + column * 4
                colors.append(Color(red: UInt16(at.load(fromByteOffset: 1, as: UInt8.self)) * 257,
                                    green: UInt16(at.load(fromByteOffset: 2, as: UInt8.self)) * 257,
                                    blue: UInt16(at.load(fromByteOffset: 3, as: UInt8.self)) * 257))
            case 16:
                let at = line + column * 2
                let value = UInt16(at.load(as: UInt8.self)) << 8 | UInt16(at.load(fromByteOffset: 1, as: UInt8.self))
                func widen(_ v: UInt16) -> UInt16 { UInt16(Int(v & 31) * 0xFFFF / 31) }
                colors.append(Color(red: widen(value >> 10), green: widen(value >> 5), blue: widen(value)))
            default:
                let perByte = 8 / depth
                let byte = Int(line.load(fromByteOffset: column / perByte, as: UInt8.self))
                let shift = (perByte - 1 - column % perByte) * depth
                colors.append(tableColor(pixmap.pmTable, (byte >> shift) & ((1 << depth) - 1)))
            }
        }
    }
    return PixelTile(width: width, height: height, colors: colors)
}

/// The pattern a pixel pattern draws with.
func pattern(from handle: PixPatHandle?) -> Graphite2D.Pattern {
    guard let record = handle?.pointee?.pointee else { return .black }
    var result = withUnsafeBytes(of: record.pat1Data) { Graphite2D.Pattern($0) }
    switch record.patType {
    case 1:
        result.tile = tile(of: record.patMap, data: record.patData)
    case 2:
        if let data = record.patData?.pointee {
            let color = UnsafeRawPointer(data).loadUnaligned(as: CPerryCarbon.RGBColor.self)
            result.tile = PixelTile(width: 1, height: 1, colors: [Color(red: color.red, green: color.green, blue: color.blue)])
        }
    default: break
    }
    return result
}

/// The pen's or the background's pixel pattern, dropped when a bit pattern
/// replaces it.
func clearPixPat(_ field: WritableKeyPath<carbon_port, PixPatHandle?>) {
    guard let port = carbon_current_port() else { return }
    DisposePixPat(port.pointee[keyPath: field])
    port.pointee[keyPath: field] = nil
}

// MARK: - Pixel patterns

/// PixPatHandle NewPixPat(void): a pattern of bits, black.
@c(_NewPixPat)
public func NewPixPat() -> PixPatHandle? {
    guard let record = zeroed(PixPat.self) else { return nil }
    record.pointee.patMap = NewPixMap()
    withUnsafeMutableBytes(of: &record.pointee.pat1Data) { $0.initializeMemory(as: UInt8.self, repeating: 0xFF) }
    return makeHandle(record)
}

/// void DisposePixPat(PixPatHandle pp).
@c(_DisposePixPat)
public func DisposePixPat(_ pattern: PixPatHandle?) {
    guard let pattern else { return }
    if let record = pattern.pointee?.pointee {
        DisposePixMap(record.patMap)
        for data in [record.patData, record.patXData, record.patXMap] {
            if let data { Handles.dispose(UnsafeMutableRawPointer(data)) }
        }
    }
    freeHandle(pattern)
}

private func pixelBytes(of handle: PixPatHandle?) -> [UInt8] {
    guard let record = handle?.pointee?.pointee, let data = record.patData else { return [] }
    return Handles.bytes(UnsafeMutableRawPointer(data))
}

/// void CopyPixPat(PixPatHandle srcPP, PixPatHandle dstPP): all of it, the map,
/// the table and the pixels.
@c(_CopyPixPat)
public func CopyPixPat(_ source: PixPatHandle?, _ destination: PixPatHandle?) {
    guard let source, let destination, let from = source.pointee, let to = destination.pointee, from != to else { return }
    let bytes = pixelBytes(of: source)
    let extra = from.pointee.patXData.map { Handles.bytes(UnsafeMutableRawPointer($0)) }
    DisposePixMap(to.pointee.patMap)
    for data in [to.pointee.patData, to.pointee.patXData, to.pointee.patXMap] {
        if let data { Handles.dispose(UnsafeMutableRawPointer(data)) }
    }
    to.pointee = from.pointee
    to.pointee.patMap = NewPixMap()
    CopyPixMap(from.pointee.patMap, to.pointee.patMap)
    to.pointee.patData = Handles.make(bytes).map { $0.assumingMemoryBound(to: UnsafeMutablePointer<CChar>?.self) }
    to.pointee.patXData = extra.flatMap { Handles.make($0) }.map { $0.assumingMemoryBound(to: UnsafeMutablePointer<CChar>?.self) }
    to.pointee.patXMap = nil
}

/// A gray of the same lightness, as a pattern of bits.
private func grayPattern(_ color: CPerryCarbon.RGBColor) -> [UInt8] {
    let lightness = (Int(color.red) * 3 + Int(color.green) * 6 + Int(color.blue)) / 10
    switch lightness {
    case ..<0x2000: return [UInt8](repeating: 0xFF, count: 8)
    case ..<0x6000: return [0xDD, 0x77, 0xDD, 0x77, 0xDD, 0x77, 0xDD, 0x77]
    case ..<0xA000: return [0xAA, 0x55, 0xAA, 0x55, 0xAA, 0x55, 0xAA, 0x55]
    case ..<0xE000: return [0x88, 0x22, 0x88, 0x22, 0x88, 0x22, 0x88, 0x22]
    default: return [UInt8](repeating: 0, count: 8)
    }
}

/// void MakeRGBPat(PixPatHandle pp, const RGBColor *myColor): a pattern that
/// is one color, with a gray for the bits.
@c(_MakeRGBPat)
public func MakeRGBPat(_ pattern: PixPatHandle?, _ color: UnsafePointer<CPerryCarbon.RGBColor>?) {
    guard let record = pattern?.pointee, let color else { return }
    if let old = record.pointee.patData { Handles.dispose(UnsafeMutableRawPointer(old)) }
    var rgb = color.pointee
    let bytes = withUnsafeBytes(of: &rgb) { Array($0) }
    record.pointee.patType = 2
    record.pointee.patData = Handles.make(bytes).map { $0.assumingMemoryBound(to: UnsafeMutablePointer<CChar>?.self) }
    withUnsafeMutableBytes(of: &record.pointee.pat1Data) { $0.copyBytes(from: grayPattern(color.pointee)) }
}

// MARK: - Resources

func be16(_ bytes: [UInt8], _ at: Int) -> Int { at + 2 <= bytes.count ? Int(bytes[at]) << 8 | Int(bytes[at + 1]) : 0 }
func be32(_ bytes: [UInt8], _ at: Int) -> Int { be16(bytes, at) << 16 | be16(bytes, at + 2) }

/// A pixel map and its pixels, from a resource's bytes: a PixMap record, its
/// color table, and the data it points to.
func readPixMap(_ bytes: [UInt8], mapAt: Int, dataAt: Int) -> (PixMapHandle, Handle?)? {
    guard mapAt + 50 <= bytes.count, let map = NewPixMap(), let record = map.pointee else { return nil }
    record.pointee.rowBytes = Int16(be16(bytes, mapAt + 4))
    record.pointee.bounds = Rect(top: Int16(be16(bytes, mapAt + 6)), left: Int16(be16(bytes, mapAt + 8)),
                                 bottom: Int16(be16(bytes, mapAt + 10)), right: Int16(be16(bytes, mapAt + 12)))
    record.pointee.pixelSize = Int16(be16(bytes, mapAt + 32))
    record.pointee.cmpCount = Int16(be16(bytes, mapAt + 34))
    record.pointee.cmpSize = Int16(be16(bytes, mapAt + 36))
    let tableAt = be32(bytes, mapAt + 42)
    if tableAt + 8 <= bytes.count {
        let count = be16(bytes, tableAt + 6) + 1
        if tableAt + 8 + 8 * count <= bytes.count, let table = zeroed(CPerryCarbon.ColorTable.self, extra: 8 * count) {
            table.pointee.ctSize = Int16(count - 1)
            let base = UnsafeMutableRawPointer(table)
            for entry in 0..<count {
                let at = tableAt + 8 + 8 * entry
                for part in 0..<4 { base.storeBytes(of: UInt16(be16(bytes, at + 2 * part)), toByteOffset: 8 + 8 * entry + 2 * part, as: UInt16.self) }
            }
            carbon_ctable_dispose(record.pointee.pmTable)
            record.pointee.pmTable = makeHandle(table)
        }
    }
    let height = Int(record.pointee.bounds.bottom) - Int(record.pointee.bounds.top)
    let length = (Int(record.pointee.rowBytes) & 0x3fff) * height
    var data: Handle?
    if dataAt + length <= bytes.count {
        data = Handles.make(Array(bytes[dataAt..<dataAt + length])).map { $0.assumingMemoryBound(to: UnsafeMutablePointer<CChar>?.self) }
    }
    return (map, data)
}

/// PixPatHandle GetPixPat(short patID): the 'ppat' resource, as a pattern of
/// bits, of pixels or of one color.
@c(_GetPixPat)
public func GetPixPat(_ id: Int16) -> PixPatHandle? {
    guard let resource = GetResource(0x70706174, id) else { return nil }   // 'ppat'
    let bytes = Handles.bytes(resource)
    guard bytes.count >= 28, let pattern = NewPixPat(), let record = pattern.pointee else { return nil }
    record.pointee.patType = Int16(be16(bytes, 0))
    withUnsafeMutableBytes(of: &record.pointee.pat1Data) { $0.copyBytes(from: bytes[20..<28]) }
    switch record.pointee.patType {
    case 1:
        if let (map, data) = readPixMap(bytes, mapAt: be32(bytes, 2), dataAt: be32(bytes, 6)) {
            DisposePixMap(record.pointee.patMap)
            record.pointee.patMap = map
            record.pointee.patData = data
        }
    case 2:
        let dataAt = be32(bytes, 6)
        if dataAt + 6 <= bytes.count {
            var color = CPerryCarbon.RGBColor(red: UInt16(be16(bytes, dataAt)), green: UInt16(be16(bytes, dataAt + 2)),
                                              blue: UInt16(be16(bytes, dataAt + 4)))
            MakeRGBPat(pattern, &color)
        }
    default: break
    }
    return pattern
}

/// PatHandle GetPattern(short patternID): the 'PAT ' resource.
@c(_GetPattern)
public func GetPattern(_ id: Int16) -> UnsafeMutableRawPointer? {
    GetResource(0x50415420, id)
}

/// void GetIndPattern(Pattern *thePat, short patternListID, short index): the
/// index'th of a 'PAT#' resource's patterns, counted from 1.
@c(_GetIndPattern)
public func GetIndPattern(_ pattern: UnsafeMutableRawPointer?, _ list: Int16, _ index: Int16) {
    guard let pattern, let resource = GetResource(0x5041542E, list) else { return }
    _ = resource
    let bytes = Handles.bytes(resource)
    guard index >= 1, index <= be16(bytes, 0), 2 + 8 * Int(index) <= bytes.count else { return }
    bytes.withUnsafeBytes { pattern.copyMemory(from: $0.baseAddress! + 2 + 8 * (Int(index) - 1), byteCount: 8) }
}

// MARK: - Pen and background

private func keep(_ pattern: PixPatHandle?, _ field: WritableKeyPath<carbon_port, PixPatHandle?>, of port: CGrafPtr) {
    DisposePixPat(port.pointee[keyPath: field])
    guard let pattern else { return port.pointee[keyPath: field] = nil }
    let copy = NewPixPat()
    CopyPixPat(pattern, copy)
    port.pointee[keyPath: field] = copy
}

/// void PenPixPat(PixPatHandle pp).
@c(_PenPixPat)
public func PenPixPat(_ pattern: PixPatHandle?) {
    guard pattern != nil else { return }
    keep(pattern, \.penPixPat, of: carbon_current_port())
}

/// void BackPixPat(PixPatHandle pp).
@c(_BackPixPat)
public func BackPixPat(_ pattern: PixPatHandle?) {
    guard pattern != nil else { return }
    keep(pattern, \.backPixPat, of: carbon_current_port())
}

/// void BackPat(const Pattern *pat).
@c(_BackPat)
public func BackPat(_ address: UnsafeRawPointer?) {
    guard let address else { return }
    clearPixPat(\.backPixPat)
    withUnsafeMutableBytes(of: &carbon_current_port().pointee.backPattern) {
        $0.copyMemory(from: UnsafeRawBufferPointer(start: address, count: 8))
    }
}

private func port(_ port: CGrafPtr?) -> CGrafPtr? {
    guard let port, port.pointee.magic == CARBON_PORT_MAGIC else { return nil }
    return port
}

/// What a port draws with, into a pixel pattern of the caller's: a copy of its
/// pixel pattern, or its bits.
private func give(_ field: WritableKeyPath<carbon_port, PixPatHandle?>, bits: [UInt8], from port: CGrafPtr, into pattern: PixPatHandle?) -> PixPatHandle? {
    guard let pattern else { return nil }
    if let own = port.pointee[keyPath: field] {
        CopyPixPat(own, pattern)
    } else if let record = pattern.pointee {
        record.pointee.patType = 0
        withUnsafeMutableBytes(of: &record.pointee.pat1Data) { $0.copyBytes(from: bits) }
    }
    return pattern
}

/// PixPatHandle GetPortPenPixPat(CGrafPtr port, PixPatHandle penPattern).
@c(_GetPortPenPixPat)
public func GetPortPenPixPat(_ target: CGrafPtr?, _ pattern: PixPatHandle?) -> PixPatHandle? {
    guard let target = port(target) else { return pattern }
    return give(\.penPixPat, bits: withUnsafeBytes(of: target.pointee.penPattern) { Array($0) }, from: target, into: pattern)
}

/// PixPatHandle GetPortBackPixPat(CGrafPtr port, PixPatHandle backPattern).
@c(_GetPortBackPixPat)
public func GetPortBackPixPat(_ target: CGrafPtr?, _ pattern: PixPatHandle?) -> PixPatHandle? {
    guard let target = port(target) else { return pattern }
    return give(\.backPixPat, bits: withUnsafeBytes(of: target.pointee.backPattern) { Array($0) }, from: target, into: pattern)
}

/// PixPatHandle GetPortFillPixPat(CGrafPtr port, PixPatHandle fillPattern).
@c(_GetPortFillPixPat)
public func GetPortFillPixPat(_ target: CGrafPtr?, _ pattern: PixPatHandle?) -> PixPatHandle? {
    guard let target = port(target) else { return pattern }
    return give(\.fillPixPat, bits: [UInt8](repeating: 0xFF, count: 8), from: target, into: pattern)
}

/// void SetPortPenPixPat(CGrafPtr port, PixPatHandle penPattern).
@c(_SetPortPenPixPat)
public func SetPortPenPixPat(_ target: CGrafPtr?, _ pattern: PixPatHandle?) {
    if let target = port(target) { keep(pattern, \.penPixPat, of: target) }
}

/// void SetPortBackPixPat(CGrafPtr port, PixPatHandle backPattern).
@c(_SetPortBackPixPat)
public func SetPortBackPixPat(_ target: CGrafPtr?, _ pattern: PixPatHandle?) {
    if let target = port(target) { keep(pattern, \.backPixPat, of: target) }
}

/// void SetPortFillPixPat(CGrafPtr port, PixPatHandle penPattern).
@c(_SetPortFillPixPat)
public func SetPortFillPixPat(_ target: CGrafPtr?, _ pattern: PixPatHandle?) {
    if let target = port(target) { keep(pattern, \.fillPixPat, of: target) }
}

// MARK: - Filling

/// void FillCRect(const Rect *r, PixPatHandle pp).
@c(_FillCRect)
public func FillCRect(_ rect: UnsafePointer<Rect>?, _ pattern: PixPatHandle?) {
    guard pattern != nil else { return }
    rectangle(.fill(PerryCarbon.pattern(from: pattern)), rect)
}

/// void FillCOval(const Rect *r, PixPatHandle pp).
@c(_FillCOval)
public func FillCOval(_ rect: UnsafePointer<Rect>?, _ pattern: PixPatHandle?) {
    guard pattern != nil else { return }
    oval(.fill(PerryCarbon.pattern(from: pattern)), rect)
}

/// void FillCRoundRect(const Rect *r, short ovalWidth, short ovalHeight, PixPatHandle pp).
@c(_FillCRoundRect)
public func FillCRoundRect(_ rect: UnsafePointer<Rect>?, _ width: Int16, _ height: Int16, _ pattern: PixPatHandle?) {
    guard pattern != nil else { return }
    roundRect(.fill(PerryCarbon.pattern(from: pattern)), rect, width, height)
}

/// void FillCArc(const Rect *r, short startAngle, short arcAngle, PixPatHandle pp).
@c(_FillCArc)
public func FillCArc(_ rect: UnsafePointer<Rect>?, _ start: Int16, _ angle: Int16, _ pattern: PixPatHandle?) {
    guard pattern != nil else { return }
    arc(.fill(PerryCarbon.pattern(from: pattern)), rect, start, angle)
}

/// void FillCRgn(RgnHandle rgn, PixPatHandle pp).
@c(_FillCRgn)
public func FillCRgn(_ region: RgnHandle?, _ pattern: PixPatHandle?) {
    guard pattern != nil else { return }
    regionShape(.fill(PerryCarbon.pattern(from: pattern)), region)
}

/// void FillCPoly(PolyHandle poly, PixPatHandle pp).
@c(_FillCPoly)
public func FillCPoly(_ polygon: UnsafeMutablePointer<UnsafeMutableRawPointer?>?, _ pattern: PixPatHandle?) {
    guard pattern != nil else { return }
    draw(.fill(PerryCarbon.pattern(from: pattern)), polygon)
}
