import Glibc
import Cairo
import CCairo
import PerryObjCInterop
import CoreGraphicsPrivate
import SilicaCairo
import Silica
import struct Foundation.Data

// Bitmap contexts draw using Silica with Onyx2D. Cairo maintains the
// existing compatibility path for PDF, patterned fills and image masks.
// Onyx2D snapshots are premultiplied RGBA while ContextState exchanges
// native ARGB words with this file.
/// A path, as CGPath objects keep it and contexts take it.
enum PathCommand: Equatable {
    case move(Double, Double)
    case line(Double, Double)
    case quad(Double, Double, Double, Double)
    case curve(Double, Double, Double, Double, Double, Double)
    case close
}

extension PathCommand {
    init(element: Silica.Path.Element) {
        switch element {
        case .move(let p): self = .move(p.x, p.y)
        case .line(let p): self = .line(p.x, p.y)
        case .quadCurve(let p, let c): self = .quad(c.x, c.y, p.x, p.y)
        case .curve(let p, let c1, let c2): self = .curve(c1.x, c1.y, c2.x, c2.y, p.x, p.y)
        case .closeSubpath: self = .close
        }
    }

    var element: Silica.Path.Element {
        switch self {
        case .move(let x, let y): return .move(to: Silica.Point(x: x, y: y))
        case .line(let x, let y): return .line(to: Silica.Point(x: x, y: y))
        case .quad(let cx, let cy, let x, let y):
            return .quadCurve(to: Silica.Point(x: x, y: y), control: Silica.Point(x: cx, y: cy))
        case .curve(let ax, let ay, let bx, let by, let x, let y):
            return .curve(to: Silica.Point(x: x, y: y), control1: Silica.Point(x: ax, y: ay), control2: Silica.Point(x: bx, y: by))
        case .close: return .closeSubpath
        }
    }
}

final class Canvas {
    let width: Int
    let height: Int
    let surface: Cairo.Surface
    private let renderer: CairoRenderer
    private let context: GraphicsContext
    private let bitmapRenderer: BitmapRenderer?
    private var fontSize = 0.0
    private struct PatternFill {
        // Keep the callbacks and their info alive for as long as the fill is saved.
        let pattern: PatternState
        let tile: Cairo.Surface.Image
        let alpha: Double
    }
    private var fillPattern: PatternFill?
    private var patternComponents = 0
    var patternPhase = (0.0, 0.0)
    private var fillSpace = ColorSpaceState(descriptor: .device(model: 0)!)
    private var strokeSpace = ColorSpaceState(descriptor: .device(model: 0)!)
    private var savedState: [(Double, PatternFill?, Int, (Double, Double), PatternFill?, Int, ColorSpaceState, ColorSpaceState)] = []
    private var strokePattern: PatternFill?
    private var strokeComponents = 0

    /// Creates a bitmap canvas with Onyx2D as its primary renderer.
    init?(width: Int, height: Int) {
        do {
            surface = try Cairo.Surface.Image(format: .argb32, width: width, height: height)
            renderer = try CairoRenderer(surface: surface, size: Size(width: Double(width), height: Double(height)))
            // Software compositors can submit a full-window image on every
            // frame. Keep those pixels in native ARGB throughout the draw
            // when the caller opts into Cairo for bitmap contexts.
            if getenv("PERRY_BITMAP_RENDERER").map({ String(cString: $0) }) == "cairo" {
                bitmapRenderer = nil
                context = GraphicsContext(renderer, origin: .bottomLeft)
            } else {
                guard let bitmapRenderer = BitmapRenderer(width: width, height: height, cairo: renderer) else { return nil }
                self.bitmapRenderer = bitmapRenderer
                context = GraphicsContext(bitmapRenderer, origin: .bottomLeft)
            }
        } catch { return nil }
        self.width = width
        self.height = height
        context.shouldAntialias = true
    }

    /// A canvas drawing on a surface of no pixels of its own (a PDF
    /// surface's page), of the given size in points.
    init?(surface: Cairo.Surface, width: Int, height: Int) {
        do {
            self.surface = surface
            bitmapRenderer = nil
            renderer = try CairoRenderer(surface: surface, size: Size(width: Double(width), height: Double(height)))
            context = GraphicsContext(renderer, origin: .bottomLeft)
        } catch {
            return nil
        }
        self.width = width
        self.height = height
        context.shouldAntialias = true
    }

