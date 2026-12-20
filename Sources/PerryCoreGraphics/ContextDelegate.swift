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

/// The state passed to drawing callbacks. A copy holds its own transform
/// and retains the colors and font, even after the context changes state.
final class DelegateGraphicsState {
    let transform: UnsafeMutablePointer<CGAffineTransform>
    let fill: Ref
    let stroke: Ref
    let font: Ref?
    let alpha: CGFloat
    let lineWidth: CGFloat
    let lineCap: Int32
    let lineJoin: Int32
    let miterLimit: CGFloat
    let antialias: Bool
    let fontSize: CGFloat
    let textMode: Int32
    let operation: Int32
    let patternPhase: CGSize
    let clipStack: DelegateClipStack?

    init(canvas: Canvas, context: Ref) {
        transform = .allocate(capacity: 1)
        transform.initialize(to: CGContextGetCTM(context))
        let f = canvas.fill, s = canvas.stroke
        fill = CGColorCreateGenericRGB(CGFloat(f.0), CGFloat(f.1), CGFloat(f.2), CGFloat(f.3))
        stroke = CGColorCreateGenericRGB(CGFloat(s.0), CGFloat(s.1), CGFloat(s.2), CGFloat(s.3))
        font = ObjCRuntime.retain(canvas.currentFont)
        alpha = CGFloat(canvas.alpha)
        lineWidth = CGFloat(canvas.lineWidth)
        lineCap = canvas.lineCap
        lineJoin = canvas.lineJoin
        miterLimit = CGFloat(canvas.miterLimit)
        antialias = canvas.antialias
        fontSize = CGFloat(canvas.selectedFontSize)
        textMode = canvas.textDrawingMode
        operation = CGContextGetCompositeOperation(context)
        patternPhase = CGSize(width: CGFloat(canvas.patternPhase.0), height: CGFloat(canvas.patternPhase.1))
        clipStack = Contexts.state(context)?.delegate?.clipStack
    }

    init(copy: DelegateGraphicsState) {
        transform = .allocate(capacity: 1)
        transform.initialize(to: copy.transform.pointee)
        fill = ObjCRuntime.retain(copy.fill)!
        stroke = ObjCRuntime.retain(copy.stroke)!
        font = ObjCRuntime.retain(copy.font)
        alpha = copy.alpha; lineWidth = copy.lineWidth; lineCap = copy.lineCap; lineJoin = copy.lineJoin
        miterLimit = copy.miterLimit; antialias = copy.antialias; fontSize = copy.fontSize
        textMode = copy.textMode; operation = copy.operation; patternPhase = copy.patternPhase
        clipStack = copy.clipStack
    }

    deinit {
        transform.deinitialize(count: 1)
        transform.deallocate()
        ObjCRuntime.release(fill)
        ObjCRuntime.release(stroke)
        ObjCRuntime.release(font)
    }

    static func from(_ state: Ref?) -> DelegateGraphicsState? {
        state.map { Unmanaged<DelegateGraphicsState>.fromOpaque($0).takeUnretainedValue() }
    }
}

@c(_CGContextGetGState)
public func CGContextGetGState(_ context: Ref?) -> Ref? {
    guard let context, let state = Contexts.state(context) else { return nil }
    let snapshot = DelegateGraphicsState(canvas: state.canvas, context: context)
    state.graphicsSnapshot = snapshot
    return Unmanaged.passUnretained(snapshot).toOpaque()
}

@c(_CGGStateCreateCopy)
public func CGGStateCreateCopy(_ state: Ref?) -> Ref? {
    DelegateGraphicsState.from(state).map { Unmanaged.passRetained(DelegateGraphicsState(copy: $0)).toOpaque() }
}

@c(_CGGStateRelease)
public func CGGStateRelease(_ state: Ref?) {
    if let state { Unmanaged<DelegateGraphicsState>.fromOpaque(state).release() }
}

@c(_CGGStateGetCTM)
public func CGGStateGetCTM(_ state: Ref?) -> UnsafePointer<CGAffineTransform>? {
    DelegateGraphicsState.from(state).map { UnsafePointer($0.transform) }
}

