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
    /// How many times over the bound value is being applied, when the choice
    /// a control tells of isn't the user's.
    var updates = 0
    /// A table column's: the key of each row's object, the column asking
    /// rather than observing it.
    var rowKeyPath = ""
    var observing = false
    private var usesFieldPlaceholder = false
    private var defaultsObservation: (object: NSObject, key: String)?
    /// A pop-up button's item for a value none of its own has.
    var placeholder: NSMenuItem?

    @ObjCMethod("init")
    public required override init() { super.init() }

    var updatesContinuously: Bool {
        options?.as(NSDictionary.self)?.object(forKey: "NSContinuouslyUpdatesValue").map { Send.bool($0.objcObject, "boolValue") } ?? false
    }

    /// The receiver's object value to the bound object.
    func push() {
        guard let receiver, observed != nil, !pushing, Send.responds(receiver, "objectValue") else { return }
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
        push(value)
    }

    /// The value, back through the binding's transformer if it has one, set
    /// in the bound object.
    func push(_ newValue: NSObject?) {
        guard let observed, !pushing, updates == 0 else { return }
        var value = newValue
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
        if let receiver, let column = NSObject(receiver).as(NSTableColumn.self), attach(to: column) { return }
        // A field displays the null placeholder separately from its editable
        // value. Keep it on the cell when the binding is removed or replaced.
        if name == "value", let receiver, let field = NSObject(receiver).as(NSTextField.self),
           let hint = options?.as(NSDictionary.self)?.object(forKey: "NSNullPlaceholder") {
            if hint.as(NSAttributedString.self) != nil {
                field.setPlaceholderAttributedString(hint)
                usesFieldPlaceholder = true
            } else if hint.responds(to: "UTF8String"),
                      let allocated = Send.object(Classes.named("NSAttributedString")?.pointer, "alloc"),
                      let text = Send.object(allocated, "initWithString:", hint.objcObject) {
                field.setPlaceholderAttributedString(NSObject(objcObject: text, ownership: .adopt))
                usesFieldPlaceholder = true
            }
        }
        observing = true
        // A controller's values proxy also reads changes made directly
        // to NSUserDefaults. Observe the underlying key once, but keep
        // reading and writing through the controller for initial values.
        if keyPath.hasPrefix("values."), let defaults = observed.as(NSUserDefaultsController.self)?.defaults {
            let key = String(keyPath.dropFirst("values.".count))
            if !key.isEmpty && !key.contains(".") { defaultsObservation = (defaults, key) }
        }
        // NSKeyValueObservingOptionInitial | New.
        let source = defaultsObservation ?? (object: observed, key: keyPath)
        let path = NSObject(objCReturnValue: source.key.objCReturnValue())
        accessingKeys { send(source.object.objcObject, "addObserver:forKeyPath:options:context:", objcObject, path.objcObject, 5, nil) }
    }

    func stop() {
        guard let observed else { return }
        if observing {
            let source = defaultsObservation ?? (object: observed, key: keyPath)
            let path = NSObject(objCReturnValue: source.key.objCReturnValue())
            accessingKeys { Send.void(source.object.objcObject, "removeObserver:forKeyPath:", objcObject, path.objcObject) }
            defaultsObservation = nil
            observing = false
        }
        self.observed = nil
    }

    @ObjCMethod("observeValueForKeyPath:ofObject:change:context:")
    func observeValue(forKeyPath path: String?, of object: NSObject?, change: NSObject?, context: UnsafeMutableRawPointer?) {
        update()
    }

    func option(_ name: String) -> NSObject? { options?.as(NSDictionary.self)?.object(forKey: name) }

    func read(_ path: String, of object: NSObject) -> NSObject? {
        var value: NSObject?
        accessingKeys { value = object.sendValue(forKeyPath: path) }
        return value
    }

    /// The bound value, transformed as the options say.
    func currentValue() -> NSObject? { converted(observed.flatMap { read(keyPath, of: $0) }) }

    func converted(_ bound: NSObject?) -> NSObject? {
        var value = bound
        let options = self.options?.as(NSDictionary.self)
        if let name = options?.object(forKey: "NSValueTransformerName"),
           let transformerClass = Classes.named("NSValueTransformer"),
           let transformer = Send.object(transformerClass.pointer, "valueTransformerForName:", name.objcObject) {
            value = Send.object(transformer, "transformedValue:", value?.objcObject).map(NSObject.init)
        } else if let transformer = options?.object(forKey: "NSValueTransformer") {
            value = Send.object(transformer.objcObject, "transformedValue:", value?.objcObject).map(NSObject.init)
        }
        if value == nil, !usesFieldPlaceholder, let placeholder = options?.object(forKey: "NSNullPlaceholder") { value = placeholder }
        return value
    }

    /// The bound value set in the receiver.
    func update() {
        // Assigning the receiver can synchronously notify this binding
        // again through a second binding. Let other bindings propagate,
        // but stop a cycle when it returns to the same receiver and key.
        guard let receiver, let observed, observing, !pushing, updates == 0 else { return }
        updates += 1
        defer { updates -= 1 }
        let value = currentValue()
        let target = NSObject(receiver)
        if applySpecially(value, to: target) { return }
        switch name {
        case "value":
            if target.as(NSMenuItem.self) != nil {
                // Menu items display the bound value as their checkmark.
                // Keep the signed mixed state and leave missing values alone.
                guard let value, value.responds(to: "integerValue") else { return }
                send(receiver, "setState:", int: Send.integer(value.objcObject, "integerValue"))
            } else if target.responds(to: "setObjectValue:") {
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
        case "contentDictionary" where target.as(NSDictionaryController.self) != nil:
            Send.void(receiver, "setContent:", value?.objcObject)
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
    /// name. Receivers without a matching setter keep their current value.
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

/// Goes when the object it's associated with does, and the object's
/// bindings with it.
@ObjCClass("_PerryBindingsOwner")
final class _PerryBindingsOwner: NSObject {
    var receiver: UnsafeMutableRawPointer?

    @ObjCMethod("init")
    public required override init() { super.init() }

    deinit {
        guard let receiver, let bindings = BindingTable.bindings.removeValue(forKey: receiver) else { return }
        for binding in bindings.values {
            binding.receiver = nil
            binding.stop()
        }
    }

    private typealias Associate = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer?, UInt) -> Void
    private static let associate = Symbols.symbol("/usr/lib/libobjc.A.dylib", "_objc_setAssociatedObject")
        .map { unsafeBitCast($0, to: Associate.self) }
    nonisolated(unsafe) private static let key = UnsafeMutablePointer<UInt8>.allocate(capacity: 1)

    static func follow(_ receiver: UnsafeMutableRawPointer) {
        let owner = _PerryBindingsOwner()
        owner.receiver = receiver
        associate?(receiver, key, owner.objcObject, 1)   // OBJC_ASSOCIATION_RETAIN_NONATOMIC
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
        if bindings[receiver] == nil { _PerryBindingsOwner.follow(receiver) }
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
    static let NSFilterPredicateBinding = "filterPredicate"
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
    static let NSDisplayPatternTitleBinding = "displayPatternTitle"
    static let NSDisplayPatternValueBinding = "displayPatternValue"
    static let NSContentObjectsBinding = "contentObjects"
    static let NSSelectedIdentifierBinding = "selectedIdentifier"
    static let NSSelectedLabelBinding = "selectedLabel"
    static let NSLabelBinding = "label"
    static let NSVisibleBinding = "visible"
    static let NSPredicateFormatBindingOption = "NSPredicateFormat"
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
