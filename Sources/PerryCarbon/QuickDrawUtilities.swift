import Graphite2D
import GraphiteCore

// QuickDraw's utility calls that need no port: angles and slopes, StuffHex,
// SmallFract, and the Color Picker's conversions between color models, over
// Graphite's, which match what Mac OS 9.2.2 gave.

// MARK: - Angles and slopes

/// void PtToAngle(const Rect *r, Point pt, short *angle).
@c(_PtToAngle)
public func PtToAngle(_ rect: UnsafePointer<Rect>?, _ point: Point, _ angle: UnsafeMutablePointer<Int16>?) {
    guard let rect, let angle else { return }
    let bounds = GraphiteCore.Rect(top: rect.pointee.top, left: rect.pointee.left,
                                   bottom: rect.pointee.bottom, right: rect.pointee.right)
    angle.pointee = bounds.angle(to: GraphiteCore.Point(v: point.v, h: point.h))
}

/// Fixed SlopeFromAngle(short angle).
@c(_SlopeFromAngle)
public func SlopeFromAngle(_ angle: Int16) -> Int32 {
    slope(fromAngle: angle)
}

/// short AngleFromSlope(Fixed slope).
@c(_AngleFromSlope)
public func AngleFromSlope(_ slope: Int32) -> Int16 {
    angle(fromSlope: slope)
}

// MARK: - StuffHex and SmallFract

/// void StuffHex(void *thingPtr, ConstStr255Param s): the bytes of the
/// string's hexadecimal digits, stored at the pointer.
@c(_StuffHex)
public func StuffHex(_ destination: UnsafeMutableRawPointer?, _ string: UnsafeRawPointer?) {
    guard let destination, let string else { return }
    let bytes = stuffHex(pascalString(at: string).bytes)
    bytes.withUnsafeBytes { destination.copyMemory(from: $0.baseAddress!, byteCount: $0.count) }
}

/// SmallFract Fix2SmallFract(Fixed f).
@c(_Fix2SmallFract)
public func Fix2SmallFract(_ value: Int32) -> UInt16 {
    smallFract(fixed: value)
}

/// Fixed SmallFract2Fix(SmallFract s).
@c(_SmallFract2Fix)
public func SmallFract2Fix(_ value: UInt16) -> Int32 {
    Int32(value)
}

// MARK: - Color models

/// Three unsigned words, the way an RGBColor, CMYColor, HSLColor or HSVColor
/// holds its parts.
private func parts(_ record: UnsafeRawPointer) -> (UInt16, UInt16, UInt16) {
    (record.loadUnaligned(as: UInt16.self),
     record.loadUnaligned(fromByteOffset: 2, as: UInt16.self),
     record.loadUnaligned(fromByteOffset: 4, as: UInt16.self))
}

private func store(_ first: UInt16, _ second: UInt16, _ third: UInt16, at record: UnsafeMutableRawPointer) {
    record.storeBytes(of: first, as: UInt16.self)
    record.storeBytes(of: second, toByteOffset: 2, as: UInt16.self)
    record.storeBytes(of: third, toByteOffset: 4, as: UInt16.self)
}

private func rgb(_ record: UnsafeRawPointer) -> Graphite2D.RGBColor {
    let (red, green, blue) = parts(record)
    return Graphite2D.RGBColor(red: red, green: green, blue: blue)
}

private func store(_ color: Graphite2D.RGBColor, at record: UnsafeMutableRawPointer) {
    store(color.red, color.green, color.blue, at: record)
}

/// void RGB2CMY(const RGBColor *rColor, CMYColor *cColor).
@c(_RGB2CMY)
public func RGB2CMY(_ from: UnsafeRawPointer?, _ to: UnsafeMutableRawPointer?) {
    guard let from, let to else { return }
    let color = rgb(from).cmy
    store(color.cyan, color.magenta, color.yellow, at: to)
}

/// void CMY2RGB(const CMYColor *cColor, RGBColor *rColor).
@c(_CMY2RGB)
public func CMY2RGB(_ from: UnsafeRawPointer?, _ to: UnsafeMutableRawPointer?) {
    guard let from, let to else { return }
    let (cyan, magenta, yellow) = parts(from)
    store(Graphite2D.RGBColor(CMYColor(cyan: cyan, magenta: magenta, yellow: yellow)), at: to)
}

/// void RGB2HSL(const RGBColor *rColor, HSLColor *hColor).
@c(_RGB2HSL)
public func RGB2HSL(_ from: UnsafeRawPointer?, _ to: UnsafeMutableRawPointer?) {
    guard let from, let to else { return }
    let color = rgb(from).hsl
    store(color.hue, color.saturation, color.lightness, at: to)
}

/// void HSL2RGB(const HSLColor *hColor, RGBColor *rColor).
@c(_HSL2RGB)
public func HSL2RGB(_ from: UnsafeRawPointer?, _ to: UnsafeMutableRawPointer?) {
    guard let from, let to else { return }
    let (hue, saturation, lightness) = parts(from)
    store(Graphite2D.RGBColor(HSLColor(hue: hue, saturation: saturation, lightness: lightness)), at: to)
}

/// void RGB2HSV(const RGBColor *rColor, HSVColor *hColor).
@c(_RGB2HSV)
public func RGB2HSV(_ from: UnsafeRawPointer?, _ to: UnsafeMutableRawPointer?) {
    guard let from, let to else { return }
    let color = rgb(from).hsv
    store(color.hue, color.saturation, color.value, at: to)
}

/// void HSV2RGB(const HSVColor *hColor, RGBColor *rColor).
@c(_HSV2RGB)
public func HSV2RGB(_ from: UnsafeRawPointer?, _ to: UnsafeMutableRawPointer?) {
    guard let from, let to else { return }
    let (hue, saturation, value) = parts(from)
    store(Graphite2D.RGBColor(HSVColor(hue: hue, saturation: saturation, value: value)), at: to)
}
