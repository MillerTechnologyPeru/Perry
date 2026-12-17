import GraphiteCore
import Synchronization

// Internet Config's calls, over Graphite's InternetConfig and
// InternetConfigMap. No preference is set when a program starts, and what it
// sets is there until it ends. A program that reads the table of file
// mappings walks it by the count it is given, as iTunes does while starting,
// so the count is always set.

private struct InternetConfigState {
    var config = InternetConfig()
    /// Each instance's session, by the number its ICInstance is.
    var sessions: [UInt: InternetConfig.Session] = [:]
    var lastInstance: UInt = 0
}

private let state = Mutex(InternetConfigState())

#if _endian(big)
private let isBigEndian = true
#else
private let isBigEndian = false
#endif

private let noChange = UInt32.max   // kICAttrNoChange

/// A Str255, or the empty string for nil.
private func string(_ storage: UnsafeRawPointer?) -> PascalString { storage.map(pascalString(at:)) ?? PascalString() }

/// The state changed by the body.
private func change(_ body: (inout InternetConfigState) throws(MacError) -> Void) throws(MacError) {
    try state.withLock { state throws(MacError) in try body(&state) }
}

private func preference(_ key: UnsafeRawPointer?) throws(MacError) -> InternetConfig.Preference {
    let key = string(key)
    return try state.withLock { state throws(MacError) in try state.config.preference(key) }
}

private func set(_ instance: UnsafeMutableRawPointer?, _ key: UnsafeRawPointer?, _ attributes: UInt32, _ bytes: [UInt8]?) throws(MacError) {
    let key = string(key), attributes = attributes == noChange ? nil : InternetConfig.Attributes(rawValue: attributes)
    try change { state throws(MacError) in
        let session = state.sessions[UInt(bitPattern: instance)] ?? InternetConfig.Session()
        try state.config.set(key, bytes: bytes, attributes: attributes, session: session)
    }
}

// MARK: - Instances and sessions

/// OSStatus ICStart(ICInstance *, OSType signature).
@c(_ICStart)
public func ICStart(_ instance: UnsafeMutablePointer<UnsafeMutableRawPointer?>?, _ signature: UInt32) -> Int32 {
    guard let instance else { return MacError.parameter.status }
    instance.pointee = UnsafeMutableRawPointer(bitPattern: state.withLock { state in
        state.lastInstance += 1
        state.sessions[state.lastInstance] = InternetConfig.Session()
        return state.lastInstance
    })
    return 0
}

/// OSStatus ICStop(ICInstance).
@c(_ICStop)
public func ICStop(_ instance: UnsafeMutableRawPointer?) -> Int32 {
    state.withLock { $0.sessions.removeValue(forKey: UInt(bitPattern: instance)) } == nil ? MacError.parameter.status : 0
}

/// The instance's session changed by the body; paramErr for no instance.
private func session(_ instance: UnsafeMutableRawPointer?, _ body: (inout InternetConfig.Session) throws(MacError) -> Void) -> Int32 {
    status { () throws(MacError) in
        try change { state throws(MacError) in
            guard var session = state.sessions[UInt(bitPattern: instance)] else { throw .parameter }
            try body(&session)
            state.sessions[UInt(bitPattern: instance)] = session
        }
    }
}

/// OSStatus ICBegin(ICInstance, ICPerm).
@c(_ICBegin)
public func ICBegin(_ instance: UnsafeMutableRawPointer?, _ permission: UInt8) -> Int32 {
    session(instance) { session throws(MacError) in try session.begin(permission) }
}

/// OSStatus ICEnd(ICInstance).
@c(_ICEnd)
public func ICEnd(_ instance: UnsafeMutableRawPointer?) -> Int32 {
    session(instance) { session throws(MacError) in try session.end() }
}

// MARK: - Preferences

/// OSStatus ICGetPref(ICInstance, ConstStr255Param key, ICAttr *, void *buf,
/// long *size): as much as fits, with icTruncatedErr if there is more. The
/// size and attributes are the preference's, or 0 and kICAttrNoChange
/// without one; an empty key leaves them.
@c(_ICGetPref)
public func ICGetPref(_ instance: UnsafeMutableRawPointer?, _ key: UnsafePointer<UInt8>?, _ attributes: UnsafeMutablePointer<UInt32>?,
                      _ buffer: UnsafeMutableRawPointer?, _ size: UnsafeMutablePointer<Int>?) -> Int32 {
    let room = size?.pointee ?? 0
    guard room >= 0, !string(key).isEmpty else { return MacError.parameter.status }
    return status { () throws(MacError) in
        do throws(MacError) {
            let found = try preference(key)
            attributes?.pointee = found.attributes.rawValue
            size?.pointee = found.bytes.count
            guard let buffer else { return }
            buffer.copyMemory(from: found.bytes, byteCount: min(room, found.bytes.count))
            if found.bytes.count > room { throw MacError.preferenceTruncated }
        } catch {
            if error != .preferenceTruncated {
                attributes?.pointee = noChange
                size?.pointee = 0
            }
            throw error
        }
    }
}

