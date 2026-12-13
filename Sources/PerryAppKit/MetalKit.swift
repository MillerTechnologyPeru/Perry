import CPerryGeometry
import Glibc
import PerryObjCInterop

// MetalKit's view in a Mac app: MTKView, an NSView whose backing layer is
// QuartzCore's CAMetalLayer. Each frame it hands its delegate
// (-drawInMTKView:, or a subclass's -drawRect:) the layer's next drawable
// and a render pass descriptor over it, with a depth and stencil texture of
// its own when asked for one; the app renders and presents the drawable
// itself, and the window shows what the layer was last given. Frames come
// from a display link at the preferred rate while the view is in a window
// and not paused, or, with enableSetNeedsDisplay, when it is marked as
// needing display. Its drawable is its bounds in the window's backing
// pixels. An iOS app's MTKView is UIKit's, a UIView; in a Mac app UIKit's
// goes by a name of its own, and the loader binds MetalKit's views here.

/// MTLClearColor: four doubles, red, green, blue and alpha.
typealias MTKClearColor = PerryClearColor

extension PerryClearColor: ObjCScalar {
    public static var objCTypeEncoding: String { "{MTLClearColor=dddd}" }
}

/// MTLPixelFormat's colour, depth and stencil formats MetalKit's view uses.
enum MetalPixelFormats {
    static let bgra8Unorm: UInt = 80
    static let depth32Float: UInt = 252
    static let stencil8: UInt = 253
    static let depth24UnormStencil8: UInt = 255
    static let depth32FloatStencil8: UInt = 260
    static let x32Stencil8: UInt = 261

    static func hasDepth(_ format: UInt) -> Bool {
        format == 250 || format == depth32Float || format == depth24UnormStencil8 || format == depth32FloatStencil8
    }

    static func hasStencil(_ format: UInt) -> Bool {
        format == stencil8 || format == depth24UnormStencil8 || format == depth32FloatStencil8 || format == x32Stencil8
    }
}

@ObjCClass("MTKView")
open class MTKView: NSView {
    var delegateObject: UnsafeMutableRawPointer?
    var depthStencilFormat: UInt = 0
    var depthStencilMode: UInt = 2              // MTLStorageModePrivate
    var depthStencilUsage: UInt = 4             // MTLTextureUsageRenderTarget
    var samples = 1
    var clear = MTKClearColor(red: 0, green: 0, blue: 0, alpha: 1)
    var clearDepthValue = 1.0
    var clearStencilValue: UInt32 = 0
    var framesPerSecond = 60
    var paused = false
    var drawsOnDemand = false
    var resizesDrawable = true
    var withTransaction = false
    /// The size the delegate was last told of.
    var reportedSize = CGSize(width: 0, height: 0)
    /// This frame's drawable and pass descriptor, made when first asked for.
    var frameDrawable: NSObject?
    var passDescriptor: NSObject?
    /// The depth and stencil texture, and the size and format it was made for.
    var depthStencil: NSObject?
    var depthStencilKey: (width: UInt, height: UInt, format: UInt) = (0, 0, 0)
    /// The display link frames come from, while they come.
    var displayLink: NSObject?
    /// Whether a frame drawn on demand is waiting for the main queue.
    var drawPending = false

    public required init() {
        super.init()
        configure()
    }

