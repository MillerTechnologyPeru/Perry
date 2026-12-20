import CPerryCoreGraphics
import PerryObjCInterop

/// The callbacks registered by a custom CoreGraphics drawing backend. The
/// callback number is a CoreGraphics operation identifier, and each entry
/// in the bulk registration table is an integer followed by a function.
final class ContextDelegateState: @unchecked Sendable {
    let lock = Lock()
    var info: UnsafeMutableRawPointer?
    var callbacks: [Int32: UnsafeRawPointer] = [:]
    var finalized = false

    init(info: UnsafeMutableRawPointer?) { self.info = info }

    func finalize(_ delegate: Ref) {
        let callback = lock.withLock { () -> UnsafeRawPointer? in
            guard !finalized else { return nil }
            finalized = true
            return callbacks[0]
        }
        if let callback {
            typealias Finalize = @convention(c) (Ref) -> Void
            unsafeBitCast(callback, to: Finalize.self)(delegate)
        }
        lock.withLock {
            callbacks.removeAll()
            info = nil
        }
    }
}

@ObjCClass("CGContextDelegate")
public final class CGContextDelegateObject: NSObject {
    static let states = StateTable<ContextDelegateState>()

    @ObjCMethod("dealloc")
    func dealloc() {
        CGContextDelegateObject.states[objcObject]?.finalize(objcObject)
        CGContextDelegateObject.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: CGContextDelegateObject.objCClass.pointer)
    }

    @ObjCMethod("_cfTypeID") func cfTypeID() -> UInt { CGContextDelegateGetTypeID() }
}

@c(_CGContextDelegateGetTypeID) public func CGContextDelegateGetTypeID() -> UInt { 88 }

@c(_CGContextDelegateCreate)
public func CGContextDelegateCreate(_ info: UnsafeMutableRawPointer?) -> Ref? {
    makeObject(CGContextDelegateObject.objCClass, CGContextDelegateObject.states, ContextDelegateState(info: info))
}

@c(_CGContextDelegateGetInfo)
public func CGContextDelegateGetInfo(_ delegate: Ref?) -> UnsafeMutableRawPointer? {
    guard let state = CGContextDelegateObject.states[delegate] else { return nil }
    return state.lock.withLock { state.info }
}

@c(_CGContextDelegateGetCallback)
public func CGContextDelegateGetCallback(_ delegate: Ref?, _ operation: Int32) -> UnsafeRawPointer? {
    guard let state = CGContextDelegateObject.states[delegate] else { return nil }
    return state.lock.withLock { state.callbacks[operation] }
}

@c(_CGContextDelegateSetCallback)
public func CGContextDelegateSetCallback(_ delegate: Ref?, _ operation: Int32, _ callback: UnsafeRawPointer?) {
    guard (0..<32).contains(operation), let state = CGContextDelegateObject.states[delegate] else { return }
    state.lock.withLock {
        if !state.finalized { state.callbacks[operation] = callback }
    }
}

@c(_CGContextDelegateSetCallbacks)
public func CGContextDelegateSetCallbacks(_ delegate: Ref?, _ callbacks: UnsafeRawPointer?, _ count: Int) {
    guard let callbacks, count > 0 else { return }
    let stride = MemoryLayout<UnsafeRawPointer>.stride * 2
    for index in 0..<count {
        let entry = callbacks + index * stride
        let operation = entry.load(as: Int32.self)
        let callback = entry.load(fromByteOffset: MemoryLayout<UnsafeRawPointer>.stride, as: UnsafeRawPointer?.self)
        CGContextDelegateSetCallback(delegate, operation, callback)
    }
}

@c(_CGContextDelegateImplementsCallback)
public func CGContextDelegateImplementsCallback(_ delegate: Ref?, _ operation: Int32) -> Bool {
    CGContextDelegateGetCallback(delegate, operation) != nil
}

@c(_CGContextDelegateRetain) public func CGContextDelegateRetain(_ delegate: Ref?) -> Ref? { ObjCRuntime.retain(delegate) }
@c(_CGContextDelegateRelease) public func CGContextDelegateRelease(_ delegate: Ref?) { ObjCRuntime.release(delegate) }

@c(_CGContextDelegateFinalize)
public func CGContextDelegateFinalize(_ delegate: Ref?) {
    guard let delegate else { return }
    CGContextDelegateObject.states[delegate]?.finalize(delegate)
}

@DarwinC("_CGContextDelegateGetBounds")
public func CGContextDelegateGetBounds(_ delegate: Ref?) -> CGRect {
    guard delegate != nil else {
        return CGRect(origin: CGPoint(x: .infinity, y: .infinity), size: CGSize(width: 0, height: 0))
    }
    guard let callback = CGContextDelegateGetCallback(delegate, 3) else {
        let extent = CGFloat.greatestFiniteMagnitude
        return CGRect(origin: CGPoint(x: -extent / 2, y: -extent / 2), size: CGSize(width: extent, height: extent))
    }
    typealias Bounds = @convention(c) (Ref?) -> CGRect
    return unsafeBitCast(callback, to: Bounds.self)(delegate)
}

@c(_CGContextDelegateGetColorSpace)
public func CGContextDelegateGetColorSpace(_ delegate: Ref?) -> Ref? {
    guard let callback = CGContextDelegateGetCallback(delegate, 30) else { return nil }
    typealias ColorSpace = @convention(c) (Ref?) -> Ref?
    return unsafeBitCast(callback, to: ColorSpace.self)(delegate)
}
