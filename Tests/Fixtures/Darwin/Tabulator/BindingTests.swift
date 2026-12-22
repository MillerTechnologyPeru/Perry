import AppKit
import Foundation

// Bindings and the controllers they bind to. Values marked QUIRK were read
// from the system's AppKit (macOS 27.0.1) through its public API.

/// A model object with observable keys.
final class BoundItem: NSObject {
    @objc dynamic var name: String
    @objc dynamic var n: Int
    @objc dynamic var on = true
    @objc dynamic var index = 1
    @objc dynamic var kids: NSMutableArray = []

    init(_ name: String, _ n: Int = 0, kids: [BoundItem] = []) {
        self.name = name
        self.n = n
        self.kids = NSMutableArray(array: kids)
    }

    override var description: String { name }
}

/// An object with a plain key to bind.
final class BoundBox: NSObject {
    @objc dynamic var v = 0
}

/// An editor that counts what its controller asks of it.
final class CountingEditor: NSObject, NSEditor {
    var commits = 0, discards = 0
    var accepts = true
    func discardEditing() { discards += 1 }
    func commitEditing() -> Bool { commits += 1; return accepts }
    func commitEditing(withDelegate delegate: Any?, didCommit didCommitSelector: Selector?, contextInfo: UnsafeMutableRawPointer?) {}
    func commitEditingWithoutPresentingError() throws {}
}

private func makeField(_ text: String) -> NSTextField {
    let field = NSTextField()
    field.stringValue = text
    return field
}

private func spin() { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }

private func names(_ objects: Any?) -> [String] {
    ((objects as? [Any]) ?? []).map { String(describing: $0) }
}

private func selection(_ controller: NSArrayController) -> [Int] { Array(controller.selectionIndexes) }

func runBindingTests() {
    _ = NSApplication.shared
    runArrayControllerTests()
    runObjectControllerTests()
    runValueBindingTests()
    runTreeControllerTests()
    runDefaultsControllerTests()
}

