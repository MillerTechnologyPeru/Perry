import CPerryCoreGraphics
import Glibc
import PerryObjCInterop

// Bitmap contexts, paths and gradients. A context's drawing goes through
// Silica's Cairo renderer (Rendering.swift). Memory already in Cairo's
// layout (premultiplied ARGB in 32-bit words of the machine's byte order,
// which is kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Host,
// UIKit's format on little-endian machines) is drawn into directly; any other format is kept in step with a
// Cairo surface: before each painting operation the rows of memory the
// program has changed since the last are copied into the surface, and
// after it the rows the painting changed are copied back. A copy of the
// memory as it was last in step tells which rows those are.

final class ContextState: @unchecked Sendable {
    let width: Int
    let height: Int
    let bytesPerRow: Int
    let format: PixelFormat
    let space: Ref
    let data: UnsafeMutableRawPointer
    let ownsData: Bool
    /// The canvas drawn on: a PDF context's page's, a new one each page.
    var canvas: Canvas
    /// A PDF context's document (PDFContext.swift); nil for a bitmap context.
    let pdf: PDFWriter?
    /// Whether the canvas draws into `data` itself.
    let direct: Bool
    /// The layouts whose rows are converted a word at a time.
    private enum Layout { case rgba, argb, alphaOnly, gray, other }
    private let layout: Layout
    /// The memory as it was when it and the canvas were last in step; made
    /// at the first painting.
    private var mirror: UnsafeMutableRawPointer?
    /// A row of memory, to compare with the mirror's.
    private var scratch: UnsafeMutableRawPointer?
    /// The graphics state Silica doesn't keep (HDR.swift).
    var extended = ExtendedGraphicsState()
    /// Run as the context goes, before its memory is freed: an adaptive
    /// context hands its buffer back.
    var onRelease: (() -> Void)?
    // A context-wide permission, independent of the saved graphics state.
    var allowsDithering = true
    var delegate: DelegateDrawingContext?
    var graphicsSnapshot: DelegateGraphicsState?
    var delegateOptions = DelegateGraphicsOptions()
    var savedDelegateOptions: [DelegateGraphicsOptions] = []

    init?(width: Int, height: Int, bytesPerRow: Int, format: PixelFormat, space: Ref, data: UnsafeMutableRawPointer, ownsData: Bool) {
        let cairoLayout = format.isNativeARGB && bytesPerRow == width * 4
        let canvas = cairoLayout
            ? Canvas(width: width, height: height, memory: data.assumingMemoryBound(to: UInt8.self), bytesPerRow: bytesPerRow,
                     opaque: format.alphaInfo == 6)
            : Canvas(width: width, height: height)
        guard let canvas else { return nil }
        self.width = width
        self.height = height
        self.bytesPerRow = bytesPerRow
        self.format = format
        self.space = ObjCRuntime.retain(space)!
        self.data = data
        self.ownsData = ownsData
        self.canvas = canvas
        pdf = nil
        direct = cairoLayout
        // Bytes in the order named (kCGBitmapByteOrderDefault or 32Big).
        let natural = format.byteOrder == 0 || format.byteOrder == 0x4000
        if format.bitsPerComponent == 8, format.colorComponents == 3, format.bitsPerPixel == 32, natural {
            layout = [1, 5].contains(format.alphaInfo) ? .rgba : [2, 6].contains(format.alphaInfo) ? .argb : .other
        } else if format.bitsPerComponent == 8, format.bitsPerPixel == 8, format.alphaInfo == 7 {
            layout = .alphaOnly
        } else if format.bitsPerComponent == 8, format.bitsPerPixel == 8, format.colorComponents == 1, format.alphaInfo == 0 {
            layout = .gray
        } else {
            layout = .other
        }
    }

    /// A callback context uses Silica for path construction and state. Its
    /// drawing is sent to the delegate rather than to bitmap memory.
    init?(delegate: Ref, space: Ref) {
        guard let canvas = Canvas(width: 1, height: 1), let memory = malloc(1) else { return nil }
        width = 0; height = 0; bytesPerRow = 0
        format = PixelFormat(bitsPerComponent: 8, bitsPerPixel: 32, colorComponents: 3, bitmapInfo: 2)
        self.space = ObjCRuntime.retain(space)!
        self.data = memory
        ownsData = true
        self.canvas = canvas
        pdf = nil
        direct = true
        layout = .other
        self.delegate = DelegateDrawingContext(delegate)
    }

    /// A PDF context: the writer's pages are its canvases. It has no
    /// memory of its own.
    init(pdf writer: PDFWriter, canvas: Canvas, space: Ref) {
        width = canvas.width
        height = canvas.height
        bytesPerRow = 0
        format = PixelFormat(bitsPerComponent: 8, bitsPerPixel: 32, colorComponents: 3, bitmapInfo: 2)
        self.space = ObjCRuntime.retain(space)!
        data = malloc(1)!
        ownsData = true
        self.canvas = canvas
        pdf = writer
        direct = true
        layout = .other
    }

    deinit {
        pdf?.close()
        onRelease?()
        ObjCRuntime.release(space)
        if ownsData { free(data) }
        free(mirror)
        free(scratch)
    }

    /// Reset the path, clipping, graphics state and state stack while
    /// preserving the destination's existing pixels or PDF page.
    func resetState() {
        canvas.flush()
        let replacement: Canvas?
        if delegate != nil {
            replacement = Canvas(width: 1, height: 1)
        } else if pdf != nil {
            replacement = Canvas(surface: canvas.surface, width: canvas.width, height: canvas.height)
        } else if direct {
            replacement = Canvas(width: width, height: height, memory: data.assumingMemoryBound(to: UInt8.self),
                                 bytesPerRow: bytesPerRow, opaque: format.alphaInfo == 6)
        } else {
            replacement = Canvas(width: width, height: height)
        }
        guard let replacement else { return }
        canvas = replacement
        free(mirror); mirror = nil
        free(scratch); scratch = nil
        extended = ExtendedGraphicsState()
        graphicsSnapshot = nil
        delegateOptions = DelegateGraphicsOptions()
        savedDelegateOptions.removeAll()
        delegate?.reset()
    }

    /// Runs a painting operation, with the memory and the canvas in step.
    func paint(_ body: (Canvas) -> Void) {
        // A PDF context draws on its pages alone.
        if let pdf {
            if pdf.pageOpen { body(canvas) }
            return
        }
        if direct {
            canvas.markDirty()
            body(canvas)
            canvas.flush()
            return
        }
        load()
        body(canvas)
        store()
    }

    /// A row of memory as a row of the canvas, whose pixels are premultiplied
    /// 0xAARRGGBB words in the machine's byte order.
    private func convert(row source: UnsafeRawPointer, to pixels: UnsafeMutableRawPointer) {
        let opaque: UInt32 = format.alphaInfo == 5 || format.alphaInfo == 6 ? 0xFF00_0000 : 0
        switch layout {
        case .rgba:
            // R, G, B, A in memory is 0xAABBGGRR read little-endian: red and
            // blue change places.
            for x in 0..<width {
                let v = UInt32(littleEndian: source.loadUnaligned(fromByteOffset: x * 4, as: UInt32.self))
                pixels.storeBytes(of: (v & 0xFF00_FF00) | ((v & 0xFF) << 16) | ((v >> 16) & 0xFF) | opaque, toByteOffset: x * 4, as: UInt32.self)
            }
        case .argb:
            // A, R, G, B in memory is 0xAARRGGBB read big-endian.
            for x in 0..<width {
                let v = UInt32(bigEndian: source.loadUnaligned(fromByteOffset: x * 4, as: UInt32.self))
                pixels.storeBytes(of: v | opaque, toByteOffset: x * 4, as: UInt32.self)
            }
        case .alphaOnly:
            for x in 0..<width {
                pixels.storeBytes(of: UInt32(source.load(fromByteOffset: x, as: UInt8.self)) << 24, toByteOffset: x * 4, as: UInt32.self)
            }
        case .gray:
            for x in 0..<width {
                let y = UInt32(source.load(fromByteOffset: x, as: UInt8.self))
                pixels.storeBytes(of: 0xFF00_0000 | y << 16 | y << 8 | y, toByteOffset: x * 4, as: UInt32.self)
            }
        case .other:
            for x in 0..<width {
                let (r, g, b, a) = format.read(source + x * format.bytesPerPixel)
                let word = UInt32(a) << 24 | UInt32(r) << 16 | UInt32(g) << 8 | UInt32(b)
                pixels.storeBytes(of: word, toByteOffset: x * 4, as: UInt32.self)
            }
        }
    }

    /// A row of the canvas as a row of memory.
    private func convert(row pixels: UnsafeRawPointer, toMemory target: UnsafeMutableRawPointer) {
        let opaque: UInt32 = format.alphaInfo == 5 || format.alphaInfo == 6 ? 0xFF00_0000 : 0
        switch layout {
        case .rgba:
            for x in 0..<width {
                let v = pixels.load(fromByteOffset: x * 4, as: UInt32.self)
                let word = (v & 0xFF00_FF00) | ((v & 0xFF) << 16) | ((v >> 16) & 0xFF) | opaque
                target.storeBytes(of: word.littleEndian, toByteOffset: x * 4, as: UInt32.self)
            }
        case .argb:
            for x in 0..<width {
                let v = pixels.load(fromByteOffset: x * 4, as: UInt32.self) | opaque
                target.storeBytes(of: v.bigEndian, toByteOffset: x * 4, as: UInt32.self)
            }
        case .alphaOnly:
            for x in 0..<width {
                target.storeBytes(of: UInt8(pixels.load(fromByteOffset: x * 4, as: UInt32.self) >> 24), toByteOffset: x, as: UInt8.self)
            }
        case .gray:
            for x in 0..<width {
                let v = pixels.load(fromByteOffset: x * 4, as: UInt32.self)
                let (r, g, b) = ((v >> 16) & 0xFF, (v >> 8) & 0xFF, v & 0xFF)
                target.storeBytes(of: UInt8((r * 299 + g * 587 + b * 114 + 500) / 1000), toByteOffset: x, as: UInt8.self)
            }
        case .other:
            for x in 0..<width {
                let v = pixels.load(fromByteOffset: x * 4, as: UInt32.self)
                format.write((UInt8(truncatingIfNeeded: v >> 16), UInt8(truncatingIfNeeded: v >> 8), UInt8(truncatingIfNeeded: v),
                              UInt8(truncatingIfNeeded: v >> 24)), to: target + x * format.bytesPerPixel)
            }
        }
    }

