import Testing
@testable import AppKitPrivate

@Test func formCellWidths() {
    #expect(FormLayout.titleWidth(textWidth: 30) == 34)
    #expect(FormLayout.cellSize(titleWidth: 34, valueWidth: 20) == LayoutSize(width: 66, height: 21))
    let frame = LayoutRect(x: 10, y: 0, width: 200, height: 21)
    #expect(FormLayout.titleRect(in: frame, titleWidth: 50) == LayoutRect(x: 10, y: 0, width: 50, height: 21))
    #expect(FormLayout.fieldRect(in: frame, titleWidth: 50) == LayoutRect(x: 64, y: 0, width: 146, height: 21))
    #expect(FormLayout.fieldRect(in: frame, titleWidth: 400).width == 0)
}