/// OSStatus ICFindPrefHandle(ICInstance, ConstStr255Param key, ICAttr *,
/// Handle): the handle and attributes are left alone without a preference.
@c(_ICFindPrefHandle)
public func ICFindPrefHandle(_ instance: UnsafeMutableRawPointer?, _ key: UnsafePointer<UInt8>?, _ attributes: UnsafeMutablePointer<UInt32>?,
                             _ handle: UnsafeMutableRawPointer?) -> Int32 {
    status { () throws(MacError) in
        guard let handle else { throw .parameter }
        let found = try preference(key)
        guard Handles.set(handle, to: found.bytes) else { throw .memoryFull }
        attributes?.pointee = found.attributes.rawValue
    }
}

/// OSStatus ICSetPref(ICInstance, ConstStr255Param key, ICAttr, const void
/// *buf, long size).
@c(_ICSetPref)
public func ICSetPref(_ instance: UnsafeMutableRawPointer?, _ key: UnsafePointer<UInt8>?, _ attributes: UInt32,
                      _ buffer: UnsafeRawPointer?, _ size: Int) -> Int32 {
    status { () throws(MacError) in
        guard buffer == nil || size >= 0 else { throw .parameter }
        try set(instance, key, attributes, buffer.map { Array(UnsafeRawBufferPointer(start: $0, count: size)) })
    }
}

/// OSStatus ICSetPrefHandle(ICInstance, ConstStr255Param key, ICAttr, Handle).
@c(_ICSetPrefHandle)
public func ICSetPrefHandle(_ instance: UnsafeMutableRawPointer?, _ key: UnsafePointer<UInt8>?, _ attributes: UInt32,
                            _ handle: UnsafeMutableRawPointer?) -> Int32 {
    status { () throws(MacError) in try set(instance, key, attributes, handle.map(Handles.bytes)) }
}

// MARK: - File mappings

/// ICMapEntry, packed to two bytes: the strings are Str255s here, whole, and
/// packed in a table.
private enum MapEntryRecord {

    static let strings = [22, 278, 534, 790, 1046]

    static func load(_ record: UnsafeRawPointer) -> InternetConfigMapEntry {
        func number<T: BitwiseCopyable>(_ offset: Int, _ type: T.Type = T.self) -> T { record.loadUnaligned(fromByteOffset: offset, as: T.self) }
        func text(_ index: Int) -> PascalString { pascalString(at: record + strings[index]) }
        return InternetConfigMapEntry(version: number(4), fileType: FourCharCode(number(6)), fileCreator: FourCharCode(number(10)),
                                      postCreator: FourCharCode(number(14)), flags: .init(rawValue: number(18)), fileExtension: text(0),
                                      creatorName: text(1), postName: text(2), mimeType: text(3), name: text(4))
    }

    static func store(_ entry: InternetConfigMapEntry, _ record: UnsafeMutableRawPointer) {
        record.storeBytes(of: Int16(entry.totalLength), as: Int16.self)
        record.storeBytes(of: Int16(InternetConfigMapEntry.fixedLength), toByteOffset: 2, as: Int16.self)
        record.storeBytes(of: entry.version, toByteOffset: 4, as: Int16.self)
        record.storeBytes(of: entry.fileType.rawValue, toByteOffset: 6, as: UInt32.self)
        record.storeBytes(of: entry.fileCreator.rawValue, toByteOffset: 10, as: UInt32.self)
        record.storeBytes(of: entry.postCreator.rawValue, toByteOffset: 14, as: UInt32.self)
        record.storeBytes(of: entry.flags.rawValue, toByteOffset: 18, as: UInt32.self)
        for (offset, string) in zip(strings, [entry.fileExtension, entry.creatorName, entry.postName, entry.mimeType, entry.name]) {
            PerryCarbon.store(string, at: record + offset)
        }
    }
}

/// The table in a handle: an empty one for nil.
private func table(_ entries: UnsafeMutableRawPointer?) -> InternetConfigMap {
    InternetConfigMap(bytes: entries.map(Handles.bytes) ?? [], isBigEndian: isBigEndian)
}

