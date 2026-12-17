#if canImport(Glibc)
import Glibc
#endif
import func CPerryCarbon.carbon_CoreEndianFlipData
import GraphiteCore
import GraphiteFiles
import GraphiteResources

// The Resource Manager over Graphite's: resource files' maps and bytes,
// the chain of open files from the current one back, and changes written
// back to their forks. A resource a program gets is a Memory Manager handle
// (CoreServices'), the same one each time it asks while the file is open, so
// ReleaseResource, DetachResource, ChangedResource and the rest act on it. A
// file's resources are its resource fork's, which Linux keeps beside it
// ("._name") or as "name.rsrc"; FSOpenResourceFile reads a data fork's, as
// .rsrc files in bundles keep them. Graphite converts typed resource payloads
// between file and handle order when loading or writing the handle.

/// CoreServices' Memory Manager.
enum Handles {

    private typealias New = @convention(c) (Int) -> UnsafeMutableRawPointer?
    private typealias Dispose = @convention(c) (UnsafeMutableRawPointer?) -> Void
    private typealias Size = @convention(c) (UnsafeMutableRawPointer?) -> Int
    private typealias SetSize = @convention(c) (UnsafeMutableRawPointer?, Int) -> Void

    private static func function<T>(_ name: String, as type: T.Type) -> T? {
        carbon_function(CORESERVICES, name).map { unsafeBitCast($0, to: T.self) }
    }

    nonisolated(unsafe) private static let newHandle = function("_NewHandle", as: New.self)
    nonisolated(unsafe) private static let disposeHandle = function("_DisposeHandle", as: Dispose.self)
    nonisolated(unsafe) private static let handleSize = function("_GetHandleSize", as: Size.self)
    nonisolated(unsafe) private static let setHandleSize = function("_SetHandleSize", as: SetSize.self)

    /// A new handle holding the bytes.
    static func make(_ bytes: [UInt8]) -> UnsafeMutableRawPointer? {
        guard let handle = newHandle?(bytes.count) else { return nil }
        if !bytes.isEmpty, let storage = handle.load(as: UnsafeMutableRawPointer?.self) {
            bytes.withUnsafeBytes { storage.copyMemory(from: $0.baseAddress!, byteCount: $0.count) }
        }
        return handle
    }

    /// Sets a handle's bytes: false if it can't grow to hold them.
    static func set(_ handle: UnsafeMutableRawPointer, to bytes: [UInt8]) -> Bool {
        setHandleSize?(handle, bytes.count)
        guard size(handle) == bytes.count else { return false }
        if !bytes.isEmpty, let storage = handle.load(as: UnsafeMutableRawPointer?.self) {
            bytes.withUnsafeBytes { storage.copyMemory(from: $0.baseAddress!, byteCount: $0.count) }
        }
        return true
    }

    static func bytes(_ handle: UnsafeMutableRawPointer) -> [UInt8] {
        let count = size(handle)
        guard count > 0, let storage = handle.load(as: UnsafeMutableRawPointer?.self) else { return [] }
        return Array(UnsafeRawBufferPointer(start: storage, count: count))
    }

    static func size(_ handle: UnsafeMutableRawPointer) -> Int { handleSize?(handle) ?? 0 }

    static func dispose(_ handle: UnsafeMutableRawPointer) { disposeHandle?(handle) }
}

/// The Resource Manager's state: the chain, ResError, and the handles given.
/// CoreEndian receives the byte order of the input buffer.
private func resourceFlipper(_ type: FourCharCode, _ id: Int16) -> ResourceByteOrder.Flipper {
    { buffer, reading in
        carbon_CoreEndianFlipData(0x7273_7263, type.rawValue, id, buffer.baseAddress, buffer.count, reading ? 0 : 1) == 0
    }
}

private struct ResourceState {

    struct Key: Hashable {
        var file: Int16
        var type: FourCharCode
        var id: Int16
    }

    /// A handle given for a resource.
    struct Given {
        var key: Key
        /// Read into the handle: not when SetResLoad(false) was in effect.
        var loaded: Bool
        /// ChangedResource: written to the file by WriteResource,
        /// UpdateResFile or CloseResFile.
        var changed = false
    }

    let chain = ResourceChain(fileSystem: fileSystem)
    private var openedApplicationResources = false

    mutating func openApplicationResources() {
        guard !openedApplicationResources else { return }
        openedApplicationResources = true
        guard let bundle = carbon_bundle_path(), let executable = carbon_executable_path() else { return }
        let path = String(cString: executable)
        guard let name = path.split(separator: "/").last else { return }
        let resourceFile = String(cString: bundle) + "/Contents/Resources/" + name + ".rsrc"
        let localized = carbon_localized_resource_path().map { String(cString: $0) }
        chain.openApplication(base: resourceFile, localized: localized)
    }

    var error: Int16 = 0
    var given: [UInt: Given] = [:]
    var handles: [Key: UInt] = [:]

    /// The handle for a resource found, the one given before if there is one.
    mutating func handle(for found: ResourceChain.Found) -> UnsafeMutableRawPointer? {
        let key = Key(file: found.reference, type: found.resource.type, id: found.resource.id)
        if let handle = handles[key] {
            error = 0
            return UnsafeMutableRawPointer(bitPattern: handle)
        }
        guard let handle = Handles.make(ResourceByteOrder.loaded(found.bytes ?? [], type: key.type, flipper: resourceFlipper(key.type, key.id))) else {
            error = MacError.memoryFull.osErr
            return nil
        }
        let address = UInt(bitPattern: handle)
        given[address] = Given(key: key, loaded: found.bytes != nil)
        handles[key] = address
        error = 0
        return handle
    }

    mutating func forget(_ address: UInt) {
        guard let record = given.removeValue(forKey: address) else { return }
        handles[record.key] = nil
    }