private func runArrayControllerTests() {
    let controller = NSArrayController()
    check(controller.avoidsEmptySelection && controller.preservesSelection && controller.selectsInsertedObjects, "QUIRK: selection settings start on")
    check(!controller.automaticallyRearrangesObjects && controller.clearsFilterPredicateOnInsertion, "QUIRK: no automatic arranging; adding clears the filter")
    check(names(controller.content).isEmpty && controller.content != nil, "QUIRK: no content reads as an empty array")
    check(names(controller.arrangedObjects).isEmpty && controller.selectionIndex == UInt(NSNotFound), "nothing arranged or selected")
    check(controller.objectClass == NSMutableDictionary.self, "new objects are mutable dictionaries")
    check(controller.canAdd && !controller.canRemove && controller.canInsert, "an empty controller can add, not remove")
    check(!controller.canSelectNext && !controller.canSelectPrevious, "no objects, no moving")

    let a = BoundItem("a", 3), b = BoundItem("b", 1), c = BoundItem("c", 2)
    controller.content = NSMutableArray(array: [a, b, c])
    check(names(controller.arrangedObjects) == ["a", "b", "c"] && selection(controller) == [0], "content is arranged and its first object selected")
    controller.sortDescriptors = [NSSortDescriptor(key: "n", ascending: true)]
    check(names(controller.arrangedObjects) == ["b", "c", "a"] && selection(controller) == [2], "sorting keeps the selected object")
    check(((controller.selection as AnyObject).value(forKey: "name") as? String) == "a", "the selection reads the selected object")
    controller.filterPredicate = NSPredicate(format: "n > 1")
    check(names(controller.arrangedObjects) == ["c", "a"] && selection(controller) == [1], "filtering keeps the selected object")

    let d = BoundItem("d", 0)
    controller.addObject(d)
    check(controller.filterPredicate == nil, "adding clears the filter")
    check(names(controller.arrangedObjects) == ["b", "c", "a", "d"], "QUIRK: an added object goes at the end, unsorted: \(names(controller.arrangedObjects))")
    check(selection(controller) == [3] && names(controller.content) == ["a", "b", "c", "d"], "the added object is selected and appended to the content: \(selection(controller)) \(names(controller.content))")
    controller.remove(atArrangedObjectIndex: 0)
    check(names(controller.arrangedObjects) == ["c", "a", "d"] && selection(controller) == [2], "removing keeps the selected object")
    check(names(controller.content) == ["a", "c", "d"], "the removed object leaves the content")
    controller.insert(BoundItem("e", 9), atArrangedObjectIndex: 1)
    check(names(controller.arrangedObjects) == ["c", "e", "a", "d"] && selection(controller) == [1], "QUIRK: inserting puts the object at the arranged index and selects it")
    check(names(controller.content) == ["a", "c", "d", "e"], "QUIRK: an inserted object is appended to the content")

    check(controller.setSelectionIndex(10) && selection(controller).isEmpty, "an index past the end selects nothing, even avoiding empty selections")
    check(controller.canSelectNext && controller.canSelectPrevious, "QUIRK: with nothing selected the selection can move either way")
    _ = controller.setSelectionIndexes(IndexSet([0, 2]))
    check(names(controller.selectedObjects) == ["c", "a"], "the selected objects in arranged order")
    check(controller.canSelectNext && !controller.canSelectPrevious, "QUIRK: moving on looks at the last selected index, moving back at the first")
    check(names(controller.arrange([BoundItem("z", 5), BoundItem("y", 4)])) == ["y", "z"], "arranging other objects sorts them")

    // Actions wait for the run loop.
    let count = (controller.arrangedObjects as? [Any])?.count ?? 0
    controller.add(nil)
    check((controller.arrangedObjects as? [Any])?.count == count, "QUIRK: -add: does not add at once")
    spin()
    check((controller.arrangedObjects as? [Any])?.count == count + 1 && (controller.arrangedObjects as? [Any])?.last is NSMutableDictionary,
          "QUIRK: -add: adds a new dictionary on the next pass of the run loop")
    controller.add(contentsOf: [BoundItem("p"), BoundItem("q")])
    check(controller.selectionIndexes.count == 2, "QUIRK: adding several selects them all")

    let moving = NSArrayController(content: NSMutableArray(array: [a, b, c]))
    _ = moving.setSelectionIndex(1)
    moving.selectNext(nil)
    check(selection(moving) == [1], "QUIRK: -selectNext: waits for the run loop")
    spin()
    check(selection(moving) == [2], "the selection moved on")
    _ = moving.setSelectionIndexes(IndexSet([0, 1]))
    moving.selectNext(nil)
    spin()
    check(selection(moving) == [1, 2], "QUIRK: the whole selection moves on")
    _ = moving.setSelectionIndexes(IndexSet())
    moving.selectPrevious(nil)
    spin()
    check(selection(moving) == [2], "QUIRK: moving back from no selection selects the last object")

    let initial = NSArrayController(content: NSMutableArray(array: [a, b]))
    check(names(initial.arrangedObjects) == ["a", "b"] && selection(initial) == [0], "a controller made with content selects its first object")
    let quiet = NSArrayController()
    quiet.selectsInsertedObjects = false
    quiet.content = NSMutableArray()
    quiet.addObject(a)
    check(selection(quiet).isEmpty, "QUIRK: adding without selecting inserted objects leaves the selection empty")
    let unkept = NSArrayController()
    unkept.preservesSelection = false
    unkept.content = NSMutableArray(array: [a, b, c])
    _ = unkept.setSelectionIndex(2)
    unkept.sortDescriptors = [NSSortDescriptor(key: "n", ascending: true)]
    check(selection(unkept).isEmpty, "QUIRK: without preserving, arranging clears the selection")
    unkept.content = NSMutableArray(array: [c, a])
    check(selection(unkept) == [0], "new content selects its first object")
    let kept = NSArrayController(content: NSMutableArray(array: [a, b, c]))
    _ = kept.setSelectionIndexes(IndexSet())
    kept.rearrangeObjects()
    check(selection(kept).isEmpty, "QUIRK: arranging again leaves an empty selection empty")

    for (selected, expected) in [(0, [0]), (2, [1])] {
        let removing = NSArrayController(content: NSMutableArray(array: [a, b, c]))
        _ = removing.setSelectionIndex(selected)
        removing.remove(nil)
        check(selection(removing) == expected, "QUIRK: removing the selected object at \(selected) selects \(expected)")
    }
    let removingAll = NSArrayController(content: NSMutableArray(array: [a, b, c]))
    removingAll.avoidsEmptySelection = false
    _ = removingAll.setSelectionIndex(1)
    removingAll.remove(atArrangedObjectIndex: 1)
    check(selection(removingAll).isEmpty, "without avoiding empty selections, removing the selection empties it")

    let automatic = NSArrayController(content: NSMutableArray(array: [a, b, c]))
    check(automatic.automaticRearrangementKeyPaths == nil, "no keys while arranging is not automatic")
    automatic.automaticallyRearrangesObjects = true
    automatic.sortDescriptors = [NSSortDescriptor(key: "n", ascending: true)]
    check(automatic.automaticRearrangementKeyPaths == ["n"], "QUIRK: the sort keys are watched")
    b.n = 10
    check(names(automatic.arrangedObjects) == ["c", "a", "b"], "a changed sort key arranges the objects again")
    b.n = 1
}

