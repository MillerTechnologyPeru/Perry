import CPerryCoreGraphics
import CPerryGeometry
import CoreGraphicsPrivate
import Glibc
import PerryObjCInterop

// CoreGraphics' geometry functions; the constants are data in
// CPerryCoreGraphics. Rects with negative sizes are standardized first, as
// CoreGraphics does.

/// CoreGraphics' scalar: double on 64-bit Darwin, float on 32-bit.
#if _pointerBitWidth(_32)
public typealias CGFloat = Float
#else
public typealias CGFloat = Double
#endif

// The geometry as Darwin passes it to and from CoreGraphics' C functions
// (@DarwinC): itself on 64-bit, its words on 32-bit.
extension CGPoint: ObjCStructure {
    #if _pointerBitWidth(_32)
    public typealias ObjCType = ObjCWords2
    public static var objCTypeEncoding: String { "{CGPoint=ff}" }
    #else
    public typealias ObjCType = CGPoint
    public static var objCTypeEncoding: String { "{CGPoint=dd}" }
    #endif
}

extension CGSize: ObjCStructure {
    #if _pointerBitWidth(_32)
    public typealias ObjCType = ObjCWords2
    public static var objCTypeEncoding: String { "{CGSize=ff}" }
    #else
    public typealias ObjCType = CGSize
    public static var objCTypeEncoding: String { "{CGSize=dd}" }
    #endif
}

extension CGRect: ObjCStructure {
    #if _pointerBitWidth(_32)
    public typealias ObjCType = ObjCWords4
    public static var objCTypeEncoding: String { "{CGRect={CGPoint=ff}{CGSize=ff}}" }
    #else
    public typealias ObjCType = CGRect
    public static var objCTypeEncoding: String { "{CGRect={CGPoint=dd}{CGSize=dd}}" }
    #endif
}

extension CGAffineTransform: ObjCStructure {
    #if _pointerBitWidth(_32)
    public typealias ObjCType = ObjCWords6
    public static var objCTypeEncoding: String { "{CGAffineTransform=ffffff}" }
    #else
    public typealias ObjCType = CGAffineTransform
    public static var objCTypeEncoding: String { "{CGAffineTransform=dddddd}" }
    #endif
}

extension CGAffineTransformComponents: ObjCStructure {
    #if _pointerBitWidth(_32)
    public typealias ObjCType = ObjCWords6
    public static var objCTypeEncoding: String { "{CGAffineTransformComponents={CGSize=ff}ff{CGVector=ff}}" }
    #else
    public typealias ObjCType = CGAffineTransformComponents
    public static var objCTypeEncoding: String { "{CGAffineTransformComponents={CGSize=dd}dd{CGVector=dd}}" }
    #endif
}

private extension RectangleGeometry where Scalar == CGFloat {
    init(_ rect: CGRect) {
        self.init(x: rect.origin.x, y: rect.origin.y, width: rect.size.width, height: rect.size.height)
    }

    var rect: CGRect { CGRect(origin: CGPoint(x: x, y: y), size: CGSize(width: width, height: height)) }
}

@DarwinC("_CGRectStandardize")
public func CGRectStandardize(_ rect: CGRect) -> CGRect { RectangleGeometry(rect).standardized.rect }

@DarwinC("_CGRectGetMinX") public func CGRectGetMinX(_ rect: CGRect) -> CGFloat { RectangleGeometry(rect).minX }
@DarwinC("_CGRectGetMinY") public func CGRectGetMinY(_ rect: CGRect) -> CGFloat { RectangleGeometry(rect).minY }
@DarwinC("_CGRectGetWidth") public func CGRectGetWidth(_ rect: CGRect) -> CGFloat { abs(rect.size.width) }
@DarwinC("_CGRectGetHeight") public func CGRectGetHeight(_ rect: CGRect) -> CGFloat { abs(rect.size.height) }
@DarwinC("_CGRectGetMaxX") public func CGRectGetMaxX(_ rect: CGRect) -> CGFloat { RectangleGeometry(rect).maxX }
@DarwinC("_CGRectGetMaxY") public func CGRectGetMaxY(_ rect: CGRect) -> CGFloat { RectangleGeometry(rect).maxY }
@DarwinC("_CGRectGetMidX") public func CGRectGetMidX(_ rect: CGRect) -> CGFloat { RectangleGeometry(rect).minX + abs(rect.size.width) / 2 }
@DarwinC("_CGRectGetMidY") public func CGRectGetMidY(_ rect: CGRect) -> CGFloat { RectangleGeometry(rect).minY + abs(rect.size.height) / 2 }
@DarwinC("_CGRectIsNull") public func CGRectIsNull(_ rect: CGRect) -> Bool { RectangleGeometry(rect).isNull }
@DarwinC("_CGRectIsEmpty") public func CGRectIsEmpty(_ rect: CGRect) -> Bool { RectangleGeometry(rect).isEmpty }
@DarwinC("_CGRectIsInfinite") public func CGRectIsInfinite(_ rect: CGRect) -> Bool { RectangleGeometry(rect).isInfinite }
@DarwinC("_CGPointEqualToPoint") public func CGPointEqualToPoint(_ a: CGPoint, _ b: CGPoint) -> Bool { a.x == b.x && a.y == b.y }
@DarwinC("_CGSizeEqualToSize") public func CGSizeEqualToSize(_ a: CGSize, _ b: CGSize) -> Bool { a.width == b.width && a.height == b.height }
@DarwinC("_CGRectEqualToRect") public func CGRectEqualToRect(_ a: CGRect, _ b: CGRect) -> Bool { RectangleGeometry(a).equals(RectangleGeometry(b)) }

