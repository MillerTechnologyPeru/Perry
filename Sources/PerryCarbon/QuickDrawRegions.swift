#if canImport(Glibc)
import Glibc
#endif
import Graphite2D
import GraphiteCore

// QuickDraw's regions, over Graphite2D's Region. A RgnHandle is a master
// pointer to rgnSize, rgnBBox and, for a region that isn't a rectangle, its
// scanlines' inversion points, in the host's byte order, as a Mac program finds
// them. The block moves when the region changes; the handle doesn't.

// MARK: - Storage

enum Regions {

    /// The region a handle holds; empty for no handle or a record that isn't one.
    static func load(_ handle: RgnHandle?) -> Graphite2D.Region {
        guard let block = handle?.pointee else { return Graphite2D.Region() }
        let size = max(10, Int(block.pointee.rgnSize))
        var bytes = [UInt8]()
        bytes.reserveCapacity(size)
        for offset in stride(from: 0, to: size - 1, by: 2) {
            let word = UnsafeRawPointer(block).loadUnaligned(fromByteOffset: offset, as: UInt16.self)
            bytes.append(UInt8(word >> 8))
            bytes.append(UInt8(truncatingIfNeeded: word))
        }
        return (try? Graphite2D.Region(record: bytes)) ?? Graphite2D.Region()
    }

    static func store(_ region: Graphite2D.Region, in handle: RgnHandle?) {
        guard let handle else { return }
        let old = handle.pointee
        handle.pointee = block(region)
        free(old)
    }

    static func block(_ region: Graphite2D.Region) -> UnsafeMutablePointer<carbon_region>? {
        let record = region.record
        guard let memory = malloc(record.count) else { return nil }
        for offset in stride(from: 0, to: record.count - 1, by: 2) {
            let word = UInt16(record[offset]) << 8 | UInt16(record[offset + 1])
            memory.storeBytes(of: word, toByteOffset: offset, as: UInt16.self)
        }
        return memory.assumingMemoryBound(to: carbon_region.self)
    }

    static func make(_ region: Graphite2D.Region) -> RgnHandle? {
        guard let first = block(region) else { return nil }
        let handle = UnsafeMutablePointer<UnsafeMutablePointer<carbon_region>?>.allocate(capacity: 1)
        handle.initialize(to: first)
        return handle
    }

    /// Replaces a region by what `change` makes of it.
    static func change(_ handle: RgnHandle?, _ change: (Graphite2D.Region) -> Graphite2D.Region) {
        guard handle != nil else { return }
        store(change(load(handle)), in: handle)
    }

    static func combine(_ a: RgnHandle?, _ b: RgnHandle?, into result: RgnHandle?,
                        _ combine: (Graphite2D.Region, Graphite2D.Region) -> Graphite2D.Region) {
        guard a != nil, b != nil else { return }
        store(combine(load(a), load(b)), in: result)
    }
}

// MARK: - For CPerryCarbon

@c @implementation
public func carbon_region_new(_ bounds: UnsafePointer<Rect>?) -> RgnHandle? {
    Regions.make(bounds.map { Graphite2D.Region(rect: GraphiteCore.Rect($0.pointee)) } ?? Graphite2D.Region())
}

@c @implementation
public func carbon_region_dispose(_ region: RgnHandle?) {
    guard let region else { return }
    free(region.pointee)
    region.deallocate()
}

@c @implementation
public func carbon_region_set(_ region: RgnHandle?, _ bounds: UnsafePointer<Rect>?) {
    guard let bounds else { return }
    Regions.store(Graphite2D.Region(rect: GraphiteCore.Rect(bounds.pointee)), in: region)
}

@c @implementation
public func carbon_region_copy(_ source: RgnHandle?, _ destination: RgnHandle?) {
    Regions.change(destination) { _ in Regions.load(source) }
}

@c @implementation
public func carbon_region_offset(_ region: RgnHandle?, _ dh: Int16, _ dv: Int16) {
    Regions.change(region) { $0.offsetBy(dh: dh, dv: dv) }
}

/// The rectangles a region is made of, for the caller to free.
@c @implementation
public func carbon_region_rects(_ region: RgnHandle?, _ count: UnsafeMutablePointer<Int32>?) -> UnsafeMutablePointer<Rect>? {
    let rectangles = Regions.load(region).rectangles
    count?.pointee = 0
    guard !rectangles.isEmpty, let result = malloc(rectangles.count * MemoryLayout<Rect>.stride) else { return nil }
    let list = result.assumingMemoryBound(to: Rect.self)
    for (index, rect) in rectangles.enumerated() {
        list[index] = Rect(top: rect.top, left: rect.left, bottom: rect.bottom, right: rect.right)
    }
    count?.pointee = Int32(rectangles.count)
    return list
}