private func runObjectControllerTests() {
    let a = BoundItem("a"), b = BoundItem("b")
    let controller = NSObjectController()
    check(controller.content == nil && controller.selectedObjects.isEmpty, "an object controller starts empty")
    check(controller.canAdd && !controller.canRemove, "it can add, not remove")
    controller.content = a
    check(names(controller.selectedObjects) == ["a"] && controller.canRemove, "the content is the selection")
    check(((controller.selection as AnyObject).value(forKey: "name") as? String) == "a", "the selection's keys are the content's")
    controller.isEditable = false
    check(!controller.canAdd && !controller.canRemove, "not editable: nothing to add or remove")
    controller.isEditable = true
    controller.remove(nil)
    check(controller.content == nil, "QUIRK: -remove: removes at once")
    controller.add(nil)
    check(controller.content == nil, "QUIRK: -add: waits for the run loop")
    spin()
    check(controller.content is NSMutableDictionary, "then adds a new dictionary")
    controller.addObject(b)
    check((controller.content as AnyObject?) === b, "-addObject: sets the content")
    controller.removeObject(a)
    check((controller.content as AnyObject?) === b, "removing another object keeps the content")
    controller.removeObject(b)
    check(controller.content == nil, "removing the content empties it")
    controller.objectClass = NSMutableArray.self
    check(controller.newObject() is NSMutableArray, "new objects are of the object class")
    controller.objectClass = nil
    check(controller.objectClass == NSMutableDictionary.self, "nil brings back the dictionary class")
    let preparing = NSObjectController()
    preparing.prepareContent()
    check(preparing.content is NSMutableDictionary, "QUIRK: preparing content makes an object, automatic or not")
    let arrays = NSArrayController()
    arrays.prepareContent()
    check((arrays.content as? [Any])?.count == 1, "QUIRK: an array controller prepares an array of one object")
    check(NSObjectController(content: a).content as AnyObject? === a, "made with content")

    let editor = CountingEditor()
    controller.objectDidBeginEditing(editor)
    check(controller.isEditing, "a registered editor is editing")
    check(controller.commitEditing() && editor.commits == 1, "committing asks the editor")
    editor.accepts = false
    check(!controller.commitEditing(), "an editor that refuses fails the commit")
    controller.discardEditing()
    check(editor.discards == 1, "discarding tells the editor")
    controller.objectDidEndEditing(editor)
    check(!controller.isEditing, "no editors, not editing")
}