    /// Writes a file's changed resources' handles into it.
    mutating func writeChanges(of reference: Int16) throws(MacError) {
        guard let file = chain.file(reference) else { throw .resourceFileNotFound }
        for (address, record) in given where record.key.file == reference && record.changed {
            guard let handle = UnsafeMutableRawPointer(bitPattern: address) else { continue }
            try file.setBytes(ResourceByteOrder.stored(Handles.bytes(handle), type: record.key.type, flipper: resourceFlipper(record.key.type, record.key.id)), type: record.key.type, id: record.key.id)
            given[address]?.changed = false
        }
    }
}

/// The Resource Manager's state behind a recursive lock: a program's
/// resource calls come from any thread, and one may call another.
private final class ResourceManager: @unchecked Sendable {

    private let mutex = UnsafeMutablePointer<pthread_mutex_t>.allocate(capacity: 1)
    private var state = ResourceState()

    init() {
        var attributes = pthread_mutexattr_t()
        pthread_mutexattr_init(&attributes)
        pthread_mutexattr_settype(&attributes, Int32(PTHREAD_MUTEX_RECURSIVE))
        pthread_mutex_init(mutex, &attributes)
        pthread_mutexattr_destroy(&attributes)
    }

    func withLock<T, E: Error>(_ body: (inout ResourceState) throws(E) -> T) throws(E) -> T {
        pthread_mutex_lock(mutex)
        defer { pthread_mutex_unlock(mutex) }
        state.openApplicationResources()
        return try body(&state)
    }
}

private let resourceState = ResourceManager()

/// Runs a Resource Manager call, ResError its result.
private func resources<T>(_ body: (inout ResourceState) throws(MacError) -> T, failing: T) -> T {
    resourceState.withLock { (state: inout ResourceState) -> T in
        do throws(MacError) {
            let result = try body(&state)
            state.error = 0
            return result
        } catch {
            state.error = error.osErr
            return failing
        }
    }
}

/// The record of a handle the Resource Manager gave: resNotFound for
/// another.
private func record(_ handle: UnsafeMutableRawPointer?, in state: ResourceState) throws(MacError) -> ResourceState.Given {
    guard let handle, let record = state.given[UInt(bitPattern: handle)] else { throw .resourceNotFound }
    return record
}

private func file(of record: ResourceState.Given, in state: ResourceState) throws(MacError) -> ResourceFile {
    guard let file = state.chain.file(record.key.file) else { throw .resourceFileNotFound }
    return file
}

// MARK: - Resource files

/// short FSOpenResFile(const FSRef *, SInt8 permission): -1, with ResError,
/// if it has no resources.
@c(_FSOpenResFile)
public func FSOpenResFile(_ ref: UnsafeRawPointer?, _ permission: Int8) -> FSIORefNum {
    resources({ (state: inout ResourceState) throws(MacError) -> FSIORefNum in
        guard let path = CoreServicesFiles.path(of: ref) else { throw .parameter }
        return FSIORefNum(try state.chain.open(path, fork: .resource, permission: ForkPermission(permission)))
    }, failing: -1)
}

/// OSErr FSOpenResourceFile(const FSRef *, UniCharCount forkNameLength,
/// const UniChar *forkName, SInt8 permissions, ResFileRefNum *): a data
/// fork's resources for an empty fork name.
@c(_FSOpenResourceFile)
public func FSOpenResourceFile(_ ref: UnsafeRawPointer?, _ nameLength: Int, _ forkName: UnsafePointer<UInt16>?, _ permission: Int8,
                               _ reference: UnsafeMutablePointer<FSIORefNum>?) -> Int16 {
    guard let reference else { return MacError.parameter.osErr }
    reference.pointee = resources({ (state: inout ResourceState) throws(MacError) -> FSIORefNum in
        guard let path = CoreServicesFiles.path(of: ref) else { throw .parameter }
        return FSIORefNum(try state.chain.open(path, fork: nameLength == 0 ? .data : .resource, permission: ForkPermission(permission)))
    }, failing: -1)
    return ResError()
}

/// short FSpOpenResFile(const FSSpec *, SignedByte permission).
@c(_FSpOpenResFile)
public func FSpOpenResFile(_ spec: UnsafePointer<FSSpec>?, _ permission: Int8) -> FSIORefNum {
    resources({ (state: inout ResourceState) throws(MacError) -> FSIORefNum in
        guard let path = path(of: spec) else { throw .parameter }
        guard let found = fileSystem.lookUp(path) else { throw .fileNotFound }
        return FSIORefNum(try state.chain.open(found, fork: .resource, permission: ForkPermission(permission)))
    }, failing: -1)
}

/// void FSCreateResFile(const FSRef *parentRef, UniCharCount nameLength,
/// const UniChar *name, FSCatalogInfoBitmap whichInfo, const FSCatalogInfo
/// *, FSRef *newRef, FSSpec *newSpec): a file with an empty resource fork;
/// dupFNErr if it has resources already.
@c(_FSCreateResFile)
public func FSCreateResFile(_ parent: UnsafeRawPointer?, _ length: Int, _ name: UnsafePointer<UInt16>?, _ which: UInt32,
                            _ info: UnsafeRawPointer?, _ ref: UnsafeMutableRawPointer?, _ spec: UnsafeMutablePointer<FSSpec>?) {
    resources({ (state: inout ResourceState) throws(MacError) in
        guard let folder = CoreServicesFiles.path(of: parent), let name, length > 0, length <= 255 else { throw .parameter }
        let leaf = FileNames.posix(String(decoding: UnsafeBufferPointer(start: name, count: length), as: UTF16.self))
        let path = folder == "/" ? "/" + leaf : folder + "/" + leaf
        let created = FSCreateFileUnicode(parent, length, name, which, info, nil, nil)
        guard created == 0 || created == MacError.duplicateFileName.osErr else { throw MacError(Int32(created)) }
        try state.chain.create(path)
        CoreServicesFiles.store(path, in: ref)
        store(fileSystem.spec(forPath: path), in: spec)
    }, failing: ())
}