@c(_CGGStateSetCTM)
public func CGGStateSetCTM(_ state: Ref?, _ transform: UnsafePointer<CGAffineTransform>?) {
    if let transform { DelegateGraphicsState.from(state)?.transform.pointee = transform.pointee }
}

@c(_CGGStateGetFillColor) public func CGGStateGetFillColor(_ state: Ref?) -> Ref? { DelegateGraphicsState.from(state)?.fill }
@c(_CGGStateGetStrokeColor) public func CGGStateGetStrokeColor(_ state: Ref?) -> Ref? { DelegateGraphicsState.from(state)?.stroke }
@c(_CGGStateGetFont) public func CGGStateGetFont(_ state: Ref?) -> Ref? { DelegateGraphicsState.from(state)?.font }
@DarwinC("_CGGStateGetAlpha") public func CGGStateGetAlpha(_ state: Ref?) -> CGFloat { DelegateGraphicsState.from(state)?.alpha ?? 1 }
@DarwinC("_CGGStateGetFontSize") public func CGGStateGetFontSize(_ state: Ref?) -> CGFloat { DelegateGraphicsState.from(state)?.fontSize ?? 0 }
@DarwinC("_CGGStateGetAdjustedLineWidth") public func CGGStateGetAdjustedLineWidth(_ state: Ref?) -> CGFloat { DelegateGraphicsState.from(state)?.lineWidth ?? 0 }
@c(_CGGStateGetLineCap) public func CGGStateGetLineCap(_ state: Ref?) -> Int32 { DelegateGraphicsState.from(state)?.lineCap ?? 0 }
@c(_CGGStateGetLineJoin) public func CGGStateGetLineJoin(_ state: Ref?) -> Int32 { DelegateGraphicsState.from(state)?.lineJoin ?? 0 }
@DarwinC("_CGGStateGetMiterLimit") public func CGGStateGetMiterLimit(_ state: Ref?) -> CGFloat { DelegateGraphicsState.from(state)?.miterLimit ?? 10 }
@c(_CGGStateGetShouldAntialias) public func CGGStateGetShouldAntialias(_ state: Ref?) -> Bool { DelegateGraphicsState.from(state)?.antialias ?? true }
@c(_CGGStateGetTextDrawingMode) public func CGGStateGetTextDrawingMode(_ state: Ref?) -> Int32 { DelegateGraphicsState.from(state)?.textMode ?? 0 }
@c(_CGGStateGetCompositeOperation) public func CGGStateGetCompositeOperation(_ state: Ref?) -> Int32 { DelegateGraphicsState.from(state)?.operation ?? 2 }
@DarwinC("_CGGStateGetPatternPhase") public func CGGStateGetPatternPhase(_ state: Ref?) -> CGSize {
    DelegateGraphicsState.from(state)?.patternPhase ?? CGSize(width: 0, height: 0)
}

/// Rendering state that accompanies each call into a delegate. The
/// native callback ABI also reads the antialiasing flags from the state.
final class DelegateDrawingContext {
    let delegate: Ref
    let renderingState = UnsafeMutableRawPointer.allocate(byteCount: 96, alignment: 16)
    var clipStack: DelegateClipStack?
    private var savedClips: [DelegateClipStack?] = []

    func save() { savedClips.append(clipStack) }
    func restore() {
        if !savedClips.isEmpty { clipStack = savedClips.removeLast() }
    }

    func clipPath(_ context: Ref, mode: Int32, commands: [PathCommand]) {
        guard let canvas = Contexts.canvas(context) else { return }
        let path = Paths.make(commands)
        defer { ObjCRuntime.release(path) }
        var transform = CGContextGetCTM(context)
        guard let transformed = CGPathCreateCopyByTransformingPath(path, &transform) else { return }
        defer { ObjCRuntime.release(transformed) }
        clipStack = DelegateClipStack(previous: clipStack, clip: DelegateClip(path: transformed, mode: mode, antialias: canvas.antialias))
    }

    func clipRect(_ context: Ref, rect: CGRect) {
        let transform = CGContextGetCTM(context)
        if transform.b == 0, transform.c == 0, let canvas = Contexts.canvas(context) {
            clipStack = DelegateClipStack(previous: clipStack,
                clip: DelegateClip(rect: CGRectApplyAffineTransform(rect, transform), antialias: canvas.antialias))
        } else {
            clipPath(context, mode: 0, commands: Paths.rect(rect))
        }
    }