@DarwinC("_CGRectContainsPoint")
public func CGRectContainsPoint(_ rect: CGRect, _ point: CGPoint) -> Bool {
    RectangleGeometry(rect).contains(x: point.x, y: point.y)
}

@DarwinC("_CGRectContainsRect")
public func CGRectContainsRect(_ rect: CGRect, _ other: CGRect) -> Bool { RectangleGeometry(rect).contains(RectangleGeometry(other)) }

@DarwinC("_CGRectIntersection")
public func CGRectIntersection(_ a: CGRect, _ b: CGRect) -> CGRect { RectangleGeometry(a).intersection(RectangleGeometry(b)).rect }

@DarwinC("_CGRectIntersectsRect")
public func CGRectIntersectsRect(_ a: CGRect, _ b: CGRect) -> Bool { RectangleGeometry(a).intersects(RectangleGeometry(b)) }

@DarwinC("_CGRectUnion")
public func CGRectUnion(_ a: CGRect, _ b: CGRect) -> CGRect { RectangleGeometry(a).union(RectangleGeometry(b)).rect }

@DarwinC("_CGRectOffset")
public func CGRectOffset(_ rect: CGRect, _ dx: CGFloat, _ dy: CGFloat) -> CGRect { RectangleGeometry(rect).offset(dx: dx, dy: dy).rect }

@DarwinC("_CGRectInset")
public func CGRectInset(_ rect: CGRect, _ dx: CGFloat, _ dy: CGFloat) -> CGRect { RectangleGeometry(rect).inset(dx: dx, dy: dy).rect }

@DarwinC("_CGRectIntegral")
public func CGRectIntegral(_ rect: CGRect) -> CGRect { RectangleGeometry(rect).integral.rect }

// MARK: - Affine transforms

private typealias Matrix = AffineMatrix<CGFloat>

private func matrix(_ t: CGAffineTransform) -> Matrix {
    Matrix(a: t.a, b: t.b, c: t.c, d: t.d, tx: t.tx, ty: t.ty)
}

private func transform(_ t: Matrix) -> CGAffineTransform {
    CGAffineTransform(a: t.a, b: t.b, c: t.c, d: t.d, tx: t.tx, ty: t.ty)
}

@DarwinC("_CGAffineTransformMake")
public func CGAffineTransformMake(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat, _ tx: CGFloat, _ ty: CGFloat) -> CGAffineTransform {
    transform(Matrix(a: a, b: b, c: c, d: d, tx: tx, ty: ty))
}

@DarwinC("_CGAffineTransformMakeTranslation")
public func CGAffineTransformMakeTranslation(_ tx: CGFloat, _ ty: CGFloat) -> CGAffineTransform {
    transform(.translation(x: tx, y: ty))
}

@DarwinC("_CGAffineTransformMakeScale")
public func CGAffineTransformMakeScale(_ sx: CGFloat, _ sy: CGFloat) -> CGAffineTransform {
    transform(.scale(x: sx, y: sy))
}

@DarwinC("_CGAffineTransformMakeRotation")
public func CGAffineTransformMakeRotation(_ angle: CGFloat) -> CGAffineTransform {
    transform(.rotation(angle))
}

