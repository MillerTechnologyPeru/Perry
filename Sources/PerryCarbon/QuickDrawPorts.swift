import Graphite2D
import CPerryCarbon
import Synchronization
import GraphiteCore

// The Get and Set calls of Carbon's QuickDraw for a port that is given, and
// the checks of what a port is doing, over CPerryCarbon's port.

private func valid(_ port: CGrafPtr?) -> CGrafPtr? {
    guard let port, port.pointee.magic == CARBON_PORT_MAGIC else { return nil }
    return port
}

/// A port's offset between its local and global coordinates: where its window
/// is on the desktop, less its origin.
private func globalOffset(_ port: CGrafPtr) -> (h: Int16, v: Int16) {
    guard let window = port.pointee.window else { return (0, 0) }
    return (window.pointee.bounds.left, window.pointee.bounds.top)
}

// MARK: - Checks

/// Boolean IsValidPort(CGrafPtr port).
@c(_IsValidPort)
public func IsValidPort(_ port: CGrafPtr?) -> UInt8 { valid(port) != nil ? 1 : 0 }

/// Boolean IsValidRgnHandle(RgnHandle rgn).
@c(_IsValidRgnHandle)
public func IsValidRgnHandle(_ region: RgnHandle?) -> UInt8 {
    guard let region, let block = region.pointee, block.pointee.rgnSize >= 10 else { return 0 }
    return 1
}

/// Boolean IsRegionRectangular(RgnHandle region): its size is that of a
/// rectangle's.
@c(_IsRegionRectangular)
public func IsRegionRectangular(_ region: RgnHandle?) -> UInt8 {
    guard let region, let block = region.pointee else { return 0 }
    return block.pointee.rgnSize == 10 ? 1 : 0
}

/// Boolean IsPortRegionBeingDefined(CGrafPtr port).
@c(_IsPortRegionBeingDefined)
public func IsPortRegionBeingDefined(_ port: CGrafPtr?) -> UInt8 {
    guard let port = valid(port) else { return 0 }
    return Recording.of(port)?.region != nil ? 1 : 0
}

/// Boolean IsPortPolyBeingDefined(CGrafPtr port).
@c(_IsPortPolyBeingDefined)
public func IsPortPolyBeingDefined(_ port: CGrafPtr?) -> UInt8 {
    guard let port = valid(port) else { return 0 }
    return Recording.of(port)?.polygon != nil ? 1 : 0
}

/// Boolean IsPortPictureBeingDefined(CGrafPtr port).
@c(_IsPortPictureBeingDefined)
public func IsPortPictureBeingDefined(_ port: CGrafPtr?) -> UInt8 {
    guard let port = valid(port) else { return 0 }
    return port.pointee.picSaveHandle != nil ? 1 : 0
}

/// Boolean IsPortOffscreen(CGrafPtr port): a port with no window.
@c(_IsPortOffscreen)
public func IsPortOffscreen(_ port: CGrafPtr?) -> UInt8 {
    guard let port = valid(port) else { return 0 }
    return port.pointee.window == nil ? 1 : 0
}

/// Boolean IsPortColor(CGrafPtr port): every port is a CGrafPort.
@c(_IsPortColor)
public func IsPortColor(_ port: CGrafPtr?) -> UInt8 { valid(port) != nil ? 1 : 0 }

/// Boolean IsPortVisibleRegionEmpty(CGrafPtr port).
@c(_IsPortVisibleRegionEmpty)
public func IsPortVisibleRegionEmpty(_ port: CGrafPtr?) -> UInt8 {
    guard let port = valid(port) else { return 1 }
    return Regions.load(port.pointee.visible).isEmpty ? 1 : 0
}

/// Boolean IsPortClipRegionEmpty(CGrafPtr port).
@c(_IsPortClipRegionEmpty)
public func IsPortClipRegionEmpty(_ port: CGrafPtr?) -> UInt8 {
    guard let port = valid(port) else { return 1 }
    return Regions.load(port.pointee.clip).isEmpty ? 1 : 0
}