    func flush() { renderer.flush() }
    func markDirty() { renderer.markDirty() }

    func clipBounds() -> (x: Double, y: Double, width: Double, height: Double) {
        if bitmapRenderer?.usesOnyx == true {
            let bounds = context.clipBoundingBox
            return (bounds.origin.x, bounds.origin.y, bounds.size.width, bounds.size.height)
        }
        var x1 = 0.0, y1 = 0.0, x2 = 0.0, y2 = 0.0
        renderer.context.withUnsafePointer { cairo_clip_extents($0, &x1, &y1, &x2, &y2) }
        return (x1, y1, x2 - x1, y2 - y1)
    }

    /// The surface's pixels: premultiplied 0xAARRGGBB words in the machine's
    /// byte order. A body that only reads them passes `readOnly`, which
    /// leaves the drawing as it is instead of taking the pixels back.
    func withPixels<T>(readOnly: Bool = false, _ body: (UnsafeMutablePointer<UInt8>, Int) -> T) -> T? {
        guard let surface = surface as? Cairo.Surface.Image else { return nil }
        flush()
        let stride = surface.stride
        let onyx = bitmapRenderer?.usesOnyx == true ? bitmapRenderer : nil
        if let onyx, let snapshot = onyx.bitmap.image {
            // Onyx keeps R, G, B, A bytes; the surface has the words.
            surface.withUnsafeMutableBytes { target in
                snapshot.data.withUnsafeBytes { (source: UnsafeRawBufferPointer) in
                    guard let from = source.baseAddress else { return }
                    let to = UnsafeMutableRawPointer(target)
                    for y in 0..<height {
                        let row = from + y * width * 4, out = to + y * stride
                        for x in 0..<width {
                            let v = UInt32(littleEndian: row.loadUnaligned(fromByteOffset: x * 4, as: UInt32.self))
                            out.storeBytes(of: (v & 0xFF00_FF00) | ((v & 0xFF) << 16) | ((v >> 16) & 0xFF), toByteOffset: x * 4, as: UInt32.self)
                        }
                    }
                }
            }
        }
        let result = surface.withUnsafeMutableBytes { body($0, stride) }
        if readOnly { return result }
        if let onyx {
            var rgba = Data(count: width * height * 4)
            surface.withUnsafeMutableBytes { source in
                rgba.withUnsafeMutableBytes { (target: UnsafeMutableRawBufferPointer) in
                    guard let to = target.baseAddress else { return }
                    let from = UnsafeRawPointer(source)
                    for y in 0..<height {
                        let row = from + y * stride, out = to + y * width * 4
                        for x in 0..<width {
                            let v = row.loadUnaligned(fromByteOffset: x * 4, as: UInt32.self)
                            let word = (v & 0xFF00_FF00) | ((v & 0xFF) << 16) | ((v >> 16) & 0xFF)
                            out.storeBytes(of: word.littleEndian, toByteOffset: x * 4, as: UInt32.self)
                        }
                    }
                }
            }
            onyx.bitmap.replacePixels(rgba)
        }
        markDirty()
        return result
    }

    // MARK: State

    func save() {
        savedState.append((fontSize, fillPattern, patternComponents, patternPhase, strokePattern, strokeComponents, fillSpace, strokeSpace))
        context.saveGState()
    }
    func restore() {
        guard let saved = savedState.popLast() else { return }
        context.restoreGState()
        (fontSize, fillPattern, patternComponents, patternPhase, strokePattern, strokeComponents, fillSpace, strokeSpace) = saved
    }

    private func applyColor(_ value: ColorValue, space: ColorSpaceState, isFill: Bool) {
        if isFill { fillPattern = nil; fillSpace = space }
        else { strokePattern = nil; strokeSpace = space }
        guard let (r, g, b, a) = value.rgba(indexedTable: space.table, base: ColorSpaces.state(space.base)?.descriptor) else { return }
        if isFill { context.fillColor = Color(red: r, green: g, blue: b, alpha: a) }
        else { context.strokeColor = Color(red: r, green: g, blue: b, alpha: a) }
    }

    func setDeviceColor(model: Int32, components: [Double], isFill: Bool) {
        guard let descriptor = ColorSpaceDescriptor.device(model: model),
              let value = ColorValue(space: descriptor, components: components) else { return }
        applyColor(value, space: ColorSpaceState(descriptor: descriptor), isFill: isFill)
    }