/// void FSpCreateResFile(const FSSpec *, OSType creator, OSType fileType,
/// ScriptCode).
@c(_FSpCreateResFile)
public func FSpCreateResFile(_ spec: UnsafePointer<FSSpec>?, _ creator: UInt32, _ type: UInt32, _ script: Int16) {
    resources({ (state: inout ResourceState) throws(MacError) in
        guard let path = path(of: spec) else { throw .parameter }
        try state.chain.create(path, finderInfo: FinderInfo(type: FourCharCode(type), creator: FourCharCode(creator)))
    }, failing: ())
}

/// void CloseResFile(ResFileRefNum): its changes written, its resources'
/// handles disposed of.
@c(_CloseResFile)
public func CloseResFile(_ reference: Int16) {
    resources({ (state: inout ResourceState) throws(MacError) in
        try state.writeChanges(of: reference)
        for (address, record) in state.given where record.key.file == reference {
            state.forget(address)
            if let handle = UnsafeMutableRawPointer(bitPattern: address) { Handles.dispose(handle) }
        }
        try state.chain.close(reference)
    }, failing: ())
}

/// OSErr UpdateResFile(ResFileRefNum).
@c(_UpdateResFile)
public func UpdateResFile(_ reference: Int16) {
    resources({ (state: inout ResourceState) throws(MacError) in
        try state.writeChanges(of: reference)
        try state.chain.update(reference)
    }, failing: ())
}

/// ResFileRefNum CurResFile(void).
@c(_CurResFile)
public func CurResFile() -> FSIORefNum {
    resourceState.withLock { FSIORefNum($0.chain.current) }
}

/// void UseResFile(ResFileRefNum).
@c(_UseResFile)
public func UseResFile(_ reference: Int16) {
    resources({ (state: inout ResourceState) throws(MacError) in
        // A file out of the chain isn't one to search from.
        guard !state.chain.orphans.contains(where: { $0.reference == reference }) else { throw .resourceFileNotFound }
        try state.chain.use(reference)
    }, failing: ())
}

/// OSErr ResError(void).
@c(_ResError)
public func ResError() -> Int16 {
    resourceState.withLock { $0.error }
}

/// void SetResLoad(Boolean): whether Get calls read resources' bytes, or
/// give empty handles that LoadResource fills.
@c(_SetResLoad)
public func SetResLoad(_ load: UInt8) {
    resourceState.withLock { $0.chain.loadsResources = load != 0 }
}

// MARK: - Getting resources

private func get(_ find: (ResourceChain) throws(MacError) -> ResourceChain.Found) -> UnsafeMutableRawPointer? {
    resources({ (state: inout ResourceState) throws(MacError) -> UnsafeMutableRawPointer? in
        let handle = state.handle(for: try find(state.chain))
        if handle == nil { throw .memoryFull }
        return handle
    }, failing: nil)
}

/// A resource by its ID. One that isn't there is no error to ResError on
/// 64-bit Darwin, where one that isn't there by name or index is
/// resNotFound (measured on macOS 27).
private func get(type: UInt32, id: Int16, oneFile: Bool) -> UnsafeMutableRawPointer? {
    let handle = get { (chain) throws(MacError) in try chain.get(type: FourCharCode(type), id: id, oneFile: oneFile) }
    #if _pointerBitWidth(_64)
    resourceState.withLock { if handle == nil, $0.error == MacError.resourceNotFound.osErr { $0.error = 0 } }
    #endif
    return handle
}

/// Handle GetResource(ResType, ResID): from the current file back.
@c(_GetResource)
public func GetResource(_ type: UInt32, _ id: Int16) -> UnsafeMutableRawPointer? {
    get(type: type, id: id, oneFile: false)
}

/// Handle Get1Resource(ResType, ResID): from the current file alone.
@c(_Get1Resource)
public func Get1Resource(_ type: UInt32, _ id: Int16) -> UnsafeMutableRawPointer? {
    get(type: type, id: id, oneFile: true)
}

/// Handle GetNamedResource(ResType, ConstStr255Param).
@c(_GetNamedResource)
public func GetNamedResource(_ type: UInt32, _ name: UnsafePointer<UInt8>?) -> UnsafeMutableRawPointer? {
    guard let name else { return nil }
    let string = pascalString(at: UnsafeRawPointer(name))
    return get { (chain) throws(MacError) in try chain.get(type: FourCharCode(type), named: string) }
}

/// Handle Get1NamedResource(ResType, ConstStr255Param).
@c(_Get1NamedResource)
public func Get1NamedResource(_ type: UInt32, _ name: UnsafePointer<UInt8>?) -> UnsafeMutableRawPointer? {
    guard let name else { return nil }
    let string = pascalString(at: UnsafeRawPointer(name))
    return get { (chain) throws(MacError) in try chain.get(type: FourCharCode(type), named: string, oneFile: true) }
}

/// Handle GetIndResource(ResType, ResourceIndex): the index-th (from 1) of a
/// type, through the files from the current one back.
@c(_GetIndResource)
public func GetIndResource(_ type: UInt32, _ index: Int16) -> UnsafeMutableRawPointer? {
    get { (chain) throws(MacError) in try chain.get(type: FourCharCode(type), index: Int(index)) }
}

/// Handle Get1IndResource(ResType, ResourceIndex).
@c(_Get1IndResource)
public func Get1IndResource(_ type: UInt32, _ index: Int16) -> UnsafeMutableRawPointer? {
    get { (chain) throws(MacError) in try chain.get(type: FourCharCode(type), index: Int(index), oneFile: true) }
}

