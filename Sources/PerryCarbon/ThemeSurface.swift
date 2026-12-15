import CPerryCarbon
import Graphite2D
import GraphiteAppearance
import GraphiteCore

// What the Appearance Manager and HITheme draw in: the theme's pieces are
// Graphite's flat areas of color (GraphiteAppearance), filled in the current
// port for the one and in a CGContext for the other, or kept in the picture
// being recorded.

// MARK: - The current port

/// Fills a piece's areas in the current port; noErr, as drawing in a port
/// with no pixels is.
func drawTheme(_ fills: [ThemeFill]) -> Int32 {
    guard let current = carbon_current_port() else { return 0 }
    if let recorder = PictureRecorder.current {
        let saved = current.pointee.foreground
        for fill in fills {
            current.pointee.foreground = CPerryCarbon.RGBColor(fill.color)
            recorder.region(.paint, fill.region)
        }
        current.pointee.foreground = saved
        return 0
    }
    withDrawingPort { $0.draw(fills) }
    if current.pointee.window != nil { carbon_port_flush(current) }
    return 0
}

/// The current port's depth, for the procedures that draw a label or erase.
func themeDepth() -> Int16 { carbon_current_port()?.pointee.pixmap?.pointee?.pointee.pixelSize ?? 32 }

extension CPerryCarbon.RGBColor {
    init(_ color: Graphite2D.RGBColor) {
        self.init(red: color.red, green: color.green, blue: color.blue)
    }
}

extension CPerryCarbon.Rect {
    init(_ rect: GraphiteCore.Rect) {
        self.init(top: rect.top, left: rect.left, bottom: rect.bottom, right: rect.right)
    }
}

/// A piece in a state, its error the call's.
func themeStatus(_ body: () throws(MacError) -> Int32) -> Int32 {
    do throws(MacError) { return try body() } catch { return error.status }
}

/// A state a program gives: one that isn't a ThemeDrawState draws as active.
func themeState(_ state: UInt32) -> GraphiteAppearance.ThemeDrawState { ThemeDrawState(rawValue: state) ?? .active }

// MARK: - Core Graphics

private let graphics = "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics"

private func graphicsFunction<Function>(_ name: String, as type: Function.Type) -> Function? {
    name.withCString { carbon_function(graphics, $0) }.map { unsafeBitCast($0, to: type) }
}

enum CoreGraphicsCalls {
    typealias Context = @convention(c) (UnsafeMutableRawPointer?) -> Void
    typealias Rects = @convention(c) (UnsafeMutableRawPointer?, UnsafePointer<HIRect>?, Int) -> Void
    typealias Color = @convention(c) (UnsafeMutableRawPointer?, CGFloat, CGFloat, CGFloat, CGFloat) -> Void
    typealias Pair = @convention(c) (UnsafeMutableRawPointer?, CGFloat, CGFloat) -> Void
    typealias MakeColor = @convention(c) (CGFloat, CGFloat, CGFloat, CGFloat) -> UnsafeMutableRawPointer?

    static let save = graphicsFunction("_CGContextSaveGState", as: Context.self)
    static let restore = graphicsFunction("_CGContextRestoreGState", as: Context.self)
    static let fill = graphicsFunction("_CGContextFillRects", as: Rects.self)
    static let clip = graphicsFunction("_CGContextClipToRects", as: Rects.self)
    static let setFill = graphicsFunction("perry_native_CGContextSetRGBFillColor", as: Color.self)
    static let setStroke = graphicsFunction("perry_native_CGContextSetRGBStrokeColor", as: Color.self)
    static let translate = graphicsFunction("perry_native_CGContextTranslateCTM", as: Pair.self)
    static let scale = graphicsFunction("perry_native_CGContextScaleCTM", as: Pair.self)
    static let makeColor = graphicsFunction("perry_native_CGColorCreateGenericRGB", as: MakeColor.self)
}

/// A CGContext HITheme draws in. Its coordinates go down from the top
/// (kHIThemeOrientationNormal), or up, as Core Graphics' own do: a piece is
/// then turned over within the rectangle it is drawn for.
struct ThemeContext {
    var context: UnsafeMutableRawPointer
    var isInverted: Bool
    var area: GraphiteCore.Rect

    init?(_ context: UnsafeMutableRawPointer?, _ orientation: UInt32, _ area: GraphiteCore.Rect) {
        guard let context else { return nil }
        self.context = context
        isInverted = orientation == 1
        self.area = area
    }

    /// A row's place in the context, from its place down from the top.
    func vertical(_ y: CGFloat) -> CGFloat { isInverted ? CGFloat(Int(area.top) + Int(area.bottom)) - y : y }

