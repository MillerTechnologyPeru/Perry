import AppKitPrivate
import CPerryGeometry
import PerryObjCInterop

// Cocoa bindings' controllers: an object controller holds its content, an
// array controller its arranged objects (sorted by its sort descriptors and
// filtered by its predicate) and selection, and the user defaults
// controller the defaults, by key path "values.<key>". They keep these for
// the app's code; views bound to them in nibs read their values once.
// Print operations can render views to a PDF file.

@ObjCClass("NSController")
open class NSController: NSObject {
    var editing = false

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) { super.init() }

    @ObjCMethod("commitEditing") func commitEditing() -> Bool { true }
    @ObjCMethod("discardEditing") func discardEditing() {}
    @ObjCMethod("isEditing") func isEditing() -> Bool { editing }
    @ObjCMethod("objectDidBeginEditing:") func objectDidBeginEditing(_ editor: NSObject?) { editing = true }
    @ObjCMethod("objectDidEndEditing:") func objectDidEndEditing(_ editor: NSObject?) { editing = false }
}

@ObjCClass("NSObjectController")
open class NSObjectController: NSController {
    var content: NSObject?
    var objectClassName = "NSMutableDictionary"
    var editable = true
    var automaticallyPreparesContent = false
    var entityName: String?

    @ObjCMethod("init")
    public required init() { super.init() }

    @ObjCMethod("initWithContent:")
    public required init(content: NSObject?) {
        super.init()
        self.content = content
    }

    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) {
        super.init(coder: coder)
        guard let coder else { return }
        let decoded = Coder(coder: coder)
        objectClassName = decoded.string("NSObjectClassName") ?? objectClassName
        if decoded.has("NSEditable") { editable = decoded.bool("NSEditable") }
        automaticallyPreparesContent = decoded.bool("NSAutomaticallyPreparesContent")
        entityName = decoded.string("NSEntityName")
    }

    @ObjCMethod("content") func controllerContent() -> NSObject? { content }
    @ObjCMethod("setContent:") func setContent(_ value: NSObject?) { content = value }
    @ObjCMethod("setContentObject:")
    func setContentObject(_ value: NSObject?) { Send.void(objcObject, "setContent:", value?.objcObject) }
    @ObjCClassMethod("keyPathsForValuesAffectingSelection")
    static func selectionDependencies() -> NSObject? {
        Send.object(ObjCRuntime.classObject("NSSet"), "setWithObject:", "content".objCArgument()).map(NSObject.init)
    }

    @ObjCMethod("selection") func selection() -> NSObject? { content }
    @ObjCMethod("selectedObjects") func selectedObjects() -> NSObject { NSMutableArray.of(content.map { [$0] } ?? []) }
    @ObjCMethod("objectClass") func objectClass() -> ObjCClass? { Classes.named(objectClassName) }
    @ObjCMethod("setObjectClass:") func setObjectClass(_ cls: ObjCClass?) { if let cls, let name = NSObject(cls.pointer).describedByObject() { objectClassName = name } }
    @ObjCMethod("isEditable") func isEditable() -> Bool { editable }
    @ObjCMethod("setEditable:") func setEditable(_ value: Bool) { editable = value }
    @ObjCMethod("automaticallyPreparesContent") func controllerAutomaticallyPreparesContent() -> Bool { automaticallyPreparesContent }
    @ObjCMethod("setAutomaticallyPreparesContent:") func setAutomaticallyPreparesContent(_ value: Bool) { automaticallyPreparesContent = value }
    @ObjCMethod("entityName") func controllerEntityName() -> String? { entityName }
    @ObjCMethod("setEntityName:") func setEntityName(_ value: String?) { entityName = value }
    @ObjCMethod("managedObjectContext") func managedObjectContext() -> NSObject? { nil }
    @ObjCMethod("setManagedObjectContext:") func setManagedObjectContext(_ value: NSObject?) {}
    @ObjCMethod("newObject")
    func newObject() -> UnsafeMutableRawPointer? {
        guard let cls = Classes.named(objectClassName) else { return nil }
        return Send.object(Send.object(cls.pointer, "alloc"), "init")
    }
    @ObjCMethod("canAdd") func canAdd() -> Bool { editable }
    @ObjCMethod("canRemove") func canRemove() -> Bool { editable && content != nil }
    @ObjCMethod("add:")
    func add(_ sender: NSObject?) {
        if let made = newObject() { content = NSObject(objcObject: made, ownership: .adopt) }
    }
    @ObjCMethod("remove:") func remove(_ sender: NSObject?) { content = nil }
    @ObjCMethod("prepareContent") func prepareContent() {}
    @ObjCMethod("fetch:") func fetch(_ sender: NSObject?) {}
}

@ObjCClass("NSArrayController")
open class NSArrayController: NSObjectController {
    var arranged: [NSObject] = []
    /// The selected indexes and how they follow the arrangement, kept by
    /// AppKitPrivate's ArrangedSelection.
    var arrangedSelection = ArrangedSelection()
    /// The selected indexes, ascending.
    var selectionIndexes: [Int] { arrangedSelection.indexes }
    var sortDescriptors: NSObject?
    var filterPredicate: NSObject?
    var avoidsEmptySelection = true
    var preservesSelection = true
    var selectsInsertedObjects = true
    var clearsFilterPredicateOnInsertion = true
    var automaticallyRearrangesObjects = false

    @ObjCMethod("init")
    public required init() { super.init() }