    func setColor(_ color: ColorState, isFill: Bool) {
        guard let space = ColorSpaces.state(color.space) else { return }
        if let pattern = CGPatternObject.states[color.pattern] {
            let components = color.components.map { CGFloat($0) }
            components.withUnsafeBufferPointer { buffer in
                if isFill {
                    setFillColorSpace(space)
                    setFillPattern(pattern, components: buffer.baseAddress)
                } else {
                    setStrokeColorSpace(space)
                    setStrokePattern(pattern, components: buffer.baseAddress)
                }
            }
        } else {
            applyColor(color.value, space: space, isFill: isFill)
        }
    }

    func setColorComponents(_ components: UnsafePointer<CGFloat>, isFill: Bool) {
        let space = isFill ? fillSpace : strokeSpace
        guard space.model != 6 else { return }
        let values = UnsafeBufferPointer(start: components, count: space.components + 1).map { Double($0) }
        let base = ColorSpaces.state(space.base)
        let indexedCount = base.map { $0.components > 0 ? space.table.count / $0.components : 0 }
        guard let value = ColorValue(space: space.descriptor, components: values, indexedCount: indexedCount) else { return }
        applyColor(value, space: space, isFill: isFill)
    }

    private func defaultValue(_ space: ColorSpaceState) -> ColorValue? {
        let values = space.model == 2 ? [0, 0, 0, 1, 1] : Array(repeating: 0, count: space.components) + [1.0]
        return ColorValue(space: space.descriptor, components: values)
    }

    func setFillColorSpace(_ space: ColorSpaceState?) {
        guard let space else { return }
        fillPattern = nil
        patternComponents = ColorSpaces.state(space.base)?.components ?? 0
        fillSpace = space
        if let value = defaultValue(space) { applyColor(value, space: space, isFill: true) }
    }

    func setStrokeColorSpace(_ space: ColorSpaceState?) {
        guard let space else { return }
        strokePattern = nil
        strokeComponents = ColorSpaces.state(space.base)?.components ?? 0
        strokeSpace = space
        if let value = defaultValue(space) { applyColor(value, space: space, isFill: false) }
    }

    func setFillPattern(_ pattern: PatternState?, components: UnsafePointer<CGFloat>?) {
        fillPattern = makePattern(pattern, components, patternComponents)
    }

    func setStrokePattern(_ pattern: PatternState?, components: UnsafePointer<CGFloat>?) {
        strokePattern = makePattern(pattern, components, strokeComponents)
    }

    private func makePattern(_ pattern: PatternState?, _ components: UnsafePointer<CGFloat>?, _ patternComponents: Int) -> PatternFill? {
        guard let pattern, let components else { return nil }
        let count = pattern.colored ? 0 : patternComponents
        guard pattern.colored || count == 1 || count == 3 else { return nil }
        func value(_ index: Int) -> Double { min(1, max(0, Double(components[index]))) }
        let tint: (Double, Double, Double)? = switch count {
        case 1: (value(0), value(0), value(0))
        case 3: (value(0), value(1), value(2))
        default: nil
        }
        guard let tile = pattern.makeTile(tint: tint) else { return nil }
        return PatternFill(pattern: pattern, tile: tile, alpha: value(count))
    }
    var fill: (Double, Double, Double, Double) { let c = context.fillColor; return (c.red, c.green, c.blue, c.alpha) }
    var stroke: (Double, Double, Double, Double) { let c = context.strokeColor; return (c.red, c.green, c.blue, c.alpha) }
    var lineCap: Int32 { Int32(context.lineCap.rawValue) }
    var lineJoin: Int32 { Int32(context.lineJoin.rawValue) }
    var miterLimit: Double { context.miterLimit }
    var antialias: Bool { context.shouldAntialias }
    var selectedFontSize: Double { fontSize }
    var textDrawingMode: Int32 { Int32(context.textDrawingMode.rawValue) }
    var shadowDescription: (dx: Double, dy: Double, blur: Double, rgba: (Double, Double, Double, Double))? {
        guard let shadow = context.shadow, shadow.color.alpha > 0 else { return nil }
        return (shadow.offset.width, shadow.offset.height, shadow.blur,
                (shadow.color.red, shadow.color.green, shadow.color.blue, shadow.color.alpha))
    }
    var dash: (phase: Double, lengths: [Double]) { (context.strokeStyle.dashPhase, context.strokeStyle.dash) }


