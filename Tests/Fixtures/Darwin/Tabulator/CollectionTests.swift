import AppKit
import Foundation

// Collection views and their layouts. Values marked QUIRK were read from the
// system's AppKit (macOS 27.0.1) through its public API.

/// A data source with sections of the given counts, whose items are of the registered class.
final class SectionSource: NSObject, NSCollectionViewDataSource {
    var counts: [Int]
    init(_ counts: [Int]) { self.counts = counts }
    func numberOfSections(in collectionView: NSCollectionView) -> Int { counts.count }
    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int { counts[section] }
    func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
        collectionView.makeItem(withIdentifier: NSUserInterfaceItemIdentifier("i"), for: indexPath)
    }
}

/// The clip views and data sources the tests' collection views hold weakly, kept alive.
private var keptAlive: [AnyObject] = []

/// A collection view in a clip view of the size, with a layout and a data source.
private func makeCollection(_ layout: NSCollectionViewLayout, _ source: SectionSource, width: CGFloat = 200, height: CGFloat = 300) -> NSCollectionView {
    let clip = NSClipView(frame: NSRect(x: 0, y: 0, width: width, height: height))
    let view = NSCollectionView(frame: NSRect(x: 0, y: 0, width: width, height: height))
    clip.addSubview(view)
    keptAlive += [clip, source]
    view.collectionViewLayout = layout
    view.dataSource = source
    view.register(NSCollectionViewItem.self, forItemWithIdentifier: NSUserInterfaceItemIdentifier("i"))
    view.reloadData()
    return view
}

private func frame(_ view: NSCollectionView, _ section: Int, _ item: Int) -> NSRect? {
    view.item(at: IndexPath(indexes: [section, item]))?.view.frame
}

