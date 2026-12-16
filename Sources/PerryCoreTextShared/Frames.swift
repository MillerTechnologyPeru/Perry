import CPerryGeometry
import PerryObjCInterop
import SwiftText

// Core Text's frames: an attributed string's lines set in a path.

/// What a CTFrame holds.
public final class EngineFrame: @unchecked Sendable {
    /// The characters it was made for, and those its lines have.
    public let range: Range<Int>
    public let visibleRange: Range<Int>
    public let lines: [EngineLine]
    /// Where each line starts on its baseline, from the corner of the box
    /// around the path and its curves' control points.
    public let origins: [CGPoint]

    private let corner: CGPoint
    private let isVertical: Bool

    fileprivate init(range: Range<Int>, visibleRange: Range<Int>, lines: [EngineLine], origins: [CGPoint], corner: CGPoint, isVertical: Bool) {
        (self.range, self.visibleRange, self.lines, self.origins) = (range, visibleRange, lines, origins)
        (self.corner, self.isVertical) = (corner, isVertical)
    }

    /// Draws each line where it goes: `drawLine` draws one at the context's
    /// text position. Vertical lines are turned a quarter clockwise.
    public func draw(in context: UnsafeMutableRawPointer, drawLine: (EngineLine) -> Void) {
        for (line, origin) in zip(lines, origins) {
            let x = corner.x + origin.x, y = corner.y + origin.y
            guard isVertical else {
                Graphics.setTextPosition?(context, x, y)
                drawLine(line)
                continue
            }
            Graphics.saveGState?(context)
            Graphics.translateCTM?(context, x, y)
            Graphics.rotateCTM?(context, -.pi / 2)
            Graphics.setTextPosition?(context, 0, 0)
            drawLine(line)
            Graphics.restoreGState?(context)
        }
    }

    /// CTFrameGetLineOrigins. A CFRange past the last line gives nothing; a
    /// length of 0 is to it.
    public func copyOrigins(_ location: Int, _ length: Int, to buffer: UnsafeMutablePointer<CGPoint>?) {
        guard let buffer, location >= 0, length >= 0, location <= origins.count, length <= origins.count - location else { return }
        for (index, origin) in origins[location...].prefix(length > 0 ? length : origins.count).enumerated() { buffer[index] = origin }
    }
}

extension EngineText {
    /// CTFramesetterCreateFrame.
    ///
    /// - Parameters:
    ///   - path: A CGPath; nothing fits in none.
    ///   - attributes: The frame's, such as kCTFrameProgressionAttributeName.
    public func frame(_ range: Range<Int>, path: UnsafeMutableRawPointer?, attributes: UnsafeMutableRawPointer?) -> EngineFrame {
        let attributes = attributes.map(Wrapped.Dictionary.init)
        let progression = FrameAttributes.progression(attributes)
        let outline = FrameAttributes.outline(path, attributes)
        let frame = framesetter.frame(range, in: FrameShape(outline, excluding: FrameAttributes.exclusions(attributes)), progression: progression)
        let points = outline.elements.flatMap(\.points)
        return EngineFrame(range: range, visibleRange: frame.visibleRange, lines: frame.lines.map(line),
                           origins: frame.lines.map { CGPoint(x: CGFloat($0.origin.x), y: CGFloat($0.origin.y)) },
                           corner: CGPoint(x: CGFloat(points.map(\.x).min() ?? 0), y: CGFloat(points.map(\.y).min() ?? 0)),
                           isVertical: progression != .topToBottom)
    }

    /// CTFramesetterSuggestFrameSizeWithConstraints: a width or height that
    /// isn't positive is no constraint.
    public func suggestedSize(_ range: Range<Int>, attributes: UnsafeMutableRawPointer?, constraints: CGSize) -> (size: CGSize, range: Range<Int>) {
        let progression = FrameAttributes.progression(attributes.map(Wrapped.Dictionary.init))
        let size = framesetter.size(range, width: constraints.width > 0 ? Double(constraints.width) : .infinity,
                                    height: constraints.height > 0 ? Double(constraints.height) : .infinity, progression: progression)
        return (CGSize(width: CGFloat(size.width), height: CGFloat(size.height)), size.range)
    }

    private var framesetter: Framesetter {
        Framesetter(typesetter, metrics: { self.frameMetrics(of: $0) }, style: { self.attributes(at: $0)?.paragraph ?? ParagraphStyle() })
    }

    private func line(_ placed: Frame.PlacedLine) -> EngineLine {
        let start = placed.line.range.lowerBound
        let style = attributes(at: start)?.paragraph ?? ParagraphStyle()
        // A paragraph's line heights are its lines' own.
        let changed = placed.metrics == frameMetrics(of: placed.line) ? nil : placed.metrics
        return EngineLine(text: self, range: placed.line.range, offset: startsParagraph(at: start) ? style.firstLineIndent : style.indent,
                          line: placed.line, tokenText: self,
                          metrics: changed.map { EngineMetrics(ascent: $0.ascent, descent: $0.descent, leading: $0.leading) })
    }

    /// Whether a paragraph with a style of its own starts at an index, by
    /// the rule the engine lays lines out with.
    func startsParagraph(at index: Int) -> Bool {
        guard index > 0 else { return true }
        let units = typesetter.text.units
        guard index < units.count else { return false }
        let isPairSplit = units[index - 1] == 0x0D && units[index] == 0x0A
        return [0x0A, 0x0D, 0x2029].contains(units[index - 1]) && !isPairSplit
    }

