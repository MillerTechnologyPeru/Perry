import Testing
@testable import AppKitPrivate

@Test func columnsTakeInTheSpacingAfterThem() {
    var geometry = TableGeometry()
    geometry.columnWidths = [100, 50]
    #expect(geometry.columnSpans.map(\.x) == [0, 117])
    #expect(geometry.columnSpans.map(\.width) == [117, 67])
    #expect(geometry.columnsWidth == 184)
    #expect(geometry.column(atX: 116) == 0 && geometry.column(atX: 117) == 1 && geometry.column(atX: 184) == -1)
    #expect(geometry.columns(fromX: 0, toX: 110).first == 0 && geometry.columns(fromX: 0, toX: 110).count == 1)
    #expect(geometry.columns(fromX: 100, toX: 130).count == 2)
    #expect(geometry.columns(fromX: 5, toX: 5).count == 0)
}

@Test func rowsOfTheirOwnHeights() {
    var geometry = TableGeometry()
    geometry.columnWidths = [100, 50]
    geometry.measure(rowCount: 4) { $0 == 1 ? 40 : 20 }
    #expect(geometry.rowTops == [0, 20, 60, 80])
    #expect(geometry.rowsHeight == 100)
    #expect(geometry.height(ofRow: 1) == 40 && geometry.height(ofRow: 3) == 20)
    #expect(geometry.row(atY: 25) == 1 && geometry.row(atY: 61) == 2 && geometry.row(atY: 100) == -1)
    #expect(geometry.rows(fromY: 0, toY: 70).first == 0 && geometry.rows(fromY: 0, toY: 70).count == 3)
    #expect(geometry.rect(ofRow: 1, minimumWidth: 0) == LayoutRect(x: 0, y: 20, width: 184, height: 40))
    #expect(geometry.cellFrame(column: 1, row: 1, rowWidth: 184) == LayoutRect(x: 125, y: 20, width: 50, height: 40))
    #expect(geometry.cellFrame(column: -1, row: 0, rowWidth: 184) == LayoutRect(x: 8, y: 0, width: 167, height: 20))
    #expect(geometry.cellFrame(column: 0, row: 0, rowWidth: 184, indentation: 13) == LayoutRect(x: 21, y: 0, width: 87, height: 20))
    #expect(geometry.cellFrame(column: 2, row: 0, rowWidth: 184) == .zero && geometry.cellFrame(column: 0, row: 4, rowWidth: 184) == .zero)
    geometry.measure(rowCount: 3) { $0 == 0 ? -1 : nil }
    #expect(geometry.rowTops == [0, 24, 48] && geometry.rowsHeight == 72)
    geometry.measure(rowCount: 3, height: nil)
    #expect(geometry.rowTops.isEmpty && geometry.rowsHeight == 72)
}

@Test func columnsShareTheTablesWidth() {
    let columns = [ColumnSizing(width: 100, minWidth: 10, maxWidth: 1000, autoresizes: true),
                   ColumnSizing(width: 50, minWidth: 10, maxWidth: 60, autoresizes: true)]
    #expect(ColumnSizing.fit(columns, spacing: 0, available: 210, style: 1) == [130, 60])
    #expect(ColumnSizing.fit(columns, spacing: 0, available: 200, style: 4) == [100, 60])
    #expect(ColumnSizing.fit(columns, spacing: 0, available: 200, style: 5) == [150, 50])
    #expect(ColumnSizing.fit(columns, spacing: 0, available: 400, style: 0) == [100, 50])
    #expect(ColumnSizing.lastColumnFilling(columns, spacing: 0, available: 155) == 55)
    #expect(ColumnSizing.lastColumnFilling([], spacing: 0, available: 155) == nil)
}

@Test func headerSortIndicatorAndTitle() {
    let bounds = LayoutRect(x: 0, y: 0, width: 100, height: 20)
    #expect(TableHeaderLayout.sortIndicatorRect(forBounds: bounds, imageSize: nil) == LayoutRect(x: 83, y: 6, width: 9, height: 9))
    #expect(TableHeaderLayout.sortIndicatorRect(forBounds: LayoutRect(x: 0, y: 0, width: 12, height: 20), imageSize: nil) == .zero)
    let indicator = TableHeaderLayout.sortIndicatorRect(forBounds: bounds, imageSize: LayoutSize(width: 7, height: 4))
    #expect(indicator == LayoutRect(x: 85, y: 8, width: 7, height: 4))
    #expect(TableHeaderLayout.titleRect(forBounds: bounds, indicator: indicator) == LayoutRect(x: 4, y: 0, width: 77, height: 20))
    #expect(TableHeaderLayout.titleRect(forBounds: bounds, indicator: nil).width == 92)
    #expect(TableHeaderSort.reverses(currentKey: "name", prototypeKey: "name"))
    #expect(!TableHeaderSort.reverses(currentKey: "name", prototypeKey: "date") && !TableHeaderSort.reverses(currentKey: nil, prototypeKey: nil))
    #expect(TableRowStyle.interiorIsEmphasized(selected: true, emphasized: true, highlightStyle: 0))
    #expect(!TableRowStyle.interiorIsEmphasized(selected: true, emphasized: false, highlightStyle: 0))
    #expect(!TableRowStyle.interiorIsEmphasized(selected: true, emphasized: true, highlightStyle: -1))
}
