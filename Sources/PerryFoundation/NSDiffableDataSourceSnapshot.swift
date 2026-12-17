import PerryObjCInterop

// AppKit and UIKit use the same Objective-C snapshots to describe the order
// of sections and items. Each item identifier is compared using -isEqual:.

private final class SnapshotState {
    var sections: [NSObject] = []
    var items: [[NSObject]] = []
    var reloadedItems: [NSObject] = []
    var reconfiguredItems: [NSObject] = []
    var reloadedSections: [NSObject] = []

    func copy(from other: SnapshotState) {
        (sections, items) = (other.sections, other.items)
        (reloadedItems, reconfiguredItems, reloadedSections) = (other.reloadedItems, other.reconfiguredItems, other.reloadedSections)
    }

    func sectionIndex(_ identifier: NSObject?) -> Int? {
        guard let identifier else { return nil }
        return sections.firstIndex { $0.snapshotIdentifierEquals(identifier) }
    }

    /// Where an item is: its section and its place in it.
    func location(_ identifier: NSObject?) -> (section: Int, item: Int)? {
        guard let identifier else { return nil }
        for (section, list) in items.enumerated() {
            if let item = list.firstIndex(where: { $0.snapshotIdentifierEquals(identifier) }) { return (section, item) }
        }
        return nil
    }

    func remove(items identifiers: [NSObject]) {
        for identifier in identifiers {
            if let found = location(identifier) { items[found.section].remove(at: found.item) }
        }
    }
}

/// NSNotFound, as an index.
private let snapshotIdentifierNotFound = Int.max

