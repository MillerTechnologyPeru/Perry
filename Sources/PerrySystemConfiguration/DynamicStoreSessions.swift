import Glibc
import PerryObjCInterop

// Dynamic store sessions: what programs make to read the store, and to be
// told when a key in it changes. Reads answer from NetworkStore, and
// DynamicStoreWatcher says what changed. A session calls back, with the keys
// it watches that did, on its run loop source or its queue.

/// The status of the last call on this thread that failed, SCError's.
enum LastStatus {
    static let failed: Int32 = 1001
    static let invalidArgument: Int32 = 1002
    /// kSCStatusNoKey.
    static let noKey: Int32 = 1004
    /// kSCStatusNotifierActive.
    static let notifierActive: Int32 = 2003
    private static let key: pthread_key_t = {
        var key = pthread_key_t()
        pthread_key_create(&key, nil)
        return key
    }()

    static var value: Int32 {
        get { Int32(Int(bitPattern: pthread_getspecific(key))) }
        set { pthread_setspecific(key, UnsafeRawPointer(bitPattern: Int(newValue))) }
    }
}

/// What a session keeps.
final class DynamicStoreState: @unchecked Sendable {
    typealias Callout = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafeRawPointer?) -> Void

    let name: String
    let callout: Callout?
    var info: UnsafeRawPointer?
    var release: (@convention(c) (UnsafeRawPointer?) -> Void)?
    var source: UnsafeMutableRawPointer?

    private let lock = Lock()
    private let session: UnsafeMutableRawPointer
    private var keys: Set<String> = []
    private var patterns: [String] = []
    private var queue: UnsafeMutableRawPointer?
    /// The watched keys that changed since the session last heard.
    private var pending: [String] = []

    init(session: UnsafeMutableRawPointer, name: String, callout: Callout?) {
        self.session = session
        self.name = name
        self.callout = callout
    }

    func watch(_ keys: [String], _ patterns: [String]) {
        lock.withLock { (self.keys, self.patterns) = (Set(keys), patterns) }
        if !keys.isEmpty || !patterns.isEmpty { DynamicStoreWatcher.shared.watch(self) }
    }

    /// The queue to call back on, which retains the session, as it may be all
    /// that does. Whether this was a change from one to none or none to one.
    func setQueue(_ queue: UnsafeMutableRawPointer?) -> Bool {
        let (changed, old) = lock.withLock {
            let old = self.queue
            guard (old == nil) != (queue == nil) else { return (false, old) }
            self.queue = queue.flatMap { ObjCRuntime.retain($0) }
            return (true, old)
        }
        guard changed else { return false }
        if queue != nil {
            _ = ObjCRuntime.retain(session)
        } else {
            ObjCRuntime.release(old)
            ObjCRuntime.release(session)
        }
        return true
    }

    var hasQueue: Bool { lock.withLock { queue != nil } }

    /// Takes note of those of the keys it watches, and has itself called.
    func changed(_ changed: Set<String>) {
        let (source, queue) = lock.withLock { () -> (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) in
            var mine = changed.intersection(keys)
            for pattern in patterns { mine.formUnion(NetworkStore.keys(Array(changed), matching: pattern) ?? []) }
            mine.subtract(pending)
            guard !mine.isEmpty else { return (nil, nil) }
            pending += mine.sorted()
            return (self.source, self.queue)
        }
        if let queue { Dispatch.on(queue) { [weak self] in self?.call() } }
        if let source { DynamicStoreSources.signal?(source) }
    }

    func takePending() -> [String] {
        lock.withLock {
            defer { pending = [] }
            return pending
        }
    }

    /// Calls back with what changed, if anything still is to be told.
    func call() {
        guard let callout else { return }
        let keys = takePending()
        guard !keys.isEmpty else { return }
        let array = StoreValue.strings(keys).object()
        callout(session, array, info)
        ObjCRuntime.release(array)
    }
}

/// A dynamic store session: an object, as CFRelease expects.
@ObjCClass("__SCDynamicStore")
open class SCDynamicStore: NSObject {
    static let states = StateTable<DynamicStoreState>()

    @ObjCMethod("dealloc")
    func dealloc() {
        if let state = SCDynamicStore.states[objcObject] {
            if let info = state.info, let release = state.release { release(info) }
            ObjCRuntime.release(state.source)
        }
        SCDynamicStore.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: SCDynamicStore.objCClass.pointer)
    }
}

/// CoreFoundation's functions this calls, looked up when first needed.
enum DynamicStoreSources {
    typealias Create = @convention(c) (UnsafeRawPointer?, Int, UnsafeRawPointer?) -> UnsafeMutableRawPointer?
    static let coreFoundation = "/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation"
    nonisolated(unsafe) static var lookup: (@convention(c) (UnsafePointer<CChar>?, UnsafePointer<CChar>?) -> UnsafeMutableRawPointer?)?

    static var create: Create? {
        lookup?(coreFoundation, "_CFRunLoopSourceCreate").map { unsafeBitCast($0, to: Create.self) }
    }

