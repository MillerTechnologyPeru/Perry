import CPerryCarbon
import PerryObjCInterop

// Math64.h: Apple's signed and unsigned 64-bit calls, and the wide records
// that carry 64-bit numbers on the 32-bit Mac. A record's words are in the
// processor's order (UnsignedWide).

extension UnsignedWide {
    init(_ value: Int64) {
        // By name: the memberwise initializer takes the words in the
        // record's order, low first on i386 and high first on ppc.
        self.init()
        hi = Int32(truncatingIfNeeded: value >> 32)
        lo = Int32(truncatingIfNeeded: value)
    }

    var signed: Int64 { Int64(hi) << 32 | Int64(UInt32(bitPattern: lo)) }
    var unsigned: UInt64 { UInt64(bitPattern: signed) }
}

// MARK: - SInt64

@DarwinC("_S64Max") public func S64Max() -> Int64 { Int64.max }
@DarwinC("_S64Min") public func S64Min() -> Int64 { Int64.min }
@DarwinC("_S64Add") public func S64Add(_ left: Int64, _ right: Int64) -> Int64 { left &+ right }
@DarwinC("_S64Subtract") public func S64Subtract(_ left: Int64, _ right: Int64) -> Int64 { left &- right }
@DarwinC("_S64Negate") public func S64Negate(_ value: Int64) -> Int64 { 0 &- value }
@DarwinC("_S64Absolute") public func S64Absolute(_ value: Int64) -> Int64 { value < 0 ? 0 &- value : value }
@DarwinC("_S64Multiply") public func S64Multiply(_ left: Int64, _ right: Int64) -> Int64 { left &* right }

/// The remainder of a division, and 0 for a divisor of 0.
@DarwinC("_S64Mod")
public func S64Mod(_ dividend: Int64, _ divisor: Int64) -> Int64 {
    divisor == 0 || divisor == -1 ? 0 : dividend % divisor
}

/// The quotient, with the remainder through a pointer; a divisor of 0 gives 0.
@DarwinC("_S64Divide")
public func S64Divide(_ dividend: Int64, _ divisor: Int64, _ remainder: UnsafeMutablePointer<Int64>?) -> Int64 {
    guard divisor != 0 else {
        remainder?.pointee = 0
        return 0
    }
    if divisor == -1 {
        remainder?.pointee = 0
        return 0 &- dividend
    }
    remainder?.pointee = dividend % divisor
    return dividend / divisor
}

@DarwinC("_S64Div")
public func S64Div(_ dividend: Int64, _ divisor: Int64) -> Int64 { S64Divide(dividend, divisor, nil) }
@DarwinC("_S64Set") public func S64Set(_ value: Int32) -> Int64 { Int64(value) }
@DarwinC("_S64SetU") public func S64SetU(_ value: UInt32) -> Int64 { Int64(value) }
@DarwinC("_S32Set") public func S32Set(_ value: Int64) -> Int32 { Int32(truncatingIfNeeded: value) }

/// The logical operations: a number is true when it isn't 0.
@DarwinC("_S64And") public func S64And(_ left: Int64, _ right: Int64) -> UInt8 { left != 0 && right != 0 ? 1 : 0 }
@DarwinC("_S64Or") public func S64Or(_ left: Int64, _ right: Int64) -> UInt8 { left != 0 || right != 0 ? 1 : 0 }
@DarwinC("_S64Eor") public func S64Eor(_ left: Int64, _ right: Int64) -> UInt8 { (left != 0) != (right != 0) ? 1 : 0 }
@DarwinC("_S64Not") public func S64Not(_ value: Int64) -> UInt8 { value == 0 ? 1 : 0 }

@DarwinC("_S64Compare")
public func S64Compare(_ left: Int64, _ right: Int64) -> Int32 { left < right ? -1 : left > right ? 1 : 0 }

@DarwinC("_S64BitwiseAnd") public func S64BitwiseAnd(_ left: Int64, _ right: Int64) -> Int64 { left & right }
@DarwinC("_S64BitwiseOr") public func S64BitwiseOr(_ left: Int64, _ right: Int64) -> Int64 { left | right }
@DarwinC("_S64BitwiseEor") public func S64BitwiseEor(_ left: Int64, _ right: Int64) -> Int64 { left ^ right }
@DarwinC("_S64BitwiseNot") public func S64BitwiseNot(_ value: Int64) -> Int64 { ~value }
@DarwinC("_S64ShiftRight") public func S64ShiftRight(_ value: Int64, _ shift: UInt32) -> Int64 { value >> shift }
@DarwinC("_S64ShiftLeft") public func S64ShiftLeft(_ value: Int64, _ shift: UInt32) -> Int64 { value << shift }

