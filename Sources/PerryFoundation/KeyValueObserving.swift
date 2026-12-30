import CPerryFoundation
import FoundationEssentials
import Glibc
import PerryObjCInterop

// Key-value observing as Darwin does it: an observed object's class
// becomes a subclass, NSKVONotifying_<Class>, whose -class answers the
// original and whose setters for observed keys send -willChangeValueForKey:
// and -didChangeValueForKey: around the original setter. The object gets
// its class back when its last observer is removed. Observers are notified
// newest first; a key's dependents (+keyPathsForValuesAffecting<Key>)
// change with it; a key path through other objects observes each of them
// in turn, following the path when an object along it is replaced.

/// One observer's registration for a key path of an object. A link is the
/// registration a key path makes on the next object along it: it reports
/// to the registration it serves instead of to an observer.
final class Observance {
    let observer: id?
    let keyPath: String
    let options: UInt
    let context: UnsafeMutableRawPointer?
    /// The keys of the observed object whose changes change the key path.
    var triggers: Set<String> = []
    /// For a link: the registration it serves and the object that one observes.
    var owner: (object: id, observance: Observance)?
    /// The link on the next object along the key path.
    var link: (target: id, observance: Observance)?
    /// A defaults controller reads through its values proxy (which applies
    /// initial values), even when the underlying defaults triggered the change.
    var readsThroughOwner = false

    func observedValue(on object: id) -> id {
        if readsThroughOwner, let owner {
            return owner.observance.reading { KeyValueObserving.value(owner.object, owner.observance.keyPath) }
        }
        return reading { KeyValueObserving.value(object, keyPath) }
    }

    /// Registered for a Cocoa binding: the reads observing it takes, such as
    /// of the rest of its path on a new object, tolerate missing keys too.
    private let forBinding = KeyValueCoding.bindingAccesses > 0

    func reading<T>(_ body: () -> T) -> T {
        guard forBinding else { return body() }
        KeyValueCoding.bindingAccesses += 1
        defer { KeyValueCoding.bindingAccesses -= 1 }
        return body()
    }

    var first: String { keyPath.split(separator: ".", maxSplits: 1).first.map(String.init) ?? keyPath }
    var rest: String? {
        let parts = keyPath.split(separator: ".", maxSplits: 1)
        return parts.count > 1 ? String(parts[1]) : nil
    }

    init(observer: id?, keyPath: String, options: UInt, context: UnsafeMutableRawPointer?) {
        self.observer = observer
        self.keyPath = keyPath
        self.options = options
        self.context = context
    }
}

enum KeyValueObserving {
    static let optionNew: UInt = 1, optionOld: UInt = 2, optionInitial: UInt = 4, optionPrior: UInt = 8
    static let setting: UInt = 1, insertion: UInt = 2, removal: UInt = 3, replacement: UInt = 4

    /// A class made for observed instances of another.
    final class Subclass {
        let original: Class
        /// Setter selectors replaced, and their keys.
        var setters: [UnsafeRawPointer: String] = [:]

        init(original: Class) {
            self.original = original
        }
    }

    /// A change between -willChange… and -didChange…, with each affected
    /// registration's old value (retained).
    struct Pending {
        let object: id
        let key: String
        let thread: pthread_t
        let kind: UInt
        let indexes: id?
        var entries: [(observance: Observance, old: id?)]
    }

    /// Recursive: removing a registration can remove the links it made.
    nonisolated(unsafe) static let lock: UnsafeMutablePointer<pthread_mutex_t> = {
        let lock = UnsafeMutablePointer<pthread_mutex_t>.allocate(capacity: 1)
        var attributes = pthread_mutexattr_t()
        pthread_mutexattr_init(&attributes)
        pthread_mutexattr_settype(&attributes, Int32(PTHREAD_MUTEX_RECURSIVE))
        pthread_mutex_init(lock, &attributes)
        return lock
    }()
    nonisolated(unsafe) static var subclasses: [Class: Subclass] = [:]
    nonisolated(unsafe) static var byOriginal: [Class: Class] = [:]
    nonisolated(unsafe) static var observances: [id: [Observance]] = [:]
    nonisolated(unsafe) static var pending: [Pending] = []
    /// The keys +setKeys:triggerChangeNotificationsForDependentKey: gave a
    /// class's dependent keys, by class and dependent key.
    nonisolated(unsafe) static var dependents: [UnsafeMutableRawPointer: [String: [String]]] = [:]
    /// The registrations -setSharedObservers: made, by object: the next
    /// snapshot set replaces them.
    nonisolated(unsafe) static var shared: [id: [Observance]] = [:]

