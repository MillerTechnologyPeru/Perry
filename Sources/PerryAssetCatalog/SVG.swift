// SVG documents, as asset catalogs keep vector images that Xcode was given
// as SVG: the shapes they fill and stroke, flattened to paths in the
// image's own coordinates (points from the top left), for a graphics
// context to draw. What icons use: groups, paths, the basic shapes,
// transforms, solid colors and opacity; not gradients, patterns, text,
// clipping, masks, CSS style sheets or <use>.

import Glibc

public struct SVGImage {
    public struct Point: Equatable {
        public var x: Double, y: Double
        public init(x: Double, y: Double) { (self.x, self.y) = (x, y) }
    }

    public enum Segment: Equatable {
        case move(Point)
        case line(Point)
        case curve(Point, Point, Point)
        case close
    }

    /// Red, green, blue and alpha, from 0 to 1.
    public struct Color: Equatable {
        public var red: Double, green: Double, blue: Double, alpha: Double
        public init(red: Double, green: Double, blue: Double, alpha: Double) {
            (self.red, self.green, self.blue, self.alpha) = (red, green, blue, alpha)
        }
    }

    public struct Shape: Equatable {
        public var path: [Segment]
        public var fill: Color?
        public var evenOdd: Bool
        public var stroke: Color?
        public var strokeWidth: Double
        public var clearsBehind: Bool
    }

    /// The image's size in points: its width and height, else its viewBox's.
    public var width: Double, height: Double
    public var shapes: [Shape]

    public init?(_ bytes: [UInt8]) {
        self.init(bytes, monochromeSymbol: false)
    }

    public init?(_ bytes: [UInt8], monochromeSymbol: Bool) {
        guard let root = XML.parse(String(decoding: bytes, as: UTF8.self)), root.name == "svg" else { return nil }
        let box = root.attributes["viewBox"].map(SVGImage.numbers) ?? []
        let viewBox = box.count == 4 && box[2] > 0 && box[3] > 0 ? box : nil
        guard let width = SVGImage.length(root.attributes["width"]) ?? viewBox?[2],
              let height = SVGImage.length(root.attributes["height"]) ?? viewBox?[3], width > 0, height > 0 else { return nil }
        (self.width, self.height) = (width, height)
        var transform = Transform.identity
        if let viewBox {
            // preserveAspectRatio's default, xMidYMid meet.
            let scale = min(width / viewBox[2], height / viewBox[3])
            transform = Transform(a: scale, b: 0, c: 0, d: scale,
                                  e: (width - viewBox[2] * scale) / 2 - viewBox[0] * scale,
                                  f: (height - viewBox[3] * scale) / 2 - viewBox[1] * scale)
        }
        shapes = []
        let layers = monochromeSymbol ? Self.monochromeStyles(in: root) : nil
        add(root, transform, Style(), symbolLayers: layers)
    }

    // MARK: Elements

    private struct Style {
        var fill: Color? = Color(red: 0, green: 0, blue: 0, alpha: 1)
        var fillOpacity = 1.0
        var evenOdd = false
        var stroke: Color?
        var strokeOpacity = 1.0
        var strokeWidth = 1.0
        var opacity = 1.0
    }

    private static func declarations(_ text: String) -> [String: String] {
        var result: [String: String] = [:]
        for declaration in text.split(separator: ";") {
            let pair = declaration.split(separator: ":", maxSplits: 1).map { $0.trimmingSpaces }
            if pair.count == 2 { result[pair[0]] = pair[1] }
        }
        return result
    }

    private static func monochromeStyles(in root: XML.Element) -> [String: [String: String]] {
        var styles: [String: [String: String]] = [:]
        for defs in root.children where defs.name == "defs" {
            for style in defs.children where style.name == "style" {
                for rule in style.text.split(separator: "}") {
                    let parts = rule.split(separator: "{", maxSplits: 1)
                    guard parts.count == 2 else { continue }
                    let selector = parts[0].trimmingSpaces
                    guard selector.hasPrefix(".monochrome-") else { continue }
                    styles[String(selector.dropFirst())] = declarations(String(parts[1]))
                }
            }
        }
        return styles
    }

