#if canImport(Glibc)
import Glibc
#endif
import Graphite2D
import GraphiteCore

// CopyBits, CopyMask, CopyDeepMask and ScrollRect, over Graphite2D. A source or
// destination is a 1-bit BitMap or a PixMap, told apart by rowBytes' high bit.
// A destination with the current port's pixels is drawn into as the port:
// within its clip and visible regions, and not with its pen hidden. Another is
// limited only by its bounds and the mask region. Either takes the port's colors.

// MARK: - Pixels

/// A PixMap's colors, by pixel value.
private func colors(of table: CTabHandle?) -> Graphite2D.ColorTable? {
    guard let record = table?.pointee else { return nil }
    let count = Int(record.pointee.ctSize) + 1
    guard count > 0, count <= 256 else { return nil }
    // A device's table is in order; another's entries say which value each is.
    let isDevice = record.pointee.ctFlags < 0
    let entries = UnsafeRawPointer(record) + MemoryLayout<CPerryCarbon.ColorTable>.offset(of: \.ctTable)!
    var colors = [Graphite2D.RGBColor](repeating: .black, count: 256)
    var highest = 0
    for index in 0 ..< count {
        let entry = entries.loadUnaligned(fromByteOffset: index * MemoryLayout<ColorSpec>.stride, as: ColorSpec.self)
        let value = isDevice ? index : Int(entry.value) & 0xFF
        colors[value] = Graphite2D.RGBColor(red: entry.rgb.red, green: entry.rgb.green, blue: entry.rgb.blue)
        highest = max(highest, value)
    }
    return Graphite2D.ColorTable(colors: Array(colors[...highest]))
}

/// The pixels a BitMap or PixMap has; nil for one with none, or of a depth that
/// isn't QuickDraw's.
private func pixels(of bits: UnsafePointer<BitMap>) -> PixelBuffer? {
    guard let base = bits.pointee.baseAddr else { return nil }
    let rowBytes = UInt16(bitPattern: bits.pointee.rowBytes)
    let bounds = GraphiteCore.Rect(bits.pointee.bounds)
    guard !bounds.isEmpty else { return nil }
    var depth = 1
    var table: Graphite2D.ColorTable?
    if rowBytes & 0x8000 != 0 {
        let map = UnsafeRawPointer(bits).assumingMemoryBound(to: PixMap.self)
        depth = Int(map.pointee.pixelSize)
        if depth <= 8 { table = colors(of: map.pointee.pmTable) }
    }
    guard let format = PixelFormat(depth: depth) else { return nil }
    return PixelBuffer(wrapping: base, rowBytes: Int(rowBytes & 0x3fff), bounds: bounds, format: format, colorTable: table)
}

/// The port to copy into `buffer` through; nil if nothing is to be drawn.
private func destination(_ buffer: PixelBuffer) -> Graphite2D.Port? {
    if let current = drawingPort(), current.pixels?.baseAddress == buffer.baseAddress {
        return current.isPenVisible ? current : nil
    }
    let port = Graphite2D.Port(pixels: buffer)
    if let record = carbon_current_port()?.pointee {
        port.foreColor = Graphite2D.RGBColor(record.foreground)
        port.backColor = Graphite2D.RGBColor(record.background)
    }
    return port
}

/// A window's port shows what was copied into it.
private func show(_ buffer: PixelBuffer) {
    guard let port = carbon_current_port(), port.pointee.window != nil,
          port.pointee.pixmap?.pointee?.pointee.baseAddr == buffer.baseAddress else { return }
    carbon_port_flush(port)
}

// MARK: - Copying

@c(_CopyBits)
public func CopyBits(_ source: UnsafePointer<BitMap>?, _ target: UnsafePointer<BitMap>?, _ sourceRect: UnsafePointer<Rect>?,
                     _ targetRect: UnsafePointer<Rect>?, _ mode: Int16, _ mask: RgnHandle?) {
    guard let source, let target, let sourceRect, let targetRect, let from = pixels(of: source),
          let to = pixels(of: target), let port = destination(to) else { return }
    port.copyBits(from: from, sourceRect: GraphiteCore.Rect(sourceRect.pointee),
                  destinationRect: GraphiteCore.Rect(targetRect.pointee), mode: TransferMode(rawValue: mode),
                  mask: mask.map { Regions.load($0) })
    show(to)
}

@c(_CopyMask)
public func CopyMask(_ source: UnsafePointer<BitMap>?, _ mask: UnsafePointer<BitMap>?, _ target: UnsafePointer<BitMap>?,
                     _ sourceRect: UnsafePointer<Rect>?, _ maskRect: UnsafePointer<Rect>?, _ targetRect: UnsafePointer<Rect>?) {
    guard let source, let mask, let target, let sourceRect, let maskRect, let targetRect, let from = pixels(of: source),
          let through = pixels(of: mask), let to = pixels(of: target), let port = destination(to) else { return }
    port.copyMask(from: from, mask: through, sourceRect: GraphiteCore.Rect(sourceRect.pointee),
                  maskRect: GraphiteCore.Rect(maskRect.pointee), destinationRect: GraphiteCore.Rect(targetRect.pointee))
    show(to)
}

@c(_CopyDeepMask)
public func CopyDeepMask(_ source: UnsafePointer<BitMap>?, _ mask: UnsafePointer<BitMap>?, _ target: UnsafePointer<BitMap>?,
                         _ sourceRect: UnsafePointer<Rect>?, _ maskRect: UnsafePointer<Rect>?, _ targetRect: UnsafePointer<Rect>?,
                         _ mode: Int16, _ maskRegion: RgnHandle?) {
    guard let source, let mask, let target, let sourceRect, let maskRect, let targetRect, let from = pixels(of: source),
          let through = pixels(of: mask), let to = pixels(of: target), let port = destination(to) else { return }
    port.copyDeepMask(from: from, mask: through, sourceRect: GraphiteCore.Rect(sourceRect.pointee),
                      maskRect: GraphiteCore.Rect(maskRect.pointee), destinationRect: GraphiteCore.Rect(targetRect.pointee),
                      mode: TransferMode(rawValue: mode), maskRegion: maskRegion.map { Regions.load($0) })
    show(to)
}

/// ScrollRect: moves the current port's pixels in a rectangle, erases what they
/// leave, and puts that area in the update region.
@c(_ScrollRect)
public func ScrollRect(_ rect: UnsafePointer<Rect>?, _ dh: Int16, _ dv: Int16, _ update: RgnHandle?) {
    guard let rect, let port = drawingPort(), let buffer = port.pixels else { return }
    let left = port.scroll(GraphiteCore.Rect(rect.pointee), dh: dh, dv: dv)
    Regions.store(left, in: update)
    show(buffer)
}