    /// Memory to canvas: the rows that are not as the mirror has them, and
    /// every row the first time.
    private func load() {
        let rowBytes = width * format.bytesPerPixel
        let first = mirror == nil
        if first {
            mirror = malloc(max(rowBytes * height, 1))
            scratch = malloc(max(rowBytes, 1))
        }
        guard let mirror else { return }
        _ = canvas.withPixels { pixels, stride in
            for row in 0..<height {
                let source = UnsafeRawPointer(data + row * bytesPerRow), kept = mirror + row * rowBytes
                guard first || memcmp(source, kept, rowBytes) != 0 else { continue }
                convert(row: source, to: UnsafeMutableRawPointer(pixels + row * stride))
                memcpy(kept, source, rowBytes)
            }
        }
    }

    /// Canvas to memory: the rows whose pixels are no longer what memory
    /// has.
    private func store() {
        let rowBytes = width * format.bytesPerPixel
        guard let mirror, let scratch else { return }
        _ = canvas.withPixels { pixels, stride in
            for row in 0..<height {
                convert(row: UnsafeRawPointer(pixels + row * stride), toMemory: scratch)
                let kept = mirror + row * rowBytes
                guard memcmp(scratch, kept, rowBytes) != 0 else { continue }
                memcpy(data + row * bytesPerRow, scratch, rowBytes)
                memcpy(kept, scratch, rowBytes)
            }
        }
    }
}

@ObjCClass("CGContext")
public final class CGContextObject: NSObject {
    static let states = StateTable<ContextState>()

    @ObjCMethod("dealloc")
    func dealloc() {
        CGContextObject.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: CGContextObject.objCClass.pointer)
    }

    @ObjCMethod("_cfTypeID") func cfTypeID() -> UInt { TypeIDs.context }
}

enum Contexts {
    static func state(_ context: Ref?) -> ContextState? { CGContextObject.states[context] }

    /// A bitmap context's state; nil for a PDF context, which has no bitmap.
    static func bitmap(_ context: Ref?) -> ContextState? { state(context).flatMap { $0.pdf == nil && $0.delegate == nil ? $0 : nil } }

    /// The canvas, for state changes that need no painting.
    static func canvas(_ context: Ref?) -> Canvas? { state(context)?.canvas }

    static func paint(_ context: Ref?, _ body: (Canvas) -> Void) { state(context)?.paint(body) }
}

@c(_CGContextGetTypeID) public func CGContextGetTypeID() -> UInt { TypeIDs.context }

/// With no data, the context allocates zeroed memory; with no row length,
/// rows are padded to 32 bytes.
@c(_CGBitmapContextCreate)
public func CGBitmapContextCreate(_ data: UnsafeMutableRawPointer?, _ width: Int, _ height: Int, _ bitsPerComponent: Int,
                                  _ bytesPerRow: Int, _ space: Ref?, _ bitmapInfo: UInt32) -> Ref? {
    let alpha = bitmapInfo & 0x1f
    // A context of alpha alone (kCGImageAlphaOnly) has no colors, and is
    // made with no color space: a mask that text is drawn into for a
    // texture. Its state keeps a gray space, which is never read.
    let alphaOnly = alpha == 7
    let stand = alphaOnly && space == nil ? CGColorSpaceCreateDeviceGray() : nil
    defer { if let stand { ObjCRuntime.release(stand) } }
    guard width > 0, height > 0, let space = space ?? stand, let spaceState = ColorSpaces.state(space) else { return nil }
    let colorComponents = alphaOnly ? 0 : spaceState.components
    let channels = colorComponents + (alpha == 0 ? 0 : 1)
    let format = PixelFormat(bitsPerComponent: bitsPerComponent, bitsPerPixel: channels * bitsPerComponent,
                             colorComponents: colorComponents, bitmapInfo: bitmapInfo)
    guard bitsPerComponent == 8, format.isSupported, alpha != 3, alpha != 4 else { return nil }
    let (minimum, rowOverflowed) = width.multipliedReportingOverflow(by: format.bytesPerPixel)
    guard !rowOverflowed, minimum <= Int.max - 31 else { return nil }
    let rowBytes = bytesPerRow > 0 ? bytesPerRow : (minimum + 31) / 32 * 32
    guard rowBytes >= minimum else { return nil }
    // A bitmap too big for the address space, as a long document's layer
    // can be in a 32-bit process, is no context, as on Darwin: its size
    // overflows, or there is no memory for it.
    let (byteCount, overflowed) = rowBytes.multipliedReportingOverflow(by: height)
    guard !overflowed, let memory = data ?? calloc(byteCount, 1) else { return nil }
    guard let state = ContextState(width: width, height: height, bytesPerRow: rowBytes, format: format, space: space, data: memory,
                                   ownsData: data == nil) else {
        if data == nil { free(memory) }
        return nil
    }
    return makeObject(CGContextObject.objCClass, CGContextObject.states, state)
}

@c(_CGBitmapContextCreateWithData)
public func CGBitmapContextCreateWithData(_ data: UnsafeMutableRawPointer?, _ width: Int, _ height: Int, _ bitsPerComponent: Int,
                                          _ bytesPerRow: Int, _ space: Ref?, _ bitmapInfo: UInt32, _ release: UnsafeRawPointer?,
                                          _ info: UnsafeMutableRawPointer?) -> Ref? {
    CGBitmapContextCreate(data, width, height, bitsPerComponent, bytesPerRow, space, bitmapInfo)
}

@c(_CGBitmapContextGetData) public func CGBitmapContextGetData(_ context: Ref?) -> UnsafeMutableRawPointer? { Contexts.bitmap(context)?.data }
@c(_CGBitmapContextGetWidth) public func CGBitmapContextGetWidth(_ context: Ref?) -> Int { Contexts.bitmap(context)?.width ?? 0 }
@c(_CGBitmapContextGetHeight) public func CGBitmapContextGetHeight(_ context: Ref?) -> Int { Contexts.bitmap(context)?.height ?? 0 }
@c(_CGBitmapContextGetBytesPerRow) public func CGBitmapContextGetBytesPerRow(_ context: Ref?) -> Int { Contexts.bitmap(context)?.bytesPerRow ?? 0 }
@c(_CGBitmapContextGetBitsPerComponent) public func CGBitmapContextGetBitsPerComponent(_ context: Ref?) -> Int { Contexts.bitmap(context)?.format.bitsPerComponent ?? 0 }
@c(_CGBitmapContextGetBitsPerPixel) public func CGBitmapContextGetBitsPerPixel(_ context: Ref?) -> Int { Contexts.bitmap(context)?.format.bitsPerPixel ?? 0 }
/// None for a context of alpha alone.
@c(_CGBitmapContextGetColorSpace) public func CGBitmapContextGetColorSpace(_ context: Ref?) -> Ref? {
    guard let state = Contexts.bitmap(context), state.format.alphaInfo != 7 else { return nil }
    return state.space
}
@c(_CGBitmapContextGetAlphaInfo) public func CGBitmapContextGetAlphaInfo(_ context: Ref?) -> UInt32 { Contexts.bitmap(context)?.format.alphaInfo ?? 0 }
@c(_CGBitmapContextGetBitmapInfo) public func CGBitmapContextGetBitmapInfo(_ context: Ref?) -> UInt32 { Contexts.bitmap(context)?.format.bitmapInfo ?? 0 }

/// A copy of the contents, in the context's format.
@c(_CGBitmapContextCreateImage)
public func CGBitmapContextCreateImage(_ context: Ref?) -> Ref? {
    guard let state = Contexts.bitmap(context) else { return nil }
    state.canvas.flush()
    let bytes = Array(UnsafeRawBufferPointer(start: state.data, count: state.bytesPerRow * state.height))
    let provider = DataProviders.make(bytes)
    defer { ObjCRuntime.release(provider) }
    return makeObject(CGImageObject.objCClass, CGImageObject.states,
                      ImageState(width: state.width, height: state.height, format: state.format, bytesPerRow: state.bytesPerRow,
                                 space: state.space, provider: provider))
}

@c(_CGContextRetain) public func CGContextRetain(_ context: Ref?) -> Ref? { ObjCRuntime.retain(context) }
@c(_CGContextRelease) public func CGContextRelease(_ context: Ref?) { ObjCRuntime.release(context) }
@c(_CGContextFlush) public func CGContextFlush(_ context: Ref?) { Contexts.canvas(context)?.flush() }
@c(_CGContextSynchronize) public func CGContextSynchronize(_ context: Ref?) { Contexts.canvas(context)?.flush() }

// MARK: Graphics state

@c(_CGContextResetState) public func CGContextResetState(_ context: Ref?) { Contexts.state(context)?.resetState() }

@c(_CGContextSaveGState)
public func CGContextSaveGState(_ context: Ref?) {
    guard let state = Contexts.state(context) else { return }
    state.canvas.save()
    state.extended.save()
    state.delegate?.save()
    state.savedDelegateOptions.append(state.delegateOptions)
}

@c(_CGContextRestoreGState)
public func CGContextRestoreGState(_ context: Ref?) {
    guard let state = Contexts.state(context) else { return }
    state.canvas.restore()
    state.extended.restore()
    state.delegate?.restore()
    if let previous = state.savedDelegateOptions.popLast() { state.delegateOptions = previous }
}

@DarwinC("_CGContextSetRGBFillColor")
public func CGContextSetRGBFillColor(_ context: Ref?, _ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat) {
    Contexts.canvas(context)?.setFill(Double(r), Double(g), Double(b), Double(a))
}

@DarwinC("_CGContextSetRGBStrokeColor")
public func CGContextSetRGBStrokeColor(_ context: Ref?, _ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat) {
    Contexts.canvas(context)?.setStroke(Double(r), Double(g), Double(b), Double(a))
}

@DarwinC("_CGContextSetGrayFillColor")
public func CGContextSetGrayFillColor(_ context: Ref?, _ gray: CGFloat, _ a: CGFloat) { Contexts.canvas(context)?.setFill(Double(gray), Double(gray), Double(gray), Double(a)) }

@DarwinC("_CGContextSetGrayStrokeColor")
public func CGContextSetGrayStrokeColor(_ context: Ref?, _ gray: CGFloat, _ a: CGFloat) { Contexts.canvas(context)?.setStroke(Double(gray), Double(gray), Double(gray), Double(a)) }

@c(_CGContextSetFillColorWithColor)
public func CGContextSetFillColorWithColor(_ context: Ref?, _ color: Ref?) {
    guard let color = Colors.state(color) else { return }
    let c = color.rgba
    Contexts.canvas(context)?.setFill(c.0, c.1, c.2, c.3)
}

@c(_CGContextSetStrokeColorWithColor)
public func CGContextSetStrokeColorWithColor(_ context: Ref?, _ color: Ref?) {
    guard let color = Colors.state(color) else { return }
    let c = color.rgba
    Contexts.canvas(context)?.setStroke(c.0, c.1, c.2, c.3)
}

/// Components in the context's fill color space; with three or four, RGB(A).
@c(_CGContextSetFillColor)
public func CGContextSetFillColor(_ context: Ref?, _ components: UnsafePointer<CGFloat>?) {
    guard let components else { return }
    Contexts.canvas(context)?.setFill(Double(components[0]), Double(components[1]), Double(components[2]), Double(components[3]))
}