    private mutating func add(_ element: XML.Element, _ parent: Transform, _ inherited: Style,
                              symbolLayers: [String: [String: String]]?) {
        var properties = element.attributes
        properties.merge(Self.declarations(properties["style"] ?? "")) { _, inline in inline }
        var clearsBehind = false
        // CoreUI stores symbol outlines as traced paths, with the monochrome
        // layer style supplying their fill, opacity, and knockout.
        if let symbolLayers, let layer = properties["class"]?.split(whereSeparator: \.isWhitespace)
            .first(where: { $0.hasPrefix("monochrome-") }) {
            let layerStyle = symbolLayers[String(layer)]
            clearsBehind = layerStyle?["-sfsymbols-clear-behind"] == "true"
            properties["fill"] = "black"
            properties["stroke"] = "none"
            if let opacity = layerStyle?["opacity"], !clearsBehind { properties["opacity"] = opacity }
        }
        if properties["display"] == "none" || properties["visibility"] == "hidden" { return }
        var style = inherited
        if let fill = properties["fill"] { style.fill = SVGImage.color(fill, current: inherited.fill) }
        if let stroke = properties["stroke"] { style.stroke = SVGImage.color(stroke, current: inherited.stroke) }
        if let value = properties["fill-opacity"].flatMap(Double.init) { style.fillOpacity = value }
        if let value = properties["stroke-opacity"].flatMap(Double.init) { style.strokeOpacity = value }
        if let value = SVGImage.length(properties["stroke-width"]) { style.strokeWidth = value }
        if let rule = properties["fill-rule"] { style.evenOdd = rule == "evenodd" }
        // Group opacity, approximated by the opacity of what's in it.
        if let value = properties["opacity"].flatMap(Double.init) { style.opacity *= value }
        let transform = properties["transform"].map { SVGImage.transform($0).then(parent) } ?? parent

        var path: [Segment] = []
        let number = { (name: String) in SVGImage.length(properties[name]) ?? 0 }
        switch element.name {
        case "svg", "g", "a", "switch":
            for child in element.children { add(child, transform, style, symbolLayers: symbolLayers) }
            return
        case "path": path = SVGImage.path(properties["d"] ?? "")
        case "rect":
            let (x, y, w, h) = (number("x"), number("y"), number("width"), number("height"))
            var rx = SVGImage.length(properties["rx"]), ry = SVGImage.length(properties["ry"])
            if rx == nil { rx = ry }
            if ry == nil { ry = rx }
            let (r, s) = (min(rx ?? 0, w / 2), min(ry ?? 0, h / 2))
            if r > 0, s > 0 {
                path = [.move(Point(x: x + r, y: y))]
                path += [.line(Point(x: x + w - r, y: y))] + SVGImage.arc(from: Point(x: x + w - r, y: y), to: Point(x: x + w, y: y + s), r, s, 0, false, true)
                path += [.line(Point(x: x + w, y: y + h - s))] + SVGImage.arc(from: Point(x: x + w, y: y + h - s), to: Point(x: x + w - r, y: y + h), r, s, 0, false, true)
                path += [.line(Point(x: x + r, y: y + h))] + SVGImage.arc(from: Point(x: x + r, y: y + h), to: Point(x: x, y: y + h - s), r, s, 0, false, true)
                path += [.line(Point(x: x, y: y + s))] + SVGImage.arc(from: Point(x: x, y: y + s), to: Point(x: x + r, y: y), r, s, 0, false, true)
                path.append(.close)
            } else if w > 0, h > 0 {
                path = [.move(Point(x: x, y: y)), .line(Point(x: x + w, y: y)), .line(Point(x: x + w, y: y + h)), .line(Point(x: x, y: y + h)), .close]
            }
        case "circle", "ellipse":
            let (cx, cy) = (number("cx"), number("cy"))
            let rx = element.name == "circle" ? number("r") : number("rx")
            let ry = element.name == "circle" ? number("r") : number("ry")
            guard rx > 0, ry > 0 else { return }
            let start = Point(x: cx + rx, y: cy), opposite = Point(x: cx - rx, y: cy)
            path = [.move(start)] + SVGImage.arc(from: start, to: opposite, rx, ry, 0, false, true)
                + SVGImage.arc(from: opposite, to: start, rx, ry, 0, false, true) + [.close]
        case "line":
            path = [.move(Point(x: number("x1"), y: number("y1"))), .line(Point(x: number("x2"), y: number("y2")))]
        case "polygon", "polyline":
            let values = SVGImage.numbers(properties["points"] ?? "")
            let points = stride(from: 0, to: values.count - 1, by: 2).map { Point(x: values[$0], y: values[$0 + 1]) }
            guard let first = points.first else { return }
            path = [.move(first)] + points.dropFirst().map { .line($0) } + (element.name == "polygon" ? [.close] : [])
        default:
            // defs, metadata, title, Inkscape's and anything else not drawn.
            return
        }
        guard !path.isEmpty else { return }
        let fill = style.fill.map { Color(red: $0.red, green: $0.green, blue: $0.blue, alpha: $0.alpha * style.fillOpacity * style.opacity) }
        let stroke = style.stroke.map { Color(red: $0.red, green: $0.green, blue: $0.blue, alpha: $0.alpha * style.strokeOpacity * style.opacity) }
        guard fill != nil || (stroke != nil && style.strokeWidth > 0) else { return }
        shapes.append(Shape(path: path.map(transform.apply), fill: fill, evenOdd: style.evenOdd, stroke: stroke,
                            strokeWidth: style.strokeWidth * transform.scale, clearsBehind: clearsBehind))
    }