    /// PERRY_KVO_TRACE: each registration added and removed.
    static let tracing = getenv("PERRY_KVO_TRACE") != nil

    static func trace(_ message: @autoclosure () -> String) {
        guard tracing else { return }
        let line = "perry: KVO: \(message())\n"
        _ = line.withCString { write(2, $0, strlen($0)) }
    }

    static func locked<T>(_ body: () -> T) -> T {
        pthread_mutex_lock(lock)
        defer { pthread_mutex_unlock(lock) }
        return body()
    }

    /// The class an object had before it was observed.
    static func original(_ object: id) -> Class {
        let cls = ObjC.objectGetClass(object)!
        return locked { subclasses[cls]?.original } ?? cls
    }

    // MARK: Subclasses

    static let classIMP: @convention(c) (id, SEL) -> UnsafeMutableRawPointer = { object, _ in
        UnsafeMutableRawPointer(original(object))
    }

    static let isKVOIMP: @convention(c) (id, SEL) -> Bool = { _, _ in true }

    /// Forgets the object's registrations, then deallocates it as its class does.
    static let deallocIMP: @convention(c) (id, SEL) -> Void = { object, selector in
        let cls = original(object)
        let forgotten: [Observance] = locked {
            deallocating.insert(object)
            shared[object] = nil
            implicitObjects.remove(object)
            return observances.removeValue(forKey: object) ?? []
        }
        for observance in forgotten {
            // A registration this one served as the rest of a key path no
            // longer leads here: it would take it away from an object gone.
            if let (_, served) = observance.owner, let (_, link) = served.link, link === observance { served.link = nil }
            unhook(observance)
        }
        let imp = ObjC.methodImplementation(cls, selector)!
        unsafeBitCast(imp, to: (@convention(c) (id, SEL) -> Void).self)(object, selector)
        locked { _ = deallocating.remove(object) }
    }

    /// The objects in -dealloc whose registrations were just forgotten: a
    /// class's own -dealloc may still remove them, which is then nothing.
    nonisolated(unsafe) static var deallocating: Set<id> = []

    static func subclass(of original: Class) -> Class {
        locked {
            if let existing = byOriginal[original] { return existing }
            // The class's own name: a metaclass's (a class object observed,
            // as Xcode 4 observes DVTPlatform's) is its class's, marked so
            // its subclass is not the instances' one.
            let className = ObjC.name(ofClass: UnsafeMutableRawPointer(original))
            let isMeta = ObjC.classIsMetaClass?(original) ?? false
            let name = "NSKVONotifying_" + (isMeta ? "META_" : "") + className
            let cls = name.withCString { ObjC.allocateClassPair(original, $0, 0) }!
            _ = ObjC.addMethod(cls, ObjC.selector("class"), unsafeBitCast(classIMP, to: UnsafeRawPointer.self), "#16@0:8")
            _ = ObjC.addMethod(cls, ObjC.selector("dealloc"), unsafeBitCast(deallocIMP, to: UnsafeRawPointer.self), "v16@0:8")
            _ = ObjC.addMethod(cls, ObjC.selector("_isKVOA"), unsafeBitCast(isKVOIMP, to: UnsafeRawPointer.self), "B16@0:8")
            ObjC.registerClassPair(cls)
            subclasses[cls] = Subclass(original: original)
            byOriginal[original] = cls
            return cls
        }
    }

    /// Replaces the setter for `key` in the object's subclass, when the class
    /// has one and notifies automatically for the key.
    static func notify(_ subclass: Class, original: Class, key: String) {
        let selector = ObjC.selector("set" + key.prefix(1).uppercased() + key.dropFirst() + ":")
        guard locked({ subclasses[subclass]?.setters[UnsafeRawPointer(selector)] }) == nil,
              let method = ObjC.instanceMethod(original, selector), let types = ObjC.methodTypes(method),
              ObjC.sendBool(UnsafeMutableRawPointer(original), ObjC.selector("automaticallyNotifiesObserversForKey:"),
                            Strings.autoreleased(key)) else { return }
        #if arch(powerpc)
        _ = setterIsDarwinCode
        #endif
        _ = ObjC.addMethod(subclass, selector, unsafeBitCast(perry_kvo_setter as @convention(c) () -> Void, to: UnsafeRawPointer.self), types)
        locked { subclasses[subclass]?.setters[UnsafeRawPointer(selector)] = key }
    }