    @ObjCMethod("initWithFrame:")
    public required init(frame: CGRect) {
        super.init(frame: frame)
        configure()
    }

    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) {
        super.init(coder: coder)
        configure()
    }

    @ObjCMethod("initWithFrame:device:")
    public required init(frame: CGRect, device: NSObject?) {
        super.init(frame: frame)
        configure()
        setDevice(device)
    }

    deinit { stopFrames() }

    /// Backed by its Metal layer from the start, with MetalKit's defaults:
    /// BGRA8, framebuffer only.
    private func configure() {
        wantsLayer = true
        ensureLayer()
        metalLayer?.mtkSetPixelFormat(MetalPixelFormats.bgra8Unorm)
        metalLayer?.mtkSetFramebufferOnly(true)
    }

    @ObjCMethod("makeBackingLayer")
    override func makeBackingLayer() -> NSObject { NSObject(objCReturnValue: ObjCClass(named: "CAMetalLayer").object.mtkLayer()) }

    var metalLayer: NSObject? { layer }

    /// Its frames are the delegate's Metal drawing, never the layer's
    /// bitmap: the view isn't its layer's delegate, even when a subclass has
    /// a -drawRect:.
    override var draws: Bool { false }

    @ObjCMethod("isOpaque") func isOpaqueView() -> Bool { true }

    // MARK: Properties

    @ObjCMethod("delegate") func delegate() -> NSObject? { delegateObject.map { NSObject($0) } }
    @ObjCMethod("setDelegate:") func setDelegate(_ delegate: NSObject?) { delegateObject = delegate?.objcObject }
    @ObjCMethod("device") func device() -> NSObject? { metalLayer?.mtkDevice() }
    @ObjCMethod("setDevice:") func setDevice(_ device: NSObject?) { metalLayer?.mtkSetDevice(device) }
    @ObjCMethod("preferredDevice") func preferredDevice() -> NSObject? { metalLayer?.mtkDevice() }
    @ObjCMethod("colorPixelFormat") func colorPixelFormat() -> UInt { metalLayer?.mtkPixelFormat() ?? 0 }
    @ObjCMethod("setColorPixelFormat:") func setColorPixelFormat(_ format: UInt) { metalLayer?.mtkSetPixelFormat(format) }
    @ObjCMethod("framebufferOnly") func framebufferOnly() -> Bool { metalLayer?.mtkFramebufferOnly() ?? true }
    @ObjCMethod("setFramebufferOnly:") func setFramebufferOnly(_ only: Bool) { metalLayer?.mtkSetFramebufferOnly(only) }
    @ObjCMethod("colorspace") func colorspace() -> UnsafeMutableRawPointer? { metalLayer?.mtkColorspace() }
    @ObjCMethod("setColorspace:") func setColorspace(_ space: UnsafeMutableRawPointer?) { metalLayer?.mtkSetColorspace(space) }
    @ObjCMethod("depthStencilPixelFormat") func depthStencilPixelFormat() -> UInt { depthStencilFormat }
    @ObjCMethod("setDepthStencilPixelFormat:") func setDepthStencilPixelFormat(_ format: UInt) { depthStencilFormat = format }
    @ObjCMethod("depthStencilStorageMode") func depthStencilStorageMode() -> UInt { depthStencilMode }
    @ObjCMethod("setDepthStencilStorageMode:") func setDepthStencilStorageMode(_ mode: UInt) { depthStencilMode = mode }
    @ObjCMethod("depthStencilAttachmentTextureUsage") func depthStencilAttachmentTextureUsage() -> UInt { depthStencilUsage }
    @ObjCMethod("setDepthStencilAttachmentTextureUsage:") func setDepthStencilAttachmentTextureUsage(_ usage: UInt) {
        depthStencilUsage = usage
    }
    @ObjCMethod("sampleCount") func sampleCount() -> Int { samples }
    @ObjCMethod("setSampleCount:") func setSampleCount(_ count: Int) { samples = max(count, 1) }
    @ObjCMethod("clearColor") func clearColor() -> MTKClearColor { clear }
    @ObjCMethod("setClearColor:") func setClearColor(_ color: MTKClearColor) { clear = color }
    @ObjCMethod("clearDepth") func clearDepth() -> Double { clearDepthValue }
    @ObjCMethod("setClearDepth:") func setClearDepth(_ depth: Double) { clearDepthValue = depth }
    @ObjCMethod("clearStencil") func clearStencil() -> UInt32 { clearStencilValue }
    @ObjCMethod("setClearStencil:") func setClearStencil(_ stencil: UInt32) { clearStencilValue = stencil }
    @ObjCMethod("presentsWithTransaction") func presentsWithTransaction() -> Bool { withTransaction }
    @ObjCMethod("setPresentsWithTransaction:") func setPresentsWithTransaction(_ presents: Bool) { withTransaction = presents }
    @ObjCMethod("autoResizeDrawable") func autoResizeDrawable() -> Bool { resizesDrawable }
    @ObjCMethod("setAutoResizeDrawable:") func setAutoResizeDrawable(_ resize: Bool) { resizesDrawable = resize }
    @ObjCMethod("preferredDrawableSize") func preferredDrawableSize() -> CGSize { boundsInPixels }
    @ObjCMethod("depthStencilTexture") func depthStencilTexture() -> NSObject? { depthStencil }
    @ObjCMethod("multisampleColorTexture") func multisampleColorTexture() -> NSObject? { nil }

    @ObjCMethod("drawableSize") func drawableSize() -> CGSize { metalLayer?.mtkDrawableSize() ?? .zero }

    @ObjCMethod("setDrawableSize:")
    func setDrawableSize(_ size: CGSize) {
        metalLayer?.mtkSetDrawableSize(size)
        reportSize(size)
    }

    @ObjCMethod("preferredFramesPerSecond") func preferredFramesPerSecond() -> Int { framesPerSecond }
    @ObjCMethod("setPreferredFramesPerSecond:") func setPreferredFramesPerSecond(_ rate: Int) {
        framesPerSecond = rate
        displayLink?.mtkSetPreferredFramesPerSecond(min(max(rate, 1), 60))
    }

    @ObjCMethod("isPaused") func isPaused() -> Bool { paused }
    @ObjCMethod("setPaused:") func setPaused(_ paused: Bool) { self.paused = paused; updateFrames() }
    @ObjCMethod("enableSetNeedsDisplay") func enableSetNeedsDisplay() -> Bool { drawsOnDemand }
    @ObjCMethod("setEnableSetNeedsDisplay:") func setEnableSetNeedsDisplay(_ enable: Bool) {
        drawsOnDemand = enable
        updateFrames()
    }

    // MARK: Frames

    /// Frames at the preferred rate (at most 60) while in a window and
    /// neither paused nor drawn on demand.
    private func updateFrames() {
        let timed = window != nil && !paused && !drawsOnDemand
        guard timed != (displayLink != nil) else { return }
        guard timed else {
            stopFrames()
            return
        }
        guard let link = ObjCClass(named: "CADisplayLink").object.mtkDisplayLink(target: self, selector: ObjCSelector("_perryMTKViewFrame:"))
        else { return }
        link.mtkSetPreferredFramesPerSecond(min(max(framesPerSecond, 1), 60))
        // NSRunLoopCommonModes: frames go on while a menu tracks or the
        // window resizes.
        link.mtkAdd(to: ObjCClass(named: "NSRunLoop").object.mtkMainRunLoop(), forMode: "kCFRunLoopCommonModes")
        displayLink = link
    }

    /// The display link goes, and with it its hold on the view.
    private func stopFrames() {
        displayLink?.mtkInvalidate()
        displayLink = nil
    }

    @ObjCMethod("_perryMTKViewFrame:") func displayLinkFired(_ link: NSObject?) { draw() }

    override func didMoveToWindowTree() {
        super.didMoveToWindowTree()
        resizeDrawable()
        updateFrames()
    }

    @ObjCMethod("setFrameSize:")
    override func setFrameSize(_ size: CGSize) {
        super.setFrameSize(size)
        resizeDrawable()
    }

    @ObjCMethod("viewDidChangeBackingProperties")
    override func viewDidChangeBackingProperties() { resizeDrawable() }

    /// The view's bounds in its window's backing pixels.
    var boundsInPixels: CGSize {
        let size = Backing.scale(bounds.size, by: backingScale)
        return CGSize(width: size.width.rounded(), height: size.height.rounded())
    }

    /// Tells the delegate of a new drawable size.
    private func reportSize(_ size: CGSize) {
        guard size != reportedSize else { return }
        reportedSize = size
        if let delegate = delegate(), delegate.responds(to: "mtkView:drawableSizeWillChange:") {
            delegate.sendMTKView(self, drawableSizeWillChange: size)
        }
    }

    private func resizeDrawable() {
        guard resizesDrawable else { return }
        let size = boundsInPixels
        guard size.width >= 1, size.height >= 1 else { return }
        if let layer = metalLayer {
            if layer.mtkDrawableSize() != size { layer.mtkSetDrawableSize(size) }
            // The layer's pixels cover the view at the window's scale.
            CALayer(objcObject: layer.objcObject, ownership: .retain).setContentsScale(backingScale)
        }
        reportSize(size)
    }

    /// Draws a frame now, through the delegate or a subclass's -drawRect:,
    /// then lets go of the frame's drawable and pass descriptor.
    @ObjCMethod("draw")
    func draw() {
        resizeDrawable()
        if let delegate = delegate(), delegate.responds(to: "drawInMTKView:") {
            delegate.sendDrawInMTKView(self)
        } else if Methods.overrides(objcObject, "drawRect:", of: MTKView.objCClass.pointer) {
            typealias F = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, CGRect) -> Void
            unsafeBitCast(ObjCRuntime.msgSend, to: F.self)(objcObject, ObjCRuntime.selector("drawRect:"), bounds)
        }
        frameDrawable = nil
        passDescriptor = nil
    }

    /// Drawn on demand: a frame once the main queue next runs.
    @ObjCMethod("setNeedsDisplay:")
    override func setNeedsDisplay(_ needs: Bool) {
        super.setNeedsDisplay(needs)
        guard needs, drawsOnDemand, !drawPending else { return }
        drawPending = true
        let object = objcObject
        _ = ObjCRuntime.retain(object)
        Dispatch.onMain {
            let view = NSView.wrap(object)
            ObjCRuntime.release(object)
            guard let view = view as? MTKView else { return }
            view.drawPending = false
            view.draw()
        }
    }

    @ObjCMethod("releaseDrawables")
    func releaseDrawables() {
        frameDrawable = nil
        passDescriptor = nil
        depthStencil = nil
        depthStencilKey = (0, 0, 0)
    }

    // MARK: Drawables

    /// The layer's next drawable, the same one for the rest of the frame.
    @ObjCMethod("currentDrawable")
    func currentDrawable() -> NSObject? {
        if let frameDrawable { return frameDrawable }
        let drawable = metalLayer?.mtkNextDrawable()
        frameDrawable = drawable
        return drawable
    }

    /// A pass that clears the current drawable's texture to the clear colour
    /// and keeps it, with the depth and stencil texture cleared and not
    /// kept.
    @ObjCMethod("currentRenderPassDescriptor")
    func currentRenderPassDescriptor() -> NSObject? {
        if let passDescriptor { return passDescriptor }
        guard let texture = currentDrawable()?.mtkTexture() else { return nil }
        let descriptor = NSObject(objCReturnValue: ObjCClass(named: "MTLRenderPassDescriptor").object.mtkRenderPassDescriptor())
        let color = descriptor.mtkColorAttachments().mtkObject(atIndexedSubscript: 0)
        color.mtkSetTexture(texture)
        color.mtkSetLoadAction(2)       // MTLLoadActionClear
        color.mtkSetStoreAction(1)      // MTLStoreActionStore
        color.mtkSetClearColor(clear)
        let format = depthStencilFormat
        if format != 0, let depthStencil = depthStencilTexture(width: texture.mtkWidth(), height: texture.mtkHeight(), format: format) {
            if MetalPixelFormats.hasDepth(format) {
                let depth = descriptor.mtkDepthAttachment()
                depth.mtkSetTexture(depthStencil)
                depth.mtkSetLoadAction(2)
                depth.mtkSetStoreAction(0)  // MTLStoreActionDontCare
                depth.mtkSetClearDepth(clearDepthValue)
            }
            if MetalPixelFormats.hasStencil(format) {
                let stencil = descriptor.mtkStencilAttachment()
                stencil.mtkSetTexture(depthStencil)
                stencil.mtkSetLoadAction(2)
                stencil.mtkSetStoreAction(0)
                stencil.mtkSetClearStencil(clearStencilValue)
            }
        }
        passDescriptor = descriptor
        return descriptor
    }

    /// The depth and stencil texture, made again when the size or format
    /// changes.
    private func depthStencilTexture(width: UInt, height: UInt, format: UInt) -> NSObject? {
        if let depthStencil, depthStencilKey == (width, height, format) { return depthStencil }
        guard let device = device() else { return nil }
        let descriptor = NSObject(objCReturnValue: ObjCClass(named: "MTLTextureDescriptor").object
            .mtkTexture2DDescriptor(pixelFormat: format, width: width, height: height, mipmapped: false))
        descriptor.mtkSetUsage(depthStencilUsage)
        descriptor.mtkSetStorageMode(depthStencilMode)
        let texture = device.mtkNewTexture(descriptor: descriptor)
        depthStencil = texture
        depthStencilKey = (width, height, format)
        return texture
    }
}