// MARK: - Making regions

@c(_NewRgn)
public func NewRgn() -> RgnHandle? {
    Regions.make(Graphite2D.Region())
}

@c(_DisposeRgn)
public func DisposeRgn(_ region: RgnHandle?) {
    carbon_region_dispose(region)
}

@c(_SetEmptyRgn)
public func SetEmptyRgn(_ region: RgnHandle?) {
    Regions.store(Graphite2D.Region(), in: region)
}

@c(_RectRgn)
public func RectRgn(_ region: RgnHandle?, _ rect: UnsafePointer<Rect>?) {
    carbon_region_set(region, rect)
}

@c(_SetRectRgn)
public func SetRectRgn(_ region: RgnHandle?, _ left: Int16, _ top: Int16, _ right: Int16, _ bottom: Int16) {
    Regions.store(Graphite2D.Region(rect: GraphiteCore.Rect(top: top, left: left, bottom: bottom, right: right)), in: region)
}

@c(_CopyRgn)
public func CopyRgn(_ source: RgnHandle?, _ destination: RgnHandle?) {
    guard source != nil else { return }
    carbon_region_copy(source, destination)
}

// MARK: - Changing and combining

@c(_OffsetRgn)
public func OffsetRgn(_ region: RgnHandle?, _ dh: Int16, _ dv: Int16) {
    carbon_region_offset(region, dh, dv)
}

@c(_InsetRgn)
public func InsetRgn(_ region: RgnHandle?, _ dh: Int16, _ dv: Int16) {
    Regions.change(region) { $0.insetBy(dh: dh, dv: dv) }
}

@c(_MapRgn)
public func MapRgn(_ region: RgnHandle?, _ source: UnsafePointer<Rect>?, _ destination: UnsafePointer<Rect>?) {
    guard let source, let destination else { return }
    let from = GraphiteCore.Rect(source.pointee), to = GraphiteCore.Rect(destination.pointee)
    Regions.change(region) { $0.mapped(from: from, to: to) }
}

@c(_SectRgn)
public func SectRgn(_ a: RgnHandle?, _ b: RgnHandle?, _ result: RgnHandle?) {
    Regions.combine(a, b, into: result) { $0.intersection($1) }
}

@c(_UnionRgn)
public func UnionRgn(_ a: RgnHandle?, _ b: RgnHandle?, _ result: RgnHandle?) {
    Regions.combine(a, b, into: result) { $0.union($1) }
}

@c(_DiffRgn)
public func DiffRgn(_ a: RgnHandle?, _ b: RgnHandle?, _ result: RgnHandle?) {
    Regions.combine(a, b, into: result) { $0.subtracting($1) }
}

@c(_XorRgn)
public func XorRgn(_ a: RgnHandle?, _ b: RgnHandle?, _ result: RgnHandle?) {
    Regions.combine(a, b, into: result) { $0.symmetricDifference($1) }
}

// MARK: - Asking

@c(_EmptyRgn)
public func EmptyRgn(_ region: RgnHandle?) -> UInt8 {
    Regions.load(region).isEmpty ? 1 : 0
}

@c(_EqualRgn)
public func EqualRgn(_ a: RgnHandle?, _ b: RgnHandle?) -> UInt8 {
    a != nil && b != nil && Regions.load(a) == Regions.load(b) ? 1 : 0
}

/// Boolean PtInRgn(Point pt, RgnHandle rgn). A Point is taken as the word it is
/// passed in, which on ppc Linux's own ABI would not do for the structure.
@c(_PtInRgn)
public func PtInRgn(_ word: UInt32, _ region: RgnHandle?) -> UInt8 {
    let point = withUnsafeBytes(of: word) {
        GraphiteCore.Point(v: $0.load(fromByteOffset: 0, as: Int16.self), h: $0.load(fromByteOffset: 2, as: Int16.self))
    }
    return Regions.load(region).contains(point) ? 1 : 0
}

@c(_RectInRgn)
public func RectInRgn(_ rect: UnsafePointer<Rect>?, _ region: RgnHandle?) -> UInt8 {
    guard let rect else { return 0 }
    return Regions.load(region).intersects(GraphiteCore.Rect(rect.pointee)) ? 1 : 0
}

@c(_GetRegionBounds)
public func GetRegionBounds(_ region: RgnHandle?, _ bounds: UnsafeMutablePointer<Rect>?) -> UnsafeMutablePointer<Rect>? {
    let box = Regions.load(region).bounds
    bounds?.pointee = Rect(top: box.top, left: box.left, bottom: box.bottom, right: box.right)
    return bounds
}
