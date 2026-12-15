import CPerryGeometry
import PerryObjCInterop

// NSGridView: views in rows and columns. Each column is as wide as its
// widest view (or its set width), each row as tall as its tallest, with
// the grid's spacing between them and each row's and column's padding.
// A cell places its view in that space by its x and y placement, which it
// inherits from its column or row, then the grid. Merged cells share the
// head cell's view over their rows and columns.
//
// NSGridCellPlacement: inherit 0, none 1, leading (top) 2, trailing
// (bottom) 3, center 4, fill 5. NSGridRowAlignment: inherit 0, none 1,
// first baseline 2, last baseline 3. NSGridViewSizeForContent is 10000.

let gridSizeForContent: CGFloat = 10000

@ObjCClass("NSGridView")
open class NSGridView: NSView {
    var gridRows: [NSGridRow] = []
    var gridColumns: [NSGridColumn] = []
    /// By row, then column.
    var cells: [[NSGridCell]] = []
    var xPlacement = 2
    var yPlacement = 2
    var rowAlignment = 1
    var rowSpacing: CGFloat = 6
    var columnSpacing: CGFloat = 6

    public required init() { super.init() }

    @ObjCMethod("initWithFrame:")
    public required init(frame: CGRect) { super.init(frame: frame) }

    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) { super.init(coder: coder) }

    @ObjCClassMethod("gridViewWithNumberOfColumns:rows:")
    static func gridView(columns: Int, rows: Int) -> NSGridView {
        let grid = NSGridView(frame: .zero)
        for _ in 0 ..< max(0, columns) { grid.insertColumn(at: grid.gridColumns.count, views: nil) }
        for _ in 0 ..< max(0, rows) { grid.insertRow(at: grid.gridRows.count, views: nil) }
        return grid
    }

    @ObjCClassMethod("gridViewWithViews:")
    static func gridView(views: NSObject?) -> NSGridView {
        let grid = NSGridView(frame: .zero)
        for row in views?.as(NSArray.self)?.elements ?? [] { grid.insertRow(at: grid.gridRows.count, views: row) }
        return grid
    }

    @ObjCMethod("isFlipped") override func isFlipped() -> Bool { true }

    @ObjCMethod("numberOfRows") func numberOfRows() -> Int { gridRows.count }
    @ObjCMethod("numberOfColumns") func numberOfColumns() -> Int { gridColumns.count }
    @ObjCMethod("rowAtIndex:") func row(at index: Int) -> NSGridRow? { gridRows.indices.contains(index) ? gridRows[index] : nil }
    @ObjCMethod("columnAtIndex:") func column(at index: Int) -> NSGridColumn? { gridColumns.indices.contains(index) ? gridColumns[index] : nil }
    @ObjCMethod("indexOfRow:") func index(of row: NSGridRow?) -> Int { gridRows.firstIndex { $0 === row } ?? Int.max }   // NSNotFound
    @ObjCMethod("indexOfColumn:") func index(of column: NSGridColumn?) -> Int { gridColumns.firstIndex { $0 === column } ?? Int.max }

    @ObjCMethod("cellAtColumnIndex:rowIndex:")
    func cell(column: Int, row: Int) -> NSGridCell? {
        guard cells.indices.contains(row), cells[row].indices.contains(column) else { return nil }
        return cells[row][column]
    }

    @ObjCMethod("cellForView:")
    func cell(for view: NSView?) -> NSGridCell? {
        guard let view else { return nil }
        var ancestor: NSView? = view
        while let candidate = ancestor, candidate !== self {
            for row in cells { if let cell = row.first(where: { $0.content === candidate }) { return cell } }
            ancestor = candidate.superview
        }
        return nil
    }

    @ObjCMethod("addRowWithViews:")
    func addRow(views: NSObject?) -> NSGridRow { insertRow(at: gridRows.count, views: views) }

    @ObjCMethod("insertRowAtIndex:withViews:")
    @discardableResult
    func insertRow(at index: Int, views: NSObject?) -> NSGridRow {
        let list = views?.as(NSArray.self)?.elements ?? []
        while gridColumns.count < list.count { insertColumn(at: gridColumns.count, views: nil) }
        let row = NSGridRow()
        row.grid = self
        let at = max(0, min(index, gridRows.count))
        gridRows.insert(row, at: at)
        cells.insert(gridColumns.map { _ in NSGridCell() }, at: at)
        for (column, cell) in cells[at].enumerated() {
            cell.grid = self
            if column < list.count { cell.setContent(list[column].as(NSView.self)) }
        }
        needsLayout = true
        return row
    }

    @ObjCMethod("addColumnWithViews:")
    func addColumn(views: NSObject?) -> NSGridColumn { insertColumn(at: gridColumns.count, views: views) }

    @ObjCMethod("insertColumnAtIndex:withViews:")
    @discardableResult
    func insertColumn(at index: Int, views: NSObject?) -> NSGridColumn {
        let list = views?.as(NSArray.self)?.elements ?? []
        while gridRows.count < list.count { insertRow(at: gridRows.count, views: nil) }
        let column = NSGridColumn()
        column.grid = self
        let at = max(0, min(index, gridColumns.count))
        gridColumns.insert(column, at: at)
        for row in cells.indices {
            let cell = NSGridCell()
            cell.grid = self
            cells[row].insert(cell, at: at)
            if row < list.count { cell.setContent(list[row].as(NSView.self)) }
        }
        needsLayout = true
        return column
    }

    @ObjCMethod("moveRowAtIndex:toIndex:")
    func moveRow(from: Int, to: Int) {
        guard gridRows.indices.contains(from), gridRows.indices.contains(to) else { return }
        gridRows.insert(gridRows.remove(at: from), at: to)
        cells.insert(cells.remove(at: from), at: to)
        needsLayout = true
    }

    @ObjCMethod("moveColumnAtIndex:toIndex:")
    func moveColumn(from: Int, to: Int) {
        guard gridColumns.indices.contains(from), gridColumns.indices.contains(to) else { return }
        gridColumns.insert(gridColumns.remove(at: from), at: to)
        for row in cells.indices { cells[row].insert(cells[row].remove(at: from), at: to) }
        needsLayout = true
    }

    @ObjCMethod("removeRowAtIndex:")
    func removeRow(at index: Int) {
        guard gridRows.indices.contains(index) else { return }
        for cell in cells[index] { cell.setContent(nil); cell.grid = nil }
        cells.remove(at: index)
        gridRows.remove(at: index).grid = nil
        unmergeAll()
        needsLayout = true
    }

    @ObjCMethod("removeColumnAtIndex:")
    func removeColumn(at index: Int) {
        guard gridColumns.indices.contains(index) else { return }
        for row in cells.indices {
            let cell = cells[row].remove(at: index)
            cell.setContent(nil)
            cell.grid = nil
        }
        gridColumns.remove(at: index).grid = nil
        unmergeAll()
        needsLayout = true
    }

    /// After a row or column goes, merges that may cross it are undone.
    private func unmergeAll() {
        for row in cells { for cell in row { cell.head = nil } }
    }

    @ObjCMethod("mergeCellsInHorizontalRange:verticalRange:")
    func mergeCells(horizontal: NSRange, vertical: NSRange) {
        let columns = Int(horizontal.location) ..< Int(horizontal.location + horizontal.length)
        let rows = Int(vertical.location) ..< Int(vertical.location + vertical.length)
        guard !columns.isEmpty, !rows.isEmpty, rows.upperBound <= cells.count, columns.upperBound <= gridColumns.count else { return }
        let head = cells[rows.lowerBound][columns.lowerBound]
        head.head = nil
        for row in rows {
            for column in columns where !(row == rows.lowerBound && column == columns.lowerBound) {
                let cell = cells[row][column]
                cell.setContent(nil)
                cell.head = head
            }
        }
        needsLayout = true
    }

    @ObjCMethod("xPlacement") func gridXPlacement() -> Int { xPlacement }
    @ObjCMethod("setXPlacement:") func setXPlacement(_ value: Int) { xPlacement = value; needsLayout = true }
    @ObjCMethod("yPlacement") func gridYPlacement() -> Int { yPlacement }
    @ObjCMethod("setYPlacement:") func setYPlacement(_ value: Int) { yPlacement = value; needsLayout = true }
    @ObjCMethod("rowAlignment") func gridRowAlignment() -> Int { rowAlignment }
    @ObjCMethod("setRowAlignment:") func setRowAlignment(_ value: Int) { rowAlignment = value; needsLayout = true }
    @ObjCMethod("rowSpacing") func gridRowSpacing() -> CGFloat { rowSpacing }
    @ObjCMethod("setRowSpacing:") func setRowSpacing(_ value: CGFloat) { rowSpacing = value; needsLayout = true }
    @ObjCMethod("columnSpacing") func gridColumnSpacing() -> CGFloat { columnSpacing }
    @ObjCMethod("setColumnSpacing:") func setColumnSpacing(_ value: CGFloat) { columnSpacing = value; needsLayout = true }

    // MARK: Layout

    /// The (row, column) span a head cell covers.
    private func span(row: Int, column: Int) -> (rows: Int, columns: Int) {
        let head = cells[row][column]
        var rows = 1, columns = 1
        while row + rows < cells.count, cells[row + rows][column].head === head { rows += 1 }
        while column + columns < gridColumns.count, cells[row][column + columns].head === head { columns += 1 }
        return (rows, columns)
    }

    /// Column widths and row heights, before any extra space is shared.
    private func trackSizes() -> (widths: [CGFloat], heights: [CGFloat]) {
        var widths = gridColumns.map { $0.width == gridSizeForContent ? 0 : $0.width }
        var heights = gridRows.map { $0.height == gridSizeForContent ? 0 : $0.height }
        for (r, row) in cells.enumerated() {
            for (c, cell) in row.enumerated() where cell.head == nil {
                guard let view = cell.content, !view.hidden else { continue }
                let size = NSGridView.naturalSize(view)
                let span = span(row: r, column: c)
                if span.columns == 1, gridColumns[c].width == gridSizeForContent { widths[c] = max(widths[c], size.width) }
                if span.rows == 1, gridRows[r].height == gridSizeForContent { heights[r] = max(heights[r], size.height) }
            }
        }
        for (c, column) in gridColumns.enumerated() where column.hidden { widths[c] = 0 }
        for (r, row) in gridRows.enumerated() where row.hidden { heights[r] = 0 }
        return (widths, heights)
    }

    /// The length of tracks with their padding and the spacing between
    /// the shown ones.
    private static func total(_ sizes: [CGFloat], _ padding: [(CGFloat, CGFloat)], _ shown: [Bool], _ spacing: CGFloat) -> CGFloat {
        var length: CGFloat = 0
        var count = 0
        for index in sizes.indices where shown[index] {
            length += sizes[index] + padding[index].0 + padding[index].1
            count += 1
        }
        return length + spacing * CGFloat(max(0, count - 1))
    }

    @ObjCMethod("intrinsicContentSize")
    override func intrinsicContentSize() -> CGSize {
        let (widths, heights) = trackSizes()
        return CGSize(width: NSGridView.total(widths, gridColumns.map { ($0.leadingPadding, $0.trailingPadding) }, gridColumns.map { !$0.hidden }, columnSpacing),
                      height: NSGridView.total(heights, gridRows.map { ($0.topPadding, $0.bottomPadding) }, gridRows.map { !$0.hidden }, rowSpacing))
    }

    @ObjCMethod("fittingSize") override func fittingSize() -> CGSize { intrinsicContentSize() }

    @ObjCMethod("layout")
    override func layout() {
        var (widths, heights) = trackSizes()
        // Width the grid has beyond its content goes to the last column
        // sized by its content.
        let natural = intrinsicContentSize()
        if bounds.width > natural.width,
           let last = gridColumns.indices.last(where: { !gridColumns[$0].hidden && gridColumns[$0].width == gridSizeForContent }) {
            widths[last] += bounds.width - natural.width
        }
        // Each track's start, after its leading or top padding.
        var xs: [CGFloat] = [], ys: [CGFloat] = []
        var x: CGFloat = 0
        for (c, column) in gridColumns.enumerated() {
            if column.hidden { xs.append(x); continue }
            x += column.leadingPadding
            xs.append(x)
            x += widths[c] + column.trailingPadding + columnSpacing
        }
        var y: CGFloat = 0
        for (r, row) in gridRows.enumerated() {
            if row.hidden { ys.append(y); continue }
            y += row.topPadding
            ys.append(y)
            y += heights[r] + row.bottomPadding + rowSpacing
        }
        for (r, row) in cells.enumerated() {
            for (c, cell) in row.enumerated() where cell.head == nil {
                guard let view = cell.content else { continue }
                let span = span(row: r, column: c)
                let lastColumn = c + span.columns - 1, lastRow = r + span.rows - 1
                let hidden = gridRows[r].hidden || gridColumns[c].hidden
                if view.hidden != hidden { Send.void(view.objcObject, "setHidden:", bool: hidden) }
                if hidden { continue }
                let area = CGRect(x: xs[c], y: ys[r], width: xs[lastColumn] + widths[lastColumn] - xs[c],
                                  height: ys[lastRow] + heights[lastRow] - ys[r])
                let size = NSGridView.naturalSize(view)
                let frame = CGRect(origin: .zero, size: CGSize(width: min(size.width, area.width), height: min(size.height, area.height)))
                // A view with no width of its own (an editable field, a
                // stack) takes the cell's.
                let flexible = Send.size(view.objcObject, "intrinsicContentSize").width < 0
                let placed = place(frame, in: area, x: flexible ? 5 : cell.resolvedX, y: cell.resolvedY)
                if view.frame != placed { Send.void(view.objcObject, "setFrame:", rect: placed) }
            }
        }
        super.layout()
    }

    private func place(_ frame: CGRect, in area: CGRect, x: Int, y: Int) -> CGRect {
        var result = frame
        switch x {
        case 3: result.origin.x = area.maxX - frame.width
        case 4: result.origin.x = area.minX + ((area.width - frame.width) / 2).rounded()
        case 5: result.origin.x = area.minX; result.size.width = area.width
        default: result.origin.x = area.minX
        }
        switch y {
        case 3: result.origin.y = area.maxY - frame.height
        case 4: result.origin.y = area.minY + ((area.height - frame.height) / 2).rounded()
        case 5: result.origin.y = area.minY; result.size.height = area.height
        default: result.origin.y = area.minY
        }
        return result
    }

    /// A view's intrinsic size where it has one, else its fitting size.
    static func naturalSize(_ view: NSView) -> CGSize {
        let intrinsic = Send.size(view.objcObject, "intrinsicContentSize")
        if intrinsic.width >= 0 && intrinsic.height >= 0 { return intrinsic }
        let fitting = Send.size(view.objcObject, "fittingSize")
        return CGSize(width: intrinsic.width >= 0 ? intrinsic.width : fitting.width,
                      height: intrinsic.height >= 0 ? intrinsic.height : fitting.height)
    }
}

