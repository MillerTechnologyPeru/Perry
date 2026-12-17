import PerryObjCInterop

// Cocoa bindings, NSObject's NSKeyValueBindingCreation: a binding observes
// the bound object's key path and sets the receiver's binding from it, now
// and whenever it changes. The binding name is the receiver's key ("value"
// is a control's object value), unless it is one of the names below.
// A control's "value" goes back to the bound object when the user changes
// it: as its action is sent, when a text field's editing ends, and as its
// text changes if the binding updates continuously. Other changes made in
// the receiver go back only through -setValue:forKey: on the binding name,
// which the app calls itself.

private typealias Object = UnsafeMutableRawPointer

private func send(_ receiver: Object?, _ selector: String, _ observer: Object?, _ keyPath: Object?, _ options: UInt, _ context: Object?) {
    typealias Fn = @convention(c) (Object?, UnsafeRawPointer, Object?, Object?, UInt, Object?) -> Void
    unsafeBitCast(ObjCRuntime.msgSend, to: Fn.self)(receiver, ObjCRuntime.selector(selector), observer, keyPath, options, context)
}

private func send(_ receiver: Object?, _ selector: String, int value: Int) {
    typealias Fn = @convention(c) (Object?, UnsafeRawPointer, Int) -> Void
    unsafeBitCast(ObjCRuntime.msgSend, to: Fn.self)(receiver, ObjCRuntime.selector(selector), value)
}

private func integer(_ receiver: Object?) -> Int {
    typealias Fn = @convention(c) (Object?, UnsafeRawPointer) -> Int
    return unsafeBitCast(ObjCRuntime.msgSend, to: Fn.self)(receiver, ObjCRuntime.selector("integerValue"))
}

/// Runs `body`, a binding's use of its key path, where a key the bound
/// object lacks is reported rather than fatal.
private func accessingKeys(_ body: () -> Void) {
    let cls = Classes.named("NSObject")?.pointer
    Send.void(cls, "_perryBeginBindingAccess")
    defer { Send.void(cls, "_perryEndBindingAccess") }
    body()
}

@ObjCClass("_PerryBinding")
final class _PerryBinding: NSObject {
    /// Not retained: the receiver owns its bindings.
    var receiver: UnsafeMutableRawPointer?
    var name = ""
    var observed: NSObject?
    var keyPath = ""
    var options: NSObject?
    /// Set while the receiver's value goes to the bound object, whose
    /// change then isn't set back in the receiver (a text field being
    /// typed in keeps its text).
    var pushing = false

    @ObjCMethod("init")
    public required override init() { super.init() }

    var updatesContinuously: Bool {
        options?.as(NSDictionary.self)?.object(forKey: "NSContinuouslyUpdatesValue").map { Send.bool($0.objcObject, "boolValue") } ?? false
    }

    /// The receiver's object value, back through the binding's transformer
    /// if it has one, set in the bound object.
    func push() {
        guard let receiver, let observed, !pushing, Send.responds(receiver, "objectValue") else { return }
        var value = Send.object(receiver, "objectValue").map(NSObject.init)
        // Text typed in a field with a formatter is the formatter's object
        // for it, as AppKit validates the editing; text the formatter
        // can't read changes nothing.
        if let text = value, text.responds(to: "UTF8String"), Send.responds(receiver, "formatter"),
           let formatter = Send.object(receiver, "formatter") {
            typealias Parse = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutablePointer<UnsafeMutableRawPointer?>,
                                              UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Bool
            var parsed: UnsafeMutableRawPointer?
            guard unsafeBitCast(ObjCRuntime.msgSend, to: Parse.self)(formatter, ObjCRuntime.selector("getObjectValue:forString:errorDescription:"),
                                                                    &parsed, text.objcObject, nil) else {
                Trace.log("binding: \(keyPath) keeps its value, the formatter not reading \(String(objCArgument: text.objcObject))")
                return
            }
            value = parsed.map(NSObject.init)
        }
        let options = self.options?.as(NSDictionary.self)
        var transformer = options?.object(forKey: "NSValueTransformer")?.objcObject
        if let name = options?.object(forKey: "NSValueTransformerName"), let transformerClass = Classes.named("NSValueTransformer") {
            transformer = Send.object(transformerClass.pointer, "valueTransformerForName:", name.objcObject)
        }
        if let transformer {
            guard Send.bool(Send.object(transformer, "class"), "allowsReverseTransformation") else { return }
            value = Send.object(transformer, "reverseTransformedValue:", value?.objcObject).map(NSObject.init)
        }
        Trace.log("binding: \(keyPath) takes \(value.map { Send.object($0.objcObject, "description").map { String(objCArgument: $0) } ?? "" } ?? "nil")")
        pushing = true
        defer { pushing = false }
        let path = NSObject(objCReturnValue: keyPath.objCReturnValue())
        accessingKeys { Send.void(observed.objcObject, "setValue:forKeyPath:", value?.objcObject, path.objcObject) }
    }