    // MARK: Paths

    /// A path's data: its commands, absolute or relative, as moves, lines,
    /// cubic curves and closes.
    static func path(_ data: String) -> [Segment] {
        var scanner = Scanner(data)
        var segments: [Segment] = []
        var current = Point(x: 0, y: 0), start = current
        var lastControl: Point?, lastQuadratic: Point?
        var command: Character = " "
        while true {
            scanner.skipSeparators()
            guard let next = scanner.peek else { break }
            if next.isLetter {
                command = next
                scanner.advance()
            } else if command == " " {
                break
            }
            let relative = command.isLowercase
            let base = relative ? current : Point(x: 0, y: 0)
            func point() -> Point? {
                guard let x = scanner.number(), let y = scanner.number() else { return nil }
                return Point(x: base.x + x, y: base.y + y)
            }
            var control: Point?, quadratic: Point?
            switch command.lowercased() {
            case "m":
                guard let p = point() else { return segments }
                segments.append(.move(p))
                (current, start) = (p, p)
                // Further pairs after a move are lines.
                command = relative ? "l" : "L"
            case "l":
                guard let p = point() else { return segments }
                segments.append(.line(p))
                current = p
            case "h":
                guard let x = scanner.number() else { return segments }
                current = Point(x: relative ? current.x + x : x, y: current.y)
                segments.append(.line(current))
            case "v":
                guard let y = scanner.number() else { return segments }
                current = Point(x: current.x, y: relative ? current.y + y : y)
                segments.append(.line(current))
            case "c":
                guard let c1 = point(), let c2 = point(), let p = point() else { return segments }
                segments.append(.curve(c1, c2, p))
                (control, current) = (c2, p)
            case "s":
                let c1 = lastControl.map { Point(x: 2 * current.x - $0.x, y: 2 * current.y - $0.y) } ?? current
                guard let c2 = point(), let p = point() else { return segments }
                segments.append(.curve(c1, c2, p))
                (control, current) = (c2, p)
            case "q", "t":
                let q: Point
                if command.lowercased() == "q" {
                    guard let given = point() else { return segments }
                    q = given
                } else {
                    q = lastQuadratic.map { Point(x: 2 * current.x - $0.x, y: 2 * current.y - $0.y) } ?? current
                }
                guard let p = point() else { return segments }
                segments.append(.curve(Point(x: current.x + 2 / 3 * (q.x - current.x), y: current.y + 2 / 3 * (q.y - current.y)),
                                       Point(x: p.x + 2 / 3 * (q.x - p.x), y: p.y + 2 / 3 * (q.y - p.y)), p))
                (quadratic, current) = (q, p)
            case "a":
                guard let rx = scanner.number(), let ry = scanner.number(), let rotation = scanner.number(),
                      let large = scanner.flag(), let sweep = scanner.flag(), let p = point() else { return segments }
                segments += arc(from: current, to: p, abs(rx), abs(ry), rotation, large, sweep)
                current = p
            case "z":
                segments.append(.close)
                current = start
                command = " "
            default:
                return segments
            }
            (lastControl, lastQuadratic) = (control, quadratic)
        }
        return segments
    }