    @ObjCMethod("initWithContent:")
    public required init(content: NSObject?) {
        super.init(content: content)
        arrange(avoidingEmpty: true)
    }

    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) {
        super.init(coder: coder)
        guard let coder else { return }
        let decoded = Coder(coder: coder)
        if decoded.has("NSAvoidsEmptySelection") { avoidsEmptySelection = decoded.bool("NSAvoidsEmptySelection") }
        if decoded.has("NSPreservesSelection") { preservesSelection = decoded.bool("NSPreservesSelection") }
        if decoded.has("NSSelectsInsertedObjects") { selectsInsertedObjects = decoded.bool("NSSelectsInsertedObjects") }
        if decoded.has("NSClearsFilterPredicateOnInsertion") { clearsFilterPredicateOnInsertion = decoded.bool("NSClearsFilterPredicateOnInsertion") }
        sortDescriptors = decoded.object("NSSortDescriptors")
    }

    var contentArray: [NSObject] {
        guard let content else { return [] }
        if let array = content.as(NSArray.self) { return array.elements }
        if content.responds(to: "allObjects"), let all = Send.object(content.objcObject, "allObjects") { return NSObject(all).as(NSArray.self)?.elements ?? [] }
        return [content]
    }

    @ObjCMethod("setContent:")
    override func setContent(_ value: NSObject?) {
        content = value
        arrange(avoidingEmpty: true)
    }

    @ObjCMethod("setContentArray:")
    func setContentArray(_ value: NSObject?) { Send.void(objcObject, "setContent:", value?.objcObject) }

    /// The content, filtered and sorted.
    @ObjCMethod("rearrangeObjects")
    func rearrangeObjects() { arrange(avoidingEmpty: false) }

    /// Objects filtered by the controller's predicate and sorted by its
    /// sort descriptors.
    private func filteredAndSorted(_ objects: [NSObject]) -> [NSObject] {
        var objects = NSMutableArray.of(objects)
        if let filterPredicate, let filtered = Send.object(objects.objcObject, "filteredArrayUsingPredicate:", filterPredicate.objcObject) {
            objects = NSObject(filtered).unsafeCast(to: NSMutableArray.self)
        }
        if let sortDescriptors, Send.integer(sortDescriptors.objcObject, "count") > 0,
           let sorted = Send.object(objects.objcObject, "sortedArrayUsingDescriptors:", sortDescriptors.objcObject) {
            objects = NSObject(sorted).unsafeCast(to: NSMutableArray.self)
        }
        return objects.elements
    }

    /// The content arranged again, the selection following its objects;
    /// new content (`avoidingEmpty`) also selects the first object when
    /// the controller avoids an empty selection.
    private func arrange(avoidingEmpty: Bool) {
        let objects = filteredAndSorted(contentArray)
        // Observers hear of the objects once the selection is theirs too.
        tell("willChangeValueForKey:", ["arrangedObjects"] + Self.selectionKeys)
        let old = arranged.map(\.objcObject)
        arranged = objects
        arrangedSelection.rearrange(from: old, to: arranged.map(\.objcObject), preserving: preservesSelection)
        if avoidingEmpty { arrangedSelection.avoidEmpty(count: arranged.count, avoiding: avoidsEmptySelection) }
        arrangedChanged()
        tell("didChangeValueForKey:", ["arrangedObjects"] + Self.selectionKeys)
    }

    /// The keys whose values follow the selection.
    static let selectionKeys = ["selectionIndexes", "selectionIndex", "selectedObjects", "selection", "canRemove", "canSelectNext", "canSelectPrevious"]

    private func tell(_ selector: String, _ keys: [String]) {
        for key in keys { Send.void(objcObject, selector, key.objCArgument()) }
    }

    /// Changes the selection, observers hearing of it.
    func changeSelection(_ change: (inout ArrangedSelection) -> Void) {
        var next = arrangedSelection
        change(&next)
        guard next != arrangedSelection else { return }
        tell("willChangeValueForKey:", Self.selectionKeys)
        arrangedSelection = next
        tell("didChangeValueForKey:", Self.selectionKeys)
    }

    @ObjCMethod("canRemove") override func canRemove() -> Bool { editable && !selectionIndexes.isEmpty }

    /// The arranged objects were just replaced, before observers hear of it.
    func arrangedChanged() {}

    /// Objects sorted by the controller's sort descriptors.
    func sorted(_ objects: [NSObject]) -> [NSObject] {
        guard let sortDescriptors, Send.integer(sortDescriptors.objcObject, "count") > 0,
              let sorted = Send.object(NSMutableArray.of(objects).objcObject, "sortedArrayUsingDescriptors:", sortDescriptors.objcObject) else { return objects }
        return NSObject(sorted).as(NSArray.self)?.elements ?? objects
    }

    @ObjCMethod("arrangedObjects") func arrangedObjects() -> NSObject { NSMutableArray.of(arranged) }
    @ObjCMethod("arrangeObjects:")
    func arrange(_ objects: NSObject?) -> NSObject { NSMutableArray.of(filteredAndSorted(objects?.as(NSArray.self)?.elements ?? [])) }
    @ObjCMethod("selection") override func selection() -> NSObject? { selectionIndexes.first.map { arranged[$0] } }
    @ObjCMethod("selectedObjects") override func selectedObjects() -> NSObject { NSMutableArray.of(selectionIndexes.map { arranged[$0] }) }
    @ObjCMethod("setSelectedObjects:")
    func setSelectedObjects(_ objects: NSObject?) -> Bool {
        let wanted = objects?.as(NSArray.self)?.elements.map(\.objcObject) ?? []
        let found = arranged.indices.filter { wanted.contains(arranged[$0].objcObject) }
        changeSelection { $0.select(found, count: arranged.count) }
        return true
    }
    @ObjCMethod("selectionIndex") func selectionIndex() -> Int { selectionIndexes.first ?? Int.max }
    @ObjCMethod("setSelectionIndex:")
    func setSelectionIndex(_ index: Int) -> Bool {
        changeSelection { $0.select(index >= 0 ? [index] : [], count: arranged.count) }
        return true
    }
    @ObjCMethod("selectionIndexes") func controllerSelectionIndexes() -> NSObject { IndexSets.make(selectionIndexes) }
    @ObjCMethod("setSelectionIndexes:")
    func setSelectionIndexes(_ indexes: NSObject?) -> Bool {
        let wanted = IndexSets.indexes(indexes)
        changeSelection { $0.select(wanted, count: arranged.count) }
        return true
    }
    @ObjCMethod("addSelectionIndexes:")
    func addSelectionIndexes(_ indexes: NSObject?) -> Bool {
        let more = IndexSets.indexes(indexes)
        changeSelection { $0.add(more, count: arranged.count) }
        return true
    }
    @ObjCMethod("removeSelectionIndexes:")
    func removeSelectionIndexes(_ indexes: NSObject?) -> Bool {
        let fewer = IndexSets.indexes(indexes)
        changeSelection { $0.remove(fewer) }
        return true
    }
    @ObjCMethod("selectNext:") func selectNext(_ sender: NSObject?) { changeSelection { $0.selectNext(count: arranged.count) } }
    @ObjCMethod("selectPrevious:") func selectPrevious(_ sender: NSObject?) { changeSelection { $0.selectPrevious(count: arranged.count) } }
    @ObjCMethod("canSelectNext") func canSelectNext() -> Bool { arrangedSelection.canSelectNext(count: arranged.count) }
    @ObjCMethod("canSelectPrevious") func canSelectPrevious() -> Bool { arrangedSelection.canSelectPrevious(count: arranged.count) }
    @ObjCMethod("sortDescriptors") func controllerSortDescriptors() -> NSObject { sortDescriptors ?? NSMutableArray.empty() }
    @ObjCMethod("setSortDescriptors:") func setSortDescriptors(_ value: NSObject?) { sortDescriptors = value; rearrangeObjects() }
    @ObjCMethod("filterPredicate") func controllerFilterPredicate() -> NSObject? { filterPredicate }
    @ObjCMethod("setFilterPredicate:") func setFilterPredicate(_ value: NSObject?) { filterPredicate = value; rearrangeObjects() }
    @ObjCMethod("avoidsEmptySelection") func controllerAvoidsEmptySelection() -> Bool { avoidsEmptySelection }
    @ObjCMethod("setAvoidsEmptySelection:") func setAvoidsEmptySelection(_ value: Bool) { avoidsEmptySelection = value }
    @ObjCMethod("preservesSelection") func controllerPreservesSelection() -> Bool { preservesSelection }
    @ObjCMethod("setPreservesSelection:") func setPreservesSelection(_ value: Bool) { preservesSelection = value }
    @ObjCMethod("selectsInsertedObjects") func controllerSelectsInsertedObjects() -> Bool { selectsInsertedObjects }
    @ObjCMethod("setSelectsInsertedObjects:") func setSelectsInsertedObjects(_ value: Bool) { selectsInsertedObjects = value }
    @ObjCMethod("clearsFilterPredicateOnInsertion") func controllerClearsFilterPredicateOnInsertion() -> Bool { clearsFilterPredicateOnInsertion }
    @ObjCMethod("setClearsFilterPredicateOnInsertion:") func setClearsFilterPredicateOnInsertion(_ value: Bool) { clearsFilterPredicateOnInsertion = value }
    @ObjCMethod("automaticallyRearrangesObjects") func controllerAutomaticallyRearrangesObjects() -> Bool { automaticallyRearrangesObjects }
    @ObjCMethod("setAutomaticallyRearrangesObjects:") func setAutomaticallyRearrangesObjects(_ value: Bool) { automaticallyRearrangesObjects = value }

    /// The content's array changes: objects added, inserted or removed. The
    /// selection keeps its objects; the removed ones leave it, and the
    /// inserted ones become it when the controller selects inserted objects.
    private func mutate(_ body: (NSMutableArray) -> Void) {
        let array = NSMutableArray.of(contentArray)
        body(array)
        content = array
        let objects = filteredAndSorted(contentArray)
        tell("willChangeValueForKey:", ["arrangedObjects"] + Self.selectionKeys)
        let old = arranged.map(\.objcObject)
        arranged = objects
        let now = arranged.map(\.objcObject)
        let before = Set(old), after = Set(now)
        let removed = old.indices.filter { !after.contains(old[$0]) }
        let inserted = now.indices.filter { !before.contains(now[$0]) }
        if !removed.isEmpty { arrangedSelection.remove(at: removed, count: old.count - removed.count, avoiding: avoidsEmptySelection) }
        if !inserted.isEmpty { arrangedSelection.insert(at: inserted, selectingInserted: selectsInsertedObjects) }
        arrangedChanged()
        tell("didChangeValueForKey:", ["arrangedObjects"] + Self.selectionKeys)
    }

    @ObjCMethod("addObject:")
    func addObject(_ object: NSObject?) {
        guard let object else { return }
        addObjects(NSMutableArray.of([object]))
    }
    @ObjCMethod("addObjects:")
    func addObjects(_ objects: NSObject?) {
        let added = objects?.as(NSArray.self)?.elements ?? []
        guard !added.isEmpty else { return }
        if clearsFilterPredicateOnInsertion { filterPredicate = nil }
        mutate { array in for object in added { array.add(object) } }
    }
    @ObjCMethod("insertObject:atArrangedObjectIndex:")
    func insert(_ object: NSObject?, atArrangedObjectIndex index: Int) {
        guard let object else { return }
        mutate { array in
            typealias F = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer, Int) -> Void
            unsafeBitCast(ObjCRuntime.msgSend, to: F.self)(array.objcObject, ObjCRuntime.selector("insertObject:atIndex:"), object.objcObject,
                                                           max(0, min(index, Int(array.count()))))
        }
    }
    @ObjCMethod("removeObject:")
    func removeObject(_ object: NSObject?) {
        guard let object else { return }
        mutate { Send.void($0.objcObject, "removeObject:", object.objcObject) }
    }
    @ObjCMethod("removeObjects:")
    func removeObjects(_ objects: NSObject?) {
        guard let objects else { return }
        mutate { Send.void($0.objcObject, "removeObjectsInArray:", objects.objcObject) }
    }
    @ObjCMethod("removeObjectAtArrangedObjectIndex:")
    func removeObject(atArrangedObjectIndex index: Int) {
        guard arranged.indices.contains(index) else { return }
        removeObject(arranged[index])
    }
    @ObjCMethod("remove:")
    override func remove(_ sender: NSObject?) {
        let selected = selectionIndexes.map { arranged[$0] }
        guard !selected.isEmpty else { return }
        removeObjects(NSMutableArray.of(selected))
    }
    @ObjCMethod("add:")
    override func add(_ sender: NSObject?) {
        if let made = newObject() { addObject(NSObject(objcObject: made, ownership: .adopt)) }
    }
    @ObjCMethod("canInsert") func canInsert() -> Bool { editable }
    @ObjCMethod("insert:") func insert(_ sender: NSObject?) { add(sender) }
}

