import AppKitPrivate
import PerryObjCInterop

/// An entry of a dictionary controller's dictionary. What is set in it goes
/// into the dictionary.
@ObjCClass("NSDictionaryControllerKeyValuePair")
open class NSDictionaryControllerKeyValuePair: NSObject {
    weak var controller: NSDictionaryController?
    var key: String?
    var value: NSObject?
    /// A name set for the key, instead of the controller's.
    var ownLocalizedKey: String?

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("key") func pairKey() -> String? { key }
    @ObjCMethod("setKey:")
    func setKey(_ newKey: String?) {
        let old = key
        key = newKey
        controller?.entryChanged(self, from: old)
    }
    @ObjCMethod("value") func pairValue() -> NSObject? { value }
    @ObjCMethod("setValue:")
    func setValue(_ newValue: NSObject?) {
        value = newValue
        controller?.entryChanged(self, from: key)
    }
    @ObjCMethod("localizedKey") func localizedKey() -> String? { ownLocalizedKey ?? key.map { controller?.localized($0) ?? $0 } }
    @ObjCMethod("setLocalizedKey:") func setLocalizedKey(_ value: String?) { ownLocalizedKey = value }
    @ObjCMethod("isExplicitlyIncluded") func isExplicitlyIncluded() -> Bool { key.map { controller?.includedKeys.contains($0) ?? false } ?? false }
    @ObjCMethod("explicitlyIncluded") func explicitlyIncluded() -> Bool { isExplicitlyIncluded() }
}

/// An array controller whose content is a dictionary: its objects are the
/// entries, sorted by key. Included keys have a pair whether the dictionary
/// has them or not, and excluded ones never do.
@ObjCClass("NSDictionaryController")
open class NSDictionaryController: NSArrayController {
    var initialKey = "key"
    var initialValue: NSObject? = NSObject(objCReturnValue: "value".objCReturnValue())
    var includedKeys: [String] = []
    var excludedKeys: [String] = []
    var localizedKeys: NSObject?
    var localizedKeyTable: String?
    /// The pairs by key, kept as the content is arranged again so that the
    /// selection stays with its entries.
    private var pairs: [String: NSDictionaryControllerKeyValuePair] = [:]

    @ObjCMethod("init")
    public required init() {
        super.init()
        sortByKey()
    }