    /// How tall a line is in a frame, by its fonts' metrics as the provider
    /// has them.
    private func frameMetrics(of line: Line) -> LineMetrics {
        var most = LineMetrics(ascent: 0, descent: 0, leading: 0)
        for placed in line.runs {
            let run = placed.run
            guard attributes.indices.contains(run.style.tag) else { continue }
            let own = attributes[run.style.tag]
            let metrics: EngineMetrics
            if run.style.box == nil, run.font.face != run.style.font.face, let name = Faces.entry(run.font.face)?.name {
                metrics = Fonts.fallback(named: name, insteadOf: own.font).engineMetrics
            } else {
                metrics = own.metrics
            }
            most.ascent = max(most.ascent, metrics.ascent + (run.style.box == nil ? own.ascentInFrames : 0))
            most.descent = max(most.descent, metrics.descent)
            most.leading = max(most.leading, metrics.leading)
        }
        return most
    }

    /// Core Text sets lines of the Mac's oldest fonts further apart: their
    /// ascent is a fifth of the font's height more. Those drawn in another
    /// font's face are as tall as that says.
    static func ascentInFrames(of font: ProviderFont, _ metrics: EngineMetrics) -> Double {
        let family = font.name.prefix { $0 != "-" }
        guard font.isInstalled, ["Helvetica", "Times", "Courier", "Palatino", "Symbol"].contains(family) else { return 0 }
        return (metrics.ascent + metrics.descent) * 0.2
    }
}

/// A frame's attributes, and a hole's, as paths for the engine.
private enum FrameAttributes {
    /// CTFrameProgression: top to bottom 0, right to left 1, left to right
    /// 2. Any other is as 1.
    static func progression(_ attributes: Wrapped.Dictionary?) -> Framesetter.Progression {
        switch number(attributes, "CTFrameProgression") ?? 0 {
        case 0: .topToBottom
        case 2: .leftToRight
        default: .rightToLeft
        }
    }

    /// A path with the fill rule (even-odd 0, winding number 1) and the width
    /// a dictionary gives it.
    static func outline(_ path: UnsafeMutableRawPointer?, _ attributes: Wrapped.Dictionary?) -> FrameShape.Outline {
        FrameShape.Outline(elements(of: path), fillRule: number(attributes, "CTFramePathFillRule") == 1 ? .winding : .evenOdd,
                           width: number(attributes, "CTFramePathWidth") ?? 0)
    }

    /// What text goes around: CGPaths, or dictionaries of one and its
    /// attributes. A frame's attributes may give one path alone too.
    static func exclusions(_ attributes: Wrapped.Dictionary?) -> [FrameShape.Outline] {
        guard let attributes else { return [] }
        var exclusions: [FrameShape.Outline] = []
        if let clippings = attributes.object(forKey: "CTFrameClippingPaths") {
            for clipping in Wrapped.Array(clippings.objcObject).elements {
                if clipping.responds(to: "objectForKey:") {
                    let clipping = Wrapped.Dictionary(clipping.objcObject)
                    exclusions.append(outline(clipping.object(forKey: "CTFramePathClippingPath")?.objcObject, clipping))
                } else {
                    exclusions.append(outline(clipping.objcObject, nil))
                }
            }
        }
        if let path = attributes.object(forKey: "CTFramePathClippingPath") { exclusions.append(outline(path.objcObject, nil)) }
        return exclusions.filter { !$0.elements.isEmpty }
    }

    private static func number(_ attributes: Wrapped.Dictionary?, _ key: String) -> Double? {
        attributes?.object(forKey: key).map { Wrapped.Number($0.objcObject).doubleValue() }
    }

    private static func elements(of path: UnsafeMutableRawPointer?) -> [PathElement] {
        guard let path, let apply = Graphics.pathApply else { return [] }
        var elements: [PathElement] = []
        withUnsafeMutablePointer(to: &elements) { elements in
            apply(path, elements) { elements, element in
                // CGPathElement: a 32-bit type, then the points at a
                // pointer's offset.
                guard let elements = elements?.assumingMemoryBound(to: [PathElement].self), let element else { return }
                let points = element.load(fromByteOffset: MemoryLayout<UnsafeRawPointer>.size, as: UnsafePointer<CGPoint>?.self)
                func point(_ index: Int) -> Point { points.map { Point(x: Double($0[index].x), y: Double($0[index].y)) } ?? Point(x: 0, y: 0) }
                switch element.load(as: Int32.self) {
                case 0: elements.pointee.append(.move(to: point(0)))
                case 1: elements.pointee.append(.line(to: point(0)))
                case 2: elements.pointee.append(.quadCurve(to: point(1), control: point(0)))
                case 3: elements.pointee.append(.curve(to: point(2), control1: point(0), control2: point(1)))
                default: elements.pointee.append(.close)
                }
            }
        }
        return elements
    }
}

private extension PathElement {
    var points: [Point] {
        switch self {
        case .move(let point), .line(let point): [point]
        case .quadCurve(let point, let control): [control, point]
        case .curve(let point, let control1, let control2): [control1, control2, point]
        case .close: []
        }
    }
}
