import AppKit
import CoreData
import Foundation

// Rule editors, predicate editors and their row templates. Values marked
// QUIRK were read from the system's AppKit (macOS 27.0.1) through its public
// API, with the same calls.

/// A rule editor delegate over a fixed tree of criteria, giving predicate parts for each.
final class RuleTreeDelegate: NSObject, NSRuleEditorDelegate {
    var tree: [String: [String]] = ["": ["name", "age"], "name": ["is", "contains"], "age": ["<"]]
    var compoundTree: [String: [String]] = ["": ["all", "any"]]
    var menuItems: Set<String> = []
    var givesParts = true
    var changes = 0

    private func kids(_ criterion: Any?, _ type: NSRuleEditor.RowType) -> [String] {
        (type == .compound ? compoundTree : tree)[(criterion as? String) ?? ""] ?? []
    }
    func ruleEditor(_ editor: NSRuleEditor, numberOfChildrenForCriterion criterion: Any?, with rowType: NSRuleEditor.RowType) -> Int { kids(criterion, rowType).count }
    func ruleEditor(_ editor: NSRuleEditor, child index: Int, forCriterion criterion: Any?, with rowType: NSRuleEditor.RowType) -> Any { kids(criterion, rowType)[index] }
    func ruleEditor(_ editor: NSRuleEditor, displayValueForCriterion criterion: Any, inRow row: Int) -> Any {
        let name = criterion as? String ?? ""
        return menuItems.contains(name) ? NSMenuItem(title: name.uppercased(), action: nil, keyEquivalent: "") : name.uppercased()
    }
    func ruleEditor(_ editor: NSRuleEditor, predicatePartsForCriterion criterion: Any, withDisplayValue value: Any, inRow row: Int) -> [NSRuleEditor.PredicatePartKey: Any]? {
        guard givesParts else { return nil }
        switch criterion as? String {
        case "name": return [.leftExpression: NSExpression(forKeyPath: "name"), .rightExpression: NSExpression(forConstantValue: "bob")]
        case "age": return [.leftExpression: NSExpression(forKeyPath: "age"), .rightExpression: NSExpression(forConstantValue: 3)]
        case "is": return [.operatorType: NSNumber(value: NSComparisonPredicate.Operator.equalTo.rawValue)]
        case "contains": return [.operatorType: NSNumber(value: NSComparisonPredicate.Operator.contains.rawValue), .options: NSNumber(value: NSComparisonPredicate.Options.caseInsensitive.rawValue)]
        case "<": return [.operatorType: NSNumber(value: NSComparisonPredicate.Operator.lessThan.rawValue)]
        case "all": return [.compoundType: NSNumber(value: NSCompoundPredicate.LogicalType.and.rawValue)]
        case "any": return [.compoundType: NSNumber(value: NSCompoundPredicate.LogicalType.or.rawValue)]
        default: return nil
        }
    }
    func ruleEditorRowsDidChange(_ notification: Notification) { changes += 1 }
}

/// A row's criteria joined by slashes.
private func path(_ editor: NSRuleEditor, _ row: Int) -> String {
    editor.criteria(forRow: row).map { "\($0)" }.joined(separator: "/")
}

/// The titles of a template view's pop-up items.
private func titles(_ view: NSView) -> [String] { (view as? NSPopUpButton)?.itemTitles ?? [] }