/// void SectRegionWithPortClipRegion(CGrafPtr port, RgnHandle ioRegion).
@c(_SectRegionWithPortClipRegion)
public func SectRegionWithPortClipRegion(_ port: CGrafPtr?, _ region: RgnHandle?) {
    guard let port = valid(port) else { return }
    let clip = Regions.load(port.pointee.clip)
    Regions.change(region) { $0.intersection(clip) }
}

/// void SectRegionWithPortVisibleRegion(CGrafPtr port, RgnHandle ioRegion).
@c(_SectRegionWithPortVisibleRegion)
public func SectRegionWithPortVisibleRegion(_ port: CGrafPtr?, _ region: RgnHandle?) {
    guard let port = valid(port) else { return }
    let visible = Regions.load(port.pointee.visible)
    Regions.change(region) { $0.intersection(visible) }
}

// MARK: - Getting

/// RGBColor *GetPortOpColor(CGrafPtr port, RGBColor *opColor).
@c(_GetPortOpColor)
public func GetPortOpColor(_ port: CGrafPtr?, _ color: UnsafeMutablePointer<CPerryCarbon.RGBColor>?) -> UnsafeMutablePointer<CPerryCarbon.RGBColor>? {
    if let port = valid(port), let color { color.pointee = port.pointee.opColor }
    return color
}

/// RGBColor *GetPortHiliteColor(CGrafPtr port, RGBColor *hiliteColor).
@c(_GetPortHiliteColor)
public func GetPortHiliteColor(_ port: CGrafPtr?, _ color: UnsafeMutablePointer<CPerryCarbon.RGBColor>?) -> UnsafeMutablePointer<CPerryCarbon.RGBColor>? {
    if let port = valid(port), let color { color.pointee = port.pointee.hiliteColor }
    return color
}

/// CQDProcsPtr GetPortGrafProcs(CGrafPtr port).
@c(_GetPortGrafProcs)
public func GetPortGrafProcs(_ port: CGrafPtr?) -> UnsafeMutableRawPointer? {
    valid(port)?.pointee.grafProcs
}

/// short GetPortTextMode(CGrafPtr port).
@c(_GetPortTextMode)
public func GetPortTextMode(_ port: CGrafPtr?) -> Int16 { valid(port)?.pointee.textMode ?? 0 }

/// short GetPortChExtra(CGrafPtr port).
@c(_GetPortChExtra)
public func GetPortChExtra(_ port: CGrafPtr?) -> Int16 { valid(port)?.pointee.chExtra ?? 0 }

/// short GetPortFracHPenLocation(CGrafPtr port).
@c(_GetPortFracHPenLocation)
public func GetPortFracHPenLocation(_ port: CGrafPtr?) -> Int16 { valid(port)?.pointee.fracHPenLocation ?? 0 }

/// Fixed GetPortSpExtra(CGrafPtr port).
@c(_GetPortSpExtra)
public func GetPortSpExtra(_ port: CGrafPtr?) -> Int32 { valid(port)?.pointee.spExtra ?? 0 }

/// short GetPortPenVisibility(CGrafPtr port).
@c(_GetPortPenVisibility)
public func GetPortPenVisibility(_ port: CGrafPtr?) -> Int16 { valid(port)?.pointee.penVisibility ?? 0 }

/// Point *GetPortPenSize(CGrafPtr port, Point *penSize).
@c(_GetPortPenSize)
public func GetPortPenSize(_ port: CGrafPtr?, _ size: UnsafeMutablePointer<Point>?) -> UnsafeMutablePointer<Point>? {
    if let port = valid(port), let size { size.pointee = port.pointee.penSize }
    return size
}

/// SInt32 GetPortPenMode(CGrafPtr port).
@c(_GetPortPenMode)
public func GetPortPenMode(_ port: CGrafPtr?) -> Int32 { Int32(valid(port)?.pointee.penMode ?? 0) }