private func runValueBindingTests() {
    let a = BoundItem("a", 3), b = BoundItem("b", 1), c = BoundItem("c", 2)
    let field = makeField("x")
    field.bind(NSBindingName("value"), to: a, withKeyPath: "name", options: nil)
    check(field.stringValue == "a", "binding sets the value at once")
    a.name = "a2"
    check(field.stringValue == "a2", "a change of the model reaches the field")
    let info = field.infoForBinding(NSBindingName("value"))
    check((info?[NSBindingInfoKey(rawValue: "NSObservedObject")] as AnyObject?) === a, "the information names the observed object")
    check(info?[NSBindingInfoKey(rawValue: "NSObservedKeyPath")] as? String == "name", "and the key path")
    let options = info?[NSBindingInfoKey(rawValue: "NSOptions")] as? [String: Any]
    check(options?.count == 14 && options?["NSNoSelectionPlaceholder"] as? String == "No Selection", "QUIRK: a text field reports fourteen options")
    field.stringValue = "typed"
    check(a.name == "a2", "setting the field in code does not reach the model")
    check(field.infoForBinding(NSBindingName("enabled")) == nil, "an unbound binding has no information")

    field.bind(NSBindingName("enabled"), to: a, withKeyPath: "on", options: nil)
    a.on = false
    check(!field.isEnabled, "enabled follows its key")
    field.bind(NSBindingName("enabled2"), to: b, withKeyPath: "on", options: nil)
    a.on = true
    b.on = false
    check(!field.isEnabled, "enabled holds only when every condition holds")
    b.on = true
    check(field.isEnabled, "both hold")
    field.bind(NSBindingName("hidden"), to: a, withKeyPath: "on", options: nil)
    check(field.isHidden, "hidden follows its key")
    field.unbind(NSBindingName("value"))
    a.name = "zz"
    check(field.stringValue == "typed" && field.infoForBinding(NSBindingName("value")) == nil, "after unbinding the field keeps its value")
    field.bind(NSBindingName("value"), to: a, withKeyPath: "on", options: [NSBindingOption(rawValue: "NSValueTransformerName"): NSValueTransformerName.negateBooleanTransformerName.rawValue])
    check((field.objectValue as? NSNumber)?.boolValue == false, "a transformer changes the bound value")

    let dictionary = NSMutableDictionary()
    let empty = makeField("old")
    empty.bind(NSBindingName("value"), to: dictionary, withKeyPath: "k", options: [NSBindingOption(rawValue: "NSNullPlaceholder"): "NULL"])
    check(empty.stringValue == "" && empty.placeholderString == "NULL", "QUIRK: a text field shows the null placeholder as its placeholder")

    let box = BoundBox()
    box.bind(NSBindingName("v"), to: c, withKeyPath: "n", options: nil)
    check(box.v == 2, "any key can be bound")
    c.n = 7
    check(box.v == 7, "and follows the model")
    box.v = 9
    check(c.n == 7, "a change in the receiver does not go back")
    let boxOptions = box.infoForBinding(NSBindingName("v"))?[NSBindingInfoKey(rawValue: "NSOptions")] as? [String: Any]
    check(boxOptions?.count == 7 && boxOptions?["NSNullPlaceholder"] is NSNull && (boxOptions?["NSRaisesForNotApplicableKeys"] as? NSNumber)?.boolValue == true,
          "QUIRK: a plain object reports seven options")
    check(NSObject().exposedBindings.isEmpty, "QUIRK: a plain object exposes nothing")
    let fieldBindings = Set(NSTextField().exposedBindings.map(\.rawValue))
    check(fieldBindings == ["font", "fontItalic", "fontBold", "editable", "textColor", "alignment", "value", "fontFamilyName", "enabled", "toolTip",
                            "displayPatternValue1", "fontSize", "fontName", "hidden"], "QUIRK: a text field's exposed bindings")
    let buttonBindings = Set(NSButton().exposedBindings.map(\.rawValue))
    check(buttonBindings.contains("title") && buttonBindings.contains("target") && !buttonBindings.contains("value"), "QUIRK: a button's exposed bindings")
    BoundBox.exposeBinding(NSBindingName("v"))
    check(box.exposedBindings == [NSBindingName("v")], "an exposed binding is listed")
    check(NSTextField().valueClassForBinding(NSBindingName("value")) == NSString.self && NSTextField().valueClassForBinding(NSBindingName("enabled")) == NSNumber.self,
          "a text field's value is a string, its enabled flag a number")
    check(NSObject().valueClassForBinding(NSBindingName("value")) == nil, "nothing exposed, no class")

    // Controls send their values back as their actions go out.
    let checkbox = NSButton(checkboxWithTitle: "t", target: nil, action: nil)
    checkbox.bind(NSBindingName("value"), to: a, withKeyPath: "on", options: nil)
    check(checkbox.state == .on, "the check box shows the bound value")
    checkbox.performClick(nil)
    check(!a.on, "a click sends the new state to the model")
    let slider = NSSlider(frame: NSRect(x: 0, y: 0, width: 100, height: 21))
    slider.maxValue = 100
    slider.bind(NSBindingName("value"), to: c, withKeyPath: "n", options: nil)
    check(slider.integerValue == 7, "the slider shows the bound value")
    slider.integerValue = 40
    check(c.n == 7, "setting the slider in code does not reach the model")
    _ = slider.sendAction(slider.action, to: slider.target)
    check(c.n == 40, "QUIRK: sending the action, even none, sends the value")
    let segmented = NSSegmentedControl(frame: NSRect(x: 0, y: 0, width: 90, height: 24))
    segmented.segmentCount = 3
    segmented.bind(NSBindingName("selectedIndex"), to: c, withKeyPath: "index", options: nil)
    check(segmented.selectedSegment == 1, "a segmented control selects the bound index")
    c.index = 2
    check(segmented.selectedSegment == 2, "and follows it")
    segmented.selectedSegment = 0
    _ = segmented.sendAction(nil, to: nil)
    check(c.index == 0, "its choice goes back with its action")

    // Through an array controller's selection.
    let controller = NSArrayController(content: NSMutableArray(array: [a, b, c]))
    let shown = makeField("")
    shown.bind(NSBindingName("value"), to: controller, withKeyPath: "selection.name", options: nil)
    check(shown.stringValue == "zz", "the field shows the selected object's key")
    _ = controller.setSelectionIndex(1)
    check(shown.stringValue == "b", "and follows the selection")
    b.name = "b2"
    check(shown.stringValue == "b2", "and the selected object")
    _ = controller.setSelectionIndexes(IndexSet([0, 1]))
    check(shown.objectValue == nil && shown.placeholderString == "Multiple Values", "QUIRK: several values show as a placeholder")
    _ = controller.setSelectionIndexes(IndexSet())
    check(shown.objectValue == nil && shown.placeholderString == "No Selection", "QUIRK: no selection shows as a placeholder")
    _ = controller.setSelectionIndexes(IndexSet([0, 1]))
    (controller.selection as AnyObject).setValue("same", forKey: "name")
    check(a.name == "same" && b.name == "same" && shown.stringValue == "same", "setting a key of several selected objects sets each: \(a.name) \(b.name) \(shown.stringValue)")
}