@ObjCClass("NSDiffableDataSourceSnapshot")
open class NSDiffableDataSourceSnapshot: NSObject {
    private let snapshot = SnapshotState()

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("copyWithZone:")
    func copy(zone: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer {
        let copy = NSDiffableDataSourceSnapshot()
        copy.snapshot.copy(from: snapshot)
        return ObjCRuntime.retain(copy.objcObject)!
    }

    @ObjCMethod("_clearReloadedAndReconfiguredIdentifiers")
    func clearReloadedAndReconfiguredIdentifiers() {
        (snapshot.reloadedItems, snapshot.reconfiguredItems, snapshot.reloadedSections) = ([], [], [])
    }

    private func array(_ objects: [NSObject]) -> NSArray { Arrays.owned(objects.map(\.objcObject)) }

    // MARK: Reading

    @ObjCMethod("numberOfItems") func numberOfItems() -> Int { snapshot.items.reduce(0) { $0 + $1.count } }
    @ObjCMethod("numberOfSections") func numberOfSections() -> Int { snapshot.sections.count }
    @ObjCMethod("sectionIdentifiers") func sectionIdentifiers() -> NSObject { array(snapshot.sections) }
    @ObjCMethod("itemIdentifiers") func itemIdentifiers() -> NSObject { array(snapshot.items.flatMap { $0 }) }
    @ObjCMethod("reloadedItemIdentifiers") func reloadedItemIdentifiers() -> NSObject { array(snapshot.reloadedItems) }
    @ObjCMethod("reconfiguredItemIdentifiers") func reconfiguredItemIdentifiers() -> NSObject { array(snapshot.reconfiguredItems) }
    @ObjCMethod("reloadedSectionIdentifiers") func reloadedSectionIdentifiers() -> NSObject { array(snapshot.reloadedSections) }

    @ObjCMethod("numberOfItemsInSection:")
    func numberOfItems(inSection identifier: NSObject?) -> Int {
        snapshot.sectionIndex(identifier).map { snapshot.items[$0].count } ?? 0
    }

    @ObjCMethod("itemIdentifiersInSectionWithIdentifier:")
    func itemIdentifiers(inSection identifier: NSObject?) -> NSObject {
        array(snapshot.sectionIndex(identifier).map { snapshot.items[$0] } ?? [])
    }

    @ObjCMethod("sectionIdentifierForSectionContainingItemIdentifier:")
    func sectionIdentifier(containingItem identifier: NSObject?) -> NSObject? {
        snapshot.location(identifier).map { snapshot.sections[$0.section] }
    }

    @ObjCMethod("indexOfItemIdentifier:")
    func index(ofItem identifier: NSObject?) -> Int {
        guard let found = snapshot.location(identifier) else { return snapshotIdentifierNotFound }
        return snapshot.items[..<found.section].reduce(0) { $0 + $1.count } + found.item
    }

    @ObjCMethod("indexOfSectionIdentifier:")
    func index(ofSection identifier: NSObject?) -> Int { snapshot.sectionIndex(identifier) ?? snapshotIdentifierNotFound }

    // MARK: Items

    private func objects(_ array: NSObject?) -> [NSObject] { Arrays.elements(array?.objcObject).map(NSObject.init) }

    @ObjCMethod("appendItemsWithIdentifiers:")
    func appendItems(_ identifiers: NSObject?) {
        guard !snapshot.sections.isEmpty else { return }
        snapshot.items[snapshot.items.count - 1] += objects(identifiers)
    }

    @ObjCMethod("appendItemsWithIdentifiers:intoSectionWithIdentifier:")
    func appendItems(_ identifiers: NSObject?, intoSection section: NSObject?) {
        guard let index = snapshot.sectionIndex(section) else { return }
        snapshot.items[index] += objects(identifiers)
    }

    @ObjCMethod("insertItemsWithIdentifiers:beforeItemWithIdentifier:")
    func insertItems(_ identifiers: NSObject?, before item: NSObject?) {
        guard let found = snapshot.location(item) else { return }
        snapshot.items[found.section].insert(contentsOf: objects(identifiers), at: found.item)
    }

    @ObjCMethod("insertItemsWithIdentifiers:afterItemWithIdentifier:")
    func insertItems(_ identifiers: NSObject?, after item: NSObject?) {
        guard let found = snapshot.location(item) else { return }
        snapshot.items[found.section].insert(contentsOf: objects(identifiers), at: found.item + 1)
    }

    @ObjCMethod("deleteItemsWithIdentifiers:")
    func deleteItems(_ identifiers: NSObject?) { snapshot.remove(items: objects(identifiers)) }

    @ObjCMethod("deleteAllItems")
    func deleteAllItems() {
        snapshot.sections = []
        snapshot.items = []
    }

    @ObjCMethod("moveItemWithIdentifier:beforeItemWithIdentifier:")
    func moveItem(_ item: NSObject?, before other: NSObject?) {
        guard let item, snapshot.location(other) != nil else { return }
        snapshot.remove(items: [item])
        if let found = snapshot.location(other) { snapshot.items[found.section].insert(item, at: found.item) }
    }

    @ObjCMethod("moveItemWithIdentifier:afterItemWithIdentifier:")
    func moveItem(_ item: NSObject?, after other: NSObject?) {
        guard let item, snapshot.location(other) != nil else { return }
        snapshot.remove(items: [item])
        if let found = snapshot.location(other) { snapshot.items[found.section].insert(item, at: found.item + 1) }
    }

    @ObjCMethod("reloadItemsWithIdentifiers:")
    func reloadItems(_ identifiers: NSObject?) { snapshot.reloadedItems += objects(identifiers) }

    @ObjCMethod("reconfigureItemsWithIdentifiers:")
    func reconfigureItems(_ identifiers: NSObject?) { snapshot.reconfiguredItems += objects(identifiers) }

    // MARK: Sections

    @ObjCMethod("appendSectionsWithIdentifiers:")
    func appendSections(_ identifiers: NSObject?) {
        for section in objects(identifiers) where snapshot.sectionIndex(section) == nil {
            snapshot.sections.append(section)
            snapshot.items.append([])
        }
    }

    @ObjCMethod("insertSectionsWithIdentifiers:beforeSectionWithIdentifier:")
    func insertSections(_ identifiers: NSObject?, before section: NSObject?) {
        guard var index = snapshot.sectionIndex(section) else { return }
        for added in objects(identifiers) where snapshot.sectionIndex(added) == nil {
            snapshot.sections.insert(added, at: index)
            snapshot.items.insert([], at: index)
            index += 1
        }
    }

    @ObjCMethod("insertSectionsWithIdentifiers:afterSectionWithIdentifier:")
    func insertSections(_ identifiers: NSObject?, after section: NSObject?) {
        guard var index = snapshot.sectionIndex(section).map({ $0 + 1 }) else { return }
        for added in objects(identifiers) where snapshot.sectionIndex(added) == nil {
            snapshot.sections.insert(added, at: index)
            snapshot.items.insert([], at: index)
            index += 1
        }
    }

    @ObjCMethod("deleteSectionsWithIdentifiers:")
    func deleteSections(_ identifiers: NSObject?) {
        for section in objects(identifiers) {
            guard let index = snapshot.sectionIndex(section) else { continue }
            snapshot.sections.remove(at: index)
            snapshot.items.remove(at: index)
        }
    }

    @ObjCMethod("reloadSectionsWithIdentifiers:")
    func reloadSections(_ identifiers: NSObject?) { snapshot.reloadedSections += objects(identifiers) }
}

extension NSObject {
    @ObjCMethod("isEqual:") fileprivate func snapshotIdentifierEquals(_ other: NSObject?) -> Bool
}