    #if arch(powerpc)
    /// perry_kvo_setter takes Darwin's arguments itself (kvo_ppc.S).
    private static let setterIsDarwinCode: Void = {
        markDarwinCode(unsafeBitCast(perry_kvo_setter as @convention(c) () -> Void, to: UnsafeRawPointer.self))
    }()
    #endif

    /// The keys whose changes change `key`: itself and, in turn, those its
    /// +keyPathsForValuesAffectingValueForKey: name.
    static func triggers(_ cls: Class, _ key: String, into keys: inout Set<String>) {
        guard keys.insert(key).inserted else { return }
        let paths = ObjC.send(UnsafeMutableRawPointer(cls), ObjC.selector("keyPathsForValuesAffectingValueForKey:"),
                              Strings.autoreleased(key))
        for path in paths.map(Sets.elements) ?? [] {
            guard let path = Strings.value(of: path) else { continue }
            // "self.mode" is the object's own mode.
            guard let first = path.split(separator: ".").first(where: { $0 != "self" }) else { continue }
            triggers(cls, String(first), into: &keys)
        }
    }

    // MARK: Registration

    static func add(_ observance: Observance, to object: id) {
        let cls = original(object)
        var keys: Set<String> = []
        triggers(cls, KeyValueCoding.usesLiteralKeys(object) ? observance.keyPath : observance.first, into: &keys)
        observance.triggers = keys
        locked { observances[object, default: []].append(observance) }
        // A constant never changes, and is in memory that can't be written.
        if !isConstant(cls) {
            let subclass = subclass(of: cls)
            for key in keys { notify(subclass, original: cls, key: key) }
            if ObjC.objectGetClass(object) != subclass { _ = ObjC.objectSetClass(object, subclass) }
        }
        hook(observance, object)
    }

    /// One observer an NSKeyValueSharedObservers adds to each object a
    /// snapshot of it is set on.
    struct SharedRegistration {
        /// Unretained, as observers are.
        let observer: id
        let key: String
        let options: UInt
        let context: UnsafeMutableRawPointer?
    }

    /// Replaces the registrations an earlier snapshot made on the object
    /// with the snapshot's: newest last, so notified first, as Darwin's
    /// are. Darwin sends no initial notification for them.
    static func setShared(_ object: id, _ registrations: [SharedRegistration]) {
        let old = locked { shared.removeValue(forKey: object) ?? [] }
        for observance in old where locked({ observances[object]?.contains { $0 === observance } ?? false }) {
            remove(observance, from: object)
        }
        var added: [Observance] = []
        for registration in registrations {
            let observance = Observance(observer: registration.observer, keyPath: registration.key,
                                        options: registration.options & ~optionInitial, context: registration.context)
            add(observance, to: object)
            added.append(observance)
        }
        if !added.isEmpty { locked { shared[object] = added } }
    }

    static func remove(_ observance: Observance, from object: id) {
        unhook(observance)
        let empty: Bool = locked {
            observances[object]?.removeAll { $0 === observance }
            guard observances[object]?.isEmpty ?? true else { return false }
            observances[object] = nil
            return true
        }
        if empty, !isConstant(original(object)) { _ = ObjC.objectSetClass(object, original(object)) }
    }

    static func isObserved(_ object: id) -> Bool { locked { !(observances[object] ?? []).isEmpty } }

    /// Whether the class is that of the strings, numbers, arrays and
    /// dictionaries a compiler writes into a program.
    static func isConstant(_ cls: Class) -> Bool {
        let name = ObjC.name(ofClass: UnsafeMutableRawPointer(cls))
        return name.hasPrefix("NSConstant") || name == "__NSCFConstantString"
    }

