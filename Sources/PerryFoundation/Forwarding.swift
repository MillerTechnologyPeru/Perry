import CPerryFoundation
import Glibc
import PerryObjCInterop

// Message forwarding's last step, as Foundation has it on Darwin: a message
// no method took, and no -forwardingTargetForSelector: redirected, becomes
// an NSInvocation with the arguments as they were sent, which the receiver's
// -forwardInvocation: gets; what the invocation's return value is set to is
// what the message answers. A receiver without a signature for the selector
// (-methodSignatureForSelector:) doesn't recognize the message. arm64,
// x86 and ppc: elsewhere such a message ends as unrecognized without this.

#if arch(i386)
/// i386 passes the receiver, selector and every argument in four-byte stack
/// slots. A stret call has the return buffer address before the receiver.
@c(perry_foundation_forward_i386_invocation)
public func forwardI386Invocation(_ stack: UnsafeRawPointer, _ result: UnsafeMutableRawPointer, _ stret: Int32) -> Int32 {
    let indirect = stret != 0
    let start = stack + (indirect ? 4 : 0)
    let destination = indirect ? stack.load(as: UnsafeMutableRawPointer?.self) : nil
    result.storeBytes(of: destination, as: UnsafeMutableRawPointer?.self)
    result.storeBytes(of: UInt32(0), toByteOffset: 4, as: UInt32.self)
    guard let receiver = start.load(as: id?.self), let selector = start.load(fromByteOffset: 4, as: SEL?.self) else { return 0 }

    let signatureSelector = ObjC.selector("methodSignatureForSelector:")
    let forwardSelector = ObjC.selector("forwardInvocation:")
    let cls = ObjC.objectGetClass(receiver)
    guard selector != signatureSelector, selector != forwardSelector,
          ObjC.instanceMethod(cls, signatureSelector) != nil,
          ObjC.instanceMethod(cls, forwardSelector) != nil,
          let signature = ObjC.send(receiver, signatureSelector, UnsafeMutableRawPointer(mutating: selector)),
          let details = MethodSignatures.storage(signature), details.parts.count >= 3 else {
        ObjC.notForwarded?(receiver, selector)
        return 0
    }
    guard let invocation = ObjC.send(UnsafeMutableRawPointer(Invocations.invocationClass),
                                    ObjC.selector("invocationWithMethodSignature:"), signature),
          let storage = Invocations.storage(invocation) else { return 0 }
    var source = start
    for index in storage.arguments.indices {
        let size = details.sizes[index + 1]
        storage.arguments[index].withUnsafeMutableBytes { bytes in
            if size > 0 { bytes.baseAddress!.copyMemory(from: source, byteCount: size) }
        }
        source += (max(size, 1) + 3) & ~3
    }
    _ = ObjC.send(receiver, forwardSelector, invocation)
    return storage.withResult { bytes in
        let size = details.sizes[0]
        guard size > 0, let base = bytes.baseAddress else { return 0 }
        if indirect {
            destination?.copyMemory(from: base, byteCount: min(size, bytes.count))
        } else {
            switch UnicodeScalar(UInt8(bitPattern: details.parts[0].pointee)) {
            case "f":
                result.storeBytes(of: Double(base.loadUnaligned(as: Float.self)), toByteOffset: 8, as: Double.self)
                return 1
            case "d":
                result.storeBytes(of: base.loadUnaligned(as: Double.self), toByteOffset: 8, as: Double.self)
                return 1
            default:
                result.copyMemory(from: base, byteCount: min(size, bytes.count, 8))
            }
        }
        return 0
    }
}
#endif

#if arch(x86_64)
enum Forwarding {
    nonisolated(unsafe) static let methodSignatureForSelector = ObjC.selector("methodSignatureForSelector:")
    nonisolated(unsafe) static let forwardInvocation = ObjC.selector("forwardInvocation:")

