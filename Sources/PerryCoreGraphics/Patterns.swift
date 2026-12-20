import Cairo
import CCairo
import CPerryCoreGraphics
import Glibc
import PerryObjCInterop

final class PatternState: @unchecked Sendable {
    typealias Draw = @convention(c) (Ref?, Ref?) -> Void
    typealias Release = @convention(c) (Ref?) -> Void

    let info: Ref?
    let bounds: CGRect
    let matrix: CGAffineTransform
    let xStep: CGFloat
    let yStep: CGFloat
    let colored: Bool
    let draw: Draw
    let release: Release?

    init(info: Ref?, bounds: CGRect, matrix: CGAffineTransform, xStep: CGFloat, yStep: CGFloat, colored: Bool,
         draw: Draw, release: Release?) {
        self.info = info
        self.bounds = bounds
        self.matrix = matrix
        self.xStep = xStep
        self.yStep = yStep
        self.colored = colored
        self.draw = draw
        self.release = release
    }

    deinit { release?(info) }

    func makeTile(tint: (Double, Double, Double)?) -> Cairo.Surface.Image? {
        // Limit allocation only when a cell is rendered; large pattern descriptors are valid.
        guard xStep.isFinite, yStep.isFinite, xStep > 0, yStep > 0,
              xStep <= 4096, yStep <= 4096, xStep * yStep <= 4_194_304 else { return nil }
        let width = Int(xStep.rounded(.up)), height = Int(yStep.rounded(.up))
        guard let tile = try? Cairo.Surface.Image(format: .argb32, width: width, height: height) else { return nil }
        let space = CGColorSpaceCreateDeviceRGB()
        defer { ObjCRuntime.release(space) }
        tile.withUnsafeMutableBytes { pixels in
            guard let bitmap = CGBitmapContextCreate(pixels, width, height, 8, tile.stride, space, 2 | PixelFormat.byteOrder32Host) else {
                return
            }
            defer { ObjCRuntime.release(bitmap) }
            CGContextScaleCTM(bitmap, CGFloat(width) / xStep, CGFloat(height) / yStep)
            CGContextTranslateCTM(bitmap, -bounds.origin.x, -bounds.origin.y)
            CGContextClipToRect(bitmap, bounds)
            draw(info, bitmap)
            guard let tint else { return }
            for y in 0..<height {
                (pixels + y * tile.stride).withMemoryRebound(to: UInt32.self, capacity: width) { row in
                    for x in 0..<width {
                        let alpha = row[x] >> 24
                        let r = UInt32(tint.0 * Double(alpha))
                        let g = UInt32(tint.1 * Double(alpha))
                        let b = UInt32(tint.2 * Double(alpha))
                        row[x] = alpha << 24 | r << 16 | g << 8 | b
                    }
                }
            }
        }
        tile.withUnsafePointer { cairo_surface_mark_dirty($0) }
        return tile
    }
}

@ObjCClass("CGPattern")
final class CGPatternObject: NSObject {
    static let states = StateTable<PatternState>()

    @ObjCMethod("dealloc")
    func dealloc() {
        let state = Self.states[objcObject]
        Self.states.remove(objcObject)
        withExtendedLifetime(state) {}
        ObjCRuntime.superDealloc(objcObject, definedOn: CGPatternObject.objCClass.pointer)
    }

    @ObjCMethod("_cfTypeID") func cfTypeID() -> UInt { 84 }
}

@DarwinC("_CGPatternCreate")
public func CGPatternCreate(_ info: Ref?, _ bounds: CGRect, _ matrix: CGAffineTransform,
                            _ xStep: CGFloat, _ yStep: CGFloat, _ tiling: Int32, _ colored: Bool,
                            _ callbacks: UnsafeRawPointer?) -> Ref? {
    guard let callbacks, callbacks.load(as: UInt32.self) == 0, (0...2).contains(tiling) else { return nil }
    let offset = MemoryLayout<Ref?>.stride
    guard let draw = callbacks.load(fromByteOffset: offset, as: PatternState.Draw?.self) else { return nil }
    let release = callbacks.load(fromByteOffset: offset * 2, as: PatternState.Release?.self)
    return makeObject(CGPatternObject.objCClass, CGPatternObject.states,
                      PatternState(info: info, bounds: bounds, matrix: matrix, xStep: xStep, yStep: yStep,
                                   colored: colored, draw: draw, release: release))
}

@c(_CGPatternGetTypeID) public func CGPatternGetTypeID() -> UInt { 84 }
@c(_CGPatternRetain) public func CGPatternRetain(_ pattern: Ref?) -> Ref? { ObjCRuntime.retain(pattern) }
@c(_CGPatternRelease) public func CGPatternRelease(_ pattern: Ref?) { ObjCRuntime.release(pattern) }

@c(_CGContextSetStrokePattern)
public func CGContextSetStrokePattern(_ context: Ref?, _ pattern: Ref?, _ components: UnsafePointer<CGFloat>?) {
    Contexts.canvas(context)?.setStrokePattern(CGPatternObject.states[pattern], components: components)
}

@c(_CGContextSetFillPattern)
public func CGContextSetFillPattern(_ context: Ref?, _ pattern: Ref?, _ components: UnsafePointer<CGFloat>?) {
    Contexts.canvas(context)?.setFillPattern(CGPatternObject.states[pattern], components: components)
}

@DarwinC("_CGContextSetPatternPhase")
public func CGContextSetPatternPhase(_ context: Ref?, _ phase: CGSize) {
    Contexts.canvas(context)?.patternPhase = (Double(phase.width), Double(phase.height))
}
