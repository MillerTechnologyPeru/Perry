import CPerryGeometry
import Glibc
import PerryObjCInterop

// What SceneKit and SpriteKit take from the app's platform: in an iOS app
// UIKit's views, responders, colours, images, fonts and screen, in a Mac app
// AppKit's. Each is reached through messages both answer where they can,
// and through the platform's own where they differ (an NSImage's CGImage,
// a window's backing scale).

enum Platform {
    /// Whether the program is a Mac app: set as the provider starts.
    static var isMac: Bool { GLHost.isMacApp }

    /// The class a view, a responder, a colour, an image or a font is.
    static var viewClassName: String { registered(isMac ? "NSView" : "UIView") }
    static var responderClassName: String { registered(isMac ? "NSResponder" : "UIResponder") }
    private static var colorClass: ObjCClass? { classNamed(isMac ? "NSColor" : "UIColor") }
    private static var imageClass: ObjCClass? { classNamed(isMac ? "NSImage" : "UIImage") }
    private static var fontClass: ObjCClass? { classNamed(isMac ? "NSFont" : "UIFont") }

    /// The class's name when it is defined, else NSObject's: a framework
    /// missing from the program (UIKit in a Mac app) leaves the classes that
    /// would subclass it unused.
    private static func registered(_ name: String) -> String { ObjCRuntime.registeredClassPair(name) != nil ? name : "NSObject" }

    private static func classNamed(_ name: String) -> ObjCClass? {
        ObjCRuntime.registeredClassPair(name).map { ObjCClass($0.cls) }
    }

    // MARK: Colours

    static func color(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) -> NSObject? {
        colorClass?.object.platformColor(red: red, green: green, blue: blue, alpha: alpha)
    }

    static func color(white: CGFloat, alpha: CGFloat = 1) -> NSObject? { colorClass?.object.platformColor(white: white, alpha: alpha) }

    static func rgb(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ alpha: CGFloat) -> NSObject? {
        color(red: red, green: green, blue: blue, alpha: alpha)
    }

    // MARK: Images

    /// Whether `object` is a UIImage, or an NSImage.
    static func isImage(_ object: NSObject) -> Bool {
        guard let imageClass else { return false }
        return ObjCRuntime.isKind(object.objcObject, of: imageClass.pointer)
    }

    static func image(named name: String) -> NSObject? { imageClass?.object.skImageNamed(name) }

    static func image(contentsOfFile path: String) -> NSObject? {
        guard let imageClass else { return nil }
        if !isMac { return imageClass.object.platformImage(contentsOfFile: path) }
        return owned(imageClass.object.allocated().platformInitialize(contentsOfFile: path))
    }

    /// An image of `cgImage`'s pixels at `scale` to a point.
    static func image(cgImage: CGRef, scale: CGFloat) -> NSObject? {
        guard let imageClass else { return nil }
        if !isMac { return imageClass.object.platformImage(cgImage: cgImage, scale: scale, orientation: 0) }
        let size = CGSize(width: CGFloat(CG.imageGetWidth(cgImage)) / scale, height: CGFloat(CG.imageGetHeight(cgImage)) / scale)
        return owned(imageClass.object.allocated().platformInitialize(cgImage: cgImage, size: size))
    }

    /// An image's CGImage.
    static func cgImage(_ image: NSObject?) -> CGRef? {
        guard let image else { return nil }
        if isMac, image.responds(to: "CGImageForProposedRect:context:hints:") {
            return image.platformCGImage(proposedRect: nil, context: nil, hints: nil)
        }
        return image.responds(to: "CGImage") ? image.skCGImage() : nil
    }

    /// An image's pixels to a point.
    static func scale(_ image: NSObject?) -> CGFloat {
        guard let image else { return 1 }
        if !isMac { return image.responds(to: "scale") ? image.platformScale() : 1 }
        // An NSImage's points are its size; its pixels its picture's.
        let points = image.platformSize().width
        guard points > 0, let picture = cgImage(image) else { return 1 }
        return CGFloat(CG.imageGetWidth(picture)) / points
    }

    /// The object of an -init sent to `alloc`'s result: the wrapper holds a
    /// reference of its own, so alloc's is given up.
    private static func owned(_ object: NSObject?) -> NSObject? {
        if let object { ObjCRuntime.release(object.objcObject) }
        return object
    }

    // MARK: The screen

    /// The main screen's pixels to a point.
    static var screenScale: CGFloat {
        guard let screen = classNamed(isMac ? "NSScreen" : "UIScreen")?.object.platformMainScreen() else { return 1 }
        return isMac ? screen.platformBackingScaleFactor() : screen.platformScale()
    }

