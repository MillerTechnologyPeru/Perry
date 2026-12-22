import AppKit
import Foundation

// Scroll view sizing, field editor set-up, the font panel, rich text,
// view controller extras, symbol configurations, tab and split view
// controllers, diffable data sources and the window list functions. The
// values were read back from the system's own AppKit on macOS 27.0.1 with
// the same calls. Members the system offers Swift under no name, or marks
// unavailable to it, are reached by selector or symbol.

/// A function of this program's AppKit, looked up by name.
private func appKitFunction<T>(_ name: String, as type: T.Type) -> T? {
    dlsym(UnsafeMutableRawPointer(bitPattern: -2), name).map { unsafeBitCast($0, to: type) }
}

private func runScrollSizeAdditionTests() {
    typealias Sizer = @convention(c) (AnyClass, Selector, NSSize, Bool, Bool, NSBorderType) -> NSSize
    func sizer(_ name: String) -> (NSSize, Bool, Bool, NSBorderType) -> NSSize {
        let selector = NSSelectorFromString(name)
        let function = unsafeBitCast((NSScrollView.self as AnyObject).method(for: selector), to: Sizer.self)
        return { function(NSScrollView.self, selector, $0, $1, $2, $3) }
    }
    let frameSize = sizer("frameSizeForContentSize:hasHorizontalScroller:hasVerticalScroller:borderType:")
    let contentSize = sizer("contentSizeForFrameSize:hasHorizontalScroller:hasVerticalScroller:borderType:")
    let size = NSSize(width: 100, height: 100)
    check(frameSize(size, true, true, .bezelBorder) == NSSize(width: 102, height: 102), "QUIRK: a bezel adds a point on each side, the scrollers nothing")
    check(frameSize(size, true, false, .lineBorder) == NSSize(width: 102, height: 102) && frameSize(size, false, true, .grooveBorder) == NSSize(width: 102, height: 102), "line and groove borders")
    check(frameSize(size, false, false, .noBorder) == size, "no border, no scrollers")
    check(contentSize(size, true, true, .lineBorder) == NSSize(width: 98, height: 98) && contentSize(size, false, false, .grooveBorder) == NSSize(width: 98, height: 98), "the content inside a border")
}

private func runFieldEditorAdditionTests() {
    let cell = NSTextFieldCell(textCell: "x")
    cell.textColor = .red
    cell.backgroundColor = .blue
    cell.drawsBackground = true
    let editor = NSTextView()
    _ = cell.setUpFieldEditorAttributes(editor)
    check(editor.textColor == .red && editor.drawsBackground && editor.backgroundColor == .blue, "QUIRK: the cell's text color and background go to the editor")
    let plain = NSTextFieldCell(textCell: "x")
    plain.drawsBackground = false
    let other = NSTextView()
    other.drawsBackground = true
    _ = plain.setUpFieldEditorAttributes(other)
    check(!other.drawsBackground, "a cell drawing no background turns the editor's off")
}

private func runTextAdditionTests() {
    let text = NSTextView()
    text.isRichText = false
    text.importsGraphics = true
    check(text.isRichText, "importing graphics makes the text rich")
    text.isRichText = false
    check(!text.importsGraphics, "plain text imports no graphics")
    let panel = NSFontPanel.shared
    panel.worksWhenModal = false
    check(panel.worksWhenModal && !NSPanel().worksWhenModal, "QUIRK: the font panel works when modal, whatever it is told")
    let controller = NSViewController()
    let source = NSView()
    check(controller.extensionContext == nil && controller.sourceItemView == nil, "no extension context or source item at first")
    controller.sourceItemView = source
    check(controller.sourceItemView === source, "the source item view is kept")
}