    var alpha: Double {
        get { context.alpha }
        set { context.alpha = newValue }
    }

    var lineWidth: Double {
        get { context.lineWidth }
        set { context.lineWidth = newValue }
    }

    /// CGLineCap: butt 0, round 1, square 2.
    func setLineCap(_ cap: Int32) { context.lineCap = cap == 1 ? .round : cap == 2 ? .square : .butt }
    /// CGLineJoin: miter 0, round 1, bevel 2.
    func setLineJoin(_ join: Int32) { context.lineJoin = join == 1 ? .round : join == 2 ? .bevel : .miter }
    func setMiterLimit(_ limit: Double) { context.miterLimit = limit }
    func setLineDash(phase: Double, lengths: [Double]) {
        context.setLineDash(phase: phase, lengths: lengths)
    }
    func setFlatness(_ flatness: Double) { renderer.context.tolerance = max(0.01, flatness) }
    func setAntialias(_ on: Bool) { context.shouldAntialias = on }
    var blendMode: Int32 { Int32(context.blendMode.rawValue) }
    func setBlendMode(_ mode: Int32) { context.blendMode = UInt8(exactly: mode).flatMap(BlendMode.init(rawValue:)) ?? .normal }

    func setShadow(dx: Double, dy: Double, blur: Double, color: (Double, Double, Double, Double)) {
        context.setShadow(offset: Size(width: dx, height: dy), blur: blur,
                          color: Color(red: color.0, green: color.1, blue: color.2, alpha: color.3))
    }

    // MARK: Transforms

    /// The user-space transform, without the flip the bitmap's memory needs.
    var ctm: (a: Double, b: Double, c: Double, d: Double, tx: Double, ty: Double) {
        let m = context.ctm
        return (m.a, m.b, m.c, m.d, m.tx, m.ty)
    }

    func concat(_ a: Double, _ b: Double, _ c: Double, _ d: Double, _ tx: Double, _ ty: Double) {
        context.concatenate(Silica.AffineTransform(a: a, b: b, c: c, d: d, tx: tx, ty: ty))
    }

    func translate(_ x: Double, _ y: Double) { context.translateBy(x: x, y: y) }
    func scale(_ x: Double, _ y: Double) { context.scaleBy(x: x, y: y) }
    func rotate(_ angle: Double) { context.rotate(by: angle) }

    // MARK: Paths

    func beginPath() { context.beginPath() }
    func closePath() { context.closePath() }
    func move(_ x: Double, _ y: Double) { context.move(to: Point(x: x, y: y)) }
    func line(_ x: Double, _ y: Double) { context.addLine(to: Point(x: x, y: y)) }

    func curve(_ c1x: Double, _ c1y: Double, _ c2x: Double, _ c2y: Double, _ x: Double, _ y: Double) {
        context.addCurve(to: Point(x: x, y: y), control1: Point(x: c1x, y: c1y), control2: Point(x: c2x, y: c2y))
    }

    func quad(_ cx: Double, _ cy: Double, _ x: Double, _ y: Double) {
        context.addQuadCurve(to: Point(x: x, y: y), control: Point(x: cx, y: cy))
    }

    func arc(_ x: Double, _ y: Double, radius: Double, start: Double, end: Double, clockwise: Bool) {
        context.addArc(center: Point(x: x, y: y), radius: radius, startAngle: start, endAngle: end, clockwise: clockwise)
    }

    func arc(tangent1 x1: Double, _ y1: Double, tangent2 x2: Double, _ y2: Double, radius: Double) {
        context.addArc(tangent1End: Point(x: x1, y: y1), tangent2End: Point(x: x2, y: y2), radius: radius)
    }

    func rect(_ x: Double, _ y: Double, _ w: Double, _ h: Double) { context.addRect(Rect(x: x, y: y, width: w, height: h)) }
    func ellipse(_ x: Double, _ y: Double, _ w: Double, _ h: Double) { context.addEllipse(in: Rect(x: x, y: y, width: w, height: h)) }

    func add(_ commands: [PathCommand]) {
        context.addPath(Silica.Path(elements: commands.map(\.element)))
    }