    /// A view's pixels to a point: its window's backing scale in a Mac app,
    /// its layer's contents scale in an iOS app.
    static func scale(of view: PlatformView) -> CGFloat {
        if isMac { return view.window()?.platformBackingScaleFactor() ?? screenScale }
        return view.layer()?.contentsScale() ?? screenScale
    }

    // MARK: Text

    /// The font a label is drawn in: the named one, else the system's.
    static func font(named name: String, size: CGFloat) -> NSObject? {
        guard let fontClass else { return nil }
        return fontClass.object.platformFont(name: name, size: size) ?? fontClass.object.platformSystemFont(size: size)
    }

    private static func attributes(font: NSObject?, color: NSObject?) -> NSMutableDictionary {
        let attributes = NSMutableDictionary.empty()
        // NSFontAttributeName and NSForegroundColorAttributeName, on both.
        if let font { attributes.set(font, forKey: "NSFont") }
        if let color { attributes.set(color, forKey: "NSColor") }
        return attributes
    }

    /// The size `text` takes in `font`.
    static func size(of text: String, font: NSObject?) -> CGSize {
        NSObject(objCReturnValue: text.objCReturnValue()).platformSize(attributes: attributes(font: font, color: nil))
    }

    /// Draws `text` with its top left at the origin of `context`, whose y
    /// axis points down.
    static func draw(_ text: String, font: NSObject?, color: NSObject?, in context: CGRef) {
        let string = NSObject(objCReturnValue: text.objCReturnValue()), attributes = attributes(font: font, color: color)
        if isMac {
            guard let contexts = classNamed("NSGraphicsContext"),
                  let graphics = contexts.object.platformGraphicsContext(cgContext: context, flipped: true) else { return }
            contexts.object.platformSaveGraphicsState()
            contexts.object.platformSetCurrentContext(graphics)
            string.platformDraw(at: .zero, attributes: attributes)
            contexts.object.platformRestoreGraphicsState()
            return
        }
        typealias Push = @convention(c) (UnsafeMutableRawPointer?) -> Void
        typealias Pop = @convention(c) () -> Void
        guard let push = GLHost.lookup?(uiKit, "_UIGraphicsPushContext").map({ unsafeBitCast($0, to: Push.self) }),
              let pop = GLHost.lookup?(uiKit, "_UIGraphicsPopContext").map({ unsafeBitCast($0, to: Pop.self) }) else { return }
        push(context)
        string.platformDraw(at: .zero, attributes: attributes)
        pop()
    }

    private static let uiKit = "/System/Library/Frameworks/UIKit.framework/UIKit"
}

// MARK: - Messages

extension NSObject {
    // UIColor's and NSColor's.
    @ObjCMethod("colorWithRed:green:blue:alpha:")
    func platformColor(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) -> NSObject?
    @ObjCMethod("colorWithWhite:alpha:") func platformColor(white: CGFloat, alpha: CGFloat) -> NSObject?

    // UIImage's and NSImage's.
    @ObjCMethod("imageWithContentsOfFile:") func platformImage(contentsOfFile path: String) -> NSObject?
    @ObjCMethod("imageWithCGImage:scale:orientation:")
    func platformImage(cgImage: UnsafeMutableRawPointer?, scale: CGFloat, orientation: Int) -> NSObject?
    @ObjCMethod("initWithContentsOfFile:") func platformInitialize(contentsOfFile path: String) -> NSObject?
    @ObjCMethod("initWithCGImage:size:") func platformInitialize(cgImage: UnsafeMutableRawPointer?, size: CGSize) -> NSObject?
    @ObjCMethod("CGImageForProposedRect:context:hints:")
    func platformCGImage(proposedRect: UnsafeMutableRawPointer?, context: NSObject?, hints: NSObject?) -> UnsafeMutableRawPointer?
    @ObjCMethod("scale") func platformScale() -> CGFloat
    @ObjCMethod("size") func platformSize() -> CGSize

    // UIScreen's and NSScreen's, and an NSWindow's.
    @ObjCMethod("mainScreen") func platformMainScreen() -> NSObject?
    @ObjCMethod("backingScaleFactor") func platformBackingScaleFactor() -> CGFloat

