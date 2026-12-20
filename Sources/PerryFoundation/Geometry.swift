import CPerryGeometry
import FoundationPrivate
import PerryObjCInterop

// Foundation's NSPoint, NSSize and NSRect functions, which macOS apps call
// as functions (CoreGraphics' CGRect ones are the same structures). The
// rectangles are in a y-up space: NSMinY is the bottom edge. armv7, which
// runs only iOS apps, leaves them out.

#if !arch(arm)

/// What a CGFloat is: 32-bit Mac programs' (i386 and ppc) is a float.
#if arch(i386) || arch(powerpc)
public typealias GeometryValue = Float
#else
public typealias GeometryValue = Double
#endif

// As Objective-C values, for the functions @DarwinC exports: what a
// CGFloat is says the encoding. i386 returns a rectangle through memory (a
// point or size comes back in eax:edx), ppc every structure.
#if arch(i386) || arch(powerpc)
private let geometryCode = "f"
#else
private let geometryCode = "d"
#endif

extension CGPoint: ObjCScalar {
    public static var objCTypeEncoding: String { "{CGPoint=\(geometryCode)\(geometryCode)}" }
    #if arch(powerpc)
    public static var objCReturnsIndirectly: Bool { true }
    #endif
}

extension CGSize: ObjCScalar {
    public static var objCTypeEncoding: String { "{CGSize=\(geometryCode)\(geometryCode)}" }
    #if arch(powerpc)
    public static var objCReturnsIndirectly: Bool { true }
    #endif
}

extension CGRect: ObjCScalar {
    public static var objCTypeEncoding: String {
        "{CGRect={CGPoint=\(geometryCode)\(geometryCode)}{CGSize=\(geometryCode)\(geometryCode)}}"
    }
    #if arch(i386) || arch(powerpc)
    public static var objCReturnsIndirectly: Bool { true }
    #endif
}

extension NSEdgeInsets: ObjCScalar {
    public static var objCTypeEncoding: String { "{NSEdgeInsets=\(geometryCode)\(geometryCode)\(geometryCode)\(geometryCode)}" }
    #if arch(i386) || arch(powerpc)
    public static var objCReturnsIndirectly: Bool { true }
    #endif
}

private extension GeometryRect where Scalar == GeometryValue {
    init(_ value: CGRect) {
        self.init(x: value.origin.x, y: value.origin.y, width: value.size.width, height: value.size.height)
    }

    var rect: CGRect { make(x, y, width, height) }
}

private func make(_ x: GeometryValue, _ y: GeometryValue, _ width: GeometryValue, _ height: GeometryValue) -> CGRect {
    CGRect(origin: CGPoint(x: x, y: y), size: CGSize(width: width, height: height))
}

@DarwinC("_NSEqualPoints")
public func NSEqualPoints(_ a: CGPoint, _ b: CGPoint) -> Bool { a.x == b.x && a.y == b.y }

@DarwinC("_NSEqualSizes")
public func NSEqualSizes(_ a: CGSize, _ b: CGSize) -> Bool { a.width == b.width && a.height == b.height }

@DarwinC("_NSEqualRects")
public func NSEqualRects(_ a: CGRect, _ b: CGRect) -> Bool { GeometryRect(a) == GeometryRect(b) }

@DarwinC("_NSEdgeInsetsEqual")
public func NSEdgeInsetsEqual(_ a: NSEdgeInsets, _ b: NSEdgeInsets) -> Bool {
    a.top == b.top && a.left == b.left && a.bottom == b.bottom && a.right == b.right
}

@DarwinC("_NSIsEmptyRect")
public func NSIsEmptyRect(_ rect: CGRect) -> Bool { GeometryRect(rect).isEmpty }

@DarwinC("_NSInsetRect")
public func NSInsetRect(_ rect: CGRect, _ dx: GeometryValue, _ dy: GeometryValue) -> CGRect {
    GeometryRect(rect).inset(dx: dx, dy: dy).rect
}