/// A tree controller, kept as an array controller of the tree's top
/// level: its arranged objects are the content's objects, its selection
/// index paths one index each. Enough for nibs that bind a list to one
/// (Xcode's library chooser). The tree itself is in its nodes: one for
/// each top-level object, with a node for each of an object's children
/// (by the children key path, sorted as the top level is) unless the leaf
/// key path says it has none. An outline view bound to the controller
/// shows them.
@ObjCClass("NSTreeController")
open class NSTreeController: NSArrayController {
    var childrenKeyPath: String?
    var countKeyPath: String?
    var leafKeyPath: String?
    /// The nodes of the arranged objects, made again when they're arranged.
    var rootNodes: [NSTreeNode] = []

    override func arrangedChanged() {
        rootNodes = arranged.map { node(for: $0, depth: 0) }
    }

    /// The node of an object, and those of its children below it.
    private func node(for object: NSObject, depth: Int) -> NSTreeNode {
        let node = NSTreeNode(representedObject: object)
        guard depth < 64, !isLeaf(object), let childrenKeyPath, Self.has(object, childrenKeyPath),
              let children = object.sendValue(forKeyPath: childrenKeyPath)?.as(NSArray.self) else { return node }
        for (index, child) in sorted(children.elements).enumerated() {
            node.insert(self.node(for: child, depth: depth + 1), at: index)
        }
        return node
    }

