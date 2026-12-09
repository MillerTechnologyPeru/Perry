#if canImport(Glibc)
import Glibc
#endif
import CPerryCarbon

// QDOffscreen.h's calls beyond the worlds themselves: resizing a world, the
// buffers of 10.x, and the notices that tell QuickDraw a record changed.

/// GWorldFlags UpdateGWorld(GWorldPtr *offscreenGWorld, short pixelDepth, const Rect *boundsRect,
/// CTabHandle cTable, GDHandle aGDevice, GWorldFlags flags): the world's pixels
/// made of the new bounds' size, their contents cleared.
@c(_UpdateGWorld)
public func UpdateGWorld(_ world: UnsafeMutablePointer<CGrafPtr?>?, _ depth: Int16, _ bounds: UnsafePointer<Rect>?, _ table: CTabHandle?,
                         _ device: GDHandle?, _ flags: UInt32) -> UInt32 {
    guard let port = world?.pointee, port.pointee.magic == CARBON_PORT_MAGIC, let bounds else { return 0 }
    let rect = bounds.pointee
    carbon_port_resize(port, Int32(rect.right) - Int32(rect.left), Int32(rect.bottom) - Int32(rect.top))
    port.pointee.pixmap?.pointee?.pointee.bounds = rect
    port.pointee.portRect = rect
    carbon_region_set(port.pointee.visible, &port.pointee.portRect)
    return 0
}

/// void PixPatChanged(PixPatHandle), PortChanged(GrafPtr), GDeviceChanged(GDHandle),
/// AllowPurgePixels(PixMapHandle), NoPurgePixels(PixMapHandle): a record is read
/// as it is when used, and nothing is purged.
@c(_PixPatChanged)
public func PixPatChanged(_ pattern: PixPatHandle?) {}

@c(_PortChanged)
public func PortChanged(_ port: CGrafPtr?) {}

@c(_GDeviceChanged)
public func GDeviceChanged(_ device: GDHandle?) {}

@c(_AllowPurgePixels)
public func AllowPurgePixels(_ map: PixMapHandle?) {}

@c(_NoPurgePixels)
public func NoPurgePixels(_ map: PixMapHandle?) {}

/// Boolean QDDone(GrafPtr port): drawing is done when a call returns.
@c(_QDDone)
public func QDDone(_ port: CGrafPtr?) -> UInt8 { 1 }

/// SInt32 OffscreenVersion(void).
@c(_OffscreenVersion)
public func OffscreenVersion() -> Int32 { 0x0200 }

/// Boolean PixMap32Bit(PixMapHandle pmHandle).
@c(_PixMap32Bit)
public func PixMap32Bit(_ map: PixMapHandle?) -> UInt8 { 1 }

/// QDErr NewScreenBuffer(const Rect *globalRect, Boolean purgeable, GDHandle *gdh, PixMapHandle *offscreenPixMap):
/// pixels of 32 bits for the rectangle, on the screen's device.
@c(_NewScreenBuffer)
public func NewScreenBuffer(_ rect: UnsafePointer<Rect>?, _ purgeable: UInt8, _ device: UnsafeMutablePointer<GDHandle?>?,
                            _ map: UnsafeMutablePointer<PixMapHandle?>?) -> Int16 {
    guard let rect, let map, let handle = NewPixMap(), let record = handle.pointee else { return -108 }
    let width = max(1, Int(rect.pointee.right) - Int(rect.pointee.left)), height = max(1, Int(rect.pointee.bottom) - Int(rect.pointee.top))
    let stride = (width * 4 + 15) & ~15
    guard let pixels = calloc(height, stride) else { DisposePixMap(handle); return -108 }
    record.pointee.baseAddr = pixels
    record.pointee.rowBytes = Int16(bitPattern: 0x8000 | UInt16(stride & 0x3fff))
    record.pointee.bounds = rect.pointee
    record.pointee.pixelType = 16
    record.pointee.pixelSize = 32
    record.pointee.cmpCount = 3
    record.pointee.cmpSize = 8
    device?.pointee = carbon_main_device()
    map.pointee = handle
    return 0
}

@c(_NewTempScreenBuffer)
public func NewTempScreenBuffer(_ rect: UnsafePointer<Rect>?, _ purgeable: UInt8, _ device: UnsafeMutablePointer<GDHandle?>?,
                                _ map: UnsafeMutablePointer<PixMapHandle?>?) -> Int16 {
    NewScreenBuffer(rect, purgeable, device, map)
}

/// void DisposeScreenBuffer(PixMapHandle offscreenPixMap): the pixels too.
@c(_DisposeScreenBuffer)
public func DisposeScreenBuffer(_ map: PixMapHandle?) {
    guard let map else { return }
    free(map.pointee?.pointee.baseAddr)
    DisposePixMap(map)
}
