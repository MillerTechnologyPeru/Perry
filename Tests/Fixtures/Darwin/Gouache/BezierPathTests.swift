import AppKit
import CoreGraphics
import Foundation

// NSBezierPath: its steps as the documentation describes them, and what it
// paints. The painted pixels were compared with the system's own AppKit on
// macOS 27.0.1.

private func near(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) < 1e-6 }
private func near(_ a: NSRect, _ b: NSRect) -> Bool { near(a.minX, b.minX) && near(a.minY, b.minY) && near(a.width, b.width) && near(a.height, b.height) }

private func runStepTests() {
    let path = NSBezierPath()
    check(path.isEmpty && path.elementCount == 0, "a new path is empty")
    check(path.lineWidth == 1 && path.lineCapStyle == .butt && path.lineJoinStyle == .miter && path.miterLimit == 10
          && path.windingRule == .nonZero && near(path.flatness, 0.6), "with the default line style")
    path.move(to: NSPoint(x: 1, y: 2))
    path.line(to: NSPoint(x: 11, y: 2))
    path.relativeLine(to: NSPoint(x: 0, y: 10))
    check(path.currentPoint == NSPoint(x: 11, y: 12), "relative steps start at the current point")
    path.close()
    check(path.elementCount == 4 && path.currentPoint == NSPoint(x: 1, y: 2), "closing returns to the start")
    check(path.element(at: 0) == .moveTo && path.element(at: 1) == .lineTo && path.element(at: 3) == .closePath, "the steps are kept")
    var points = [NSPoint](repeating: .zero, count: 3)
    _ = path.element(at: 2, associatedPoints: &points)
    check(points[0] == NSPoint(x: 11, y: 12), "with their points")
    points[0] = NSPoint(x: 11, y: 22)
    path.setAssociatedPoints(&points, at: 2)
    check(near(path.bounds, NSRect(x: 1, y: 2, width: 10, height: 20)), "which can be replaced")

    let curve = NSBezierPath()
    curve.move(to: .zero)
    curve.curve(to: NSPoint(x: 30, y: 0), controlPoint1: NSPoint(x: 0, y: 40), controlPoint2: NSPoint(x: 30, y: 40))
    check(near(curve.bounds, NSRect(x: 0, y: 0, width: 30, height: 30)), "bounds are those of the curve")
    check(near(curve.controlPointBounds, NSRect(x: 0, y: 0, width: 30, height: 40)), "control point bounds include the control points")
    let flat = curve.flattened
    check(flat.elementCount > 4 && (0..<flat.elementCount).allSatisfy { flat.element(at: $0) != .curveTo } && abs(flat.bounds.height - 30) < 1,
          "a flattened path is lines that follow the curve")
    let back = curve.reversed
    _ = back.element(at: 0, associatedPoints: &points)
    check(points[0] == NSPoint(x: 30, y: 0) && back.currentPoint == .zero && near(back.bounds, curve.bounds), "a reversed path runs from end to start")

    let square = NSBezierPath(rect: NSRect(x: 0, y: 0, width: 30, height: 30))
    square.appendRect(NSRect(x: 10, y: 10, width: 10, height: 10))
    check(square.contains(NSPoint(x: 15, y: 15)) && !square.contains(NSPoint(x: 40, y: 15)), "non-zero winding fills the inner square")
    square.windingRule = .evenOdd
    check(!square.contains(NSPoint(x: 15, y: 15)) && square.contains(NSPoint(x: 5, y: 5)), "even-odd leaves it out")

    var move = AffineTransform()
    move.translate(x: 5, y: 7)
    square.transform(using: move)
    check(near(square.bounds, NSRect(x: 5, y: 7, width: 30, height: 30)), "a transform moves every point")

    let oval = NSBezierPath(ovalIn: NSRect(x: 0, y: 0, width: 20, height: 10))
    check(near(oval.bounds, NSRect(x: 0, y: 0, width: 20, height: 10)) && !oval.contains(NSPoint(x: 1, y: 1)), "an oval fits its rectangle")
    let rounded = NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: 20, height: 20), xRadius: 50, yRadius: 50)
    check(near(rounded.bounds, NSRect(x: 0, y: 0, width: 20, height: 20)) && !rounded.contains(NSPoint(x: 1, y: 1)), "a large radius is held to half the side")

    let arc = NSBezierPath()
    arc.appendArc(withCenter: .zero, radius: 10, startAngle: 0, endAngle: 90)
    check(arc.element(at: 0) == .moveTo && near(arc.currentPoint.x, 0) && near(arc.currentPoint.y, 10), "an arc runs counterclockwise in degrees")
    let joined = NSBezierPath()
    joined.move(to: .zero)
    joined.appendArc(withCenter: .zero, radius: 10, startAngle: 0, endAngle: 90)
    check(joined.element(at: 1) == .lineTo, "with a line from the current point")

    square.lineWidth = 4
    square.setLineDash([3, 2], count: 2, phase: 1)
    let copy = square.copy() as! NSBezierPath
    var dash = [CGFloat](repeating: 0, count: 2), count = 0, phase: CGFloat = 0
    copy.getLineDash(&dash, count: &count, phase: &phase)
    check(copy.lineWidth == 4 && copy.windingRule == .evenOdd && copy.elementCount == square.elementCount && dash == [3, 2] && count == 2 && phase == 1,
          "a copy has the steps and the line style")
    check(NSBezierPath(cgPath: square.cgPath).elementCount == square.elementCount, "a path goes to CoreGraphics and back")
    square.removeAllPoints()
    check(square.isEmpty, "removeAllPoints empties it")
}