private func runTreeControllerTests() {
    let b1 = BoundItem("b1"), b2 = BoundItem("b2"), a = BoundItem("a", kids: [b1, b2]), c = BoundItem("c")
    let tree = NSTreeController()
    check(tree.avoidsEmptySelection && tree.preservesSelection && tree.selectsInsertedObjects && !tree.alwaysUsesMultipleValuesMarker, "tree selection settings")
    tree.childrenKeyPath = "kids"
    let root = tree.arrangedObjects
    check(root.indexPath.isEmpty && root.parent == nil && (root.children ?? []).isEmpty, "the root node is empty")
    check(tree.canAdd && tree.canAddChild && tree.canInsert && tree.canInsertChild && !tree.canRemove, "QUIRK: an empty tree can add children")
    tree.content = NSMutableArray(array: [c, a])
    check(tree.arrangedObjects === root, "the root node stays the same object")
    check((root.children ?? []).compactMap { $0.representedObject as? BoundItem } == [c, a], "the top-level nodes")
    check(tree.selectionIndexPaths == [IndexPath(index: 0)] && names(tree.selectedObjects) == ["c"], "new content selects the first node")
    let node = root.children![1]
    check(node.indexPath == IndexPath(index: 1) && node.children![1].indexPath == IndexPath(indexes: [1, 1]), "index paths")
    check(root.children![0].isLeaf && !node.isLeaf, "leaves have no children")
    check((root.descendant(at: IndexPath(indexes: [1, 1]))?.representedObject as? BoundItem) === b2, "descendants by path")
    _ = tree.setSelectionIndexPath(IndexPath(indexes: [1, 0]))
    check(names(tree.selectedObjects) == ["b1"] && tree.selectedNodes.first?.representedObject as? BoundItem === b1, "a nested selection")
    tree.sortDescriptors = [NSSortDescriptor(key: "name", ascending: false)]
    check(tree.selectionIndexPaths == [IndexPath(indexes: [1, 1])], "sorting keeps the selected object")
    tree.insert(BoundItem("x"), atArrangedObjectIndexPath: IndexPath(indexes: [1, 1]))
    check(names(a.kids as? [Any]) == ["b1", "b2", "x"], "QUIRK: the inserted object goes at the end of the model's children")
    check(names(root.children![1].children!.compactMap(\.representedObject)) == ["b2", "x", "b1"], "and its node at the path")
    check(tree.selectionIndexPaths == [IndexPath(indexes: [1, 1])], "the inserted node is selected")
    tree.removeObject(atArrangedObjectIndexPath: IndexPath(indexes: [1, 1]))
    check(names(a.kids as? [Any]) == ["b1", "b2"] && tree.selectionIndexPaths == [IndexPath(indexes: [1, 1])], "removing the selection selects what took its place")
    _ = tree.setSelectionIndexPaths([])
    check(tree.selectionIndexPath == nil && !tree.canRemove, "an empty selection")

    let parent = NSTreeNode(representedObject: "r")
    let child = NSTreeNode(representedObject: "k")
    parent.mutableChildren.add(child)
    check(child.parent === parent && child.indexPath == IndexPath(index: 0) && !parent.isLeaf && child.isLeaf, "a child added to a node")
    parent.mutableChildren.removeObject(at: 0)
    check(child.parent == nil && parent.isLeaf, "a child taken out")
    check(NSTreeNode(representedObject: 1).representedObject as? Int == 1, "the factory")
}