/// t1 then t2.
@DarwinC("_CGAffineTransformConcat")
public func CGAffineTransformConcat(_ t1: CGAffineTransform, _ t2: CGAffineTransform) -> CGAffineTransform {
    transform(matrix(t1).followed(by: matrix(t2)))
}

@DarwinC("_CGAffineTransformTranslate")
public func CGAffineTransformTranslate(_ t: CGAffineTransform, _ tx: CGFloat, _ ty: CGFloat) -> CGAffineTransform {
    transform(Matrix.translation(x: tx, y: ty).followed(by: matrix(t)))
}

@DarwinC("_CGAffineTransformScale")
public func CGAffineTransformScale(_ t: CGAffineTransform, _ sx: CGFloat, _ sy: CGFloat) -> CGAffineTransform {
    transform(Matrix.scale(x: sx, y: sy).followed(by: matrix(t)))
}

@DarwinC("_CGAffineTransformRotate")
public func CGAffineTransformRotate(_ t: CGAffineTransform, _ angle: CGFloat) -> CGAffineTransform {
    transform(Matrix.rotation(angle).followed(by: matrix(t)))
}

/// The inverse; a transform that cannot be inverted comes back unchanged.
@DarwinC("_CGAffineTransformInvert")
public func CGAffineTransformInvert(_ t: CGAffineTransform) -> CGAffineTransform {
    transform(matrix(t).inverse)
}

@DarwinC("_CGAffineTransformIsIdentity")
public func CGAffineTransformIsIdentity(_ t: CGAffineTransform) -> Bool { matrix(t) == .identity }

@DarwinC("_CGAffineTransformEqualToTransform")
public func CGAffineTransformEqualToTransform(_ t1: CGAffineTransform, _ t2: CGAffineTransform) -> Bool {
    matrix(t1) == matrix(t2)
}

@DarwinC("_CGPointApplyAffineTransform")
public func CGPointApplyAffineTransform(_ p: CGPoint, _ t: CGAffineTransform) -> CGPoint {
    let result = matrix(t).point(x: p.x, y: p.y)
    return CGPoint(x: result.x, y: result.y)
}

@DarwinC("_CGSizeApplyAffineTransform")
public func CGSizeApplyAffineTransform(_ s: CGSize, _ t: CGAffineTransform) -> CGSize {
    let result = matrix(t).vector(x: s.width, y: s.height)
    return CGSize(width: result.x, height: result.y)
}

/// The bounds of the transformed rect's corners.
@DarwinC("_CGRectApplyAffineTransform")
public func CGRectApplyAffineTransform(_ rect: CGRect, _ t: CGAffineTransform) -> CGRect {
    let result = matrix(t).bounds(x: rect.origin.x, y: rect.origin.y,
                                  width: rect.size.width, height: rect.size.height)
    return CGRect(origin: CGPoint(x: result.x, y: result.y), size: CGSize(width: result.width, height: result.height))
}

/// Breaks a transformation into its constituent operations.
@DarwinC("_CGAffineTransformDecompose")
public func CGAffineTransformDecompose(_ t: CGAffineTransform) -> CGAffineTransformComponents {
    let parts = matrix(t).components
    return CGAffineTransformComponents(scale: CGSize(width: parts.scaleX, height: parts.scaleY),
                                       horizontalShear: parts.shear, rotation: parts.rotation,
                                       translation: CGVector(dx: parts.translationX, dy: parts.translationY))
}

/// Builds a transform from scale, shear, rotation and translation.
@DarwinC("_CGAffineTransformMakeWithComponents")
public func CGAffineTransformMakeWithComponents(_ parts: CGAffineTransformComponents) -> CGAffineTransform {
    transform(AffineComponents(scaleX: parts.scale.width, scaleY: parts.scale.height,
                               shear: parts.horizontalShear, rotation: parts.rotation,
                               translationX: parts.translation.dx, translationY: parts.translation.dy).matrix)
}

/// Splits off `amount` from the edge (CGRectEdge: min x 0, min y 1, max x 2,
/// max y 3) into `slice`, the rest into `remainder`.
@DarwinC("_CGRectDivide")
public func CGRectDivide(_ rect: CGRect, _ slice: UnsafeMutablePointer<CGRect>?, _ remainder: UnsafeMutablePointer<CGRect>?,
                         _ amount: CGFloat, _ edge: UInt32) {
    let result = RectangleGeometry(rect).divided(amount: amount, edge: edge)
    slice?.pointee = result.slice.rect
    remainder?.pointee = result.remainder.rect
}