/// Point *GetPortPenLocation(CGrafPtr port, Point *penLocation).
@c(_GetPortPenLocation)
public func GetPortPenLocation(_ port: CGrafPtr?, _ location: UnsafeMutablePointer<Point>?) -> UnsafeMutablePointer<Point>? {
    if let port = valid(port), let location { location.pointee = port.pointee.pen }
    return location
}

// MARK: - Setting

/// void SetPortOpColor(CGrafPtr port, const RGBColor *opColor).
@c(_SetPortOpColor)
public func SetPortOpColor(_ port: CGrafPtr?, _ color: UnsafePointer<CPerryCarbon.RGBColor>?) {
    if let port = valid(port), let color { port.pointee.opColor = color.pointee }
}

/// void SetPortGrafProcs(CGrafPtr port, CQDProcsPtr procs).
@c(_SetPortGrafProcs)
public func SetPortGrafProcs(_ port: CGrafPtr?, _ procs: UnsafeMutableRawPointer?) {
    valid(port)?.pointee.grafProcs = procs
}

/// void SetPortTextFont(CGrafPtr port, short txFont).
@c(_SetPortTextFont)
public func SetPortTextFont(_ port: CGrafPtr?, _ font: Int16) { valid(port)?.pointee.textFont = font }

/// void SetPortTextSize(CGrafPtr port, short txSize).
@c(_SetPortTextSize)
public func SetPortTextSize(_ port: CGrafPtr?, _ size: Int16) { valid(port)?.pointee.textSize = size }

/// void SetPortTextFace(CGrafPtr port, StyleParameter face).
@c(_SetPortTextFace)
public func SetPortTextFace(_ port: CGrafPtr?, _ face: Int16) { valid(port)?.pointee.textFace = face }

/// void SetPortTextMode(CGrafPtr port, short mode).
@c(_SetPortTextMode)
public func SetPortTextMode(_ port: CGrafPtr?, _ mode: Int16) { valid(port)?.pointee.textMode = mode }

/// void SetPortClipRegion(CGrafPtr port, RgnHandle clipRgn): the port keeps a copy.
@c(_SetPortClipRegion)
public func SetPortClipRegion(_ port: CGrafPtr?, _ region: RgnHandle?) {
    guard let port = valid(port), let region else { return }
    carbon_region_copy(region, port.pointee.clip)
}

/// void SetPortPenSize(CGrafPtr port, Point penSize).
@c(_SetPortPenSize)
public func SetPortPenSize(_ port: CGrafPtr?, _ size: Point) { valid(port)?.pointee.penSize = size }

/// void SetPortPenMode(CGrafPtr port, SInt32 penMode).
@c(_SetPortPenMode)
public func SetPortPenMode(_ port: CGrafPtr?, _ mode: Int32) { valid(port)?.pointee.penMode = Int16(truncatingIfNeeded: mode) }

/// void SetPortFracHPenLocation(CGrafPtr port, short pnLocHFrac).
@c(_SetPortFracHPenLocation)
public func SetPortFracHPenLocation(_ port: CGrafPtr?, _ fraction: Int16) { valid(port)?.pointee.fracHPenLocation = fraction }

/// Handle SwapPortPicSaveHandle(CGrafPtr port, Handle inPicSaveHdl): the old.
@c(_SwapPortPicSaveHandle)
public func SwapPortPicSaveHandle(_ port: CGrafPtr?, _ handle: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let port = valid(port) else { return nil }
    defer { port.pointee.picSaveHandle = handle }
    return port.pointee.picSaveHandle
}

/// Handle SwapPortPolySaveHandle(CGrafPtr port, Handle inPolySaveHdl).
@c(_SwapPortPolySaveHandle)
public func SwapPortPolySaveHandle(_ port: CGrafPtr?, _ handle: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let port = valid(port) else { return nil }
    defer { port.pointee.polySaveHandle = handle }
    return port.pointee.polySaveHandle
}

