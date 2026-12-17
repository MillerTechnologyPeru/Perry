import PerryObjCInterop

@ObjCWrapper("NSDiffableDataSourceSnapshot")
private class CollectionSnapshot: NSObject {
    @ObjCMethod("copy") func copied() -> CollectionSnapshot
    @ObjCMethod("sectionIdentifiers") func sectionIdentifiers() -> NSArray
    @ObjCMethod("itemIdentifiersInSectionWithIdentifier:") func itemIdentifiers(in section: NSObject) -> NSArray
    @ObjCMethod("_clearReloadedAndReconfiguredIdentifiers") func clearReloadedAndReconfiguredIdentifiers()
}

/// The Objective-C data source for a collection view that displays a snapshot.
@ObjCClass("NSCollectionViewDiffableDataSource")
open class NSCollectionViewDiffableDataSource: NSObject {
    private weak var collection: NSCollectionView?
    private var provider: ObjCBlock?
    private var supplementaryProvider: ObjCBlock?
    private var currentSnapshot: CollectionSnapshot?
    private var items: [[NSObject]] = []

    @ObjCMethod("initWithCollectionView:itemProvider:")
    public required init(collectionView: NSCollectionView?, itemProvider: ObjCBlock?) {
        super.init()
        collection = collectionView
        provider = itemProvider
        collectionView?.setDataSource(self)
    }

    @ObjCMethod("collectionView") func collectionView() -> NSCollectionView? { collection }
    @ObjCMethod("_isDiffableDataSource") func isDiffableDataSource() -> Bool { true }
    @ObjCMethod("supplementaryViewProvider") func supplementaryViewProvider() -> ObjCBlock? { supplementaryProvider }
    @ObjCMethod("setSupplementaryViewProvider:") func setSupplementaryViewProvider(_ value: ObjCBlock?) { supplementaryProvider = value }

    @ObjCMethod("snapshot")
    func snapshot() -> NSObject { currentSnapshot?.copied() ?? CollectionSnapshot.objCClass.object.newInstance() }

    @ObjCMethod("applySnapshot:animatingDifferences:")
    func apply(_ snapshot: NSObject?, animatingDifferences: Bool) {
        apply(snapshot, animatingDifferences: animatingDifferences, completion: nil)
    }

    @ObjCMethod("applySnapshot:animatingDifferences:completion:")
    func apply(_ snapshot: NSObject?, animatingDifferences: Bool, completion: ObjCBlock?) {
        if let copied = snapshot?.as(CollectionSnapshot.self)?.copied() {
            copied.clearReloadedAndReconfiguredIdentifiers()
            items = copied.sectionIdentifiers().elements.map { copied.itemIdentifiers(in: $0).elements }
            currentSnapshot = copied
            Send.void(collection?.objcObject, "reloadData")
        }
        if let completion {
            typealias Finish = @convention(c) (UnsafeMutableRawPointer) -> Void
            completion.function(as: Finish.self)(completion.object)
        }
    }

    @ObjCMethod("numberOfSectionsInCollectionView:")
    func numberOfSections(in collectionView: NSObject?) -> Int { items.count }

    @ObjCMethod("collectionView:numberOfItemsInSection:")
    func collectionView(_ collectionView: NSObject?, numberOfItemsIn section: Int) -> Int {
        items.indices.contains(section) ? items[section].count : 0
    }

    @ObjCMethod("itemIdentifierForIndexPath:")
    func itemIdentifier(at path: NSObject?) -> NSObject? {
        guard let path, Send.integer(path.objcObject, "length") >= 2 else { return nil }
        typealias Index = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UInt) -> Int
        let index = unsafeBitCast(ObjCRuntime.msgSend, to: Index.self)
        let selector = ObjCRuntime.selector("indexAtPosition:")
        let section = index(path.objcObject, selector, 0)
        let item = index(path.objcObject, selector, 1)
        guard items.indices.contains(section), items[section].indices.contains(item) else { return nil }
        return items[section][item]
    }

    @ObjCMethod("indexPathForItemIdentifier:")
    func indexPath(for identifier: NSObject?) -> NSObject? {
        guard let identifier else { return nil }
        for (section, list) in items.enumerated() {
            if let item = list.firstIndex(where: { Send.bool($0.objcObject, "isEqual:", identifier.objcObject) }) {
                return collectionIndexPath(section: section, item: item)
            }
        }
        return nil
    }

    @ObjCMethod("collectionView:itemForRepresentedObjectAtIndexPath:")
    func collectionView(_ view: NSObject?, itemForRepresentedObjectAt path: NSObject?) -> NSObject? {
        guard let item = itemIdentifier(at: path) else { return nil }
        return provide(provider, view, path, item)
    }

    @ObjCMethod("collectionView:viewForSupplementaryElementOfKind:atIndexPath:")
    func collectionView(_ view: NSObject?, supplementaryViewOfKind kind: NSObject?, at path: NSObject?) -> NSObject? {
        provide(supplementaryProvider, view, kind, path)
    }

    private final func provide(_ block: ObjCBlock?, _ view: NSObject?, _ first: NSObject?, _ second: NSObject?) -> NSObject? {
        guard let block, let view, let first, let second else { return nil }
        typealias Provide = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer, UnsafeMutableRawPointer,
                                            UnsafeMutableRawPointer) -> UnsafeMutableRawPointer?
        return block.function(as: Provide.self)(block.object, view.objcObject, first.objcObject, second.objcObject).map(NSObject.init)
    }
}