    /// Fills the invocation's arguments from where x86_64's convention put
    /// them, as -invoke places them: up to six integer words in registers
    /// (after the result's address, for a result in memory), up to eight
    /// floating ones, structures over 16 bytes and whatever doesn't fit on
    /// the stack, a word at a time.
    static func capture(_ storage: InvocationStorage, _ details: MethodSignatureStorage, indirect: Bool,
                        general: UnsafePointer<UInt64>, vector: UnsafePointer<UInt64>, stack: UnsafeRawPointer) {
        var usedGeneral = indirect ? 1 : 0, usedVector = 0, stackWords = 0
        for index in storage.arguments.indices {
            let size = details.sizes[index + 1]
            let words = (max(size, 1) + 7) / 8
            let floating = Structures.floatingMembers(String(cString: details.parts[index + 1])) != nil
            let source: UnsafeRawPointer
            if size > 16 {
                source = stack + stackWords * 8
                stackWords += words
            } else if floating, usedVector + words <= 8 {
                source = UnsafeRawPointer(vector + usedVector)
                usedVector += words
            } else if !floating, usedGeneral + words <= 6 {
                source = UnsafeRawPointer(general + usedGeneral)
                usedGeneral += words
            } else {
                source = stack + stackWords * 8
                stackWords += words
            }
            guard size > 0 else { continue }
            storage.arguments[index].withUnsafeMutableBytes { $0.baseAddress!.copyMemory(from: source, byteCount: size) }
        }
    }

    /// Puts the invocation's return value where the caller reads it: rax
    /// and rdx, xmm0 and xmm1, or the memory the caller named.
    static func answer(_ storage: InvocationStorage, _ details: MethodSignatureStorage,
                       indirect: UInt64?, out: UnsafeMutablePointer<UInt64>) {
        let size = details.sizes[0]
        guard size > 0 else { return }
        storage.withResult { result in
            if let indirect {
                UnsafeMutableRawPointer(bitPattern: UInt(indirect))?.copyMemory(from: result.baseAddress!, byteCount: min(size, result.count))
                out[0] = indirect
            } else if Structures.floatingMembers(String(cString: details.parts[0])) != nil {
                UnsafeMutableRawPointer(out + 2).copyMemory(from: result.baseAddress!, byteCount: min(size, 16))
            } else {
                UnsafeMutableRawPointer(out).copyMemory(from: result.baseAddress!, byteCount: min(size, 16))
            }
        }
    }

    static func responds(_ receiver: id, _ selector: SEL) -> Bool {
        ObjC.instanceMethod(ObjC.objectGetClass(receiver), selector) != nil
    }
}

/// The forward handlers' work, called by perry_foundation_forward (and its
/// _stret twin, `stret` set) with the registers the message was sent with
/// (rdi-r9, xmm0-xmm7), the caller's stack arguments, and four words for
/// rax, rdx, xmm0 and xmm1 to return.
@c(perry_foundation_forward_invocation)
public func perry_foundation_forward_invocation(_ general: UnsafePointer<UInt64>, _ vector: UnsafePointer<UInt64>,
                                                _ stack: UnsafeRawPointer, _ out: UnsafeMutablePointer<UInt64>, _ stret: Int32) {
    for word in 0..<4 { out[word] = 0 }
    let first = stret != 0 ? 1 : 0
    if stret != 0 { out[0] = general[0] }
    guard let receiver = id(bitPattern: UInt(general[first])), let selector = SEL(bitPattern: UInt(general[first + 1])) else { return }
    // The two messages forwarding itself sends can't be forwarded.
    guard selector != Forwarding.methodSignatureForSelector, selector != Forwarding.forwardInvocation,
          Forwarding.responds(receiver, Forwarding.methodSignatureForSelector),
          Forwarding.responds(receiver, Forwarding.forwardInvocation),
          let signature = ObjC.send(receiver, Forwarding.methodSignatureForSelector, UnsafeMutableRawPointer(mutating: selector)),
          let details = MethodSignatures.storage(signature), details.parts.count >= 3 else {
        ObjC.notForwarded?(receiver, selector)
        return
    }
    // No autorelease pool of this function's own: what the method returns
    // autoreleased has to outlive it, in the caller's pool.
    typealias Make = @convention(c) (id?, SEL, id?) -> id?
    let make = unsafeBitCast(ObjC.msgSend, to: Make.self)
    guard let invocation = make(UnsafeMutableRawPointer(Invocations.invocationClass),
                                ObjC.selector("invocationWithMethodSignature:"), signature),
          let storage = Invocations.storage(invocation) else { return }
    Forwarding.capture(storage, details, indirect: stret != 0, general: general, vector: vector, stack: stack)
    _ = ObjC.send(receiver, Forwarding.forwardInvocation, invocation)
    Forwarding.answer(storage, details, indirect: stret != 0 ? general[0] : nil, out: out)
}
#endif

