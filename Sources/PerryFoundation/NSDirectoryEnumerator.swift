import PerryObjCInterop

// NSDirectoryEnumerator walks a snapshot of paths. The root and the path
// most recently returned are kept for the legacy attribute accessors.

private final class DirectoryEnumeratorState {
    let manager: NSFileManager
    let root: String
    let entries: [(path: String, object: ObjCObject)]
    var index = 0

    init(manager: NSFileManager, root: String, paths: [String], object: (String) -> id?) {
        self.manager = manager
        self.root = root
        entries = paths.compactMap { path in object(path).map { (path, ObjCObject($0)) } }
    }
}

@ObjCClass("NSDirectoryEnumerator")
public final class NSDirectoryEnumerator: NSEnumerator {
    nonisolated(unsafe) static var directoryEnumeratorClass: Class!

    override public class func didDefineObjCClass(_ cls: ObjCClass) {
        NSObject.registerObjCCategoryStorageAllocated(cls)
        directoryEnumeratorClass = cls.storage
    }

    static func make(manager: NSFileManager, root: String, paths: [String], object: (String) -> id?) -> ObjCObject {
        let enumerator = Storage.allocate(directoryEnumeratorClass)!
        Storage.set(enumerator, DirectoryEnumeratorState(manager: manager, root: root, paths: paths, object: object))
        return ObjCObject(objcObject: ObjC.autorelease(enumerator)!, ownership: .retain)
    }

    private var state: DirectoryEnumeratorState? { Storage.get(objcObject, as: DirectoryEnumeratorState.self) }

    @ObjCMethod("nextObject")
    override func nextObject() -> ObjCObject? {
        guard let state, state.index < state.entries.count else { return nil }
        defer { state.index += 1 }
        return state.entries[state.index].object
    }

    @ObjCMethod("dealloc")
    func dealloc() {
        Storage.set(objcObject, nil)
        ObjC.superDealloc(objcObject, from: NSDirectoryEnumerator.directoryEnumeratorClass)
    }

    @ObjCMethod("skipDescendants") func skipDescendants() {}
    @ObjCMethod("skipDescendents") func skipDescendents() {}
    @ObjCMethod("level") func level() -> UInt { 0 }
    @ObjCMethod("isEnumeratingDirectoryPostOrder") func isEnumeratingDirectoryPostOrder() -> Bool { false }
    @ObjCMethod("fileAttributes")
    func fileAttributes() -> NSDictionary? {
        guard let state, state.index > 0 else { return nil }
        let path = Paths.appending(state.root, state.entries[state.index - 1].path)
        return state.manager.attributes(atPath: path, error: nil)
    }

    @ObjCMethod("directoryAttributes")
    func directoryAttributes() -> NSDictionary? {
        guard let state else { return nil }
        return state.manager.attributes(atPath: state.root, error: nil)
    }
}
