import CPerryCoreGraphics
import CoreGraphicsPrivate
import Silica
import Glibc
import PerryObjCInterop

// Bitmap contexts, paths and gradients. The Canvas uses Onyx2D for its
// standard bitmap drawing operations. This adapter synchronizes caller-owned
// pixel formats and keeps row padding intact.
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
    private enum Layout { case nativeARGB, rgba, argb, alphaOnly, gray, other }
    private let layout: Layout
    /// The memory as it was when it and the canvas were last in step; made
    /// at the first painting.
    private var mirror: UnsafeMutableRawPointer?
    /// A row of memory, to compare with the mirror's.
    private var scratch: UnsafeMutableRawPointer?
    /// The canvas's pixels as they were when it and the memory were last in
    /// step, so that storing converts only the rows a painting changed.
    private var canvasMirror: UnsafeMutableRawPointer?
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
        guard let canvas = Canvas(width: width, height: height) else { return nil }
        self.width = width
        self.height = height
        self.bytesPerRow = bytesPerRow
        self.format = format
        self.space = ObjCRuntime.retain(space)!
        self.data = data
        self.ownsData = ownsData
        self.canvas = canvas
        pdf = nil
        direct = false
        // Bytes in the order named (kCGBitmapByteOrderDefault or 32Big).
        let natural = format.byteOrder == 0 || format.byteOrder == 0x4000
        if format.isNativeARGB {
            layout = .nativeARGB
        } else if format.bitsPerComponent == 8, format.colorComponents == 3, format.bitsPerPixel == 32, natural {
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
        free(canvasMirror)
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
        } else {
            replacement = Canvas(width: width, height: height)
        }
        guard let replacement else { return }
        canvas = replacement
        free(mirror); mirror = nil
        free(scratch); scratch = nil
        free(canvasMirror); canvasMirror = nil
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

    // Qt paints its controls into native-order bitmap contexts. Their
    // words already match the canvas, except for an optional skipped alpha.
    private func copyNativeRow(_ source: UnsafeRawPointer, to target: UnsafeMutableRawPointer, opaque: UInt32) {
        if opaque == 0 {
            memcpy(target, source, width * 4)
            return
        }
        for x in 0..<width {
            let word = source.loadUnaligned(fromByteOffset: x * 4, as: UInt32.self)
            target.storeBytes(of: word | opaque, toByteOffset: x * 4, as: UInt32.self)
        }
    }

    /// A row of memory as a row of the canvas, whose pixels are premultiplied
    /// 0xAARRGGBB words in the machine's byte order.
    private func convert(row source: UnsafeRawPointer, to pixels: UnsafeMutableRawPointer) {
        let opaque: UInt32 = format.alphaInfo == 5 || format.alphaInfo == 6 ? 0xFF00_0000 : 0
        switch layout {
        case .nativeARGB:
            copyNativeRow(source, to: pixels, opaque: opaque)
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
        case .nativeARGB:
            copyNativeRow(pixels, to: target, opaque: opaque)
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
    /// every row the first time. When no row changed, the canvas isn't
    /// touched at all.
    private func load() {
        let rowBytes = width * format.bytesPerPixel, canvasRowBytes = width * 4
        let first = mirror == nil
        if first {
            mirror = malloc(max(rowBytes * height, 1))
            scratch = malloc(max(rowBytes, 1))
            canvasMirror = malloc(max(canvasRowBytes * height, 1))
        }
        guard let mirror, let canvasMirror else { return }
        let changed = (0..<height).filter { row in
            first || memcmp(UnsafeRawPointer(data + row * bytesPerRow), mirror + row * rowBytes, rowBytes) != 0
        }
        guard !changed.isEmpty else { return }
        _ = canvas.withPixels { pixels, stride in
            for row in changed {
                let source = UnsafeRawPointer(data + row * bytesPerRow), target = UnsafeMutableRawPointer(pixels + row * stride)
                convert(row: source, to: target)
                memcpy(mirror + row * rowBytes, source, rowBytes)
                memcpy(canvasMirror + row * canvasRowBytes, target, canvasRowBytes)
            }
        }
    }

    /// Canvas to memory: the rows whose pixels are no longer what they were
    /// when the two were last in step.
    private func store() {
        let rowBytes = width * format.bytesPerPixel, canvasRowBytes = width * 4
        guard let mirror, let scratch, let canvasMirror else { return }
        _ = canvas.withPixels(readOnly: true) { pixels, stride in
            for row in 0..<height {
                let source = UnsafeRawPointer(pixels + row * stride), keptCanvas = canvasMirror + row * canvasRowBytes
                guard memcmp(source, keptCanvas, canvasRowBytes) != 0 else { continue }
                memcpy(keptCanvas, source, canvasRowBytes)
                convert(row: source, toMemory: scratch)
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
    Contexts.canvas(context)?.setDeviceColor(model: 1, components: [Double(r), Double(g), Double(b), Double(a)], isFill: true)
}

@DarwinC("_CGContextSetRGBStrokeColor")
public func CGContextSetRGBStrokeColor(_ context: Ref?, _ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat) {
    Contexts.canvas(context)?.setDeviceColor(model: 1, components: [Double(r), Double(g), Double(b), Double(a)], isFill: false)
}

@DarwinC("_CGContextSetGrayFillColor")
public func CGContextSetGrayFillColor(_ context: Ref?, _ gray: CGFloat, _ a: CGFloat) {
    Contexts.canvas(context)?.setDeviceColor(model: 0, components: [Double(gray), Double(a)], isFill: true)
}

@DarwinC("_CGContextSetGrayStrokeColor")
public func CGContextSetGrayStrokeColor(_ context: Ref?, _ gray: CGFloat, _ a: CGFloat) {
    Contexts.canvas(context)?.setDeviceColor(model: 0, components: [Double(gray), Double(a)], isFill: false)
}

@DarwinC("_CGContextSetCMYKFillColor")
public func CGContextSetCMYKFillColor(_ context: Ref?, _ c: CGFloat, _ m: CGFloat, _ y: CGFloat, _ k: CGFloat, _ a: CGFloat) {
    Contexts.canvas(context)?.setDeviceColor(model: 2, components: [Double(c), Double(m), Double(y), Double(k), Double(a)], isFill: true)
}

@DarwinC("_CGContextSetCMYKStrokeColor")
public func CGContextSetCMYKStrokeColor(_ context: Ref?, _ c: CGFloat, _ m: CGFloat, _ y: CGFloat, _ k: CGFloat, _ a: CGFloat) {
    Contexts.canvas(context)?.setDeviceColor(model: 2, components: [Double(c), Double(m), Double(y), Double(k), Double(a)], isFill: false)
}

@c(_CGContextSetFillColorWithColor)
public func CGContextSetFillColorWithColor(_ context: Ref?, _ color: Ref?) {
    guard let color = Colors.state(color) else { return }
    Contexts.canvas(context)?.setColor(color, isFill: true)
}

@c(_CGContextSetStrokeColorWithColor)
public func CGContextSetStrokeColorWithColor(_ context: Ref?, _ color: Ref?) {
    guard let color = Colors.state(color) else { return }
    Contexts.canvas(context)?.setColor(color, isFill: false)
}

/// Sets coordinates in the canvas's selected fill color space.
@c(_CGContextSetFillColor)
public func CGContextSetFillColor(_ context: Ref?, _ components: UnsafePointer<CGFloat>?) {
    guard let components else { return }
    Contexts.canvas(context)?.setColorComponents(components, isFill: true)
}

@c(_CGContextSetStrokeColor)
public func CGContextSetStrokeColor(_ context: Ref?, _ components: UnsafePointer<CGFloat>?) {
    guard let components else { return }
    Contexts.canvas(context)?.setColorComponents(components, isFill: false)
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
/// void CGContextSetRenderingIntent(CGContextRef, CGColorRenderingIntent):
/// how colors outside the destination's gamut are to be matched, which the
/// graphics state keeps.
@c(_CGContextSetRenderingIntent) public func CGContextSetRenderingIntent(_ context: Ref?, _ intent: Int32) {
    Contexts.state(context)?.delegateOptions.renderingIntent = intent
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
    Contexts.canvas(context)?.pathContains(Silica.Point(x: Double(point.x), y: Double(point.y)), mode: mode) ?? false
}

@c(_CGContextCopyPath)
public func CGContextCopyPath(_ context: Ref?) -> Ref? {
    guard let canvas = Contexts.canvas(context), !canvas.isPathEmpty else { return nil }
    return Paths.make(path: canvas.pathValue)
}

@c(_CGContextReplacePathWithStrokedPath)
public func CGContextReplacePathWithStrokedPath(_ context: Ref?) {
    Contexts.canvas(context)?.replacePathWithStrokedPath()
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
        let path = CGPathCreateWithRect(r, nil)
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
        let path = CGPathCreateWithRect(r, nil)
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

@DarwinC("_CGContextGetTextMatrix")
public func CGContextGetTextMatrix(_ context: Ref?) -> CGAffineTransform {
    let (a, b, c, d, tx, ty) = Contexts.canvas(context)?.textMatrixComponents ?? (1, 0, 0, 1, 0, 0)
    return CGAffineTransform(a: CGFloat(a), b: CGFloat(b), c: CGFloat(c), d: CGFloat(d), tx: CGFloat(tx), ty: CGFloat(ty))
}

@DarwinC("_CGContextSetTextMatrix")
public func CGContextSetTextMatrix(_ context: Ref?, _ t: CGAffineTransform) { Contexts.canvas(context)?.setTextMatrix(Double(t.a), Double(t.b), Double(t.c), Double(t.d), Double(t.tx), Double(t.ty)) }

@DarwinC("_CGContextGetTextMatrix")
public func CGContextGetTextMatrix(_ context: Ref?) -> CGAffineTransform {
    guard let m = Contexts.canvas(context)?.textMatrixComponents else { return CGAffineTransform(a: 1, b: 0, c: 0, d: 1, tx: 0, ty: 0) }
    return CGAffineTransform(a: CGFloat(m.0), b: CGFloat(m.1), c: CGFloat(m.2), d: CGFloat(m.3), tx: CGFloat(m.4), ty: CGFloat(m.5))
}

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
    let storage: PathStorage

    var commands: [PathCommand] {
        get { storage.path.elements.map(PathCommand.init(element:)) }
        set { storage.path = Silica.Path(elements: newValue.map(\.element)) }
    }

    init(_ commands: [PathCommand] = []) {
        storage = PathStorage(path: Silica.Path(elements: commands.map(\.element)))
    }

    init(path: Silica.Path) {
        storage = PathStorage(path: path)
    }

    var current: (Double, Double)? {
        storage.path.currentPoint.map { ($0.x, $0.y) }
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
    func isEqual(_ other: NSObject?) -> Bool { Paths.state(other?.objcObject)?.storage.path == Paths.state(objcObject)?.storage.path }
}

enum Paths {
    static func state(_ path: Ref?) -> PathState? { CGPathObject.states[path] }

    static func make(_ commands: [PathCommand] = []) -> Ref {
        makeObject(CGPathObject.objCClass, CGPathObject.states, PathState(commands))
    }

    static func make(path: Silica.Path) -> Ref {
        makeObject(CGPathObject.objCClass, CGPathObject.states, PathState(path: path))
    }

    static func transform(_ value: UnsafePointer<CGAffineTransform>?) -> Silica.AffineTransform? {
        value.map {
            let t = $0.pointee
            return Silica.AffineTransform(a: Double(t.a), b: Double(t.b), c: Double(t.c),
                                          d: Double(t.d), tx: Double(t.tx), ty: Double(t.ty))
        }
    }

    static func rect(_ value: CGRect) -> Silica.Rect {
        Silica.Rect(x: Double(value.origin.x), y: Double(value.origin.y),
                    width: Double(value.size.width), height: Double(value.size.height))
    }

    static func rectangle(_ value: Silica.Rect) -> CGRect {
        CGRect(origin: CGPoint(x: CGFloat(value.origin.x), y: CGFloat(value.origin.y)),
               size: CGSize(width: CGFloat(value.size.width), height: CGFloat(value.size.height)))
    }

    static func append(_ path: Ref?, _ t: UnsafePointer<CGAffineTransform>?, _ commands: [PathCommand]) {
        guard let storage = state(path)?.storage else { return }
        storage.path.addPath(Silica.Path(elements: commands.map(\.element)), transform: transform(t) ?? .identity)
    }

    static func edit(_ path: Ref?, _ t: UnsafePointer<CGAffineTransform>?, _ body: (inout Silica.Path) -> Void) {
        state(path)?.storage.append(transform: transform(t), body)
    }
}

@c(_CGPathGetTypeID) public func CGPathGetTypeID() -> UInt { 80 }
@c(_CGPathCreateMutable) public func CGPathCreateMutable() -> Ref { Paths.make() }
@c(_CGPathCreateCopy) public func CGPathCreateCopy(_ path: Ref?) -> Ref? { Paths.state(path).map { Paths.make(path: $0.storage.path) } }
@c(_CGPathCreateMutableCopy) public func CGPathCreateMutableCopy(_ path: Ref?) -> Ref? { CGPathCreateCopy(path) }

@c(_CGPathCreateCopyByTransformingPath)
public func CGPathCreateCopyByTransformingPath(_ path: Ref?, _ t: UnsafePointer<CGAffineTransform>?) -> Ref? {
    Paths.state(path).map { Paths.make(path: $0.storage.path.applying(Paths.transform(t) ?? .identity)) }
}

@c(_CGPathCreateMutableCopyByTransformingPath)
public func CGPathCreateMutableCopyByTransformingPath(_ path: Ref?, _ t: UnsafePointer<CGAffineTransform>?) -> Ref? {
    CGPathCreateCopyByTransformingPath(path, t)
}

@DarwinC("_CGPathCreateWithRect")
public func CGPathCreateWithRect(_ rect: CGRect, _ t: UnsafePointer<CGAffineTransform>?) -> Ref {
    Paths.make(path: Silica.Path(Paths.rect(CGRectStandardize(rect))).applying(Paths.transform(t) ?? .identity))
}

@DarwinC("_CGPathCreateWithEllipseInRect")
public func CGPathCreateWithEllipseInRect(_ rect: CGRect, _ t: UnsafePointer<CGAffineTransform>?) -> Ref {
    Paths.make(path: Silica.Path(ellipseIn: Paths.rect(CGRectStandardize(rect))).applying(Paths.transform(t) ?? .identity))
}

@DarwinC("_CGPathCreateWithRoundedRect")
public func CGPathCreateWithRoundedRect(_ rect: CGRect, _ rx: CGFloat, _ ry: CGFloat, _ t: UnsafePointer<CGAffineTransform>?) -> Ref {
    let path = Silica.Path(roundedRect: Paths.rect(CGRectStandardize(rect)), cornerSize: Silica.Size(width: Double(rx), height: Double(ry)))
    return Paths.make(path: path.applying(Paths.transform(t) ?? .identity))
}

@DarwinC("_CGPathMoveToPoint")
public func CGPathMoveToPoint(_ path: Ref?, _ t: UnsafePointer<CGAffineTransform>?, _ x: CGFloat, _ y: CGFloat) { Paths.edit(path, t) { $0.move(to: Silica.Point(x: Double(x), y: Double(y))) } }

@DarwinC("_CGPathAddLineToPoint")
public func CGPathAddLineToPoint(_ path: Ref?, _ t: UnsafePointer<CGAffineTransform>?, _ x: CGFloat, _ y: CGFloat) { Paths.edit(path, t) { $0.addLine(to: Silica.Point(x: Double(x), y: Double(y))) } }

@DarwinC("_CGPathAddQuadCurveToPoint")
public func CGPathAddQuadCurveToPoint(_ path: Ref?, _ t: UnsafePointer<CGAffineTransform>?, _ cx: CGFloat, _ cy: CGFloat, _ x: CGFloat, _ y: CGFloat) {
    Paths.edit(path, t) { $0.addQuadCurve(to: Silica.Point(x: Double(x), y: Double(y)), control: Silica.Point(x: Double(cx), y: Double(cy))) }
}

@DarwinC("_CGPathAddCurveToPoint")
public func CGPathAddCurveToPoint(_ path: Ref?, _ t: UnsafePointer<CGAffineTransform>?, _ c1x: CGFloat, _ c1y: CGFloat, _ c2x: CGFloat,
                                  _ c2y: CGFloat, _ x: CGFloat, _ y: CGFloat) {
    Paths.edit(path, t) { $0.addCurve(to: Silica.Point(x: Double(x), y: Double(y)), control1: Silica.Point(x: Double(c1x), y: Double(c1y)), control2: Silica.Point(x: Double(c2x), y: Double(c2y))) }
}

@c(_CGPathCloseSubpath) public func CGPathCloseSubpath(_ path: Ref?) { Paths.edit(path, nil) { $0.closeSubpath() } }

@DarwinC("_CGPathAddRect")
public func CGPathAddRect(_ path: Ref?, _ t: UnsafePointer<CGAffineTransform>?, _ rect: CGRect) {
    Paths.edit(path, t) { $0.addRect(Paths.rect(CGRectStandardize(rect))) }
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
    Paths.edit(path, t) { $0.addEllipse(in: Paths.rect(CGRectStandardize(rect))) }
}

@DarwinC("_CGPathAddRoundedRect")
public func CGPathAddRoundedRect(_ path: Ref?, _ t: UnsafePointer<CGAffineTransform>?, _ rect: CGRect, _ rx: CGFloat, _ ry: CGFloat) {
    Paths.edit(path, t) { $0.addRoundedRect(in: Paths.rect(CGRectStandardize(rect)), cornerSize: Silica.Size(width: Double(rx), height: Double(ry))) }
}

@DarwinC("_CGPathAddArc")
public func CGPathAddArc(_ path: Ref?, _ t: UnsafePointer<CGAffineTransform>?, _ x: CGFloat, _ y: CGFloat, _ radius: CGFloat,
                         _ start: CGFloat, _ end: CGFloat, _ clockwise: Bool) {
    Paths.edit(path, t) {
        $0.addArc(center: Silica.Point(x: Double(x), y: Double(y)), radius: Double(radius),
                  startAngle: Double(start), endAngle: Double(end), clockwise: clockwise)
    }
}

@DarwinC("_CGPathAddArcToPoint")
public func CGPathAddArcToPoint(_ path: Ref?, _ t: UnsafePointer<CGAffineTransform>?, _ x1: CGFloat, _ y1: CGFloat,
                                _ x2: CGFloat, _ y2: CGFloat, _ radius: CGFloat) {
    Paths.edit(path, t) {
        $0.addArc(tangent1End: Silica.Point(x: Double(x1), y: Double(y1)),
                  tangent2End: Silica.Point(x: Double(x2), y: Double(y2)), radius: Double(radius))
    }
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

@c(_CGPathIsEmpty)
public func CGPathIsEmpty(_ path: Ref?) -> Bool { Paths.state(path)?.storage.path.isEmpty ?? true }

@c(_CGPathIsRect)
public func CGPathIsRect(_ path: Ref?, _ rect: UnsafeMutablePointer<CGRect>?) -> Bool {
    guard let bounds = Paths.state(path)?.storage.rectangle else { return false }
    rect?.pointee = Paths.rectangle(bounds)
    return true
}

@c(_CGPathEqualToPath)
public func CGPathEqualToPath(_ a: Ref?, _ b: Ref?) -> Bool {
    Paths.state(a)?.storage.path == Paths.state(b)?.storage.path
}

@DarwinC("_CGPathGetCurrentPoint")
public func CGPathGetCurrentPoint(_ path: Ref?) -> CGPoint {
    guard let point = Paths.state(path)?.storage.path.currentPoint else { return CGPoint(x: 0, y: 0) }
    return CGPoint(x: CGFloat(point.x), y: CGFloat(point.y))
}

@DarwinC("_CGPathGetBoundingBox")
public func CGPathGetBoundingBox(_ path: Ref?) -> CGRect {
    guard let value = Paths.state(path)?.storage.path, !value.isEmpty else {
        return CGRect(origin: CGPoint(x: .infinity, y: .infinity), size: CGSize(width: 0, height: 0))
    }
    return Paths.rectangle(value.controlPointBounds)
}

@DarwinC("_CGPathGetPathBoundingBox")
public func CGPathGetPathBoundingBox(_ path: Ref?) -> CGRect {
    guard let value = Paths.state(path)?.storage.path, !value.isEmpty else {
        return CGRect(origin: CGPoint(x: .infinity, y: .infinity), size: CGSize(width: 0, height: 0))
    }
    return Paths.rectangle(value.boundingRect)
}

@DarwinC("_CGPathContainsPoint")
public func CGPathContainsPoint(_ path: Ref?, _ t: UnsafePointer<CGAffineTransform>?, _ point: CGPoint, _ evenOdd: Bool) -> Bool {
    let point = Silica.Point(x: Double(point.x), y: Double(point.y)).applying(Paths.transform(t) ?? .identity)
    return Paths.state(path)?.storage.path.contains(point, using: evenOdd ? .evenOdd : .winding) ?? false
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
    let value: GradientValue
    init(_ value: GradientValue) { self.value = value }
}

@ObjCClass("CGGradient")
public final class CGGradientObject: NSObject {
    static let states = StateTable<GradientState>()

    @ObjCMethod("dealloc")
    func dealloc() {
        CGGradientObject.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: CGGradientObject.objCClass.pointer)
    }

    @ObjCMethod("_cfTypeID") func cfTypeID() -> UInt { TypeIDs.gradient }
}

@c(_CGGradientGetTypeID) public func CGGradientGetTypeID() -> UInt { TypeIDs.gradient }

private func makeGradient(_ space: Ref?, _ components: UnsafePointer<CGFloat>?, _ locations: UnsafePointer<CGFloat>?,
                          _ count: Int, headroom: Float? = nil) -> Ref? {
    guard let components, let space = ColorSpaces.state(space)?.descriptor, count >= 2,
          space.components > 0, count <= Int.max / (space.components + 1) else { return nil }
    let coordinates = UnsafeBufferPointer(start: components, count: count * (space.components + 1)).map { Double($0) }
    let positions = locations.map { UnsafeBufferPointer(start: $0, count: count).map { Double($0) } }
    guard let value = GradientValue(space: space, components: coordinates, count: count, locations: positions,
                                    headroom: headroom) else { return nil }
    return makeObject(CGGradientObject.objCClass, CGGradientObject.states, GradientState(value))
}

@c(_CGGradientCreateWithColorComponents)
public func CGGradientCreateWithColorComponents(_ space: Ref?, _ components: UnsafePointer<CGFloat>?, _ locations: UnsafePointer<CGFloat>?,
                                                _ count: Int) -> Ref? {
    makeGradient(space, components, locations, count)
}

@DarwinC("_CGGradientCreateWithContentHeadroom")
public func CGGradientCreateWithContentHeadroom(_ headroom: Float, _ space: Ref?, _ components: UnsafePointer<CGFloat>?,
                                                _ locations: UnsafePointer<CGFloat>?, _ count: Int) -> Ref? {
    makeGradient(space, components, locations, count, headroom: headroom)
}

@c(_CGGradientCreateWithColors)
public func CGGradientCreateWithColors(_ space: Ref?, _ colors: Ref?, _ locations: UnsafePointer<CGFloat>?) -> Ref? {
    guard let colors else { return nil }
    let list = NSArray(objCArgument: colors)
    let count = Int(list.count())
    guard count >= 2 else { return nil }
    let descriptor = ColorSpaces.state(space)?.descriptor ?? ColorSpaceDescriptor(named: "kCGColorSpaceGenericRGB")!
    var values: [ColorValue] = []
    for index in 0..<count {
        guard let color = Colors.state(list.object(at: UInt(index)).objcObject), color.pattern == nil,
              let converted = color.value.converted(to: descriptor, indexedTable: ColorSpaces.state(color.space)?.table ?? [],
                                                     base: ColorSpaces.state(ColorSpaces.state(color.space)?.base)?.descriptor) else { return nil }
        values.append(converted)
    }
    let positions = locations.map { UnsafeBufferPointer(start: $0, count: count).map { Double($0) } }
    guard let value = GradientValue(space: descriptor, colors: values, locations: positions) else { return nil }
    return makeObject(CGGradientObject.objCClass, CGGradientObject.states, GradientState(value))
}

@c(_CGGradientRetain) public func CGGradientRetain(_ gradient: Ref?) -> Ref? { ObjCRuntime.retain(gradient) }
@c(_CGGradientRelease) public func CGGradientRelease(_ gradient: Ref?) { ObjCRuntime.release(gradient) }
@DarwinC("_CGGradientGetContentHeadroom")
public func CGGradientGetContentHeadroom(_ gradient: Ref?) -> Float { CGGradientObject.states[gradient]?.value.contentHeadroom ?? 0 }

@DarwinC("_CGContextDrawLinearGradient")
public func CGContextDrawLinearGradient(_ context: Ref?, _ gradient: Ref?, _ start: CGPoint, _ end: CGPoint, _ options: UInt32) {
    guard let value = CGGradientObject.states[gradient]?.value.renderedGradient else { return }
    Contexts.paint(context) {
        $0.linearGradient(value, from: Point(x: Double(start.x), y: Double(start.y)), to: Point(x: Double(end.x), y: Double(end.y)),
                          options: GradientOptions(rawValue: UInt8(truncatingIfNeeded: options)))
    }
}

@DarwinC("_CGContextDrawRadialGradient")
public func CGContextDrawRadialGradient(_ context: Ref?, _ gradient: Ref?, _ startCenter: CGPoint, _ startRadius: CGFloat,
                                        _ endCenter: CGPoint, _ endRadius: CGFloat, _ options: UInt32) {
    guard startRadius >= 0, endRadius >= 0, let value = CGGradientObject.states[gradient]?.value.renderedGradient else { return }
    Contexts.paint(context) {
        $0.radialGradient(value, from: Point(x: Double(startCenter.x), y: Double(startCenter.y)), radius: Double(startRadius),
                          to: Point(x: Double(endCenter.x), y: Double(endCenter.y)), radius: Double(endRadius),
                          options: GradientOptions(rawValue: UInt8(truncatingIfNeeded: options)))
    }
}

// MARK: - Functions and shadings

final class FunctionState: @unchecked Sendable {
    typealias Evaluate = @convention(c) (UnsafeMutableRawPointer?, UnsafePointer<CGFloat>?, UnsafeMutablePointer<CGFloat>?) -> Void
    typealias Release = @convention(c) (UnsafeMutableRawPointer?) -> Void
    let value: FunctionValue

    init(_ value: FunctionValue) { self.value = value }
}

@ObjCClass("CGFunction")
public final class CGFunctionObject: NSObject {
    static let states = StateTable<FunctionState>()

    @ObjCMethod("dealloc")
    func dealloc() {
        CGFunctionObject.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: CGFunctionObject.objCClass.pointer)
    }

    @ObjCMethod("_cfTypeID") func cfTypeID() -> UInt { TypeIDs.function }
}

@c(_CGFunctionGetTypeID) public func CGFunctionGetTypeID() -> UInt { TypeIDs.function }

@c(_CGFunctionCreate)
public func CGFunctionCreate(_ info: UnsafeMutableRawPointer?, _ domainDimension: Int, _ domain: UnsafePointer<CGFloat>?,
                             _ rangeDimension: Int, _ range: UnsafePointer<CGFloat>?, _ callbacks: UnsafeRawPointer?) -> Ref? {
    let word = MemoryLayout<UnsafeRawPointer>.size
    guard domainDimension > 0, domainDimension <= Int.max / 2, rangeDimension > 0, rangeDimension <= Int.max / 2,
          let callbacks, let evaluatePointer = callbacks.load(fromByteOffset: word, as: UnsafeRawPointer?.self) else { return nil }
    let evaluate = unsafeBitCast(evaluatePointer, to: FunctionState.Evaluate.self)
    let release = callbacks.load(fromByteOffset: 2 * word, as: UnsafeRawPointer?.self).map { unsafeBitCast($0, to: FunctionState.Release.self) }
    let domain = domain.map { UnsafeBufferPointer(start: $0, count: domainDimension * 2).map { Double($0) } }
    let range = range.map { UnsafeBufferPointer(start: $0, count: rangeDimension * 2).map { Double($0) } }
    guard let function = FunctionValue(domainDimension: domainDimension, domain: domain, rangeDimension: rangeDimension, range: range,
                                       evaluate: { values in
        let input = values.map { CGFloat($0) }
        var output = [CGFloat](repeating: 0, count: rangeDimension)
        input.withUnsafeBufferPointer { buffer in
            output.withUnsafeMutableBufferPointer { result in evaluate(info, buffer.baseAddress, result.baseAddress) }
        }
        return output.map { Double($0) }
    }, release: { release?(info) }) else { return nil }
    return makeObject(CGFunctionObject.objCClass, CGFunctionObject.states, FunctionState(function))
}

@c(_CGFunctionRetain) public func CGFunctionRetain(_ function: Ref?) -> Ref? { ObjCRuntime.retain(function) }
@c(_CGFunctionRelease) public func CGFunctionRelease(_ function: Ref?) { ObjCRuntime.release(function) }

final class ShadingState: @unchecked Sendable {
    let value: ShadingValue
    private let function: Ref

    init(value: ShadingValue, function: Ref) {
        self.value = value
        self.function = ObjCRuntime.retain(function)!
    }

    deinit { ObjCRuntime.release(function) }
}

@ObjCClass("CGShading")
public final class CGShadingObject: NSObject {
    static let states = StateTable<ShadingState>()

    @ObjCMethod("dealloc")
    func dealloc() {
        CGShadingObject.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: CGShadingObject.objCClass.pointer)
    }

    @ObjCMethod("_cfTypeID") func cfTypeID() -> UInt { TypeIDs.shading }
}

@c(_CGShadingGetTypeID) public func CGShadingGetTypeID() -> UInt { TypeIDs.shading }

private func makeShading(_ space: Ref?, _ function: Ref?, geometry: ShadingValue.Geometry, extendStart: Bool,
                         extendEnd: Bool, headroom: Float? = nil) -> Ref? {
    guard let space = ColorSpaces.state(space)?.descriptor, let function,
          let state = CGFunctionObject.states[function],
          let value = ShadingValue(space: space, function: state.value, geometry: geometry,
                                   extendStart: extendStart, extendEnd: extendEnd, headroom: headroom) else { return nil }
    return makeObject(CGShadingObject.objCClass, CGShadingObject.states, ShadingState(value: value, function: function))
}

private func axialShadingGeometry(_ start: CGPoint, _ end: CGPoint) -> ShadingValue.Geometry {
    .axial(Point(x: Double(start.x), y: Double(start.y)), Point(x: Double(end.x), y: Double(end.y)))
}

private func radialShadingGeometry(_ start: CGPoint, _ startRadius: CGFloat, _ end: CGPoint, _ endRadius: CGFloat) -> ShadingValue.Geometry {
    .radial(Point(x: Double(start.x), y: Double(start.y)), Double(startRadius),
            Point(x: Double(end.x), y: Double(end.y)), Double(endRadius))
}

@DarwinC("_CGShadingCreateAxial")
public func CGShadingCreateAxial(_ space: Ref?, _ start: CGPoint, _ end: CGPoint, _ function: Ref?,
                                 _ extendStart: Bool, _ extendEnd: Bool) -> Ref? {
    makeShading(space, function, geometry: axialShadingGeometry(start, end), extendStart: extendStart, extendEnd: extendEnd)
}

@DarwinC("_CGShadingCreateAxialWithContentHeadroom")
public func CGShadingCreateAxialWithContentHeadroom(_ headroom: Float, _ space: Ref?, _ start: CGPoint, _ end: CGPoint,
                                                    _ function: Ref?, _ extendStart: Bool, _ extendEnd: Bool) -> Ref? {
    makeShading(space, function, geometry: axialShadingGeometry(start, end), extendStart: extendStart, extendEnd: extendEnd,
                headroom: headroom)
}

@DarwinC("_CGShadingCreateRadial")
public func CGShadingCreateRadial(_ space: Ref?, _ start: CGPoint, _ startRadius: CGFloat, _ end: CGPoint, _ endRadius: CGFloat,
                                  _ function: Ref?, _ extendStart: Bool, _ extendEnd: Bool) -> Ref? {
    makeShading(space, function, geometry: radialShadingGeometry(start, startRadius, end, endRadius),
                extendStart: extendStart, extendEnd: extendEnd)
}

@DarwinC("_CGShadingCreateRadialWithContentHeadroom")
public func CGShadingCreateRadialWithContentHeadroom(_ headroom: Float, _ space: Ref?, _ start: CGPoint, _ startRadius: CGFloat,
                                                     _ end: CGPoint, _ endRadius: CGFloat, _ function: Ref?, _ extendStart: Bool,
                                                     _ extendEnd: Bool) -> Ref? {
    makeShading(space, function, geometry: radialShadingGeometry(start, startRadius, end, endRadius),
                extendStart: extendStart, extendEnd: extendEnd, headroom: headroom)
}

@c(_CGShadingRetain) public func CGShadingRetain(_ shading: Ref?) -> Ref? { ObjCRuntime.retain(shading) }
@c(_CGShadingRelease) public func CGShadingRelease(_ shading: Ref?) { ObjCRuntime.release(shading) }

@DarwinC("_CGShadingGetContentHeadroom")
public func CGShadingGetContentHeadroom(_ shading: Ref?) -> Float { CGShadingObject.states[shading]?.value.contentHeadroom ?? 0 }

@c(_CGContextDrawShading)
public func CGContextDrawShading(_ context: Ref?, _ shading: Ref?) {
    guard let value = CGShadingObject.states[shading]?.value else { return }
    Contexts.paint(context) { canvas in
        guard let gradient = value.gradient() else { return }
        switch value.geometry {
        case let .axial(start, end):
            canvas.linearGradient(gradient, from: start, to: end, options: value.options)
        case let .radial(start, startRadius, end, endRadius):
            canvas.radialGradient(gradient, from: start, radius: startRadius, to: end, radius: endRadius, options: value.options)
        }
    }
}
