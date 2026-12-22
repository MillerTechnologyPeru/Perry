// How AppKit's NSMatrix keeps its cells and its selection when its shape
// changes: renewing, adding, inserting and removing rows and columns,
// putting and sorting cells, and decoding a keyed archive, in each mode.
// Each line prints what the matrix reports; the run on Apple's AppKit is the
// reference.
import AppKit

/// Prints a name and a value on one line.
func show(_ name: String, _ value: Any) {
    print("\(name): \(value)")
    fflush(stdout)
}

let modes: [(String, NSMatrix.Mode)] = [
    ("radio", .radioModeMatrix), ("highlight", .highlightModeMatrix),
    ("list", .listModeMatrix), ("track", .trackModeMatrix),
]

/// A matrix of button cells titled by their first position, "r,c".
func makeMatrix(_ mode: NSMatrix.Mode, rows: Int, columns: Int) -> NSMatrix {
    let matrix = NSMatrix(frame: NSRect(x: 0, y: 0, width: 400, height: 200), mode: mode, cellClass: NSButtonCell.self, numberOfRows: rows, numberOfColumns: columns)
    for row in 0..<rows {
        for column in 0..<columns { matrix.cell(atRow: row, column: column)?.title = "\(row),\(column)" }
    }
    return matrix
}

/// The selection, key cell, the titles in the grid (new cells print "-")
/// and which are on or highlighted.
func describe(_ prefix: String, _ matrix: NSMatrix) {
    show("\(prefix) size", "\(matrix.numberOfRows)x\(matrix.numberOfColumns)")
    show("\(prefix) selected", "\(matrix.selectedRow),\(matrix.selectedColumn)")
    var keyRow = -1, keyColumn = -1
    if let key = matrix.keyCell { _ = matrix.getRow(&keyRow, column: &keyColumn, of: key) }
    show("\(prefix) key", matrix.keyCell == nil ? "none" : "\(keyRow),\(keyColumn)")
    var titles: [String] = [], on: [String] = [], lit: [String] = []
    for row in 0..<matrix.numberOfRows {
        for column in 0..<matrix.numberOfColumns {
            guard let cell = matrix.cell(atRow: row, column: column) else { titles.append("nil"); continue }
            titles.append(cell.title.isEmpty || cell.title == "Button" ? "-" : cell.title)
            if cell.state == .on { on.append("\(row),\(column)") }
            if cell.isHighlighted { lit.append("\(row),\(column)") }
        }
    }
    show("\(prefix) cells", titles.joined(separator: " "))
    show("\(prefix) on", on.isEmpty ? "none" : on.joined(separator: " "))
    show("\(prefix) highlighted", lit.isEmpty ? "none" : lit.joined(separator: " "))
    show("\(prefix) selected cells", matrix.selectedCells.count)
}

/// A 3 by 3 matrix of the mode with (1,1) selected.
func selectedMatrix(_ mode: NSMatrix.Mode, empty: Bool = false) -> NSMatrix {
    let matrix = makeMatrix(mode, rows: 3, columns: 3)
    matrix.allowsEmptySelection = empty
    matrix.selectCell(atRow: 1, column: 1)
    return matrix
}

func runRenewTests() {
    for (name, mode) in modes {
        for empty in [false, true] {
            let tag = "\(name)\(empty ? " empty" : "")"
            let fresh = makeMatrix(mode, rows: 3, columns: 3)
            fresh.allowsEmptySelection = empty
            describe("\(tag) new", fresh)
            for (label, rows, columns) in [("same", 3, 3), ("grow", 4, 4), ("shrink", 2, 2), ("cut", 1, 1), ("reshape", 2, 4), ("empty", 0, 0)] {
                let matrix = selectedMatrix(mode, empty: empty)
                let before = matrix.cell(atRow: 0, column: 0)
                matrix.renewRows(rows, columns: columns)
                describe("\(tag) renew \(label)", matrix)
                show("\(tag) renew \(label) keeps the cell object at 0,0", rows > 0 && columns > 0 && matrix.cell(atRow: 0, column: 0) === before)
            }
            // A selection outside the new shape.
            let far = makeMatrix(mode, rows: 3, columns: 3)
            far.allowsEmptySelection = empty
            far.selectCell(atRow: 2, column: 2)
            far.renewRows(2, columns: 2)
            describe("\(tag) renew past the selection", far)
        }
    }
}