/// ResourceCount CountResources(ResType).
@c(_CountResources)
public func CountResources(_ type: UInt32) -> Int16 {
    resourceState.withLock { Int16(clamping: $0.chain.count(type: FourCharCode(type))) }
}

/// ResourceCount Count1Resources(ResType).
@c(_Count1Resources)
public func Count1Resources(_ type: UInt32) -> Int16 {
    resourceState.withLock { Int16(clamping: $0.chain.count(type: FourCharCode(type), oneFile: true)) }
}

/// ResourceCount CountTypes(void).
@c(_CountTypes)
public func CountTypes() -> Int16 {
    resourceState.withLock { Int16(clamping: $0.chain.types().count) }
}

/// ResourceCount Count1Types(void).
@c(_Count1Types)
public func Count1Types() -> Int16 {
    resourceState.withLock { Int16(clamping: $0.chain.types(oneFile: true).count) }
}

private func indexedType(_ type: UnsafeMutablePointer<UInt32>?, _ index: Int16, oneFile: Bool) {
    resources({ (state: inout ResourceState) throws(MacError) in
        let types = state.chain.types(oneFile: oneFile)
        guard index >= 1, Int(index) <= types.count else {
            type?.pointee = 0
            throw .resourceNotFound
        }
        type?.pointee = types[Int(index) - 1].rawValue
    }, failing: ())
}

/// void GetIndType(ResType *, ResourceIndex).
@c(_GetIndType)
public func GetIndType(_ type: UnsafeMutablePointer<UInt32>?, _ index: Int16) {
    indexedType(type, index, oneFile: false)
}

/// void Get1IndType(ResType *, ResourceIndex).
@c(_Get1IndType)
public func Get1IndType(_ type: UnsafeMutablePointer<UInt32>?, _ index: Int16) {
    indexedType(type, index, oneFile: true)
}

/// ResID UniqueID(ResType).
@c(_UniqueID)
public func UniqueID(_ type: UInt32) -> Int16 {
    resourceState.withLock { $0.chain.uniqueID(type: FourCharCode(type)) }
}

/// ResID Unique1ID(ResType).
@c(_Unique1ID)
public func Unique1ID(_ type: UInt32) -> Int16 {
    resourceState.withLock { $0.chain.uniqueID(type: FourCharCode(type), oneFile: true) }
}

/// The international resources ('itl0' to 'itl4') aren't the system's
/// here: programs use their own defaults when there are none.
@c(_GetIntlResource)
public func GetIntlResource(_ id: Int16) -> UnsafeMutableRawPointer? {
    resourceState.withLock { $0.error = MacError.resourceNotFound.osErr }
    return nil
}

// MARK: - Resources' handles

/// void LoadResource(Handle): an unloaded resource's bytes read into it.
@c(_LoadResource)
public func LoadResource(_ handle: UnsafeMutableRawPointer?) {
    resources({ (state: inout ResourceState) throws(MacError) in
        guard let handle else { throw .nilHandle }
        let given = try record(handle, in: state)
        guard !given.loaded else { return }
        let bytes = try file(of: given, in: state).bytes(type: given.key.type, id: given.key.id)
        guard Handles.set(handle, to: ResourceByteOrder.loaded(bytes, type: given.key.type, flipper: resourceFlipper(given.key.type, given.key.id))) else { throw .memoryFull }
        state.given[UInt(bitPattern: handle)]?.loaded = true
    }, failing: ())
}

/// void ReleaseResource(Handle): the handle is disposed of; getting the
/// resource again makes another.
@c(_ReleaseResource)
public func ReleaseResource(_ handle: UnsafeMutableRawPointer?) {
    resources({ (state: inout ResourceState) throws(MacError) in
        _ = try record(handle, in: state)
        guard let handle else { return }
        state.forget(UInt(bitPattern: handle))
        Handles.dispose(handle)
    }, failing: ())
}

/// Releases a caller-owned picture while the resource manager keeps resource pictures.
@c(_KillPicture)
public func KillPicture(_ handle: UnsafeMutableRawPointer?) {
    guard let handle else { return }
    resourceState.withLock { state in
        if state.given[UInt(bitPattern: handle)] == nil { Handles.dispose(handle) }
    }
}

/// void DetachResource(Handle): the handle is the program's from now on.
@c(_DetachResource)
public func DetachResource(_ handle: UnsafeMutableRawPointer?) {
    resources({ (state: inout ResourceState) throws(MacError) in
        _ = try record(handle, in: state)
        if let handle { state.forget(UInt(bitPattern: handle)) }
    }, failing: ())
}

/// ResFileRefNum HomeResFile(Handle): -1 for a handle that isn't a
/// resource's.
@c(_HomeResFile)
public func HomeResFile(_ handle: UnsafeMutableRawPointer?) -> FSIORefNum {
    resources({ (state: inout ResourceState) throws(MacError) -> FSIORefNum in FSIORefNum(try record(handle, in: state).key.file) }, failing: -1)
}

/// void GetResInfo(Handle, ResID *, ResType *, Str255 name).
@c(_GetResInfo)
public func GetResInfo(_ handle: UnsafeMutableRawPointer?, _ id: UnsafeMutablePointer<Int16>?, _ type: UnsafeMutablePointer<UInt32>?,
                       _ name: UnsafeMutablePointer<UInt8>?) {
    resources({ (state: inout ResourceState) throws(MacError) in
        let given = try record(handle, in: state)
        id?.pointee = given.key.id
        type?.pointee = given.key.type.rawValue
        if let name {
            let resource = try file(of: given, in: state).resource(type: given.key.type, id: given.key.id)
            store(resource?.name ?? PascalString(), at: UnsafeMutableRawPointer(name))
        }
    }, failing: ())
}

