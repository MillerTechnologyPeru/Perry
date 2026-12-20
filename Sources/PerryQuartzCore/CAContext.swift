import Glibc
import PerryObjCInterop

// CAContext: a context whose root layer a window server composites, and
// that a CALayerHost shows by the context's id. The ids are 32-bit numbers
// of no order, as on a Mac. Contexts are looked up by id in this process;
// invalidating one drops its layer and leaves it listed, as macOS does.

final class ContextRegistry: @unchecked Sendable {
    static let shared = ContextRegistry()
    static let remote = ContextRegistry()
    private var mutex = pthread_mutex_t()
    private var contexts: [UInt32: UnsafeMutableRawPointer] = [:]

    private init() { pthread_mutex_init(&mutex, nil) }

    /// A new id, recorded for the context.
    func register(_ context: UnsafeMutableRawPointer) -> UInt32 {
        pthread_mutex_lock(&mutex)
        defer { pthread_mutex_unlock(&mutex) }
        var id = UInt32.random(in: 1...UInt32.max)
        while contexts[id] != nil { id = UInt32.random(in: 1...UInt32.max) }
        contexts[id] = context
        return id
    }

    func remove(_ id: UInt32) {
        pthread_mutex_lock(&mutex)
        contexts[id] = nil
        pthread_mutex_unlock(&mutex)
    }

    /// The live context with the id, retained.
    func context(_ id: UInt32) -> UnsafeMutableRawPointer? {
        pthread_mutex_lock(&mutex)
        defer { pthread_mutex_unlock(&mutex) }
        return contexts[id].flatMap { ObjCRuntime.retain($0) }
    }

    /// The live contexts, retained.
    func all() -> [UnsafeMutableRawPointer] {
        pthread_mutex_lock(&mutex)
        defer { pthread_mutex_unlock(&mutex) }
        return contexts.values.compactMap { ObjCRuntime.retain($0) }
    }
}

@ObjCClass("CAContext")
open class CAContext: NSObject {
    var id: UInt32 = 0
    var rootLayer: CALayer?
    var optionsValue: NSObject?
    var space: UnsafeMutableRawPointer?
    var secure = false
    var level: Float = 0
    var eventMaskValue: UInt32 = 0
    var annotationValue: NSObject?
    var payloadValue: NSObject?

    @ObjCMethod("init") public required override init() { super.init() }

    deinit {
        ContextRegistry.shared.remove(id)
        if let rootLayer { ObjCRuntime.release(rootLayer.objcObject) }
        if let optionsValue { ObjCRuntime.release(optionsValue.objcObject) }
        if let space { ObjCRuntime.release(space) }
    }

    @ObjCMethod("initRemoteWithOptions:")
    public required init(options: NSObject?) {
        super.init()
        makeRemote(options: options)
    }

    /// Gives the context its id, options and color space.
    private func makeRemote(options: NSObject?) {
        optionsValue = options.flatMap { ObjCRuntime.retain($0.objcObject) }.map { NSObject($0) }
        id = ContextRegistry.shared.register(objcObject)
        // A context's color space starts as the device's RGB.
        space = CG.colorSpaceCreateDeviceRGB?()
    }

    @ObjCClassMethod("remoteContextWithOptions:")
    static func remote(_ cls: ObjCClass, options: NSObject?) -> NSObject {
        let context = cls.object.allocated().initialized().unsafeCast(to: CAContext.self)
        context.makeRemote(options: options)
        return context
    }

    /// A context whose layers a window server's surface shows, once bound
    /// to it with CGSBindSurface: shown through ServerSurfaces.
    @ObjCClassMethod("contextWithCGSConnection:options:")
    static func serverContext(_ cls: ObjCClass, connection: UInt32, options: NSObject?) -> NSObject {
        let context = remote(cls, options: options)
        ServerSurfaces.start()
        return context
    }

    @ObjCClassMethod("contextWithId:")
    static func context(_ cls: ObjCClass, id: UInt32) -> NSObject? {
        guard let found = ContextRegistry.shared.context(id) else { return nil }
        return NSObject(found)
    }

    @ObjCClassMethod("allContexts")
    static func allContexts(_ cls: ObjCClass) -> NSObject {
        NSMutableArray.of(ContextRegistry.shared.all().map { NSObject($0) })
    }

    @ObjCMethod("contextId") func contextId() -> UInt32 { id }
    @ObjCMethod("valid") func valid() -> Bool { true }
    @ObjCMethod("options") func options() -> NSObject? { optionsValue }
    @ObjCMethod("layer") func layer() -> CALayer? { rootLayer }

    @ObjCMethod("setLayer:")
    func setLayer(_ layer: CALayer?) {
        let old = rootLayer
        // The layer's own Swift object, whose model the program changes: a new
        // one over the same object would have a model of its own.
        rootLayer = layer.flatMap { ObjCRuntime.retain($0.objcObject) }.map { CALayer.wrap($0) }
        if let old { ObjCRuntime.release(old.objcObject) }
    }

    /// Drops the layer; the context stays, with its id.
    @ObjCMethod("invalidate") func invalidate() { setLayer(nil) }

    @ObjCMethod("colorSpace") func colorSpace() -> UnsafeMutableRawPointer? { space }

    @ObjCMethod("setColorSpace:")
    func setColorSpace(_ space: UnsafeMutableRawPointer?) {
        let old = self.space
        self.space = space.flatMap { ObjCRuntime.retain($0) }
        if let old { ObjCRuntime.release(old) }
    }

    @ObjCMethod("isSecure") func isSecure() -> Bool { secure }
    @ObjCMethod("setSecure:") func setSecure(_ secure: Bool) { self.secure = secure }
    @ObjCMethod("level") func levelValue() -> Float { level }
    @ObjCMethod("setLevel:") func setLevel(_ level: Float) { self.level = level }
    @ObjCMethod("eventMask") func eventMask() -> UInt32 { eventMaskValue }
    @ObjCMethod("setEventMask:") func setEventMask(_ mask: UInt32) { eventMaskValue = mask }
    @ObjCMethod("annotation") func annotation() -> NSObject? { annotationValue }
    @ObjCMethod("setAnnotation:") func setAnnotation(_ annotation: NSObject?) { annotationValue = annotation.flatMap { ObjCRuntime.retain($0.objcObject) }.map { NSObject($0) } }
    @ObjCMethod("payload") func payload() -> NSObject? { payloadValue }
    @ObjCMethod("setPayload:") func setPayload(_ payload: NSObject?) { payloadValue = payload.flatMap { ObjCRuntime.retain($0.objcObject) }.map { NSObject($0) } }
}
