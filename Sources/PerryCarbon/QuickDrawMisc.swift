#if canImport(Glibc)
import Glibc
#endif
import CPerryCarbon
import Graphite2D
import GraphiteCore
import Synchronization

// The rest of QuickDraw's calls: the standard drawing procedures and the
// tables of them, regions as handles, graphics devices, color cursors, saved
// bits, the inverse color table, and the calls whose services aren't here.

private let unimplemented: Int16 = -4

// MARK: - The standard drawing procedures

/// The verbs a drawing procedure is given.
private func operation(_ verb: Int16) -> ShapeOperation? {
    switch verb {
    case 0: return .frame
    case 1: return .paint
    case 2: return .erase
    case 3: return .invert
    case 4:
        guard let port = carbon_current_port() else { return nil }
        return .fill(withUnsafeBytes(of: port.pointee.penPattern) { Graphite2D.Pattern($0) })
    default: return nil
    }
}

/// void StdRect(GrafVerb verb, const Rect *r).
@c(_StdRect)
public func StdRect(_ verb: Int16, _ rect: UnsafePointer<Rect>?) {
    if let operation = operation(verb) { rectangle(operation, rect) }
}

/// void StdRRect(GrafVerb verb, const Rect *r, short ovalWidth, short ovalHeight).
@c(_StdRRect)
public func StdRRect(_ verb: Int16, _ rect: UnsafePointer<Rect>?, _ width: Int16, _ height: Int16) {
    if let operation = operation(verb) { roundRect(operation, rect, width, height) }
}

/// void StdOval(GrafVerb verb, const Rect *r).
@c(_StdOval)
public func StdOval(_ verb: Int16, _ rect: UnsafePointer<Rect>?) {
    if let operation = operation(verb) { oval(operation, rect) }
}

/// void StdArc(GrafVerb verb, const Rect *r, short startAngle, short arcAngle).
@c(_StdArc)
public func StdArc(_ verb: Int16, _ rect: UnsafePointer<Rect>?, _ start: Int16, _ angle: Int16) {
    if let operation = operation(verb) { arc(operation, rect, start, angle) }
}

/// void StdPoly(GrafVerb verb, PolyHandle poly).
@c(_StdPoly)
public func StdPoly(_ verb: Int16, _ polygon: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) {
    if let operation = operation(verb) { draw(operation, polygon) }
}

/// void StdRgn(GrafVerb verb, RgnHandle rgn).
@c(_StdRgn)
public func StdRgn(_ verb: Int16, _ region: RgnHandle?) {
    if let operation = operation(verb) { regionShape(operation, region) }
}

/// void StdLine(Point newPt): from the pen to the point.
@c(_StdLine)
public func StdLine(_ point: Point) { LineTo(point.h, point.v) }

/// void StdBits(const BitMap *srcBits, const Rect *srcRect, const Rect *dstRect,
/// short mode, RgnHandle maskRgn): copies into the current port.
@c(_StdBits)
public func StdBits(_ source: UnsafePointer<BitMap>?, _ sourceRect: UnsafePointer<Rect>?, _ destinationRect: UnsafePointer<Rect>?,
                    _ mode: Int16, _ mask: RgnHandle?) {
    CopyBits(source, carbon_GetPortBitMapForCopyBits(carbon_current_port()), sourceRect, destinationRect, mode, mask)
}

/// void StdComment(short kind, short dataSize, Handle dataHandle): comments
/// only mean something to a picture.
@c(_StdComment)
public func StdComment(_ kind: Int16, _ size: Int16, _ data: UnsafeMutableRawPointer?) {}

/// void StdGetPic(void *dataPtr, short byteCount) and StdPutPic: a picture's
/// bytes are read and written by the picture itself.
@c(_StdGetPic)
public func StdGetPic(_ data: UnsafeMutableRawPointer?, _ count: Int16) {}

@c(_StdPutPic)
public func StdPutPic(_ data: UnsafeRawPointer?, _ count: Int16) {}

/// void StdOpcode(const Rect *fromRect, const Rect *toRect, UInt16 opcode, SInt16 version).
@c(_StdOpcode)
public func StdOpcode(_ from: UnsafePointer<Rect>?, _ to: UnsafePointer<Rect>?, _ opcode: UInt16, _ version: Int16) {}

