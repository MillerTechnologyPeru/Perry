import CPerryGeometry
import PerryObjCInterop

@ObjCConstants
enum ScrollLayerModes {
    static let kCAScrollNone = "none"
    static let kCAScrollVertically = "vert"
    static let kCAScrollHorizontally = "horiz"
    static let kCAScrollBoth = "both"
}

@ObjCClass("CAScrollLayer")
open class CAScrollLayer: CALayer {
    private var mode = ScrollLayerModes.kCAScrollBoth

    @ObjCMethod("init")
    public required init() {
        super.init()
        state.masksToBounds = true
    }

    @ObjCMethod("initWithLayer:")
    public required init(layer: CALayer) {
        super.init(layer: layer)
        if let scrollLayer = layer.as(CAScrollLayer.self) {
            mode = scrollLayer.mode
        }
    }

    @ObjCMethod("scrollMode") func scrollMode() -> String { mode }
    @ObjCMethod("setScrollMode:") func setScrollMode(_ mode: String) { self.mode = mode }

    @ObjCMethod("scrollToPoint:")
    func scroll(to point: CGPoint) {
        var bounds = state.bounds
        if mode == ScrollLayerModes.kCAScrollBoth || mode == ScrollLayerModes.kCAScrollHorizontally {
            bounds.origin.x = point.x
        }
        if mode == ScrollLayerModes.kCAScrollBoth || mode == ScrollLayerModes.kCAScrollVertically {
            bounds.origin.y = point.y
        }
        if bounds != state.bounds { sendSetBounds(bounds) }
    }

    @ObjCMethod("scrollToRect:")
    func scroll(to rect: CGRect) {
        let bounds = state.bounds
        func origin(_ minimum: CGFloat, _ maximum: CGFloat, _ current: CGFloat, _ length: CGFloat) -> CGFloat {
            if minimum < current { return minimum }
            if maximum > current + length { return min(minimum, maximum - length) }
            return current
        }
        scroll(to: CGPoint(x: origin(rect.minX, rect.maxX, bounds.minX, bounds.width),
                           y: origin(rect.minY, rect.maxY, bounds.minY, bounds.height)))
    }
}