/// void SetResInfo(Handle, ResID, ConstStr255Param name): a new ID, and a
/// new name unless it is NULL.
@c(_SetResInfo)
public func SetResInfo(_ handle: UnsafeMutableRawPointer?, _ id: Int16, _ name: UnsafePointer<UInt8>?) {
    resources({ (state: inout ResourceState) throws(MacError) in
        let given = try record(handle, in: state)
        let newName: PascalString?? = name.map { .some(pascalString(at: UnsafeRawPointer($0))) }
        try file(of: given, in: state).setInfo(type: given.key.type, id: given.key.id, newID: id, name: newName)
        guard let handle else { return }
        let address = UInt(bitPattern: handle)
        state.forget(address)
        var moved = given
        moved.key.id = id
        state.given[address] = moved
        state.handles[moved.key] = address
    }, failing: ())
}

/// ResAttributes GetResAttrs(Handle).
@c(_GetResAttrs)
public func GetResAttrs(_ handle: UnsafeMutableRawPointer?) -> Int16 {
    resources({ (state: inout ResourceState) throws(MacError) -> Int16 in
        let given = try record(handle, in: state)
        let resource = try file(of: given, in: state).resource(type: given.key.type, id: given.key.id)
        var attributes = resource?.attributes ?? []
        if given.changed { attributes.insert(.changed) }
        return Int16(attributes.rawValue)
    }, failing: 0)
}

/// void SetResAttrs(Handle, ResAttributes).
@c(_SetResAttrs)
public func SetResAttrs(_ handle: UnsafeMutableRawPointer?, _ attributes: Int16) {
    resources({ (state: inout ResourceState) throws(MacError) in
        let given = try record(handle, in: state)
        try file(of: given, in: state).setAttributes(
            ResourceAttributes(rawValue: UInt8(truncatingIfNeeded: attributes)), type: given.key.type, id: given.key.id
        )
    }, failing: ())
}

/// long GetResourceSizeOnDisk(Handle).
@c(_GetResourceSizeOnDisk)
public func GetResourceSizeOnDisk(_ handle: UnsafeMutableRawPointer?) -> Int {
    resources({ (state: inout ResourceState) throws(MacError) -> Int in
        let given = try record(handle, in: state)
        return try file(of: given, in: state).size(type: given.key.type, id: given.key.id)
    }, failing: -1)
}

/// long GetMaxResourceSize(Handle): its handle's size if it is loaded.
@c(_GetMaxResourceSize)
public func GetMaxResourceSize(_ handle: UnsafeMutableRawPointer?) -> Int {
    resources({ (state: inout ResourceState) throws(MacError) -> Int in
        let given = try record(handle, in: state)
        if given.loaded, let handle { return Handles.size(handle) }
        return try file(of: given, in: state).size(type: given.key.type, id: given.key.id)
    }, failing: -1)
}

// MARK: - Changing resources

/// void AddResource(Handle, ResType, ResID, ConstStr255Param name): the
/// handle's bytes, a resource of the current file, written when it is
/// updated. addResFailed if it has one of the type and ID.
@c(_AddResource)
public func AddResource(_ handle: UnsafeMutableRawPointer?, _ type: UInt32, _ id: Int16, _ name: UnsafePointer<UInt8>?) {
    resources({ (state: inout ResourceState) throws(MacError) in
        guard let handle else { throw .addResourceFailed }
        guard state.given[UInt(bitPattern: handle)] == nil else { throw .addResourceFailed }
        let reference = state.chain.current
        guard let file = state.chain.file(reference) else { throw .resourceFileNotFound }
        let resourceName = name.map { pascalString(at: UnsafeRawPointer($0)) }
        try file.add(Resource(type: FourCharCode(type), id: id, name: resourceName),
                     bytes: ResourceByteOrder.stored(Handles.bytes(handle), type: FourCharCode(type), flipper: resourceFlipper(FourCharCode(type), id)))
        let key = ResourceState.Key(file: reference, type: FourCharCode(type), id: id)
        state.given[UInt(bitPattern: handle)] = ResourceState.Given(key: key, loaded: true)
        state.handles[key] = UInt(bitPattern: handle)
    }, failing: ())
}

/// void ChangedResource(Handle): its handle's bytes are written when the
/// file is updated. resAttrErr for a protected resource.
@c(_ChangedResource)
public func ChangedResource(_ handle: UnsafeMutableRawPointer?) {
    resources({ (state: inout ResourceState) throws(MacError) in
        let given = try record(handle, in: state)
        let resource = try file(of: given, in: state).resource(type: given.key.type, id: given.key.id)
        guard resource?.attributes.contains(.protected) != true else { throw .resourceAttribute }
        if let handle { state.given[UInt(bitPattern: handle)]?.changed = true }
    }, failing: ())
}

/// void WriteResource(Handle): a changed resource's bytes written to its
/// file now.
@c(_WriteResource)
public func WriteResource(_ handle: UnsafeMutableRawPointer?) {
    resources({ (state: inout ResourceState) throws(MacError) in
        let given = try record(handle, in: state)
        guard given.changed, let handle else { return }
        let file = try file(of: given, in: state)
        try file.setBytes(ResourceByteOrder.stored(Handles.bytes(handle), type: given.key.type, flipper: resourceFlipper(given.key.type, given.key.id)), type: given.key.type, id: given.key.id)
        state.given[UInt(bitPattern: handle)]?.changed = false
        try file.update()
    }, failing: ())
}

/// void RemoveResource(Handle): taken out of its file, which is written
/// when it is updated; the handle is the program's. rmvResFailed for a
/// protected resource.
@c(_RemoveResource)
public func RemoveResource(_ handle: UnsafeMutableRawPointer?) {
    resources({ (state: inout ResourceState) throws(MacError) in
        let given = try record(handle, in: state)
        try file(of: given, in: state).remove(type: given.key.type, id: given.key.id)
        if let handle { state.forget(UInt(bitPattern: handle)) }
    }, failing: ())
}

