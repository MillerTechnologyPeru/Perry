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
    #expect(grid.selectedIndex == nil)
    // The key cell's position is still in the grid, so it stays the key.
    #expect(grid.keyRow == 1 && grid.keyColumn == 1)
}

/// The cells' names, row by row.
private func names(_ grid: MatrixGrid<GridCell>) -> [String] { grid.cells.map(\.name) }

// QUIRK: renewing keeps the cells in row-by-row order, new cells after them; observed on macOS 27.0.1.
@Test func renewingKeepsTheCellsInOrder() {
    var grid = MatrixGrid<GridCell>()
    grid.renew(rows: 3, columns: 3, make: maker())
    #expect(names(grid) == ["c0", "c1", "c2", "c3", "c4", "c5", "c6", "c7", "c8"])
    var larger = grid
    larger.renew(rows: 4, columns: 4) { GridCell("new") }
    #expect(names(larger) == ["c0", "c1", "c2", "c3", "c4", "c5", "c6", "c7", "c8"] + Array(repeating: "new", count: 7))
    #expect(larger.cell(row: 0, column: 3)?.name == "c3")
    var smaller = grid
    smaller.renew(rows: 2, columns: 2) { GridCell("new") }
    #expect(names(smaller) == ["c0", "c1", "c2", "c3"])
    var reshaped = grid
    reshaped.renew(rows: 2, columns: 4) { GridCell("new") }
    #expect(names(reshaped) == ["c0", "c1", "c2", "c3", "c4", "c5", "c6", "c7"])
    var emptied = grid
    emptied.renew(rows: 0, columns: 0) { GridCell("new") }
    #expect(emptied.cells.isEmpty && emptied.rows == 0 && emptied.columns == 0)
}

// QUIRK: renewing keeps the key cell's row and column while they are inside the new shape; observed on macOS 27.0.1.
@Test func renewingKeepsTheKeyCellInside() {
    var grid = MatrixGrid<GridCell>()
    grid.renew(rows: 3, columns: 3, make: maker())
    grid.select(4)
    var same = grid
    same.renew(rows: 2, columns: 2, make: maker())
    #expect(same.selectedIndex == nil && same.keyRow == 1 && same.keyColumn == 1)
    grid.select(8)
    var past = grid
    past.renew(rows: 2, columns: 2, make: maker())
    #expect(past.keyIndex == nil && past.keyRow == -1 && past.keyColumn == -1)
}

// QUIRK: removing a row at or above the key cell moves the key up one row, never above the first; columns likewise; observed on macOS 27.0.1.
@Test func removingMovesTheKeyCell() {
    func grid(key: Int) -> MatrixGrid<GridCell> {
        var grid = MatrixGrid<GridCell>()
        grid.renew(rows: 3, columns: 3, make: maker())
        grid.setKey(key)
        return grid
    }
    var above = grid(key: 4)
    above.removeRow(0)
    #expect(above.keyRow == 0 && above.keyColumn == 1)
    var own = grid(key: 4)
    own.removeRow(1)
    #expect(own.keyRow == 0 && own.keyColumn == 1)
    var first = grid(key: 1)
    first.removeRow(0)
    #expect(first.keyRow == 0 && first.keyColumn == 1)
    var last = grid(key: 8)
    last.removeRow(2)
    #expect(last.keyRow == 1 && last.keyColumn == 2)
    var below = grid(key: 4)
    below.removeRow(2)
    #expect(below.keyRow == 1 && below.keyColumn == 1)
    var column = grid(key: 4)
    column.removeColumn(1)
    #expect(column.keyRow == 1 && column.keyColumn == 0)
    var firstColumn = grid(key: 3)
    firstColumn.removeColumn(0)
    #expect(firstColumn.keyRow == 1 && firstColumn.keyColumn == 0)
    var none = grid(key: 0)
    none.removeRow(0)
    none.removeRow(0)
    none.removeRow(0)
    #expect(none.keyIndex == nil && none.keyRow == -1)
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