@c(_CGContextSetStrokeColor)
public func CGContextSetStrokeColor(_ context: Ref?, _ components: UnsafePointer<CGFloat>?) {
    guard let components else { return }
    Contexts.canvas(context)?.setStroke(Double(components[0]), Double(components[1]), Double(components[2]), Double(components[3]))
}

@c(_CGContextSetFillColorSpace) public func CGContextSetFillColorSpace(_ context: Ref?, _ space: Ref?) {
    Contexts.canvas(context)?.setFillColorSpace(ColorSpaces.state(space))
}
@c(_CGContextSetStrokeColorSpace) public func CGContextSetStrokeColorSpace(_ context: Ref?, _ space: Ref?) {
    Contexts.canvas(context)?.setStrokeColorSpace(ColorSpaces.state(space))
}

@DarwinC("_CGContextSetAlpha") public func CGContextSetAlpha(_ context: Ref?, _ alpha: CGFloat) { Contexts.canvas(context)?.alpha = Double(alpha) }
@DarwinC("_CGContextSetLineWidth") public func CGContextSetLineWidth(_ context: Ref?, _ width: CGFloat) { Contexts.canvas(context)?.lineWidth = Double(width) }
@c(_CGContextSetLineCap) public func CGContextSetLineCap(_ context: Ref?, _ cap: Int32) { Contexts.canvas(context)?.setLineCap(cap) }
@c(_CGContextSetLineJoin) public func CGContextSetLineJoin(_ context: Ref?, _ join: Int32) { Contexts.canvas(context)?.setLineJoin(join) }
@DarwinC("_CGContextSetMiterLimit") public func CGContextSetMiterLimit(_ context: Ref?, _ limit: CGFloat) { Contexts.canvas(context)?.setMiterLimit(Double(limit)) }
@DarwinC("_CGContextSetFlatness") public func CGContextSetFlatness(_ context: Ref?, _ flatness: CGFloat) { Contexts.canvas(context)?.setFlatness(Double(flatness)) }

@DarwinC("_CGContextSetLineDash")
public func CGContextSetLineDash(_ context: Ref?, _ phase: CGFloat, _ lengths: UnsafePointer<CGFloat>?, _ count: Int) {
    let pattern = lengths.map { UnsafeBufferPointer(start: $0, count: count).map { Double($0) } } ?? []
    Contexts.canvas(context)?.setLineDash(phase: Double(phase), lengths: pattern)
}

@c(_CGContextSetShouldAntialias) public func CGContextSetShouldAntialias(_ context: Ref?, _ value: Bool) { Contexts.canvas(context)?.setAntialias(value) }
@c(_CGContextSetAllowsAntialiasing) public func CGContextSetAllowsAntialiasing(_ context: Ref?, _ value: Bool) {
    Contexts.state(context)?.delegate?.renderingState.storeBytes(of: value ? UInt8(1) : UInt8(0), toByteOffset: 0x51, as: UInt8.self)
}
@c(_CGContextGetAllowsDithering) public func CGContextGetAllowsDithering(_ context: Ref?) -> Bool { Contexts.state(context)?.allowsDithering ?? false }
@c(_CGContextSetAllowsDithering) public func CGContextSetAllowsDithering(_ context: Ref?, _ value: Bool) { Contexts.state(context)?.allowsDithering = value }
@c(_CGContextSetBlendMode) public func CGContextSetBlendMode(_ context: Ref?, _ mode: Int32) { Contexts.canvas(context)?.setBlendMode(mode) }

// The legacy composite operations have AppKit's ordering.
private let compositeBlendModes: [Int32] = [16, 17, 0, 18, 19, 20, 21, 22, 23, 24, 25, 26, 0, 27]

@c(_CGContextGetCompositeOperation)
public func CGContextGetCompositeOperation(_ context: Ref?) -> Int32 {
    let blend = Contexts.canvas(context)?.blendMode ?? 0
    return Int32(compositeBlendModes.firstIndex(of: blend) ?? 2)
}

@c(_CGContextSetCompositeOperation)
public func CGContextSetCompositeOperation(_ context: Ref?, _ operation: Int32) {
    guard compositeBlendModes.indices.contains(Int(operation)) else { return }
    CGContextSetBlendMode(context, compositeBlendModes[Int(operation)])
}

@c(_CGContextSetInterpolationQuality) public func CGContextSetInterpolationQuality(_ context: Ref?, _ quality: Int32) {
    Contexts.state(context)?.delegateOptions.interpolation = quality
}
@c(_CGContextGetInterpolationQuality) public func CGContextGetInterpolationQuality(_ context: Ref?) -> Int32 {
    Contexts.state(context)?.delegateOptions.interpolation ?? 0
}

@DarwinC("_CGContextSetShadowWithColor")
public func CGContextSetShadowWithColor(_ context: Ref?, _ offset: CGSize, _ blur: CGFloat, _ color: Ref?) {
    let c = Colors.state(color)?.rgba ?? (0, 0, 0, 0)
    Contexts.canvas(context)?.setShadow(dx: Double(offset.width), dy: Double(offset.height), blur: Double(blur), color: c)
}

@DarwinC("_CGContextSetShadow")
public func CGContextSetShadow(_ context: Ref?, _ offset: CGSize, _ blur: CGFloat) {
    Contexts.canvas(context)?.setShadow(dx: Double(offset.width), dy: Double(offset.height), blur: Double(blur), color: (0, 0, 0, 1.0 / 3))
}

// MARK: Transforms

@DarwinC("_CGContextConcatCTM")
public func CGContextConcatCTM(_ context: Ref?, _ t: CGAffineTransform) { Contexts.canvas(context)?.concat(Double(t.a), Double(t.b), Double(t.c), Double(t.d), Double(t.tx), Double(t.ty)) }

/// Replaces the user transform while retaining the renderer's device transform.
@DarwinC("_CGContextSetCTM")
public func CGContextSetCTM(_ context: Ref?, _ transform: CGAffineTransform) {
    let current = CGContextGetCTM(context)
    guard current.a * current.d != current.b * current.c else { return }
    CGContextConcatCTM(context, inverted(current))
    CGContextConcatCTM(context, transform)
}

@DarwinC("_CGContextTranslateCTM") public func CGContextTranslateCTM(_ context: Ref?, _ tx: CGFloat, _ ty: CGFloat) { Contexts.canvas(context)?.translate(Double(tx), Double(ty)) }
@DarwinC("_CGContextScaleCTM") public func CGContextScaleCTM(_ context: Ref?, _ sx: CGFloat, _ sy: CGFloat) { Contexts.canvas(context)?.scale(Double(sx), Double(sy)) }
@DarwinC("_CGContextRotateCTM") public func CGContextRotateCTM(_ context: Ref?, _ angle: CGFloat) { Contexts.canvas(context)?.rotate(Double(angle)) }

/// Bitmap contexts and PDF pages begin with one user unit per point.
/// The bitmap row flip belongs to the device transform, and later user
/// translations and scales affect only the current CTM.
@DarwinC("_CGContextGetBaseCTM")
public func CGContextGetBaseCTM(_ context: Ref?) -> CGAffineTransform {
    if let delegate = Contexts.state(context)?.delegate { return delegate.baseTransform.pointee }
    return CGAffineTransform(a: 1, b: 0, c: 0, d: 1, tx: 0, ty: 0)
}

@DarwinC("_CGContextGetCTM")
public func CGContextGetCTM(_ context: Ref?) -> CGAffineTransform {
    guard let m = Contexts.canvas(context)?.ctm else { return CGAffineTransform(a: 1, b: 0, c: 0, d: 1, tx: 0, ty: 0) }
    return CGAffineTransform(a: CGFloat(m.a), b: CGFloat(m.b), c: CGFloat(m.c), d: CGFloat(m.d), tx: CGFloat(m.tx), ty: CGFloat(m.ty))
}

// MARK: User and device space

/// User space to device space: the CTM, then a bitmap context's rows from
/// the top, as its pixels are, which a PDF context's points aren't.
@DarwinC("_CGContextGetUserSpaceToDeviceSpaceTransform")
public func CGContextGetUserSpaceToDeviceSpaceTransform(_ context: Ref?) -> CGAffineTransform {
    guard let state = Contexts.state(context) else { return CGAffineTransform(a: 1, b: 0, c: 0, d: 1, tx: 0, ty: 0) }
    let m = CGContextGetCTM(context)
    guard state.pdf == nil else { return m }
    let height = CGFloat(state.height)
    return CGAffineTransform(a: m.a, b: -m.b, c: m.c, d: -m.d, tx: m.tx, ty: height - m.ty)
}

private func apply(_ t: CGAffineTransform, _ x: CGFloat, _ y: CGFloat) -> CGPoint {
    CGPoint(x: t.a * x + t.c * y + t.tx, y: t.b * x + t.d * y + t.ty)
}

private func inverted(_ t: CGAffineTransform) -> CGAffineTransform {
    let determinant = t.a * t.d - t.b * t.c
    guard determinant != 0 else { return t }
    let (a, b, c, d) = (t.d / determinant, -t.b / determinant, -t.c / determinant, t.a / determinant)
    return CGAffineTransform(a: a, b: b, c: c, d: d, tx: -(a * t.tx + c * t.ty), ty: -(b * t.tx + d * t.ty))
}

/// The rectangle that bounds the transformed corners.
private func bounds(_ t: CGAffineTransform, _ rect: CGRect) -> CGRect {
    let (x, y, w, h) = (rect.origin.x, rect.origin.y, rect.size.width, rect.size.height)
    let corners = [apply(t, x, y), apply(t, x + w, y), apply(t, x, y + h), apply(t, x + w, y + h)]
    let minX = corners.map(\.x).min()!, maxX = corners.map(\.x).max()!
    let minY = corners.map(\.y).min()!, maxY = corners.map(\.y).max()!
    return CGRect(origin: CGPoint(x: minX, y: minY), size: CGSize(width: maxX - minX, height: maxY - minY))
}

/// The transform there is for a context; none (the point as it is) without one.
private func deviceTransform(_ context: Ref?) -> CGAffineTransform? {
    Contexts.state(context) == nil ? nil : CGContextGetUserSpaceToDeviceSpaceTransform(context)
}

@DarwinC("_CGContextConvertPointToDeviceSpace")
public func CGContextConvertPointToDeviceSpace(_ context: Ref?, _ point: CGPoint) -> CGPoint {
    deviceTransform(context).map { apply($0, point.x, point.y) } ?? point
}

@DarwinC("_CGContextConvertPointToUserSpace")
public func CGContextConvertPointToUserSpace(_ context: Ref?, _ point: CGPoint) -> CGPoint {
    deviceTransform(context).map { apply(inverted($0), point.x, point.y) } ?? point
}