    @ObjCMethod("initWithContent:")
    public required init(content: NSObject?) {
        super.init()
        sortByKey()
        setContent(content)
    }

    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) {
        super.init(coder: coder)
        if sortDescriptors == nil { sortByKey() }
        guard let coder else { return }
        let decoded = Coder(coder: coder)
        initialKey = decoded.string("NSInitialKey") ?? initialKey
        initialValue = decoded.object("NSInitialValue") ?? initialValue
        includedKeys = Self.strings(decoded.object("NSIncludedKeys"))
        excludedKeys = Self.strings(decoded.object("NSExcludedKeys"))
        localizedKeyTable = decoded.string("NSLocalizedKeyTableFileName")
    }

    private func sortByKey() {
        typealias Make = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer?, Bool) -> UnsafeMutableRawPointer?
        guard let descriptor = Classes.named("NSSortDescriptor")?.pointer else { return }
        sortDescriptors = unsafeBitCast(ObjCRuntime.msgSend, to: Make.self)(descriptor, ObjCRuntime.selector("sortDescriptorWithKey:ascending:"),
                                                                           "key".objCArgument(), true).map { NSMutableArray.of([NSObject($0)]) }
    }

    private static func strings(_ object: NSObject?) -> [String] {
        object?.as(NSArray.self)?.elements.compactMap { $0.responds(to: "UTF8String") ? $0.stringValue : nil } ?? []
    }

    private static func array(_ strings: [String]) -> NSObject {
        NSMutableArray.of(strings.map { NSObject(objCReturnValue: $0.objCReturnValue()) })
    }

    private var dictionary: NSDictionary? { content?.as(NSDictionary.self) }

    private var contentKeys: [String] {
        guard let dictionary, let keys = Send.object(dictionary.objcObject, "allKeys") else { return [] }
        return Self.strings(NSObject(keys))
    }

    func localized(_ key: String) -> String {
        if let name = localizedKeys?.as(NSDictionary.self)?.object(forKey: key) { return name.stringValue }
        guard let localizedKeyTable else { return key }
        return Send.object(NSBundle.main().objcObject, "localizedStringForKey:value:table:", key.objCArgument(), key.objCArgument(),
                           localizedKeyTable.objCArgument()).map { NSObject($0).stringValue } ?? key
    }

    // MARK: Entries

    override var contentArray: [NSObject] {
        let present = contentKeys
        let keys = (present + includedKeys.filter { !present.contains($0) }).filter { !excludedKeys.contains($0) }
        var kept: [String: NSDictionaryControllerKeyValuePair] = [:]
        for key in keys {
            let pair = pairs[key] ?? makePair()
            pair.controller = self
            pair.key = key
            pair.value = dictionary?.object(forKey: key)
            kept[key] = pair
        }
        pairs = kept
        return keys.compactMap { kept[$0] }
    }

    private func makePair() -> NSDictionaryControllerKeyValuePair {
        newObject().flatMap { NSObject(objcObject: $0, ownership: .adopt).as(NSDictionaryControllerKeyValuePair.self) } ?? NSDictionaryControllerKeyValuePair()
    }

    /// The dictionary changed in place, or a copy that can be when it can't,
    /// which then goes to what the content is bound to.
    private func edit(_ body: (NSMutableDictionary) -> Void) {
        if let mutable = content?.as(NSMutableDictionary.self) { return body(mutable) }
        let copy = NSMutableDictionary.empty()
        if let content { Send.void(copy.objcObject, "addEntriesFromDictionary:", content.objcObject) }
        body(copy)
        content = copy
        BindingTable.bindings[objcObject]?["contentDictionary"]?.push(copy)
    }

    /// A pair's key or value was set.
    func entryChanged(_ pair: NSDictionaryControllerKeyValuePair, from old: String?) {
        // A pair not put in the dictionary yet has nothing to change there.
        guard let old, pairs[old] === pair else { return }
        edit { dictionary in
            if old != pair.key { Send.void(dictionary.objcObject, "removeObjectForKey:", old.objCArgument()) }
            // An entry has to have a value: one without has the initial one.
            if let key = pair.key, let value = pair.value ?? initialValue { dictionary.set(value, forKey: key) }
        }
        guard old != pair.key else { return }
        pairs[old] = nil
        if let key = pair.key { pairs[key] = pair }
    }

    @ObjCMethod("newObject")
    override func newObject() -> UnsafeMutableRawPointer? {
        guard let cls = Classes.named("NSDictionaryControllerKeyValuePair") else { return nil }
        return Send.object(Send.object(cls.pointer, "alloc"), "init")
    }

    /// The initial key, numbered when the dictionary has it: key, key1, key2.
    private func unusedKey() -> String {
        let used = Set(contentKeys)
        var key = initialKey, number = 0
        while used.contains(key) {
            number += 1
            key = initialKey + String(number)
        }
        return key
    }

    private func insert(_ added: [NSObject]) {
        var keys: [String] = []
        for case let pair? in added.map({ $0.as(NSDictionaryControllerKeyValuePair.self) }) {
            let key = pair.key ?? unusedKey()
            pair.controller = self
            pair.key = key
            if pair.value == nil { pair.value = initialValue }
            guard let value = pair.value else { continue }
            pairs[key] = pair
            edit { $0.set(value, forKey: key) }
            keys.append(key)
        }
        guard !keys.isEmpty else { return }
        rearrangeObjects()
        if selectsInsertedObjects { _ = setSelectedObjects(NSMutableArray.of(keys.compactMap { pairs[$0] })) }
    }

    @ObjCMethod("addObjects:")
    override func addObjects(_ objects: NSObject?) { insert(objects?.as(NSArray.self)?.elements ?? []) }

    @ObjCMethod("insertObject:atArrangedObjectIndex:")
    override func insert(_ object: NSObject?, atArrangedObjectIndex index: Int) { insert(object.map { [$0] } ?? []) }

    @ObjCMethod("removeObjects:")
    override func removeObjects(_ objects: NSObject?) {
        let keys = objects?.as(NSArray.self)?.elements.compactMap { $0.as(NSDictionaryControllerKeyValuePair.self)?.key } ?? []
        guard !keys.isEmpty else { return }
        edit { dictionary in for key in keys { Send.void(dictionary.objcObject, "removeObjectForKey:", key.objCArgument()) } }
        rearrangeObjects()
    }

    @ObjCMethod("removeObject:")
    override func removeObject(_ object: NSObject?) { removeObjects(object.map { NSMutableArray.of([$0]) }) }

    // MARK: Accessors

    @ObjCMethod("initialKey") func controllerInitialKey() -> String { initialKey }
    @ObjCMethod("setInitialKey:") func setInitialKey(_ value: String?) { initialKey = value ?? "" }
    @ObjCMethod("initialValue") func controllerInitialValue() -> NSObject? { initialValue }
    @ObjCMethod("setInitialValue:") func setInitialValue(_ value: NSObject?) { initialValue = value }
    @ObjCMethod("includedKeys") func controllerIncludedKeys() -> NSObject { Self.array(includedKeys) }
    @ObjCMethod("setIncludedKeys:") func setIncludedKeys(_ value: NSObject?) { includedKeys = Self.strings(value); rearrangeObjects() }
    @ObjCMethod("excludedKeys") func controllerExcludedKeys() -> NSObject { Self.array(excludedKeys) }
    @ObjCMethod("setExcludedKeys:") func setExcludedKeys(_ value: NSObject?) { excludedKeys = Self.strings(value); rearrangeObjects() }
    @ObjCMethod("localizedKeyDictionary") func localizedKeyDictionary() -> NSObject { localizedKeys ?? NSMutableDictionary.empty() }
    @ObjCMethod("setLocalizedKeyDictionary:") func setLocalizedKeyDictionary(_ value: NSObject?) { localizedKeys = value }
    @ObjCMethod("localizedKeyTable") func controllerLocalizedKeyTable() -> String? { localizedKeyTable }
    @ObjCMethod("setLocalizedKeyTable:") func setLocalizedKeyTable(_ value: String?) { localizedKeyTable = value }
}