// MARK: - Strings

/// void GetIndString(Str255 theString, short strListID, short index): the
/// index-th (from 1) string of a 'STR#' resource; empty if there is none.
@c(_GetIndString)
public func GetIndString(_ string: UnsafeMutablePointer<UInt8>?, _ listID: Int16, _ index: Int16) {
    guard let string else { return }
    string.pointee = 0
    let list = resources({ (state: inout ResourceState) throws(MacError) -> StringList? in
        let found = try state.chain.get(type: StringList.resourceType, id: listID)
        var bytes = found.bytes ?? []
        if found.bytes == nil, let file = state.chain.file(found.reference) {
            bytes = try file.bytes(type: StringList.resourceType, id: listID)
        }
        return try StringList(bytes: bytes)
    }, failing: nil)
    if let list { store(list[Int(index)], at: UnsafeMutableRawPointer(string)) }
}

/// StringHandle GetString(short stringID): a 'STR ' resource's handle.
@c(_GetString)
public func GetString(_ id: Int16) -> UnsafeMutableRawPointer? {
    GetResource(StringResource.resourceType.rawValue, id)
}

// MARK: - The chain's order

/// The path of a file made of a volume, a folder and a name.
private func path(volume: Int16, directory: Int32, name fileName: UnsafePointer<UInt8>?) throws(MacError) -> String {
    let spec = try fileSystem.makeSpec(volume: volume, directory: directory, name: name(fileName)).spec
    guard let path = fileSystem.path(of: spec) else { throw .fileNotFound }
    return path
}

/// OSErr DetachResourceFile(ResFileRefNum): takes a file out of the chain
/// and leaves it open.
@c(_DetachResourceFile)
public func DetachResourceFile(_ reference: Int16) -> Int16 {
    resources({ (state: inout ResourceState) throws(MacError) in try state.chain.detach(reference) }, failing: ())
    return ResError()
}

/// OSErr InsertResourceFile(ResFileRefNum, RsrcChainLocation): puts a file
/// out of the chain into it: above every file (4), above the application's
/// (2), which is the first opened, or below it (1) or the system's (0),
/// which is the chain's end. One put above every file becomes the current
/// file; one already in the chain stays where it is.
@c(_InsertResourceFile)
public func InsertResourceFile(_ reference: Int16, _ location: Int16) -> Int16 {
    resources({ (state: inout ResourceState) throws(MacError) in
        let count = state.chain.files.count
        guard !state.chain.files.contains(where: { $0.reference == reference }) else {
            guard (0 ... 4).contains(location), location != 3 else { throw .parameter }
            return
        }
        switch location {
        case 4:
            try state.chain.insert(reference, at: 0)
            try state.chain.use(reference)
        case 2: try state.chain.insert(reference, at: max(count - 1, 0))
        case 0, 1: try state.chain.insert(reference, at: count)
        default: throw .parameter
        }
    }, failing: ())
    return ResError()
}

/// OSErr GetTopResourceFile(ResFileRefNum *): the file searched first of
/// all, the last opened.
@c(_GetTopResourceFile)
public func GetTopResourceFile(_ reference: UnsafeMutablePointer<FSIORefNum>?) -> Int16 {
    resources({ (state: inout ResourceState) throws(MacError) in
        guard let top = state.chain.files.first else { throw .resourceFileNotFound }
        reference?.pointee = FSIORefNum(top.reference)
    }, failing: ())
    return ResError()
}

/// OSErr GetNextResourceFile(ResFileRefNum cur, ResFileRefNum *next): the
/// file searched after one; resFNotFound, with none, after the last.
@c(_GetNextResourceFile)
public func GetNextResourceFile(_ current: Int16, _ next: UnsafeMutablePointer<FSIORefNum>?) -> Int16 {
    next?.pointee = 0
    resources({ (state: inout ResourceState) throws(MacError) in
        let files = state.chain.files
        guard let index = files.firstIndex(where: { $0.reference == current }), index + 1 < files.count else { throw .resourceFileNotFound }
        next?.pointee = FSIORefNum(files[index + 1].reference)
    }, failing: ())
    return ResError()
}

/// OSErr FSOpenOrphanResFile(const FSRef *, SignedByte permission,
/// ResFileRefNum *): a file's resources opened out of the chain, the current
/// file as it was.
@c(_FSOpenOrphanResFile)
public func FSOpenOrphanResFile(_ ref: UnsafeRawPointer?, _ permission: Int8, _ reference: UnsafeMutablePointer<FSIORefNum>?) -> Int16 {
    guard let reference else { return MacError.parameter.osErr }
    reference.pointee = resources({ (state: inout ResourceState) throws(MacError) -> FSIORefNum in
        guard let path = CoreServicesFiles.path(of: ref) else { throw .parameter }
        return FSIORefNum(try state.chain.openOrphan(path, fork: .resource, permission: ForkPermission(permission)))
    }, failing: -1)
    return ResError()
}

/// OSErr FSpOpenOrphanResFile(const FSSpec *, SignedByte permission,
/// ResFileRefNum *).
@c(_FSpOpenOrphanResFile)
public func FSpOpenOrphanResFile(_ spec: UnsafePointer<FSSpec>?, _ permission: Int8, _ reference: UnsafeMutablePointer<FSIORefNum>?) -> Int16 {
    guard let reference else { return MacError.parameter.osErr }
    reference.pointee = resources({ (state: inout ResourceState) throws(MacError) -> FSIORefNum in
        guard let path = path(of: spec) else { throw .parameter }
        guard let found = fileSystem.lookUp(path) else { throw .fileNotFound }
        return FSIORefNum(try state.chain.openOrphan(found, fork: .resource, permission: ForkPermission(permission)))
    }, failing: -1)
    return ResError()
}