    /// An elliptical arc as cubic curves, from its endpoints, as SVG's
    /// implementation notes convert it to its center.
    static func arc(from: Point, to: Point, _ rx: Double, _ ry: Double, _ degrees: Double, _ large: Bool, _ sweep: Bool) -> [Segment] {
        guard from != to else { return [] }
        guard rx > 0, ry > 0 else { return [.line(to)] }
        let phi = degrees * .pi / 180, (cosPhi, sinPhi) = (cos(phi), sin(phi))
        let dx = (from.x - to.x) / 2, dy = (from.y - to.y) / 2
        let x1 = cosPhi * dx + sinPhi * dy, y1 = -sinPhi * dx + cosPhi * dy
        var (rx, ry) = (rx, ry)
        let lambda = x1 * x1 / (rx * rx) + y1 * y1 / (ry * ry)
        if lambda > 1 { (rx, ry) = (rx * lambda.squareRoot(), ry * lambda.squareRoot()) }
        let numerator = rx * rx * ry * ry - rx * rx * y1 * y1 - ry * ry * x1 * x1
        let denominator = rx * rx * y1 * y1 + ry * ry * x1 * x1
        var factor = denominator == 0 ? 0 : max(0, numerator / denominator).squareRoot()
        if large == sweep { factor = -factor }
        let cx1 = factor * rx * y1 / ry, cy1 = -factor * ry * x1 / rx
        let cx = cosPhi * cx1 - sinPhi * cy1 + (from.x + to.x) / 2
        let cy = sinPhi * cx1 + cosPhi * cy1 + (from.y + to.y) / 2
        func angle(_ ux: Double, _ uy: Double, _ vx: Double, _ vy: Double) -> Double { atan2(ux * vy - uy * vx, ux * vx + uy * vy) }
        let theta = angle(1, 0, (x1 - cx1) / rx, (y1 - cy1) / ry)
        var delta = angle((x1 - cx1) / rx, (y1 - cy1) / ry, (-x1 - cx1) / rx, (-y1 - cy1) / ry)
        if !sweep, delta > 0 { delta -= 2 * .pi }
        if sweep, delta < 0 { delta += 2 * .pi }
        // At most a quarter turn a curve.
        let count = max(1, Int((abs(delta) / (.pi / 2)).rounded(.up)))
        let step = delta / Double(count), k = 4 / 3 * tan(step / 4)
        func point(_ t: Double) -> Point {
            Point(x: cx + rx * cos(t) * cosPhi - ry * sin(t) * sinPhi, y: cy + rx * cos(t) * sinPhi + ry * sin(t) * cosPhi)
        }
        func derivative(_ t: Double) -> Point {
            Point(x: -rx * sin(t) * cosPhi - ry * cos(t) * sinPhi, y: -rx * sin(t) * sinPhi + ry * cos(t) * cosPhi)
        }
        return (0..<count).map { index in
            let (a, b) = (theta + Double(index) * step, theta + Double(index + 1) * step)
            let (p0, p3, d0, d3) = (point(a), index == count - 1 ? to : point(b), derivative(a), derivative(b))
            return .curve(Point(x: p0.x + k * d0.x, y: p0.y + k * d0.y), Point(x: p3.x - k * d3.x, y: p3.y - k * d3.y), p3)
        }
    }

    // MARK: Values

    /// A length, in user units: a number, with px, pt or no unit.
    static func length(_ value: String?) -> Double? {
        guard var text = value?.trimmingSpaces, !text.isEmpty, !text.hasSuffix("%") else { return nil }
        var scale = 1.0
        for (unit, factor) in [("px", 1.0), ("pt", 4.0 / 3), ("pc", 16.0), ("mm", 96 / 25.4), ("cm", 96 / 2.54), ("in", 96.0)] where text.hasSuffix(unit) {
            text.removeLast(2)
            scale = factor
        }
        return Double(text).map { $0 * scale }
    }