    private func isLeaf(_ object: NSObject) -> Bool {
        guard let leafKeyPath, Self.has(object, leafKeyPath), let value = object.sendValue(forKeyPath: leafKeyPath) else { return false }
        return Send.bool(value.objcObject, "boolValue")
    }

    @ObjCMethod("init")
    public required init() { super.init() }

    @ObjCMethod("initWithContent:")
    public required init(content: NSObject?) { super.init(content: content) }

    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) {
        super.init(coder: coder)
        guard let coder else { return }
        let decoded = Coder(coder: coder)
        childrenKeyPath = decoded.string("NSTreeContentChildrenKey")
        countKeyPath = decoded.string("NSTreeContentCountKey")
        leafKeyPath = decoded.string("NSTreeContentLeafKey")
    }

    @ObjCMethod("childrenKeyPath") func treeChildrenKeyPath() -> String? { childrenKeyPath }
    @ObjCMethod("setChildrenKeyPath:") func setChildrenKeyPath(_ value: String?) { childrenKeyPath = value }
    @ObjCMethod("countKeyPath") func treeCountKeyPath() -> String? { countKeyPath }
    @ObjCMethod("setCountKeyPath:") func setCountKeyPath(_ value: String?) { countKeyPath = value }
    @ObjCMethod("leafKeyPath") func treeLeafKeyPath() -> String? { leafKeyPath }
    @ObjCMethod("setLeafKeyPath:") func setLeafKeyPath(_ value: String?) { leafKeyPath = value }

    override var contentArray: [NSObject] {
        guard let content, content.as(NSArray.self) == nil, let childrenKeyPath, Self.has(content, childrenKeyPath),
              let children = content.sendValue(forKeyPath: childrenKeyPath)?.as(NSArray.self) else {
            return super.contentArray
        }
        return children.elements
    }

    /// Whether the object has the key path's first key, by an accessor or an
    /// instance variable, where key-value coding looks for it; a dictionary
    /// has every key. A content object without it is a node of its own, as
    /// Sloth's controller is when its nib connects it before binding the
    /// content array.
    static func has(_ object: NSObject, _ keyPath: String) -> Bool {
        let key = String(keyPath.prefix { $0 != "." })
        return object.responds(to: key) || object.responds(to: "objectForKey:")
            || Outlets.hasInstanceVariable(object, key) || Outlets.hasInstanceVariable(object, "_" + key)
    }

    /// Each selected index as a one-index path.
    @ObjCMethod("selectionIndexPaths")
    func selectionIndexPaths() -> NSObject {
        guard let pathClass = Classes.named("NSIndexPath")?.pointer else { return NSMutableArray.of([]) }
        typealias Make = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UInt) -> UnsafeMutableRawPointer?
        let make = unsafeBitCast(ObjCRuntime.msgSend, to: Make.self)
        return NSMutableArray.of(selectionIndexes.compactMap { index in
            make(pathClass, ObjCRuntime.selector("indexPathWithIndex:"), UInt(index)).map(NSObject.init)
        })
    }

    @ObjCMethod("setSelectionIndexPaths:")
    func setSelectionIndexPaths(_ paths: NSObject?) -> Bool {
        typealias Position = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UInt) -> UInt
        let position = unsafeBitCast(ObjCRuntime.msgSend, to: Position.self)
        let indexes = (paths?.as(NSArray.self)?.elements ?? []).map { Int(position($0.objcObject, ObjCRuntime.selector("indexAtPosition:"), 0)) }
        Send.void(objcObject, "setSelectionIndexes:", IndexSets.make(indexes).objcObject)
        return true
    }

    @ObjCMethod("selectionIndexPath")
    func selectionIndexPath() -> NSObject? { (selectionIndexPaths().as(NSArray.self)?.elements ?? []).first }

    @ObjCMethod("setSelectionIndexPath:")
    func setSelectionIndexPath(_ path: NSObject?) -> Bool { setSelectionIndexPaths(path.map { NSMutableArray.of([$0]) }) }

    @ObjCMethod("selectedNodes") func selectedNodes() -> NSObject { selectedObjects() }
}