// MARK: - Messages

extension NSObject {
    @ObjCMethod("drawInMTKView:") func sendDrawInMTKView(_ view: MTKView)
    @ObjCMethod("mtkView:drawableSizeWillChange:") func sendMTKView(_ view: MTKView, drawableSizeWillChange size: CGSize)

    // CAMetalLayer.
    @ObjCMethod("layer") func mtkLayer() -> UnsafeMutableRawPointer?
    @ObjCMethod("device") func mtkDevice() -> NSObject?
    @ObjCMethod("setDevice:") func mtkSetDevice(_ device: NSObject?)
    @ObjCMethod("pixelFormat") func mtkPixelFormat() -> UInt
    @ObjCMethod("setPixelFormat:") func mtkSetPixelFormat(_ format: UInt)
    @ObjCMethod("framebufferOnly") func mtkFramebufferOnly() -> Bool
    @ObjCMethod("setFramebufferOnly:") func mtkSetFramebufferOnly(_ only: Bool)
    @ObjCMethod("colorspace") func mtkColorspace() -> UnsafeMutableRawPointer?
    @ObjCMethod("setColorspace:") func mtkSetColorspace(_ space: UnsafeMutableRawPointer?)
    @ObjCMethod("drawableSize") func mtkDrawableSize() -> CGSize
    @ObjCMethod("setDrawableSize:") func mtkSetDrawableSize(_ size: CGSize)
    @ObjCMethod("nextDrawable") func mtkNextDrawable() -> NSObject?