    static func numbers(_ text: String) -> [Double] {
        var scanner = Scanner(text)
        var values: [Double] = []
        while let value = scanner.number() { values.append(value) }
        return values
    }

    /// A paint: none, a color, or currentColor (taken as what's inherited,
    /// black at the top).
    static func color(_ text: String, current: Color?) -> Color? {
        let value = text.trimmingSpaces.lowercased()
        if value == "none" { return nil }
        if value == "currentcolor" || value == "inherit" { return current ?? Color(red: 0, green: 0, blue: 0, alpha: 1) }
        if value.hasPrefix("#") {
            let digits = value.dropFirst().compactMap { $0.hexDigitValue }
            guard digits.count == value.count - 1 else { return nil }
            switch digits.count {
            case 3, 4:
                let c = digits.map { Double($0 * 17) / 255 }
                return Color(red: c[0], green: c[1], blue: c[2], alpha: c.count == 4 ? c[3] : 1)
            case 6, 8:
                let c = stride(from: 0, to: digits.count, by: 2).map { Double(digits[$0] * 16 + digits[$0 + 1]) / 255 }
                return Color(red: c[0], green: c[1], blue: c[2], alpha: c.count == 4 ? c[3] : 1)
            default: return nil
            }
        }
        if value.hasPrefix("rgb") {
            let inside = value.drop { $0 != "(" }.dropFirst().prefix { $0 != ")" }
            let parts = inside.split { $0 == "," || $0 == " " || $0 == "/" }.map(String.init)
            guard parts.count >= 3 else { return nil }
            let channel = { (part: String) -> Double in
                part.hasSuffix("%") ? (Double(part.dropLast()) ?? 0) / 100 : (Double(part) ?? 0) / 255
            }
            let alpha = parts.count > 3 ? (parts[3].hasSuffix("%") ? (Double(parts[3].dropLast()) ?? 100) / 100 : Double(parts[3]) ?? 1) : 1
            return Color(red: channel(parts[0]), green: channel(parts[1]), blue: channel(parts[2]), alpha: alpha)
        }
        let named: [String: (Double, Double, Double)] = [
            "black": (0, 0, 0), "white": (255, 255, 255), "red": (255, 0, 0), "lime": (0, 255, 0), "green": (0, 128, 0),
            "blue": (0, 0, 255), "yellow": (255, 255, 0), "cyan": (0, 255, 255), "aqua": (0, 255, 255), "magenta": (255, 0, 255),
            "fuchsia": (255, 0, 255), "gray": (128, 128, 128), "grey": (128, 128, 128), "silver": (192, 192, 192),
            "maroon": (128, 0, 0), "olive": (128, 128, 0), "purple": (128, 0, 128), "teal": (0, 128, 128), "navy": (0, 0, 128),
            "orange": (255, 165, 0),
        ]
        if value == "transparent" { return Color(red: 0, green: 0, blue: 0, alpha: 0) }
        return named[value].map { Color(red: $0.0 / 255, green: $0.1 / 255, blue: $0.2 / 255, alpha: 1) }
    }

    /// A transform list, applied right to left: the first is outermost.
    static func transform(_ text: String) -> Transform {
        var result = Transform.identity
        var rest = Substring(text)
        while let open = rest.firstIndex(of: "("), let close = rest[open...].firstIndex(of: ")") {
            let name = rest[..<open].trimmingCharacters(where: { $0 == " " || $0 == "," || $0.isNewline || $0 == "\t" })
            let v = numbers(String(rest[rest.index(after: open)..<close]))
            rest = rest[rest.index(after: close)...]
            var t = Transform.identity
            switch name {
            case "matrix" where v.count == 6: t = Transform(a: v[0], b: v[1], c: v[2], d: v[3], e: v[4], f: v[5])
            case "translate" where !v.isEmpty: t = Transform(a: 1, b: 0, c: 0, d: 1, e: v[0], f: v.count > 1 ? v[1] : 0)
            case "scale" where !v.isEmpty: t = Transform(a: v[0], b: 0, c: 0, d: v.count > 1 ? v[1] : v[0], e: 0, f: 0)
            case "rotate" where !v.isEmpty:
                let r = v[0] * .pi / 180
                t = Transform(a: cos(r), b: sin(r), c: -sin(r), d: cos(r), e: 0, f: 0)
                if v.count == 3 {
                    t = Transform(a: 1, b: 0, c: 0, d: 1, e: -v[1], f: -v[2]).then(t).then(Transform(a: 1, b: 0, c: 0, d: 1, e: v[1], f: v[2]))
                }
            case "skewX" where !v.isEmpty: t = Transform(a: 1, b: 0, c: tan(v[0] * .pi / 180), d: 1, e: 0, f: 0)
            case "skewY" where !v.isEmpty: t = Transform(a: 1, b: tan(v[0] * .pi / 180), c: 0, d: 1, e: 0, f: 0)
            default: break
            }
            result = t.then(result)
        }
        return result
    }