private func runPaintTests() {
    let white = [255, 255, 255, 255], black = [0, 0, 0, 255], red = [255, 0, 0, 255], blue = [0, 0, 255, 255]
    let shapes = drawingCanvas {
        NSColor.blue.setFill()
        NSBezierPath(ovalIn: NSRect(x: 2, y: 2, width: 28, height: 20)).fill()
        NSColor.red.setStroke()
        let line = NSBezierPath()
        line.move(to: NSPoint(x: 2, y: 32))
        line.line(to: NSPoint(x: 62, y: 32))
        line.lineWidth = 2
        line.setLineDash([6, 3], count: 2, phase: 0)
        line.stroke()
        let holed = NSBezierPath(rect: NSRect(x: 4, y: 38, width: 24, height: 22))
        holed.appendRect(NSRect(x: 10, y: 44, width: 12, height: 10))
        holed.windingRule = .evenOdd
        NSColor.black.setFill()
        holed.fill()
    }
    check(pixel(shapes, 16, 52, is: blue) && pixel(shapes, 3, 61, is: white), "an oval is filled in the fill color")
    check(pixel(shapes, 4, 31, is: red) && pixel(shapes, 9, 31, is: white) && pixel(shapes, 12, 31, is: red), "a dashed line is stroked in the stroke color")
    check(pixel(shapes, 6, 10, is: black) && pixel(shapes, 16, 16, is: white), "even-odd leaves the hole")

    let clipped = drawingCanvas {
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(ovalIn: NSRect(x: 4, y: 4, width: 40, height: 40)).addClip()
        NSColor.red.setFill()
        NSBezierPath.fill(NSRect(x: 0, y: 0, width: 64, height: 30))
        NSGraphicsContext.restoreGraphicsState()
        NSColor.black.setFill()
        NSBezierPath(rect: NSRect(x: 50, y: 50, width: 8, height: 8)).fill()
        NSColor.blue.setStroke()
        NSBezierPath.strokeLine(from: NSPoint(x: 0, y: 62.5), to: NSPoint(x: 64, y: 62.5))
    }
    check(pixel(clipped, 24, 50, is: red) && pixel(clipped, 6, 58, is: white) && pixel(clipped, 24, 30, is: white), "addClip limits the fill to the shape and the rectangle")
    check(pixel(clipped, 54, 10, is: black), "and a restore lifts the clip")
    check(pixel(clipped, 30, 1, is: blue) && pixel(clipped, 30, 2, is: white), "a one point line on a half point covers one row")
}

func runBezierPathTests() {
    runStepTests()
    runPaintTests()
}