    /// Observes the rest of a key path on the object the first key leads to.
    static func hook(_ observance: Observance, _ object: id) {
        guard let rest = observance.rest, !KeyValueCoding.usesLiteralKeys(object) else { return }
        observance.reading {
            guard let target = ObjC.send(object, ObjC.selector("valueForKey:"), Strings.autoreleased(observance.first)) else { return }
            let link = Observance(observer: nil, keyPath: rest, options: observance.options & ~optionInitial, context: nil)
            link.owner = (object, observance)
            // The values proxy writes through to NSUserDefaults. Observe
            // there so direct writes and controller writes each fire once.
            // Dotted preferences remain literal keys on the proxy.
            var source = target
            if observance.first == "values", !rest.contains("."), KeyValueCoding.usesLiteralKeys(target),
               let controller = ObjC.getClass("NSUserDefaultsController"), ObjC.isKind(object, of: controller),
               let defaults = ObjC.send(object, ObjC.selector("defaults")) {
                source = defaults
                link.readsThroughOwner = true
            }
            observance.link = (source, link)
            add(link, to: source)
        }
    }

    static func unhook(_ observance: Observance) {
        guard let (target, link) = observance.link else { return }
        observance.link = nil
        remove(link, from: target)
    }

    // MARK: Notifications

    static func value(_ object: id, _ keyPath: String) -> id {
        ObjC.send(object, ObjC.selector("valueForKeyPath:"), Strings.autoreleased(keyPath)) ?? Nulls.null
    }

    static func elements(_ object: id, _ key: String, _ indexes: id?) -> id? {
        ObjC.send(ObjC.send(object, ObjC.selector("valueForKey:"), Strings.autoreleased(key)),
                  ObjC.selector("objectsAtIndexes:"), indexes)
    }

    /// Sends the change to the observer, or up through the registration a link serves.
    static func deliver(_ observance: Observance, _ object: id, _ change: id?) {
        if let (owner, served) = observance.owner { return deliver(served, owner, change) }
        guard let observer = observance.observer else { return }
        unsafeBitCast(ObjC.msgSend, to: (@convention(c) (id, SEL, id?, id, id?, UnsafeMutableRawPointer?) -> Void).self)(
            observer, ObjC.selector("observeValueForKeyPath:ofObject:change:context:"),
            Strings.autoreleased(observance.keyPath), object, change, observance.context)
    }

    static func change(kind: UInt, new: id?, old: id?, indexes: id?, prior: Bool) -> id? {
        var entries: [(key: id, value: id)] = [(Strings.autoreleased("kind"), Numbers.make(nil, .unsigned(UInt64(kind)))!)]
        if let new { entries.append((Strings.autoreleased("new"), new)) }
        if let old { entries.append((Strings.autoreleased("old"), old)) }
        if let indexes { entries.append((Strings.autoreleased("indexes"), indexes)) }
        if prior { entries.append((Strings.autoreleased("notificationIsPrior"), perry_foundation_boolean(1))) }
        return Dictionaries.autoreleased(entries)
    }

    // Older clients install the notifying class themselves and return the
    // shared snapshot from -_implicitObservationInfo. Materialize its
    // registrations on first change, before reading any old values.
    nonisolated(unsafe) static var implicitClasses = Set<Class>()
    nonisolated(unsafe) static var implicitObjects = Set<id>()

    static func installImplicitObservers(_ object: id) {
        guard let cls = ObjC.objectGetClass(object),
              locked({ implicitClasses.contains(cls) && implicitObjects.insert(object).inserted }) else { return }
        let selector = ObjC.selector("_implicitObservationInfo")
        guard ObjC.instanceMethod(cls, selector) != nil, let snapshot = ObjC.send(object, selector),
              let storage = Storage.get(snapshot, as: SharedObserversStorage.self),
              storage.observableClass == original(object) else {
            _ = locked { implicitObjects.remove(object) }
            return
        }
        for entry in storage.registrations {
            let observation = Observance(observer: entry.observer, keyPath: entry.key,
                                         options: entry.options & ~optionInitial, context: entry.context)
            add(observation, to: object)
        }
    }

    static func willChange(_ object: id, _ key: String, kind: UInt, indexes: id?) {
        installImplicitObservers(object)
        let affected = locked { observances[object] ?? [] }.reversed().filter { $0.triggers.contains(key) }
        var entries: [(observance: Observance, old: id?)] = []
        for observance in affected {
            var old: id?
            if observance.options & optionOld != 0 {
                if kind == setting || observance.keyPath != key { old = observance.observedValue(on: object) }
                else if kind != insertion { old = observance.reading { elements(object, key, indexes) } }
            }
            if observance.options & optionPrior != 0 {
                deliver(observance, object, change(kind: kind, new: nil, old: old, indexes: indexes, prior: true))
            }
            // A dependency can change the object at the first component
            // just as a direct change to that component can.
            unhook(observance)
            entries.append((observance, ObjC.retain(old)))
        }
        let pendingChange = Pending(object: object, key: key, thread: pthread_self(), kind: kind,
                                    indexes: ObjC.retain(indexes), entries: entries)
        locked { pending.append(pendingChange) }
    }

