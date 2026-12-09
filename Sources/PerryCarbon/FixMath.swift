import CPerryCarbon
import PerryObjCInterop
#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif

// FixMath.h: Fixed (16.16), Fract (2.30) and wide (64-bit) arithmetic. Results
// that don't fit saturate, as the Mac's do.

private func saturate(_ value: Int64) -> Int32 {
    Int32(truncatingIfNeeded: min(max(value, Int64(Int32.min)), Int64(Int32.max)))
}

private func saturate(_ value: Double) -> Int32 {
    value.isNaN ? 0 : Int32(min(max(value.rounded(), Double(Int32.min)), Double(Int32.max)))
}

/// `value` shifted right by `bits`, rounded to the nearest, halves up.
private func shifted(_ value: Int64, by bits: Int64) -> Int64 {
    (value &+ (1 << (bits - 1))) >> bits
}

/// The quotient of two numbers, saturating: a divisor of 0 gives the extreme
/// of the dividend's sign.
private func divide(_ dividend: Int64, _ divisor: Int64) -> Int32 {
    guard divisor != 0 else { return dividend < 0 ? Int32.min : Int32.max }
    let quotient = dividend / divisor
    let remainder = dividend % divisor
    // Rounded to the nearest, away from zero for halves.
    let twice = remainder < 0 ? -2 * remainder : 2 * remainder
    let magnitude = divisor < 0 ? -divisor : divisor
    let sign: Int64 = (dividend < 0) != (divisor < 0) ? -1 : 1
    return saturate(quotient + (twice >= magnitude ? sign : 0))
}

@c(_FixRatio)
public func FixRatio(_ numerator: Int16, _ denominator: Int16) -> Int32 {
    divide(Int64(numerator) << 16, Int64(denominator))
}

@c(_FixMul) public func FixMul(_ a: Int32, _ b: Int32) -> Int32 { saturate(shifted(Int64(a) * Int64(b), by: 16)) }
@c(_FixRound) public func FixRound(_ x: Int32) -> Int16 { Int16(truncatingIfNeeded: min((Int64(x) + 0x8000) >> 16, 32767)) }
@c(_Fix2Frac) public func Fix2Frac(_ x: Int32) -> Int32 { saturate(Int64(x) << 14) }
@c(_Long2Fix) public func Long2Fix(_ x: Int32) -> Int32 { x &<< 16 }
@c(_Frac2Fix) public func Frac2Fix(_ x: Int32) -> Int32 { saturate(shifted(Int64(x), by: 14)) }
@c(_FracMul) public func FracMul(_ x: Int32, _ y: Int32) -> Int32 { saturate(shifted(Int64(x) * Int64(y), by: 30)) }
@c(_FixDiv) public func FixDiv(_ x: Int32, _ y: Int32) -> Int32 { divide(Int64(x) << 16, Int64(y)) }
@c(_FracDiv) public func FracDiv(_ x: Int32, _ y: Int32) -> Int32 { divide(Int64(x) << 30, Int64(y)) }

/// The square root of a Fract, which is taken as unsigned (0 up to 4).
@c(_FracSqrt)
public func FracSqrt(_ x: Int32) -> Int32 {
    saturate((Double(UInt32(bitPattern: x)) / 1_073_741_824).squareRoot() * 1_073_741_824)
}

@c(_FracSin) public func FracSin(_ x: Int32) -> Int32 { saturate(sin(Double(x) / 65536) * 1_073_741_824) }
@c(_FracCos) public func FracCos(_ x: Int32) -> Int32 { saturate(cos(Double(x) / 65536) * 1_073_741_824) }

/// The angle in radians of the point (x, y), as a Fixed.
@c(_FixATan2) public func FixATan2(_ x: Int32, _ y: Int32) -> Int32 { saturate(atan2(Double(y), Double(x)) * 65536) }

@DarwinC("_Frac2X") public func Frac2X(_ x: Int32) -> Double { Double(x) / 1_073_741_824 }
@DarwinC("_Fix2X") public func Fix2X(_ x: Int32) -> Double { Double(x) / 65536 }
@DarwinC("_X2Fix") public func X2Fix(_ x: Double) -> Int32 { saturate(x * 65536) }
@DarwinC("_X2Frac") public func X2Frac(_ x: Double) -> Int32 { saturate(x * 1_073_741_824) }

@c(_UnsignedFixedMulDiv)
public func UnsignedFixedMulDiv(_ value: UInt32, _ multiplier: UInt32, _ divisor: UInt32) -> UInt32 {
    guard divisor != 0 else { return UInt32.max }
    let result = (UInt64(value) * UInt64(multiplier) + UInt64(divisor) / 2) / UInt64(divisor)
    return UInt32(truncatingIfNeeded: min(result, UInt64(UInt32.max)))
}