/// The controller's values use initial values only for keys absent from the
/// underlying defaults. Writes go through to the defaults.
@ObjCClass("_PerryUserDefaultsValues")
final class _PerryUserDefaultsValues: NSObject {
    weak var controller: NSUserDefaultsController?

    @ObjCMethod("init")
    required override init() { super.init() }

    @ObjCMethod("valueForKey:")
    func value(forKey key: String) -> NSObject? {
        guard let controller else { return nil }
        return Send.object(controller.defaults?.objcObject, "objectForKey:", key.objCArgument()).map(NSObject.init)
            ?? controller.initialValues?.as(NSDictionary.self)?.object(forKey: key)
    }

    @ObjCMethod("setValue:forKey:")
    func setValue(_ value: NSObject?, forKey key: String) {
        guard let defaults = controller?.defaults else { return }
        // A view bound both ways sets the value it was just given. With
        // no change there's nothing to tell observers, and telling them
        // would bring the same value back here without end.
        let current = self.value(forKey: key)
        if current?.objcObject == value?.objcObject { return }
        if let current, let value, Send.bool(current.objcObject, "isEqual:", value.objcObject) { return }
        let argument = key.objCArgument()
        Send.void(objcObject, "willChangeValueForKey:", argument)
        defaults.sendSetValue(value, forKey: key)
        Send.void(objcObject, "didChangeValueForKey:", argument)
    }
}

/// The shared user defaults controller.
@ObjCClass("NSUserDefaultsController")
open class NSUserDefaultsController: NSController {
    nonisolated(unsafe) static var shared: NSUserDefaultsController?
    var initialValues: NSObject?
    var appliesImmediately = true
    private lazy var valuesProxy: _PerryUserDefaultsValues = {
        let proxy = _PerryUserDefaultsValues()
        proxy.controller = self
        return proxy
    }()

    @ObjCClassMethod("sharedUserDefaultsController")
    static func sharedUserDefaultsController() -> NSUserDefaultsController {
        if let shared { return shared }
        let controller = NSUserDefaultsController()
        shared = controller
        return controller
    }

    var defaults: NSObject? { Send.object(Classes.named("NSUserDefaults")?.pointer, "standardUserDefaults").map(NSObject.init) }

    @ObjCMethod("defaults") func controllerDefaults() -> NSObject? { defaults }
    @ObjCMethod("values") func values() -> NSObject { valuesProxy }
    @ObjCMethod("initialValues") func controllerInitialValues() -> NSObject? { initialValues }
    @ObjCMethod("setInitialValues:") func setInitialValues(_ value: NSObject?) { initialValues = value }
    @ObjCMethod("appliesImmediately") func controllerAppliesImmediately() -> Bool { appliesImmediately }
    @ObjCMethod("setAppliesImmediately:") func setAppliesImmediately(_ value: Bool) { appliesImmediately = value }
    @ObjCMethod("hasUnappliedChanges") func hasUnappliedChanges() -> Bool { false }
    @ObjCMethod("save:") func save(_ sender: NSObject?) { _ = defaults.map { Send.bool($0.objcObject, "synchronize") } }
    @ObjCMethod("revert:") func revert(_ sender: NSObject?) {}
    @ObjCMethod("revertToInitialValues:") func revertToInitialValues(_ sender: NSObject?) {}
}

// MARK: - Printing

@ObjCClass("NSPrintInfo")
open class NSPrintInfo: NSObject {
    nonisolated(unsafe) static var shared: NSPrintInfo?
    private var attributes = NSMutableDictionary.empty()