    func start() {
        guard let observed else { return }
        // NSKeyValueObservingOptionInitial | New.
        let path = NSObject(objCReturnValue: keyPath.objCReturnValue())
        accessingKeys { send(observed.objcObject, "addObserver:forKeyPath:options:context:", objcObject, path.objcObject, 5, nil) }
    }

    func stop() {
        guard let observed else { return }
        let path = NSObject(objCReturnValue: keyPath.objCReturnValue())
        accessingKeys { Send.void(observed.objcObject, "removeObserver:forKeyPath:", objcObject, path.objcObject) }
        self.observed = nil
    }

    @ObjCMethod("observeValueForKeyPath:ofObject:change:context:")
    func observeValue(forKeyPath path: String?, of object: NSObject?, change: NSObject?, context: UnsafeMutableRawPointer?) {
        update()
    }

    /// The bound value, transformed as the options say, set in the receiver.
    func update() {
        guard let receiver, let observed, !pushing else { return }
        var value: NSObject?
        accessingKeys { value = observed.sendValue(forKeyPath: keyPath) }
        let options = self.options?.as(NSDictionary.self)
        if let name = options?.object(forKey: "NSValueTransformerName"),
           let transformerClass = Classes.named("NSValueTransformer"),
           let transformer = Send.object(transformerClass.pointer, "valueTransformerForName:", name.objcObject) {
            value = Send.object(transformer, "transformedValue:", value?.objcObject).map(NSObject.init)
        } else if let transformer = options?.object(forKey: "NSValueTransformer") {
            value = Send.object(transformer.objcObject, "transformedValue:", value?.objcObject).map(NSObject.init)
        }
        if value == nil, let placeholder = options?.object(forKey: "NSNullPlaceholder") { value = placeholder }
        let target = NSObject(receiver)
        switch name {
        case "value":
            if target.responds(to: "setObjectValue:") {
                Send.void(receiver, "setObjectValue:", value?.objcObject)
            } else {
                assign(target, value)
            }
        case "hidden", "enabled", "editable", "selectable":
            let setter = "set" + name.prefix(1).uppercased() + name.dropFirst() + ":"
            guard target.responds(to: setter) else { return }
            if let value, !value.responds(to: "boolValue") {
                Trace.log("binding \(name) for \(keyPath) has a non-Boolean value; skipped")
                return
            }
            Send.void(receiver, setter, bool: Send.bool(value?.objcObject, "boolValue"))
        case "content" where target.as(NSTableView.self) != nil:
            // A table's or outline's rows, or a tree controller's nodes.
            target.as(NSTableView.self)?.bindContent(value, from: observed)
        case "selectionIndex":
            if target.responds(to: "setSelectionIndex:"), let value, value.responds(to: "integerValue") {
                send(receiver, "setSelectionIndex:", int: integer(value.objcObject))
            }
        case "title" where value?.as(NSAttributedString.self) != nil && target.responds(to: "setAttributedTitle:"):
            Send.void(receiver, "setAttributedTitle:", value?.objcObject)
        case "title", "toolTip", "font", "textColor", "image", "contentArray", "content", "contentObject",
             "selectionIndexes", "sortDescriptors", "selectedIndex", "selectedTag", "selectedObject", "selectedValue":
            let setter = "set" + name.prefix(1).uppercased() + name.dropFirst() + ":"
            // A pop-up button or segmented control selects by index or tag.
            let selector = name == "selectedIndex" ? "selectItemAtIndex:" : "selectItemWithTag:"
            if name == "selectedIndex" || name == "selectedTag", target.responds(to: selector) {
                send(receiver, selector, int: value.map { integer($0.objcObject) } ?? -1)
            } else if name == "selectedIndex", target.responds(to: "selectTabViewItemAtIndex:") {
                send(receiver, "selectTabViewItemAtIndex:", int: value.map { integer($0.objcObject) } ?? -1)
            } else if target.responds(to: setter) {
                Send.void(receiver, setter, value?.objcObject)
            } else {
                assign(target, value)
            }
        default:
            assign(target, value)
        }
    }

