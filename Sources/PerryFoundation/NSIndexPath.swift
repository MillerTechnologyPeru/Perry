import CPerryFoundation
import FoundationPrivate
import FoundationEssentials
import PerryObjCInterop

/// An NSIndexPath's indexes.
final class IndexPathStorage {
    let value: IndexPathValue

    init(_ indexes: [UInt]) {
        value = IndexPathValue(indexes)
    }
}

enum IndexPaths {
    nonisolated(unsafe) static var indexPathClass: Class!

    static func indexes(_ object: id?) -> [UInt]? {
        Storage.get(object, as: IndexPathStorage.self)?.value.indexes
    }

    /// A new index path of class `cls`, +1.
    static func make(_ cls: UnsafeMutableRawPointer, _ indexes: [UInt]) -> id? {
        guard let object = Storage.allocate(cls) else { return nil }
        Storage.set(object, IndexPathStorage(indexes))
        return object
    }
}

/// NSIndexPath: an immutable list of indexes, such as a section and a row.
@ObjCClass("NSIndexPath")
public final class NSIndexPath: NSObject {
    /// Set-up after the class is defined.
    override public class func didDefineObjCClass(_ cls: ObjCClass) {
        NSObject.registerObjCCategoryStorageAllocated(cls)
        IndexPaths.indexPathClass = cls.storage
    }

    var value: IndexPathValue { Storage.get(objcObject, as: IndexPathStorage.self)?.value ?? IndexPathValue() }
    var indexes: [UInt] { value.indexes }

    private func setIndexes(_ indexes: [UInt]) -> Self {
        Storage.set(objcObject, IndexPathStorage(indexes))
        return self
    }

    @ObjCClassMethod("indexPathWithIndex:")
    static func make(_ cls: ObjCClass, index: UInt) -> NSIndexPath? {
        IndexPaths.make(cls.pointer, [index]).map { NSIndexPath(objCOwned: $0) }
    }

    @ObjCClassMethod("indexPathWithIndexes:length:")
    static func make(_ cls: ObjCClass, indexes: UnsafePointer<UInt>?, length: UInt) -> NSIndexPath? {
        let list = indexes.map { Array(UnsafeBufferPointer(start: $0, count: Int(length))) } ?? []
        return IndexPaths.make(cls.pointer, list).map { NSIndexPath(objCOwned: $0) }
    }

    @ObjCMethod("init") func initialize() -> Self { setIndexes([]) }
    @ObjCMethod("initWithIndex:") func initialize(index: UInt) -> Self { setIndexes([index]) }

    @ObjCMethod("initWithIndexes:length:")
    func initialize(indexes: UnsafePointer<UInt>?, length: UInt) -> Self {
        setIndexes(indexes.map { Array(UnsafeBufferPointer(start: $0, count: Int(length))) } ?? [])
    }

    @ObjCMethod("dealloc")
    func dealloc() {
        Storage.set(objcObject, nil)
        ObjC.superDealloc(objcObject, from: IndexPaths.indexPathClass)
    }

    @ObjCMethod("length") func length() -> UInt { value.length }

    /// NSNotFound past the end.
    @ObjCMethod("indexAtPosition:")
    func index(atPosition position: UInt) -> UInt {
        value.index(at: position) ?? UInt(Int.max)
    }

    @ObjCMethod("indexPathByAddingIndex:")
    func adding(_ index: UInt) -> NSIndexPath? {
        IndexPaths.make(IndexPaths.indexPathClass, value.adding(index).indexes).map { NSIndexPath(objCOwned: $0) }
    }

    @ObjCMethod("indexPathByRemovingLastIndex")
    func removingLastIndex() -> NSIndexPath? {
        IndexPaths.make(IndexPaths.indexPathClass, value.removingLast().indexes).map { NSIndexPath(objCOwned: $0) }
    }

    @ObjCMethod("getIndexes:")
    func getIndexes(_ buffer: UnsafeMutablePointer<UInt>) {
        for (offset, index) in indexes.enumerated() { buffer[offset] = index }
    }

    @ObjCMethod("getIndexes:range:")
    func getIndexes(_ buffer: UnsafeMutablePointer<UInt>, range: NSRange) {
        guard let slice = value.indexes(in: RangeValue(location: range.location, length: range.length)) else { return }
        for (offset, index) in slice.enumerated() { buffer[offset] = index }
    }

    /// NSComparisonResult: index by index, then the shorter first.
    @ObjCMethod("compare:")
    func compare(_ other: NSIndexPath) -> Int {
        value.compare(other.value)
    }

    @ObjCMethod("isEqual:")
    func isEqual(_ other: ObjCObject?) -> Bool {
        guard let other, other.is(NSIndexPath.self) else { return false }
        return other.unsafeCast(to: NSIndexPath.self).indexes == indexes
    }

    @ObjCMethod("hash")
    func hash() -> UInt { value.stableHash }

    @ObjCClassMethod("supportsSecureCoding") static func supportsSecureCoding() -> Bool { true }

    @ObjCMethod("encodeWithCoder:")
    func encode(coder: ObjCObject) {
        typealias EncodeInteger = @convention(c) (id, SEL, Int, id?) -> Void
        typealias EncodeObject = @convention(c) (id, SEL, id?, id?) -> Void
        unsafeBitCast(ObjC.msgSend, to: EncodeInteger.self)(coder.id, ObjC.selector("encodeInteger:forKey:"), Int(value.length), Strings.autoreleased("NSIndexPathLength"))
        if value.length > 0 {
            let bytes = DataObjects.autoreleased(Data(value.archiveBytes), cls: UnsafeMutableRawPointer(DataObjects.mutableClass))
            unsafeBitCast(ObjC.msgSend, to: EncodeObject.self)(coder.id, ObjC.selector("encodeObject:forKey:"), bytes, Strings.autoreleased("NSIndexPathData"))
        }
    }

    @ObjCMethod("initWithCoder:")
    func initialize(coder: ObjCObject) -> Self? {
        typealias DecodeInteger = @convention(c) (id, SEL, id?) -> Int
        typealias DecodeObject = @convention(c) (id, SEL, id?, id?) -> id?
        let length = unsafeBitCast(ObjC.msgSend, to: DecodeInteger.self)(coder.id, ObjC.selector("decodeIntegerForKey:"), Strings.autoreleased("NSIndexPathLength"))
        guard length >= 0 else { return nil }
        let bytes: [UInt8]
        if length == 0 {
            bytes = []
        } else {
            guard let data = unsafeBitCast(ObjC.msgSend, to: DecodeObject.self)(coder.id, ObjC.selector("decodeObjectOfClass:forKey:"), UnsafeMutableRawPointer(DataObjects.dataClass), Strings.autoreleased("NSIndexPathData")) else { return nil }
            bytes = Array(DataObjects.data(data))
        }
        guard let value = IndexPathValue(archiveBytes: bytes, count: UInt(length)) else { return nil }
        return setIndexes(value.indexes)
    }

    @ObjCMethod("copyWithZone:") func copy(zone: UnsafeMutableRawPointer?) -> NSIndexPath { self }

    @ObjCMethod("description")
    func description() -> String {
        let indexes = indexes
        return "<NSIndexPath: \(objcObject)> {length = \(indexes.count), path = \(indexes.map(String.init).joined(separator: " - "))}"
    }
}