func runRuleEditorTests() {
    // Comparison templates with lists of expressions.
    let keyPaths = [NSExpression(forKeyPath: "name"), NSExpression(forKeyPath: "age")]
    let constants = [NSExpression(forConstantValue: "a"), NSExpression(forConstantValue: 5)]
    let equalContainsLess = [NSNumber(value: 4), NSNumber(value: 99), NSNumber(value: 0)]
    let listed = NSPredicateEditorRowTemplate(leftExpressions: keyPaths, rightExpressions: constants, modifier: .direct, operators: equalContainsLess,
                                              options: 1)
    check(listed.templateViews.count == 3 && listed.templateViews.allSatisfy { $0 is NSPopUpButton }, "a listed template shows three pop-ups")
    check(titles(listed.templateViews[0]) == ["name", "age"] && titles(listed.templateViews[1]) == ["is", "contains", "is less than"] && titles(listed.templateViews[2]) == ["a", "5"],
          "the pop-ups' titles")
    check((listed.templateViews[1] as? NSPopUpButton)?.itemArray.map { ($0.representedObject as? NSNumber)?.intValue ?? -1 } == [4, 99, 0], "operator items represent their numbers")
    check(listed.templateViews[0].frame.size == NSSize(width: 50, height: 25), "QUIRK: a pop-up starts 50 by 25")
    check(listed.templateViews.first === listed.templateViews.first, "the views are kept")
    check(listed.predicate(withSubpredicates: nil).predicateFormat == "name ==[c] \"a\"", "the first choices, with the template's options")
    let match = { (format: String) in listed.match(for: NSPredicate(format: format)) }
    check(abs(match("name ==[c] 'a'") - 0.99) < 1e-6 && abs(match("name == 'a'") - 0.891) < 1e-6 && abs(match("ANY name == 'a'") - 0.891) < 1e-6,
          "QUIRK: 0.99 for a listed match, times 0.9 when the options differ; the modifier does not count")
    check(match("age < 6") == 0 && match("other == 'a'") == 0 && match("name BEGINSWITH 'a'") == 0 && match("'a' == name") == 0 && match("TRUEPREDICATE") == 0,
          "QUIRK: no match without the listed parts")
    check(match("name == 'a' AND age < 5") == 0 && listed.displayableSubpredicates(of: NSPredicate(format: "name == 'a' AND age < 5"))?.count == 2,
          "a compound is not a comparison, but its parts are displayable")
    check(listed.displayableSubpredicates(of: NSPredicate(format: "name == 'a'")) == nil, "a comparison has no displayable parts")
    listed.setPredicate(NSPredicate(format: "age < 5"))
    check(listed.templateViews.map { ($0 as? NSPopUpButton)?.indexOfSelectedItem ?? -1 } == [1, 2, 1], "setting a predicate chooses its items")
    check(listed.predicate(withSubpredicates: nil).predicateFormat == "age <[c] 5", "QUIRK: the template's own options stay")
    let listedCopy = listed.copy() as? NSPredicateEditorRowTemplate
    check(listedCopy?.predicate(withSubpredicates: nil).predicateFormat == "name ==[c] \"a\"" && listedCopy?.templateViews.first !== listed.templateViews.first,
          "QUIRK: a copy has new views in their first state")
    checkRaises("template-left", "NSInvalidArgumentException", "QUIRK: an unlisted left expression") { listed.setPredicate(NSPredicate(format: "b == 'a'")) }
    checkRaises("template-right", "NSInvalidArgumentException", "QUIRK: an unlisted right expression") { listed.setPredicate(NSPredicate(format: "age == 7")) }
    checkRaises("template-kind", "NSInvalidArgumentException", "QUIRK: a compound in a comparison template") { listed.setPredicate(NSPredicate(format: "age == 5 AND name == 'a'")) }
    let anyTemplate = NSPredicateEditorRowTemplate(leftExpressions: [NSExpression(forKeyPath: "a")], rightExpressions: [NSExpression(forConstantValue: 1)], modifier: .any, operators: [4], options: 0)
    check(anyTemplate.predicate(withSubpredicates: nil).predicateFormat == "ANY a == 1", "the modifier goes into the predicate")
    if let archived = try? NSKeyedArchiver.archivedData(withRootObject: anyTemplate, requiringSecureCoding: false),
       let unarchived = (try? NSKeyedUnarchiver(forReadingFrom: archived)).flatMap({ coder -> NSPredicateEditorRowTemplate? in
           coder.requiresSecureCoding = false
           return coder.decodeObject(forKey: NSKeyedArchiveRootObjectKey) as? NSPredicateEditorRowTemplate
       }) {
        check(unarchived.leftExpressions == [NSExpression(forKeyPath: "a")] && unarchived.modifier == .any && unarchived.templateViews.count == 3
              && unarchived.predicate(withSubpredicates: nil).predicateFormat == "ANY a == 1", "a template comes back from an archive")
    } else {
        check(false, "a template can be archived")
    }
    var allOperators = (0...11).map { NSNumber(value: $0) }
    allOperators += [99, 100]
    let wordy = NSPredicateEditorRowTemplate(leftExpressions: [NSExpression(forKeyPath: "x")], rightExpressions: [NSExpression(forConstantValue: 5)], modifier: .direct, operators: allOperators, options: 0)
    check(titles(wordy.templateViews[1]) == ["is less than", "is less than or equal to", "is greater than", "is greater than or equal to", "is", "is not", "matches", "is like",
                                             "begins with", "ends with", "in", "(unknown predicate operator 11)", "contains", "between"], "QUIRK: the operators' words")

    // Comparison templates with typed values.
    let typed = { (type: NSAttributeType) in
        NSPredicateEditorRowTemplate(leftExpressions: [NSExpression(forKeyPath: "x")], rightExpressionAttributeType: type, modifier: .direct, operators: [4, 0], options: 0)
    }
    let integer = typed(.integer32AttributeType)
    check(integer.templateViews[2] is NSTextField && integer.templateViews[2].frame.size == NSSize(width: 25, height: 18)
          && typed(.stringAttributeType).templateViews[2].frame.size == NSSize(width: 160, height: 18), "QUIRK: a number field is 25 wide, a string field 160")
    check(integer.predicate(withSubpredicates: nil).predicateFormat == "x == 0" && typed(.stringAttributeType).predicate(withSubpredicates: nil).predicateFormat == "x == \"\"",
          "an empty field gives zero or an empty string")
    integer.setPredicate(NSPredicate(format: "x < 42"))
    check((integer.templateViews[2] as? NSTextField)?.stringValue == "42" && integer.predicate(withSubpredicates: nil).predicateFormat == "x < 42", "a typed value is shown and read back")
    (integer.templateViews[2] as? NSTextField)?.stringValue = "12abc"
    check(integer.predicate(withSubpredicates: nil).predicateFormat == "x == 12" || integer.predicate(withSubpredicates: nil).predicateFormat == "x < 12", "the leading digits are read")
    let double = typed(.doubleAttributeType)
    (double.templateViews[2] as? NSTextField)?.stringValue = "1.5"
    check(double.predicate(withSubpredicates: nil).predicateFormat == "x == 1.5", "a double is read")
    let string = typed(.stringAttributeType)
    string.setPredicate(NSPredicate(format: "x == 7"))
    check(string.predicate(withSubpredicates: nil).predicateFormat == "x == \"7\"", "a string field reads text")
    let date = typed(.dateAttributeType)
    let picker = date.templateViews[2] as? NSDatePicker
    check(picker?.datePickerElements == .yearMonthDay && picker?.datePickerStyle == .textFieldAndStepper && picker?.frame.size == NSSize(width: 120, height: 22), "QUIRK: a date picker")
    date.setPredicate(NSPredicate(format: "x == %@", Date(timeIntervalSince1970: 0) as NSDate))
    check(picker?.dateValue == Date(timeIntervalSince1970: 0), "a date is shown")
    check(abs(integer.match(for: NSPredicate(format: "x == 6")) - 0.81) < 1e-6 && abs(integer.match(for: NSPredicate(format: "x ==[c] 6")) - 0.729) < 1e-6
          && integer.match(for: NSPredicate(format: "x == y")) == 0 && abs(integer.match(for: NSPredicate(format: "x == nil")) - 0.81) < 1e-6,
          "QUIRK: 0.81 for any constant, times 0.9 when the options differ")
    checkRaises("template-binary", "NSInvalidArgumentException", "QUIRK: binary data cannot be typed") { _ = typed(.binaryDataAttributeType) }

    // Compound templates.
    let and = NSCompoundPredicate.LogicalType.and.rawValue, or = NSCompoundPredicate.LogicalType.or.rawValue, not = NSCompoundPredicate.LogicalType.not.rawValue
    let compound = NSPredicateEditorRowTemplate(compoundTypes: [NSNumber(value: and), NSNumber(value: or), NSNumber(value: not)])
    check(titles(compound.templateViews[0]) == ["All", "Any", "None"] && titles(compound.templateViews[1]) == ["of the following are true"], "QUIRK: the compound words, in the order given")
    let parts = [NSPredicate(format: "a == 1"), NSPredicate(format: "b == 2")]
    check(compound.predicate(withSubpredicates: parts).predicateFormat == "a == 1 AND b == 2" && compound.predicate(withSubpredicates: nil).predicateFormat == "TRUEPREDICATE",
          "QUIRK: no subpredicates are none")
    let compoundMatch = { (format: String) in compound.match(for: NSPredicate(format: format)) }
    check(compoundMatch("a == 1 AND b == 2") == 0.5 && compoundMatch("a == 1 OR b == 2") == 0.5 && compoundMatch("NOT (a == 1 OR b == 2)") == 0.5,
          "QUIRK: a compound type matches 0.5")
    check(compoundMatch("NOT a == 1") == 0 && compoundMatch("NOT (a == 1 AND b == 2)") == 0 && compoundMatch("a == 1") == 0, "QUIRK: a negation matches only over an or")
    check(compound.displayableSubpredicates(of: NSPredicate(format: "NOT (a == 1 OR b == 2)"))?.count == 2
          && compound.displayableSubpredicates(of: NSPredicate(format: "NOT (a == 1 AND b == 2)"))?.map(\.predicateFormat) == ["a == 1 AND b == 2"],
          "a negation shows the parts of the or it wraps")
    compound.setPredicate(NSPredicate(format: "NOT a == 1"))
    check((compound.templateViews[0] as? NSPopUpButton)?.indexOfSelectedItem == 2 && compound.predicate(withSubpredicates: parts).predicateFormat == "NOT (a == 1 OR b == 2)",
          "none is the negation of an or")
    let orOnly = NSPredicateEditorRowTemplate(compoundTypes: [NSNumber(value: or)])
    check(orOnly.match(for: NSPredicate(format: "a == 1 AND b == 2")) == 0 && NSPredicateEditorRowTemplate(compoundTypes: [NSNumber(value: not)]).predicate(withSubpredicates: []).predicateFormat == "NOT FALSEPREDICATE"
          || NSPredicateEditorRowTemplate(compoundTypes: [NSNumber(value: not)]).predicate(withSubpredicates: []).predicateFormat == "NOT (FALSEPREDICATE)", "an empty none")
    checkRaises("template-compound-type", "NSInvalidArgumentException", "QUIRK: a type not listed") { orOnly.setPredicate(NSPredicate(format: "a == 1 AND b == 1")) }
    checkRaises("template-compound-kind", "NSInvalidArgumentException", "QUIRK: a comparison in a compound template") { compound.setPredicate(NSPredicate(format: "a == 1")) }
    let empty = NSPredicateEditorRowTemplate()
    check(empty.match(for: NSPredicate(format: "a == 1")) == 0 && empty.leftExpressions == nil && empty.compoundTypes == nil, "a template made of nothing")

    // Templates from an entity.
    let entity = NSEntityDescription()
    entity.name = "E"
    entity.properties = [("number", NSAttributeType.integer16AttributeType), ("text", .stringAttributeType), ("flag", .booleanAttributeType), ("when", .dateAttributeType),
                         ("blob", .binaryDataAttributeType)].map { name, type in
        let attribute = NSAttributeDescription()
        attribute.name = name
        attribute.attributeType = type
        return attribute
    }
    let fromEntity = NSPredicateEditorRowTemplate.templates(withAttributeKeyPaths: ["number", "text", "flag", "when"], in: entity)
    check(fromEntity.map { $0.operators?.map(\.intValue) ?? [] } == [[4, 5, 0, 2, 1, 3], [99, 4, 5, 8, 9], [4, 5], [4, 5, 0, 2, 1, 3]], "QUIRK: the operators by attribute type")
    check(fromEntity.map(\.rightExpressionAttributeType) == [.integer16AttributeType, .stringAttributeType, .booleanAttributeType, .dateAttributeType]
          && fromEntity.allSatisfy { $0.modifier == .direct && $0.options == 0 }, "a template for each key path")
    checkRaises("template-entity-missing", "NSInvalidArgumentException", "QUIRK: a key path without an attribute") {
        _ = NSPredicateEditorRowTemplate.templates(withAttributeKeyPaths: ["nope"], in: entity)
    }

    // Rule editors.
    let editor = NSRuleEditor(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
    check(editor.nestingMode == .compound && editor.rowHeight == 32 && editor.isEditable && editor.canRemoveAllRows && editor.rowClass == NSMutableDictionary.self,
          "QUIRK: a new rule editor's settings")
    check(editor.rowTypeKeyPath == "rowType" && editor.subrowsKeyPath == "subrows" && editor.criteriaKeyPath == "criteria" && editor.displayValuesKeyPath == "displayValues"
          && editor.formattingDictionary == nil && editor.predicate == nil && editor.numberOfRows == 0, "the key paths")
    let delegate = RuleTreeDelegate()
    editor.delegate = delegate
    var notes = 0
    let observer = NotificationCenter.default.addObserver(forName: NSNotification.Name("NSRuleEditorRowsDidChangeNotification"), object: editor, queue: nil) { _ in notes += 1 }
    editor.addRow(nil)
    check(editor.numberOfRows == 2 && editor.rowType(forRow: 0) == .compound && editor.rowType(forRow: 1) == .simple && editor.parentRow(forRow: 1) == 0,
          "QUIRK: the first row added is a compound row with a simple row under it")
    check(path(editor, 0) == "all" && path(editor, 1) == "name/is" && editor.displayValues(forRow: 1).map { "\($0)" } == ["NAME", "IS"], "the first criteria")
    check(delegate.changes == 2 && notes == 2, "the delegate and observers hear of each row")
    check(editor.predicate?.predicateFormat == "name == \"bob\"", "the predicate follows the rows")
    check(editor.frame.height == 64, "QUIRK: the editor is as tall as its rows")
    editor.addRow(nil)
    editor.insertRow(at: 1, with: .simple, asSubrowOfRow: 0, animate: false)
    check([path(editor, 1), path(editor, 2), path(editor, 3)] == ["name/contains", "name/is", "age/<"], "QUIRK: new rows take criteria no row uses")
    check(editor.subrowIndexes(forRow: 0) == IndexSet(1...3) && editor.subrowIndexes(forRow: -1) == IndexSet(integer: 0) && editor.subrowIndexes(forRow: 1).isEmpty, "subrows")
    check(editor.predicate?.predicateFormat == "name CONTAINS[c] \"bob\" AND name == \"bob\" AND age < 3", "the compound row joins its subrows")
    check(editor.predicate(forRow: 3)?.predicateFormat == "age < 3", "a row's own predicate")
    editor.setCriteria(["age", "<"], andDisplayValues: ["AGE", "LT"], forRowAt: 2)
    check(path(editor, 2) == "age/<" && editor.displayValues(forRow: 2).last as? String == "LT", "criteria can be set")
    check(editor.row(forDisplayValue: "LT") == NSNotFound, "QUIRK: a string value is not found")
    let field = NSTextField()
    editor.setCriteria(["age", "<"], andDisplayValues: ["AGE", field], forRowAt: 2)
    check(editor.row(forDisplayValue: field) == 2, "a view is found")
    editor.selectRowIndexes(IndexSet(integer: 1), byExtendingSelection: false)
    editor.selectRowIndexes(IndexSet(integer: 2), byExtendingSelection: true)
    check(editor.selectedRowIndexes == IndexSet([1, 2]), "selection")
    editor.insertRow(at: 4, with: .compound, asSubrowOfRow: 0, animate: false)
    editor.insertRow(at: 5, with: .simple, asSubrowOfRow: 4, animate: false)
    check(path(editor, 4) == "any" && editor.parentRow(forRow: 5) == 4, "a nested compound row")
    editor.removeRows(at: IndexSet(integer: 4), includeSubrows: false)
    check(editor.numberOfRows == 5 && editor.parentRow(forRow: 4) == 0, "QUIRK: subrows left behind move up")
    editor.insertRow(at: 5, with: .compound, asSubrowOfRow: 0, animate: false)
    check(editor.predicate?.predicateFormat.contains("ANY") == false && editor.subrowIndexes(forRow: 5).isEmpty, "QUIRK: an empty compound row adds nothing to the predicate")
    checkRaises("rule-insert-below-parent", "NSInvalidArgumentException", "QUIRK: a row cannot go above its parent") {
        editor.insertRow(at: 2, with: .simple, asSubrowOfRow: 5, animate: false)
    }
    editor.insertRow(at: 0, with: .simple, asSubrowOfRow: 0, animate: false)
    check(editor.numberOfRows == 7 && editor.parentRow(forRow: 1) == 0 && path(editor, 1) == "name/is", "QUIRK: a row at its parent's own index becomes its first subrow")
    editor.insertRow(at: 3, with: .simple, asSubrowOfRow: 2, animate: false)
    check(editor.parentRow(forRow: 3) == 2 && editor.rowType(forRow: 2) == .simple, "QUIRK: a simple row can hold subrows")
    checkRaises("rule-insert-past-end", "NSInvalidArgumentException", "QUIRK: a row cannot go past the end") {
        editor.insertRow(at: 99, with: .simple, asSubrowOfRow: -1, animate: false)
    }
    checkRaises("rule-criteria-range", "NSRangeException", "QUIRK: rows past the end raise") { _ = editor.criteria(forRow: 99) }
    checkRaises("rule-remove-range", "NSRangeException", "QUIRK: removing past the end raises") { editor.removeRow(at: 99) }
    editor.canRemoveAllRows = false
    editor.removeRow(at: 0)
    check(editor.numberOfRows == 0 && editor.predicate == nil && editor.selectedRowIndexes.isEmpty && editor.frame.height == 0,
          "QUIRK: removing the compound row takes its subrows, even when all rows may not be removed by the user")

    // Choosing new rows' criteria.
    let list = NSRuleEditor(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
    let wide = RuleTreeDelegate()
    wide.tree = ["": ["A", "B", "C"], "A": ["a1", "a2", "a3"], "B": ["b1"], "C": ["c1", "c2"]]
    wide.menuItems = ["b1"]
    list.delegate = wide
    list.nestingMode = .list
    for _ in 0..<6 { list.addRow(nil) }
    check((0..<6).map { path(list, $0) } == ["A/a1", "C/c1", "A/a2", "C/c2", "A/a3", "A/a1"],
          "QUIRK: each level goes on from the last row's choice, skips criteria shown as menu items, and starts over when all are used")
    check(list.subrowIndexes(forRow: -1).count == 6 && (0..<6).allSatisfy { list.parentRow(forRow: $0) == -1 }, "a list has no nesting")
    wide.givesParts = true
    wide.tree = ["": ["name", "age"], "name": ["is"], "age": ["<"]]
    wide.menuItems = []
    list.reloadCriteria()
    check((0..<6).map { path(list, $0) } == ["name/is", "age/<", "name/is", "name/is", "name/is", "name/is"],
          "QUIRK: reloading gives a row whose criteria are no longer offered the next ones the rows before it do not use")
    check(list.predicate?.predicateFormat.hasPrefix("name == \"bob\" OR age < 3 OR name == \"bob\"") == true, "QUIRK: a list joins its rows with or")
    let single = NSRuleEditor(frame: .zero)
    single.delegate = delegate
    single.nestingMode = .single
    single.addRow(nil)
    single.addRow(nil)
    check(single.numberOfRows == 1, "QUIRK: a single editor keeps one row")
    checkRaises("rule-single", "NSInvalidArgumentException", "QUIRK: a second row cannot be inserted") { single.insertRow(at: 1, with: .simple, asSubrowOfRow: -1, animate: false) }
    let silent = RuleTreeDelegate()
    silent.givesParts = false
    let partless = NSRuleEditor(frame: .zero)
    partless.delegate = silent
    partless.addRow(nil)
    check(partless.predicate == nil && partless.predicate(forRow: 1) == nil, "no parts, no predicate")
    partless.formattingDictionary = ["%[NAME]@": "%1$[NOM]@"]
    check(partless.formattingDictionary == ["%[NAME]@": "%1$[NOM]@"] && partless.formattingStringsFilename == nil, "a formatting dictionary")
    partless.formattingStringsFilename = "NoSuchStrings"
    check(partless.formattingStringsFilename == "NoSuchStrings" && partless.formattingDictionary == [:], "QUIRK: a missing strings file gives an empty dictionary")
    NotificationCenter.default.removeObserver(observer)

    // Predicate editors.
    let predicates = NSPredicateEditor(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
    check(predicates.rowTemplates.count == 1 && predicates.rowTemplates[0].compoundTypes?.map(\.uintValue) == [and, or, not] && predicates.delegate == nil,
          "QUIRK: one compound template of all, any and none")
    let names = NSPredicateEditorRowTemplate(leftExpressions: [NSExpression(forKeyPath: "name"), NSExpression(forKeyPath: "title")], rightExpressionAttributeType: .stringAttributeType,
                                             modifier: .direct, operators: [4, 99], options: 0)
    let ages = NSPredicateEditorRowTemplate(leftExpressions: [NSExpression(forKeyPath: "age")], rightExpressions: [NSExpression(forConstantValue: 1), NSExpression(forConstantValue: 2)],
                                            modifier: .direct, operators: [0, 4], options: 0)
    predicates.rowTemplates = [compound, names, ages]
    predicates.addRow(nil)
    predicates.addRow(nil)
    predicates.addRow(nil)
    check(predicates.numberOfRows == 4 && predicates.predicate?.predicateFormat == "name == \"\" AND title == \"\" AND age < 1", "QUIRK: new rows go through the templates' choices")
    check(predicates.displayValues(forRow: 1).count == 3 && predicates.displayValues(forRow: 1)[0] as? String == "name" && predicates.displayValues(forRow: 1)[2] is NSTextField
          && predicates.displayValues(forRow: 3).last as? String == "1", "pop-up items are shown as strings, other views as themselves")
    check((predicates.displayValues(forRow: 1)[2] as AnyObject) !== (predicates.displayValues(forRow: 2)[2] as AnyObject) && (predicates.displayValues(forRow: 1)[2] as AnyObject) !== names.templateViews[2],
          "each row has its own views")
    let shown = NSPredicate(format: "name == 'bob' OR (age < 2 AND NOT (title CONTAINS 'x' OR age == 1))")
    predicates.objectValue = shown
    check(predicates.numberOfRows == 7 && (0..<7).map { predicates.parentRow(forRow: $0) } == [-1, 0, 0, 2, 2, 4, 4]
          && (0..<7).map { predicates.rowType(forRow: $0).rawValue } == [1, 0, 1, 0, 1, 0, 0], "setting a predicate builds its rows")
    check((predicates.objectValue as? NSPredicate) == shown && predicates.predicate == shown, "and the rows give it back")
    check(predicates.predicate(forRow: 1) == nil, "QUIRK: a predicate editor has no predicate for a single row")
    predicates.objectValue = NSPredicate(format: "age == 2")
    check(predicates.numberOfRows == 1 && predicates.rowType(forRow: 0) == .simple && predicates.predicate?.predicateFormat == "age == 2", "a comparison is one row")
    predicates.objectValue = NSPredicate(format: "name == 'bob' AND age < 2")
    (predicates.displayValues(forRow: 1).last as? NSTextField)?.stringValue = "alice"
    check(predicates.predicate?.predicateFormat == "name == \"bob\" AND age < 2", "typing does not change the predicate at once")
    predicates.reloadPredicate()
    check(predicates.predicate?.predicateFormat == "name == \"alice\" AND age < 2", "reloading reads what was typed")
    predicates.objectValue = nil
    check(predicates.numberOfRows == 0 && predicates.predicate == nil, "nil removes the rows")
    let bare = NSPredicateEditor(frame: .zero)
    bare.addRow(nil)
    check(bare.numberOfRows == 2 && bare.criteria(forRow: 1).isEmpty && bare.predicate?.predicateFormat == "TRUEPREDICATE", "QUIRK: without comparison templates a row has no criteria")
    bare.rowTemplates = [compound, ages]
    check(bare.numberOfRows == 1 && bare.rowType(forRow: 0) == .compound, "QUIRK: new templates build the rows again from the predicate")
}