/// Whether a file's resources are open, in the chain or out of it, and the
/// number they are open by.
private func alreadyOpen(_ path: String?, _ inChain: UnsafeMutablePointer<UInt8>?, _ reference: UnsafeMutablePointer<FSIORefNum>?) -> UInt8 {
    inChain?.pointee = 0
    guard let path = path.flatMap({ fileSystem.lookUp($0) }) else { return 0 }
    return resourceState.withLock { state in
        if let open = state.chain.files.first(where: { $0.file.fork?.path == path }) {
            inChain?.pointee = 1
            reference?.pointee = FSIORefNum(open.reference)
            return 1
        }
        if let open = state.chain.orphans.first(where: { $0.file.fork?.path == path }) {
            reference?.pointee = FSIORefNum(open.reference)
            return 1
        }
        return 0
    }
}

/// Boolean FSResourceFileAlreadyOpen(const FSRef *, Boolean *inChain,
/// ResFileRefNum *).
@c(_FSResourceFileAlreadyOpen)
public func FSResourceFileAlreadyOpen(_ ref: UnsafeRawPointer?, _ inChain: UnsafeMutablePointer<UInt8>?,
                                      _ reference: UnsafeMutablePointer<FSIORefNum>?) -> UInt8 {
    alreadyOpen(CoreServicesFiles.path(of: ref), inChain, reference)
}

/// Boolean FSpResourceFileAlreadyOpen(const FSSpec *, Boolean *inChain,
/// ResFileRefNum *).
@c(_FSpResourceFileAlreadyOpen)
public func FSpResourceFileAlreadyOpen(_ spec: UnsafePointer<FSSpec>?, _ inChain: UnsafeMutablePointer<UInt8>?,
                                       _ reference: UnsafeMutablePointer<FSIORefNum>?) -> UInt8 {
    alreadyOpen(path(of: spec), inChain, reference)
}

// MARK: - More ways to make and open resource files

/// OSErr FSCreateResourceFile(const FSRef *parentRef, UniCharCount
/// nameLength, const UniChar *name, FSCatalogInfoBitmap, const FSCatalogInfo
/// *, UniCharCount forkNameLength, const UniChar *forkName, FSRef *newRef,
/// FSSpec *newSpec): a file with no resources yet, in its data fork for an
/// empty fork name.
@c(_FSCreateResourceFile)
public func FSCreateResourceFile(_ parent: UnsafeRawPointer?, _ length: Int, _ name: UnsafePointer<UInt16>?, _ which: UInt32,
                                 _ info: UnsafeRawPointer?, _ forkNameLength: Int, _ forkName: UnsafePointer<UInt16>?,
                                 _ ref: UnsafeMutableRawPointer?, _ spec: UnsafeMutablePointer<FSSpec>?) -> Int16 {
    resources({ (state: inout ResourceState) throws(MacError) in
        guard let folder = CoreServicesFiles.path(of: parent), let leaf = unicodeName(length, name) else { throw .parameter }
        let path = folder == "/" ? "/" + leaf : folder + "/" + leaf
        let created = FSCreateFileUnicode(parent, length, name, which, info, nil, nil)
        guard created == 0 || created == MacError.duplicateFileName.osErr else { throw MacError(Int32(created)) }
        try state.chain.create(path, fork: forkNameLength == 0 ? .data : .resource)
        CoreServicesFiles.store(path, in: ref)
        store(fileSystem.spec(forPath: path), in: spec)
    }, failing: ())
    return ResError()
}

/// OSErr FSCreateResourceFork(const FSRef *, UniCharCount forkNameLength,
/// const UniChar *forkName, UInt32 flags): an empty resource map in a fork
/// of a file that is there.
@c(_FSCreateResourceFork)
public func FSCreateResourceFork(_ ref: UnsafeRawPointer?, _ forkNameLength: Int, _ forkName: UnsafePointer<UInt16>?, _ flags: UInt32) -> Int16 {
    resources({ (state: inout ResourceState) throws(MacError) in
        guard let path = CoreServicesFiles.path(of: ref) else { throw .parameter }
        try state.chain.create(path, fork: forkNameLength == 0 ? .data : .resource)
    }, failing: ())
    return ResError()
}

/// void HCreateResFile(FSVolumeRefNum, SInt32 dirID, ConstStr255Param).
@c(_HCreateResFile)
public func HCreateResFile(_ volume: Int16, _ directory: Int32, _ fileName: UnsafePointer<UInt8>?) {
    resources({ (state: inout ResourceState) throws(MacError) in
        try state.chain.create(try path(volume: volume, directory: directory, name: fileName))
    }, failing: ())
}

/// ResFileRefNum HOpenResFile(FSVolumeRefNum, SInt32 dirID,
/// ConstStr255Param, SInt8 permission).
@c(_HOpenResFile)
public func HOpenResFile(_ volume: Int16, _ directory: Int32, _ fileName: UnsafePointer<UInt8>?, _ permission: Int8) -> FSIORefNum {
    resources({ (state: inout ResourceState) throws(MacError) -> FSIORefNum in
        let path = try path(volume: volume, directory: directory, name: fileName)
        guard let found = fileSystem.lookUp(path) else { throw .fileNotFound }
        return FSIORefNum(try state.chain.open(found, fork: .resource, permission: ForkPermission(permission)))
    }, failing: -1)
}

/// ResFileRefNum OpenRFPerm(ConstStr255Param, FSVolumeRefNum, SInt8
/// permission): a file by its name in a volume or a working folder.
@c(_OpenRFPerm)
public func OpenRFPerm(_ fileName: UnsafePointer<UInt8>?, _ volume: Int16, _ permission: Int8) -> FSIORefNum {
    HOpenResFile(volume, 0, fileName, permission)
}