/// void StdText(short count, const void *textAddr, Point numer, Point denom).
@c(_StdText)
public func StdText(_ count: Int16, _ text: UnsafeRawPointer?, _ numerator: Point, _ denominator: Point) {
    DrawText(text, 0, count)
}

/// short StdTxMeas(short byteCount, const void *textAddr, Point *numer, Point *denom, FontInfo *info).
@c(_StdTxMeas)
public func StdTxMeas(_ count: Int16, _ text: UnsafeRawPointer?, _ numerator: UnsafeMutablePointer<Point>?,
                      _ denominator: UnsafeMutablePointer<Point>?, _ info: UnsafeMutablePointer<FontInfo>?) -> Int16 {
    info.map { GetFontInfo($0) }
    return TextWidth(text, 0, count)
}

private typealias RectProc = @convention(c) (Int16, UnsafePointer<Rect>?) -> Void
private typealias RRectProc = @convention(c) (Int16, UnsafePointer<Rect>?, Int16, Int16) -> Void
private typealias ArcProc = @convention(c) (Int16, UnsafePointer<Rect>?, Int16, Int16) -> Void
private typealias PolyProc = @convention(c) (Int16, UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Void
private typealias RgnProc = @convention(c) (Int16, RgnHandle?) -> Void
private typealias BitsProc = @convention(c) (UnsafePointer<BitMap>?, UnsafePointer<Rect>?, UnsafePointer<Rect>?, Int16, RgnHandle?) -> Void
private typealias CommentProc = @convention(c) (Int16, Int16, UnsafeMutableRawPointer?) -> Void
private typealias TextProc = @convention(c) (Int16, UnsafeRawPointer?, Point, Point) -> Void
private typealias MeasProc = @convention(c) (Int16, UnsafeRawPointer?, UnsafeMutablePointer<Point>?, UnsafeMutablePointer<Point>?,
                                              UnsafeMutablePointer<FontInfo>?) -> Int16
private typealias LineProc = @convention(c) (Point) -> Void
private typealias GetProc = @convention(c) (UnsafeMutableRawPointer?, Int16) -> Void
private typealias PutProc = @convention(c) (UnsafeRawPointer?, Int16) -> Void
private typealias OpcodeProc = @convention(c) (UnsafePointer<Rect>?, UnsafePointer<Rect>?, UInt16, Int16) -> Void

/// The addresses of the standard procedures, in the order of QDProcs: text,
/// line, rect, rRect, oval, arc, poly, rgn, bits, comment, txMeas, getPic, putPic.
private func standardProcedures() -> [UnsafeRawPointer?] {
    func address<T>(_ procedure: T) -> UnsafeRawPointer? { unsafeBitCast(procedure, to: UnsafeRawPointer?.self) }
    return [address(StdText as TextProc), address(StdLine as LineProc), address(StdRect as RectProc), address(StdRRect as RRectProc),
            address(StdOval as RectProc), address(StdArc as ArcProc), address(StdPoly as PolyProc), address(StdRgn as RgnProc),
            address(StdBits as BitsProc), address(StdComment as CommentProc), address(StdTxMeas as MeasProc),
            address(StdGetPic as GetProc), address(StdPutPic as PutProc)]
}

/// void SetStdProcs(QDProcs *procs).
@c(_SetStdProcs)
public func SetStdProcs(_ procedures: UnsafeMutablePointer<UnsafeRawPointer?>?) {
    guard let procedures else { return }
    for (index, address) in standardProcedures().enumerated() { procedures[index] = address }
}

/// void SetStdCProcs(CQDProcs *procs): the same, then the opcode procedure.
@c(_SetStdCProcs)
public func SetStdCProcs(_ procedures: UnsafeMutablePointer<UnsafeRawPointer?>?) {
    guard let procedures else { return }
    SetStdProcs(procedures)
    procedures[13] = unsafeBitCast(StdOpcode as OpcodeProc, to: UnsafeRawPointer?.self)
    for index in 14..<19 { procedures[index] = nil }
}

/// void SetPortCustomXFerProc and GetPortCustomXFerProc: kept for the port.
@c(_SetPortCustomXFerProc)
public func SetPortCustomXFerProc(_ port: CGrafPtr?, _ procedure: UnsafeMutableRawPointer?, _ flags: UInt32, _ refCon: UInt32) -> Int16 {
    guard let port, port.pointee.magic == CARBON_PORT_MAGIC else { return -50 }
    port.pointee.customXFerProc = procedure
    port.pointee.customXFerFlags = flags
    port.pointee.customXFerRefCon = refCon
    return 0
}

@c(_GetPortCustomXFerProc)
public func GetPortCustomXFerProc(_ port: CGrafPtr?, _ procedure: UnsafeMutablePointer<UnsafeMutableRawPointer?>?,
                                  _ flags: UnsafeMutablePointer<UInt32>?, _ refCon: UnsafeMutablePointer<UInt32>?) -> Int16 {
    guard let port, port.pointee.magic == CARBON_PORT_MAGIC else { return -50 }
    procedure?.pointee = port.pointee.customXFerProc
    flags?.pointee = port.pointee.customXFerFlags
    refCon?.pointee = port.pointee.customXFerRefCon
    return 0
}

// MARK: - Ports of other kinds

/// void SetPortPix(PixMapHandle pm): the port's pixel map.
@c(_SetPortPix)
public func SetPortPix(_ map: PixMapHandle?) {
    guard let map, let port = carbon_current_port() else { return }
    port.pointee.pixmap = map
    port.pointee.ownsPixels = false
    if let pixmap = map.pointee?.pointee { port.pointee.portRect = pixmap.bounds }
}

/// void SetPortBits(const BitMap *bm): a bitmap of 1 bit, which the ports of
/// 16 and 32 bits drawn here can't draw into, so the port is left as it was.
@c(_SetPortBits)
public func SetPortBits(_ bits: UnsafePointer<BitMap>?) {}

// MARK: - Regions as handles

/// void RgnToHandle(RgnHandle region, Handle flattenedRgnDataHdl): the
/// region's record, in a handle.
@c(_RgnToHandle)
public func RgnToHandle(_ region: RgnHandle?, _ target: UnsafeMutableRawPointer?) {
    guard let region, let block = region.pointee, let target else { return }
    let size = max(10, Int(block.pointee.rgnSize))
    let bytes = Array(UnsafeRawBufferPointer(start: UnsafeRawPointer(block), count: size))
    _ = Handles.set(target, to: bytes)
}

/// void HandleToRgn(Handle oldRegion, RgnHandle region): a region of the
/// record a handle holds.
@c(_HandleToRgn)
public func HandleToRgn(_ source: UnsafeMutableRawPointer?, _ region: RgnHandle?) {
    guard let source, let region else { return }
    let bytes = Handles.bytes(source)
    guard bytes.count >= 10, let memory = malloc(bytes.count) else { return }
    bytes.withUnsafeBytes { memory.copyMemory(from: $0.baseAddress!, byteCount: bytes.count) }
    free(region.pointee)
    region.pointee = memory.assumingMemoryBound(to: carbon_region.self)
}

// MARK: - Graphics devices

/// void InitGDevice(short qdRefNum, long mode, GDHandle gdh).
@c(_InitGDevice)
public func InitGDevice(_ refNum: Int16, _ mode: Int32, _ device: GDHandle?) {
    guard let record = device?.pointee else { return }
    record.pointee.gdRefNum = refNum
    record.pointee.gdMode = mode
}

/// GDHandle NewGDevice(short refNum, long mode): a direct device of no pixels.
@c(_NewGDevice)
public func NewGDevice(_ refNum: Int16, _ mode: Int32) -> GDHandle? {
    guard let record = zeroed(GDevice.self) else { return nil }
    record.pointee.gdType = 2
    record.pointee.gdPMap = NewPixMap()
    if let map = record.pointee.gdPMap?.pointee {
        map.pointee.pixelType = 16
        map.pointee.pixelSize = 32
        map.pointee.cmpCount = 3
        map.pointee.cmpSize = 8
    }
    let device = makeHandle(record)
    InitGDevice(refNum, mode, device)
    return device
}

/// void DisposeGDevice(GDHandle gdh): never the screen's own.
@c(_DisposeGDevice)
public func DisposeGDevice(_ device: GDHandle?) {
    guard let device, device != carbon_main_device() else { return }
    DisposePixMap(device.pointee?.pointee.gdPMap)
    free(device.pointee)
    free(device)
}

/// void DeviceLoop(RgnHandle drawingRgn, DeviceLoopDrawingUPP drawingProc,
/// long userData, DeviceLoopFlags flags): the one screen's, if the region is on it.
@c(_DeviceLoop)
public func DeviceLoop(_ region: RgnHandle?, _ procedure: UnsafeRawPointer?, _ data: Int32, _ flags: UInt32) {
    guard let region, let procedure, let device = carbon_main_device(), let record = device.pointee else { return }
    let screen = GraphiteCore.Rect(record.pointee.gdRect)
    guard Regions.load(region).intersects(screen) else { return }
    typealias Drawing = @convention(c) (Int16, Int16, GDHandle?, Int32) -> Void
    unsafeBitCast(procedure, to: Drawing.self)(32, record.pointee.gdFlags, device, data)
}

// MARK: - Inverse color tables

/// void GetSubTable(CTabHandle myColors, short iTabRes, CTabHandle targetTbl):
/// each of the target's entries is the one of myColors nearest the color it had.
@c(_GetSubTable)
public func GetSubTable(_ colors: CTabHandle?, _ resolution: Int16, _ target: CTabHandle?) {
    guard let source = colors?.pointee, let destination = target?.pointee else { return }
    let table = ColorTable(colors: (0...Int(source.pointee.ctSize)).map { entry in
        let spec = UnsafeRawPointer(source).loadUnaligned(fromByteOffset: 8 + 8 * entry, as: ColorSpec.self)
        return Graphite2D.RGBColor(red: spec.rgb.red, green: spec.rgb.green, blue: spec.rgb.blue)
    })
    for entry in 0...Int(destination.pointee.ctSize) {
        let at = 8 + 8 * entry
        var spec = UnsafeRawPointer(destination).loadUnaligned(fromByteOffset: at, as: ColorSpec.self)
        let nearest = table.index(of: Graphite2D.RGBColor(red: spec.rgb.red, green: spec.rgb.green, blue: spec.rgb.blue))
        let found = UnsafeRawPointer(source).loadUnaligned(fromByteOffset: 8 + 8 * nearest, as: ColorSpec.self)
        spec.rgb = found.rgb
        UnsafeMutableRawPointer(destination).storeBytes(of: spec, toByteOffset: at, as: ColorSpec.self)
    }
}

/// void MakeITable(CTabHandle cTabH, ITabHandle iTabH, short res): a seed, the
/// resolution, and the index of the nearest color for each cell of
/// `res` bits of each part. The handle is resized to hold them.
@c(_MakeITable)
public func MakeITable(_ colors: CTabHandle?, _ inverse: UnsafeMutableRawPointer?, _ resolution: Int16) {
    guard let colors, let source = colors.pointee, let inverse else { return }
    let bits = [3, 4, 5].contains(Int(resolution)) ? Int(resolution) : 4
    let table = ColorTable(colors: (0...Int(source.pointee.ctSize)).map { entry in
        let spec = UnsafeRawPointer(source).loadUnaligned(fromByteOffset: 8 + 8 * entry, as: ColorSpec.self)
        return Graphite2D.RGBColor(red: spec.rgb.red, green: spec.rgb.green, blue: spec.rgb.blue)
    })
    let cells = 1 << (3 * bits)
    var bytes = [UInt8](repeating: 0, count: 6 + cells)
    let seed = UInt32(bitPattern: source.pointee.ctSeed)
    for (offset, shift) in [(0, 24), (1, 16), (2, 8), (3, 0)] { bytes[offset] = UInt8(truncatingIfNeeded: seed >> UInt32(shift)) }
    bytes[4] = UInt8(bits >> 8)
    bytes[5] = UInt8(bits & 0xFF)
    let scale = 0xFFFF / ((1 << bits) - 1)
    for cell in 0..<cells {
        let red = (cell >> (2 * bits)) & ((1 << bits) - 1), green = (cell >> bits) & ((1 << bits) - 1), blue = cell & ((1 << bits) - 1)
        bytes[6 + cell] = UInt8(truncatingIfNeeded: table.index(of: Graphite2D.RGBColor(
            red: UInt16(red * scale), green: UInt16(green * scale), blue: UInt16(blue * scale))))
    }
    _ = Handles.set(inverse, to: bytes)
}

// MARK: - Color cursors

/// CCrsrHandle GetCCursor(short crsrID): the 'crsr' resource.
@c(_GetCCursor)
public func GetCCursor(_ id: Int16) -> CCrsrHandle? {
    guard let resource = GetResource(0x63727372, id) else { return nil }   // 'crsr'
    let bytes = Handles.bytes(resource)
    guard bytes.count >= 96, let record = zeroed(CCrsr.self) else { return nil }
    record.pointee.crsrType = Int16(be16(bytes, 0))
    withUnsafeMutableBytes(of: &record.pointee.crsr1Data) { target in
        for word in 0..<16 { target.storeBytes(of: UInt16(be16(bytes, 14 + 2 * word)), toByteOffset: 2 * word, as: UInt16.self) }
    }
    withUnsafeMutableBytes(of: &record.pointee.crsrMask) { target in
        for word in 0..<16 { target.storeBytes(of: UInt16(be16(bytes, 46 + 2 * word)), toByteOffset: 2 * word, as: UInt16.self) }
    }
    record.pointee.crsrHotSpot = Point(v: Int16(be16(bytes, 78)), h: Int16(be16(bytes, 80)))
    record.pointee.crsrID = Int32(be32(bytes, 88))
    if record.pointee.crsrType == Int16(bitPattern: 0x8001), let (map, data) = readPixMap(bytes, mapAt: be32(bytes, 2), dataAt: be32(bytes, 6)) {
        record.pointee.crsrMap = map
        record.pointee.crsrData = data
    }
    return makeHandle(record)
}

/// void SetCCursor(CCrsrHandle cCrsr), AllocCursor: the pointer is the
/// system's, as SetCursor leaves it.
@c(_SetCCursor)
public func SetCCursor(_ cursor: CCrsrHandle?) { carbon_SetCursor(nil) }

@c(_AllocCursor)
public func AllocCursor() {}

/// void DisposeCCursor(CCrsrHandle cCrsr).
@c(_DisposeCCursor)
public func DisposeCCursor(_ cursor: CCrsrHandle?) {
    guard let cursor else { return }
    if let record = cursor.pointee?.pointee {
        DisposePixMap(record.crsrMap)
        for data in [record.crsrData, record.crsrXData] { if let data { Handles.dispose(UnsafeMutableRawPointer(data)) } }
    }
    free(cursor.pointee)
    free(cursor)
}

private let arrow = Mutex<[UInt8]?>(nil)

/// Cursor *GetQDGlobalsArrow(Cursor *arrow).
@c(_GetQDGlobalsArrow)
public func GetQDGlobalsArrow(_ cursor: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let cursor else { return nil }
    let bytes = arrow.withLock { $0 } ?? Graphite2D.Cursor.arrow.curs
    bytes.withUnsafeBytes { cursor.copyMemory(from: $0.baseAddress!, byteCount: min(68, $0.count)) }
    return cursor
}

/// void SetQDGlobalsArrow(const Cursor *arrow).
@c(_SetQDGlobalsArrow)
public func SetQDGlobalsArrow(_ cursor: UnsafeRawPointer?) {
    guard let cursor else { return }
    arrow.withLock { $0 = Array(UnsafeRawBufferPointer(start: cursor, count: 68)) }
}

private let cursorScale = Mutex<Float>(1)

/// OSStatus QDSetCursorScale(float scale), QDGetCursorScale.
@c(_QDSetCursorScale)
public func QDSetCursorScale(_ scale: Float) -> Int32 {
    guard scale >= 0.5 else { return -50 }
    cursorScale.withLock { $0 = scale }
    return 0
}

@c(_QDGetCursorScale)
public func QDGetCursorScale(_ scale: UnsafeMutablePointer<Float>?) -> Int32 {
    guard let scale else { return -50 }
    scale.pointee = cursorScale.withLock { $0 }
    return 0
}

/// Boolean QDIsNamedPixMapCursorRegistered(const char name[128]).
@c(_QDIsNamedPixMapCursorRegistered)
public func QDIsNamedPixMapCursorRegistered(_ name: UnsafePointer<CChar>?) -> UInt8 {
    guard let name else { return 0 }
    return carbon_named_cursor_exists(name) ? 1 : 0
}

/// const char *QDGetCursorNameForSystemCursor(QDXSystemCursorID cursorID): none, as for an id out of range.
@c(_QDGetCursorNameForSystemCursor)
public func QDGetCursorNameForSystemCursor(_ id: UInt32) -> UnsafePointer<CChar>? { nil }

/// OSStatus QDGetCursorData(Boolean contextCursor, PixMapHandle *crsrData, Point *hotSpot): no cursor image is kept.
@c(_QDGetCursorData)
public func QDGetCursorData(_ context: UInt8, _ data: UnsafeMutablePointer<PixMapHandle?>?, _ hotSpot: UnsafeMutablePointer<Point>?) -> Int32 {
    data?.pointee = nil
    return -50
}

// MARK: - Saved bits

private final class SavedBits {
    let bounds: GraphiteCore.Rect
    let bytes: [UInt8]
    init(bounds: GraphiteCore.Rect, bytes: [UInt8]) { self.bounds = bounds; self.bytes = bytes }
}

/// QDRegionBitsRef QDSaveRegionBits(RgnHandle region): the port's pixels within the region's bounds.
@c(_QDSaveRegionBits)
public func QDSaveRegionBits(_ region: RgnHandle?) -> UnsafeMutableRawPointer? {
    guard let port = carbon_current_port(), let pixmap = port.pointee.pixmap?.pointee, let base = pixmap.pointee.baseAddr,
          let format = PixelFormat(depth: Int(pixmap.pointee.pixelSize)) else { return nil }
    let bounds = Regions.load(region).bounds.intersection(GraphiteCore.Rect(pixmap.pointee.bounds))
    guard !bounds.isEmpty else { return nil }
    let buffer = PixelBuffer(wrapping: base, rowBytes: Int(pixmap.pointee.rowBytes & 0x3fff), bounds: GraphiteCore.Rect(pixmap.pointee.bounds), format: format)
    var bytes = [UInt8]()
    for row in Int(bounds.top)..<Int(bounds.bottom) {
        for column in Int(bounds.left)..<Int(bounds.right) {
            let value = buffer.value(at: GraphiteCore.Point(v: Int16(row), h: Int16(column))) ?? 0
            for shift in stride(from: 24, through: 0, by: -8) { bytes.append(UInt8(truncatingIfNeeded: value >> UInt32(shift))) }
        }
    }
    return Unmanaged.passRetained(SavedBits(bounds: bounds, bytes: bytes)).toOpaque()
}

/// OSStatus QDRestoreRegionBits(RgnHandle region, QDRegionBitsRef regionBits): the saved pixels, within the region.
@c(_QDRestoreRegionBits)
public func QDRestoreRegionBits(_ region: RgnHandle?, _ bits: UnsafeMutableRawPointer?) -> Int32 {
    guard let bits else { return -50 }
    let saved = Unmanaged<SavedBits>.fromOpaque(bits).takeUnretainedValue()
    guard let port = carbon_current_port(), let pixmap = port.pointee.pixmap?.pointee, let base = pixmap.pointee.baseAddr,
          let format = PixelFormat(depth: Int(pixmap.pointee.pixelSize)) else { return -50 }
    let buffer = PixelBuffer(wrapping: base, rowBytes: Int(pixmap.pointee.rowBytes & 0x3fff), bounds: GraphiteCore.Rect(pixmap.pointee.bounds), format: format)
    let area = Regions.load(region)
    var at = 0
    for row in Int(saved.bounds.top)..<Int(saved.bounds.bottom) {
        for column in Int(saved.bounds.left)..<Int(saved.bounds.right) {
            let point = GraphiteCore.Point(v: Int16(row), h: Int16(column))
            let value = UInt32(saved.bytes[at]) << 24 | UInt32(saved.bytes[at + 1]) << 16 | UInt32(saved.bytes[at + 2]) << 8 | UInt32(saved.bytes[at + 3])
            if area.contains(point) { buffer.setValue(value, at: point) }
            at += 4
        }
    }
    return 0
}

/// OSStatus QDDisposeRegionBits(QDRegionBitsRef regionBits).
@c(_QDDisposeRegionBits)
public func QDDisposeRegionBits(_ bits: UnsafeMutableRawPointer?) -> Int32 {
    guard let bits else { return -50 }
    Unmanaged<SavedBits>.fromOpaque(bits).release()
    return 0
}

// MARK: - Core Graphics contexts

private let graphics = "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics"

#if _pointerBitWidth(_32)
private typealias Scalar = Float
#else
private typealias Scalar = Double
#endif

private struct Box { var x, y, width, height: Scalar }

/// OSStatus QDBeginCGContext(CGrafPtr inPort, CGContextRef *outContext).
@c(_QDBeginCGContext)
public func QDBeginCGContext(_ port: CGrafPtr?, _ context: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    carbon_CreateCGContextForPort(port, context)
}

/// OSStatus QDEndCGContext(CGrafPtr inPort, CGContextRef *inoutContext): released, and what it drew shown.
@c(_QDEndCGContext)
public func QDEndCGContext(_ port: CGrafPtr?, _ context: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let context, let value = context.pointee else { return -50 }
    typealias Release = @convention(c) (UnsafeMutableRawPointer?) -> Void
    if let release = carbon_function(graphics, "_CGContextRelease") { unsafeBitCast(release, to: Release.self)(value) }
    context.pointee = nil
    if let port { carbon_port_flush(port) }
    return 0
}

/// OSStatus SyncCGContextOriginWithPort(CGContextRef inContext, CGrafPtr port): the context is over the port's pixels from its first, so they agree.
@c(_SyncCGContextOriginWithPort)
public func SyncCGContextOriginWithPort(_ context: UnsafeMutableRawPointer?, _ port: CGrafPtr?) -> Int32 {
    context == nil || port == nil ? -50 : 0
}

/// OSStatus ClipCGContextToRegion(CGContextRef gc, const Rect *portRect, RgnHandle region).
@c(_ClipCGContextToRegion)
public func ClipCGContextToRegion(_ context: UnsafeMutableRawPointer?, _ portRect: UnsafePointer<Rect>?, _ region: RgnHandle?) -> Int32 {
    guard let context, let portRect, let region else { return -50 }
    typealias Clip = @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer?, Int) -> Void
    guard let function = carbon_function(graphics, "_CGContextClipToRects") else { return -4 }
    let origin = portRect.pointee
    let height = Int(origin.bottom) - Int(origin.top)
    let boxes = Regions.load(region).rectangles.map { rect in
        Box(x: Scalar(Int(rect.left) - Int(origin.left)), y: Scalar(height - (Int(rect.bottom) - Int(origin.top))),
            width: Scalar(rect.width), height: Scalar(rect.height))
    }
    boxes.withUnsafeBufferPointer { unsafeBitCast(function, to: Clip.self)(context, UnsafeRawPointer($0.baseAddress), $0.count) }
    return 0
}

