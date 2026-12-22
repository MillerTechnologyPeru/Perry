import AppKit

// Browsers, path controls, and the controller, picker, pop-up, progress and
// table members filled in beside them.
func runControlParityTests() {
    // Browsers keep their settings and the row selected in each column.
    check(NSBrowser.cellClass == NSBrowserCell.self, "a browser's cells are browser cells")
    let browser = NSBrowser(frame: NSRect(x: 0, y: 0, width: 300, height: 200))
    browser.maxVisibleColumns = 4
    browser.minColumnWidth = 80
    browser.separatesColumns = false
    browser.isTitled = false
    browser.hasHorizontalScroller = false
    browser.allowsMultipleSelection = true
    browser.allowsEmptySelection = false
    browser.pathSeparator = ":"
    browser.doubleAction = #selector(NSView.layout)
    check(browser.maxVisibleColumns == 4 && browser.minColumnWidth == 80 && !browser.separatesColumns && !browser.isTitled,
          "a browser keeps its column settings")
    check(!browser.hasHorizontalScroller && browser.allowsMultipleSelection && !browser.allowsEmptySelection,
          "a browser keeps its scroller and selection settings")
    check(browser.pathSeparator == ":" && browser.doubleAction == #selector(NSView.layout), "a browser keeps its separator and double action")
    check(browser.firstVisibleColumn == 0, "the first column shows first")
    check(browser.cellPrototype is NSBrowserCell, "a browser's cell prototype is a browser cell until set")
    browser.tile()
    browser.validateVisibleColumns()
    browser.scrollColumnToVisible(0)

    // Browser cells.
    let row = NSBrowserCell(textCell: "row")
    check(!row.isLeaf && row.isLoaded, "QUIRK: a new browser cell is a loaded branch")
    row.isLeaf = true
    row.isLoaded = false
    check(row.isLeaf && !row.isLoaded, "a browser cell keeps whether it is a leaf and loaded")
    row.set()
    check(row.isHighlighted && row.state == .on, "set highlights a browser cell and turns it on")
    row.reset()
    check(!row.isHighlighted && row.state == .off, "reset unhighlights a browser cell and turns it off")
    let picture = NSImage(size: NSSize(width: 4, height: 4))
    row.alternateImage = picture
    check(row.alternateImage === picture, "a browser cell keeps its alternate image")

    // Path controls forward to their path cell.
    check(NSPathControl.cellClass == NSPathCell.self, "a path control's cell is a path cell")
    check(NSPathCell.pathComponentCellClass == NSPathComponentCell.self, "a path cell's parts are component cells")
    let path = NSPathControl(frame: NSRect(x: 0, y: 0, width: 300, height: 22))
    path.url = URL(fileURLWithPath: "/tmp/one/two")
    check(path.url?.path == "/tmp/one/two" && (path.cell as? NSPathCell)?.url?.path == "/tmp/one/two", "a path control keeps its location in its cell")
    let parts = (path.cell as? NSPathCell)?.pathComponentCells ?? []
    check(parts.last?.stringValue == "two", "the last component is titled with the last part of the path")
    path.pathStyle = .popUp
    check(path.pathStyle == .popUp && (path.cell as? NSPathCell)?.pathStyle == .popUp, "a path control's style is its cell's")
    path.backgroundColor = .red
    check(path.backgroundColor == .red, "a path control keeps its background color")
    path.doubleAction = #selector(NSView.layout)
    check(path.doubleAction == #selector(NSView.layout), "a path control keeps its double action")
    let pathCell = NSPathCell(textCell: "")
    pathCell.placeholderString = "Nothing"
    check(pathCell.placeholderString == "Nothing" && pathCell.clickedPathComponentCell == nil, "a path cell keeps its placeholder and has nothing clicked")
    let component = NSPathComponentCell(textCell: "c")
    component.url = URL(fileURLWithPath: "/c")
    check(component.url?.path == "/c", "a component cell keeps its location")

    // Controllers, pickers, pop-ups, progress indicators and tables.
    let objects = NSObjectController(content: nil)
    objects.entityName = "Thing"
    check(objects.entityName == "Thing" && objects.managedObjectContext == nil, "a controller keeps its entity name and has no context")
    let cell = NSDatePickerCell()
    cell.textColor = .blue
    cell.backgroundColor = .green
    check(cell.textColor == .blue && cell.backgroundColor == .green, "a date picker cell keeps its colors")
    let progress = NSProgressIndicator(frame: NSRect(x: 0, y: 0, width: 100, height: 20))
    let frame = progress.frame
    progress.sizeToFit()
    check(progress.frame.width == frame.width, "sizeToFit keeps a bar's width")
    let popUp = NSPopUpButton(frame: .zero, pullsDown: false)
    popUp.addItems(withTitles: ["a", "b"])
    popUp.itemArray[1].tag = 7
    popUp.perform(NSSelectorFromString("setTitle:"), with: "b")
    check(popUp.indexOfSelectedItem == 1 && popUp.selectedTag() == 7, "setTitle: chooses the item with the title")
    let table = NSTableView(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
    check(table.verticalMotionCanBeginDrag && table.draggingDestinationFeedbackStyle == .regular, "a table starts with vertical drags and regular drop feedback")
    table.verticalMotionCanBeginDrag = false
    table.draggingDestinationFeedbackStyle = .gap
    check(!table.verticalMotionCanBeginDrag && table.draggingDestinationFeedbackStyle == .gap, "a table keeps its drag settings")
    table.scrollRowToVisible(5)
    table.scrollColumnToVisible(0)
    let archiver = NSKeyedArchiver(requiringSecureCoding: false)
    archiver.encode(ColumnArchive(), forKey: NSKeyedArchiveRootObjectKey)
    let unarchiver = try! NSKeyedUnarchiver(forReadingFrom: archiver.encodedData)
    unarchiver.requiresSecureCoding = false
    unarchiver.setClass(NSTableColumn.self, forClassName: "ColumnArchive")
    let column = unarchiver.decodeObject(forKey: NSKeyedArchiveRootObjectKey) as? NSTableColumn
    check(column?.identifier.rawValue == "name" && column?.width == 120, "a column comes back from an archive with its identifier and width")
}

/// Archives as a column would, with an identifier and a width.
@objc(ColumnArchive) private final class ColumnArchive: NSObject, NSCoding {
    override init() { super.init() }
    init?(coder: NSCoder) { super.init() }
    func encode(with coder: NSCoder) {
        coder.encode("name", forKey: "NSIdentifier")
        coder.encode(120.0, forKey: "NSWidth")
    }
}