/// ResFileAttributes GetResFileAttrs(ResFileRefNum): the file's map's
/// flags: read-only, to be compacted, changed. A map that has changed is
/// one to compact, as a Mac says of a file a resource was added to.
@c(_GetResFileAttrs)
public func GetResFileAttrs(_ reference: Int16) -> Int16 {
    resources({ (state: inout ResourceState) throws(MacError) -> Int16 in
        guard let file = state.chain.file(reference) else { throw .resourceFileNotFound }
        let compact: UInt16 = file.isChanged ? 0x40 : 0
        return Int16(bitPattern: file.attributes.rawValue | compact)
    }, failing: 0)
}

/// void SetResFileAttrs(ResFileRefNum, ResFileAttributes).
@c(_SetResFileAttrs)
public func SetResFileAttrs(_ reference: Int16, _ attributes: Int16) {
    resources({ (state: inout ResourceState) throws(MacError) in
        guard let file = state.chain.file(reference) else { throw .resourceFileNotFound }
        file.attributes = ResourceFileAttributes(rawValue: UInt16(bitPattern: attributes))
    }, failing: ())
}

/// void SetResPurge(Boolean): whether purged resources are written first;
/// nothing is purged here. ResError is left as it was.
@c(_SetResPurge)
public func SetResPurge(_ install: UInt8) {}

// MARK: - Parts of resources

/// void ReadPartialResource(Handle, SInt32 offset, void *buffer, SInt32
/// count): bytes of a resource as its file has it, whatever its handle
/// has. inputOutOfBounds for bytes past its end.
@c(_ReadPartialResource)
public func ReadPartialResource(_ handle: UnsafeMutableRawPointer?, _ offset: Int32, _ buffer: UnsafeMutableRawPointer?, _ count: Int32) {
    resources({ (state: inout ResourceState) throws(MacError) in
        let given = try record(handle, in: state)
        let bytes = try file(of: given, in: state).bytes(type: given.key.type, id: given.key.id)
        guard let buffer, offset >= 0, count >= 0 else { throw .parameter }
        // Past the resource's end there is nothing to read, which is no error.
        let have = max(0, min(Int(count), bytes.count - Int(offset)))
        if have > 0 { bytes.withUnsafeBytes { buffer.copyMemory(from: $0.baseAddress! + Int(offset), byteCount: have) } }
    }, failing: ())
}

/// void WritePartialResource(Handle, SInt32 offset, const void *buffer,
/// SInt32 count): bytes into a resource in its file, which grows to have
/// them.
@c(_WritePartialResource)
public func WritePartialResource(_ handle: UnsafeMutableRawPointer?, _ offset: Int32, _ buffer: UnsafeRawPointer?, _ count: Int32) {
    resources({ (state: inout ResourceState) throws(MacError) in
        let given = try record(handle, in: state)
        let file = try file(of: given, in: state)
        var bytes = try file.bytes(type: given.key.type, id: given.key.id)
        guard let buffer, offset >= 0, count >= 0 else { throw .parameter }
        let end = Int(offset) + Int(count)
        if end > bytes.count { bytes.append(contentsOf: [UInt8](repeating: 0, count: end - bytes.count)) }
        bytes.replaceSubrange(Int(offset) ..< end, with: UnsafeRawBufferPointer(start: buffer, count: Int(count)))
        try file.setBytes(bytes, type: given.key.type, id: given.key.id)
    }, failing: ())
}

/// void SetResourceSize(Handle, SInt32 newSize): a resource's size in its
/// file, its handle left as it is.
@c(_SetResourceSize)
public func SetResourceSize(_ handle: UnsafeMutableRawPointer?, _ size: Int32) {
    resources({ (state: inout ResourceState) throws(MacError) in
        let given = try record(handle, in: state)
        let file = try file(of: given, in: state)
        guard size >= 0 else { throw .parameter }
        var bytes = try file.bytes(type: given.key.type, id: given.key.id)
        if bytes.count > Int(size) { bytes.removeLast(bytes.count - Int(size)) }
        else { bytes.append(contentsOf: [UInt8](repeating: 0, count: Int(size) - bytes.count)) }
        try file.setBytes(bytes, type: given.key.type, id: given.key.id)
    }, failing: ())
}

/// Handle GetNextFOND(Handle): the font family resource found after one,
/// the first for none: the families the files searched have, in order.
@c(_GetNextFOND)
public func GetNextFOND(_ family: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    resources({ (state: inout ResourceState) throws(MacError) -> UnsafeMutableRawPointer? in
        let type: FourCharCode = "FOND"
        var index = 1
        if let family {
            let key = try record(family, in: state).key
            let count = state.chain.count(type: type)
            guard let at = (1 ... max(count, 1)).first(where: { index in
                guard let found = try? state.chain.get(type: type, index: index) else { return false }
                return found.reference == key.file && found.resource.id == key.id
            }) else { throw .resourceNotFound }
            index = at + 1
        }
        guard let handle = state.handle(for: try state.chain.get(type: type, index: index)) else { throw .memoryFull }
        return handle
    }, failing: nil)
}

// MARK: - Procedure pointers

@c(_NewResErrUPP) public func NewResErrUPP(_ procedure: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? { procedure }
@c(_DisposeResErrUPP) public func DisposeResErrUPP(_ procedure: UnsafeMutableRawPointer?) {}

@c(_InvokeResErrUPP)
public func InvokeResErrUPP(_ error: Int16, _ procedure: UnsafeMutableRawPointer?) {
    guard let procedure else { return }
    unsafeBitCast(procedure, to: (@convention(c) (Int16) -> Void).self)(error)
}