@DarwinC("_NSOffsetRect")
public func NSOffsetRect(_ rect: CGRect, _ dx: GeometryValue, _ dy: GeometryValue) -> CGRect {
    GeometryRect(rect).offset(dx: dx, dy: dy).rect
}

@DarwinC("_NSIntegralRect")
public func NSIntegralRect(_ rect: CGRect) -> CGRect { GeometryRect(rect).integral.rect }

@DarwinC("_NSIntegralRectWithOptions")
public func NSIntegralRectWithOptions(_ rect: CGRect, _ options: UInt64) -> CGRect {
    GeometryRect(rect).integral(options: options).rect
}

@DarwinC("_NSUnionRect")
public func NSUnionRect(_ a: CGRect, _ b: CGRect) -> CGRect { GeometryRect(a).union(GeometryRect(b)).rect }

@DarwinC("_NSIntersectionRect")
public func NSIntersectionRect(_ a: CGRect, _ b: CGRect) -> CGRect {
    GeometryRect(a).intersection(GeometryRect(b)).rect
}

@DarwinC("_NSIntersectsRect")
public func NSIntersectsRect(_ a: CGRect, _ b: CGRect) -> Bool {
    !GeometryRect(a).intersection(GeometryRect(b)).isEmpty
}

@DarwinC("_NSContainsRect")
public func NSContainsRect(_ a: CGRect, _ b: CGRect) -> Bool { GeometryRect(a).contains(GeometryRect(b)) }

@DarwinC("_NSPointInRect")
public func NSPointInRect(_ point: CGPoint, _ rect: CGRect) -> Bool {
    GeometryRect(rect).contains(x: point.x, y: point.y)
}

@DarwinC("_NSMouseInRect")
public func NSMouseInRect(_ point: CGPoint, _ rect: CGRect, _ flipped: Bool) -> Bool {
    GeometryRect(rect).contains(x: point.x, y: point.y, flipped: flipped)
}

@DarwinC("_NSDivideRect")
public func NSDivideRect(_ rect: CGRect, _ slice: UnsafeMutablePointer<CGRect>?, _ remainder: UnsafeMutablePointer<CGRect>?,
                         _ amount: GeometryValue, _ edge: UInt) {
    let result = GeometryRect(rect).divided(amount: amount, edge: edge)
    slice?.pointee = result.slice.rect
    remainder?.pointee = result.remainder.rect
}

// MARK: - Strings

private func number(_ value: GeometryValue) -> String { GeometryText.number(value) }

private func numbers(_ string: id?, count: Int) -> [GeometryValue] {
    GeometryText.numbers(Strings.value(of: string) ?? "", count: count).map { GeometryValue($0) }
}

/// "{x, y}"
@DarwinC("_NSStringFromPoint")
public func NSStringFromPoint(_ point: CGPoint) -> id? { Strings.autoreleased("{\(number(point.x)), \(number(point.y))}") }

/// "{width, height}"
@DarwinC("_NSStringFromSize")
public func NSStringFromSize(_ size: CGSize) -> id? { Strings.autoreleased("{\(number(size.width)), \(number(size.height))}") }

/// "{{x, y}, {width, height}}"
@DarwinC("_NSStringFromRect")
public func NSStringFromRect(_ rect: CGRect) -> id? {
    Strings.autoreleased("{{\(number(rect.origin.x)), \(number(rect.origin.y))}, {\(number(rect.size.width)), \(number(rect.size.height))}}")
}

@c(_NSPointFromString)
public func NSPointFromString(_ string: id?) -> CGPoint {
    let n = numbers(string, count: 2)
    return CGPoint(x: n[0], y: n[1])
}

@c(_NSSizeFromString)
public func NSSizeFromString(_ string: id?) -> CGSize {
    let n = numbers(string, count: 2)
    return CGSize(width: n[0], height: n[1])
}

@c(_NSRectFromString)
public func NSRectFromString(_ string: id?) -> CGRect {
    let n = numbers(string, count: 4)
    return make(n[0], n[1], n[2], n[3])
}

#endif