@DarwinC("_CGContextConvertSizeToDeviceSpace")
public func CGContextConvertSizeToDeviceSpace(_ context: Ref?, _ size: CGSize) -> CGSize {
    guard let t = deviceTransform(context) else { return size }
    return CGSize(width: t.a * size.width + t.c * size.height, height: t.b * size.width + t.d * size.height)
}

@DarwinC("_CGContextConvertSizeToUserSpace")
public func CGContextConvertSizeToUserSpace(_ context: Ref?, _ size: CGSize) -> CGSize {
    guard let t = deviceTransform(context).map(inverted) else { return size }
    return CGSize(width: t.a * size.width + t.c * size.height, height: t.b * size.width + t.d * size.height)
}

@DarwinC("_CGContextConvertRectToDeviceSpace")
public func CGContextConvertRectToDeviceSpace(_ context: Ref?, _ rect: CGRect) -> CGRect {
    deviceTransform(context).map { bounds($0, rect) } ?? rect
}

@DarwinC("_CGContextConvertRectToUserSpace")
public func CGContextConvertRectToUserSpace(_ context: Ref?, _ rect: CGRect) -> CGRect {
    deviceTransform(context).map { bounds(inverted($0), rect) } ?? rect
}

// MARK: Paths

@c(_CGContextBeginPath) public func CGContextBeginPath(_ context: Ref?) { Contexts.canvas(context)?.beginPath() }
@c(_CGContextClosePath) public func CGContextClosePath(_ context: Ref?) { Contexts.canvas(context)?.closePath() }
@DarwinC("_CGContextMoveToPoint") public func CGContextMoveToPoint(_ context: Ref?, _ x: CGFloat, _ y: CGFloat) { Contexts.canvas(context)?.move(Double(x), Double(y)) }
@DarwinC("_CGContextAddLineToPoint") public func CGContextAddLineToPoint(_ context: Ref?, _ x: CGFloat, _ y: CGFloat) { Contexts.canvas(context)?.line(Double(x), Double(y)) }

@DarwinC("_CGContextAddCurveToPoint")
public func CGContextAddCurveToPoint(_ context: Ref?, _ c1x: CGFloat, _ c1y: CGFloat, _ c2x: CGFloat, _ c2y: CGFloat, _ x: CGFloat, _ y: CGFloat) {
    Contexts.canvas(context)?.curve(Double(c1x), Double(c1y), Double(c2x), Double(c2y), Double(x), Double(y))
}

@DarwinC("_CGContextAddQuadCurveToPoint")
public func CGContextAddQuadCurveToPoint(_ context: Ref?, _ cx: CGFloat, _ cy: CGFloat, _ x: CGFloat, _ y: CGFloat) {
    Contexts.canvas(context)?.quad(Double(cx), Double(cy), Double(x), Double(y))
}

@DarwinC("_CGContextAddArc")
public func CGContextAddArc(_ context: Ref?, _ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, _ start: CGFloat, _ end: CGFloat, _ clockwise: Int32) {
    Contexts.canvas(context)?.arc(Double(x), Double(y), radius: Double(radius), start: Double(start), end: Double(end), clockwise: clockwise != 0)
}

@DarwinC("_CGContextAddArcToPoint")
public func CGContextAddArcToPoint(_ context: Ref?, _ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat, _ radius: CGFloat) {
    Contexts.canvas(context)?.arc(tangent1: Double(x1), Double(y1), tangent2: Double(x2), Double(y2), radius: Double(radius))
}

@DarwinC("_CGContextAddRect")
public func CGContextAddRect(_ context: Ref?, _ rect: CGRect) {
    let r = CGRectStandardize(rect)
    Contexts.canvas(context)?.rect(Double(r.origin.x), Double(r.origin.y), Double(r.size.width), Double(r.size.height))
}

@c(_CGContextAddRects)
public func CGContextAddRects(_ context: Ref?, _ rects: UnsafePointer<CGRect>?, _ count: Int) {
    for index in 0..<count { CGContextAddRect(context, rects![index]) }
}

@DarwinC("_CGContextAddEllipseInRect")
public func CGContextAddEllipseInRect(_ context: Ref?, _ rect: CGRect) {
    let r = CGRectStandardize(rect)
    Contexts.canvas(context)?.ellipse(Double(r.origin.x), Double(r.origin.y), Double(r.size.width), Double(r.size.height))
}

@c(_CGContextAddLines)
public func CGContextAddLines(_ context: Ref?, _ points: UnsafePointer<CGPoint>?, _ count: Int) {
    guard let points, count > 0, let canvas = Contexts.canvas(context) else { return }
    canvas.move(Double(points[0].x), Double(points[0].y))
    for index in 1..<count { canvas.line(Double(points[index].x), Double(points[index].y)) }
}

@c(_CGContextAddPath)
public func CGContextAddPath(_ context: Ref?, _ path: Ref?) {
    guard let commands = Paths.state(path)?.commands else { return }
    Contexts.canvas(context)?.add(commands)
}

@c(_CGContextIsPathEmpty) public func CGContextIsPathEmpty(_ context: Ref?) -> Bool { Contexts.canvas(context)?.isPathEmpty ?? true }

@DarwinC("_CGContextGetPathCurrentPoint")
public func CGContextGetPathCurrentPoint(_ context: Ref?) -> CGPoint {
    let point = Contexts.canvas(context)?.currentPoint ?? (0, 0)
    return CGPoint(x: CGFloat(point.0), y: CGFloat(point.1))
}

@DarwinC("_CGContextGetPathBoundingBox")
public func CGContextGetPathBoundingBox(_ context: Ref?) -> CGRect {
    guard let canvas = Contexts.canvas(context), !canvas.isPathEmpty else {
        return CGRect(origin: CGPoint(x: .infinity, y: .infinity), size: CGSize(width: 0, height: 0))
    }
    let b = canvas.pathBounds
    return CGRect(origin: CGPoint(x: CGFloat(b.0), y: CGFloat(b.1)), size: CGSize(width: CGFloat(b.2), height: CGFloat(b.3)))
}

@DarwinC("_CGContextPathContainsPoint")
public func CGContextPathContainsPoint(_ context: Ref?, _ point: CGPoint, _ mode: Int32) -> Bool {
    Contexts.canvas(context)?.pathContains(Double(point.x), Double(point.y), evenOdd: mode == 1 || mode == 4) ?? false
}

// MARK: Painting

@c(_CGContextFillPath) public func CGContextFillPath(_ context: Ref?) { CGContextDrawPath(context, 0) }
@c(_CGContextEOFillPath) public func CGContextEOFillPath(_ context: Ref?) { CGContextDrawPath(context, 1) }
@c(_CGContextStrokePath) public func CGContextStrokePath(_ context: Ref?) { CGContextDrawPath(context, 2) }
@c(_CGContextDrawPath) public func CGContextDrawPath(_ context: Ref?, _ mode: Int32) {
    if let context, let state = Contexts.state(context), let delegate = state.delegate {
        let path = Paths.make(state.canvas.pathCommands)
        defer {
            ObjCRuntime.release(path)
            state.canvas.beginPath()
        }
        delegate.drawPath(context, mode: mode, path: path)
    } else {
        Contexts.paint(context) { $0.drawPath(mode) }
    }
}

@DarwinC("_CGContextFillRect")
public func CGContextFillRect(_ context: Ref?, _ rect: CGRect) {
    let r = CGRectStandardize(rect)
    if let context, let delegate = Contexts.state(context)?.delegate {
        let path = Paths.make(Paths.rect(r))
        defer { ObjCRuntime.release(path) }
        delegate.drawPath(context, mode: 0, path: path)
        return
    }
    Contexts.paint(context) { canvas in
        canvas.beginPath()
        canvas.rect(Double(r.origin.x), Double(r.origin.y), Double(r.size.width), Double(r.size.height))
        canvas.fillPath(evenOdd: false)
    }
}

@c(_CGContextFillRects)
public func CGContextFillRects(_ context: Ref?, _ rects: UnsafePointer<CGRect>?, _ count: Int) {
    for index in 0..<count { CGContextFillRect(context, rects![index]) }
}

@DarwinC("_CGContextStrokeRect")
public func CGContextStrokeRect(_ context: Ref?, _ rect: CGRect) {
    let r = CGRectStandardize(rect)
    if let context, let delegate = Contexts.state(context)?.delegate {
        let path = Paths.make(Paths.rect(r))
        defer { ObjCRuntime.release(path) }
        delegate.drawPath(context, mode: 2, path: path)
        return
    }
    Contexts.paint(context) { canvas in
        canvas.beginPath()
        canvas.rect(Double(r.origin.x), Double(r.origin.y), Double(r.size.width), Double(r.size.height))
        canvas.strokePath()
    }
}

@DarwinC("_CGContextStrokeRectWithWidth")
public func CGContextStrokeRectWithWidth(_ context: Ref?, _ rect: CGRect, _ width: CGFloat) {
    guard let canvas = Contexts.canvas(context) else { return }
    canvas.save()
    canvas.lineWidth = Double(width)
    CGContextStrokeRect(context, rect)
    canvas.restore()
}

@DarwinC("_CGContextFillEllipseInRect")
public func CGContextFillEllipseInRect(_ context: Ref?, _ rect: CGRect) {
    let r = CGRectStandardize(rect)
    Contexts.paint(context) { canvas in
        canvas.beginPath()
        canvas.ellipse(Double(r.origin.x), Double(r.origin.y), Double(r.size.width), Double(r.size.height))
        canvas.fillPath(evenOdd: false)
    }
}

@DarwinC("_CGContextStrokeEllipseInRect")
public func CGContextStrokeEllipseInRect(_ context: Ref?, _ rect: CGRect) {
    let r = CGRectStandardize(rect)
    Contexts.paint(context) { canvas in
        canvas.beginPath()
        canvas.ellipse(Double(r.origin.x), Double(r.origin.y), Double(r.size.width), Double(r.size.height))
        canvas.strokePath()
    }
}

@c(_CGContextStrokeLineSegments)
public func CGContextStrokeLineSegments(_ context: Ref?, _ points: UnsafePointer<CGPoint>?, _ count: Int) {
    guard let points else { return }
    Contexts.paint(context) { canvas in
        canvas.beginPath()
        for index in stride(from: 0, to: count - 1, by: 2) {
            canvas.move(Double(points[index].x), Double(points[index].y))
            canvas.line(Double(points[index + 1].x), Double(points[index + 1].y))
        }
        canvas.strokePath()
    }
}

@DarwinC("_CGContextClearRect")
public func CGContextClearRect(_ context: Ref?, _ rect: CGRect) {
    let r = CGRectStandardize(rect)
    Contexts.paint(context) { $0.clear(Double(r.origin.x), Double(r.origin.y), Double(r.size.width), Double(r.size.height)) }
}