// MARK: - wide

@c(_WideCompare)
public func WideCompare(_ target: UnsafePointer<UnsignedWide>?, _ source: UnsafePointer<UnsignedWide>?) -> Int16 {
    guard let target, let source else { return 0 }
    let (a, b) = (target.pointee.signed, source.pointee.signed)
    return a < b ? -1 : a > b ? 1 : 0
}

@c(_WideAdd)
public func WideAdd(_ target: UnsafeMutablePointer<UnsignedWide>?, _ source: UnsafePointer<UnsignedWide>?) -> UnsafeMutablePointer<UnsignedWide>? {
    if let target, let source { target.pointee = UnsignedWide(target.pointee.signed &+ source.pointee.signed) }
    return target
}

@c(_WideSubtract)
public func WideSubtract(_ target: UnsafeMutablePointer<UnsignedWide>?, _ source: UnsafePointer<UnsignedWide>?) -> UnsafeMutablePointer<UnsignedWide>? {
    if let target, let source { target.pointee = UnsignedWide(target.pointee.signed &- source.pointee.signed) }
    return target
}

@c(_WideNegate)
public func WideNegate(_ target: UnsafeMutablePointer<UnsignedWide>?) -> UnsafeMutablePointer<UnsignedWide>? {
    if let target { target.pointee = UnsignedWide(0 &- target.pointee.signed) }
    return target
}

/// A shift right by `shift` bits, or left for a negative one, rounded to the nearest.
@c(_WideShift)
public func WideShift(_ target: UnsafeMutablePointer<UnsignedWide>?, _ shift: Int32) -> UnsafeMutablePointer<UnsignedWide>? {
    guard let target else { return nil }
    let value = target.pointee.signed
    if shift > 0 {
        target.pointee = UnsignedWide(shift >= 64 ? 0 : shifted(value, by: Int64(shift)))
    } else {
        target.pointee = UnsignedWide(value << Int64(-shift))
    }
    return target
}

/// A shift right by `shift` bits, or left for a negative one, truncated.
@c(_WideBitShift)
public func WideBitShift(_ target: UnsafeMutablePointer<UnsignedWide>?, _ shift: Int32) -> UnsafeMutablePointer<UnsignedWide>? {
    guard let target else { return nil }
    let value = target.pointee.signed
    target.pointee = UnsignedWide(shift >= 0 ? value >> Int64(shift) : value << Int64(-shift))
    return target
}

/// The square root of the number as unsigned, rounded down.
@c(_WideSquareRoot)
public func WideSquareRoot(_ source: UnsafePointer<UnsignedWide>?) -> UInt32 {
    guard let source else { return 0 }
    let value = source.pointee.unsigned
    var root = UInt64(Double(value).squareRoot())
    while root * root > value { root -= 1 }
    while (root + 1) * (root + 1) <= value { root += 1 }
    return UInt32(truncatingIfNeeded: root)
}

@c(_WideMultiply)
public func WideMultiply(_ multiplicand: Int32, _ multiplier: Int32, _ target: UnsafeMutablePointer<UnsignedWide>?) -> UnsafeMutablePointer<UnsignedWide>? {
    target?.pointee = UnsignedWide(Int64(multiplicand) * Int64(multiplier))
    return target
}

/// The quotient as a 32-bit number, saturating, with the remainder.
@c(_WideDivide)
public func WideDivide(_ dividend: UnsafePointer<UnsignedWide>?, _ divisor: Int32, _ remainder: UnsafeMutablePointer<Int32>?) -> Int32 {
    guard let dividend, divisor != 0 else {
        remainder?.pointee = 0
        return dividend.map { $0.pointee.signed < 0 ? Int32.min : Int32.max } ?? 0
    }
    let value = dividend.pointee.signed
    remainder?.pointee = Int32(truncatingIfNeeded: value % Int64(divisor))
    return saturate(value / Int64(divisor))
}

/// The dividend becomes the quotient; the pointer is returned.
@c(_WideWideDivide)
public func WideWideDivide(_ dividend: UnsafeMutablePointer<UnsignedWide>?, _ divisor: Int32, _ remainder: UnsafeMutablePointer<Int32>?) -> UnsafeMutablePointer<UnsignedWide>? {
    guard let dividend else { return nil }
    guard divisor != 0 else {
        remainder?.pointee = 0
        dividend.pointee = UnsignedWide(dividend.pointee.signed < 0 ? Int64.min : Int64.max)
        return dividend
    }
    let value = dividend.pointee.signed
    remainder?.pointee = Int32(truncatingIfNeeded: value % Int64(divisor))
    dividend.pointee = UnsignedWide(value / Int64(divisor))
    return dividend
}