    /// x' = a x + c y + e, y' = b x + d y + f.
    struct Transform {
        var a, b, c, d, e, f: Double
        static let identity = Transform(a: 1, b: 0, c: 0, d: 1, e: 0, f: 0)

        /// This, then another.
        func then(_ next: Transform) -> Transform {
            Transform(a: next.a * a + next.c * b, b: next.b * a + next.d * b,
                      c: next.a * c + next.c * d, d: next.b * c + next.d * d,
                      e: next.a * e + next.c * f + next.e, f: next.b * e + next.d * f + next.f)
        }

        func apply(_ point: Point) -> Point { Point(x: a * point.x + c * point.y + e, y: b * point.x + d * point.y + f) }

        func apply(_ segment: Segment) -> Segment {
            switch segment {
            case .move(let p): return .move(apply(p))
            case .line(let p): return .line(apply(p))
            case .curve(let c1, let c2, let p): return .curve(apply(c1), apply(c2), apply(p))
            case .close: return .close
            }
        }

        /// How much lengths grow, on average: for stroke widths.
        var scale: Double { abs(a * d - b * c).squareRoot() }
    }

    /// Numbers as path data and attribute lists write them: separated by
    /// spaces or commas, or by nothing where a sign or a second point
    /// starts the next.
    struct Scanner {
        private let characters: [Character]
        private var index = 0

        init(_ text: String) { characters = Array(text) }

        var peek: Character? { index < characters.count ? characters[index] : nil }
        mutating func advance() { index += 1 }

        mutating func skipSeparators() {
            while let c = peek, c == " " || c == "," || c.isNewline || c == "\t" { advance() }
        }

        /// An arc's flag, which may be written with no separator after it.
        mutating func flag() -> Bool? {
            skipSeparators()
            guard let c = peek, c == "0" || c == "1" else { return nil }
            advance()
            return c == "1"
        }

        mutating func number() -> Double? {
            skipSeparators()
            let begin = index
            if let c = peek, c == "+" || c == "-" { advance() }
            var digits = false, dot = false
            while let c = peek {
                if c.isASCII, c.isNumber { digits = true } else if c == ".", !dot { dot = true } else { break }
                advance()
            }
            if digits, let c = peek, c == "e" || c == "E" {
                let mark = index
                advance()
                if let s = peek, s == "+" || s == "-" { advance() }
                var exponent = false
                while let c = peek, c.isASCII, c.isNumber { exponent = true; advance() }
                if !exponent { index = mark }
            }
            guard digits, let value = Double(String(characters[begin..<index])) else {
                index = begin
                return nil
            }
            return value
        }
    }
}

// MARK: - XML

/// Enough XML for SVG files: elements, their attributes and embedded styles.
enum XML {
    final class Element {
        let name: String
        var attributes: [String: String] = [:]
        var children: [Element] = []
        var text = ""
        init(name: String) { self.name = name }
    }