    func boxes(_ region: Graphite2D.Region) -> [HIRect] {
        region.rectangles.map { row in
            let height = CGFloat(Int(row.bottom) - Int(row.top))
            let y = isInverted ? vertical(CGFloat(row.bottom)) : CGFloat(row.top)
            return HIRect(origin: HIPoint(x: CGFloat(row.left), y: y), size: HISize(width: CGFloat(Int(row.right) - Int(row.left)), height: height))
        }
    }

    func draw(_ fills: [ThemeFill]) -> Int32 {
        guard let save = CoreGraphicsCalls.save, let restore = CoreGraphicsCalls.restore, let fill = CoreGraphicsCalls.fill,
              let setFill = CoreGraphicsCalls.setFill else { return -4 }
        save(context)
        for piece in fills {
            let color = Theme.Color(piece.color)
            setFill(context, CGFloat(color.red), CGFloat(color.green), CGFloat(color.blue), 1)
            let boxes = boxes(piece.region)
            boxes.withUnsafeBufferPointer { fill(context, $0.baseAddress, $0.count) }
        }
        restore(context)
        return 0
    }
}

// MARK: - HIRects and HIShapes

extension GraphiteCore.Rect {
    /// The whole pixels an HIRect's edges are in.
    init(_ rect: HIRect) {
        func edge(_ value: CGFloat) -> Int16 { Int16(exactly: value.rounded(.down)) ?? (value > 0 ? .max : .min) }
        self.init(top: edge(rect.origin.y), left: edge(rect.origin.x), bottom: edge(rect.origin.y + rect.size.height),
                  right: edge(rect.origin.x + rect.size.width))
    }
}

extension HIRect {
    init(_ rect: GraphiteCore.Rect) {
        self.init(origin: HIPoint(x: CGFloat(rect.left), y: CGFloat(rect.top)),
                  size: HISize(width: CGFloat(Int(rect.right) - Int(rect.left)), height: CGFloat(Int(rect.bottom) - Int(rect.top))))
    }
}

extension GraphiteCore.Point {
    init(_ point: HIPoint) {
        let corner = GraphiteCore.Rect(HIRect(origin: point, size: HISize(width: 0, height: 0)))
        self.init(v: corner.top, h: corner.left)
    }
}

private typealias ShapeCreate = @convention(c) () -> UnsafeMutableRawPointer?
private typealias ShapeUnionRect = @convention(c) (UnsafeMutableRawPointer?, UnsafePointer<HIRect>?) -> Int32

/// A new HIShape of a region's pixels, for the caller to release.
func makeShape(_ region: Graphite2D.Region) -> UnsafeMutableRawPointer? {
    guard let create = graphicsFunction("_HIShapeCreateMutable", as: ShapeCreate.self),
          let union = graphicsFunction("_HIShapeUnionWithRect", as: ShapeUnionRect.self), let shape = create() else { return nil }
    for row in region.rectangles {
        var box = HIRect(row)
        _ = union(shape, &box)
    }
    return shape
}

/// HIShapeRef HIShapeCreateWithQDRgn(RgnHandle).
@c(_HIShapeCreateWithQDRgn)
public func HIShapeCreateWithQDRgn(_ region: RgnHandle?) -> UnsafeMutableRawPointer? { region.flatMap { makeShape(Regions.load($0)) } }

private typealias ShapeEnumerate = @convention(c) (UnsafeRawPointer?, UInt32, UnsafeRawPointer?, UnsafeMutableRawPointer?) -> Int32
private typealias ShapeRectangle = @convention(c) (Int32, UnsafeRawPointer?, UnsafePointer<HIRect>?, UnsafeMutableRawPointer?) -> Int32

/// OSStatus HIShapeGetAsQDRgn(HIShapeRef, RgnHandle): the shape's rectangles,
/// to whole pixels.
@c(_HIShapeGetAsQDRgn)
public func HIShapeGetAsQDRgn(_ shape: UnsafeRawPointer?, _ region: RgnHandle?) -> Int32 {
    guard shape != nil, let region else { return -50 }
    guard let enumerate = graphicsFunction("_HIShapeEnumerate", as: ShapeEnumerate.self) else { return -4 }
    var pixels = Graphite2D.Region()
    let add: ShapeRectangle = { message, _, box, pixels in
        // kHIShapeEnumerateRect
        if message == 2, let box, let pixels = pixels?.assumingMemoryBound(to: Graphite2D.Region.self) {
            pixels.pointee = pixels.pointee.union(Graphite2D.Region(rect: GraphiteCore.Rect(box.pointee)))
        }
        return 0
    }
    let result = enumerate(shape, 0, unsafeBitCast(add, to: UnsafeRawPointer.self), &pixels)
    if result == 0 { Regions.store(pixels, in: region) }
    return result
}