    @ObjCMethod("initWithDictionary:")
    public required init(dictionary: NSObject?) {
        super.init()
        setAttributes(dictionary)
    }

    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) {
        super.init()
        let decoded = coder.map(Coder.init)
        let dictionary = coder?.sendAllowsKeyedCoding() == true
            ? decoded?.object("NSAttributes") : decoded?.nextObject()
        setAttributes(dictionary)
    }

    private func setAttributes(_ dictionary: NSObject?) {
        if let copied = Send.object(dictionary?.objcObject, "mutableCopy") {
            attributes = NSMutableDictionary(objcObject: copied, ownership: .adopt)
        }
    }

    @ObjCMethod("encodeWithCoder:")
    func encodePrintInfo(with coder: NSObject?) {
        guard let coder else { return }
        let encoder = Encoder(coder: coder)
        if encoder.isKeyed { encoder.object(attributes, "NSAttributes") }
        else { encoder.nextObject(attributes) }
    }

    private func number(_ key: String, default fallback: Double) -> Double {
        guard let object = attributes.object(forKey: key) else { return fallback }
        return Send.double(object.objcObject, "doubleValue")
    }

    private func setNumber(_ key: String, _ value: Double) {
        attributes.set(NSNumber.make(double: value), forKey: key)
    }

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCClassMethod("sharedPrintInfo")
    static func sharedPrintInfo() -> NSPrintInfo {
        if let shared { return shared }
        let info = NSPrintInfo()
        shared = info
        return info
    }
    @ObjCClassMethod("setSharedPrintInfo:") static func setSharedPrintInfo(_ info: NSPrintInfo?) { shared = info }

    @ObjCMethod("paperSize")
    func infoPaperSize() -> CGSize {
        guard let value = attributes.object(forKey: "NSPaperSize") else { return CGSize(width: 612, height: 792) }
        return Send.size(value.objcObject, "sizeValue")
    }
    @ObjCMethod("setPaperSize:") func setPaperSize(_ value: CGSize) {
        attributes.set(NSValue.boxing(value), forKey: "NSPaperSize")
    }
    @ObjCMethod("imageablePageBounds")
    func imageablePageBounds() -> CGRect {
        let size = infoPaperSize()
        return CGRect(x: 18, y: 18, width: size.width - 36, height: size.height - 36)
    }
    @ObjCMethod("topMargin") func topMargin() -> CGFloat { CGFloat(number("NSTopMargin", default: 72)) }
    @ObjCMethod("setTopMargin:") func setTopMargin(_ value: CGFloat) { setNumber("NSTopMargin", Double(value)) }
    @ObjCMethod("bottomMargin") func bottomMargin() -> CGFloat { CGFloat(number("NSBottomMargin", default: 72)) }
    @ObjCMethod("setBottomMargin:") func setBottomMargin(_ value: CGFloat) { setNumber("NSBottomMargin", Double(value)) }
    @ObjCMethod("leftMargin") func leftMargin() -> CGFloat { CGFloat(number("NSLeftMargin", default: 72)) }
    @ObjCMethod("setLeftMargin:") func setLeftMargin(_ value: CGFloat) { setNumber("NSLeftMargin", Double(value)) }
    @ObjCMethod("rightMargin") func rightMargin() -> CGFloat { CGFloat(number("NSRightMargin", default: 72)) }
    @ObjCMethod("setRightMargin:") func setRightMargin(_ value: CGFloat) { setNumber("NSRightMargin", Double(value)) }
    @ObjCMethod("orientation") func infoOrientation() -> Int { Send.integer(attributes.object(forKey: "NSOrientation")?.objcObject, "integerValue") }
    @ObjCMethod("setOrientation:") func setOrientation(_ value: Int) { setNumber("NSOrientation", Double(value)) }
    @ObjCMethod("horizontalPagination") func infoHorizontalPagination() -> Int {
        Send.integer(attributes.object(forKey: "NSHorizontalPagination")?.objcObject, "integerValue")
    }
    @ObjCMethod("setHorizontalPagination:") func setHorizontalPagination(_ value: Int) { setNumber("NSHorizontalPagination", Double(value)) }
    @ObjCMethod("verticalPagination") func infoVerticalPagination() -> Int {
        Send.integer(attributes.object(forKey: "NSVerticalPagination")?.objcObject, "integerValue")
    }
    @ObjCMethod("setVerticalPagination:") func setVerticalPagination(_ value: Int) { setNumber("NSVerticalPagination", Double(value)) }
    @ObjCMethod("isHorizontallyCentered") func isHorizontallyCentered() -> Bool { number("NSHorizontallyCentered", default: 1) != 0 }
    @ObjCMethod("setHorizontallyCentered:") func setHorizontallyCentered(_ value: Bool) {
        attributes.set(NSNumber.make(bool: value), forKey: "NSHorizontallyCentered")
    }
    @ObjCMethod("isVerticallyCentered") func isVerticallyCentered() -> Bool { number("NSVerticallyCentered", default: 1) != 0 }
    @ObjCMethod("setVerticallyCentered:") func setVerticallyCentered(_ value: Bool) {
        attributes.set(NSNumber.make(bool: value), forKey: "NSVerticallyCentered")
    }
    @ObjCMethod("dictionary") func dictionary() -> NSObject { attributes }
    @ObjCMethod("copyWithZone:") func copy(zone: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer { ObjCRuntime.retain(objcObject)! }

    // MARK: The Printing Manager's objects

    /// The print info's PMPrintSession, PMPageFormat and PMPrintSettings:
    /// the CoreGraphics provider's (ApplicationServices' PrintCore here),
    /// made the first time each is asked for and kept, as AppKit's are.
    var printingObjects: [String: NSObject] = [:]

    private func printingObject(_ className: String) -> NSObject? {
        if let made = printingObjects[className] { return made }
        guard CG.ready, let made = Classes.named(className)?.object.newInstance() else { return nil }
        printingObjects[className] = made
        return made
    }

    @ObjCMethod("PMPrintSession") func pmPrintSession() -> UnsafeMutableRawPointer? { printingObject("PMPrintSession")?.objcObject }
    @ObjCMethod("PMPrintSettings") func pmPrintSettings() -> UnsafeMutableRawPointer? { printingObject("PMPrintSettings")?.objcObject }

    /// The page format, given the paper as it is now.
    @ObjCMethod("PMPageFormat")
    func pmPageFormat() -> UnsafeMutableRawPointer? {
        guard let format = printingObject("PMPageFormat") else { return nil }
        typealias SetPaper = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, Double, Double, Double, Double, Double, Double) -> Void
        let bounds = imageablePageBounds()
        let size = infoPaperSize()
        unsafeBitCast(ObjCRuntime.msgSend, to: SetPaper.self)(
            format.objcObject, ObjCRuntime.selector("_perrySetPaperWidth:height:imageableX:imageableY:imageableWidth:imageableHeight:"),
            Double(size.width), Double(size.height), Double(bounds.origin.x), Double(bounds.origin.y),
            Double(bounds.size.width), Double(bounds.size.height))
        return format.objcObject
    }

    /// Nothing in them changes here.
    @ObjCMethod("updateFromPMPageFormat") func updateFromPMPageFormat() {}
    @ObjCMethod("updateFromPMPrintSettings") func updateFromPMPrintSettings() {}
}