    static func didChange(_ object: id, _ key: String) {
        let thread = pthread_self()
        guard let change = locked({ () -> Pending? in
            guard let index = pending.lastIndex(where: { $0.object == object && $0.key == key && pthread_equal($0.thread, thread) != 0 })
            else { return nil }
            return pending.remove(at: index)
        }) else { return }
        defer {
            ObjC.release(change.indexes)
            for entry in change.entries { ObjC.release(entry.old) }
        }
        for (observance, old) in change.entries {
            // Removed since the will-change.
            guard locked({ observances[object]?.contains { $0 === observance } ?? false }) else { continue }
            if observance.link == nil { hook(observance, object) }
            var new: id?
            if observance.options & optionNew != 0 {
                if change.kind == setting || observance.keyPath != key { new = observance.observedValue(on: object) }
                else if change.kind != removal { new = observance.reading { elements(object, key, change.indexes) } }
            }
            let indexes = observance.keyPath == key ? change.indexes : nil
            deliver(observance, object, Self.change(kind: change.kind, new: new, old: old, indexes: indexes, prior: false))
        }
    }
}

/// The setter perry_kvo_setter replaces: it sends -willChangeValueForKey:
/// and returns the class's own setter.
@c
public func perry_foundation_kvo_will(_ object: id, _ selector: SEL) -> UnsafeRawPointer? {
    let cls = ObjC.objectGetClass(object)!
    let (original, key) = KeyValueObserving.locked {
        (KeyValueObserving.subclasses[cls]?.original ?? cls, KeyValueObserving.subclasses[cls]?.setters[UnsafeRawPointer(selector)])
    }
    if let key { _ = ObjC.send(object, ObjC.selector("willChangeValueForKey:"), Strings.autoreleased(key)) }
    return ObjC.methodImplementation(original, selector)
}

@c
public func perry_foundation_kvo_did(_ object: id, _ selector: SEL) {
    let cls = ObjC.objectGetClass(object)!
    guard let key = KeyValueObserving.locked({ KeyValueObserving.subclasses[cls]?.setters[UnsafeRawPointer(selector)] }) else { return }
    _ = ObjC.send(object, ObjC.selector("didChangeValueForKey:"), Strings.autoreleased(key))
}

@ObjCCategory("KeyValueObserving")
extension NSObject {
    /// The observation info Foundation keeps for an object: here what was
    /// set, by object, else nil; Perry keeps its observers elsewhere.
    nonisolated(unsafe) static var observationInfos: [UnsafeMutableRawPointer: UnsafeMutableRawPointer] = [:]

    @ObjCMethod("observationInfo")
    func observationInfo() -> UnsafeMutableRawPointer? { KeyValueObserving.locked { NSObject.observationInfos[objcObject] } }

    @ObjCMethod("setObservationInfo:")
    func setObservationInfo(_ info: UnsafeMutableRawPointer?) {
        let object = objcObject
        KeyValueObserving.locked { NSObject.observationInfos[object] = info }
    }

    @ObjCMethod("addObserver:forKeyPath:options:context:")
    func addObserver(_ observer: ObjCObject?, forKeyPath keyPath: String, options: UInt, context: UnsafeMutableRawPointer?) {
        guard let observer else { return }
        KeyValueObserving.trace("add \(objcObject) \(ObjC.className(objcObject)) key \(keyPath) observer \(observer.objcObject) context \(String(describing: context))")
        let observance = Observance(observer: observer.objcObject, keyPath: keyPath, options: options, context: context)
        KeyValueObserving.add(observance, to: objcObject)
        if options & KeyValueObserving.optionInitial != 0 {
            let new = options & KeyValueObserving.optionNew != 0 ? KeyValueObserving.value(objcObject, keyPath) : nil
            KeyValueObserving.deliver(observance, objcObject,
                                      KeyValueObserving.change(kind: KeyValueObserving.setting, new: new, old: nil, indexes: nil, prior: false))
        }
    }

