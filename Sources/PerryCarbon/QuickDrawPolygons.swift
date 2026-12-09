#if canImport(Glibc)
import Glibc
#endif
import Graphite2D
import GraphiteCore

// QuickDraw's polygons, over Graphite2D's Polygon. A PolyHandle is a master
// pointer to polySize, polyBBox and the points, in the host's byte order, as a
// Mac program finds them. The block moves when the polygon changes; the handle
// doesn't. OpenPoly's lines are in the handle once ClosePoly has been called.

typealias PolyHandle = UnsafeMutablePointer<UnsafeMutableRawPointer?>

// MARK: - Storage

private enum Polygons {

    /// The polygon a handle holds; empty for no handle.
    static func load(_ handle: PolyHandle?) -> Graphite2D.Polygon {
        guard let block = handle?.pointee else { return Graphite2D.Polygon(points: []) }
        func word(_ offset: Int) -> Int16 { block.loadUnaligned(fromByteOffset: offset, as: Int16.self) }
        let size = Int(UInt16(bitPattern: word(0)))
        return Graphite2D.Polygon(points: (0 ..< max(0, size - 10) / 4).map {
            GraphiteCore.Point(v: word(10 + 4 * $0), h: word(12 + 4 * $0))
        })
    }

    static func block(_ polygon: Graphite2D.Polygon) -> UnsafeMutableRawPointer? {
        let size = 10 + 4 * polygon.points.count
        guard let block = malloc(size) else { return nil }
        let box = polygon.bounds
        var words = [Int16(bitPattern: UInt16(truncatingIfNeeded: size)), box.top, box.left, box.bottom, box.right]
        for point in polygon.points { words += [point.v, point.h] }
        words.withUnsafeBytes { block.copyMemory(from: $0.baseAddress!, byteCount: $0.count) }
        return block
    }

    static func store(_ polygon: Graphite2D.Polygon, in handle: PolyHandle?) {
        guard let handle else { return }
        let old = handle.pointee
        handle.pointee = block(polygon)
        free(old)
    }
}

// MARK: - Recording

/// OpenPoly: records the lines drawn from here on, with the pen hidden.
@c(_OpenPoly)
public func OpenPoly() -> UnsafeMutablePointer<UnsafeMutableRawPointer?>? {
    let recording = Recording.open(carbon_current_port())
    if recording.polygon == nil { HidePen() }
    recording.polygon = Graphite2D.Polygon(points: [])
    let handle = PolyHandle.allocate(capacity: 1)
    handle.initialize(to: Polygons.block(Graphite2D.Polygon(points: [])))
    recording.handle = handle
    return handle
}

@c(_ClosePoly)
public func ClosePoly() {
    let port = carbon_current_port()!
    guard let recording = Recording.of(port), let polygon = recording.polygon else { return }
    Polygons.store(polygon, in: recording.handle)
    recording.polygon = nil
    recording.handle = nil
    Recording.closeIfDone(port)
    ShowPen()
}

@c(_KillPoly)
public func KillPoly(_ polygon: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) {
    guard let polygon else { return }
    // One still being recorded has nowhere to go.
    if let recording = Recording.of(carbon_current_port()), recording.handle == polygon { recording.handle = nil }
    free(polygon.pointee)
    polygon.deallocate()
}

// MARK: - Changing

@c(_OffsetPoly)
public func OffsetPoly(_ polygon: UnsafeMutablePointer<UnsafeMutableRawPointer?>?, _ dh: Int16, _ dv: Int16) {
    guard polygon != nil else { return }
    let points = Polygons.load(polygon).points.map { GraphiteCore.Point(v: $0.v &+ dv, h: $0.h &+ dh) }
    Polygons.store(Graphite2D.Polygon(points: points), in: polygon)
}

@c(_MapPoly)
public func MapPoly(_ polygon: UnsafeMutablePointer<UnsafeMutableRawPointer?>?, _ source: UnsafePointer<Rect>?,
                    _ destination: UnsafePointer<Rect>?) {
    guard polygon != nil, let source, let destination else { return }
    let mapped = Polygons.load(polygon).mapped(from: GraphiteCore.Rect(source.pointee),
                                               to: GraphiteCore.Rect(destination.pointee))
    Polygons.store(mapped, in: polygon)
}

// MARK: - Drawing

func draw(_ operation: ShapeOperation, _ handle: PolyHandle?) {
    guard handle != nil else { return }
    let polygon = Polygons.load(handle)
    if let recorder = PictureRecorder.current { return recorder.polygon(operation, polygon) }
    withDrawingPort { $0.perform(operation, polygon: polygon) }
}

/// FramePoly: lines between the points, which leave the pen at the last.
@c(_FramePoly)
public func FramePoly(_ polygon: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) {
    draw(.frame, polygon)
    if let last = Polygons.load(polygon).points.last { carbon_current_port().pointee.pen = Point(v: last.v, h: last.h) }
}

@c(_PaintPoly)
public func PaintPoly(_ polygon: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) { draw(.paint, polygon) }

@c(_ErasePoly)
public func ErasePoly(_ polygon: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) { draw(.erase, polygon) }

@c(_InvertPoly)
public func InvertPoly(_ polygon: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) { draw(.invert, polygon) }

@c(_FillPoly)
public func FillPoly(_ polygon: UnsafeMutablePointer<UnsafeMutableRawPointer?>?, _ address: UnsafeRawPointer?) {
    guard let address else { return }
    draw(.fill(pattern(at: address)), polygon)
}
