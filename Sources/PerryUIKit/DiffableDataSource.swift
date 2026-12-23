import CPerryGeometry
import PerryObjCInterop

// The Objective-C collection data source accepts snapshots from Foundation.
// Its Swift generic data source and snapshot live in Overlays/UIKit.

@ObjCWrapper("NSDiffableDataSourceSnapshot")
private class DiffableSnapshot: NSObject {
    @ObjCMethod("copy") func copySnapshot() -> DiffableSnapshot
    @ObjCMethod("sectionIdentifiers") func sectionIdentifiers() -> NSArray
    @ObjCMethod("itemIdentifiersInSectionWithIdentifier:") func itemIdentifiers(in section: NSObject) -> NSArray
    @ObjCMethod("_clearReloadedAndReconfiguredIdentifiers") func clearReloadedAndReconfiguredIdentifiers()
}

private let notFound = Int.max

final class DiffableDataSourceState: ObjectState {
    let collectionView = WeakObject()
    var cellProvider: ObjCBlock?
    var supplementaryViewProvider: ObjCBlock?
    var snapshot: NSObject?
    var sections: [NSObject] = []
    var items: [[NSObject]] = []
}

/// A collection view's data source made from snapshots.
@ObjCClass("UICollectionViewDiffableDataSource")
open class UICollectionViewDiffableDataSource: NSObject {
    static let states = StateTable<DiffableDataSourceState>()
    var source: DiffableDataSourceState { UICollectionViewDiffableDataSource.states[objcObject] }

    @ObjCMethod("dealloc")
    func dealloc() {
        UICollectionViewDiffableDataSource.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: UICollectionViewDiffableDataSource.objCClass.pointer)
    }

    /// The data source of the collection view, whose cells the block makes.
    @ObjCMethod("initWithCollectionView:cellProvider:")
    func initialize(collectionView: UICollectionView?, cellProvider: ObjCBlock?) -> UnsafeMutableRawPointer? {
        source.collectionView.object = collectionView?.objcObject
        source.cellProvider = cellProvider
        collectionView?.setDataSource(self)
        return ObjCRuntime.retain(objcObject)
    }

    @ObjCMethod("supplementaryViewProvider") func supplementaryViewProvider() -> ObjCBlock? { source.supplementaryViewProvider }
    @ObjCMethod("setSupplementaryViewProvider:")
    func setSupplementaryViewProvider(_ provider: ObjCBlock?) { source.supplementaryViewProvider = provider }

    // MARK: Snapshots

    @ObjCMethod("snapshot")
    func snapshot() -> NSObject {
        if let snapshot = source.snapshot?.as(DiffableSnapshot.self) { return snapshot.copySnapshot() }
        return DiffableSnapshot.objCClass.object.newInstance()
    }

    /// Takes the snapshot's sections and items and reloads the collection
    /// view; the completion is called after the next layout pass.
    private func apply(_ snapshot: NSObject?, completion: ObjCBlock?) {
        if let given = snapshot?.as(DiffableSnapshot.self) {
            let copied = given.copySnapshot()
            copied.clearReloadedAndReconfiguredIdentifiers()
            source.snapshot = copied
            source.sections = copied.sectionIdentifiers().elements
            source.items = source.sections.map { copied.itemIdentifiers(in: $0).elements }
        }
        source.collectionView.object.map { UICollectionView.wrap($0).sendReloadData() }
        if let completion { Updates.afterPass { Blocks.call(completion) } }
    }

    @ObjCMethod("applySnapshot:animatingDifferences:")
    func apply(_ snapshot: NSObject?, animatingDifferences: Bool) { apply(snapshot, completion: nil) }

    @ObjCMethod("applySnapshot:animatingDifferences:completion:")
    func apply(_ snapshot: NSObject?, animatingDifferences: Bool, completion: ObjCBlock?) { apply(snapshot, completion: completion) }

    @ObjCMethod("applySnapshotUsingReloadData:")
    func applyUsingReloadData(_ snapshot: NSObject?) { apply(snapshot, completion: nil) }

    @ObjCMethod("applySnapshotUsingReloadData:completion:")
    func applyUsingReloadData(_ snapshot: NSObject?, completion: ObjCBlock?) { apply(snapshot, completion: completion) }

    // MARK: Identifiers

    @ObjCMethod("itemIdentifierForIndexPath:")
    func itemIdentifier(for indexPath: NSObject?) -> NSObject? {
        guard let indexPath else { return nil }
        let path = RowPath(indexPath)
        let items = source.items
        guard items.indices.contains(path.section), items[path.section].indices.contains(path.row) else { return nil }
        return items[path.section][path.row]
    }

    @ObjCMethod("indexPathForItemIdentifier:")
    func indexPath(forItem identifier: NSObject?) -> NSObject? {
        guard let identifier else { return nil }
        for (section, items) in source.items.enumerated() {
            if let row = items.firstIndex(where: { $0.sendIsEqual(identifier) }) {
                return IndexPaths.make(section: section, row: row)
            }
        }
        return nil
    }

    @ObjCMethod("sectionIdentifierForIndex:")
    func sectionIdentifier(for index: Int) -> NSObject? {
        source.sections.indices.contains(index) ? source.sections[index] : nil
    }

    @ObjCMethod("indexForSectionIdentifier:")
    func index(forSection identifier: NSObject?) -> Int {
        guard let identifier else { return notFound }
        return source.sections.firstIndex { $0.sendIsEqual(identifier) } ?? notFound
    }

    // MARK: UICollectionViewDataSource

    @ObjCMethod("numberOfSectionsInCollectionView:")
    func numberOfSections(in collectionView: NSObject?) -> Int { source.sections.count }

    @ObjCMethod("collectionView:numberOfItemsInSection:")
    func collectionView(_ collectionView: NSObject?, numberOfItemsInSection section: Int) -> Int {
        source.items.indices.contains(section) ? source.items[section].count : 0
    }

    @ObjCMethod("collectionView:cellForItemAtIndexPath:")
    func collectionView(_ collectionView: NSObject?, cellForItemAt indexPath: NSObject?) -> NSObject? {
        guard let provider = source.cellProvider, let collectionView, let indexPath,
              let item = itemIdentifier(for: indexPath) else { return nil }
        typealias Provide = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer, UnsafeMutableRawPointer,
                                            UnsafeMutableRawPointer) -> UnsafeMutableRawPointer?
        let cell = provider.function(as: Provide.self)(provider.object, collectionView.objcObject, indexPath.objcObject, item.objcObject)
        return cell.map { NSObject.objCInstance($0, ownership: .retain) }
    }

    @ObjCMethod("collectionView:viewForSupplementaryElementOfKind:atIndexPath:")
    func collectionView(_ collectionView: NSObject?, viewForSupplementaryElementOfKind kind: NSObject?, at indexPath: NSObject?) -> NSObject? {
        guard let provider = source.supplementaryViewProvider, let collectionView, let kind, let indexPath else { return nil }
        typealias Provide = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer, UnsafeMutableRawPointer,
                                            UnsafeMutableRawPointer) -> UnsafeMutableRawPointer?
        let view = provider.function(as: Provide.self)(provider.object, collectionView.objcObject, kind.objcObject, indexPath.objcObject)
        return view.map { NSObject.objCInstance($0, ownership: .retain) }
    }

    @ObjCMethod("collectionView:canMoveItemAtIndexPath:")
    func collectionView(_ collectionView: NSObject?, canMoveItemAt indexPath: NSObject?) -> Bool { false }
}

extension NSObject {
    @ObjCMethod("isEqual:") func sendIsEqual(_ other: NSObject?) -> Bool
}
