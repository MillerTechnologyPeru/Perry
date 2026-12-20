import PerryObjCInterop

@ObjCClass("CARemoteLayerClient")
open class CARemoteLayerClient: NSObject {
    private var identifier: UInt32 = 0
    var root: CALayer?

    @ObjCMethod("init") public required override init() { super.init() }

    @ObjCMethod("initWithServerPort:")
    public required init(serverPort: UInt32) {
        super.init()
        identifier = ContextRegistry.remote.register(objcObject)
    }

    deinit { ContextRegistry.remote.remove(identifier) }

    @ObjCMethod("clientId") func clientId() -> UInt32 { identifier }
    @ObjCMethod("layer") func layer() -> CALayer? { root }
    @ObjCMethod("setLayer:") func setLayer(_ layer: CALayer?) { root = layer }

    @ObjCMethod("invalidate") func invalidate() {
        ContextRegistry.remote.remove(identifier)
        root = nil
    }
}

@ObjCClass("CARemoteLayerServer")
open class CARemoteLayerServer: NSObject {
    @ObjCMethod("init") public required override init() { super.init() }
    nonisolated(unsafe) private static var shared: NSObject?

    @ObjCClassMethod("sharedServer")
    static func sharedServer(_ cls: ObjCClass) -> NSObject {
        if let shared { return shared }
        let server = cls.object.allocated().initialized()
        shared = server
        return server
    }

    /// Cross-process transport is not installed by this provider.
    @ObjCMethod("serverPort") func serverPort() -> UInt32 { 0 }
}