// MARK: - UInt64

@DarwinC("_U64Max") public func U64Max() -> UInt64 { UInt64.max }
@DarwinC("_U64Add") public func U64Add(_ left: UInt64, _ right: UInt64) -> UInt64 { left &+ right }
@DarwinC("_U64Subtract") public func U64Subtract(_ left: UInt64, _ right: UInt64) -> UInt64 { left &- right }
@DarwinC("_U64Multiply") public func U64Multiply(_ left: UInt64, _ right: UInt64) -> UInt64 { left &* right }
@DarwinC("_U64Mod") public func U64Mod(_ dividend: UInt64, _ divisor: UInt64) -> UInt64 { divisor == 0 ? 0 : dividend % divisor }

@DarwinC("_U64Divide")
public func U64Divide(_ dividend: UInt64, _ divisor: UInt64, _ remainder: UnsafeMutablePointer<UInt64>?) -> UInt64 {
    guard divisor != 0 else {
        remainder?.pointee = 0
        return 0
    }
    remainder?.pointee = dividend % divisor
    return dividend / divisor
}

@DarwinC("_U64Div")
public func U64Div(_ dividend: UInt64, _ divisor: UInt64) -> UInt64 { U64Divide(dividend, divisor, nil) }

/// A signed number's bits, sign-extended.
@DarwinC("_U64Set") public func U64Set(_ value: Int32) -> UInt64 { UInt64(bitPattern: Int64(value)) }
@DarwinC("_U64SetU") public func U64SetU(_ value: UInt32) -> UInt64 { UInt64(value) }
@DarwinC("_U32SetU") public func U32SetU(_ value: UInt64) -> UInt32 { UInt32(truncatingIfNeeded: value) }
@DarwinC("_U64And") public func U64And(_ left: UInt64, _ right: UInt64) -> UInt8 { left != 0 && right != 0 ? 1 : 0 }
@DarwinC("_U64Or") public func U64Or(_ left: UInt64, _ right: UInt64) -> UInt8 { left != 0 || right != 0 ? 1 : 0 }
@DarwinC("_U64Eor") public func U64Eor(_ left: UInt64, _ right: UInt64) -> UInt8 { (left != 0) != (right != 0) ? 1 : 0 }
@DarwinC("_U64Not") public func U64Not(_ value: UInt64) -> UInt8 { value == 0 ? 1 : 0 }
@DarwinC("_U64BitwiseAnd") public func U64BitwiseAnd(_ left: UInt64, _ right: UInt64) -> UInt64 { left & right }
@DarwinC("_U64BitwiseOr") public func U64BitwiseOr(_ left: UInt64, _ right: UInt64) -> UInt64 { left | right }
@DarwinC("_U64BitwiseEor") public func U64BitwiseEor(_ left: UInt64, _ right: UInt64) -> UInt64 { left ^ right }
@DarwinC("_U64BitwiseNot") public func U64BitwiseNot(_ value: UInt64) -> UInt64 { ~value }
@DarwinC("_U64ShiftRight") public func U64ShiftRight(_ value: UInt64, _ shift: UInt32) -> UInt64 { value >> shift }
@DarwinC("_U64ShiftLeft") public func U64ShiftLeft(_ value: UInt64, _ shift: UInt32) -> UInt64 { value << shift }
@DarwinC("_UInt64ToSInt64") public func UInt64ToSInt64(_ value: UInt64) -> Int64 { Int64(bitPattern: value) }
@DarwinC("_SInt64ToUInt64") public func SInt64ToUInt64(_ value: Int64) -> UInt64 { UInt64(bitPattern: value) }

// MARK: - Wide records

@DarwinC("__SInt64ToWideLL") public func _SInt64ToWideLL(_ value: Int64) -> UnsignedWide { UnsignedWide(value) }
@DarwinC("__WideToSInt64LL") public func _WideToSInt64LL(_ wide: UnsignedWide) -> Int64 { wide.signed }
@DarwinC("__UInt64ToUnsignedWide") public func _UInt64ToUnsignedWide(_ value: UInt64) -> UnsignedWide { UnsignedWide(Int64(bitPattern: value)) }
@DarwinC("__UnsignedWideToUInt64") public func _UnsignedWideToUInt64(_ wide: UnsignedWide) -> UInt64 { wide.unsigned }