    static func parse(_ text: String) -> Element? {
        let characters = Array(text.utf8)
        var index = 0
        var stack: [Element] = []
        var root: Element?
        func starts(_ prefix: String) -> Bool {
            let bytes = Array(prefix.utf8)
            return index + bytes.count <= characters.count && Array(characters[index..<index + bytes.count]) == bytes
        }
        func skip(past terminator: String) {
            let bytes = Array(terminator.utf8)
            while index < characters.count {
                if starts(terminator) { index += bytes.count; return }
                index += 1
            }
        }
        func isSpace(_ c: UInt8) -> Bool { c == 0x20 || c == 0x09 || c == 0x0a || c == 0x0d }
        func name() -> String {
            let begin = index
            while index < characters.count, !isSpace(characters[index]), ![UInt8(ascii: "/"), UInt8(ascii: ">"), UInt8(ascii: "=")].contains(characters[index]) {
                index += 1
            }
            return String(decoding: characters[begin..<index], as: UTF8.self)
        }
        while index < characters.count {
            guard characters[index] == UInt8(ascii: "<") else {
                let begin = index
                while index < characters.count, characters[index] != UInt8(ascii: "<") { index += 1 }
                if let element = stack.last, element.name == "style" {
                    element.text += String(decoding: characters[begin..<index], as: UTF8.self)
                }
                continue
            }
            if starts("<!--") { skip(past: "-->"); continue }
            if starts("<![CDATA[") { skip(past: "]]>"); continue }
            if starts("<?") { skip(past: "?>"); continue }
            if starts("<!") { skip(past: ">"); continue }
            if starts("</") {
                skip(past: ">")
                if let element = stack.popLast(), stack.isEmpty { root = root ?? element }
                continue
            }
            index += 1
            let element = Element(name: localName(name()))
            var closed = false
            while index < characters.count {
                while index < characters.count, isSpace(characters[index]) { index += 1 }
                guard index < characters.count else { break }
                if characters[index] == UInt8(ascii: ">") { index += 1; break }
                if starts("/>") { index += 2; closed = true; break }
                let key = name()
                while index < characters.count, isSpace(characters[index]) { index += 1 }
                guard index < characters.count, characters[index] == UInt8(ascii: "=") else {
                    if key.isEmpty { index += 1 }
                    continue
                }
                index += 1
                while index < characters.count, isSpace(characters[index]) { index += 1 }
                guard index < characters.count else { break }
                let quote = characters[index]
                guard quote == UInt8(ascii: "\"") || quote == UInt8(ascii: "'") else { continue }
                index += 1
                let begin = index
                while index < characters.count, characters[index] != quote { index += 1 }
                let value = String(decoding: characters[begin..<min(index, characters.count)], as: UTF8.self)
                index += 1
                // Attributes in other namespaces (inkscape:, sodipodi:) aren't SVG's.
                if !key.contains(":") || key.hasPrefix("xml:") { element.attributes[key] = entities(value) }
            }
            stack.last?.children.append(element)
            if closed {
                if stack.isEmpty { root = root ?? element }
            } else {
                stack.append(element)
            }
        }
        return root ?? stack.first
    }

    /// Elements in another namespace (sodipodi:namedview) keep their prefix,
    /// so they aren't taken for SVG's; svg: is SVG's own.
    private static func localName(_ name: String) -> String {
        name.hasPrefix("svg:") ? String(name.dropFirst(4)) : name
    }

    private static func entities(_ value: String) -> String {
        guard value.contains("&") else { return value }
        return value.replacingAll("&lt;", "<").replacingAll("&gt;", ">").replacingAll("&quot;", "\"")
            .replacingAll("&apos;", "'").replacingAll("&amp;", "&")
    }
}

private extension StringProtocol {
    var trimmingSpaces: String { trimmingCharacters(where: { $0 == " " || $0 == "\t" || $0.isNewline }) }

    func trimmingCharacters(where predicate: (Character) -> Bool) -> String {
        guard let first = firstIndex(where: { !predicate($0) }), let last = lastIndex(where: { !predicate($0) }) else { return "" }
        return String(self[first...last])
    }

}

private extension String {
    func replacingAll(_ target: String, _ replacement: String) -> String {
        let source = Array(utf8), pattern = Array(target.utf8)
        var result: [UInt8] = [], index = 0
        while index < source.count {
            if index + pattern.count <= source.count, Array(source[index..<index + pattern.count]) == pattern {
                result += Array(replacement.utf8)
                index += pattern.count
            } else {
                result.append(source[index])
                index += 1
            }
        }
        return String(decoding: result, as: UTF8.self)
    }
}
