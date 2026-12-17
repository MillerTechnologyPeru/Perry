@testable import PerryAssetCatalog
import Testing

private typealias Point = SVGImage.Point

private func svg(_ text: String) -> SVGImage? { SVGImage(Array(text.utf8)) }

@Test func sizeComesFromWidthAndHeightAndViewBoxScalesToIt() throws {
    let image = try #require(svg("""
        <?xml version="1.0" ?>
        <svg xmlns="http://www.w3.org/2000/svg" width="16" height="16" viewBox="0 0 8 8">
          <rect x="1" y="2" width="3" height="4"/>
        </svg>
        """))
    #expect(image.width == 16 && image.height == 16)
    #expect(image.shapes.count == 1)
    #expect(image.shapes[0].path == [.move(Point(x: 2, y: 4)), .line(Point(x: 8, y: 4)), .line(Point(x: 8, y: 12)),
                                     .line(Point(x: 2, y: 12)), .close])
    #expect(image.shapes[0].fill == SVGImage.Color(red: 0, green: 0, blue: 0, alpha: 1))
}

@Test func sizeFallsBackToTheViewBox() throws {
    let image = try #require(svg(#"<svg viewBox="0 0 24 12"><path d="M0 0h1"/></svg>"#))
    #expect(image.width == 24 && image.height == 12)
}

@Test func relativeAndImplicitCommands() {
    // A move's further pairs are lines; relative commands add to the
    // current point; numbers may run together where a sign starts one.
    #expect(SVGImage.path("m 1,1 2,0 0,2 h-2 v-1 z") == [
        .move(Point(x: 1, y: 1)), .line(Point(x: 3, y: 1)), .line(Point(x: 3, y: 3)), .line(Point(x: 1, y: 3)),
        .line(Point(x: 1, y: 2)), .close,
    ])
    #expect(SVGImage.path("M1-2L.5.5") == [.move(Point(x: 1, y: -2)), .line(Point(x: 0.5, y: 0.5))])
}

@Test func smoothCurvesReflectTheLastControlPoint() {
    let path = SVGImage.path("M0 0C0 1 1 1 1 0S2 -1 2 0")
    #expect(path.last == .curve(Point(x: 1, y: -1), Point(x: 2, y: -1), Point(x: 2, y: 0)))
}

@Test func arcsEndWhereTheyAreAsked() {
    let path = SVGImage.path("M0 0A1 1 0 0 1 2 0")
    guard case .curve(_, _, let end) = path.last else { Issue.record("no curve"); return }
    #expect(end == Point(x: 2, y: 0))
    // A half turn, in two quarter-turn curves, through the top (sweep 1
    // is clockwise where y grows down).
    #expect(path.count == 3)
    guard case .curve(_, _, let middle) = path[1] else { Issue.record("no curve"); return }
    #expect(abs(middle.x - 1) < 1e-9 && abs(middle.y + 1) < 1e-9)
}

@Test func groupTransformsAndStylesApplyToTheirChildren() throws {
    let image = try #require(svg("""
        <svg xmlns:inkscape="http://www.inkscape.org/namespaces/inkscape" width="10" height="10">
          <sodipodi:namedview pagecolor="#ffffff"/>
          <g transform="translate(5,0)" style="fill:#ff0000;fill-opacity:0.5">
            <path d="M0 0L1 0" transform="scale(2)" inkscape:label="A"/>
            <path d="M0 0L1 0" style="display:none"/>
            <path d="M0 0L1 0" fill="none"/>
          </g>
        </svg>
        """))
    #expect(image.shapes.count == 1)
    #expect(image.shapes[0].path == [.move(Point(x: 5, y: 0)), .line(Point(x: 7, y: 0))])
    #expect(image.shapes[0].fill == SVGImage.Color(red: 1, green: 0, blue: 0, alpha: 0.5))
}

@Test func transformListsApplyTheFirstOutermost() {
    let transform = SVGImage.transform("translate(10 0) scale(2)")
    #expect(transform.apply(Point(x: 1, y: 1)) == Point(x: 12, y: 2))
    let matrix = SVGImage.transform("matrix(0.5,0,0,0.5,1,2)")
    #expect(matrix.apply(Point(x: 2, y: 2)) == Point(x: 2, y: 3))
}

@Test func colors() {
    #expect(SVGImage.color("#fff", current: nil) == SVGImage.Color(red: 1, green: 1, blue: 1, alpha: 1))
    #expect(SVGImage.color("rgb(255, 0, 0)", current: nil) == SVGImage.Color(red: 1, green: 0, blue: 0, alpha: 1))
    #expect(SVGImage.color("none", current: nil) == nil)
    #expect(SVGImage.color("navy", current: nil) == SVGImage.Color(red: 0, green: 0, blue: 128.0 / 255, alpha: 1))
}

@Test func strokesKeepTheirWidthScaledWithTheShape() throws {
    let image = try #require(svg(#"<svg width="4" height="4" viewBox="0 0 2 2"><line x1="0" y1="1" x2="2" y2="1" stroke="black" stroke-width="0.5"/></svg>"#))
    #expect(image.shapes.count == 1)
    #expect(image.shapes[0].strokeWidth == 1)
}

@Test func monochromeSymbolLayersFillOutlinesAndMarkKnockouts() throws {
    let source = """
        <svg viewBox="0 0 4 4">
          <defs><style>
            .monochrome-0 { opacity: 0.5; }
            .monochrome-1 { opacity: 0; -sfsymbols-clear-behind: true; }
          </style></defs>
          <path class="monochrome-0" d="M0 0H4V4H0Z" fill="none" stroke="black"/>
          <path class="monochrome-1 hierarchical-1:primary" d="M1 1H3V3H1Z" fill="none" stroke="black"/>
        </svg>
        """
    let symbol = try #require(SVGImage(Array(source.utf8), monochromeSymbol: true))
    #expect(symbol.shapes.map(\.clearsBehind) == [false, true])
    #expect(symbol.shapes.map { $0.fill?.alpha } == [0.5, 1])
    #expect(symbol.shapes.allSatisfy { $0.stroke == nil })

    let standard = try #require(svg(source))
    #expect(standard.shapes.count == 2)
    #expect(standard.shapes.allSatisfy { $0.fill == nil && $0.stroke != nil && !$0.clearsBehind })
}