    // CADisplayLink and NSRunLoop.
    @ObjCMethod("displayLinkWithTarget:selector:") func mtkDisplayLink(target: NSObject, selector: ObjCSelector) -> NSObject?
    @ObjCMethod("setPreferredFramesPerSecond:") func mtkSetPreferredFramesPerSecond(_ rate: Int)
    @ObjCMethod("addToRunLoop:forMode:") func mtkAdd(to runLoop: NSObject?, forMode mode: String)
    @ObjCMethod("invalidate") func mtkInvalidate()
    @ObjCMethod("mainRunLoop") func mtkMainRunLoop() -> NSObject?

    // CAMetalDrawable and MTLTexture.
    @ObjCMethod("texture") func mtkTexture() -> NSObject?
    @ObjCMethod("width") func mtkWidth() -> UInt
    @ObjCMethod("height") func mtkHeight() -> UInt

    // Descriptors.
    @ObjCMethod("renderPassDescriptor") func mtkRenderPassDescriptor() -> UnsafeMutableRawPointer?
    @ObjCMethod("texture2DDescriptorWithPixelFormat:width:height:mipmapped:")
    func mtkTexture2DDescriptor(pixelFormat: UInt, width: UInt, height: UInt, mipmapped: Bool) -> UnsafeMutableRawPointer?
    @ObjCMethod("colorAttachments") func mtkColorAttachments() -> NSObject
    @ObjCMethod("objectAtIndexedSubscript:") func mtkObject(atIndexedSubscript index: UInt) -> NSObject
    @ObjCMethod("depthAttachment") func mtkDepthAttachment() -> NSObject
    @ObjCMethod("stencilAttachment") func mtkStencilAttachment() -> NSObject
    @ObjCMethod("setTexture:") func mtkSetTexture(_ texture: NSObject?)
    @ObjCMethod("setLoadAction:") func mtkSetLoadAction(_ action: UInt)
    @ObjCMethod("setStoreAction:") func mtkSetStoreAction(_ action: UInt)
    @ObjCMethod("setClearColor:") func mtkSetClearColor(_ color: MTKClearColor)
    @ObjCMethod("setClearDepth:") func mtkSetClearDepth(_ depth: Double)
    @ObjCMethod("setClearStencil:") func mtkSetClearStencil(_ stencil: UInt32)
    @ObjCMethod("setUsage:") func mtkSetUsage(_ usage: UInt)
    @ObjCMethod("setStorageMode:") func mtkSetStorageMode(_ mode: UInt)
    @ObjCMethod("newTextureWithDescriptor:") func mtkNewTexture(descriptor: NSObject) -> NSObject?
}
