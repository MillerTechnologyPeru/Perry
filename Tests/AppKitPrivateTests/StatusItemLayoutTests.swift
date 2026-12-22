import Testing
@testable import AppKitPrivate

@Test func itemsTakeTheirWidths() {
    #expect(StatusItemLayout.width(forLength: StatusItemLayout.variableLength, contentWidth: 35, thickness: 22) == 51)
    #expect(StatusItemLayout.width(forLength: StatusItemLayout.variableLength, contentWidth: 0, thickness: 22) == 16)
    #expect(StatusItemLayout.width(forLength: StatusItemLayout.squareLength, contentWidth: 35, thickness: 22) == 22)
    #expect(StatusItemLayout.width(forLength: 40, contentWidth: 100, thickness: 22) == 40)
    #expect(StatusItemLayout.width(forLength: 0, contentWidth: 100, thickness: 22) == 0)
    #expect(StatusItemLayout.width(forLength: -5, contentWidth: 100, thickness: 22) == 0)
}

@Test func itemsHaveDefaultNamesAndMasks() {
    #expect(StatusItemLayout.defaultAutosaveName(serial: 0) == "Item-0")
    #expect(StatusItemLayout.defaultAutosaveName(serial: 12) == "Item-12")
    #expect(StatusItemLayout.defaultActionMask == 4)
    #expect(StatusItemLayout.systemThickness == 22 && StatusItemLayout.otherThickness == 20)
}
