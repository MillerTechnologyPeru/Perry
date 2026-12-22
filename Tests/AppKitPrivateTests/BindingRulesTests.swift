import Testing
@testable import AppKitPrivate

@Test func bindingNamesSplitIntoKindAndNumber() {
    #expect(BindingRules.kind(of: "enabled2") == "enabled")
    #expect(BindingRules.number(of: "enabled2") == "2")
    #expect(BindingRules.kind(of: "displayPatternValue10") == "displayPatternValue")
    #expect(BindingRules.number(of: "value") == "")
    #expect(BindingRules.setterName(for: "enabled") == "setEnabled:")
}

@Test func conditionsCombineByKind() {
    #expect(BindingRules.combine([true, true], kind: "enabled"))
    #expect(!BindingRules.combine([true, false], kind: "enabled"))
    #expect(!BindingRules.combine([true, false], kind: "editable"))
    #expect(BindingRules.combine([false, true], kind: "hidden"))
    #expect(!BindingRules.combine([false, false], kind: "hidden"))
    #expect(BindingRules.combine([], kind: "enabled"))
}

@Test func displayPatternsAreFilled() {
    let text = BindingRules.fill(pattern: "%{value1}@ of %{value2}@ (%{value10}@)", key: "value",
                                 values: ["1": "a", "2": "b", "10": "j"])
    #expect(text == "a of b (j)")
    #expect(BindingRules.fill(pattern: "%{value3}@", key: "value", values: ["1": "a"]) == "%{value3}@")
    #expect(BindingRules.patternKey(forKind: "displayPatternTitle") == "title")
    #expect(BindingRules.patternKey(forKind: "displayPatternValue") == "value")
}

@Test func keyPathsAreSplit() {
    let split = BindingRules.splitArranged("controller.arrangedObjects.name")
    #expect(split?.controller == "controller" && split?.row == "name")
    #expect(BindingRules.splitArranged("selection.name") == nil)
    #expect(BindingRules.selectionKey(of: "selection.name.first") == "name.first")
    #expect(BindingRules.selectionKey(of: "content") == nil)
}

@Test func bindingsReportTheirOptions() {
    #expect(BindingRules.defaultOptionNames.count == 7)
    #expect(BindingRules.textValueOptions.count == 14)
    #expect(BindingRules.textValueOptions.contains { $0.0 == "NSNoSelectionPlaceholder" && $0.1 == .text("No Selection") })
    #expect(BindingRules.textValueOptions.contains { $0.0 == "NSMultipleValuesPlaceholder" && $0.1 == .text("Multiple Values") })
}

@Test func exposedBindingsHaveValueClasses() {
    #expect(BindingRules.exposedByClass["NSObject"] == nil)
    #expect(BindingRules.exposedByClass["NSTextField"]?.contains("value") == true)
    #expect(BindingRules.valueClassName(forBinding: "value", textual: true) == "NSString")
    #expect(BindingRules.valueClassName(forBinding: "value", textual: false) == "NSNumber")
    #expect(BindingRules.valueClassName(forBinding: "enabled2", textual: true) == "NSNumber")
    #expect(BindingRules.valueClassName(forBinding: "target", textual: false) == nil)
}
