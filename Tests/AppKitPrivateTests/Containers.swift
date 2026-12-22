import Testing
@testable import AppKitPrivate

// Scrolling, box, split, tab, grid and stack geometry, with the values the
// framework's tests pin against the system.

@Test func clipBoundsStayWithinTheDocument() {
    let document = ViewRect(x: 0, y: 0, width: 400, height: 300)
    let low = ClipGeometry.constrainBoundsRect(ViewRect(x: -10, y: 500, width: 200, height: 100), document: document, flipped: false, insets: EdgeInsets())
    #expect(low == ViewRect(x: 0, y: 200, width: 200, height: 100))
    let inset = ClipGeometry.constrainBoundsRect(ViewRect(x: -50, y: -50, width: 200, height: 100), document: document, flipped: false,
                                                 insets: EdgeInsets(top: 10, left: 5, bottom: 3, right: 2))
    #expect(inset.origin == ViewPoint(x: -5, y: -3))
    let small = ClipGeometry.constrainBoundsRect(ViewRect(x: 30, y: 30, width: 200, height: 100), document: ViewRect(x: 0, y: 0, width: 50, height: 40),
                                                 flipped: false, insets: EdgeInsets())
    #expect(small.origin == .zero)
}

@Test func magnifyingKeepsAPointInPlace() {
    let bounds = ClipGeometry.magnifiedBounds(ViewRect(x: 0, y: 0, width: 200, height: 100), frameSize: ViewSize(width: 200, height: 100),
                                              from: 1, to: 2, about: ViewPoint(x: 100, y: 50))
    #expect(bounds == ViewRect(x: 50, y: 25, width: 100, height: 50))
    #expect(abs(ClipGeometry.magnification(fitting: ViewSize(width: 400, height: 300), in: ViewSize(width: 200, height: 100)) - 1.0 / 3) < 1e-9)
}

@Test func scrollerKnobAndSlot() {
    let knob = ScrollerKnob(bounds: ViewRect(x: 0, y: 0, width: 15, height: 200), proportion: 0.25, value: 0.5)
    #expect(knob.rect(forPart: .knob) == ViewRect(x: 1, y: 75.5, width: 11, height: 48.5))
    #expect(knob.rect(forPart: .knobSlot) == ViewRect(x: 1, y: 3, width: 11, height: 194))
    let across = ScrollerKnob(bounds: ViewRect(x: 0, y: 0, width: 200, height: 15), proportion: 0.25, value: 0.5)
    #expect(across.rect(forPart: .knob) == ViewRect(x: 76, y: 1, width: 48.5, height: 11))
    let reflected = ScrollerKnob.reflect(visible: 100, whole: 300, offset: 100)
    #expect(reflected.scrollable && abs(reflected.proportion - 1.0 / 3) < 1e-9 && reflected.value == 0.5)
    #expect(!ScrollerKnob.reflect(visible: 100, whole: 50, offset: 0).scrollable)
}

@Test func scrollViewTiling() {
    #expect(ScrollerWidth.width(controlSize: 0, style: 0) == 17 && ScrollerWidth.width(controlSize: 2, style: 0) == 13
            && ScrollerWidth.width(controlSize: 1, style: 1) == 15)
    var input = ScrollTiling.Input(size: ViewSize(width: 200, height: 100))
    input.borderType = 3
    input.legacy = true
    input.scrollerWidth = 17
    input.verticalScroller = true
    input.horizontalScroller = true
    let tiling = ScrollTiling.tile(input)
    #expect(tiling.content == ViewRect(x: 2, y: 2, width: 179, height: 79))
    #expect(tiling.verticalScroller == ViewRect(x: 181, y: 2, width: 17, height: 79))
    #expect(tiling.horizontalScroller == ViewRect(x: 2, y: 81, width: 179, height: 17))
    #expect(ScrollTiling.frameSize(content: ViewSize(width: 100, height: 100), horizontal: true, vertical: true, borderType: 2, scrollerWidth: 17,
                                   legacy: true) == ViewSize(width: 119, height: 119))
}

@Test func momentumSlowsAndStops() {
    var deceleration = Deceleration(velocity: (0, 1000), time: 0)
    #expect(deceleration != nil && Deceleration(velocity: (0, 40), time: 0) == nil)
    let step = deceleration?.step(at: 0.016)
    #expect(step.map { abs($0.y - 16) < 1e-9 } ?? false)
    #expect((deceleration?.velocity.y ?? 0) < 1000)
    #expect(rubberBand(-50, low: 0, high: 100, dimension: 100) > -50 && rubberBand(50, low: 0, high: 100, dimension: 100) == 50)
}

@Test func boxTitleAndContent() {
    let layout = BoxLayout(size: ViewSize(width: 200, height: 100), margins: ViewSize(width: 5, height: 5), placement: .atTop, titleWidth: 22.97)
    #expect(layout.content == ViewRect(x: 5, y: 5, width: 190, height: 78))
    #expect(layout.border == ViewRect(x: 0, y: 0, width: 200, height: 88))
    #expect(layout.title.minY == 86 && layout.title.height == 14 && abs(layout.title.width - 30.97) < 1e-9)
    let below = BoxLayout(size: ViewSize(width: 200, height: 100), margins: ViewSize(width: 5, height: 5), placement: .belowBottom, titleWidth: 10)
    #expect(below.content == ViewRect(x: 5, y: 17, width: 190, height: 78) && below.border == ViewRect(x: 0, y: 12, width: 200, height: 88))
    let custom = BoxLayout(size: ViewSize(width: 200, height: 100), margins: ViewSize(width: 5, height: 5), placement: .atTop, titleWidth: nil, borderInset: 1)
    #expect(custom.content == ViewRect(x: 6, y: 6, width: 188, height: 88) && custom.title == .zero)
}