@c(_CGContextClip) public func CGContextClip(_ context: Ref?) {
    guard let context, let state = Contexts.state(context) else { return }
    state.delegate?.clipPath(context, mode: 0, commands: state.canvas.pathCommands)
    state.canvas.clip(evenOdd: false)
}
@c(_CGContextEOClip) public func CGContextEOClip(_ context: Ref?) {
    guard let context, let state = Contexts.state(context) else { return }
    state.delegate?.clipPath(context, mode: 1, commands: state.canvas.pathCommands)
    state.canvas.clip(evenOdd: true)
}

@DarwinC("_CGContextGetClipBoundingBox")
public func CGContextGetClipBoundingBox(_ context: Ref?) -> CGRect {
    if let delegate = Contexts.state(context)?.delegate {
        let bounds = delegate.clipStack?.rect ?? CGContextDelegateGetBounds(delegate.delegate)
        let transform = CGContextGetCTM(context)
        guard !CGRectIsNull(bounds), !CGRectIsInfinite(bounds), transform.a * transform.d != transform.b * transform.c else { return bounds }
        return CGRectApplyAffineTransform(bounds, inverted(transform))
    }
    guard let canvas = Contexts.canvas(context) else { return CGRect(origin: CGPoint(x: 0, y: 0), size: CGSize(width: 0, height: 0)) }
    let rect = canvas.clipBounds()
    let origin = CGPoint(x: CGFloat(rect.x), y: CGFloat(rect.y))
    let size = CGSize(width: CGFloat(rect.width), height: CGFloat(rect.height))
    return CGRect(origin: origin, size: size)
}

@DarwinC("_CGContextClipToRect")
public func CGContextClipToRect(_ context: Ref?, _ rect: CGRect) {
    guard let canvas = Contexts.canvas(context) else { return }
    let r = CGRectStandardize(rect)
    if let context { Contexts.state(context)?.delegate?.clipRect(context, rect: r) }
    canvas.beginPath()
    canvas.rect(Double(r.origin.x), Double(r.origin.y), Double(r.size.width), Double(r.size.height))
    canvas.clip(evenOdd: false)
}

/// The mask's alpha, or gray level, limits what is drawn until the
/// graphics state is restored.
@DarwinC("_CGContextClipToMask")
public func CGContextClipToMask(_ context: Ref?, _ rect: CGRect, _ mask: Ref?) {
    guard let canvas = Contexts.canvas(context), let image = Images.state(mask) else { return }
    let r = CGRectStandardize(rect)
    canvas.clipToMask(image, Double(r.origin.x), Double(r.origin.y), Double(r.size.width), Double(r.size.height))
}

@c(_CGContextClipToRects)
public func CGContextClipToRects(_ context: Ref?, _ rects: UnsafePointer<CGRect>?, _ count: Int) {
    guard let canvas = Contexts.canvas(context), let rects else { return }
    canvas.beginPath()
    for index in 0..<count {
        let r = CGRectStandardize(rects[index])
        canvas.rect(Double(r.origin.x), Double(r.origin.y), Double(r.size.width), Double(r.size.height))
    }
    if let context { Contexts.state(context)?.delegate?.clipPath(context, mode: 0, commands: canvas.pathCommands) }
    canvas.clip(evenOdd: false)
}

@DarwinC("_CGContextDrawImage")
public func CGContextDrawImage(_ context: Ref?, _ rect: CGRect, _ image: Ref?) {
    if let context, let image, let delegate = Contexts.state(context)?.delegate {
        delegate.drawImage(context, rect: rect, image: image)
        return
    }
    guard let image = Images.state(image) else { return }
    let r = CGRectStandardize(rect)
    // Nothing is drawn into no area, and scaling an image to it would
    // leave the context with a matrix it cannot draw under again.
    guard r.size.width > 0, r.size.height > 0 else { return }
    Contexts.paint(context) { $0.draw(image, Double(r.origin.x), Double(r.origin.y), Double(r.size.width), Double(r.size.height)) }
}

@c(_CGContextBeginTransparencyLayer)
public func CGContextBeginTransparencyLayer(_ context: Ref?, _ info: Ref?) { Contexts.canvas(context)?.beginLayer() }

@DarwinC("_CGContextBeginTransparencyLayerWithRect")
public func CGContextBeginTransparencyLayerWithRect(_ context: Ref?, _ rect: CGRect, _ info: Ref?) { Contexts.canvas(context)?.beginLayer() }

@c(_CGContextEndTransparencyLayer)
public func CGContextEndTransparencyLayer(_ context: Ref?) { Contexts.paint(context) { $0.endLayer() } }

// MARK: Text

/// The deprecated toy text calls, which UIKit-era code still makes.
@DarwinC("_CGContextSelectFont")
public func CGContextSelectFont(_ context: Ref?, _ name: UnsafePointer<CChar>?, _ size: CGFloat, _ encoding: Int32) {
    _ = Contexts.canvas(context)?.selectFont(name.map { String(cString: $0) } ?? "Helvetica", size: Double(size))
}

@DarwinC("_CGContextSetFontSize") public func CGContextSetFontSize(_ context: Ref?, _ size: CGFloat) { Contexts.canvas(context)?.setFontSize(Double(size)) }
@DarwinC("_CGContextSetCharacterSpacing") public func CGContextSetCharacterSpacing(_ context: Ref?, _ spacing: CGFloat) { Contexts.canvas(context)?.setCharacterSpacing(Double(spacing)) }
@c(_CGContextSetTextDrawingMode)
public func CGContextSetTextDrawingMode(_ context: Ref?, _ mode: Int32) { Contexts.canvas(context)?.setTextDrawingMode(mode) }

@DarwinC("_CGContextSetTextPosition")
public func CGContextSetTextPosition(_ context: Ref?, _ x: CGFloat, _ y: CGFloat) { Contexts.canvas(context)?.textPosition = (Double(x), Double(y)) }

@DarwinC("_CGContextGetTextPosition")
public func CGContextGetTextPosition(_ context: Ref?) -> CGPoint {
    let p = Contexts.canvas(context)?.textPosition ?? (0, 0)
    return CGPoint(x: CGFloat(p.0), y: CGFloat(p.1))
}

@DarwinC("_CGContextSetTextMatrix")
public func CGContextSetTextMatrix(_ context: Ref?, _ t: CGAffineTransform) { Contexts.canvas(context)?.setTextMatrix(Double(t.a), Double(t.b), Double(t.c), Double(t.d), Double(t.tx), Double(t.ty)) }

@c(_CGContextShowText)
public func CGContextShowText(_ context: Ref?, _ text: UnsafePointer<CChar>?, _ length: Int) {
    guard let text else { return }
    let string = String(decoding: UnsafeRawBufferPointer(start: text, count: length), as: UTF8.self)
    Contexts.paint(context) { $0.showText(string) }
}

@DarwinC("_CGContextShowTextAtPoint")
public func CGContextShowTextAtPoint(_ context: Ref?, _ x: CGFloat, _ y: CGFloat, _ text: UnsafePointer<CChar>?, _ length: Int) {
    CGContextSetTextPosition(context, x, y)
    CGContextShowText(context, text, length)
}

// MARK: - Paths

final class PathState: @unchecked Sendable {
    var commands: [PathCommand]

    init(_ commands: [PathCommand] = []) {
        self.commands = commands
    }

    var current: (Double, Double)? {
        var start: (Double, Double)?
        var point: (Double, Double)?
        for command in commands {
            switch command {
            case .move(let x, let y):
                start = (x, y)
                point = (x, y)
            case .line(let x, let y), .quad(_, _, let x, let y), .curve(_, _, _, _, let x, let y): point = (x, y)
            case .close: point = start
            }
        }
        return point
    }

    /// Every point, control points included, as CGPathGetBoundingBox counts them.
    var points: [(Double, Double)] {
        commands.flatMap { command -> [(Double, Double)] in
            switch command {
            case .move(let x, let y), .line(let x, let y): return [(x, y)]
            case .quad(let a, let b, let x, let y): return [(a, b), (x, y)]
            case .curve(let a, let b, let c, let d, let x, let y): return [(a, b), (c, d), (x, y)]
            case .close: return []
            }
        }
    }
}

@ObjCClass("CGPath")
public final class CGPathObject: NSObject {
    static let states = StateTable<PathState>()

    @ObjCMethod("dealloc")
    func dealloc() {
        CGPathObject.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: CGPathObject.objCClass.pointer)
    }

    @ObjCMethod("_cfTypeID") func cfTypeID() -> UInt { 80 }

    @ObjCMethod("isEqual:")
    func isEqual(_ other: NSObject?) -> Bool { Paths.state(other?.objcObject)?.commands == Paths.state(objcObject)?.commands }
}

enum Paths {
    static func state(_ path: Ref?) -> PathState? { CGPathObject.states[path] }
    static func make(_ commands: [PathCommand] = []) -> Ref { makeObject(CGPathObject.objCClass, CGPathObject.states, PathState(commands)) }

    /// A point through an optional transform.
    static func apply(_ t: UnsafePointer<CGAffineTransform>?, _ x: Double, _ y: Double) -> (Double, Double) {
        guard let t = t?.pointee else { return (x, y) }
        let a = Double(t.a), b = Double(t.b), c = Double(t.c), d = Double(t.d), tx = Double(t.tx), ty = Double(t.ty)
        return (a * x + c * y + tx, b * x + d * y + ty)
    }

    static func append(_ path: Ref?, _ t: UnsafePointer<CGAffineTransform>?, _ commands: [PathCommand]) {
        guard let state = state(path) else { return }
        for command in commands {
            switch command {
            case .move(let x, let y): let p = apply(t, x, y); state.commands.append(.move(p.0, p.1))
            case .line(let x, let y): let p = apply(t, x, y); state.commands.append(.line(p.0, p.1))
            case .quad(let a, let b, let x, let y):
                let c = apply(t, a, b), p = apply(t, x, y)
                state.commands.append(.quad(c.0, c.1, p.0, p.1))
            case .curve(let a, let b, let c, let d, let x, let y):
                let c1 = apply(t, a, b), c2 = apply(t, c, d), p = apply(t, x, y)
                state.commands.append(.curve(c1.0, c1.1, c2.0, c2.1, p.0, p.1))
            case .close: state.commands.append(.close)
            }
        }
    }

    /// An ellipse as four cubic curves, from the rect's right middle going
    /// counterclockwise, as CoreGraphics draws it.
    static func ellipse(_ r: CGRect) -> [PathCommand] {
        let k = 0.5522847498307936
        let x = Double(r.origin.x), y = Double(r.origin.y), w = Double(r.size.width), h = Double(r.size.height)
        let cx = x + w / 2, cy = y + h / 2
        let rx = w / 2, ry = h / 2
        return [.move(cx + rx, cy),
                .curve(cx + rx, cy + k * ry, cx + k * rx, cy + ry, cx, cy + ry),
                .curve(cx - k * rx, cy + ry, cx - rx, cy + k * ry, cx - rx, cy),
                .curve(cx - rx, cy - k * ry, cx - k * rx, cy - ry, cx, cy - ry),
                .curve(cx + k * rx, cy - ry, cx + rx, cy - k * ry, cx + rx, cy),
                .close]
    }

