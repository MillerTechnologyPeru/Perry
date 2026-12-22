import AppKit
import Foundation

// NSGridView, NSGridRow, NSGridColumn and NSGridCell. The values were read
// back from the system's own AppKit with the same views and calls (macOS
// 27.0.1), outside any window.

/// A view with a size of its own.
private final class Sized: NSView {
    let size: NSSize
    init(_ width: CGFloat, _ height: CGFloat) {
        size = NSSize(width: width, height: height)
        super.init(frame: .zero)
    }
    required init?(coder: NSCoder) { nil }
    override var intrinsicContentSize: NSSize { size }
}

func runGridViewTests() {
    let empty = NSGridView(frame: .zero)
    check(empty.xPlacement == .leading && empty.yPlacement == .top && empty.rowAlignment == .none && empty.rowSpacing == 6 && empty.columnSpacing == 6
          && !empty.isFlipped && empty.numberOfRows == 0 && empty.numberOfColumns == 0, "QUIRK: a new grid's settings")

    let a = Sized(40, 20), b = Sized(60, 30), c = Sized(30, 10), d = Sized(50, 25)
    let grid = NSGridView(views: [[a, b], [c, d]])
    check(grid.numberOfRows == 2 && grid.numberOfColumns == 2 && grid.subviews.count == 4, "a grid from rows of views")
    check(grid.fittingSize == NSSize(width: 106, height: 61) && grid.intrinsicContentSize == NSSize(width: -1, height: -1),
          "it fits its widest and tallest views and has no size of its own")
    let row = grid.row(at: 0), column = grid.column(at: 0)
    check(row.yPlacement == .inherited && row.rowAlignment == .inherited && row.height == NSGridView.sizedForContent && row.topPadding == 0 && !row.isHidden
          && row.numberOfCells == 2 && column.xPlacement == .inherited && column.width == NSGridView.sizedForContent && column.numberOfCells == 2,
          "QUIRK: rows and columns size to their content")
    check(NSGridView.sizedForContent == CGFloat(Float.leastNormalMagnitude), "QUIRK: the size-for-content marker")
    let cell = grid.cell(atColumnIndex: 1, rowIndex: 0)
    check(cell.contentView === b && cell.xPlacement == .inherited && cell.row === row && cell.column === grid.column(at: 1) && grid.cell(for: b) === cell
          && cell.customPlacementConstraints.isEmpty, "a cell's view, row and column")
    check(grid.index(of: row) == 0 && grid.index(of: grid.column(at: 1)) == 1, "indexes")

    grid.frame = NSRect(origin: .zero, size: grid.fittingSize)
    grid.layoutSubtreeIfNeeded()
    check(a.frame == NSRect(x: 0, y: 41, width: 40, height: 20) && b.frame == NSRect(x: 46, y: 31, width: 60, height: 30)
          && c.frame == NSRect(x: 0, y: 15, width: 30, height: 10) && d.frame == NSRect(x: 46, y: 0, width: 50, height: 25),
          "views sit at the top leading corner of their cells, the first row at the top")
    grid.yPlacement = .bottom
    grid.layoutSubtreeIfNeeded()
    check(a.frame.minY == 31 && c.frame.minY == 0, "at the bottom")
    grid.yPlacement = .fill
    grid.layoutSubtreeIfNeeded()
    check(a.frame == NSRect(x: 0, y: 31, width: 40, height: 30), "filling down")
    grid.yPlacement = .top

    grid.column(at: 0).width = 70
    grid.row(at: 1).height = 40
    grid.rowSpacing = 2
    grid.columnSpacing = 4
    grid.frame = NSRect(origin: .zero, size: grid.fittingSize)
    grid.layoutSubtreeIfNeeded()
    check(grid.fittingSize == NSSize(width: 134, height: 72) && a.frame == NSRect(x: 0, y: 52, width: 40, height: 20)
          && b.frame == NSRect(x: 74, y: 42, width: 60, height: 30) && c.frame == NSRect(x: 0, y: 30, width: 30, height: 10)
          && d.frame == NSRect(x: 74, y: 15, width: 50, height: 25), "set sizes and spacing")
    grid.column(at: 0).leadingPadding = 5
    grid.row(at: 0).topPadding = 3
    grid.frame = NSRect(origin: .zero, size: grid.fittingSize)
    grid.layoutSubtreeIfNeeded()
    check(grid.fittingSize == NSSize(width: 139, height: 75) && a.frame == NSRect(x: 5, y: 52, width: 40, height: 20)
          && b.frame == NSRect(x: 79, y: 42, width: 60, height: 30), "padding")
    grid.row(at: 0).isHidden = true
    grid.frame = NSRect(origin: .zero, size: grid.fittingSize)
    grid.layoutSubtreeIfNeeded()
    check(grid.fittingSize == NSSize(width: 129, height: 40) && a.isHidden && c.frame == NSRect(x: 5, y: 30, width: 30, height: 10)
          && d.frame == NSRect(x: 79, y: 15, width: 50, height: 25), "a hidden row takes no room and hides its views")
    grid.row(at: 0).isHidden = false
    grid.layoutSubtreeIfNeeded()
    check(!a.isHidden, "showing it again shows them")

    let e = Sized(10, 10)
    let added = grid.addRow(with: [e])
    check(grid.numberOfRows == 3 && grid.cell(atColumnIndex: 1, rowIndex: 2).contentView == nil && added.numberOfCells == 2, "a short row")
    let f = Sized(5, 5)
    _ = grid.addColumn(with: [f])
    check(grid.numberOfColumns == 3 && grid.cell(atColumnIndex: 2, rowIndex: 0).contentView === f && grid.cell(atColumnIndex: 2, rowIndex: 1).contentView == nil,
          "a short column")
    check(NSGridCell.emptyContentView === NSGridCell.emptyContentView, "one empty content view")

    grid.mergeCells(inHorizontalRange: NSRange(location: 0, length: 2), verticalRange: NSRange(location: 0, length: 1))
    check(grid.cell(atColumnIndex: 1, rowIndex: 0).contentView === a && b.superview === grid, "QUIRK: a merged cell shows the first cell's view")
    checkRaises("grid-move-merged", "NSInternalInconsistencyException", "QUIRK: a row with a merged cell cannot move") {
        let merged = NSGridView(views: [[Sized(1, 1), Sized(1, 1)], [Sized(1, 1), Sized(1, 1)]])
        merged.mergeCells(inHorizontalRange: NSRange(location: 0, length: 2), verticalRange: NSRange(location: 0, length: 1))
        merged.moveRow(at: 0, to: 1)
    }
    checkRaises("grid-remove-merged", "NSInternalInconsistencyException", "QUIRK: nor be removed") {
        let merged = NSGridView(views: [[Sized(1, 1), Sized(1, 1)], [Sized(1, 1), Sized(1, 1)]])
        merged.mergeCells(inHorizontalRange: NSRange(location: 0, length: 2), verticalRange: NSRange(location: 0, length: 1))
        merged.removeRow(at: 0)
    }
    grid.moveRow(at: 1, to: 2)
    check(grid.cell(atColumnIndex: 0, rowIndex: 2).contentView === c, "moving a row")
    let last = grid.cell(atColumnIndex: 0, rowIndex: 2).contentView!
    grid.removeRow(at: 2)
    check(grid.numberOfRows == 2 && last.superview === grid, "QUIRK: a removed row's views stay subviews")

    let numbered = NSGridView(numberOfColumns: 2, rows: 3)
    check(numbered.numberOfRows == 3 && numbered.numberOfColumns == 2 && numbered.cell(atColumnIndex: 0, rowIndex: 0).contentView == nil
          && numbered.subviews.isEmpty, "a grid of empty cells")
    let columns = NSGridView(views: [[Sized(10, 10), Sized(20, 20)]])
    columns.column(at: 0).isHidden = true
    check(columns.fittingSize == NSSize(width: 20, height: 20), "a hidden column takes no room")

    let replacing = NSGridView(views: [[Sized(10, 10), Sized(20, 20)]])
    let replacement = NSView()
    replacing.cell(atColumnIndex: 0, rowIndex: 0).contentView = replacement
    check(replacing.subviews.count == 3 && replacement.superview === replacing, "QUIRK: a replaced view stays a subview")
    replacing.cell(atColumnIndex: 0, rowIndex: 0).contentView = nil
    check(replacing.subviews.count == 3 && replacement.superview === replacing, "and so does a cleared one")
    replacing.cell(atColumnIndex: 0, rowIndex: 0).contentView = NSGridCell.emptyContentView
    check(replacing.subviews.count == 3 && replacing.cell(atColumnIndex: 0, rowIndex: 0).contentView == nil, "QUIRK: the empty content view empties a cell")
    let gaps = NSGridView(views: [[Sized(10, 10), Sized(20, 20)], [Sized(30, 30), NSGridCell.emptyContentView]])
    check(gaps.subviews.count == 3 && gaps.cell(atColumnIndex: 1, rowIndex: 1).contentView == nil && gaps.fittingSize == NSSize(width: 56, height: 56),
          "empty cells in the views given")
}