    var pathCommands: [PathCommand] {
        context.path.elements.map { element in
            switch element {
            case .move(let p): return .move(p.x, p.y)
            case .line(let p): return .line(p.x, p.y)
            case .quadCurve(let p, let c): return .quad(c.x, c.y, p.x, p.y)
            case .curve(let p, let c1, let c2): return .curve(c1.x, c1.y, c2.x, c2.y, p.x, p.y)
            case .closeSubpath: return .close
            }
        }
    }

    var isPathEmpty: Bool { context.isPathEmpty }
    var pathValue: Silica.Path { context.path }

    var currentPoint: (Double, Double)? { context.currentPoint.map { ($0.x, $0.y) } }

    var pathBounds: (Double, Double, Double, Double) {
        let r = context.path.controlPointBounds
        return (r.origin.x, r.origin.y, r.size.width, r.size.height)
    }

    func pathContains(_ x: Double, _ y: Double, evenOdd: Bool) -> Bool {
        context.pathContains(Point(x: x, y: y), using: evenOdd ? .evenOdd : .winding)
    }

    func pathContains(_ point: Point, mode: Int32) -> Bool {
        guard let drawingMode = Silica.DrawingMode(rawValue: UInt8(clamping: mode)) else { return false }
        switch drawingMode {
        case .fill:
            return context.pathContains(point)
        case .evenOddFill:
            return context.pathContains(point, using: .evenOdd)
        case .stroke:
            return context.path.strokedPath(context.strokeStyle).contains(point)
        case .fillStroke:
            return context.pathContains(point) || context.path.strokedPath(context.strokeStyle).contains(point)
        case .evenOddFillStroke:
            return context.pathContains(point, using: .evenOdd) || context.path.strokedPath(context.strokeStyle).contains(point)
        }
    }

    func replacePathWithStrokedPath() {
        let outline = context.path.strokedPath(context.strokeStyle)
        context.beginPath()
        context.addPath(outline)
    }

    // MARK: Painting

    func fillPath(evenOdd: Bool) {
        if let fillPattern {
            paintPattern(fillPattern, evenOdd: evenOdd, preserve: false)
        } else {
            context.fillPath(using: evenOdd ? .evenOdd : .winding)
        }
    }

    private func paintPattern(_ fill: PatternFill, evenOdd: Bool, preserve: Bool, stroke: Bool = false) {
        guard !context.isPathEmpty else { return }
        bitmapRenderer?.requireCairo()
        let path = context.path
        context.saveGState()
        if !stroke { context.clip(using: evenOdd ? .evenOdd : .winding) }
        defer {
            context.restoreGState()
            if preserve { context.addPath(path) }
        }
        let t = fill.pattern.matrix, b = fill.pattern.bounds
        var matrix = cairo_matrix_t(xx: Double(t.a), yx: Double(t.b), xy: Double(t.c), yy: Double(t.d),
                                    x0: Double(t.tx) + patternPhase.0, y0: Double(t.ty) + patternPhase.1)
        guard cairo_matrix_invert(&matrix) == CAIRO_STATUS_SUCCESS else { return }
        let sx = Double(fill.tile.width) / Double(fill.pattern.xStep)
        let sy = Double(fill.tile.height) / Double(fill.pattern.yStep)
        matrix = cairo_matrix_t(xx: matrix.xx * sx, yx: -matrix.yx * sy, xy: matrix.xy * sx, yy: -matrix.yy * sy,
                                x0: (matrix.x0 - Double(b.origin.x)) * sx,
                                y0: Double(fill.tile.height) - (matrix.y0 - Double(b.origin.y)) * sy)
        fill.tile.withUnsafePointer { surface in
            guard let pattern = cairo_pattern_create_for_surface(surface) else { return }
            defer { cairo_pattern_destroy(pattern) }
            cairo_pattern_set_extend(pattern, CAIRO_EXTEND_REPEAT)
            cairo_pattern_set_matrix(pattern, &matrix)
            renderer.context.withUnsafePointer { cr in
                if stroke {
                    // Silica applies its line width, dash and joins to the mask.
                    cairo_push_group_with_content(cr, CAIRO_CONTENT_ALPHA)
                    context.strokeColor = Color(red: 1, green: 1, blue: 1, alpha: fill.alpha)
                    context.strokePath()
                    guard let mask = cairo_pop_group(cr) else { return }
                    defer { cairo_pattern_destroy(mask) }
                    cairo_set_source(cr, pattern)
                    cairo_mask(cr, mask)
                } else {
                    cairo_set_source(cr, pattern)
                    cairo_paint_with_alpha(cr, fill.alpha * context.alpha)
                }
            }
        }
    }

