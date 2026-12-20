import CPerryGeometry
import PerryObjCInterop
import QuartzCorePrivate

@ObjCClass("CARenderer")
open class CARenderer: NSObject {
    private let frameState = RendererFrameState<CGFloat>()
    private var root: CALayer?
    private var destination: NSObject?

    @ObjCMethod("init") public required override init() { super.init() }

    @ObjCClassMethod("rendererWithCGLContext:options:")
    static func renderer(_ cls: ObjCClass, context: UnsafeMutableRawPointer?, options: NSObject?) -> CARenderer {
        cls.object.allocated().initialized().unsafeCast(to: CARenderer.self)
    }

    @ObjCClassMethod("rendererWithMTLTexture:options:")
    static func renderer(_ cls: ObjCClass, texture: NSObject?, options: NSObject?) -> CARenderer {
        let renderer = cls.object.allocated().initialized().unsafeCast(to: CARenderer.self)
        renderer.destination = texture
        return renderer
    }

    @ObjCMethod("layer") func layer() -> CALayer? { root }
    @ObjCMethod("setLayer:") func setLayer(_ layer: CALayer?) { root = layer }

    @ObjCMethod("bounds") func bounds() -> CGRect {
        let r = frameState.bounds
        return CGRect(origin: CGPoint(x: r.x, y: r.y), size: CGSize(width: r.width, height: r.height))
    }

    @ObjCMethod("setBounds:") func setBounds(_ r: CGRect) {
        frameState.bounds = .init(x: r.origin.x, y: r.origin.y, width: r.size.width, height: r.size.height)
    }

    @ObjCMethod("beginFrameAtTime:timeStamp:")
    func beginFrame(time: Double, timestamp: UnsafeMutableRawPointer?) { frameState.begin() }

    @ObjCMethod("updateBounds") func updateBounds() -> CGRect {
        guard let r = frameState.update else {
            return CGRect(origin: CGPoint(x: .infinity, y: .infinity), size: CGSize(width: 0, height: 0))
        }
        return CGRect(origin: CGPoint(x: r.x, y: r.y), size: CGSize(width: r.width, height: r.height))
    }

    @ObjCMethod("addUpdateRect:") func addUpdate(_ r: CGRect) {
        guard !r.origin.x.isInfinite, !r.origin.y.isInfinite else { return }
        frameState.add(.init(x: r.origin.x, y: r.origin.y, width: r.size.width, height: r.size.height))
    }

    /// The platform compositor owns presentation; direct Metal target rendering is unavailable.
    @ObjCMethod("render") func render() {}
    @ObjCMethod("nextFrameTime") func nextFrameTime() -> Double { .infinity }
    @ObjCMethod("endFrame") func endFrame() { frameState.end() }
    @ObjCMethod("setDestination:") func setDestination(_ texture: NSObject?) {
        destination = texture
        frameState.changedDestination()
    }
}

@ObjCConstants
enum RendererOptions {
    static let kCARendererColorSpace = "kCARendererColorSpace"
    static let kCARendererMetalCommandQueue = "kCARendererMetalCommandQueue"
}