/// A row of a grid view.
@ObjCClass("NSGridRow")
open class NSGridRow: NSObject {
    weak var grid: NSGridView?
    var yPlacement = 0
    var rowAlignment = 0
    var height = gridSizeForContent
    var topPadding: CGFloat = 0
    var bottomPadding: CGFloat = 0
    var hidden = false

    @ObjCMethod("init")
    public required override init() { super.init() }

    private var index: Int? { grid?.gridRows.firstIndex { $0 === self } }

    @ObjCMethod("gridView") func gridView() -> NSGridView? { grid }
    @ObjCMethod("numberOfCells") func numberOfCells() -> Int { grid?.gridColumns.count ?? 0 }
    @ObjCMethod("cellAtIndex:") func cell(at column: Int) -> NSGridCell? { index.flatMap { grid?.cell(column: column, row: $0) } }
    @ObjCMethod("yPlacement") func rowYPlacement() -> Int { yPlacement }
    @ObjCMethod("setYPlacement:") func setYPlacement(_ value: Int) { yPlacement = value; grid?.needsLayout = true }
    @ObjCMethod("rowAlignment") func rowRowAlignment() -> Int { rowAlignment }
    @ObjCMethod("setRowAlignment:") func setRowAlignment(_ value: Int) { rowAlignment = value; grid?.needsLayout = true }
    @ObjCMethod("height") func rowHeight() -> CGFloat { height }
    @ObjCMethod("setHeight:") func setHeight(_ value: CGFloat) { height = value; grid?.needsLayout = true }
    @ObjCMethod("topPadding") func rowTopPadding() -> CGFloat { topPadding }
    @ObjCMethod("setTopPadding:") func setTopPadding(_ value: CGFloat) { topPadding = value; grid?.needsLayout = true }
    @ObjCMethod("bottomPadding") func rowBottomPadding() -> CGFloat { bottomPadding }
    @ObjCMethod("setBottomPadding:") func setBottomPadding(_ value: CGFloat) { bottomPadding = value; grid?.needsLayout = true }
    @ObjCMethod("isHidden") func isHidden() -> Bool { hidden }
    @ObjCMethod("setHidden:") func setHidden(_ value: Bool) { hidden = value; grid?.needsLayout = true }