    func strokePath() {
        if let strokePattern {
            paintPattern(strokePattern, evenOdd: false, preserve: false, stroke: true)
        } else {
            context.strokePath()
        }
    }

    /// CGPathDrawingMode: fill 0, even-odd fill 1, stroke 2, fill and stroke 3, even-odd fill and stroke 4.
    func drawPath(_ mode: Int32) {
        if strokePattern != nil && (2...4).contains(mode) {
            if mode != 2 {
                let path = context.path
                fillPath(evenOdd: mode == 4)
                context.addPath(path)
            }
            strokePath()
            return
        }
        if let fillPattern, mode != 2 {
            let stroke = mode == 3 || mode == 4
            paintPattern(fillPattern, evenOdd: mode == 1 || mode == 4, preserve: stroke)
            if stroke { strokePath() }
            return
        }
        context.drawPath(using: UInt8(exactly: mode).flatMap(DrawingMode.init(rawValue:)) ?? .fillStroke)
    }

    func clip(evenOdd: Bool) { context.clip(using: evenOdd ? .evenOdd : .winding) }

    func clear(_ x: Double, _ y: Double, _ w: Double, _ h: Double) {
        context.clear(Rect(x: x, y: y, width: w, height: h))
    }

    /// Premultiplied RGBA, rows from the top, upright in the rect.
    /// Draws an image through its Cairo surface, made the first time the
    /// image is drawn and kept with it.
    func draw(_ image: ImageState, _ x: Double, _ y: Double, _ w: Double, _ h: Double) {
        let rect = Rect(x: x, y: y, width: w, height: h)
        if bitmapRenderer?.usesOnyx == true {
            let bitmap = image.bitmap
            guard bitmap.width > 0, bitmap.height > 0 else { return }
            context.draw(Silica.Image(width: bitmap.width, height: bitmap.height, data: Data(bitmap.pixels)), in: rect)
            return
        }
        guard let surface = Canvas.surface(for: image) else { return }
        withUprightSurface(in: rect) {
            renderer.draw(surface: surface, width: image.width, height: image.height, in: rect)
        }
    }

    /// The image's pixels as an ARGB32 surface.
    private static func surface(for image: ImageState) -> Cairo.Surface.Image? {
        if let surface = image.renderCache as? Cairo.Surface.Image { return surface }
        // Pixels already in the surface's layout are copied a row at a time.
        if image.canUseNativeARGB, let bytes = DataProviders.bytes(image.provider),
           bytes.count >= image.bytesPerRow * (image.height - 1) + image.width * 4, image.width > 0, image.height > 0,
           let surface = try? Cairo.Surface.Image(format: .argb32, width: image.width, height: image.height) {
            let stride = surface.stride, opaque = image.format.alphaInfo == 6
            bytes.withUnsafeBytes { raw in
                _ = surface.withUnsafeMutableBytes { destination in
                    guard let source = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
                    for y in 0..<image.height {
                        let from = source + y * image.bytesPerRow, to = destination + y * stride
                        to.update(from: from, count: image.width * 4)
                        if opaque {
                            let words = UnsafeMutableRawPointer(to)
                            for x in 0..<image.width {
                                words.storeBytes(of: words.load(fromByteOffset: x * 4, as: UInt32.self) | 0xFF00_0000,
                                                 toByteOffset: x * 4, as: UInt32.self)
                            }
                        }
                    }
                }
            }
            surface.markDirty()
            image.renderCache = surface
            return surface
        }
        let bitmap = image.bitmap
        guard bitmap.width > 0, bitmap.height > 0,
              let surface = try? Cairo.Surface.Image(format: .argb32, width: bitmap.width, height: bitmap.height) else { return nil }
        let stride = surface.stride
        bitmap.pixels.withUnsafeBufferPointer { source in
            _ = surface.withUnsafeMutableBytes { destination in
                for y in 0..<bitmap.height {
                    let from = source.baseAddress! + y * bitmap.width * 4, to = destination + y * stride
                    // R, G, B, A bytes to 0xAARRGGBB words.
                    let words = UnsafeMutableRawPointer(to)
                    for x in 0..<bitmap.width {
                        let i = x * 4
                        let word = UInt32(from[i + 3]) << 24 | UInt32(from[i]) << 16 | UInt32(from[i + 1]) << 8 | UInt32(from[i + 2])
                        words.storeBytes(of: word, toByteOffset: i, as: UInt32.self)
                    }
                }
            }
        }
        surface.markDirty()
        image.renderCache = surface
        return surface
    }