#if arch(arm64)
enum Forwarding {
    nonisolated(unsafe) static let methodSignatureForSelector = ObjC.selector("methodSignatureForSelector:")
    nonisolated(unsafe) static let forwardInvocation = ObjC.selector("forwardInvocation:")

    /// Fills the invocation's arguments from where Darwin's arm64 convention
    /// put them: the reverse of Invocations.invokeARM64.
    static func capture(_ storage: InvocationStorage, _ details: MethodSignatureStorage,
                        general: UnsafePointer<UInt64>, vector: UnsafePointer<UInt64>, stack: UnsafeRawPointer) {
        var usedGeneral = 0, usedVector = 0, offset = 0

        func pop(_ size: Int, alignment: Int) -> UnsafeRawPointer {
            offset = (offset + alignment - 1) / alignment * alignment
            defer { offset += size }
            return stack + offset
        }

        for index in storage.arguments.indices {
            let type = String(cString: details.parts[index + 1]), size = details.sizes[index + 1]
            guard size > 0 else { continue }
            storage.arguments[index].withUnsafeMutableBytes { bytes in
                let target = bytes.baseAddress!
                if let (kind, count) = Structures.floatingMembers(type) {
                    let member = kind == "d" ? 8 : 4
                    if usedVector + count <= 8 {
                        for position in 0..<count {
                            (target + position * member).copyMemory(from: vector + usedVector + position, byteCount: member)
                        }
                        usedVector += count
                    } else {
                        usedVector = 8
                        target.copyMemory(from: pop(size, alignment: member), byteCount: size)
                    }
                    return
                }
                if size > 16 {
                    // Passed as a pointer to the caller's copy.
                    let pointer: UInt
                    if usedGeneral < 8 {
                        pointer = UInt(general[usedGeneral])
                        usedGeneral += 1
                    } else {
                        pointer = pop(8, alignment: 8).loadUnaligned(as: UInt.self)
                    }
                    if let source = UnsafeRawPointer(bitPattern: pointer) { target.copyMemory(from: source, byteCount: size) }
                    return
                }
                let words = (size + 7) / 8
                if usedGeneral + words <= 8 {
                    target.copyMemory(from: general + usedGeneral, byteCount: size)
                    usedGeneral += words
                } else {
                    usedGeneral = 8
                    let alignment = Invocations.alignment(of: type, size: size)
                    target.copyMemory(from: pop(size, alignment: alignment), byteCount: size)
                }
            }
        }
    }

    /// Puts the invocation's return value where the caller reads it: x0 and
    /// x1, d0-d3, or the memory x8 named.
    static func answer(_ storage: InvocationStorage, _ details: MethodSignatureStorage,
                       indirect: UInt64, out: UnsafeMutablePointer<UInt64>) {
        let size = details.sizes[0]
        guard size > 0 else { return }
        storage.withResult { result in
            if let (kind, count) = Structures.floatingMembers(String(cString: details.parts[0])) {
                let member = kind == "d" ? 8 : 4
                for position in 0..<count {
                    UnsafeMutableRawPointer(out + 2 + position).copyMemory(from: result.baseAddress! + position * member, byteCount: member)
                }
            } else if size <= 16 {
                UnsafeMutableRawPointer(out).copyMemory(from: result.baseAddress!, byteCount: size)
            } else if let target = UnsafeMutableRawPointer(bitPattern: UInt(indirect)) {
                target.copyMemory(from: result.baseAddress!, byteCount: min(size, result.count))
            }
        }
    }