    var baseTransform: UnsafeMutablePointer<CGAffineTransform> {
        (renderingState + 0x18).assumingMemoryBound(to: CGAffineTransform.self)
    }

    init(_ delegate: Ref) {
        self.delegate = ObjCRuntime.retain(delegate)!
        renderingState.initializeMemory(as: UInt8.self, repeating: 0, count: 96)
        baseTransform.initialize(to: CGAffineTransform(a: 1, b: 0, c: 0, d: 1, tx: 0, ty: 0))
        renderingState.storeBytes(of: UInt8(1), toByteOffset: 0x51, as: UInt8.self)
        renderingState.storeBytes(of: UInt8(1), toByteOffset: 0x53, as: UInt8.self)
        renderingState.storeBytes(of: UInt8(1), toByteOffset: 0x54, as: UInt8.self)
    }

    deinit {
        baseTransform.deinitialize(count: 1)
        renderingState.deallocate()
        ObjCRuntime.release(delegate)
    }

    func drawPath(_ context: Ref, mode: Int32, path: Ref, direct: Bool = false, options: UnsafeRawPointer? = nil) {
        guard let state = CGContextGetGState(context) else { return }
        if direct, let callback = CGContextDelegateGetCallback(delegate, 31) {
            typealias Draw = @convention(c) (Ref, Ref, Ref, Int32, Ref, UnsafeRawPointer?) -> Int32
            let result = unsafeBitCast(callback, to: Draw.self)(delegate, renderingState, state, mode, path, options)
            if result != 1006 { return }
        }
        if let callback = CGContextDelegateGetCallback(delegate, 6) {
            typealias Draw = @convention(c) (Ref, Ref, Ref, Int32, Ref) -> Int32
            _ = unsafeBitCast(callback, to: Draw.self)(delegate, renderingState, state, mode, path)
        }
    }
}

@c(_CGContextCreateWithDelegate)
public func CGContextCreateWithDelegate(_ delegate: Ref?, _ type: UInt32, _ renderingState: Ref?, _ stack: Ref?) -> Ref? {
    guard let delegate, CGContextDelegateObject.states[delegate] != nil, renderingState == nil, stack == nil else { return nil }
    let provided = CGContextDelegateGetColorSpace(delegate)
    let space = provided ?? CGColorSpaceCreateDeviceRGB()
    defer { if provided == nil { ObjCRuntime.release(space) } }
    guard let state = ContextState(delegate: delegate, space: space) else { return nil }
    return makeObject(CGContextObject.objCClass, CGContextObject.states, state)
}

@c(_CGContextGetDelegate)
public func CGContextGetDelegate(_ context: Ref?) -> Ref? { Contexts.state(context)?.delegate?.delegate }

@c(_CGContextGetRenderingState)
public func CGContextGetRenderingState(_ context: Ref?) -> Ref? { Contexts.state(context)?.delegate?.renderingState }

@DarwinC("_CGContextSetBaseCTM")
public func CGContextSetBaseCTM(_ context: Ref?, _ transform: CGAffineTransform) {
    Contexts.state(context)?.delegate?.baseTransform.pointee = transform
}

@c(_CGRenderingStateGetBaseCTM)
public func CGRenderingStateGetBaseCTM(_ state: Ref?) -> UnsafePointer<CGAffineTransform>? {
    state.map { UnsafePointer(($0 + 0x18).assumingMemoryBound(to: CGAffineTransform.self)) }
}

@c(_CGRenderingStateGetAllowsAntialiasing)
public func CGRenderingStateGetAllowsAntialiasing(_ state: Ref?) -> Bool {
    (state?.load(fromByteOffset: 0x51, as: UInt8.self) ?? 0) != 0
}

@c(_CGContextDrawPathDirect)
public func CGContextDrawPathDirect(_ context: Ref?, _ mode: Int32, _ path: Ref?, _ options: UnsafeRawPointer?) {
    guard let context, let path else { return }
    if let delegate = Contexts.state(context)?.delegate {
        delegate.drawPath(context, mode: mode, path: path, direct: true, options: options)
    } else {
        CGContextBeginPath(context)
        CGContextAddPath(context, path)
        CGContextDrawPath(context, mode)
    }
}

