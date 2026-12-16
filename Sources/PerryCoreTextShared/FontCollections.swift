import PerryObjCInterop

// Core Text's font collections: the fonts some descriptors match, or all
// there are, but for those others match.

@ObjCClass("PerryCTFontCollection")
public final class CTFontCollection: NSObject {
    static let typeID: UInt = 0x50_0A

    /// nil for every font there is.
    var queries: [NSObject]?
    var exclusions: [NSObject]?
    var removesDuplicates = false

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("_cfTypeID") func cfTypeID() -> UInt { CTFontCollection.typeID }
    @ObjCMethod("copyWithZone:") func copy(zone: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? { duplicate().objCOwnedReturnValue() }
    @ObjCMethod("mutableCopyWithZone:") func mutableCopy(zone: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? { duplicate().objCOwnedReturnValue() }

    func duplicate() -> CTFontCollection {
        let copy = CTFontCollection()
        (copy.queries, copy.exclusions, copy.removesDuplicates) = (queries, exclusions, removesDuplicates)
        return copy
    }

    static func collection(_ object: ObjectRef?) -> CTFontCollection? { object.flatMap { NSObject($0).as(CTFontCollection.self) } }

    func apply(_ options: ObjectRef?) {
        guard let options else { return }
        if let value = Wrapped.Dictionary(options).object(forKey: "NSCTFontCollectionRemoveDuplicatesOption")?.double { removesDuplicates = value != 0 }
    }

    /// The descriptors of its fonts.
    var descriptors: [NSObject] {
        var found = queries?.flatMap(Descriptors.matches) ?? FontCatalog.entries.filter { FontCatalog.isEnabled($0.name) }.map { Descriptors.named($0.name) }
        if let exclusions, !exclusions.isEmpty {
            let left = Set(exclusions.flatMap(Descriptors.matches).compactMap(Descriptors.name))
            found.removeAll { Descriptors.name($0).map(left.contains) ?? false }
        }
        guard removesDuplicates else { return found }
        var seen: Set<String> = []
        return found.filter { Descriptors.name($0).map { seen.insert($0).inserted } ?? true }
    }
}

private func elements(_ array: ObjectRef?) -> [NSObject]? { array.map { Wrapped.Array($0).elements } }

/// An array (+1), or NULL for nothing.
private func array(_ objects: [NSObject]) -> ObjectRef? { objects.isEmpty ? nil : Wrapped.MutableArray.of(objects).objCOwnedReturnValue() }

@c(_CTFontCollectionGetTypeID) public func CTFontCollectionGetTypeID() -> UInt { CTFontCollection.typeID }

@c(_CTFontCollectionCreateFromAvailableFonts)
public func CTFontCollectionCreateFromAvailableFonts(_ options: ObjectRef?) -> ObjectRef? {
    let collection = CTFontCollection()
    collection.apply(options)
    return collection.objCOwnedReturnValue()
}

@c(_CTFontCollectionCreateWithFontDescriptors)
public func CTFontCollectionCreateWithFontDescriptors(_ descriptors: ObjectRef?, _ options: ObjectRef?) -> ObjectRef? {
    let collection = CTFontCollection()
    collection.queries = elements(descriptors) ?? []
    collection.apply(options)
    return collection.objCOwnedReturnValue()
}

/// A copy with more descriptors' fonts.
@c(_CTFontCollectionCreateCopyWithFontDescriptors)
public func CTFontCollectionCreateCopyWithFontDescriptors(_ original: ObjectRef?, _ descriptors: ObjectRef?, _ options: ObjectRef?) -> ObjectRef? {
    guard let copy = CTFontCollection.collection(original)?.duplicate() else { return nil }
    if let added = elements(descriptors), let queries = copy.queries { copy.queries = queries + added }
    copy.apply(options)
    return copy.objCOwnedReturnValue()
}

@c(_CTFontCollectionCreateMutableCopy)
public func CTFontCollectionCreateMutableCopy(_ original: ObjectRef?) -> ObjectRef? {
    CTFontCollection.collection(original)?.duplicate().objCOwnedReturnValue()
}

@c(_CTFontCollectionCopyQueryDescriptors)
public func CTFontCollectionCopyQueryDescriptors(_ collection: ObjectRef?) -> ObjectRef? { CTFontCollection.collection(collection)?.queries.flatMap(array) }

@c(_CTFontCollectionSetQueryDescriptors)
public func CTFontCollectionSetQueryDescriptors(_ collection: ObjectRef?, _ descriptors: ObjectRef?) {
    CTFontCollection.collection(collection)?.queries = elements(descriptors)
}

@c(_CTFontCollectionCopyExclusionDescriptors)
public func CTFontCollectionCopyExclusionDescriptors(_ collection: ObjectRef?) -> ObjectRef? {
    CTFontCollection.collection(collection)?.exclusions.flatMap(array)
}

@c(_CTFontCollectionSetExclusionDescriptors)
public func CTFontCollectionSetExclusionDescriptors(_ collection: ObjectRef?, _ descriptors: ObjectRef?) {
    CTFontCollection.collection(collection)?.exclusions = elements(descriptors)
}

// MARK: - Matching

@c(_CTFontCollectionCreateMatchingFontDescriptors)
public func CTFontCollectionCreateMatchingFontDescriptors(_ collection: ObjectRef?) -> ObjectRef? {
    (CTFontCollection.collection(collection)?.descriptors).flatMap(array)
}

@c(_CTFontCollectionCreateMatchingFontDescriptorsWithOptions)
public func CTFontCollectionCreateMatchingFontDescriptorsWithOptions(_ collection: ObjectRef?, _ options: ObjectRef?) -> ObjectRef? {
    guard let copy = CTFontCollection.collection(collection)?.duplicate() else { return nil }
    copy.apply(options)
    return array(copy.descriptors)
}

/// In the order a comparison gives, less -1, equal 0 or greater 1.
@c(_CTFontCollectionCreateMatchingFontDescriptorsSortedWithCallback)
public func CTFontCollectionCreateMatchingFontDescriptorsSortedWithCallback(
    _ collection: ObjectRef?, _ compare: (@convention(c) (ObjectRef?, ObjectRef?, ObjectRef?) -> Int)?, _ context: ObjectRef?
) -> ObjectRef? {
    guard let found = CTFontCollection.collection(collection)?.descriptors else { return nil }
    guard let compare else { return array(found) }
    return array(found.sorted { compare($0.objcObject, $1.objcObject, context) < 0 })
}

/// The collection's fonts of one family (+1); NULL when it has none.
@c(_CTFontCollectionCreateMatchingFontDescriptorsForFamily)
public func CTFontCollectionCreateMatchingFontDescriptorsForFamily(_ collection: ObjectRef?, _ family: ObjectRef?, _ options: ObjectRef?) -> ObjectRef? {
    guard let copy = CTFontCollection.collection(collection)?.duplicate(), let family else { return nil }
    copy.apply(options)
    let name = String(objCArgument: family).lowercased()
    return array(copy.descriptors.filter { Descriptors.attribute(FontKeys.family, $0)?.text.lowercased() == name })
}

/// CTFontCollectionCopyOptions: each value once 1, and sorted 2.
private func sorted(_ values: [NSObject], options: UInt32, by text: (NSObject) -> String) -> [NSObject] {
    var keyed = values.map { (text: text($0), value: $0) }
    if options & 1 != 0 {
        var seen: Set<String> = []
        keyed = keyed.filter { seen.insert($0.text).inserted }
    }
    if options & 2 != 0 { keyed.sort { FontRegistry.compare($0.text, $1.text) < 0 } }
    return keyed.map(\.value)
}

private func describe(_ value: NSObject) -> String { value.as(Wrapped.Text.self)?.text ?? value.double.map { String($0) } ?? "" }

/// The fonts' values of an attribute (+1); NULL is in their place where they have none.
@c(_CTFontCollectionCopyFontAttribute)
public func CTFontCollectionCopyFontAttribute(_ collection: ObjectRef?, _ attribute: ObjectRef?, _ options: UInt32) -> ObjectRef? {
    guard let found = CTFontCollection.collection(collection)?.descriptors, let attribute else { return nil }
    let key = String(objCArgument: attribute)
    let values = found.compactMap { Descriptors.attribute(key, $0) }
    return Wrapped.MutableArray.of(sorted(values, options: options, by: describe)).objCOwnedReturnValue()
}

/// A dictionary of each font's values of some attributes, in an array (+1).
@c(_CTFontCollectionCopyFontAttributes)
public func CTFontCollectionCopyFontAttributes(_ collection: ObjectRef?, _ attributes: ObjectRef?, _ options: UInt32) -> ObjectRef? {
    guard let found = CTFontCollection.collection(collection)?.descriptors, let attributes else { return nil }
    let keys = Wrapped.Set(attributes).allObjects().elements.map(\.text).sorted()
    let values = found.map { descriptor in
        Wrapped.MutableDictionary.of(keys.compactMap { key in Descriptors.attribute(key, descriptor).map { (key, $0) } })
    }
    let order = [FontKeys.family, FontKeys.style, FontKeys.name].filter(keys.contains) + keys
    return Wrapped.MutableArray.of(sorted(values, options: options) { value in
        order.compactMap { Wrapped.Dictionary(value.objcObject).object(forKey: $0).map(describe) }.joined(separator: "\u{1}")
    }).objCOwnedReturnValue()
}