    static func responds(_ receiver: id, _ selector: SEL) -> Bool {
        ObjC.instanceMethod(ObjC.objectGetClass(receiver), selector) != nil
    }
}

/// The forward handler's work, called by perry_foundation_forward with the
/// registers the message was sent with (x0-x8, d0-d7), the caller's stack,
/// and six words for x0, x1 and d0-d3 to return.
@c(perry_foundation_forward_invocation)
public func perry_foundation_forward_invocation(_ general: UnsafePointer<UInt64>, _ vector: UnsafePointer<UInt64>,
                                                _ stack: UnsafeRawPointer, _ out: UnsafeMutablePointer<UInt64>) {
    for word in 0..<6 { out[word] = 0 }
    guard let receiver = id(bitPattern: UInt(general[0])), let selector = SEL(bitPattern: UInt(general[1])) else { return }
    // The two messages forwarding itself sends can't be forwarded.
    guard selector != Forwarding.methodSignatureForSelector, selector != Forwarding.forwardInvocation,
          Forwarding.responds(receiver, Forwarding.methodSignatureForSelector),
          Forwarding.responds(receiver, Forwarding.forwardInvocation),
          let signature = ObjC.send(receiver, Forwarding.methodSignatureForSelector, UnsafeMutableRawPointer(mutating: selector)),
          let details = MethodSignatures.storage(signature), details.parts.count >= 3 else {
        ObjC.notForwarded?(receiver, selector)
        return
    }
    // No autorelease pool of this function's own: what the method returns
    // autoreleased has to outlive it, in the caller's pool.
    typealias Make = @convention(c) (id?, SEL, id?) -> id?
    let make = unsafeBitCast(ObjC.msgSend, to: Make.self)
    guard let invocation = make(UnsafeMutableRawPointer(Invocations.invocationClass),
                                ObjC.selector("invocationWithMethodSignature:"), signature),
          let storage = Invocations.storage(invocation) else { return }
    Forwarding.capture(storage, details, general: general, vector: vector, stack: stack)
    _ = ObjC.send(receiver, Forwarding.forwardInvocation, invocation)
    Forwarding.answer(storage, details, indirect: general[8], out: out)
}
#endif

#if arch(powerpc)
enum Forwarding {
    nonisolated(unsafe) static let methodSignatureForSelector = ObjC.selector("methodSignatureForSelector:")
    nonisolated(unsafe) static let forwardInvocation = ObjC.selector("forwardInvocation:")