func runEditTests() {
    for (name, mode) in modes {
        for empty in [false, true] {
            let tag = "\(name)\(empty ? " empty" : "")"
            let edits: [(String, (NSMatrix) -> Void)] = [
                ("addRow", { $0.addRow() }),
                ("addColumn", { $0.addColumn() }),
                ("insertRow 0", { $0.insertRow(0) }),
                ("insertRow 2", { $0.insertRow(2) }),
                ("insertColumn 0", { $0.insertColumn(0) }),
                ("insertColumn 2", { $0.insertColumn(2) }),
                ("removeRow 0", { $0.removeRow(0) }),
                ("removeRow 1", { $0.removeRow(1) }),
                ("removeRow 2", { $0.removeRow(2) }),
                ("removeColumn 1", { $0.removeColumn(1) }),
                ("removeRow 0 holding the key", { $0.selectCell(atRow: 0, column: 1); $0.removeRow(0) }),
                ("removeColumn 0 holding the key", { $0.selectCell(atRow: 1, column: 0); $0.removeColumn(0) }),
                ("removeRow 2 holding the key", { $0.selectCell(atRow: 2, column: 2); $0.removeRow(2) }),
                ("putCell at the selection", { $0.putCell(NSButtonCell(textCell: "put"), atRow: 1, column: 1) }),
                ("putCell elsewhere", { $0.putCell(NSButtonCell(textCell: "put"), atRow: 0, column: 2) }),
                ("sort", { matrix in
                    // The middle cell sorts back to the middle, so choose another.
                    matrix.selectCell(atRow: 0, column: 1)
                    // Titles in reverse, so sorting moves every cell.
                    for (n, cell) in matrix.cells.enumerated() { cell.title = "\(9 - n)" }
                    matrix.sort(using: #selector(NSCell.compare(_:)))
                }),
            ]
            for (label, edit) in edits {
                let matrix = selectedMatrix(mode, empty: empty)
                edit(matrix)
                describe("\(tag) \(label)", matrix)
            }
        }
    }
}

/// The keys of the first object of the class in a keyed archive.
func archivedKeys(_ data: Data, className: String) -> [String] {
    guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
          let objects = plist["$objects"] as? [Any] else { return [] }
    for case let object as [String: Any] in objects {
        guard let classRef = object["$class"] else { continue }
        // A UID describes itself as "<CFKeyedArchiverUID 0x…>{value = n}".
        let described = String(describing: classRef)
        let index = described.range(of: "value = ").flatMap { Int(described[$0.upperBound...].prefix { $0.isNumber }) } ?? -1
        if index >= 0, index < objects.count, let info = objects[index] as? [String: Any], info["$classname"] as? String == className {
            return object.keys.filter { $0 != "$class" }.sorted()
        }
    }
    return []
}

func runDecodingTests() {
    for (name, mode) in modes {
        for empty in [false, true] {
            let tag = "\(name)\(empty ? " empty" : "")"
            for selected in [true, false] {
                let matrix = makeMatrix(mode, rows: 2, columns: 3)
                matrix.allowsEmptySelection = empty
                matrix.cellSize = NSSize(width: 40, height: 18)
                matrix.intercellSpacing = NSSize(width: 3, height: 2)
                matrix.isSelectionByRect = false
                matrix.autosizesCells = false
                matrix.tabKeyTraversesCells = true
                for (n, cell) in matrix.cells.enumerated() { cell.tag = 20 + n }
                if selected { matrix.selectCell(atRow: 1, column: 2) } else { matrix.deselectAllCells() }
                let label = "\(tag) \(selected ? "selected" : "unselected") decoded"
                describe("\(label) before", matrix)
                guard let data = try? NSKeyedArchiver.archivedData(withRootObject: matrix, requiringSecureCoding: false),
                      let unarchiver = try? NSKeyedUnarchiver(forReadingFrom: data),
                      let decoded = { unarchiver.requiresSecureCoding = false; return unarchiver.decodeObject(forKey: NSKeyedArchiveRootObjectKey) as? NSMatrix }() else {
                    show(label, "failed")
                    continue
                }
                if name == "radio" && !empty && selected { show("matrix archive keys", archivedKeys(data, className: "NSMatrix").joined(separator: " ")) }
                describe(label, decoded)
                show("\(label) mode", decoded.mode.rawValue)
                show("\(label) cell size", "\(decoded.cellSize.width)x\(decoded.cellSize.height)")
                show("\(label) spacing", "\(decoded.intercellSpacing.width)x\(decoded.intercellSpacing.height)")
                show("\(label) allows empty", decoded.allowsEmptySelection)
                show("\(label) by rect", decoded.isSelectionByRect)
                show("\(label) autosizes", decoded.autosizesCells)
                show("\(label) tab traverses", decoded.tabKeyTraversesCells)
                show("\(label) tags", decoded.cells.map { String($0.tag) }.joined(separator: " "))
                show("\(label) cell class", NSStringFromClass(decoded.cellClass))
                show("\(label) prototype", decoded.prototype.map { NSStringFromClass(type(of: $0)) } ?? "none")
            }
        }
    }
}

UserDefaults.standard.register(defaults: ["ApplePersistenceIgnoreState": true])
NSApplication.shared.appearance = NSAppearance(named: .aqua)
runRenewTests()
runEditTests()
runDecodingTests()