/// Clip paths recorded in the delegate's base coordinates. An empty stack
/// has no clip and its rectangle is infinite.
final class DelegateClip {
    let path: Ref?
    let rect: CGRect
    let mode: Int32
    let antialias: Bool

    init(rect: CGRect, antialias: Bool) {
        self.rect = rect
        self.antialias = antialias
        mode = 0
        path = nil
    }

    init(path: Ref, mode: Int32, antialias: Bool) {
        self.path = ObjCRuntime.retain(path)
        rect = CGPathGetBoundingBox(path)
        self.mode = mode
        self.antialias = antialias
    }

    deinit { ObjCRuntime.release(path) }
}

final class DelegateClipStack {
    private static let lock = Lock()
    nonisolated(unsafe) private static var nextIdentifier: UInt32 = 0
    let identifier: UInt32
    let clips: [DelegateClip]
    let rect: CGRect

    static var infinite: CGRect {
        let extent = CGFloat.greatestFiniteMagnitude
        return CGRect(origin: CGPoint(x: -extent / 2, y: -extent / 2), size: CGSize(width: extent, height: extent))
    }

    init(previous: DelegateClipStack?, clip: DelegateClip) {
        identifier = Self.lock.withLock {
            Self.nextIdentifier &+= 1
            if Self.nextIdentifier == 0 { Self.nextIdentifier = 1 }
            return Self.nextIdentifier
        }
        clips = (previous?.clips ?? []) + [clip]
        rect = CGRectIntersection(previous?.rect ?? Self.infinite, clip.rect)
    }
}

@c(_CGGStateGetClipStack)
public func CGGStateGetClipStack(_ state: Ref?) -> Ref? {
    DelegateGraphicsState.from(state)?.clipStack.map { Unmanaged.passUnretained($0).toOpaque() }
}

private func clipStack(_ pointer: Ref?) -> DelegateClipStack? {
    pointer.map { Unmanaged<DelegateClipStack>.fromOpaque($0).takeUnretainedValue() }
}

private func clip(_ pointer: Ref?) -> DelegateClip? {
    pointer.map { Unmanaged<DelegateClip>.fromOpaque($0).takeUnretainedValue() }
}

@c(_CGClipStackGetIdentifier) public func CGClipStackGetIdentifier(_ stack: Ref?) -> UInt32 { clipStack(stack)?.identifier ?? 0 }
@c(_CGClipStackGetCount) public func CGClipStackGetCount(_ stack: Ref?) -> Int { clipStack(stack)?.clips.count ?? 0 }
@c(_CGClipStackIsInfinite) public func CGClipStackIsInfinite(_ stack: Ref?) -> Bool { clipStack(stack)?.clips.isEmpty ?? true }
@DarwinC("_CGClipStackGetRect") public func CGClipStackGetRect(_ stack: Ref?) -> CGRect { clipStack(stack)?.rect ?? DelegateClipStack.infinite }

@c(_CGClipStackGetClipAtIndex)
public func CGClipStackGetClipAtIndex(_ stack: Ref?, _ index: Int) -> Ref? {
    guard let stack = clipStack(stack), stack.clips.indices.contains(index) else { return nil }
    return Unmanaged.passUnretained(stack.clips[index]).toOpaque()
}

@c(_CGClipGetType) public func CGClipGetType(_ value: Ref?) -> Int32 { clip(value)?.path == nil ? 0 : 2 }
@c(_CGClipGetMode) public func CGClipGetMode(_ value: Ref?) -> Int32 { clip(value)?.mode ?? 0 }
@c(_CGClipGetShouldAntialias) public func CGClipGetShouldAntialias(_ value: Ref?) -> Bool { clip(value)?.antialias ?? false }
@c(_CGClipGetPath) public func CGClipGetPath(_ value: Ref?) -> Ref? { clip(value)?.path }
@DarwinC("_CGClipGetRect") public func CGClipGetRect(_ value: Ref?) -> CGRect {
    guard let clip = clip(value), clip.path == nil else {
        return CGRect(origin: CGPoint(x: .infinity, y: .infinity), size: CGSize(width: 0, height: 0))
    }
    return clip.rect
}