    /// The newest matching registration.
    private func removeObservance(_ observer: ObjCObject?, _ keyPath: String, matching context: UnsafeMutableRawPointer??) {
        let object = objcObject
        KeyValueObserving.trace("remove \(object) \(ObjC.className(object)) key \(keyPath) observer \(String(describing: observer?.objcObject)) context \(String(describing: context))")
        let found = KeyValueObserving.locked {
            KeyValueObserving.observances[object]?.last { observance in
                observance.observer == observer?.objcObject && observance.keyPath == keyPath
                    && (context.map { observance.context == $0 } ?? true)
            }
        }
        guard let found else {
            if KeyValueObserving.locked({ KeyValueObserving.deallocating.contains(object) }) { return }
            // Darwin raises, which apps catch: Sparkle 1.5 removes its
            // defaults observers whether or not it added them.
            Exceptions.raise(name: "NSRangeException",
                             reason: "Cannot remove an observer <\(ObjC.className(observer?.objcObject)) \(observer?.objcObject.debugDescription ?? "nil")> "
                                 + "for the key path \"\(keyPath)\" from <\(ObjC.className(UnsafeMutableRawPointer(KeyValueObserving.original(object)))) "
                                 + "\(object)> because it is not registered as an observer.")
        }
        KeyValueObserving.remove(found, from: object)
    }

    /// Observes the object with the observers a snapshot of an
    /// NSKeyValueSharedObservers holds, in place of the last snapshot set;
    /// nil removes them. The object must be of the snapshot's class.
    @ObjCMethod("setSharedObservers:")
    func setSharedObservers(_ snapshot: UnsafeMutableRawPointer?) {
        let object = objcObject
        guard let snapshot else { return KeyValueObserving.setShared(object, []) }
        guard let storage = Storage.get(snapshot, as: SharedObserversStorage.self) else { return }
        if let cls = storage.observableClass, !ObjC.isKind(object, of: cls) {
            Exceptions.raise(name: "NSInternalInconsistencyException",
                             reason: "<\(ObjC.className(object)): \(object)>: Attempted to set shared observers from snapshot "
                                 + "<\(ObjC.className(snapshot)): \(snapshot)>, which is targetting a different class")
        }
        KeyValueObserving.setShared(object, storage.registrations)
    }

    @ObjCMethod("removeObserver:forKeyPath:")
    func removeObserver(_ observer: ObjCObject?, forKeyPath keyPath: String) { removeObservance(observer, keyPath, matching: nil) }

    @ObjCMethod("removeObserver:forKeyPath:context:")
    func removeObserver(_ observer: ObjCObject?, forKeyPath keyPath: String, context: UnsafeMutableRawPointer?) {
        removeObservance(observer, keyPath, matching: .some(context))
    }

    @ObjCMethod("willChangeValueForKey:")
    func willChangeValue(forKey key: String) {
        KeyValueObserving.willChange(objcObject, key, kind: KeyValueObserving.setting, indexes: nil)
    }

    @ObjCMethod("didChangeValueForKey:")
    func didChangeValue(forKey key: String) {
        KeyValueObserving.trace("did change \(objcObject) \(ObjC.className(objcObject)) key \(key)")
        KeyValueObserving.didChange(objcObject, key)
        Operations.didChangeValue(objcObject, forKey: key)
        // An operation's -isReady and -isFinished may depend on other keys
        // (+keyPathsForValuesAffectingIsFinished naming a state, as the
        // sample operations of WWDC 2015 and Hulu's do): its queue, which
        // Darwin has observe them, hears of them changing with those.
        if Operations.isOperation(objcObject) {
            for dependent in ["isFinished", "isReady"] where dependent != key {
                var keys: Set<String> = []
                KeyValueObserving.triggers(KeyValueObserving.original(objcObject), dependent, into: &keys)
                if keys.contains(key) { Operations.didChangeValue(objcObject, forKey: dependent) }
            }
        }
    }

    @ObjCMethod("willChange:valuesAtIndexes:forKey:")
    func willChange(_ kind: UInt, valuesAt indexes: ObjCObject?, forKey key: String) {
        KeyValueObserving.willChange(objcObject, key, kind: kind, indexes: indexes?.objcObject)
    }

    @ObjCMethod("didChange:valuesAtIndexes:forKey:")
    func didChange(_ kind: UInt, valuesAt indexes: ObjCObject?, forKey key: String) { KeyValueObserving.didChange(objcObject, key) }