    static var signal: (@convention(c) (UnsafeMutableRawPointer?) -> Void)? {
        lookup?(coreFoundation, "_CFRunLoopSourceSignal").map { unsafeBitCast($0, to: (@convention(c) (UnsafeMutableRawPointer?) -> Void).self) }
    }

    /// The session a source calls, which it doesn't own, as the session owns it.
    final class Target {
        weak var state: DynamicStoreState?
        init(_ state: DynamicStoreState) { self.state = state }
    }

    /// A source of the first kind that has the session call back (+1).
    static func source(for state: DynamicStoreState, _ allocator: UnsafeRawPointer?, _ order: Int) -> UnsafeMutableRawPointer? {
        guard let create else { return nil }
        let release: @convention(c) (UnsafeRawPointer?) -> Void = { info in
            if let info { Unmanaged<Target>.fromOpaque(info).release() }
        }
        let perform: @convention(c) (UnsafeMutableRawPointer?) -> Void = { info in
            if let info { Unmanaged<Target>.fromOpaque(info).takeUnretainedValue().state?.call() }
        }
        // CFRunLoopSourceContext: version, info, retain, release,
        // copyDescription, equal, hash, schedule, cancel, perform.
        var words = [UInt](repeating: 0, count: 10)
        words[1] = UInt(bitPattern: Unmanaged.passRetained(Target(state)).toOpaque())
        words[3] = UInt(bitPattern: unsafeBitCast(release, to: UnsafeRawPointer.self))
        words[9] = UInt(bitPattern: unsafeBitCast(perform, to: UnsafeRawPointer.self))
        return words.withUnsafeBufferPointer { create(allocator, order, UnsafeRawPointer($0.baseAddress)) }
    }
}

/// SCDynamicStoreRef SCDynamicStoreCreate(CFAllocatorRef, CFStringRef name,
/// SCDynamicStoreCallBack, SCDynamicStoreContext *): the session (+1). Its
/// context is { version, info, retain, release, copyDescription }; the info is
/// retained for as long as the session is.
@c(_SCDynamicStoreCreate)
public func SCDynamicStoreCreate(_ allocator: UnsafeRawPointer?, _ name: UnsafeMutableRawPointer?, _ callout: UnsafeRawPointer?,
                                 _ context: UnsafeRawPointer?) -> UnsafeMutableRawPointer? {
    typealias Retain = @convention(c) (UnsafeRawPointer?) -> UnsafeRawPointer?
    typealias Release = @convention(c) (UnsafeRawPointer?) -> Void
    let object = NSObject(SCDynamicStore.objCClass.pointer).newInstance()
    let state = DynamicStoreState(session: object.objcObject, name: name.map { String(objCArgument: $0) } ?? "",
                                  callout: callout.map { unsafeBitCast($0, to: DynamicStoreState.Callout.self) })
    if let context {
        var info = context.load(fromByteOffset: MemoryLayout<UInt>.size, as: UnsafeRawPointer?.self)
        if let retain = context.load(fromByteOffset: 2 * MemoryLayout<UInt>.size, as: Retain?.self) { info = retain(info) }
        state.info = info
        state.release = context.load(fromByteOffset: 3 * MemoryLayout<UInt>.size, as: Release?.self)
    }
    SCDynamicStore.states.set(object.objcObject, state)
    LastStatus.value = 0
    return object.objCOwnedReturnValue()
}

/// SCDynamicStoreRef SCDynamicStoreCreateWithOptions(CFAllocatorRef,
/// CFStringRef name, CFDictionaryRef storeOptions, SCDynamicStoreCallBack,
/// SCDynamicStoreContext *): as SCDynamicStoreCreate. The one option, to
/// remove the session's keys when it closes, has nothing to act on.
@c(_SCDynamicStoreCreateWithOptions)
public func SCDynamicStoreCreateWithOptions(_ allocator: UnsafeRawPointer?, _ name: UnsafeMutableRawPointer?, _ options: UnsafeRawPointer?,
                                            _ callout: UnsafeRawPointer?, _ context: UnsafeRawPointer?) -> UnsafeMutableRawPointer? {
    SCDynamicStoreCreate(allocator, name, callout, context)
}

/// An array's strings; none if it is NULL.
private func strings(_ array: UnsafeMutableRawPointer?) -> [String] {
    guard let array else { return [] }
    let list = NSObject(array)
    return (0..<list.arrayCount()).compactMap { list.arrayObject(at: $0).map { String(objCArgument: $0) } }
}

/// Boolean SCDynamicStoreSetNotificationKeys(SCDynamicStoreRef, CFArrayRef
/// keys, CFArrayRef patterns): the session now watches these, in place of
/// those it did. NULL for either is none.
@c(_SCDynamicStoreSetNotificationKeys)
public func SCDynamicStoreSetNotificationKeys(_ store: UnsafeMutableRawPointer?, _ keys: UnsafeMutableRawPointer?,
                                              _ patterns: UnsafeMutableRawPointer?) -> Bool {
    guard let state = SCDynamicStore.states[store] else { return false }
    let expressions = strings(patterns)
    guard expressions.allSatisfy({ NetworkStore.keys([], matching: $0) != nil }) else {
        LastStatus.value = LastStatus.invalidArgument
        return false
    }
    state.watch(strings(keys), expressions)
    LastStatus.value = 0
    return true
}