/// An operation that renders a view to a PDF for the save disposition.
@ObjCClass("NSPrintOperation")
open class NSPrintOperation: NSObject {
    nonisolated(unsafe) private static var active: NSPrintOperation?
    private var page = 0
    var view: NSView?
    var printInfo: NSPrintInfo = NSPrintInfo.sharedPrintInfo()
    var showsPrintPanel = true
    var showsProgressPanel = true
    var jobTitle: String?

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCClassMethod("printOperationWithView:")
    static func printOperation(view: NSView?) -> NSPrintOperation {
        let operation = NSPrintOperation()
        operation.view = view
        return operation
    }

    @ObjCClassMethod("printOperationWithView:printInfo:")
    static func printOperation(view: NSView?, printInfo: NSPrintInfo?) -> NSPrintOperation {
        let operation = printOperation(view: view)
        if let printInfo { operation.printInfo = printInfo }
        return operation
    }

    @ObjCMethod("view") func operationView() -> NSView? { view }
    @ObjCMethod("printInfo") func operationPrintInfo() -> NSPrintInfo { printInfo }
    @ObjCMethod("setPrintInfo:") func setPrintInfo(_ value: NSPrintInfo?) { if let value { printInfo = value } }
    @ObjCMethod("showsPrintPanel") func operationShowsPrintPanel() -> Bool { showsPrintPanel }
    @ObjCMethod("setShowsPrintPanel:") func setShowsPrintPanel(_ value: Bool) { showsPrintPanel = value }
    @ObjCMethod("showsProgressPanel") func operationShowsProgressPanel() -> Bool { showsProgressPanel }
    @ObjCMethod("setShowsProgressPanel:") func setShowsProgressPanel(_ value: Bool) { showsProgressPanel = value }
    @ObjCMethod("jobTitle") func operationJobTitle() -> String? { jobTitle }
    @ObjCMethod("setJobTitle:") func setJobTitle(_ value: String?) { jobTitle = value }
    @ObjCMethod("printPanel") func printPanel() -> NSObject? { nil }
    @ObjCClassMethod("currentOperation")
    static func currentOperation() -> NSPrintOperation? { active }

    @ObjCMethod("currentPage") func currentPage() -> Int { page }

    @ObjCMethod("runOperation")
    func runOperation() -> Bool {
        let attributes = printInfo.dictionary().unsafeCast(to: NSMutableDictionary.self)
        guard let disposition = attributes.object(forKey: DocumentConstants.NSPrintJobDisposition),
              String(objCArgument: disposition.objcObject) == DocumentConstants.NSPrintSaveJob else {
            appKitWarning("NSPrintOperation: no printer here; nothing printed")
            return false
        }
        let url: DocumentURL?
        if let savingURL = attributes.object(forKey: DocumentConstants.NSPrintJobSavingURL) {
            url = savingURL.as(DocumentURL.self)
        } else if let path = attributes.object(forKey: DocumentConstants.NSPrintSavePath) {
            url = DocumentURL.make(path: String(objCArgument: path.objcObject))
        } else {
            url = nil
        }
        guard let view, let url else { return false }
        return printPDF(view, to: url)
    }

    private func printPDF(_ view: NSView, to url: DocumentURL) -> Bool {
        typealias Create = @convention(c) (CGRef, UnsafePointer<CGRect>, CGRef?) -> CGRef?
        typealias Begin = @convention(c) (CGRef, UnsafePointer<CGRect>?) -> Void
        typealias End = @convention(c) (CGRef) -> Void
        let framework = "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics"
        guard CG.ready,
              let create = Symbols.symbol(framework, "_CGPDFContextCreateWithURL"),
              let begin = Symbols.symbol(framework, "_CGContextBeginPage"),
              let end = Symbols.symbol(framework, "_CGContextEndPage"),
              let close = Symbols.symbol(framework, "_CGPDFContextClose") else { return false }
        let paper = printInfo.infoPaperSize()
        guard paper.width.isFinite, paper.height.isFinite, paper.width > 0, paper.height > 0 else { return false }
        var mediaBox = CGRect(origin: .zero, size: paper)
        let previous = Self.active
        Self.active = self
        defer {
            page = 0
            Self.active = previous
        }

        let pages = pageRects(for: view)
        guard !pages.isEmpty,
              let context = unsafeBitCast(create, to: Create.self)(url.objcObject, &mediaBox, nil) else { return false }
        let beginPage = unsafeBitCast(begin, to: Begin.self)
        let endPage = unsafeBitCast(end, to: End.self)
        for (number, rect) in pages {
            page = number
            beginPage(context, nil)
            draw(view, rect: rect, on: paper, in: context)
            endPage(context)
        }
        unsafeBitCast(close, to: End.self)(context)
        CG.release(context)
        guard let path = url.path(), let data = DocumentData.contents(ofFile: path) else { return false }
        return Send.integer(data.objcObject, "length") > 0
    }

