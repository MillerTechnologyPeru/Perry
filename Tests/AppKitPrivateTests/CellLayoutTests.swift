import Testing
@testable import AppKitPrivate

@Test func cellBordersInsetTheTitle() {
    let bounds = LayoutRect(x: 0, y: 0, width: 100, height: 20)
    #expect(CellLayout.titleRect(forBounds: bounds, border: .none) == bounds)
    #expect(CellLayout.titleRect(forBounds: bounds, border: .bordered) == LayoutRect(x: 2, y: 2, width: 96, height: 16))
    #expect(CellLayout.titleRect(forBounds: bounds, border: .bezeled) == LayoutRect(x: 3, y: 3, width: 94, height: 14))
    #expect(CellLayout.titleRect(forBounds: LayoutRect(x: 0, y: 0, width: 4, height: 4), border: .bezeled).width == 0)
    #expect(CellBorder(bordered: true, bezeled: true) == .bezeled)
}

@Test func textCellSizesAddTheirPadding() {
    let text = LayoutSize(width: 50, height: 16)
    #expect(CellLayout.textCellSize(text: text, lineHeight: 16, border: .none) == LayoutSize(width: 54, height: 16))
    #expect(CellLayout.textCellSize(text: text, lineHeight: 16, border: .bordered) == LayoutSize(width: 58, height: 20))
    #expect(CellLayout.textCellSize(text: text, lineHeight: 16, border: .bezeled) == LayoutSize(width: 60, height: 22))
    #expect(CellLayout.textCellSize(text: LayoutSize(width: 0, height: 0), lineHeight: 16, border: .none).height == 16)
}

@Test func imagesArePlacedAndScaled() {
    let size = LayoutSize(width: 16, height: 8)
    #expect(CellLayout.imageRect(for: size, in: LayoutRect(x: 0, y: 0, width: 100, height: 20)) == LayoutRect(x: 42, y: 6, width: 16, height: 8))
    #expect(CellLayout.imageRect(for: size, in: LayoutRect(x: 0, y: 0, width: 20, height: 4)) == LayoutRect(x: 2, y: 0, width: 16, height: 4))
    #expect(CellLayout.fittedRect(for: size, in: LayoutRect(x: 0, y: 0, width: 8, height: 8)) == LayoutRect(x: 0, y: 2, width: 8, height: 4))
    #expect(CellLayout.fittedRect(for: size, in: LayoutRect(x: 0, y: 0, width: 32, height: 32)) == LayoutRect(x: 8, y: 12, width: 16, height: 8))
    #expect(CellLayout.fittedRect(for: size, in: LayoutRect(x: 0, y: 0, width: 32, height: 32), scaleUp: true) == LayoutRect(x: 0, y: 8, width: 32, height: 16))
    #expect(CellLayout.fittedRect(for: .zero, in: LayoutRect(x: 0, y: 0, width: 32, height: 32)) == .zero)
    let frame = LayoutRect(x: 0, y: 0, width: 40, height: 40)
    #expect(CellLayout.scaledRect(for: size, in: frame, scaling: 1) == frame)
    #expect(CellLayout.scaledRect(for: size, in: frame, scaling: 2) == LayoutRect(x: 12, y: 16, width: 16, height: 8))
}

@Test func hitResults() {
    #expect(CellHit.of(inside: false, isImage: false, onImage: false, editable: true, tracks: true) == [])
    #expect(CellHit.of(inside: true, isImage: false, onImage: false, editable: false, tracks: false) == .contentArea)
    #expect(CellHit.of(inside: true, isImage: false, onImage: false, editable: true, tracks: true).rawValue == 7)
    #expect(CellHit.of(inside: true, isImage: true, onImage: false, editable: false, tracks: false) == [])
    #expect(CellHit.of(inside: true, isImage: true, onImage: true, editable: false, tracks: false) == .contentArea)
}