    @ObjCMethod("mergeCellsInRange:")
    func mergeCells(in range: NSRange) {
        guard let index else { return }
        grid?.mergeCells(horizontal: range, vertical: NSRange(location: UInt(index), length: 1))
    }
}

/// A column of a grid view.
@ObjCClass("NSGridColumn")
open class NSGridColumn: NSObject {
    weak var grid: NSGridView?
    var xPlacement = 0
    var width = gridSizeForContent
    var leadingPadding: CGFloat = 0
    var trailingPadding: CGFloat = 0
    var hidden = false

    @ObjCMethod("init")
    public required override init() { super.init() }

    private var index: Int? { grid?.gridColumns.firstIndex { $0 === self } }

    @ObjCMethod("gridView") func gridView() -> NSGridView? { grid }
    @ObjCMethod("numberOfCells") func numberOfCells() -> Int { grid?.gridRows.count ?? 0 }
    @ObjCMethod("cellAtIndex:") func cell(at row: Int) -> NSGridCell? { index.flatMap { grid?.cell(column: $0, row: row) } }
    @ObjCMethod("xPlacement") func columnXPlacement() -> Int { xPlacement }
    @ObjCMethod("setXPlacement:") func setXPlacement(_ value: Int) { xPlacement = value; grid?.needsLayout = true }
    @ObjCMethod("width") func columnWidth() -> CGFloat { width }
    @ObjCMethod("setWidth:") func setWidth(_ value: CGFloat) { width = value; grid?.needsLayout = true }
    @ObjCMethod("leadingPadding") func columnLeadingPadding() -> CGFloat { leadingPadding }
    @ObjCMethod("setLeadingPadding:") func setLeadingPadding(_ value: CGFloat) { leadingPadding = value; grid?.needsLayout = true }
    @ObjCMethod("trailingPadding") func columnTrailingPadding() -> CGFloat { trailingPadding }
    @ObjCMethod("setTrailingPadding:") func setTrailingPadding(_ value: CGFloat) { trailingPadding = value; grid?.needsLayout = true }
    @ObjCMethod("isHidden") func isHidden() -> Bool { hidden }
    @ObjCMethod("setHidden:") func setHidden(_ value: Bool) { hidden = value; grid?.needsLayout = true }