    /// The arguments as Darwin's ppc convention passed them: the words in
    /// r3-r10 and then the caller's parameter area, which has a word for
    /// each, those in registers too (`stack` is its first); floating point
    /// in f1-f13, taking its words as well, and past f13 in them. A long long
    /// takes two words, high first, and a structure its words as memory
    /// has it, unless it holds just one float or double, which goes as that
    /// does.
    static func capture(_ storage: InvocationStorage, _ details: MethodSignatureStorage, indirect: Bool,
                        general: UnsafePointer<UInt32>, floating: UnsafePointer<Double>, stack: UnsafeRawPointer) {
        func word(_ index: Int) -> UInt32 {
            index < 8 ? general[index] : stack.loadUnaligned(fromByteOffset: index * 4, as: UInt32.self)
        }
        var next = indirect ? 1 : 0, usedFloating = 0
        for index in storage.arguments.indices {
            let type = String(cString: details.parts[index + 1]), size = details.sizes[index + 1]
            let words = (max(size, 1) + 3) / 4
            defer { next += words }
            guard size > 0 else { continue }
            storage.arguments[index].withUnsafeMutableBytes { bytes in
                let target = bytes.baseAddress!
                let single = Structures.floatingMembers(type).flatMap { $0.1 == 1 ? $0.0 : nil }
                    ?? (type.first == "d" || type.first == "f" ? type.first : nil)
                if let single {
                    let value: Double
                    if usedFloating < 13 {
                        value = floating[usedFloating]
                        usedFloating += 1
                    } else if single == "d" {
                        value = Double(bitPattern: UInt64(word(next)) << 32 | UInt64(word(next + 1)))
                    } else {
                        value = Double(Float(bitPattern: word(next)))
                    }
                    if single == "d" { target.storeBytes(of: value, as: Double.self) } else { target.storeBytes(of: Float(value), as: Float.self) }
                    return
                }
                switch size {
                case 1: target.storeBytes(of: UInt8(truncatingIfNeeded: word(next)), as: UInt8.self)
                case 2: target.storeBytes(of: UInt16(truncatingIfNeeded: word(next)), as: UInt16.self)
                default:
                    // Words as memory has them: a long long's high one first,
                    // a structure's in order.
                    for position in 0..<words {
                        withUnsafeBytes(of: word(next + position).bigEndian) { value in
                            let count = min(4, size - position * 4)
                            (target + position * 4).copyMemory(from: value.baseAddress!, byteCount: count)
                        }
                    }
                }
            }
        }
    }

    /// Puts the invocation's return value where the caller reads it: r3, or
    /// r3 and r4 for a long long, f1 for floating point, or for a structure
    /// the memory the caller named, whose address goes back in r3.
    static func answer(_ storage: InvocationStorage, _ details: MethodSignatureStorage, indirect: UInt32?,
                       out: UnsafeMutablePointer<UInt32>, floating: UnsafeMutablePointer<Double>) {
        let size = details.sizes[0]
        let type = String(cString: details.parts[0])
        guard size > 0 else { return }
        storage.withResult { result in
            let base = result.baseAddress!
            if let indirect {
                UnsafeMutableRawPointer(bitPattern: UInt(indirect))?.copyMemory(from: base, byteCount: min(size, result.count))
                out[0] = indirect
            } else if type.first == "d" {
                floating.pointee = base.load(as: Double.self)
            } else if type.first == "f" {
                floating.pointee = Double(base.load(as: Float.self))
            } else if size == 8 {
                out[0] = base.loadUnaligned(as: UInt32.self)
                out[1] = base.loadUnaligned(fromByteOffset: 4, as: UInt32.self)
            } else if size == 1 {
                let byte = base.load(as: UInt8.self)
                out[0] = type.first == "c" ? UInt32(bitPattern: Int32(Int8(bitPattern: byte))) : UInt32(byte)
            } else if size == 2 {
                let half = base.load(as: UInt16.self)
                out[0] = type.first == "s" ? UInt32(bitPattern: Int32(Int16(bitPattern: half))) : UInt32(half)
            } else {
                out[0] = base.loadUnaligned(as: UInt32.self)
            }
        }
    }

    static func responds(_ receiver: id, _ selector: SEL) -> Bool {
        ObjC.instanceMethod(ObjC.objectGetClass(receiver), selector) != nil
    }
}