    @ObjCMethod("observeValueForKeyPath:ofObject:change:context:")
    func observeValue(forKeyPath keyPath: String, of object: ObjCObject?, change: ObjCObject?, context: UnsafeMutableRawPointer?) {
        foundationFatal("<\(ObjC.className(objcObject)): \(objcObject)>: An -observeValueForKeyPath:ofObject:change:context: "
                        + "message was received but not handled.\nKey path: \(keyPath)")
    }

    /// +automaticallyNotifiesObserversOf<Key> if the class has it; otherwise YES.
    @ObjCClassMethod("automaticallyNotifiesObserversForKey:")
    static func automaticallyNotifiesObservers(_ cls: ObjCClass, forKey key: String) -> Bool {
        let selector = ObjC.selector("automaticallyNotifiesObserversOf" + key.prefix(1).uppercased() + key.dropFirst())
        guard ObjC.sendBool(cls.pointer, ObjC.selector("respondsToSelector:"), UnsafeMutableRawPointer(mutating: selector)) else { return true }
        return ObjC.sendBool(cls.pointer, selector, nil)
    }

    /// +keyPathsForValuesAffecting<Key> if the class has it; otherwise the
    /// keys +setKeys:triggerChangeNotificationsForDependentKey: gave the key
    /// in the class or its ancestors, if any.
    @ObjCClassMethod("keyPathsForValuesAffectingValueForKey:")
    static func keyPathsForValuesAffectingValue(_ cls: ObjCClass, forKey key: String) -> UnsafeMutableRawPointer? {
        let selector = ObjC.selector("keyPathsForValuesAffecting" + key.prefix(1).uppercased() + key.dropFirst())
        guard ObjC.sendBool(cls.pointer, ObjC.selector("respondsToSelector:"), UnsafeMutableRawPointer(mutating: selector)) else {
            var keys: [String] = []
            var ancestor: ObjCClass? = cls
            while let current = ancestor {
                keys += KeyValueObserving.locked { KeyValueObserving.dependents[current.pointer]?[key] } ?? []
                ancestor = current.superclass
            }
            return Sets.autoreleased(keys.map(Strings.autoreleased))
        }
        return ObjC.send(cls.pointer, selector)
    }

    /// The deprecated way to name a key's dependents, before
    /// +keyPathsForValuesAffectingValueForKey: (NetNewsWire 3 uses it).
    @ObjCClassMethod("setKeys:triggerChangeNotificationsForDependentKey:")
    static func setKeys(_ cls: ObjCClass, _ keys: ObjCObject?, triggerChangeNotificationsForDependentKey key: String) {
        let triggers = Arrays.elements(keys?.objcObject).compactMap(Strings.value(of:))
        KeyValueObserving.locked { KeyValueObserving.dependents[cls.pointer, default: [:]][key] = triggers }
    }
}

/// The change dictionary's keys.
@ObjCConstants
enum KeyValueChangeKeys {
    static let NSKeyValueChangeKindKey = "kind"
    static let NSKeyValueChangeNewKey = "new"
    static let NSKeyValueChangeOldKey = "old"
    static let NSKeyValueChangeIndexesKey = "indexes"
    static let NSKeyValueChangeNotificationIsPriorKey = "notificationIsPrior"
}

/// Returns a retained snapshot and the notifying class to install on
/// instances sharing this set of observed properties.
@c(__NSKeyValueCreateImplicitObservationInfo)
public func NSKeyValueCreateImplicitObservationInfo(_ observer: id?, _ keys: id?, _ options: UInt,
                                                    _ context: UnsafeMutableRawPointer?, _ original: Class?,
                                                    _ result: UnsafeMutablePointer<Class?>?) -> id? {
    guard let observer, let keys, let original, let result,
          let snapshot = Storage.allocate(UnsafeMutableRawPointer(NSKeyValueSharedObserversSnapshot.snapshotClass)) else { return nil }
    let subclass = KeyValueObserving.subclass(of: original)
    let storage = SharedObserversStorage(observableClass: original)
    for member in Sets.elements(keys) {
        guard let key = Strings.value(of: member), !key.isEmpty else { continue }
        storage.registrations.append(.init(observer: observer, key: key, options: options, context: context))
        var triggers = Set<String>()
        KeyValueObserving.triggers(original, key, into: &triggers)
        for trigger in triggers { KeyValueObserving.notify(subclass, original: original, key: trigger) }
    }
    Storage.set(snapshot, storage)
    _ = KeyValueObserving.locked { KeyValueObserving.implicitClasses.insert(subclass) }
    result.pointee = subclass
    return snapshot
}