private func runSymbolConfigurationAdditionTests() {
    typealias Configuration = NSImage.SymbolConfiguration
    let one = Configuration(pointSize: 12, weight: .bold, scale: .large)
    let two = Configuration(pointSize: 12, weight: .bold, scale: .large)
    check(one == two && one.hash == two.hash, "QUIRK: configurations made alike are equal, with equal hashes")
    check(one != Configuration(pointSize: 13, weight: .bold, scale: .large), "another size differs")
    check(Configuration(scale: .large) != Configuration(pointSize: 0, weight: .regular, scale: .large), "a weight set differs from none")
    let copy = one.copy() as AnyObject
    check(copy !== one && copy.isEqual(one), "a copy is a new, equal object")
    check(Configuration(textStyle: .body) == Configuration(textStyle: .body) && Configuration(textStyle: .body) != Configuration(textStyle: .title1), "text styles")
    check(Configuration(paletteColors: [.red, .blue]) == Configuration(paletteColors: [.red, .blue]) && Configuration(paletteColors: [.red, .blue]) != Configuration(paletteColors: [.blue, .red]), "palette colors, in order")
    check(Configuration.preferringMulticolor() != Configuration.preferringMonochrome(), "rendering preferences")
    let hierarchical = Configuration(hierarchicalColor: .red)
    check(Configuration.preferringMonochrome().applying(hierarchical) == hierarchical, "the applied rendering wins")
    check(hierarchical.applying(.preferringMonochrome()) != hierarchical, "and replaces the one there")
    check(Configuration(pointSize: 12, weight: .bold).applying(Configuration(scale: .small)) == Configuration(pointSize: 12, weight: .bold, scale: .small), "a scale is added to a size")
    check(Configuration(textStyle: .body).applying(Configuration(pointSize: 20, weight: .light)) == Configuration(pointSize: 20, weight: .light), "a size replaces a text style")
    let sized = Configuration(pointSize: 20, weight: .light), styled = Configuration(textStyle: .body)
    check(sized.applying(styled) == styled && Configuration(textStyle: .body, scale: .large).applying(sized) == Configuration(pointSize: 20, weight: .light, scale: .large), "QUIRK: a text style and a size replace each other, the scale stays")
    let palette = Configuration(paletteColors: [.red, .blue]), multicolor = Configuration.preferringMulticolor()
    check(hierarchical.applying(palette) == palette && palette.applying(hierarchical) == hierarchical, "QUIRK: hierarchical and palette colors replace each other")
    check(multicolor.applying(hierarchical) != hierarchical && hierarchical.applying(multicolor) == multicolor.applying(hierarchical), "QUIRK: multicolor adds to the rendering")
    check(Configuration.preferringHierarchical().applying(hierarchical) == hierarchical && hierarchical.applying(.preferringHierarchical()) == hierarchical, "a hierarchical preference keeps the color there")
    if let data = try? NSKeyedArchiver.archivedData(withRootObject: one, requiringSecureCoding: true),
       let back = try? NSKeyedUnarchiver.unarchivedObject(ofClass: Configuration.self, from: data) {
        check(back == one, "an archived configuration comes back equal")
    } else {
        check(false, "a configuration archives securely")
    }
}

private func runControllerAdditionTests() {
    let tabs = NSTabViewController()
    check(tabs.tabView.delegate === tabs, "the tab view controller is its tab view's delegate")
    let page = NSViewController()
    page.view = NSView()
    let item = NSTabViewItem()
    item.viewController = page
    check(item.view === page.view, "a tab item shows its controller's view")

    let split = NSSplitViewController()
    check(split.splitView.isVertical && split.splitView.delegate === split && !split.isViewLoaded, "the split view is side by side, with the controller as its delegate")
    let sidebar = NSSplitViewItem(sidebarWithViewController: NSViewController())
    check(!sidebar.automaticallyAdjustsSafeAreaInsets, "safe area insets are not adjusted at first")
    let accessory = NSSplitViewItemAccessoryViewController()
    check(!accessory.isHidden && accessory.automaticallyAppliesContentInsets, "accessory defaults")
    sidebar.addTopAlignedAccessoryViewController(accessory)
    check(sidebar.topAlignedAccessoryViewControllers == [accessory] && accessory.parent === sidebar.viewController, "an accessory becomes a child of the pane's controller")
    sidebar.removeTopAlignedAccessoryViewController(at: 0)
    check(sidebar.topAlignedAccessoryViewControllers.isEmpty && accessory.parent == nil, "a removed accessory leaves its parent")
    checkRaises("split-view-after-load", "NSInternalInconsistencyException", "QUIRK: the split view cannot change once the view is loaded") {
        let late = NSSplitViewController()
        _ = late.view
        late.splitView = NSSplitView()
    }
}

