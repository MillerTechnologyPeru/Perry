import Glibc
import PerryObjCInterop

// Dynamic store sessions: what programs make to read the store, and to be
// told when a key in it changes. Reads answer from NetworkStore. A session
// keeps its name, callback and the keys and patterns it was asked to watch,
// and its run loop source, but changes are not watched for: nothing signals
// the source yet.

/// The status of the last call on this thread that failed, SCError's.
enum LastStatus {
    static let failed: Int32 = 1001
    static let invalidArgument: Int32 = 1002
    /// kSCStatusNoKey.
    static let noKey: Int32 = 1004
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
final class DynamicStoreState {
    let name: String
    let callout: UnsafeRawPointer?
    var info: UnsafeRawPointer?
    var release: (@convention(c) (UnsafeRawPointer?) -> Void)?
    var keys: [UnsafeMutableRawPointer] = []
    var patterns: [UnsafeMutableRawPointer] = []
    var source: UnsafeMutableRawPointer?

    init(name: String, callout: UnsafeRawPointer?) {
        self.name = name
        self.callout = callout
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
            state.keys.forEach { ObjCRuntime.release($0) }
            state.patterns.forEach { ObjCRuntime.release($0) }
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
    let state = DynamicStoreState(name: name.map { String(objCArgument: $0) } ?? "", callout: callout)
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

/// Boolean SCDynamicStoreSetNotificationKeys(SCDynamicStoreRef, CFArrayRef
/// keys, CFArrayRef patterns): the session now watches these, in place of
/// those it did. NULL for either is none.
@c(_SCDynamicStoreSetNotificationKeys)
public func SCDynamicStoreSetNotificationKeys(_ store: UnsafeMutableRawPointer?, _ keys: UnsafeMutableRawPointer?,
                                              _ patterns: UnsafeMutableRawPointer?) -> Bool {
    guard let state = SCDynamicStore.states[store] else { return false }
    func elements(_ array: UnsafeMutableRawPointer?) -> [UnsafeMutableRawPointer] {
        guard let array else { return [] }
        let list = NSObject(array)
        return (0..<list.arrayCount()).compactMap { ObjCRuntime.retain(list.arrayObject(at: $0)) }
    }
    state.keys.forEach { ObjCRuntime.release($0) }
    state.patterns.forEach { ObjCRuntime.release($0) }
    state.keys = elements(keys)
    state.patterns = elements(patterns)
    LastStatus.value = 0
    return true
}

/// CFRunLoopSourceRef SCDynamicStoreCreateRunLoopSource(CFAllocatorRef,
/// SCDynamicStoreRef, CFIndex order): the session's source (+1), the same one
/// each time, of the order it was first asked for.
@c(_SCDynamicStoreCreateRunLoopSource)
public func SCDynamicStoreCreateRunLoopSource(_ allocator: UnsafeRawPointer?, _ store: UnsafeMutableRawPointer?, _ order: Int) -> UnsafeMutableRawPointer? {
    guard let state = SCDynamicStore.states[store] else { return nil }
    if state.source == nil, let create = DynamicStoreSources.create {
        // A source of the first kind, with nothing to run: { version 0, info, and no callbacks }.
        var words = [UInt](repeating: 0, count: 10)
        words[1] = UInt(bitPattern: store)
        state.source = words.withUnsafeBufferPointer { create(allocator, order, UnsafeRawPointer($0.baseAddress)) }
    }
    LastStatus.value = 0
    return ObjCRuntime.retain(state.source)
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
    func strings(_ array: UnsafeMutableRawPointer?) -> [String] {
        guard let array else { return [] }
        let list = NSObject(array)
        return (0..<list.arrayCount()).compactMap { list.arrayObject(at: $0).map { String(objCArgument: $0) } }
    }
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
