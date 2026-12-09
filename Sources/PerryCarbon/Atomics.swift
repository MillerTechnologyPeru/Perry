import GraphiteTasks

// DriverSynchronization.h's 8-bit, 16-bit and bit-test atomics, made of
// compare-and-swap on the aligned 32-bit word that holds the value.

/// Changes a value of `Value`'s width atomically, and returns what it was.
private func modify<Value: FixedWidthInteger & UnsignedInteger>(_ address: UnsafeMutablePointer<Value>,
                                                                _ transform: (Value) -> Value) -> Value {
    let location = UInt(bitPattern: address)
    let word = UnsafeMutablePointer<UInt32>(bitPattern: location & ~3)!
    let byteOffset = Int(location & 3)
    #if _endian(little)
    let shift = UInt32(byteOffset * 8)
    #else
    let shift = UInt32((4 - Value.bitWidth / 8 - byteOffset) * 8)
    #endif
    let mask = UInt32(truncatingIfNeeded: Value.max) << shift
    while true {
        let before = word.pointee
        let old = Value(truncatingIfNeeded: (before & mask) >> shift)
        let after = (before & ~mask) | (UInt32(truncatingIfNeeded: transform(old)) << shift & mask)
        if AtomicMemory.compareAndSwap(before, after, at: word) { return old }
    }
}

@c(_IncrementAtomic8)
public func IncrementAtomic8(_ address: UnsafeMutablePointer<Int8>?) -> Int8 { AddAtomic8(1, address) }

@c(_DecrementAtomic8)
public func DecrementAtomic8(_ address: UnsafeMutablePointer<Int8>?) -> Int8 { AddAtomic8(-1, address) }

/// The value before.
@c(_AddAtomic8)
public func AddAtomic8(_ amount: Int32, _ address: UnsafeMutablePointer<Int8>?) -> Int8 {
    guard let address else { return 0 }
    return Int8(bitPattern: address.withMemoryRebound(to: UInt8.self, capacity: 1) {
        modify($0) { $0 &+ UInt8(truncatingIfNeeded: amount) }
    })
}

@c(_BitAndAtomic8)
public func BitAndAtomic8(_ mask: UInt32, _ address: UnsafeMutablePointer<UInt8>?) -> UInt8 {
    address.map { modify($0) { $0 & UInt8(truncatingIfNeeded: mask) } } ?? 0
}

@c(_BitOrAtomic8)
public func BitOrAtomic8(_ mask: UInt32, _ address: UnsafeMutablePointer<UInt8>?) -> UInt8 {
    address.map { modify($0) { $0 | UInt8(truncatingIfNeeded: mask) } } ?? 0
}

@c(_BitXorAtomic8)
public func BitXorAtomic8(_ mask: UInt32, _ address: UnsafeMutablePointer<UInt8>?) -> UInt8 {
    address.map { modify($0) { $0 ^ UInt8(truncatingIfNeeded: mask) } } ?? 0
}

@c(_IncrementAtomic16)
public func IncrementAtomic16(_ address: UnsafeMutablePointer<Int16>?) -> Int16 { AddAtomic16(1, address) }

@c(_DecrementAtomic16)
public func DecrementAtomic16(_ address: UnsafeMutablePointer<Int16>?) -> Int16 { AddAtomic16(-1, address) }

@c(_AddAtomic16)
public func AddAtomic16(_ amount: Int32, _ address: UnsafeMutablePointer<Int16>?) -> Int16 {
    guard let address else { return 0 }
    return Int16(bitPattern: address.withMemoryRebound(to: UInt16.self, capacity: 1) {
        modify($0) { $0 &+ UInt16(truncatingIfNeeded: amount) }
    })
}

@c(_BitAndAtomic16)
public func BitAndAtomic16(_ mask: UInt32, _ address: UnsafeMutablePointer<UInt16>?) -> UInt16 {
    address.map { modify($0) { $0 & UInt16(truncatingIfNeeded: mask) } } ?? 0
}

@c(_BitOrAtomic16)
public func BitOrAtomic16(_ mask: UInt32, _ address: UnsafeMutablePointer<UInt16>?) -> UInt16 {
    address.map { modify($0) { $0 | UInt16(truncatingIfNeeded: mask) } } ?? 0
}

@c(_BitXorAtomic16)
public func BitXorAtomic16(_ mask: UInt32, _ address: UnsafeMutablePointer<UInt16>?) -> UInt16 {
    address.map { modify($0) { $0 ^ UInt16(truncatingIfNeeded: mask) } } ?? 0
}

/// The value before.
@c(_AddAtomic)
public func AddAtomic(_ amount: Int32, _ address: UnsafeMutablePointer<Int32>?) -> Int32 {
    guard let address else { return 0 }
    return AtomicMemory.add(amount, to: address) &- amount
}

@c(_BitAndAtomic)
public func BitAndAtomic(_ mask: UInt32, _ address: UnsafeMutablePointer<UInt32>?) -> UInt32 {
    address.map { AtomicMemory.and(mask, into: $0) } ?? 0
}

@c(_BitOrAtomic)
public func BitOrAtomic(_ mask: UInt32, _ address: UnsafeMutablePointer<UInt32>?) -> UInt32 {
    address.map { AtomicMemory.or(mask, into: $0) } ?? 0
}

@c(_BitXorAtomic)
public func BitXorAtomic(_ mask: UInt32, _ address: UnsafeMutablePointer<UInt32>?) -> UInt32 {
    address.map { AtomicMemory.xor(mask, into: $0) } ?? 0
}

/// Bit `bit` of the bytes at `address`, numbered from the most significant
/// bit of the first byte, set (or cleared); true if it was set before.
private func test(bit: UInt32, at address: UnsafeMutablePointer<UInt8>?, set: Bool) -> UInt8 {
    guard let address else { return 0 }
    let byte = address + Int(bit / 8)
    let mask = UInt8(0x80) >> UInt8(bit % 8)
    let old = modify(byte) { set ? $0 | mask : $0 & ~mask }
    return old & mask != 0 ? 1 : 0
}

@c(_TestAndSet)
public func TestAndSet(_ bit: UInt32, _ address: UnsafeMutablePointer<UInt8>?) -> UInt8 { test(bit: bit, at: address, set: true) }

@c(_TestAndClear)
public func TestAndClear(_ bit: UInt32, _ address: UnsafeMutablePointer<UInt8>?) -> UInt8 { test(bit: bit, at: address, set: false) }