    /// Clips to an image as CGContextClipToMask does: its alpha where it has
    /// one, else its gray level (white shows what is drawn).
    func clipToMask(_ image: ImageState, _ x: Double, _ y: Double, _ w: Double, _ h: Double) {
        bitmapRenderer?.requireCairo()
        let bitmap = image.bitmap
        guard bitmap.width > 0, bitmap.height > 0,
              let mask = try? Cairo.Surface.Image(format: .a8, width: bitmap.width, height: bitmap.height) else { return }
        let stride = mask.stride
        let usesAlpha = image.format.hasAlpha
        bitmap.pixels.withUnsafeBufferPointer { source in
            _ = mask.withUnsafeMutableBytes { destination in
                for row in 0..<bitmap.height {
                    let from = source.baseAddress! + row * bitmap.width * 4, to = destination + row * stride
                    for column in 0..<bitmap.width {
                        let i = column * 4
                        let luminance = (Int(from[i]) * 54 + Int(from[i + 1]) * 183 + Int(from[i + 2]) * 19) >> 8
                        to[column] = usesAlpha ? from[i + 3] : UInt8(min(luminance, 255))
                    }
                }
            }
        }
        mask.markDirty()
        let rect = Rect(x: x, y: y, width: w, height: h)
        withUprightSurface(in: rect) {
            renderer.clip(toMask: mask, width: bitmap.width, height: bitmap.height, in: rect)
        }
    }

    /// Cairo reads rows from the top, while this context's user space has y up.
    private func withUprightSurface(in rect: Rect, _ body: () -> Void) {
        let matrix = renderer.context.matrix
        renderer.concatenate(.init(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: rect.minY + rect.maxY))
        defer { renderer.context.matrix = matrix }
        body()
    }

    func linearGradient(_ gradient: Gradient, from: Point, to: Point, options: GradientOptions) {
        context.drawLinearGradient(gradient, start: from, end: to, options: options)
    }

    func radialGradient(_ gradient: Gradient, from: Point, radius r1: Double,
                        to: Point, radius r2: Double, options: GradientOptions) {
        context.drawRadialGradient(gradient, startCenter: from, startRadius: r1, endCenter: to, endRadius: r2, options: options)
    }

    func beginLayer() {
        savedState.append((fontSize, fillPattern, patternComponents, patternPhase, strokePattern, strokeComponents, fillSpace, strokeSpace))
        context.beginTransparencyLayer()
    }

    func endLayer() {
        guard let saved = savedState.popLast() else { return }
        context.endTransparencyLayer()
        (fontSize, fillPattern, patternComponents, patternPhase, strokePattern, strokeComponents, fillSpace, strokeSpace) = saved
    }

    // MARK: Text

    /// A font by its PostScript or family name, through FontConfig.
    func selectFont(_ name: String, size: Double) -> Bool {
        guard let font = Fonts.named(name) ?? Fonts.named("Helvetica") else { return false }
        fontSize = size
        setFont(font)
        holdFont(nil)
        selectedFace = font
        return true
    }

    /// The CGFont set, held, or the face selected by name: what
    /// CGContextGetFont answers.
    private var heldFont: UnsafeMutableRawPointer?
    private var selectedFace: CairoFontHandle?

    deinit {
        if let heldFont { ObjCRuntime.release(heldFont) }
    }

    func holdFont(_ font: UnsafeMutableRawPointer?) {
        if let font { _ = ObjCRuntime.retain(font) }
        if let heldFont { ObjCRuntime.release(heldFont) }
        heldFont = font
        selectedFace = nil
    }

    /// The font set, making a CGFont of a face selected by name.
    var currentFont: UnsafeMutableRawPointer? {
        if heldFont == nil, let selectedFace {
            heldFont = Fonts.make(FontState(font: selectedFace))
            self.selectedFace = nil
        }
        return heldFont
    }