/// The table in the user's preferences.
private func userTable() throws(MacError) -> InternetConfigMap {
    let found = try state.withLock { state throws(MacError) in try state.config.preference(InternetConfigMap.key) }
    return InternetConfigMap(bytes: found.bytes, isBigEndian: isBigEndian)
}

/// The table in a handle changed by the body.
private func change(_ entries: UnsafeMutableRawPointer?, _ body: (inout InternetConfigMap) throws(MacError) -> Void) -> Int32 {
    status { () throws(MacError) in
        guard let entries else { throw .parameter }
        var map = table(entries)
        try body(&map)
        guard Handles.set(entries, to: map.bytes) else { throw .memoryFull }
    }
}

/// OSStatus ICCountMapEntries(ICInstance, Handle entries, long *count).
@c(_ICCountMapEntries)
public func ICCountMapEntries(_ instance: UnsafeMutableRawPointer?, _ entries: UnsafeMutableRawPointer?, _ count: UnsafeMutablePointer<Int>?) -> Int32 {
    let found = table(entries).count
    count?.pointee = found.entries
    return found.error?.status ?? 0
}

/// OSStatus ICGetMapEntry(ICInstance, Handle entries, long pos, ICMapEntry *).
@c(_ICGetMapEntry)
public func ICGetMapEntry(_ instance: UnsafeMutableRawPointer?, _ entries: UnsafeMutableRawPointer?, _ position: Int,
                          _ entry: UnsafeMutableRawPointer?) -> Int32 {
    status { () throws(MacError) in
        guard let entry else { throw .parameter }
        MapEntryRecord.store(try table(entries).entry(at: position), entry)
    }
}

/// OSStatus ICAddMapEntry(ICInstance, Handle entries, const ICMapEntry *).
@c(_ICAddMapEntry)
public func ICAddMapEntry(_ instance: UnsafeMutableRawPointer?, _ entries: UnsafeMutableRawPointer?, _ entry: UnsafeRawPointer?) -> Int32 {
    change(entries) { map throws(MacError) in
        guard let entry else { throw .parameter }
        map.append(MapEntryRecord.load(entry))
    }
}

/// OSStatus ICDeleteMapEntry(ICInstance, Handle entries, long pos).
@c(_ICDeleteMapEntry)
public func ICDeleteMapEntry(_ instance: UnsafeMutableRawPointer?, _ entries: UnsafeMutableRawPointer?, _ position: Int) -> Int32 {
    change(entries) { map throws(MacError) in try map.remove(at: position) }
}

/// OSStatus ICMapFilename(ICInstance, ConstStr255Param filename, ICMapEntry *).
@c(_ICMapFilename)
public func ICMapFilename(_ instance: UnsafeMutableRawPointer?, _ name: UnsafePointer<UInt8>?, _ entry: UnsafeMutableRawPointer?) -> Int32 {
    status { () throws(MacError) in
        guard let entry, !string(name).isEmpty else { throw .parameter }
        let map = try userTable()
        MapEntryRecord.store(try map.entry(at: map.position(forIncoming: string(name))), entry)
    }
}

/// OSStatus ICMapTypeCreator(ICInstance, OSType fType, OSType fCreator,
/// ConstStr255Param filename, ICMapEntry *).
@c(_ICMapTypeCreator)
public func ICMapTypeCreator(_ instance: UnsafeMutableRawPointer?, _ type: UInt32, _ creator: UInt32, _ name: UnsafePointer<UInt8>?,
                             _ entry: UnsafeMutableRawPointer?) -> Int32 {
    status { () throws(MacError) in
        guard let entry else { throw .parameter }
        let map = try userTable()
        let position = try map.position(forOutgoing: FourCharCode(type), creator: FourCharCode(creator), name: string(name))
        MapEntryRecord.store(try map.entry(at: position), entry)
    }
}

// MARK: - URLs

/// OSStatus ICLaunchURL(ICInstance, ConstStr255Param hint, const void *data,
/// long len, long *selStart, long *selEnd): no helper is set for any scheme.
@c(_ICLaunchURL)
public func ICLaunchURL(_ instance: UnsafeMutableRawPointer?, _ hint: UnsafePointer<UInt8>?, _ data: UnsafeRawPointer?, _ length: Int,
                        _ start: UnsafeMutablePointer<Int>?, _ end: UnsafeMutablePointer<Int>?) -> Int32 {
    MacError.preferenceNotFound.status
}