/// CFArrayRef SCDynamicStoreCopyNotifiedKeys(SCDynamicStoreRef): the watched
/// keys that changed and the callback hasn't been told of (+1).
@c(_SCDynamicStoreCopyNotifiedKeys)
public func SCDynamicStoreCopyNotifiedKeys(_ store: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let state = SCDynamicStore.states[store] else { return nil }
    LastStatus.value = 0
    return StoreValue.strings(state.takePending()).object()
}

/// CFRunLoopSourceRef SCDynamicStoreCreateRunLoopSource(CFAllocatorRef,
/// SCDynamicStoreRef, CFIndex order): the session's source (+1), the same one
/// each time, of the order it was first asked for. None with a queue.
@c(_SCDynamicStoreCreateRunLoopSource)
public func SCDynamicStoreCreateRunLoopSource(_ allocator: UnsafeRawPointer?, _ store: UnsafeMutableRawPointer?, _ order: Int) -> UnsafeMutableRawPointer? {
    guard let state = SCDynamicStore.states[store] else { return nil }
    guard !state.hasQueue else {
        LastStatus.value = LastStatus.notifierActive
        return nil
    }
    if state.source == nil { state.source = DynamicStoreSources.source(for: state, allocator, order) }
    LastStatus.value = 0
    return ObjCRuntime.retain(state.source)
}

/// Boolean SCDynamicStoreSetDispatchQueue(SCDynamicStoreRef,
/// dispatch_queue_t): the queue to call back on, or NULL for none any more.
/// A session has a queue or a run loop source, and one queue at a time.
@c(_SCDynamicStoreSetDispatchQueue)
public func SCDynamicStoreSetDispatchQueue(_ store: UnsafeMutableRawPointer?, _ queue: UnsafeMutableRawPointer?) -> Bool {
    guard let state = SCDynamicStore.states[store] else { return false }
    guard state.source == nil, state.setQueue(queue) else {
        LastStatus.value = queue == nil ? LastStatus.invalidArgument : LastStatus.notifierActive
        return false
    }
    LastStatus.value = 0
    return true
}

/// CFPropertyListRef SCDynamicStoreCopyValue(SCDynamicStoreRef, CFStringRef
/// key): the key's value (+1), or NULL and kSCStatusNoKey as the status.
@c(_SCDynamicStoreCopyValue)
public func SCDynamicStoreCopyValue(_ store: UnsafeMutableRawPointer?, _ key: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let key else {
        LastStatus.value = LastStatus.invalidArgument
        return nil
    }
    guard let value = NetworkStore.contents()[String(objCArgument: key)] else {
        LastStatus.value = LastStatus.noKey
        return nil
    }
    LastStatus.value = 0
    return value.object()
}

/// CFDictionaryRef SCDynamicStoreCopyMultiple(SCDynamicStoreRef, CFArrayRef
/// keys, CFArrayRef patterns): the values of the keys there are and of those a
/// pattern matches, by key (+1), and an empty dictionary if there are none.
@c(_SCDynamicStoreCopyMultiple)
public func SCDynamicStoreCopyMultiple(_ store: UnsafeMutableRawPointer?, _ keys: UnsafeMutableRawPointer?,
                                        _ patterns: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    let contents = NetworkStore.contents()
    var found = contents.filter { [names = Set(strings(keys))] in names.contains($0.key) }
    for pattern in strings(patterns) {
        guard let matches = NetworkStore.keys(of: contents, matching: pattern) else {
            LastStatus.value = LastStatus.failed
            return nil
        }
        for key in matches { found[key] = contents[key] }
    }
    LastStatus.value = 0
    return StoreValue.dictionary(found).object()
}

/// CFArrayRef SCDynamicStoreCopyKeyList(SCDynamicStoreRef, CFStringRef
/// pattern): the keys the regular expression matches whole (+1).
@c(_SCDynamicStoreCopyKeyList)
public func SCDynamicStoreCopyKeyList(_ store: UnsafeMutableRawPointer?, _ pattern: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let pattern else {
        LastStatus.value = LastStatus.invalidArgument
        return nil
    }
    guard let keys = NetworkStore.keys(of: NetworkStore.contents(), matching: String(objCArgument: pattern)) else {
        LastStatus.value = LastStatus.failed
        return nil
    }
    LastStatus.value = 0
    return StoreValue.strings(keys).object()
}

extension NSObject {
    @ObjCMethod("count") func arrayCount() -> UInt
    @ObjCMethod("objectAtIndex:") func arrayObject(at index: UInt) -> UnsafeMutableRawPointer?
}