@Test func buttonSizes() {
    let push = ButtonLayout(imagePosition: 0, bordered: true, checkLike: false, bezelStyle: 1)
    #expect(push.cellSize(titleWidth: 18.44, lineHeight: 16, image: nil, hasTitle: true) == LayoutSize(width: 42.5, height: 24))
    let check = ButtonLayout(imagePosition: 7, bordered: false, checkLike: true, bezelStyle: 1)
    #expect(check.cellSize(titleWidth: 18.44, lineHeight: 16, image: nil, hasTitle: true) == LayoutSize(width: 40.5, height: 16))
    let plain = ButtonLayout(imagePosition: 0, bordered: false, checkLike: false, bezelStyle: 1)
    #expect(plain.cellSize(titleWidth: 18.44, lineHeight: 16, image: nil, hasTitle: true) == LayoutSize(width: 23, height: 16))
    let imageOnly = ButtonLayout(imagePosition: 1, bordered: true, checkLike: false, bezelStyle: 1)
    #expect(imageOnly.cellSize(titleWidth: 0, lineHeight: 16, image: LayoutSize(width: 40, height: 40), hasTitle: false) == LayoutSize(width: 64, height: 48))
    let left = ButtonLayout(imagePosition: 2, bordered: true, checkLike: false, bezelStyle: 1)
    #expect(left.cellSize(titleWidth: 30.95, lineHeight: 16, image: LayoutSize(width: 16, height: 8), hasTitle: true) == LayoutSize(width: 73, height: 24))
    let small = ButtonLayout(imagePosition: 0, bordered: true, checkLike: false, bezelStyle: 10)
    #expect(small.cellSize(titleWidth: 67.87, lineHeight: 16, image: nil, hasTitle: true) == LayoutSize(width: 74, height: 22))
    #expect(ButtonLayout.checkBox(in: LayoutRect(x: 0, y: 0, width: 100, height: 18)) == LayoutRect(x: 0, y: 1, width: 16, height: 16))
}

@Test func buttonAttributes() {
    // A momentary push-in button: highlights by push in, gray and background, shows nothing.
    #expect(ButtonAttributes.value(2, highlights: 14, shows: 0, imagePosition: 0) == 1)
    #expect(ButtonAttributes.value(7, highlights: 14, shows: 0, imagePosition: 0) == 1)
    #expect(ButtonAttributes.value(14, highlights: 14, shows: 0, imagePosition: 0) == 0)
    // A switch: contents both ways, image leading.
    #expect(ButtonAttributes.value(6, highlights: 1, shows: 1, imagePosition: 7) == 1)
    #expect(ButtonAttributes.value(12, highlights: 1, shows: 1, imagePosition: 7) == 1)
    #expect(ButtonAttributes.value(13, highlights: 1, shows: 1, imagePosition: 7) == 1)
    #expect(ButtonAttributes.value(0, highlights: 1, shows: 1, imagePosition: 7) == nil)
}

@Test func imageFrames() {
    let bounds = LayoutRect(x: 0, y: 0, width: 100, height: 40)
    #expect(ImageFrame.drawingRect(forBounds: bounds, style: 0, flipped: false) == bounds)
    #expect(ImageFrame.drawingRect(forBounds: bounds, style: 1, flipped: false) == LayoutRect(x: 1, y: 2, width: 97, height: 37))
    #expect(ImageFrame.drawingRect(forBounds: bounds, style: 1, flipped: true) == LayoutRect(x: 1, y: 1, width: 97, height: 37))
    #expect(ImageFrame.drawingRect(forBounds: bounds, style: 2, flipped: false) == LayoutRect(x: 8, y: 8, width: 84, height: 24))
    #expect(ImageFrame.cellSize(style: 2) == LayoutSize(width: 18, height: 21))
    #expect(ImageFrame.aligned(LayoutSize(width: 10, height: 10), in: bounds, alignment: 2) == LayoutRect(x: 0, y: 30, width: 10, height: 10))
    #expect(ImageFrame.aligned(LayoutSize(width: 10, height: 10), in: bounds, alignment: 7) == LayoutRect(x: 90, y: 0, width: 10, height: 10))
    #expect(ImageFrame.aligned(LayoutSize(width: 10, height: 10), in: bounds, alignment: 0) == LayoutRect(x: 45, y: 15, width: 10, height: 10))
}
