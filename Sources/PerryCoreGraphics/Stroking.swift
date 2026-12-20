import CPerryCoreGraphics
import CPerryGeometry
import PerryObjCInterop
import Silica

@DarwinC("_CGPathCreateCopyByStrokingPath")
public func CGPathCreateCopyByStrokingPath(_ path: Ref?, _ t: UnsafePointer<CGAffineTransform>?, _ lineWidth: CGFloat,
                                           _ lineCap: Int32, _ lineJoin: Int32, _ miterLimit: CGFloat) -> Ref? {
    guard let path = Paths.state(path)?.storage.path else { return nil }
    let style = Silica.StrokeStyle(lineWidth: Double(lineWidth),
                                  lineCap: Silica.LineCap(rawValue: UInt8(clamping: lineCap)) ?? .butt,
                                  lineJoin: Silica.LineJoin(rawValue: UInt8(clamping: lineJoin)) ?? .miter,
                                  miterLimit: Double(miterLimit))
    return Paths.make(path: path.applying(Paths.transform(t) ?? .identity).strokedPath(style))
}

@DarwinC("_CGPathCreateCopyByDashingPath")
public func CGPathCreateCopyByDashingPath(_ path: Ref?, _ t: UnsafePointer<CGAffineTransform>?, _ phase: CGFloat,
                                          _ lengths: UnsafePointer<CGFloat>?, _ count: Int) -> Ref? {
    guard let path = Paths.state(path)?.storage.path else { return nil }
    let pattern = lengths.map { Array(UnsafeBufferPointer(start: $0, count: max(count, 0))).map { Double($0) } } ?? []
    let dashed = path.applying(Paths.transform(t) ?? .identity).dashed(phase: Double(phase), lengths: pattern)
    return Paths.make(path: dashed)
}