    @ObjCMethod("mergeCellsInRange:")
    func mergeCells(in range: NSRange) {
        guard let index else { return }
        grid?.mergeCells(horizontal: NSRange(location: UInt(index), length: 1), vertical: range)
    }
}

/// A grid view's cell: the view in it and how it is placed.
@ObjCClass("NSGridCell")
open class NSGridCell: NSObject {
    weak var grid: NSGridView?
    /// The first cell of the merged cells this one is part of.
    weak var head: NSGridCell?
    var content: NSView?
    var xPlacement = 0
    var yPlacement = 0
    var rowAlignment = 0

    /// The placeholder for a cell with no view.
    nonisolated(unsafe) static let empty = NSView(frame: .zero)

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCClassMethod("emptyContentView") static func emptyContentView() -> NSView { empty }

    func setContent(_ view: NSView?) {
        let view = view === NSGridCell.empty ? nil : view
        guard view !== content else { return }
        if let old = content, old.superview === grid { old.removeFromSuperview() }
        content = view
        if let view, let grid {
            if view.superview !== grid { grid.addSubview(view) }
            grid.needsLayout = true
        }
    }

    private var position: (row: Int, column: Int)? {
        guard let grid else { return nil }
        for (r, row) in grid.cells.enumerated() { if let c = row.firstIndex(where: { $0 === self }) { return (r, c) } }
        return nil
    }