    func setFontSize(_ size: Double) {
        fontSize = size
        context.setFontSize(size)
    }
    func setCharacterSpacing(_ spacing: Double) { context.characterSpacing = spacing }

    var textPosition: (Double, Double) {
        get { (context.textPosition.x, context.textPosition.y) }
        set { context.textPosition = Point(x: newValue.0, y: newValue.1) }
    }

    var textMatrixComponents: (Double, Double, Double, Double, Double, Double) {
        let matrix = context.textMatrix
        return (matrix.a, matrix.b, matrix.c, matrix.d, matrix.tx, matrix.ty)
    }

    func setTextMatrix(_ a: Double, _ b: Double, _ c: Double, _ d: Double, _ tx: Double, _ ty: Double) {
        context.textMatrix = Silica.AffineTransform(a: a, b: b, c: c, d: d, tx: tx, ty: ty)
    }

    /// CGTextDrawingMode: fill 0, stroke 1, fill and stroke 2, invisible 3,
    /// and the same four adding to the clip. Invisible text only advances
    /// the text position.
    func setTextDrawingMode(_ mode: Int32) { context.textDrawingMode = UInt8(exactly: mode).flatMap(TextDrawingMode.init(rawValue:)) ?? .fill }

    // Onyx rasterizes outlines. Before handing a bitmap strike to Cairo,
    // copy the pixels already painted by Onyx into the shared surface.
    private func prepareGlyphs(_ font: Font?) {
        guard let bitmapRenderer, bitmapRenderer.usesOnyx,
              let face = font?.face as? CairoFontHandle, face.scaledFont.unitsPerEm == 0 else { return }
        _ = withPixels(readOnly: true) { _, _ in () }
        markDirty()
        bitmapRenderer.requireCairo()
    }

    func showText(_ text: String) {
        guard let font = context.font, font.size > 0 else { return }
        glyphLock.withLock {
            let layout = font.layout(text, characterSpacing: context.characterSpacing)
            for run in layout.runs {
                prepareGlyphs(run.font)
                context.setFont(run.font)
                context.showGlyphs(run.glyphs, at: run.positions)
            }
            context.setFont(font)
            context.textPosition = Point(x: layout.width, y: 0).applying(context.textMatrix)
        }
    }

    /// A CGFont's font, for glyphs shown by index.
    func setFont(_ font: CairoFontHandle) { context.setFont(Font(face: font, size: fontSize)) }

    /// Glyphs by index from the text position, each after the last's advance.
    func showGlyphs(_ glyphs: [UInt16]) {
        guard fontSize > 0 else { return }
        prepareGlyphs(context.font)
        glyphLock.withLock { context.showGlyphs(glyphs) }
    }

    /// Glyphs from the text position, each a caller's advance after the
    /// last. The advances are in user space: the text matrix shapes the
    /// glyphs but doesn't scale the steps between them, as cairo and WebKit
    /// rely on, setting the point size in that matrix.
    func showGlyphs(_ glyphs: [UInt16], advancingBy advances: [(Double, Double)]) {
        let matrix = context.textMatrix
        let determinant = matrix.a * matrix.d - matrix.b * matrix.c
        guard determinant != 0 else { return }
        var offset = (x: 0.0, y: 0.0)
        var positions: [Point] = []
        positions.reserveCapacity(glyphs.count)
        for advance in advances {
            // In text space, which the matrix takes back to the offset.
            positions.append(Point(x: (matrix.d * offset.x - matrix.c * offset.y) / determinant,
                                   y: (matrix.a * offset.y - matrix.b * offset.x) / determinant))
            offset.x += advance.0
            offset.y += advance.1
        }
        prepareGlyphs(context.font)
        glyphLock.withLock { context.showGlyphs(glyphs, at: positions) }
        context.textPosition = Point(x: matrix.tx + offset.x, y: matrix.ty + offset.y)
    }

    /// Glyphs by index, each at its own position in text space.
    func showGlyphs(_ glyphs: [UInt16], at positions: [(Double, Double)]) {
        prepareGlyphs(context.font)
        glyphLock.withLock { context.showGlyphs(glyphs, at: positions.map { Point(x: $0.0, y: $0.1) }) }
    }
}