    // UIFont's and NSFont's, and NSString's drawing.
    @ObjCMethod("fontWithName:size:") func platformFont(name: String, size: CGFloat) -> NSObject?
    @ObjCMethod("systemFontOfSize:") func platformSystemFont(size: CGFloat) -> NSObject?
    @ObjCMethod("sizeWithAttributes:") func platformSize(attributes: NSDictionary?) -> CGSize
    @ObjCMethod("drawAtPoint:withAttributes:") func platformDraw(at point: CGPoint, attributes: NSDictionary?)

    // NSGraphicsContext's.
    @ObjCMethod("graphicsContextWithCGContext:flipped:")
    func platformGraphicsContext(cgContext: UnsafeMutableRawPointer?, flipped: Bool) -> NSObject?
    @ObjCMethod("saveGraphicsState") func platformSaveGraphicsState()
    @ObjCMethod("restoreGraphicsState") func platformRestoreGraphicsState()
    @ObjCMethod("setCurrentContext:") func platformSetCurrentContext(_ context: NSObject?)

    // UIResponder's touches, sent so overrides run.
    @ObjCMethod("touchesBegan:withEvent:") func sendTouchesBegan(_ touches: NSObject, with event: NSObject?)
    @ObjCMethod("touchesMoved:withEvent:") func sendTouchesMoved(_ touches: NSObject, with event: NSObject?)
    @ObjCMethod("touchesEnded:withEvent:") func sendTouchesEnded(_ touches: NSObject, with event: NSObject?)
    @ObjCMethod("touchesCancelled:withEvent:") func sendTouchesCancelled(_ touches: NSObject, with event: NSObject?)

    // A UITouch's.
    @ObjCMethod("locationInView:") func platformLocation(in view: NSObject?) -> CGPoint
    @ObjCMethod("previousLocationInView:") func platformPreviousLocation(in view: NSObject?) -> CGPoint

    // An NSEvent's and an NSView's.
    @ObjCMethod("locationInWindow") func platformLocationInWindow() -> CGPoint
    @ObjCMethod("convertPoint:fromView:") func platformConvert(_ point: CGPoint, from view: NSObject?) -> CGPoint
}

// MARK: - Layers and views

@ObjCWrapper("CALayer")
class CALayer: NSObject {
    /// QuartzCore's: shows RGBA rows, bottom first, without an image.
    @ObjCMethod("_perrySetPixels:width:height:opaque:")
    func setPerryPixels(_ pixels: UnsafeRawPointer?, width: Int, height: Int, opaque: Bool)
    @ObjCMethod("setMasksToBounds:") func setMasksToBounds(_ masks: Bool)
    @ObjCMethod("setBackgroundColor:") func setBackgroundColor(_ color: UnsafeMutableRawPointer?)
    @ObjCMethod("contentsScale") func contentsScale() -> CGFloat
    @ObjCMethod("backgroundColor") func backgroundColor() -> UnsafeMutableRawPointer?
}

/// A UIView in an iOS app, an NSView in a Mac app: the messages both answer,
/// which SceneKit's and SpriteKit's views send themselves, and AppKit's
/// -setWantsLayer:.
@ObjCWrapper("UIView")
open class PlatformView: NSObject {
    @ObjCMethod("bounds") func bounds() -> CGRect
    @ObjCMethod("setFrame:") func setFrame(_ frame: CGRect)
    @ObjCMethod("layer") func layer() -> CALayer?
    @ObjCMethod("addSubview:") func addSubview(_ view: NSObject)
    @ObjCMethod("removeFromSuperview") func removeFromSuperview()
    @ObjCMethod("window") func window() -> NSObject?
    @ObjCMethod("setWantsLayer:") func setWantsLayer(_ wants: Bool)
    /// A UIView's, or a Mac app's SCNView's: a UIColor or NSColor.
    @ObjCMethod("backgroundColor") func sendBackgroundColor() -> NSObject?

    /// Sets the view up as SceneKit's and SpriteKit's are: its drawing
    /// clipped to it, on black until the scene's first frame.
    func configureForScene() {
        if Platform.isMac { setWantsLayer(true) }
        guard let layer = layer() else { return }
        layer.setMasksToBounds(true)
        layer.setBackgroundColor(SKSupport.blackColor)
    }

    /// The view's layer, which frames are shown in.
    var sceneLayer: CALayer? { layer() }

    /// The view's pixels to a point.
    var sceneScale: CGFloat { Platform.scale(of: self) }

    /// The view's background as a CGColor: its colour's, else its layer's.
    var sceneBackgroundColor: CGRef? {
        if responds(to: "backgroundColor"), let color = sendBackgroundColor(), color.responds(to: "CGColor") { return color.skCGColor() }
        return layer()?.backgroundColor()
    }
}