/// The forward handlers' work, called by perry_foundation_forward (and its
/// _stret twin, `stret` set) in forward_ppc.S with r3-r10, f1-f13 and the
/// caller's parameter area as the message was sent, and the words for r3
/// and r4 and the double for f1 to return.
@c(perry_foundation_forward_invocation)
public func perry_foundation_forward_invocation(_ general: UnsafePointer<UInt32>, _ floating: UnsafePointer<Double>,
                                                _ stack: UnsafeRawPointer, _ out: UnsafeMutablePointer<UInt32>,
                                                _ floatingOut: UnsafeMutablePointer<Double>, _ stret: Int32) {
    out[0] = 0
    out[1] = 0
    floatingOut.pointee = 0
    let first = stret != 0 ? 1 : 0
    if stret != 0 { out[0] = general[0] }
    guard let receiver = id(bitPattern: UInt(general[first])), let selector = SEL(bitPattern: UInt(general[first + 1])) else { return }
    guard selector != Forwarding.methodSignatureForSelector, selector != Forwarding.forwardInvocation,
          Forwarding.responds(receiver, Forwarding.methodSignatureForSelector),
          Forwarding.responds(receiver, Forwarding.forwardInvocation),
          let signature = ObjC.send(receiver, Forwarding.methodSignatureForSelector, UnsafeMutableRawPointer(mutating: selector)),
          let details = MethodSignatures.storage(signature), details.parts.count >= 3 else {
        ObjC.notForwarded?(receiver, selector)
        return
    }
    typealias Make = @convention(c) (id?, SEL, id?) -> id?
    let make = unsafeBitCast(ObjC.msgSend, to: Make.self)
    guard let invocation = make(UnsafeMutableRawPointer(Invocations.invocationClass),
                                ObjC.selector("invocationWithMethodSignature:"), signature),
          let storage = Invocations.storage(invocation) else { return }
    Forwarding.capture(storage, details, indirect: stret != 0, general: general, floating: floating, stack: stack)
    _ = ObjC.send(receiver, Forwarding.forwardInvocation, invocation)
    Forwarding.answer(storage, details, indirect: stret != 0 ? general[0] : nil, out: out, floating: floatingOut)
}
#endif

@ObjCCategory("Forwarding")
extension NSObject {
    /// NSObject's own: nothing to forward to, so the message is one the
    /// receiver doesn't recognize, which is an exception as on Darwin. Code
    /// that gives a signature for any selector and catches around this
    /// (crash guards do) carries on.
    @ObjCMethod("forwardInvocation:")
    func forward(invocation: UnsafeMutableRawPointer?) {
        guard let storage = Invocations.storage(invocation), let selector = storage.object(at: 1) else { return }
        let name = String(cString: selector.assumingMemoryBound(to: CChar.self))
        Exceptions.raise(name: "NSInvalidArgumentException",
                         reason: "-[\(ObjC.className(objcObject)) \(name)]: unrecognized selector sent to instance \(objcObject)")
    }

    /// Darwin's, which the runtime sends a receiver whose message nothing
    /// took and that has no signature for it: NSInvalidArgumentException,
    /// for a class receiver too, in place of the runtime's own, which ends
    /// the process.
    @ObjCMethod("doesNotRecognizeSelector:")
    func doesNotRecognize(_ selector: ObjCSelector?) {
        let name = selector.map { String(cString: $0.pointer.assumingMemoryBound(to: CChar.self)) } ?? "(null)"
        let isClass = ObjC.classIsMetaClass?(ObjC.objectGetClass(objcObject)) ?? false
        let address = "0x" + String(UInt(bitPattern: objcObject), radix: 16)
        Exceptions.raise(name: "NSInvalidArgumentException",
                         reason: "\(isClass ? "+" : "-")[\(ObjC.className(objcObject)) \(name)]: unrecognized selector sent to \(isClass ? "class" : "instance") \(address)")
    }
}

/// NSGetSizeAndAlignment: the size and alignment of the first type in an
/// Objective-C type encoding, and where the next begins.
@c(_NSGetSizeAndAlignment)
public func NSGetSizeAndAlignment(_ type: UnsafePointer<CChar>?, _ size: UnsafeMutablePointer<UInt>?,
                                  _ alignment: UnsafeMutablePointer<UInt>?) -> UnsafePointer<CChar>? {
    guard let type else { return nil }
    var parser = TypeEncoding.Parser(bytes: Array(UnsafeBufferPointer(start: type, count: strlen(type))).map { UInt8(bitPattern: $0) })
    guard let (bytes, align) = parser.type() else {
        foundationFatal("NSGetSizeAndAlignment(): unsupported type encoding spec '\(String(cString: type))'")
    }
    size?.pointee = UInt(bytes)
    alignment?.pointee = UInt(align)
    return type + parser.index
}