private func runDiffableAdditionTests() {
    let snapshot = NSDiffableDataSourceSnapshotReference()
    checkRaises("snapshot-no-section", "NSInternalInconsistencyException", "items need a section") {
        NSDiffableDataSourceSnapshotReference().appendItems(withIdentifiers: ["a"])
    }
    snapshot.appendSections(withIdentifiers: ["S1", "S2"])
    snapshot.appendItems(withIdentifiers: ["a", "b"])
    check(snapshot.itemIdentifiers as? [String] == ["a", "b"] && snapshot.numberOfItems(inSection: "S2") == 2, "items go into the last section")
    snapshot.appendItems(withIdentifiers: ["a"])
    check(snapshot.numberOfItems == 2, "QUIRK: an item appended again moves")
    checkRaises("snapshot-duplicate-section", "NSInternalInconsistencyException", "a section cannot be added twice") {
        let twice = NSDiffableDataSourceSnapshotReference()
        twice.appendSections(withIdentifiers: ["S"])
        twice.appendSections(withIdentifiers: ["S"])
    }
    check(snapshot.index(ofItemIdentifier: "zz") == NSNotFound && snapshot.index(ofItemIdentifier: "a") == 1 && snapshot.index(ofSectionIdentifier: "S2") == 1, "indexes")
    snapshot.appendItems(withIdentifiers: ["c", "d"], intoSectionWithIdentifier: "S1")
    snapshot.insertItems(withIdentifiers: ["x"], beforeItemWithIdentifier: "d")
    snapshot.moveItem(withIdentifier: "a", beforeItemWithIdentifier: "c")
    check(snapshot.itemIdentifiersInSection(withIdentifier: "S1") as? [String] == ["a", "c", "x", "d"] && snapshot.itemIdentifiersInSection(withIdentifier: "S2") as? [String] == ["b"], "inserting and moving items")
    check(snapshot.perform(NSSelectorFromString("sectionIdentifierForSectionContainingItemIdentifier:"), with: "b")?.takeUnretainedValue() as? String == "S2", "the section of an item")
    snapshot.deleteItems(withIdentifiers: ["nope"])
    checkRaises("snapshot-insert-missing", "NSInternalInconsistencyException", "inserting next to a missing item raises") {
        let other = NSDiffableDataSourceSnapshotReference()
        other.appendSections(withIdentifiers: ["S"])
        other.insertItems(withIdentifiers: ["q"], beforeItemWithIdentifier: "nope")
    }
    snapshot.moveSection(withIdentifier: "S2", beforeSectionWithIdentifier: "S1")
    check(snapshot.sectionIdentifiers as? [String] == ["S2", "S1"] && snapshot.itemIdentifiers as? [String] == ["b", "a", "c", "x", "d"], "moving a section moves its items")
    snapshot.deleteSections(withIdentifiers: ["S2"])
    let copy = snapshot.copy() as! NSDiffableDataSourceSnapshotReference
    snapshot.deleteAllItems()
    check(copy.numberOfItems == 4 && snapshot.numberOfItems == 0 && snapshot.numberOfSections == 0, "a copy keeps its items")

    let collection = NSCollectionView()
    let source = NSCollectionViewDiffableDataSourceReference(collectionView: collection) { _, _, _ in nil }
    check(collection.dataSource === source && source.snapshot().numberOfSections == 0, "the data source is the collection view's, empty")
    source.applySnapshot(copy, animatingDifferences: false)
    check(source.snapshot().numberOfItems == 4 && source.snapshot() !== copy, "applying keeps a copy")
    check(source.indexPath(forItemIdentifier: "d") == IndexPath(indexes: [0, 3]) && source.itemIdentifier(for: IndexPath(indexes: [0, 1])) as? String == "c", "items and index paths")
    check(source.indexPath(forItemIdentifier: "zz") == nil && source.itemIdentifier(for: IndexPath(indexes: [0, 9])) == nil, "missing items")
    check(source.numberOfSections(in: collection) == 1 && source.collectionView(collection, numberOfItemsInSection: 0) == 4, "the counts")
}

private func runWindowListAdditionTests() {
    typealias Count = @convention(c) (UnsafeMutablePointer<Int>) -> Void
    typealias List = @convention(c) (Int, UnsafeMutablePointer<Int>) -> Void
    typealias Load = @convention(c) () -> Bool
    typealias Beep = @convention(c) () -> Void
    guard let countWindows = appKitFunction("NSCountWindows", as: Count.self), let windowList = appKitFunction("NSWindowList", as: List.self),
          let load = appKitFunction("NSApplicationLoad", as: Load.self), let beep = appKitFunction("NSBeep", as: Beep.self),
          appKitFunction("NSApplicationMain", as: UnsafeRawPointer.self) != nil else { return check(false, "the functions") }
    beep()
    check(load(), "loading answers yes")
    var before = 0
    countWindows(&before)
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 50, height: 50), styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.orderFront(nil)
    var after = 0
    countWindows(&after)
    check(after == before + 1, "a window on screen is counted")
    var list = [Int](repeating: -7, count: after + 1)
    windowList(1, &list)
    check(list[0] == window.windowNumber && list[1] == -7, "the front window comes first, and no more than asked")
    window.orderOut(nil)
}

func runClassAdditionTests() {
    runScrollSizeAdditionTests()
    runFieldEditorAdditionTests()
    runTextAdditionTests()
    runSymbolConfigurationAdditionTests()
    runControllerAdditionTests()
    runDiffableAdditionTests()
    runWindowListAdditionTests()
}