private func runDefaultsControllerTests() {
    let suite = "darwin-frameworks.binding-tests"
    guard let defaults = UserDefaults(suiteName: suite) else { return check(false, "a defaults suite") }
    defaults.removePersistentDomain(forName: suite)
    let controller = NSUserDefaultsController(defaults: defaults, initialValues: ["k": "initial"])
    check(controller.appliesImmediately && !controller.hasUnappliedChanges, "changes apply at once")
    let values = controller.values as AnyObject
    check(values.value(forKey: "k") as? String == "initial", "a missing key reads its initial value")
    let field = makeField("")
    field.bind(NSBindingName("value"), to: controller, withKeyPath: "values.k", options: nil)
    check(field.stringValue == "initial", "a field bound to the values")
    values.setValue("set", forKey: "k")
    check(defaults.string(forKey: "k") == "set" && field.stringValue == "set", "setting a value writes the defaults and reaches the field")
    controller.revertToInitialValues(nil)
    check(defaults.object(forKey: "k") == nil && field.stringValue == "initial", "reverting brings the initial value back")
    check(NSUserDefaultsController.shared === NSUserDefaultsController.shared && NSUserDefaultsController.shared.defaults === UserDefaults.standard,
          "the shared controller is of the standard defaults")
    defaults.removePersistentDomain(forName: suite)
}