    static func rect(_ r: CGRect) -> [PathCommand] {
        let x = Double(r.origin.x), y = Double(r.origin.y), w = Double(r.size.width), h = Double(r.size.height)
        return [.move(x, y), .line(x + w, y), .line(x + w, y + h), .line(x, y + h), .close]
    }

    /// An arc as cubic curves of at most a quarter turn each.
    static func arc(_ cx: Double, _ cy: Double, _ radius: Double, _ start: Double, _ end: Double, clockwise: Bool,
                    hasCurrentPoint: Bool) -> [PathCommand] {
        var sweep = end - start
        if clockwise { if sweep > 0 { sweep -= 2 * .pi * (sweep / (2 * .pi)).rounded(.up) } }
        else if sweep < 0 { sweep += 2 * .pi * (-sweep / (2 * .pi)).rounded(.up) }
        let first = (cx + radius * cos(start), cy + radius * sin(start))
        var commands: [PathCommand] = [hasCurrentPoint ? .line(first.0, first.1) : .move(first.0, first.1)]
        let segments = max(1, Int((abs(sweep) / (.pi / 2)).rounded(.up)))
        let step = sweep / Double(segments)
        let k = 4.0 / 3.0 * tan(step / 4)
        var angle = start
        for _ in 0..<segments {
            let a1 = angle, a2 = angle + step
            let p1 = (cx + radius * cos(a1), cy + radius * sin(a1)), p2 = (cx + radius * cos(a2), cy + radius * sin(a2))
            commands.append(.curve(p1.0 - k * radius * sin(a1), p1.1 + k * radius * cos(a1),
                                   p2.0 + k * radius * sin(a2), p2.1 - k * radius * cos(a2), p2.0, p2.1))
            angle = a2
        }
        return commands
    }

    static func roundedRect(_ r: CGRect, _ rx: Double, _ ry: Double) -> [PathCommand] {
        let x = Double(r.origin.x), y = Double(r.origin.y), w = Double(r.size.width), h = Double(r.size.height)
        guard rx > 0, ry > 0 else { return rect(r) }
        let k = 0.5522847498307936
        return [.move(x + rx, y), .line(x + w - rx, y),
                .curve(x + w - rx + k * rx, y, x + w, y + ry - k * ry, x + w, y + ry), .line(x + w, y + h - ry),
                .curve(x + w, y + h - ry + k * ry, x + w - rx + k * rx, y + h, x + w - rx, y + h), .line(x + rx, y + h),
                .curve(x + rx - k * rx, y + h, x, y + h - ry + k * ry, x, y + h - ry), .line(x, y + ry),
                .curve(x, y + ry - k * ry, x + rx - k * rx, y, x + rx, y), .close]
    }
}

@c(_CGPathGetTypeID) public func CGPathGetTypeID() -> UInt { 80 }
@c(_CGPathCreateMutable) public func CGPathCreateMutable() -> Ref { Paths.make() }
@c(_CGPathCreateCopy) public func CGPathCreateCopy(_ path: Ref?) -> Ref? { Paths.state(path).map { Paths.make($0.commands) } }
@c(_CGPathCreateMutableCopy) public func CGPathCreateMutableCopy(_ path: Ref?) -> Ref? { CGPathCreateCopy(path) }

@c(_CGPathCreateCopyByTransformingPath)
public func CGPathCreateCopyByTransformingPath(_ path: Ref?, _ t: UnsafePointer<CGAffineTransform>?) -> Ref? {
    guard let source = Paths.state(path) else { return nil }
    let copy = Paths.make()
    Paths.append(copy, t, source.commands)
    return copy
}

@DarwinC("_CGPathCreateWithRect")
public func CGPathCreateWithRect(_ rect: CGRect, _ t: UnsafePointer<CGAffineTransform>?) -> Ref {
    let path = Paths.make()
    Paths.append(path, t, Paths.rect(CGRectStandardize(rect)))
    return path
}

@DarwinC("_CGPathCreateWithEllipseInRect")
public func CGPathCreateWithEllipseInRect(_ rect: CGRect, _ t: UnsafePointer<CGAffineTransform>?) -> Ref {
    let path = Paths.make()
    Paths.append(path, t, Paths.ellipse(CGRectStandardize(rect)))
    return path
}

@DarwinC("_CGPathCreateWithRoundedRect")
public func CGPathCreateWithRoundedRect(_ rect: CGRect, _ rx: CGFloat, _ ry: CGFloat, _ t: UnsafePointer<CGAffineTransform>?) -> Ref {
    let path = Paths.make()
    Paths.append(path, t, Paths.roundedRect(CGRectStandardize(rect), Double(rx), Double(ry)))
    return path
}

@DarwinC("_CGPathMoveToPoint")
public func CGPathMoveToPoint(_ path: Ref?, _ t: UnsafePointer<CGAffineTransform>?, _ x: CGFloat, _ y: CGFloat) { Paths.append(path, t, [.move(Double(x), Double(y))]) }

@DarwinC("_CGPathAddLineToPoint")
public func CGPathAddLineToPoint(_ path: Ref?, _ t: UnsafePointer<CGAffineTransform>?, _ x: CGFloat, _ y: CGFloat) { Paths.append(path, t, [.line(Double(x), Double(y))]) }

@DarwinC("_CGPathAddQuadCurveToPoint")
public func CGPathAddQuadCurveToPoint(_ path: Ref?, _ t: UnsafePointer<CGAffineTransform>?, _ cx: CGFloat, _ cy: CGFloat, _ x: CGFloat, _ y: CGFloat) {
    Paths.append(path, t, [.quad(Double(cx), Double(cy), Double(x), Double(y))])
}

@DarwinC("_CGPathAddCurveToPoint")
public func CGPathAddCurveToPoint(_ path: Ref?, _ t: UnsafePointer<CGAffineTransform>?, _ c1x: CGFloat, _ c1y: CGFloat, _ c2x: CGFloat,
                                  _ c2y: CGFloat, _ x: CGFloat, _ y: CGFloat) {
    Paths.append(path, t, [.curve(Double(c1x), Double(c1y), Double(c2x), Double(c2y), Double(x), Double(y))])
}

@c(_CGPathCloseSubpath) public func CGPathCloseSubpath(_ path: Ref?) { Paths.append(path, nil, [.close]) }

@DarwinC("_CGPathAddRect")
public func CGPathAddRect(_ path: Ref?, _ t: UnsafePointer<CGAffineTransform>?, _ rect: CGRect) {
    Paths.append(path, t, Paths.rect(CGRectStandardize(rect)))
}

@c(_CGPathAddRects)
public func CGPathAddRects(_ path: Ref?, _ t: UnsafePointer<CGAffineTransform>?, _ rects: UnsafePointer<CGRect>?, _ count: Int) {
    for index in 0..<count { CGPathAddRect(path, t, rects![index]) }
}

@c(_CGPathAddLines)
public func CGPathAddLines(_ path: Ref?, _ t: UnsafePointer<CGAffineTransform>?, _ points: UnsafePointer<CGPoint>?, _ count: Int) {
    guard let points, count > 0 else { return }
    Paths.append(path, t, [.move(Double(points[0].x), Double(points[0].y))]
                 + (1..<count).map { .line(Double(points[$0].x), Double(points[$0].y)) })
}

@DarwinC("_CGPathAddEllipseInRect")
public func CGPathAddEllipseInRect(_ path: Ref?, _ t: UnsafePointer<CGAffineTransform>?, _ rect: CGRect) {
    Paths.append(path, t, Paths.ellipse(CGRectStandardize(rect)))
}

@DarwinC("_CGPathAddRoundedRect")
public func CGPathAddRoundedRect(_ path: Ref?, _ t: UnsafePointer<CGAffineTransform>?, _ rect: CGRect, _ rx: CGFloat, _ ry: CGFloat) {
    Paths.append(path, t, Paths.roundedRect(CGRectStandardize(rect), Double(rx), Double(ry)))
}

@DarwinC("_CGPathAddArc")
public func CGPathAddArc(_ path: Ref?, _ t: UnsafePointer<CGAffineTransform>?, _ x: CGFloat, _ y: CGFloat, _ radius: CGFloat,
                         _ start: CGFloat, _ end: CGFloat, _ clockwise: Bool) {
    let hasCurrent = Paths.state(path)?.current != nil
    Paths.append(path, t, Paths.arc(Double(x), Double(y), Double(radius), Double(start), Double(end), clockwise: clockwise, hasCurrentPoint: hasCurrent))
}

/// An arc of `radius` tangent to the line from the current point to
/// (x1, y1) and to the line from there to (x2, y2), with a line to its
/// start, as CGContextAddArcToPoint draws. In the path's coordinates
/// before `t`: the current point is taken back through it.
@DarwinC("_CGPathAddArcToPoint")
public func CGPathAddArcToPoint(_ path: Ref?, _ t: UnsafePointer<CGAffineTransform>?, _ x1: CGFloat, _ y1: CGFloat,
                                _ x2: CGFloat, _ y2: CGFloat, _ radius: CGFloat) {
    guard let state = Paths.state(path) else { return }
    guard let stored = state.current else {
        Paths.append(path, t, [.move(Double(x1), Double(y1))])
        return
    }
    var current = CGPoint(x: CGFloat(stored.0), y: CGFloat(stored.1))
    if let t { current = CGPointApplyAffineTransform(current, CGAffineTransformInvert(t.pointee)) }
    let (p0x, p0y) = (Double(current.x), Double(current.y))
    let (p1x, p1y, p2x, p2y, r) = (Double(x1), Double(y1), Double(x2), Double(y2), Double(radius))
    // Unit vectors from the corner along each line.
    let (ax, ay) = (p0x - p1x, p0y - p1y), (bx, by) = (p2x - p1x, p2y - p1y)
    let la = (ax * ax + ay * ay).squareRoot(), lb = (bx * bx + by * by).squareRoot()
    let cross = ax * by - ay * bx
    guard r > 0, la > 0, lb > 0, abs(cross) > 1e-9 * la * lb else {
        Paths.append(path, t, [.line(p1x, p1y)])
        return
    }
    let (ux, uy, vx, vy) = (ax / la, ay / la, bx / lb, by / lb)
    let angle = acos(max(-1, min(1, ux * vx + uy * vy)))
    let along = r / tan(angle / 2)
    let (t1x, t1y, t2x, t2y) = (p1x + ux * along, p1y + uy * along, p1x + vx * along, p1y + vy * along)
    let (bisectX, bisectY) = (ux + vx, uy + vy)
    let lbisect = (bisectX * bisectX + bisectY * bisectY).squareRoot()
    let distance = r / sin(angle / 2)
    let (cx, cy) = (p1x + bisectX / lbisect * distance, p1y + bisectY / lbisect * distance)
    let start = atan2(t1y - cy, t1x - cx), end = atan2(t2y - cy, t2x - cx)
    // Turning toward the corner's other side: the short way round.
    let clockwise = cross > 0
    Paths.append(path, t, [.line(t1x, t1y)] + Paths.arc(cx, cy, r, start, end, clockwise: clockwise, hasCurrentPoint: true).filter {
        if case .move = $0 { return false }
        return true
    })
}

