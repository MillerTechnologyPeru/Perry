import PerryObjCInterop

// CATransformLayer: a layer that only holds sublayers, which keep their 3D
// positions in one space. It has no contents of its own.

@ObjCClass("CATransformLayer")
open class CATransformLayer: CALayer {
    @ObjCMethod("init")
    public required init() { super.init() }

    @ObjCMethod("initWithLayer:")
    public required init(layer: CALayer) { super.init(layer: layer) }
}