/// Handle SwapPortRegionSaveHandle(CGrafPtr port, Handle inRegionSaveHdl).
@c(_SwapPortRegionSaveHandle)
public func SwapPortRegionSaveHandle(_ port: CGrafPtr?, _ handle: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let port = valid(port) else { return nil }
    defer { port.pointee.regionSaveHandle = handle }
    return port.pointee.regionSaveHandle
}

// MARK: - Local and global coordinates

/// Point *QDLocalToGlobalPoint(CGrafPtr port, Point *point).
@c(_QDLocalToGlobalPoint)
public func QDLocalToGlobalPoint(_ port: CGrafPtr?, _ point: UnsafeMutablePointer<Point>?) -> UnsafeMutablePointer<Point>? {
    if let port = valid(port), let point {
        let offset = globalOffset(port)
        point.pointee.h &+= offset.h
        point.pointee.v &+= offset.v
    }
    return point
}

/// Point *QDGlobalToLocalPoint(CGrafPtr port, Point *point).
@c(_QDGlobalToLocalPoint)
public func QDGlobalToLocalPoint(_ port: CGrafPtr?, _ point: UnsafeMutablePointer<Point>?) -> UnsafeMutablePointer<Point>? {
    if let port = valid(port), let point {
        let offset = globalOffset(port)
        point.pointee.h &-= offset.h
        point.pointee.v &-= offset.v
    }
    return point
}

/// Rect *QDLocalToGlobalRect(CGrafPtr port, Rect *bounds).
@c(_QDLocalToGlobalRect)
public func QDLocalToGlobalRect(_ port: CGrafPtr?, _ rect: UnsafeMutablePointer<Rect>?) -> UnsafeMutablePointer<Rect>? {
    if let port = valid(port), let rect {
        let offset = globalOffset(port)
        rect.pointee.left &+= offset.h; rect.pointee.right &+= offset.h
        rect.pointee.top &+= offset.v; rect.pointee.bottom &+= offset.v
    }
    return rect
}

/// Rect *QDGlobalToLocalRect(CGrafPtr port, Rect *bounds).
@c(_QDGlobalToLocalRect)
public func QDGlobalToLocalRect(_ port: CGrafPtr?, _ rect: UnsafeMutablePointer<Rect>?) -> UnsafeMutablePointer<Rect>? {
    if let port = valid(port), let rect {
        let offset = globalOffset(port)
        rect.pointee.left &-= offset.h; rect.pointee.right &-= offset.h
        rect.pointee.top &-= offset.v; rect.pointee.bottom &-= offset.v
    }
    return rect
}

/// RgnHandle QDLocalToGlobalRegion(CGrafPtr port, RgnHandle region).
@c(_QDLocalToGlobalRegion)
public func QDLocalToGlobalRegion(_ port: CGrafPtr?, _ region: RgnHandle?) -> RgnHandle? {
    if let port = valid(port) {
        let offset = globalOffset(port)
        carbon_region_offset(region, offset.h, offset.v)
    }
    return region
}

/// RgnHandle QDGlobalToLocalRegion(CGrafPtr port, RgnHandle region).
@c(_QDGlobalToLocalRegion)
public func QDGlobalToLocalRegion(_ port: CGrafPtr?, _ region: RgnHandle?) -> RgnHandle? {
    if let port = valid(port) {
        let offset = globalOffset(port)
        carbon_region_offset(region, 0 &- offset.h, 0 &- offset.v)
    }
    return region
}

// MARK: - QuickDraw's globals and errors

private let errorBox = Mutex<Int16>(0)

/// short QDError(void).
@c(_QDError)
public func QDError() -> Int16 { errorBox.withLock { $0 } }

/// void SetQDError(OSErr err).
@c(_SetQDError)
public func SetQDError(_ error: Int16) { errorBox.withLock { $0 = error } }