@Test func splitPanesShareAndClamp() {
    let shared = SplitLayout.proportional(sizes: [50, 30], hidden: [false, false], adjustable: [true, true], total: 100, thickness: 9)
    #expect(shared == [57, 34])
    let halves = SplitLayout.proportional(sizes: [200, 200], hidden: [false, false], adjustable: [true, true], total: 200, thickness: 9)
    #expect(halves == [95.5, 95.5])
    let collapsed = SplitLayout.proportional(sizes: [95.5, 95.5], hidden: [true, false], adjustable: [true, true], total: 200, thickness: 9)
    #expect(collapsed == [0, 191])
    let unlimited = (minimum: 0.0, maximum: Double.greatestFiniteMagnitude)
    #expect(SplitLayout.position(500, start: 0, end: 200, thickness: 9, first: unlimited, second: unlimited) == 191)
    #expect(SplitLayout.position(-5, start: 0, end: 200, thickness: 9, first: unlimited, second: unlimited) == 0)
}

@Test func tabContentAreas() {
    let size = ViewSize(width: 300, height: 200)
    #expect(TabLayout(size: size, side: .top, border: .bezel).content == ViewRect(x: 10, y: 33, width: 280, height: 154))
    #expect(TabLayout(size: size, side: .top, border: .bezel, controlSize: 1).content == ViewRect(x: 10, y: 29, width: 280, height: 158))
    #expect(TabLayout(size: size, side: .left, border: .bezel).content == ViewRect(x: 32, y: 7, width: 258, height: 180))
    #expect(TabLayout(size: size, side: .bottom, border: .bezel).content == ViewRect(x: 10, y: 7, width: 280, height: 162))
    #expect(TabLayout(size: size, side: .none, border: .line).content == ViewRect(x: 1, y: 1, width: 298, height: 198))
    #expect(TabLayout(size: size, side: .top, border: .bezel).minimumSize == ViewSize(width: 20, height: 36))
}

@Test func gridTracksAndPlacement() {
    let items = [GridItem(row: 0, column: 0, size: ViewSize(width: 40, height: 20), x: .leading, y: .leading),
                 GridItem(row: 0, column: 1, size: ViewSize(width: 60, height: 30), x: .leading, y: .leading),
                 GridItem(row: 1, column: 0, size: ViewSize(width: 30, height: 10), x: .center, y: .trailing),
                 GridItem(row: 1, column: 1, size: ViewSize(width: 50, height: 25), x: .fill, y: .fill)]
    let layout = GridLayout(rows: [GridTrack(), GridTrack()], columns: [GridTrack(), GridTrack()], items: items, rowSpacing: 6, columnSpacing: 6)
    #expect(layout.fittingSize == ViewSize(width: 106, height: 61))
    let frames = layout.frames(in: layout.fittingSize)
    #expect(frames[0] == ViewRect(x: 0, y: 0, width: 40, height: 20))
    #expect(frames[2] == ViewRect(x: 5, y: 51, width: 30, height: 10))
    #expect(frames[3] == ViewRect(x: 46, y: 36, width: 60, height: 25))
    let hidden = GridLayout(rows: [GridTrack(hidden: true), GridTrack()], columns: [GridTrack(size: 70, padding: (5, 0)), GridTrack()], items: items,
                            rowSpacing: 2, columnSpacing: 4)
    #expect(hidden.fittingSize == ViewSize(width: 129, height: 25) && hidden.frames(in: hidden.fittingSize)[0] == nil)
}

@Test func stackRowsShrinkAndAlignBaselines() {
    func item(_ width: Double, _ height: Double, baseline: Double? = nil, compression: Float = 750) -> StackItem {
        var item = StackItem(length: width, thickness: height)
        item.compression = compression
        item.baseline = baseline
        return item
    }
    let settings = StackSettings(horizontal: true, alignment: 10, spacing: 8, distribution: -1)
    let squeezed = StackLayout.frames([item(50, 20), item(60, 30), item(70, 20, compression: 250)], settings, width: 150, height: 40)
    #expect(squeezed[2].width == 24 && squeezed[0].width == 50)
    let held = StackLayout.frames([item(50, 20), item(60, 30), item(70, 20)], settings, width: 150, height: 40)
    #expect(held[2].width == 70)
    let first = StackSettings(horizontal: true, alignment: 12, spacing: 8, distribution: -1)
    let lined = StackLayout.frames([item(50, 20, baseline: 15), item(60, 30, baseline: 20), item(70, 20, baseline: 10)], first, width: 196, height: 40)
    #expect(lined.map(\.y) == [5, 0, 10])
    #expect(StackLayout.fittingSize([item(50, 20, baseline: 15), item(60, 30, baseline: 20), item(70, 20, baseline: 10)], first).height == 30)
}