func runCollectionTests() {
    _ = NSApplication.shared

    // Defaults.
    let plain = NSCollectionView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
    check(!plain.isSelectable && !plain.allowsMultipleSelection && plain.allowsEmptySelection && plain.collectionViewLayout == nil && plain.isFlipped, "QUIRK: a new collection view's selection settings")
    check(plain.backgroundColors == [.controlBackgroundColor] && plain.maxNumberOfRows == 0 && plain.maxNumberOfColumns == 0 && plain.minItemSize == .zero && plain.maxItemSize == .zero, "QUIRK: a new collection view's look")
    check(plain.numberOfSections == 1 && plain.selectionIndexPaths.isEmpty && plain.content.isEmpty && plain.itemPrototype == nil && plain.numberOfItems(inSection: 0) == 0, "an empty collection view")
    plain.backgroundColors = nil
    check(plain.backgroundColors == [.controlBackgroundColor], "nil resets the background colors")

    let flow = NSCollectionViewFlowLayout()
    check(flow.itemSize == NSSize(width: 50, height: 50) && flow.estimatedItemSize == .zero && flow.minimumLineSpacing == 10 && flow.minimumInteritemSpacing == 10, "QUIRK: a new flow layout's sizes")
    check(flow.sectionInset.top == 0 && flow.sectionInset.left == 0 && flow.headerReferenceSize == .zero && flow.footerReferenceSize == .zero && flow.scrollDirection == .vertical && !flow.sectionHeadersPinToVisibleBounds && flow.collectionView == nil, "QUIRK: and its sections")
    let grid = NSCollectionViewGridLayout()
    check(grid.maximumNumberOfRows == 0 && grid.maximumNumberOfColumns == 0 && grid.minimumItemSize == .zero && grid.maximumItemSize == .zero && grid.minimumLineSpacing == 0 && grid.minimumInteritemSpacing == 0 && grid.backgroundColors == nil, "QUIRK: a new grid layout")

    let path = IndexPath(indexes: [1, 2])
    let attributes = NSCollectionViewLayoutAttributes(forItemWith: path)
    check(attributes.frame == .zero && attributes.alpha == 1 && attributes.zIndex == 0 && !attributes.isHidden && attributes.representedElementCategory == .item && attributes.representedElementKind == nil && attributes.indexPath == path, "QUIRK: new item attributes")
    let header = NSCollectionViewLayoutAttributes(forSupplementaryViewOfKind: "k", with: path)
    check(header.representedElementCategory == .supplementaryView && header.representedElementKind == "k", "QUIRK: supplementary attributes keep their kind")
    attributes.frame = NSRect(x: 1, y: 2, width: 3, height: 4)
    attributes.size = NSSize(width: 9, height: 8)
    let copy = attributes.copy() as! NSCollectionViewLayoutAttributes
    check(copy.frame == NSRect(x: 1, y: 2, width: 9, height: 8) && copy.indexPath == path && copy !== attributes, "the size keeps the origin, and a copy keeps the values")
    check(IndexPath(item: 4, section: 2) == IndexPath(indexes: [2, 4]) && (IndexPath(indexes: [3, 5]) as NSIndexPath).item == 5 && (IndexPath(indexes: [3, 5]) as NSIndexPath).section == 3, "index paths of items in sections")

    // A flow layout.
    flow.itemSize = NSSize(width: 50, height: 40)
    flow.minimumInteritemSpacing = 10
    flow.minimumLineSpacing = 5
    flow.sectionInset = NSEdgeInsets(top: 3, left: 4, bottom: 6, right: 7)
    let source = SectionSource([5, 2])
    let flowing = makeCollection(flow, source)
    check(flow.collectionView === flowing && flowing.numberOfSections == 2 && flowing.numberOfItems(inSection: 0) == 5, "the layout knows its collection view")
    check(frame(flowing, 0, 0) == NSRect(x: 4, y: 3, width: 50, height: 40) && frame(flowing, 0, 1)?.minX == 73.5 && frame(flowing, 0, 2)?.minX == 143 && frame(flowing, 0, 3) == NSRect(x: 4, y: 48, width: 50, height: 40), "QUIRK: a flow line is spread to the width")
    check(frame(flowing, 1, 0)?.minY == 97 && flow.collectionViewContentSize == NSSize(width: 200, height: 143), "QUIRK: the next section and the content size")
    check(flowing.layoutAttributesForItem(at: IndexPath(indexes: [0, 4]))?.frame == NSRect(x: 73.5, y: 48, width: 50, height: 40), "item attributes from the collection view")
    check(flowing.frame.size == NSSize(width: 200, height: 300), "the view fills its clip view")
    flow.headerReferenceSize = NSSize(width: 0, height: 20)
    flow.footerReferenceSize = NSSize(width: 0, height: 8)
    check(frame(flowing, 0, 0)?.minY == 23 && frame(flowing, 0, 3)?.minY == 68 && frame(flowing, 1, 0)?.minY == 145 && flow.collectionViewContentSize.height == 199, "QUIRK: headers and footers")
    check(flowing.layoutAttributesForSupplementaryElement(ofKind: NSCollectionView.elementKindSectionHeader, at: IndexPath(indexes: [1, 0]))?.frame == NSRect(x: 0, y: 122, width: 200, height: 20), "QUIRK: a header spans the width")
    check(flow.layoutAttributesForSupplementaryView(ofKind: NSCollectionView.elementKindSectionFooter, at: IndexPath(indexes: [0, 0]))?.frame == NSRect(x: 0, y: 114, width: 200, height: 8), "QUIRK: so does a footer")
    check(flow.layoutAttributesForElements(in: NSRect(x: 0, y: 0, width: 200, height: 22)).count == 1, "the elements in a rectangle")
    flow.headerReferenceSize = NSSize.zero
    flow.footerReferenceSize = NSSize.zero
    flow.itemSize = NSSize(width: 60, height: 40)
    check(frame(flowing, 0, 0)?.minX == 4 && frame(flowing, 0, 1)?.minX == 133, "QUIRK: wider items, fewer to a line")
    flow.scrollDirection = NSCollectionView.ScrollDirection.horizontal
    check(frame(flowing, 0, 0)?.minX == 4 && frame(flowing, 0, 0)?.minY == 3 && frame(flowing, 1, 0)?.minX == 75 && flow.collectionViewContentSize == NSSize(width: 142, height: 300), "QUIRK: scrolling across")
    check(frame(flowing, 0, 1).map { abs($0.minY - 53.2) < 0.0001 } == true, "QUIRK: a column is spread to the height")

    // Selection.
    flowing.selectItems(at: [IndexPath(indexes: [0, 1]), IndexPath(indexes: [9, 9])], scrollPosition: [])
    check(flowing.selectionIndexPaths == [IndexPath(indexes: [0, 1])] && flowing.item(at: IndexPath(indexes: [0, 1]))?.isSelected == true && flowing.selectionIndexes == IndexSet([1]), "QUIRK: selecting items marks them")
    flowing.deselectAll(nil)
    check(flowing.selectionIndexPaths.isEmpty && flowing.item(at: IndexPath(indexes: [0, 1]))?.isSelected == false, "deselecting all")
    flowing.isSelectable = true
    flowing.allowsMultipleSelection = true
    flowing.selectAll(nil)
    check(flowing.selectionIndexPaths.count == 7, "QUIRK: selecting all")
    flowing.deselectItems(at: [IndexPath(indexes: [1, 1])])
    check(flowing.selectionIndexPaths.count == 6 && flowing.visibleItems().count == 7 && flowing.indexPathsForVisibleItems().count == 7, "deselecting an item")
    let second = flowing.item(at: IndexPath(indexes: [0, 1]))!
    check(flowing.indexPath(for: second) == IndexPath(indexes: [0, 1]) && second.collectionView === flowing && flowing.indexPathForItem(at: NSPoint(x: 5, y: 60)) == IndexPath(indexes: [0, 1]) && flowing.indexPathForItem(at: NSPoint(x: 199, y: 299)) == nil, "finding items")

    // A grid layout.
    grid.minimumItemSize = NSSize(width: 40, height: 30)
    grid.maximumItemSize = NSSize(width: 70, height: 50)
    grid.margins = NSEdgeInsets(top: 2, left: 3, bottom: 4, right: 5)
    grid.minimumInteritemSpacing = 6
    grid.minimumLineSpacing = 7
    let gridded = makeCollection(grid, SectionSource([7]))
    check(frame(gridded, 0, 0) == NSRect(x: 3, y: 2, width: 43.5, height: 50) && frame(gridded, 0, 1)?.minX == 52.5 && frame(gridded, 0, 2)?.minX == 102 && frame(gridded, 0, 3)?.minX == 151.5 && frame(gridded, 0, 4)?.minY == 59, "QUIRK: grid cells share the width")
    check(grid.collectionViewContentSize == NSSize(width: 200, height: 113), "QUIRK: the grid's size")
    grid.maximumNumberOfColumns = 2
    check(frame(gridded, 0, 0)?.width == 70 && frame(gridded, 0, 1)?.minX == 79 && grid.collectionViewContentSize == NSSize(width: 154, height: 227), "QUIRK: at most two columns")

    // A content array and an item prototype.
    let prototype = NSCollectionViewItem()
    prototype.view = NSView(frame: NSRect(x: 0, y: 0, width: 60, height: 40))
    let tiled = NSCollectionView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
    tiled.itemPrototype = prototype
    tiled.content = ["a", "b", "c", "d", "e"]
    let fourth = tiled.item(at: 3)
    check(tiled.numberOfItems(inSection: 0) == 5 && fourth?.representedObject as? String == "d" && fourth !== prototype && fourth?.view !== prototype.view, "an item for each object")
    check(tiled.frameForItem(at: 3).minY == 40 && tiled.frameForItem(at: 3).height == 40 && abs(tiled.frameForItem(at: 1).minX - 200.0 / 3) < 0.001, "the content tiles in rows that share the width")
    check(tiled.frame.height == 80, "the view grows to its rows")
    tiled.maxNumberOfColumns = 2
    check(tiled.frameForItem(at: 2).minY == 40 && tiled.frameForItem(at: 1).width == 100, "at most two columns")
    tiled.selectionIndexes = IndexSet([0, 9])
    check(tiled.selectionIndexes == IndexSet([0]) && tiled.item(at: 0)?.isSelected == true, "the content's selection")
}
