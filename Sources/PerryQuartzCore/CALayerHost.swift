import PerryObjCInterop

// CALayerHost: a layer that shows the layer tree of a CAContext, by its
// context id, as a browser shows the content another process renders.
// It keeps the id and the options it is given; the context's layers are not
// drawn here, as Core Animation's server draws them on a Mac.

@ObjCClass("CALayerHost")
open class CALayerHost: CALayer {
    var hostedContextId: UInt32 = 0
    var inheritsSecurityValue = false
    var preservesFlipValue = false
    var resizesHostedContextValue = false
    var rendersAsynchronouslyValue = false
    var sequesteredValue = false
    var gravity: String?

    @ObjCMethod("init")
    public required init() { super.init() }

    @ObjCMethod("initWithLayer:")
    public required init(layer: CALayer) {
        super.init(layer: layer)
        if let host = layer.as(CALayerHost.self) {
            hostedContextId = host.hostedContextId
            inheritsSecurityValue = host.inheritsSecurityValue
            preservesFlipValue = host.preservesFlipValue
            resizesHostedContextValue = host.resizesHostedContextValue
            rendersAsynchronouslyValue = host.rendersAsynchronouslyValue
            sequesteredValue = host.sequesteredValue
            gravity = host.gravity
        }
    }

    @ObjCMethod("contextId") func contextId() -> UInt32 { hostedContextId }
    @ObjCMethod("setContextId:") func setContextId(_ id: UInt32) { hostedContextId = id }
    @ObjCMethod("inheritsSecurity") func inheritsSecurity() -> Bool { inheritsSecurityValue }
    @ObjCMethod("setInheritsSecurity:") func setInheritsSecurity(_ inherits: Bool) { inheritsSecurityValue = inherits }
    @ObjCMethod("preservesFlip") func preservesFlip() -> Bool { preservesFlipValue }
    @ObjCMethod("setPreservesFlip:") func setPreservesFlip(_ preserves: Bool) { preservesFlipValue = preserves }
    @ObjCMethod("resizesHostedContext") func resizesHostedContext() -> Bool { resizesHostedContextValue }
    @ObjCMethod("setResizesHostedContext:") func setResizesHostedContext(_ resizes: Bool) { resizesHostedContextValue = resizes }
    @ObjCMethod("rendersAsynchronously") func rendersAsynchronously() -> Bool { rendersAsynchronouslyValue }
    @ObjCMethod("setRendersAsynchronously:") func setRendersAsynchronously(_ renders: Bool) { rendersAsynchronouslyValue = renders }
    @ObjCMethod("sequestered") func sequestered() -> Bool { sequesteredValue }
    @ObjCMethod("setSequestered:") func setSequestered(_ sequestered: Bool) { sequesteredValue = sequestered }
    @ObjCMethod("hostedContextGravity") func hostedContextGravity() -> String? { gravity }
    @ObjCMethod("setHostedContextGravity:") func setHostedContextGravity(_ gravity: String?) { self.gravity = gravity }
    @ObjCMethod("hostingToken") func hostingToken() -> NSObject? { nil }
}
