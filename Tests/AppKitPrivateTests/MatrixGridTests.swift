import Testing
@testable import AppKitPrivate

/// A cell for grid tests.
final class GridCell {
    let name: String
    init(_ name: String) { self.name = name }
}

/// A maker of numbered cells.
private func maker() -> () -> GridCell? {
    var next = 0
    return {
        defer { next += 1 }
        return GridCell("c\(next)")
    }
}

@Test func renewingKeepsCellsAndClearsTheSelection() {
    var grid = MatrixGrid<GridCell>()
    let make = maker()
    grid.renew(rows: 2, columns: 2, make: make)
    #expect(grid.rows == 2 && grid.columns == 2 && grid.cells.count == 4)
    let kept = grid.cell(row: 1, column: 0)
    grid.select(3)
    #expect(grid.selectedRow == 1 && grid.selectedColumn == 1 && grid.keyIndex == 3)
    grid.renew(rows: 3, columns: 2, make: make)
    #expect(grid.cell(row: 1, column: 0) === kept)
    #expect(grid.selectedIndex == nil && grid.keyIndex == nil)
}

@Test func insertingMovesTheSelection() {
    var grid = MatrixGrid<GridCell>()
    grid.renew(rows: 2, columns: 2, make: maker())
    grid.select(2)
    let given = GridCell("given")
    let row = grid.insertRow(0, cells: [given], make: maker())
    #expect(row.count == 2 && row[0] === given)
    #expect(grid.rows == 3 && grid.selectedRow == 2)
    let column = grid.insertColumn(1, cells: [], make: maker())
    #expect(column.count == 3 && grid.columns == 3)
    #expect(grid.cell(row: 0, column: 1) === column[0])
    #expect(grid.selectedColumn == 0)
}

@Test func insertingIntoAnEmptyGrid() {
    var grid = MatrixGrid<GridCell>()
    grid.insertRow(0, cells: [], make: maker())
    #expect(grid.rows == 1 && grid.columns == 1)
    var tall = MatrixGrid<GridCell>()
    tall.insertColumn(0, cells: [GridCell("a"), GridCell("b")], make: maker())
    #expect(tall.rows == 2 && tall.columns == 1)
}

@Test func removingTellsWhetherTheSelectionWent() {
    var grid = MatrixGrid<GridCell>()
    grid.renew(rows: 3, columns: 2, make: maker())
    grid.select(5)
    let first = grid.removeRow(0)
    #expect(!first && grid.selectedRow == 1)
    let selected = grid.removeRow(1)
    #expect(selected && grid.selectedIndex == nil && grid.rows == 1)
    let missing = grid.removeRow(7)
    #expect(!missing)
}

@Test func removingEveryColumnKeepsTheRows() {
    var grid = MatrixGrid<GridCell>()
    grid.renew(rows: 3, columns: 1, make: maker())
    grid.removeColumn(0)
    #expect(grid.columns == 0 && grid.rows == 3 && grid.cells.isEmpty)
}

@Test func puttingAndFinding() {
    var grid = MatrixGrid<GridCell>()
    grid.renew(rows: 2, columns: 3, make: maker())
    let put = GridCell("put")
    let inside = grid.put(put, row: 1, column: 2)
    let outside = grid.put(put, row: 2, column: 0)
    #expect(inside && !outside)
    #expect(grid.index(of: put) == 5)
    #expect(grid.position(of: 5) == (1, 2))
    #expect(grid.index(row: 0, column: 3) == nil)
}

@Test func reorderingKeepsTheSelectedCell() {
    var grid = MatrixGrid<GridCell>()
    grid.renew(rows: 1, columns: 3, make: maker())
    let first = grid.cells[0]
    grid.select(0)
    grid.reorder { $0.name > $1.name }
    #expect(grid.cells.map(\.name) == ["c2", "c1", "c0"])
    #expect(grid.selectedIndex.map { grid.cells[$0] } === first)
}

@Test func geometry() {
    var grid = MatrixGrid<GridCell>()
    #expect(grid.cellSize == LayoutSize(width: 100, height: 15))
    grid.renew(rows: 2, columns: 2, make: maker())
    grid.cellSize = LayoutSize(width: 46.25, height: 10.25)
    #expect(grid.contentSize == LayoutSize(width: 93.5, height: 21.5))
    #expect(grid.fittingSize == LayoutSize(width: 94, height: 22))
    grid.cellSize = LayoutSize(width: 50, height: 20)
    #expect(grid.frame(row: 1, column: 1) == LayoutRect(x: 51, y: 21, width: 50, height: 20))
    #expect(grid.location(x: 60, y: 30)! == (1, 1))
    #expect(grid.location(x: 50.5, y: 5) == nil)
    #expect(grid.location(x: 500, y: 5) == nil)
    grid.fitCells(to: LayoutSize(width: 201, height: 41))
    #expect(grid.cellSize == LayoutSize(width: 100, height: 20))
}