    var resolvedX: Int {
        if xPlacement != 0 { return xPlacement }
        if let position, let grid, grid.gridColumns[position.column].xPlacement != 0 { return grid.gridColumns[position.column].xPlacement }
        return grid?.xPlacement ?? 2
    }

    /// A row aligned by baseline centers its views, which line them up
    /// when they are about as tall as their text.
    var resolvedY: Int {
        if yPlacement != 0 { return yPlacement }
        guard let grid, let position else { return 2 }
        let row = grid.gridRows[position.row]
        if row.yPlacement != 0 { return row.yPlacement }
        let alignment = rowAlignment != 0 ? rowAlignment : row.rowAlignment != 0 ? row.rowAlignment : grid.rowAlignment
        if alignment == 2 || alignment == 3 { return 4 }
        return grid.yPlacement
    }

    @ObjCMethod("contentView") func contentView() -> NSView? { content }
    @ObjCMethod("setContentView:") func setContentView(_ view: NSView?) { setContent(view) }
    @ObjCMethod("row") func row() -> NSGridRow? { position.flatMap { grid?.gridRows[$0.row] } }
    @ObjCMethod("column") func column() -> NSGridColumn? { position.flatMap { grid?.gridColumns[$0.column] } }
    @ObjCMethod("xPlacement") func cellXPlacement() -> Int { xPlacement }
    @ObjCMethod("setXPlacement:") func setXPlacement(_ value: Int) { xPlacement = value; grid?.needsLayout = true }
    @ObjCMethod("yPlacement") func cellYPlacement() -> Int { yPlacement }
    @ObjCMethod("setYPlacement:") func setYPlacement(_ value: Int) { yPlacement = value; grid?.needsLayout = true }
    @ObjCMethod("rowAlignment") func cellRowAlignment() -> Int { rowAlignment }
    @ObjCMethod("setRowAlignment:") func setRowAlignment(_ value: Int) { rowAlignment = value; grid?.needsLayout = true }
    @ObjCMethod("customPlacementConstraints") func customPlacementConstraints() -> NSObject { NSMutableArray.of([]) }
    @ObjCMethod("setCustomPlacementConstraints:") func setCustomPlacementConstraints(_ list: NSObject?) {}
}