// MARK: - Services that aren't here

/// Cursor components and ColorSync matching: nothing here supplies them.
@c(_OpenCursorComponent)
public func OpenCursorComponent(_ component: UnsafeMutableRawPointer?, _ instance: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int16 {
    instance?.pointee = nil
    return unimplemented
}

@c(_CloseCursorComponent)
public func CloseCursorComponent(_ instance: UnsafeMutableRawPointer?) -> Int16 { unimplemented }

@c(_SetCursorComponent)
public func SetCursorComponent(_ instance: UnsafeMutableRawPointer?) -> Int16 { unimplemented }

@c(_CursorComponentChanged)
public func CursorComponentChanged(_ instance: UnsafeMutableRawPointer?) -> Int16 { unimplemented }

@c(_CursorComponentSetData)
public func CursorComponentSetData(_ instance: UnsafeMutableRawPointer?, _ data: Int32) -> Int16 { unimplemented }

@c(_CWMatchPixMap)
public func CWMatchPixMap(_ world: UnsafeMutableRawPointer?, _ map: UnsafeMutableRawPointer?, _ progress: UnsafeRawPointer?,
                          _ refCon: UnsafeMutableRawPointer?) -> Int32 { -4 }

@c(_CWCheckPixMap)
public func CWCheckPixMap(_ world: UnsafeMutableRawPointer?, _ map: UnsafeMutableRawPointer?, _ progress: UnsafeRawPointer?,
                          _ refCon: UnsafeMutableRawPointer?, _ result: UnsafeMutableRawPointer?) -> Int32 { -4 }

@c(_NCMBeginMatching)
public func NCMBeginMatching(_ source: UnsafeMutableRawPointer?, _ destination: UnsafeMutableRawPointer?,
                             _ match: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    match?.pointee = nil
    return -4
}

@c(_CMEndMatching)
public func CMEndMatching(_ match: UnsafeMutableRawPointer?) {}

@c(_NCMDrawMatchedPicture)
public func NCMDrawMatchedPicture(_ picture: UnsafeMutableRawPointer?, _ destination: UnsafeMutableRawPointer?, _ rect: UnsafeMutablePointer<Rect>?) {}

@c(_CMEnableMatchingComment)
public func CMEnableMatchingComment(_ enable: UInt8) {}

@c(_NCMUseProfileComment)
public func NCMUseProfileComment(_ profile: UnsafeMutableRawPointer?, _ flags: UInt32) -> Int32 { -4 }
