import CPerryGeometry
import Glibc
import PerryObjCInterop

// CATextLayer: a string drawn in the layer's bounds, on one line, from its
// top. The string is an NSString, in the layer's font, size and color, or
// an NSAttributedString in its own; it's aligned to the left, right or
// center (natural and justified are the left), and what doesn't fit is cut
// off at the bounds. Text is drawn
// through Perry's CoreText, found when the layer first draws.

/// CoreText's and CoreGraphics' text functions, from their providers.
enum TextLayerText {
    typealias CreateLine = @convention(c) (UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?
    typealias LineBounds = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutablePointer<CGFloat>?,
                                           UnsafeMutablePointer<CGFloat>?, UnsafeMutablePointer<CGFloat>?) -> Double
    typealias DrawLine = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void
    typealias SetTextPosition = @convention(c) (UnsafeMutableRawPointer?, CGFloat, CGFloat) -> Void
    typealias SetTextMatrix = @convention(c) (UnsafeMutableRawPointer?, CGAffineTransform) -> Void

    nonisolated(unsafe) static var lookup: ((String, String) -> UnsafeMutableRawPointer?)?

    private static let coreText = "/System/Library/Frameworks/CoreText.framework/Versions/A/CoreText"
    private static let coreGraphics = "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics"

    struct Functions {
        var createLine: CreateLine
        var lineBounds: LineBounds
        var drawLine: DrawLine
        var setTextPosition: SetTextPosition
        var setTextMatrix: SetTextMatrix
    }

    /// The functions, or nil when a provider lacks one.
    nonisolated(unsafe) static let functions: Functions? = {
        guard let lookup else { return nil }
        // A @DarwinC function's native export when it has one.
        func bind<T>(_ library: String, _ name: String, as type: T.Type) -> T? {
            (lookup(library, "perry_native_" + name) ?? lookup(library, "_" + name)).map { unsafeBitCast($0, to: type) }
        }
        guard let createLine = bind(coreText, "CTLineCreateWithAttributedString", as: CreateLine.self),
              let lineBounds = bind(coreText, "CTLineGetTypographicBounds", as: LineBounds.self),
              let drawLine = bind(coreText, "CTLineDraw", as: DrawLine.self),
              let setTextPosition = bind(coreGraphics, "CGContextSetTextPosition", as: SetTextPosition.self),
              let setTextMatrix = bind(coreGraphics, "CGContextSetTextMatrix", as: SetTextMatrix.self)
        else { return nil }
        return Functions(createLine: createLine, lineBounds: lineBounds, drawLine: drawLine,
                         setTextPosition: setTextPosition, setTextMatrix: setTextMatrix)
    }()
}

extension NSObject {
    @ObjCMethod("fontName") func textLayerFontName() -> UnsafeMutableRawPointer?
    @ObjCMethod("fontWithName:size:") func textLayerFont(name: UnsafeMutableRawPointer?, size: CGFloat) -> UnsafeMutableRawPointer?
    @ObjCMethod("alloc") func textLayerAlloc() -> UnsafeMutableRawPointer?
    @ObjCMethod("initWithString:attributes:")
    func textLayerInit(string: UnsafeMutableRawPointer?, attributes: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?
    @ObjCMethod("dictionaryWithObjects:forKeys:count:")
    func textLayerDictionary(objects: UnsafeMutableRawPointer?, keys: UnsafeMutableRawPointer?, count: UInt) -> UnsafeMutableRawPointer?
    @ObjCMethod("string") func textLayerString() -> UnsafeMutableRawPointer?
}

@ObjCClass("CATextLayer")
open class CATextLayer: CALayer {
    private var string: UnsafeMutableRawPointer?
    private var font: UnsafeMutableRawPointer?
    private var fontSize: CGFloat = 36
    private var foregroundColor: UnsafeMutableRawPointer? = CG.colorCreateGenericGray(1, 1)
    private var alignmentMode = "natural"
    private var truncationMode = "none"
    private var isWrapped = false

    deinit {
        for object in [string, font] { ObjCRuntime.release(object) }
        if let foregroundColor { CG.release(foregroundColor) }
    }

    private func setObject(_ slot: inout UnsafeMutableRawPointer?, _ value: UnsafeMutableRawPointer?) {
        let old = slot
        slot = ObjCRuntime.retain(value)
        ObjCRuntime.release(old)
        setNeedsDisplayForText()
    }

    private func setNeedsDisplayForText() { state.needsDisplay = true }