    /// Sets the bound value through the receiver's setter for the binding's
    /// name; a receiver with none (a menu item's "value", say) keeps what it
    /// has, as AppKit's binders do for names they don't apply.
    private func assign(_ target: NSObject, _ value: NSObject?) {
        let setter = "set" + name.prefix(1).uppercased() + name.dropFirst() + ":"
        if target.responds(to: setter) {
            // KVC unboxes scalar values and sends each setter with its
            // declared argument type.
            accessingKeys {
                Send.void(target.objcObject, "setValue:forKey:", value?.objcObject, name.objCArgument())
            }
        } else {
            appKitWarning("binding \(name) of \(target.objCClass.pointer) has no setter; skipped")
        }
    }

    func info() -> NSObject {
        let dictionary = NSMutableDictionary.empty()
        if let observed { dictionary.set(observed, forKey: "NSObservedObject") }
        dictionary.set(NSObject(objCReturnValue: keyPath.objCReturnValue()), forKey: "NSObservedKeyPath")
        if let options { dictionary.set(options, forKey: "NSOptions") }
        return dictionary
    }
}

enum BindingTable {
    /// Each receiver's bindings by name.
    nonisolated(unsafe) static var bindings: [UnsafeMutableRawPointer: [String: _PerryBinding]] = [:]

    static func bind(_ receiver: UnsafeMutableRawPointer, _ name: String, to observed: NSObject, keyPath: String, options: NSObject?) {
        unbind(receiver, name)
        let binding = _PerryBinding()
        binding.receiver = receiver
        binding.name = name
        binding.observed = observed
        binding.keyPath = keyPath
        binding.options = options
        bindings[receiver, default: [:]][name] = binding
        binding.start()
    }

    /// A control's value, changed by the user, to the object its "value"
    /// is bound to; `continuously` for a change that isn't the last (text
    /// being typed), which only a binding that updates continuously takes.
    static func pushValue(of receiver: UnsafeMutableRawPointer, continuously: Bool = false) {
        // The binding is the control's, or its cell's (as Interface Builder
        // makes a text field's when the cell is what was selected).
        var binding = bindings[receiver]?["value"]
        if binding == nil, Send.responds(receiver, "cell"), let cell = Send.object(receiver, "cell") { binding = bindings[cell]?["value"] }
        guard let binding, !continuously || binding.updatesContinuously else { return }
        binding.push()
    }

    static func pushSelectedIndex(of receiver: UnsafeMutableRawPointer) {
        bindings[receiver]?["selectedIndex"]?.push()
    }

    static func unbind(_ receiver: UnsafeMutableRawPointer, _ name: String) {
        bindings[receiver]?.removeValue(forKey: name)?.stop()
        if bindings[receiver]?.isEmpty == true { bindings[receiver] = nil }
    }
}