@DarwinC("_CGPathAddRelativeArc")
public func CGPathAddRelativeArc(_ path: Ref?, _ t: UnsafePointer<CGAffineTransform>?, _ x: CGFloat, _ y: CGFloat, _ radius: CGFloat,
                                 _ start: CGFloat, _ delta: CGFloat) {
    CGPathAddArc(path, t, x, y, radius, start, start + delta, delta < 0)
}

@c(_CGPathAddPath)
public func CGPathAddPath(_ path: Ref?, _ t: UnsafePointer<CGAffineTransform>?, _ other: Ref?) {
    guard let other = Paths.state(other) else { return }
    Paths.append(path, t, other.commands)
}

@c(_CGPathIsEmpty) public func CGPathIsEmpty(_ path: Ref?) -> Bool { Paths.state(path)?.commands.isEmpty ?? true }

@c(_CGPathIsRect)
public func CGPathIsRect(_ path: Ref?, _ rect: UnsafeMutablePointer<CGRect>?) -> Bool {
    guard let commands = Paths.state(path)?.commands, commands.count == 5,
          case .move(let x, let y) = commands[0], case .line(let x2, let y2) = commands[2] else { return false }
    rect?.pointee = CGRectStandardize(CGRect(origin: CGPoint(x: CGFloat(x), y: CGFloat(y)),
                                             size: CGSize(width: CGFloat(x2 - x), height: CGFloat(y2 - y))))
    return true
}

@c(_CGPathEqualToPath)
public func CGPathEqualToPath(_ a: Ref?, _ b: Ref?) -> Bool { Paths.state(a)?.commands == Paths.state(b)?.commands }

@DarwinC("_CGPathGetCurrentPoint")
public func CGPathGetCurrentPoint(_ path: Ref?) -> CGPoint {
    let point = Paths.state(path)?.current ?? (0, 0)
    return CGPoint(x: CGFloat(point.0), y: CGFloat(point.1))
}

/// The smallest rect holding every point, control points included.
@DarwinC("_CGPathGetBoundingBox")
public func CGPathGetBoundingBox(_ path: Ref?) -> CGRect {
    guard let points = Paths.state(path)?.points, !points.isEmpty else {
        return CGRect(origin: CGPoint(x: .infinity, y: .infinity), size: CGSize(width: 0, height: 0))
    }
    let xs = points.map { CGFloat($0.0) }, ys = points.map { CGFloat($0.1) }
    return CGRect(origin: CGPoint(x: xs.min()!, y: ys.min()!), size: CGSize(width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!))
}

@DarwinC("_CGPathGetPathBoundingBox") public func CGPathGetPathBoundingBox(_ path: Ref?) -> CGRect { CGPathGetBoundingBox(path) }

/// Fill containment, through a scratch canvas.
@DarwinC("_CGPathContainsPoint")
public func CGPathContainsPoint(_ path: Ref?, _ t: UnsafePointer<CGAffineTransform>?, _ point: CGPoint, _ evenOdd: Bool) -> Bool {
    guard let commands = Paths.state(path)?.commands, let canvas = Canvas(width: 1, height: 1) else { return false }
    canvas.add(commands)
    let p = t.map { _ in Paths.apply(t, Double(point.x), Double(point.y)) } ?? (Double(point.x), Double(point.y))
    return canvas.pathContains(p.0, p.1, evenOdd: evenOdd)
}

/// CGPathElement { type; points }, one call per element.
@c(_CGPathApply)
public func CGPathApply(_ path: Ref?, _ info: UnsafeMutableRawPointer?,
                        _ function: (@convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer?) -> Void)?) {
    guard let commands = Paths.state(path)?.commands, let function else { return }
    let points = UnsafeMutablePointer<CGPoint>.allocate(capacity: 3)
    defer { points.deallocate() }
    for command in commands {
        var type: Int32 = 0
        switch command {
        case .move(let x, let y): (type, points[0]) = (0, CGPoint(x: CGFloat(x), y: CGFloat(y)))
        case .line(let x, let y): (type, points[0]) = (1, CGPoint(x: CGFloat(x), y: CGFloat(y)))
        case .quad(let a, let b, let x, let y): (type, points[0], points[1]) = (2, CGPoint(x: CGFloat(a), y: CGFloat(b)), CGPoint(x: CGFloat(x), y: CGFloat(y)))
        case .curve(let a, let b, let c, let d, let x, let y):
            (type, points[0], points[1], points[2]) = (3, CGPoint(x: CGFloat(a), y: CGFloat(b)), CGPoint(x: CGFloat(c), y: CGFloat(d)), CGPoint(x: CGFloat(x), y: CGFloat(y)))
        case .close: type = 4
        }
        var element = (type: type, padding: Int32(0), points: UnsafeMutableRawPointer(points))
        withUnsafePointer(to: &element) { function(info, UnsafeRawPointer($0)) }
    }
}

/// The block takes a pointer to each CGPathElement.
@c(_CGPathApplyWithBlock)
public func CGPathApplyWithBlock(_ path: Ref?, _ block: UnsafeMutableRawPointer?) {
    guard let block else { return }
    typealias Invoke = @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer?) -> Void
    // A block's invoke follows its isa and two 32-bit fields.
    let invoke = unsafeBitCast(block.load(fromByteOffset: MemoryLayout<UnsafeRawPointer>.size + 8, as: UnsafeRawPointer.self),
                               to: Invoke.self)
    nonisolated(unsafe) let context = block
    withoutActuallyEscaping({ (element: UnsafeRawPointer?) in invoke(context, element) }) { body in
        PathBlock.body = body
        CGPathApply(path, nil, { _, element in PathBlock.body?(element) })
        PathBlock.body = nil
    }
}

/// void CGPathApplyWithBlock2(CGPathRef, void (^)(const CGPathElement *,
/// bool *stop)): as CGPathApplyWithBlock, until the block sets *stop.
@c(_CGPathApplyWithBlock2)
public func CGPathApplyWithBlock2(_ path: Ref?, _ block: UnsafeMutableRawPointer?) {
    guard let block, let commands = Paths.state(path)?.commands else { return }
    typealias Invoke = @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer?, UnsafeMutablePointer<Bool>) -> Void
    let invoke = unsafeBitCast(block.load(fromByteOffset: MemoryLayout<UnsafeRawPointer>.size + 8, as: UnsafeRawPointer.self),
                               to: Invoke.self)
    let points = UnsafeMutablePointer<CGPoint>.allocate(capacity: 3)
    defer { points.deallocate() }
    var stop = false
    for command in commands {
        var element = (type: Paths.element(command, points), padding: Int32(0), points: UnsafeMutableRawPointer(points))
        withUnsafePointer(to: &element) { invoke(block, UnsafeRawPointer($0), &stop) }
        if stop { break }
    }
}

/// The number of elements CGPathApply gives.
@c(_CGPathGetNumberOfElements)
public func CGPathGetNumberOfElements(_ path: Ref?) -> Int { Paths.state(path)?.commands.count ?? 0 }

/// Reads a path element for AppKit, representing quadratic curves as cubics.
@c(_perryCGPathGetCubicElement)
public func pathGetCubicElement(_ path: Ref?, _ index: Int, _ points: UnsafeMutablePointer<CGPoint>?) -> Int32 {
    guard let commands = Paths.state(path)?.commands, commands.indices.contains(index) else { return -1 }
    let command = commands[index]
    return withUnsafeTemporaryAllocation(of: CGPoint.self, capacity: 3) { scratch in
        let output = points ?? scratch.baseAddress!
        if case let .quad(cx, cy, x, y) = command {
            let (sx, sy) = PathState(Array(commands.prefix(index))).current ?? (0, 0)
            return Paths.element(.curve(sx + (cx - sx) * 2 / 3, sy + (cy - sy) * 2 / 3,
                                        x + (cx - x) * 2 / 3, y + (cy - y) * 2 / 3, x, y), output)
        }
        return Paths.element(command, output)
    }
}

@c(_perryCGPathSetCubicElement)
public func pathSetCubicElement(_ path: Ref?, _ index: Int, _ points: UnsafePointer<CGPoint>?) {
    guard let state = Paths.state(path), state.commands.indices.contains(index), let points else { return }
    if case .close = state.commands[index] { return }
    let x = Double(points[0].x), y = Double(points[0].y)
    switch state.commands[index] {
    case .move: state.commands[index] = .move(x, y)
    case .line: state.commands[index] = .line(x, y)
    case .quad, .curve:
        state.commands[index] = .curve(x, y, Double(points[1].x), Double(points[1].y), Double(points[2].x), Double(points[2].y))
    case .close: break
    }
}

/// The number of points in the path's elements: one to move or draw a line,
/// two for a quadratic curve, three for a cubic one and none to close.
@c(_CGPathGetNumberOfPoints)
public func CGPathGetNumberOfPoints(_ path: Ref?) -> Int {
    (Paths.state(path)?.commands ?? []).reduce(0) { count, command in
        switch command {
        case .move, .line: count + 1
        case .quad: count + 2
        case .curve: count + 3
        case .close: count
        }
    }
}

extension Paths {
    /// A command's CGPathElementType, with its points written to `points`.
    static func element(_ command: PathCommand, _ points: UnsafeMutablePointer<CGPoint>) -> Int32 {
        switch command {
        case .move(let x, let y): points[0] = CGPoint(x: CGFloat(x), y: CGFloat(y)); return 0
        case .line(let x, let y): points[0] = CGPoint(x: CGFloat(x), y: CGFloat(y)); return 1
        case .quad(let a, let b, let x, let y):
            (points[0], points[1]) = (CGPoint(x: CGFloat(a), y: CGFloat(b)), CGPoint(x: CGFloat(x), y: CGFloat(y)))
            return 2
        case .curve(let a, let b, let c, let d, let x, let y):
            (points[0], points[1], points[2]) = (CGPoint(x: CGFloat(a), y: CGFloat(b)), CGPoint(x: CGFloat(c), y: CGFloat(d)),
                                                 CGPoint(x: CGFloat(x), y: CGFloat(y)))
            return 3
        case .close: return 4
        }
    }
}