    @ObjCMethod("string") func stringValue() -> UnsafeMutableRawPointer? { string }
    @ObjCMethod("setString:") func setString(_ value: UnsafeMutableRawPointer?) { changed { setObject(&string, value) } }
    @ObjCMethod("font") func fontValue() -> UnsafeMutableRawPointer? { font }
    @ObjCMethod("setFont:") func setFont(_ value: UnsafeMutableRawPointer?) { changed { setObject(&font, value) } }
    @ObjCMethod("fontSize") func fontSizeValue() -> CGFloat { fontSize }
    @ObjCMethod("setFontSize:") func setFontSize(_ size: CGFloat) { change("fontSize") { fontSize = size; setNeedsDisplayForText() } }
    @ObjCMethod("foregroundColor", types: "^{CGColor=}16@0:8") func foregroundColorValue() -> UnsafeMutableRawPointer? { foregroundColor }
    @ObjCMethod("setForegroundColor:", types: "v24@0:8^{CGColor=}16")
    func setForegroundColor(_ color: UnsafeMutableRawPointer?) {
        change("foregroundColor") {
            LayerState.setColor(&foregroundColor, color)
            setNeedsDisplayForText()
        }
    }
    @ObjCMethod("alignmentMode") func alignmentModeValue() -> String { alignmentMode }
    @ObjCMethod("setAlignmentMode:") func setAlignmentMode(_ mode: String) { changed { alignmentMode = mode; setNeedsDisplayForText() } }
    @ObjCMethod("truncationMode") func truncationModeValue() -> String { truncationMode }
    @ObjCMethod("setTruncationMode:") func setTruncationMode(_ mode: String) { changed { truncationMode = mode; setNeedsDisplayForText() } }
    @ObjCMethod("isWrapped") func wrapped() -> Bool { isWrapped }
    @ObjCMethod("setWrapped:") func setWrapped(_ wrapped: Bool) { changed { isWrapped = wrapped; setNeedsDisplayForText() } }

    /// The string as an attributed string (+1): its own, or the plain
    /// string in the layer's font, size and color.
    private func attributedString() -> UnsafeMutableRawPointer? {
        guard let string else { return nil }
        let object = NSObject(string)
        if object.responds(to: "attributesAtIndex:effectiveRange:") { return ObjCRuntime.retain(string) }
        let fontClass = NSObject(ObjCRuntime.classObject("NSFont"))
        var name = font.flatMap { font -> UnsafeMutableRawPointer? in
            let object = NSObject(font)
            // An NSFont, or a font's name.
            return object.responds(to: "fontName") ? object.textLayerFontName() : font
        }
        if name == nil { name = "Helvetica".objCArgument() }
        var keys: [UnsafeMutableRawPointer?] = []
        var values: [UnsafeMutableRawPointer?] = []
        if let made = fontClass.textLayerFont(name: name, size: fontSize) ?? fontClass.textLayerFont(name: "Helvetica".objCArgument(), size: fontSize) {
            keys.append("NSFont".objCArgument())
            values.append(made)
        }
        if let foregroundColor {
            keys.append("CTForegroundColor".objCArgument())
            values.append(foregroundColor)
        }
        let attributes = values.withUnsafeMutableBufferPointer { objects in
            keys.withUnsafeMutableBufferPointer { keys in
                NSObject(ObjCRuntime.classObject("NSDictionary")).textLayerDictionary(
                    objects: UnsafeMutableRawPointer(objects.baseAddress), keys: UnsafeMutableRawPointer(keys.baseAddress),
                    count: UInt(keys.count))
            }
        }
        let attributedClass = NSObject(ObjCRuntime.classObject("NSAttributedString"))
        guard let allocated = attributedClass.textLayerAlloc() else { return nil }
        return NSObject(allocated).textLayerInit(string: string, attributes: attributes)
    }

    /// Draws the string on one line from the top of the bounds, aligned
    /// across them.
    @ObjCMethod("drawInContext:")
    func drawText(in context: UnsafeMutableRawPointer?) {
        guard let context, let text = TextLayerText.functions, let attributed = attributedString() else { return }
        defer { ObjCRuntime.release(attributed) }
        guard let line = text.createLine(attributed) else { return }
        // Perry's lines are Objective-C objects.
        defer { ObjCRuntime.release(line) }
        var ascent: CGFloat = 0, descent: CGFloat = 0, leading: CGFloat = 0
        let width = CGFloat(text.lineBounds(line, &ascent, &descent, &leading))
        let bounds = state.bounds
        var x = bounds.minX
        switch alignmentMode {
        case "right": x = bounds.maxX - width
        case "center": x = bounds.minX + (bounds.width - width) / 2
        default: break
        }
        CG.saveGState(context)
        CG.clipToRect(context, bounds)
        text.setTextMatrix(context, CGAffineTransform(a: 1, b: 0, c: 0, d: 1, tx: 0, ty: 0))
        // The context's origin is the bounds' bottom left: the first line's
        // baseline is its ascent below the top.
        text.setTextPosition(context, x, bounds.maxY - ascent)
        text.drawLine(line, context)
        CG.restoreGState(context)
    }
}