/// Binding names, their options and the keys of -infoForBinding:.
@ObjCConstants
enum BindingNames {
    static let NSValueBinding = "value"
    static let NSHiddenBinding = "hidden"
    static let NSEnabledBinding = "enabled"
    static let NSEditableBinding = "editable"
    static let NSContentBinding = "content"
    static let NSContentArrayBinding = "contentArray"
    static let NSContentObjectBinding = "contentObject"
    static let NSContentValuesBinding = "contentValues"
    static let NSSelectionIndexesBinding = "selectionIndexes"
    static let NSSelectionIndexPathsBinding = "selectionIndexPaths"
    static let NSTitleBinding = "title"
    static let NSToolTipBinding = "toolTip"
    static let NSFontBinding = "font"
    static let NSTextColorBinding = "textColor"
    static let NSImageBinding = "image"
    static let NSSelectedIndexBinding = "selectedIndex"
    static let NSSelectedObjectBinding = "selectedObject"
    static let NSSelectedValueBinding = "selectedValue"
    static let NSSelectedTagBinding = "selectedTag"
    static let NSSortDescriptorsBinding = "sortDescriptors"
    static let NSSelectableBinding = "selectable"
    static let NSAlignmentBinding = "alignment"
    static let NSDataBinding = "data"
    static let NSDoubleClickArgumentBinding = "doubleClickArgument"
    static let NSDoubleClickTargetBinding = "doubleClickTarget"
    static let NSArgumentBinding = "argument"
    static let NSTargetBinding = "target"
    static let NSMaxValueBinding = "maxValue"
    static let NSMinValueBinding = "minValue"
    static let NSPredicateBinding = "predicate"
    static let NSContentSetBinding = "contentSet"
    static let NSManagedObjectContextBinding = "managedObjectContext"
    static let NSAnimateBinding = "animate"
    static let NSDisplayPatternBinding = "displayPattern"
    static let NSLabelBinding = "label"
    static let NSVisibleBinding = "visible"
    static let NSValueTransformerNameBindingOption = "NSValueTransformerName"
    static let NSValueTransformerBindingOption = "NSValueTransformer"
    static let NSNullPlaceholderBindingOption = "NSNullPlaceholder"
    static let NSNoSelectionPlaceholderBindingOption = "NSNoSelectionPlaceholder"
    static let NSMultipleValuesPlaceholderBindingOption = "NSMultipleValuesPlaceholder"
    static let NSNotApplicablePlaceholderBindingOption = "NSNotApplicablePlaceholder"
    static let NSContinuouslyUpdatesValueBindingOption = "NSContinuouslyUpdatesValue"
    static let NSRaisesForNotApplicableKeysBindingOption = "NSRaisesForNotApplicableKeys"
    static let NSAllowsEditingMultipleValuesSelectionBindingOption = "NSAllowsEditingMultipleValuesSelection"
    static let NSAllowsNullArgumentBindingOption = "NSAllowsNullArgument"
    static let NSAlwaysPresentsApplicationModalAlertsBindingOption = "NSAlwaysPresentsApplicationModalAlerts"
    static let NSConditionallySetsEditableBindingOption = "NSConditionallySetsEditable"
    static let NSConditionallySetsEnabledBindingOption = "NSConditionallySetsEnabled"
    static let NSConditionallySetsHiddenBindingOption = "NSConditionallySetsHidden"
    static let NSCreatesSortDescriptorBindingOption = "NSCreatesSortDescriptor"
    static let NSDeletesObjectsOnRemoveBindingOption = "NSDeletesObjectsOnRemove"
    static let NSDisplayNameBindingOption = "NSDisplayName"
    static let NSDisplayPatternBindingOption = "NSDisplayPattern"
    static let NSHandlesContentAsCompoundValueBindingOption = "NSHandlesContentAsCompoundValue"
    static let NSInsertsNullPlaceholderBindingOption = "NSInsertsNullPlaceholder"
    static let NSInvokesSeparatelyWithArrayObjectsBindingOption = "NSInvokesSeparatelyWithArrayObjects"
    static let NSValidatesImmediatelyBindingOption = "NSValidatesImmediately"
    static let NSSelectorNameBindingOption = "NSSelectorName"
    static let NSContentPlacementTagBindingOption = "NSContentPlacementTag"
    static let NSPredicateBindingOption = "NSPredicate"
    static let NSObservedObjectKey = "NSObservedObject"
    static let NSObservedKeyPathKey = "NSObservedKeyPath"
    static let NSOptionsKey = "NSOptions"
}

@ObjCCategory("NSKeyValueBindingCreation")
extension NSObject {
    @ObjCMethod("bind:toObject:withKeyPath:options:")
    func bind(_ name: String?, toObject observed: NSObject?, withKeyPath keyPath: String?, options: NSObject?) {
        guard let name, let observed, let keyPath else { return }
        BindingTable.bind(objcObject, name, to: observed, keyPath: keyPath, options: options)
    }

    @ObjCMethod("unbind:")
    func unbind(_ name: String?) {
        guard let name else { return }
        BindingTable.unbind(objcObject, name)
    }

    @ObjCMethod("infoForBinding:")
    func info(forBinding name: String?) -> NSObject? {
        guard let name else { return nil }
        return BindingTable.bindings[objcObject]?[name]?.info()
    }

    @ObjCMethod("exposedBindings")
    func exposedBindings() -> NSObject { NSMutableArray.of(["value", "hidden", "enabled"].map { NSObject(objCReturnValue: $0.objCReturnValue()) }) }

    @ObjCClassMethod("exposeBinding:") static func exposeBinding(_ name: String?) {}
    @ObjCMethod("valueClassForBinding:") func valueClass(forBinding name: String?) -> NSObject? { nil }
    @ObjCMethod("optionDescriptionsForBinding:") func optionDescriptions(forBinding name: String?) -> NSObject? { nil }
}