/// The block CGPathApplyWithBlock calls, for its C function; paths are
/// applied on one thread at a time.
enum PathBlock {
    nonisolated(unsafe) static var body: ((UnsafeRawPointer?) -> Void)?
}

@c(_CGPathRetain) public func CGPathRetain(_ path: Ref?) -> Ref? { ObjCRuntime.retain(path) }
@c(_CGPathRelease) public func CGPathRelease(_ path: Ref?) { ObjCRuntime.release(path) }

// MARK: - Gradients

final class GradientState: @unchecked Sendable {
    let stops: [(Double, (Double, Double, Double, Double))]
    init(_ stops: [(Double, (Double, Double, Double, Double))]) { self.stops = stops }
}

@ObjCClass("CGGradient")
public final class CGGradientObject: NSObject {
    static let states = StateTable<GradientState>()

    @ObjCMethod("dealloc")
    func dealloc() {
        CGGradientObject.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: CGGradientObject.objCClass.pointer)
    }
}

@c(_CGGradientGetTypeID) public func CGGradientGetTypeID() -> UInt { 83 }

/// Components per stop as the space has them, plus alpha; no locations
/// spreads the stops evenly.
@c(_CGGradientCreateWithColorComponents)
public func CGGradientCreateWithColorComponents(_ space: Ref?, _ components: UnsafePointer<CGFloat>?, _ locations: UnsafePointer<CGFloat>?,
                                                _ count: Int) -> Ref? {
    guard let components, count > 0 else { return nil }
    let perColor = (ColorSpaces.state(space)?.components ?? 3) + 1
    let stops = (0..<count).map { index -> (Double, (Double, Double, Double, Double)) in
        let c = components + index * perColor
        let location = locations.map { Double($0[index]) } ?? (count == 1 ? 0 : Double(index) / Double(count - 1))
        let c0 = Double(c[0]), c1 = Double(c[1])
        return perColor == 2 ? (location, (c0, c0, c0, c1)) : (location, (c0, c1, Double(c[2]), Double(c[3])))
    }
    return makeObject(CGGradientObject.objCClass, CGGradientObject.states, GradientState(stops))
}

@c(_CGGradientCreateWithColors)
public func CGGradientCreateWithColors(_ space: Ref?, _ colors: Ref?, _ locations: UnsafePointer<CGFloat>?) -> Ref? {
    guard let colors else { return nil }
    let list = NSArray(objCArgument: colors)
    let count = Int(list.count())
    let stops = (0..<count).compactMap { index -> (Double, (Double, Double, Double, Double))? in
        guard let color = Colors.state(list.object(at: UInt(index)).objcObject) else { return nil }
        return (locations.map { Double($0[index]) } ?? (count == 1 ? 0 : Double(index) / Double(count - 1)), color.rgba)
    }
    return makeObject(CGGradientObject.objCClass, CGGradientObject.states, GradientState(stops))
}

@c(_CGGradientRetain) public func CGGradientRetain(_ gradient: Ref?) -> Ref? { ObjCRuntime.retain(gradient) }
@c(_CGGradientRelease) public func CGGradientRelease(_ gradient: Ref?) { ObjCRuntime.release(gradient) }

/// CGGradientDrawingOptions: draws before start 1, after end 2.
@DarwinC("_CGContextDrawLinearGradient")
public func CGContextDrawLinearGradient(_ context: Ref?, _ gradient: Ref?, _ start: CGPoint, _ end: CGPoint, _ options: UInt32) {
    guard let stops = CGGradientObject.states[gradient]?.stops else { return }
    Contexts.paint(context) {
        $0.linearGradient(stops, from: (Double(start.x), Double(start.y)), to: (Double(end.x), Double(end.y)), extend: options != 0)
    }
}

@DarwinC("_CGContextDrawRadialGradient")
public func CGContextDrawRadialGradient(_ context: Ref?, _ gradient: Ref?, _ startCenter: CGPoint, _ startRadius: CGFloat, _ endCenter: CGPoint,
                                        _ endRadius: CGFloat, _ options: UInt32) {
    guard let stops = CGGradientObject.states[gradient]?.stops else { return }
    Contexts.paint(context) {
        $0.radialGradient(stops, from: (Double(startCenter.x), Double(startCenter.y)), radius: Double(startRadius),
                          to: (Double(endCenter.x), Double(endCenter.y)),
                          radius: Double(endRadius), extend: options != 0)
    }
}

// MARK: - Functions and shadings

/// A CGFunction: the program's evaluate callback, with its info, which
/// the release callback gets when the function goes away.
final class FunctionState: @unchecked Sendable {
    typealias Evaluate = @convention(c) (UnsafeMutableRawPointer?, UnsafePointer<CGFloat>?, UnsafeMutablePointer<CGFloat>?) -> Void
    typealias Release = @convention(c) (UnsafeMutableRawPointer?) -> Void
    let info: UnsafeMutableRawPointer?
    let outputs: Int
    let evaluate: Evaluate
    let release: Release?

    init(info: UnsafeMutableRawPointer?, outputs: Int, evaluate: Evaluate, release: Release?) {
        (self.info, self.outputs, self.evaluate, self.release) = (info, outputs, evaluate, release)
    }

    deinit { release?(info) }

    /// The outputs for one input.
    func callAsFunction(_ input: CGFloat) -> [CGFloat] {
        var input = input
        var output = [CGFloat](repeating: 0, count: max(outputs, 1))
        output.withUnsafeMutableBufferPointer { out in withUnsafePointer(to: &input) { evaluate(info, $0, out.baseAddress) } }
        return output
    }
}

@ObjCClass("CGFunction")
public final class CGFunctionObject: NSObject {
    static let states = StateTable<FunctionState>()

    @ObjCMethod("dealloc")
    func dealloc() {
        CGFunctionObject.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: CGFunctionObject.objCClass.pointer)
    }
}

/// CGFunctionCallbacks: unsigned version, then evaluate(info, in, out) and
/// releaseInfo(info). Shadings ask for one input; the outputs are the
/// range's.
@c(_CGFunctionCreate)
public func CGFunctionCreate(_ info: UnsafeMutableRawPointer?, _ domainDimension: Int, _ domain: UnsafePointer<CGFloat>?,
                             _ rangeDimension: Int, _ range: UnsafePointer<CGFloat>?, _ callbacks: UnsafeRawPointer?) -> Ref? {
    let word = MemoryLayout<UnsafeRawPointer>.size
    guard let callbacks, let evaluate = callbacks.load(fromByteOffset: word, as: UnsafeRawPointer?.self) else { return nil }
    let release = callbacks.load(fromByteOffset: 2 * word, as: UnsafeRawPointer?.self).map { unsafeBitCast($0, to: FunctionState.Release.self) }
    return makeObject(CGFunctionObject.objCClass, CGFunctionObject.states,
                      FunctionState(info: info, outputs: rangeDimension, evaluate: unsafeBitCast(evaluate, to: FunctionState.Evaluate.self),
                                    release: release))
}

@c(_CGFunctionRetain) public func CGFunctionRetain(_ function: Ref?) -> Ref? { ObjCRuntime.retain(function) }
@c(_CGFunctionRelease) public func CGFunctionRelease(_ function: Ref?) { ObjCRuntime.release(function) }

/// A CGShading: its function's colors from 0 to 1, sampled into a
/// gradient's stops, and where it runs.
final class ShadingState: @unchecked Sendable {
    enum Geometry {
        case axial(CGPoint, CGPoint)
        case radial(CGPoint, CGFloat, CGPoint, CGFloat)
    }

    let stops: [(Double, (Double, Double, Double, Double))]
    let geometry: Geometry
    let extend: Bool

    init(space: Ref?, function: Ref?, geometry: Geometry, extendStart: Bool, extendEnd: Bool) {
        let components = ColorSpaces.state(space)?.components ?? 3
        let samples = 64
        stops = CGFunctionObject.states[function].map { function in
            (0...samples).map { index -> (Double, (Double, Double, Double, Double)) in
                let t = Double(index) / Double(samples)
                let out = function(CGFloat(t)).map { Double($0) }
                let value = { (i: Int) in i < out.count ? out[i] : 1 }
                // The space's components, then alpha when the function gives it.
                let alpha = out.count > components ? out[components] : 1
                return components < 3 ? (t, (value(0), value(0), value(0), alpha)) : (t, (value(0), value(1), value(2), alpha))
            }
        } ?? []
        self.geometry = geometry
        extend = extendStart || extendEnd
    }
}

@ObjCClass("CGShading")
public final class CGShadingObject: NSObject {
    static let states = StateTable<ShadingState>()

    @ObjCMethod("dealloc")
    func dealloc() {
        CGShadingObject.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: CGShadingObject.objCClass.pointer)
    }
}

@DarwinC("_CGShadingCreateAxial")
public func CGShadingCreateAxial(_ space: Ref?, _ start: CGPoint, _ end: CGPoint, _ function: Ref?,
                                 _ extendStart: Bool, _ extendEnd: Bool) -> Ref? {
    guard function != nil else { return nil }
    return makeObject(CGShadingObject.objCClass, CGShadingObject.states,
                      ShadingState(space: space, function: function, geometry: .axial(start, end), extendStart: extendStart, extendEnd: extendEnd))
}

@DarwinC("_CGShadingCreateRadial")
public func CGShadingCreateRadial(_ space: Ref?, _ start: CGPoint, _ startRadius: CGFloat, _ end: CGPoint, _ endRadius: CGFloat,
                                  _ function: Ref?, _ extendStart: Bool, _ extendEnd: Bool) -> Ref? {
    guard function != nil else { return nil }
    return makeObject(CGShadingObject.objCClass, CGShadingObject.states,
                      ShadingState(space: space, function: function, geometry: .radial(start, startRadius, end, endRadius),
                                   extendStart: extendStart, extendEnd: extendEnd))
}

@c(_CGShadingRetain) public func CGShadingRetain(_ shading: Ref?) -> Ref? { ObjCRuntime.retain(shading) }
@c(_CGShadingRelease) public func CGShadingRelease(_ shading: Ref?) { ObjCRuntime.release(shading) }

/// Fills the clip with the shading, as a gradient of its samples.
@c(_CGContextDrawShading)
public func CGContextDrawShading(_ context: Ref?, _ shading: Ref?) {
    guard let state = CGShadingObject.states[shading], !state.stops.isEmpty else { return }
    Contexts.paint(context) {
        switch state.geometry {
        case .axial(let start, let end):
            $0.linearGradient(state.stops, from: (Double(start.x), Double(start.y)), to: (Double(end.x), Double(end.y)), extend: state.extend)
        case .radial(let start, let startRadius, let end, let endRadius):
            $0.radialGradient(state.stops, from: (Double(start.x), Double(start.y)), radius: Double(startRadius),
                              to: (Double(end.x), Double(end.y)), radius: Double(endRadius), extend: state.extend)
        }
    }
}