/// BitMap *GetQDGlobalsScreenBits(BitMap *screenBits): 1 bit on the main device.
@c(_GetQDGlobalsScreenBits)
public func GetQDGlobalsScreenBits(_ bits: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let bits else { return nil }
    let screen = carbon_main_device()?.pointee?.pointee.gdRect ?? Rect(top: 0, left: 0, bottom: 768, right: 1024)
    bits.storeBytes(of: 0, as: UInt32.self)                    // baseAddr
    bits.storeBytes(of: Int16(((Int(screen.right) - Int(screen.left) + 15) / 16) * 2), toByteOffset: 4, as: Int16.self)
    bits.storeBytes(of: screen, toByteOffset: 6, as: Rect.self)
    return bits
}

// MARK: - Points and rectangles

/// void SetPt(Point *pt, short h, short v).
@c(_SetPt)
public func SetPt(_ point: UnsafeMutablePointer<Point>?, _ h: Int16, _ v: Int16) {
    point?.pointee = Point(v: v, h: h)
}

/// void Pt2Rect(Point pt1, Point pt2, Rect *dstRect).
@c(_Pt2Rect)
public func Pt2Rect(_ first: Point, _ second: Point, _ rect: UnsafeMutablePointer<Rect>?) {
    rect?.pointee = Rect(top: min(first.v, second.v), left: min(first.h, second.h),
                         bottom: max(first.v, second.v), right: max(first.h, second.h))
}

private func graphite(_ rect: UnsafePointer<Rect>) -> GraphiteCore.Rect { GraphiteCore.Rect(rect.pointee) }

/// void MapPt(Point *pt, const Rect *srcRect, const Rect *dstRect).
@c(_MapPt)
public func MapPt(_ point: UnsafeMutablePointer<Point>?, _ source: UnsafePointer<Rect>?, _ destination: UnsafePointer<Rect>?) {
    guard let point, let source, let destination else { return }
    let mapped = GraphiteCore.Point(v: point.pointee.v, h: point.pointee.h).mapped(from: graphite(source), to: graphite(destination))
    point.pointee = Point(v: mapped.v, h: mapped.h)
}

/// void ScalePt(Point *pt, const Rect *srcRect, const Rect *dstRect).
@c(_ScalePt)
public func ScalePt(_ point: UnsafeMutablePointer<Point>?, _ source: UnsafePointer<Rect>?, _ destination: UnsafePointer<Rect>?) {
    guard let point, let source, let destination else { return }
    let scaled = GraphiteCore.Point(v: point.pointee.v, h: point.pointee.h).scaled(from: graphite(source), to: graphite(destination))
    point.pointee = Point(v: scaled.v, h: scaled.h)
}

/// void MapRect(Rect *r, const Rect *srcRect, const Rect *dstRect).
@c(_MapRect)
public func MapRect(_ rect: UnsafeMutablePointer<Rect>?, _ source: UnsafePointer<Rect>?, _ destination: UnsafePointer<Rect>?) {
    guard let rect, let source, let destination else { return }
    let mapped = graphite(UnsafePointer(rect)).mapped(from: graphite(source), to: graphite(destination))
    rect.pointee = Rect(top: mapped.top, left: mapped.left, bottom: mapped.bottom, right: mapped.right)
}

/// long DeltaPoint(Point ptA, Point ptB): the vertical distance in the high
/// word and the horizontal in the low.
@c(_DeltaPoint)
public func DeltaPoint(_ a: Point, _ b: Point) -> Int32 {
    Int32(bitPattern: UInt32(UInt16(bitPattern: a.v &- b.v)) << 16 | UInt32(UInt16(bitPattern: a.h &- b.h)))
}

/// long deltapoint(Point *ptA, Point *ptB), the C spelling.
@c(_deltapoint)
public func deltapoint(_ a: UnsafePointer<Point>?, _ b: UnsafePointer<Point>?) -> Int32 {
    guard let a, let b else { return 0 }
    return DeltaPoint(a.pointee, b.pointee)
}

/// void ScreenRes(short *scrnHRes, short *scrnVRes): 72 dots per inch.
@c(_ScreenRes)
public func ScreenRes(_ h: UnsafeMutablePointer<Int16>?, _ v: UnsafeMutablePointer<Int16>?) {
    h?.pointee = 72
    v?.pointee = 72
}