    private func pageRects(for view: NSView) -> [(Int, CGRect)] {
        guard Send.responds(view.objcObject, "knowsPageRange:"),
              Send.responds(view.objcObject, "rectForPage:") else { return [(1, view.bounds)] }
        typealias PageRange = @convention(c) (CGRef, UnsafeRawPointer, UnsafeMutablePointer<NSRange>) -> Bool
        typealias PageRect = @convention(c) (CGRef, UnsafeRawPointer, Int) -> CGRect
        var range = NSRange(location: 0, length: 0)
        guard unsafeBitCast(ObjCRuntime.msgSend, to: PageRange.self)(
            view.objcObject, ObjCRuntime.selector("knowsPageRange:"), &range
        ) else { return [(1, view.bounds)] }
        let (end, overflow) = range.location.addingReportingOverflow(range.length)
        guard range.location > 0, range.length > 0, !overflow, end <= UInt(Int.max) else { return [] }
        let rectForPage = unsafeBitCast(ObjCRuntime.msgSend(returning: CGRect.self), to: PageRect.self)
        let selector = ObjCRuntime.selector("rectForPage:")
        return (Int(range.location)..<Int(end)).map { ($0, rectForPage(view.objcObject, selector, $0)) }
    }

    private func draw(_ view: NSView, rect: CGRect, on paper: CGSize, in context: CGRef) {
        guard rect.width.isFinite, rect.height.isFinite, rect.width > 0, rect.height > 0 else { return }
        let flipped = view.flipped
        let scale = min(paper.width / rect.width, paper.height / rect.height)
        NSGraphicsContext.with(context, flipped: flipped) {
            CG.translateCTM(context, (paper.width - rect.width * scale) / 2,
                            (paper.height - rect.height * scale) / 2)
            CG.scaleCTM(context, scale, scale)
            if flipped {
                CG.translateCTM(context, 0, rect.height)
                CG.scaleCTM(context, 1, -1)
            }
            CG.translateCTM(context, -rect.minX, -rect.minY)
            CG.clipToRect(context, rect)
            Send.void(view.objcObject, "viewWillDraw")
            let previous = NSView.focused
            NSView.focused = view.objcObject
            defer { NSView.focused = previous }
            typealias Draw = @convention(c) (CGRef, UnsafeRawPointer, CGRect) -> Void
            unsafeBitCast(ObjCRuntime.msgSend, to: Draw.self)(view.objcObject, ObjCRuntime.selector("drawRect:"), rect)
        }
    }
    @ObjCMethod("runOperationModalForWindow:delegate:didRunSelector:contextInfo:")
    func runOperationModal(for window: NSObject?, delegate: NSObject?, didRunSelector: ObjCSelector?, contextInfo: UnsafeMutableRawPointer?) {
        _ = runOperation()
    }
}

@ObjCClass("NSTreeNode")
open class NSTreeNode: NSObject {
    private var represented: NSObject?
    private weak var parent: NSTreeNode?
    private var children: [NSTreeNode] = []

    @ObjCClassMethod("treeNodeWithRepresentedObject:")
    static func node(_ cls: ObjCClass, object: NSObject?) -> NSObject? {
        let allocated = Send.object(cls.pointer, "alloc")
        return Send.object(allocated, "initWithRepresentedObject:", object?.objcObject)
            .map { NSObject(objcObject: $0, ownership: .adopt) }
    }

    @ObjCMethod("initWithRepresentedObject:")
    public required init(representedObject object: NSObject?) {
        represented = object
        super.init()
    }

    /// Keys a node doesn't have are its represented object's, so a cell
    /// view whose object value is the node can bind to the object's keys
    /// (Sloth's cells bind objectValue.displayname).
    @ObjCMethod("valueForUndefinedKey:")
    func valueForUndefinedKey(_ key: NSObject?) -> NSObject? {
        guard let represented, let key else { return nil }
        return Send.object(represented.objcObject, "valueForKey:", key.objcObject).map(NSObject.init)
    }

    @ObjCMethod("representedObject") func representedObject() -> NSObject? { represented }
    @ObjCMethod("setRepresentedObject:") func setRepresentedObject(_ object: NSObject?) { represented = object }
    @ObjCMethod("parentNode") func parentNode() -> NSTreeNode? { parent }
    @ObjCMethod("isLeaf") func isLeaf() -> Bool { children.isEmpty }
    @ObjCMethod("childNodes") func childNodes() -> NSObject { NSMutableArray.of(children) }

    // Route edits through indexed accessors to keep the parent links in sync.
    @ObjCMethod("mutableChildNodes")
    func mutableChildNodes() -> NSObject? {
        Send.object(objcObject, "mutableArrayValueForKey:", "childNodes".objCArgument()).map(NSObject.init)
    }

    @ObjCMethod("sortWithSortDescriptors:recursively:")
    func sort(with descriptors: NSObject?, recursively: Bool) {
        guard let descriptors, Send.integer(descriptors.objcObject, "count") > 0 else { return }
        if children.count > 1,
           let sorted = Send.object(NSMutableArray.of(children).objcObject, "sortedArrayUsingDescriptors:", descriptors.objcObject),
           let nodes = NSObject(sorted).as(NSArray.self)?.elements {
            children = nodes.compactMap { $0.as(NSTreeNode.self) }
        }
        if recursively {
            for child in children { child.sort(with: descriptors, recursively: true) }
        }
    }

    @ObjCMethod("countOfChildNodes") func countOfChildNodes() -> Int { children.count }
    @ObjCMethod("objectInChildNodesAtIndex:")
    func child(at index: Int) -> NSTreeNode? { children.indices.contains(index) ? children[index] : nil }

    @ObjCMethod("insertObject:inChildNodesAtIndex:")
    func insert(_ node: NSTreeNode?, at index: Int) {
        guard let node, (0...children.count).contains(index) else { return }
        children.insert(node, at: index)
        node.parent = self
    }

    @ObjCMethod("removeObjectFromChildNodesAtIndex:")
    func remove(at index: Int) {
        guard children.indices.contains(index) else { return }
        children.remove(at: index).parent = nil
    }

    @ObjCMethod("replaceObjectInChildNodesAtIndex:withObject:")
    func replace(at index: Int, with node: NSTreeNode?) {
        guard let node, children.indices.contains(index) else { return }
        remove(at: index)
        insert(node, at: index)
    }
}
