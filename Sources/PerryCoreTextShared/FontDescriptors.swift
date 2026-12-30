import CPerryGeometry
import PerryObjCInterop

// Core Text's font descriptors: attributes a font has or is to have. What
// one is made of is each provider's (UIFontDescriptor in iOS apps); what it
// names, matches and copies are here.

enum Descriptors {
    private static var host: any CoreTextHost { CoreTextEngine.host }

    static func named(_ name: String, size: Double = 0) -> NSObject {
        let attributes = Wrapped.MutableDictionary.of([(FontKeys.name, .string(name))])
        if size > 0 { attributes.set(.number(size), forKey: FontKeys.size) }
        return host.descriptor(attributes: attributes)
    }

    /// The descriptor of a face of a file, which may not be registered.
    static func ofFile(_ face: NSObject) -> NSObject? {
        let face = Wrapped.Dictionary(face.objcObject)
        guard let name = face.object(forKey: "PostScriptName")?.text else { return nil }
        let attributes = Wrapped.MutableDictionary.of([(FontKeys.name, .string(name))])
        if let drawingName = face.object(forKey: "DrawingName")?.text, drawingName != name || !FontCatalog.has(name) {
            attributes.set(.string(drawingName), forKey: FontKeys.drawingName)
        }
        return host.descriptor(attributes: attributes)
    }

    /// kCTFontMatrixAttribute's data.
    static func data(_ matrix: CGAffineTransform) -> NSObject {
        var matrix = matrix
        return Wrapped.Data.make(bytes: &matrix, length: UInt(MemoryLayout<CGAffineTransform>.size))
    }

    /// A descriptor's own attributes, to change.
    static func attributes(_ descriptor: ObjectRef?) -> Wrapped.MutableDictionary? {
        guard let descriptor else { return nil }
        return host.attributes(descriptor: NSObject(descriptor)).map { Wrapped.MutableDictionary.of($0) }
    }

    static func name(_ descriptor: NSObject) -> String? {
        host.attributes(descriptor: descriptor).flatMap { Wrapped.Dictionary($0.objcObject).object(forKey: FontKeys.name)?.text }
    }

    /// What a font's descriptor has: its name and size, and what else it was
    /// made with.
    static func of(_ font: ProviderFont) -> NSObject {
        let attributes = Wrapped.MutableDictionary.of(host.attributes(font: font.object))
        let settings = font.settings
        if let tables = font.tables, tables.isVaried, font.isInstalled {
            let variation = Wrapped.MutableDictionary.empty()
            for (axis, value) in zip(tables.axes, tables.location) where value != axis.defaultValue {
                variation.set(.number(value), for: .number(Int(axis.tag)))
            }
            attributes.set(variation, forKey: FontKeys.variation)
        }
        if !settings.features.isEmpty { attributes.set(Wrapped.MutableArray.of(settings.features), forKey: FontKeys.featureSettings) }
        if let matrix = settings.matrix { attributes.set(data(matrix), forKey: FontKeys.matrix) }
        if let cascade = settings.cascade { attributes.set(cascade, forKey: FontKeys.cascadeList) }
        if let drawingName = settings.drawingName { attributes.set(.string(drawingName), forKey: FontKeys.drawingName) }
        return host.descriptor(attributes: attributes)
    }

    /// The font a descriptor names, if there is one to ask.
    private static func font(_ descriptor: NSObject) -> ProviderFont? {
        guard let attributes = host.attributes(descriptor: descriptor) else { return nil }
        let request = FontCatalog.Request(Wrapped.Dictionary(attributes.objcObject))
        guard request.name != nil || request.family != nil || request.style != nil else { return nil }
        return ProviderFont(Fonts.make(descriptor, size: 0))
    }

    /// An attribute a descriptor has, or the font of it.
    static func attribute(_ key: String, _ descriptor: NSObject) -> NSObject? {
        guard let attributes = host.attributes(descriptor: descriptor) else { return nil }
        if host.isSystem(descriptor: descriptor), let value = host.attribute(key, descriptor: descriptor) { return value }
        if let value = Wrapped.Dictionary(attributes.objcObject).object(forKey: key) { return value }
        // What only a font has, or only a descriptor that was given it.
        switch key {
        case FontKeys.size, FontKeys.matrix, FontKeys.orientation, FontKeys.cascadeList, FontKeys.featureSettings, FontKeys.drawingName: return nil
        default: return font(descriptor)?.attribute(key)
        }
    }

    // MARK: Matching

    /// The descriptors of the faces one asks for. Those found keep what the
    /// descriptor says of how its font is drawn.
    static func matches(_ descriptor: NSObject) -> [NSObject] {
        guard let attributes = host.attributes(descriptor: descriptor).map({ Wrapped.Dictionary($0.objcObject) }) else { return [] }
        if host.isSystem(descriptor: descriptor) || attributes.object(forKey: FontKeys.drawingName) != nil { return [descriptor] }
        let request = FontCatalog.Request(attributes)
        guard !request.isEmpty else { return [] }
        let found = FontCatalog.matches(request)
        if found.isEmpty, isStandIn(request) { return [descriptor] }
        return found.map { make($0, from: attributes) }
    }

    static func best(_ descriptor: NSObject, mandatory: Set<String>) -> NSObject? {
        guard let attributes = host.attributes(descriptor: descriptor).map({ Wrapped.Dictionary($0.objcObject) }) else { return nil }
        if host.isSystem(descriptor: descriptor) || attributes.object(forKey: FontKeys.drawingName) != nil { return descriptor }
        let request = FontCatalog.Request(attributes)
        if let entry = FontCatalog.best(request, mandatoryTraits: mandatory.contains(FontKeys.traits)) { return make(entry, from: attributes) }
        return isStandIn(request) ? descriptor : nil
    }

    /// Whether a request is for a font the system would have, which
    /// another's face is drawn for.
    private static func isStandIn(_ request: FontCatalog.Request) -> Bool {
        (request.name ?? request.family).map(host.standsIn) ?? false
    }

    private static func make(_ entry: FontCatalog.Entry, from attributes: Wrapped.Dictionary) -> NSObject {
        let made = Wrapped.MutableDictionary.of([(FontKeys.name, .string(entry.name))])
        for key in [FontKeys.size, FontKeys.variation, FontKeys.featureSettings, FontKeys.matrix, FontKeys.cascadeList] {
            if let value = attributes.object(forKey: key) { made.set(value, forKey: key) }
        }
        return host.descriptor(attributes: made)
    }

    /// A descriptor for another face of a family: what it was, under the
    /// face's name.
    static func replacing(_ descriptor: NSObject, name: String) -> NSObject {
        let attributes = Wrapped.MutableDictionary.of(host.attributes(descriptor: descriptor))
        [FontKeys.family, FontKeys.style, FontKeys.displayName, FontKeys.traits, FontKeys.variation, FontKeys.drawingName].forEach(attributes.remove)
        attributes.set(.string(name), forKey: FontKeys.name)
        return host.descriptor(attributes: attributes)
    }

    static func withTraits(_ descriptor: NSObject, value: UInt32, mask: UInt32) -> NSObject {
        let system = host.isSystem(descriptor: descriptor)
        if !system, let font = font(descriptor), font.isInstalled {
            let symbolic = font.traits.symbolic & ~mask | value & mask
            if symbolic == font.traits.symbolic { return descriptor }
            if let name = Fonts.face(of: font.family, like: font.traits, symbolic: symbolic) {
                return name == font.name ? descriptor : replacing(descriptor, name: name)
            }
        }
        // A font drawn in another's face, or the system's: the traits are
        // the descriptor's to say.
        let attributes = Wrapped.MutableDictionary.of(host.attributes(descriptor: descriptor))
        let traits = Wrapped.MutableDictionary.of(attributes.object(forKey: FontKeys.traits))
        let own = traits.object(forKey: "NSCTFontSymbolicTrait")?.double
            ?? font(descriptor).map { Double($0.traits.symbolic & ~FontTraits.uiOptimized) } ?? 0
        let symbolic = UInt32(truncatingIfNeeded: Int64(own)) & ~mask | value & mask
        traits.set(.number(Int(symbolic)), forKey: "NSCTFontSymbolicTrait")
        if mask & FontTraits.bold != 0, symbolic & FontTraits.bold == 0, let weight = traits.object(forKey: "NSCTFontWeightTrait")?.double,
           weight >= FontTraits.boldWeight {
            traits.set(.number(0.0), forKey: "NSCTFontWeightTrait")
        }
        attributes.set(traits, forKey: FontKeys.traits)
        return host.descriptor(attributes: attributes)
    }

    static func withFamily(_ descriptor: NSObject, _ family: String) -> NSObject? {
        let traits = font(descriptor)?.traits ?? FontTraits()
        if let name = Fonts.face(of: family, like: traits) { return replacing(descriptor, name: name) }
        guard host.standsIn(for: family) else { return nil }
        let attributes = Wrapped.MutableDictionary.of(host.attributes(descriptor: descriptor))
        [FontKeys.name, FontKeys.style, FontKeys.displayName, FontKeys.variation, FontKeys.drawingName].forEach(attributes.remove)
        attributes.set(.string(family), forKey: FontKeys.family)
        return host.descriptor(attributes: attributes)
    }
}

/// A block a C function was given.
enum Block {
    /// Its invoke function, after its isa, flags and reserved words.
    static func invoke<T>(_ block: ObjectRef, as type: T.Type) -> T? {
        block.load(fromByteOffset: MemoryLayout<UnsafeRawPointer>.size + 8, as: UnsafeRawPointer?.self).map { unsafeBitCast($0, to: T.self) }
    }
}

// MARK: - Descriptors

@c(_CTFontCopyFontDescriptor)
public func CTFontCopyFontDescriptor(_ font: ObjectRef?) -> ObjectRef? { ProviderFont(font).flatMap { Descriptors.of($0).objCOwnedReturnValue() } }

@c(_CTFontDescriptorCreateWithAttributes)
public func CTFontDescriptorCreateWithAttributes(_ attributes: ObjectRef?) -> ObjectRef? {
    // A CF dictionary with null callbacks compares keys by address and does not retain values.
    // Snapshot the attributes while the caller still owns them, using string equality for later lookups.
    let snapshot = Wrapped.MutableDictionary.empty()
    if let attributes {
        let source = Wrapped.Dictionary(attributes)
        for key in source.allKeys().elements {
            if let value = source.object(for: key) { snapshot.set(value, for: key) }
        }
    }
    return CoreTextEngine.host.descriptor(attributes: snapshot).objCOwnedReturnValue()
}

@DarwinC("_CTFontDescriptorCreateWithNameAndSize")
public func CTFontDescriptorCreateWithNameAndSize(_ name: ObjectRef?, _ size: CGFloat) -> ObjectRef? {
    let attributes = Wrapped.MutableDictionary.of([(FontKeys.size, .number(Double(size)))])
    if let name { attributes.set(NSObject(name), forKey: FontKeys.name) }
    return CoreTextEngine.host.descriptor(attributes: attributes).objCOwnedReturnValue()
}

/// The descriptor's attribute (+1), or, as on Darwin, that of the font it
/// names.
@c(_CTFontDescriptorCopyAttribute)
public func CTFontDescriptorCopyAttribute(_ descriptor: ObjectRef?, _ attribute: ObjectRef?) -> ObjectRef? {
    guard let descriptor, let attribute else { return nil }
    return Descriptors.attribute(String(objCArgument: attribute), NSObject(descriptor))?.objCOwnedReturnValue()
}

/// The attribute (+1) in the first of the user's languages the font has it
/// in, and which that is.
@c(_CTFontDescriptorCopyLocalizedAttribute)
public func CTFontDescriptorCopyLocalizedAttribute(_ descriptor: ObjectRef?, _ attribute: ObjectRef?, _ language: UnsafeMutablePointer<ObjectRef?>?) -> ObjectRef? {
    language?.pointee = nil
    guard let descriptor, let attribute else { return nil }
    let names = [FontKeys.family: "CTFontFamilyName", FontKeys.style: "CTFontSubFamilyName", FontKeys.displayName: "CTFontFullName"]
    let object = NSObject(descriptor)
    if let key = names[String(objCArgument: attribute)], let font = ProviderFont(Fonts.make(object, size: 0)), font.isInstalled {
        return CTFontCopyLocalizedName(font.object.objcObject, key.objCArgument(), language)
    }
    guard let value = Descriptors.attribute(String(objCArgument: attribute), object) else { return nil }
    if names[String(objCArgument: attribute)] != nil { language?.pointee = "en".objCOwnedReturnValue() }
    return value.objCOwnedReturnValue()
}

/// The attributes the descriptor was made with, +1.
@c(_CTFontDescriptorCopyAttributes)
public func CTFontDescriptorCopyAttributes(_ descriptor: ObjectRef?) -> ObjectRef? {
    descriptor.flatMap { CoreTextEngine.host.allAttributes(descriptor: NSObject($0))?.objCOwnedReturnValue() }
}

@c(_CTFontDescriptorIsSystemUIFont)
public func CTFontDescriptorIsSystemUIFont(_ descriptor: ObjectRef?) -> Bool {
    descriptor.map { CoreTextEngine.host.isSystem(descriptor: NSObject($0)) } ?? false
}

/// A copy with some attributes over its own.
@c(_CTFontDescriptorCreateCopyWithAttributes)
public func CTFontDescriptorCreateCopyWithAttributes(_ descriptor: ObjectRef?, _ attributes: ObjectRef?) -> ObjectRef? {
    let merged = Descriptors.attributes(descriptor) ?? Wrapped.MutableDictionary.empty()
    if let attributes {
        let added = Wrapped.MutableDictionary.of(NSObject(attributes))
        // The system font's traits are each its own: a weight leaves a design.
        if let descriptor, CoreTextEngine.host.isSystem(descriptor: NSObject(descriptor)), let own = merged.object(forKey: FontKeys.traits),
           let new = added.object(forKey: FontKeys.traits) {
            let traits = Wrapped.MutableDictionary.of(own)
            traits.addEntries(from: new)
            added.set(traits, forKey: FontKeys.traits)
        }
        // Another font isn't found by the one's made-up name.
        if added.object(forKey: FontKeys.name) != nil || added.object(forKey: FontKeys.family) != nil { merged.remove(FontKeys.drawingName) }
        merged.addEntries(from: added)
    }
    return CoreTextEngine.host.descriptor(attributes: merged).objCOwnedReturnValue()
}

/// A copy with a feature set, by its type and selector.
@c(_CTFontDescriptorCreateCopyWithFeature)
public func CTFontDescriptorCreateCopyWithFeature(_ descriptor: ObjectRef?, _ type: ObjectRef?, _ selector: ObjectRef?) -> ObjectRef? {
    guard let attributes = Descriptors.attributes(descriptor), let type, let selector else { return nil }
    let settings = attributes.object(forKey: FontKeys.featureSettings).map { Wrapped.Array($0.objcObject).elements } ?? []
    let setting = Wrapped.MutableDictionary.of([("CTFeatureTypeIdentifier", NSObject(type)), ("CTFeatureSelectorIdentifier", NSObject(selector))])
    attributes.set(Wrapped.MutableArray.of(settings + [setting]), forKey: FontKeys.featureSettings)
    return CoreTextEngine.host.descriptor(attributes: attributes).objCOwnedReturnValue()
}

/// A copy elsewhere on one of a variable font's axes.
@DarwinC("_CTFontDescriptorCreateCopyWithVariation")
public func CTFontDescriptorCreateCopyWithVariation(_ descriptor: ObjectRef?, _ identifier: ObjectRef?, _ value: CGFloat) -> ObjectRef? {
    guard let attributes = Descriptors.attributes(descriptor) else { return nil }
    if let identifier {
        let variation = Wrapped.MutableDictionary.of(attributes.object(forKey: FontKeys.variation))
        variation.set(.number(Double(value)), for: NSObject(identifier))
        attributes.set(variation, forKey: FontKeys.variation)
    }
    return CoreTextEngine.host.descriptor(attributes: attributes).objCOwnedReturnValue()
}

/// A descriptor of the face of the family nearest to some symbolic traits.
@c(_CTFontDescriptorCreateCopyWithSymbolicTraits)
public func CTFontDescriptorCreateCopyWithSymbolicTraits(_ descriptor: ObjectRef?, _ value: UInt32, _ mask: UInt32) -> ObjectRef? {
    descriptor.flatMap { Descriptors.withTraits(NSObject($0), value: value, mask: mask).objCOwnedReturnValue() }
}

/// A descriptor of the face of another family nearest to this one's; NULL
/// without the family.
@c(_CTFontDescriptorCreateCopyWithFamily)
public func CTFontDescriptorCreateCopyWithFamily(_ descriptor: ObjectRef?, _ family: ObjectRef?) -> ObjectRef? {
    guard let descriptor, let family else { return nil }
    return Descriptors.withFamily(NSObject(descriptor), String(objCArgument: family))?.objCOwnedReturnValue()
}

// MARK: - Matching

private func strings(_ set: ObjectRef?) -> Set<String> { set.map { Set(Wrapped.Set($0).allObjects().elements.map(\.text)) } ?? [] }

/// The descriptors (+1) of the faces a descriptor matches; NULL for none.
@c(_CTFontDescriptorCreateMatchingFontDescriptors)
public func CTFontDescriptorCreateMatchingFontDescriptors(_ descriptor: ObjectRef?, _ mandatory: ObjectRef?) -> ObjectRef? {
    let found = descriptor.map { Descriptors.matches(NSObject($0)) } ?? []
    return found.isEmpty ? nil : Wrapped.MutableArray.of(found).objCOwnedReturnValue()
}

/// The descriptor (+1) of the face that is best; NULL for none.
@c(_CTFontDescriptorCreateMatchingFontDescriptor)
public func CTFontDescriptorCreateMatchingFontDescriptor(_ descriptor: ObjectRef?, _ mandatory: ObjectRef?) -> ObjectRef? {
    descriptor.flatMap { Descriptors.best(NSObject($0), mandatory: strings(mandatory))?.objCOwnedReturnValue() }
}

/// Matches descriptors, telling a block how far it is. There are no fonts to
/// download: it begins, matches each there is a font for, and finishes,
/// before this returns.
@c(_CTFontDescriptorMatchFontDescriptorsWithProgressHandler)
public func CTFontDescriptorMatchFontDescriptorsWithProgressHandler(_ descriptors: ObjectRef?, _ mandatory: ObjectRef?, _ handler: ObjectRef?) -> Bool {
    typealias Handler = @convention(c) (ObjectRef, UInt32, ObjectRef?) -> Bool
    guard let descriptors, let handler, let invoke = Block.invoke(handler, as: Handler.self) else { return false }
    let wanted = strings(mandatory)
    guard invoke(handler, 0, Wrapped.MutableDictionary.empty().objcObject) else { return true }
    var found: [NSObject] = []
    for descriptor in Wrapped.Array(descriptors).elements {
        guard let match = Descriptors.best(descriptor, mandatory: wanted) else { continue }
        found.append(match)
        let parameters = Wrapped.MutableDictionary.of([("CTFontDescriptorMatchingSourceDescriptor", descriptor),
                                                       ("CTFontDescriptorMatchingResult", Wrapped.MutableArray.of([match]))])
        // kCTFontDescriptorMatchingDidMatch.
        guard invoke(handler, 7, parameters.objcObject) else { return true }
    }
    let parameters = Wrapped.MutableDictionary.of([("CTFontDescriptorMatchingResult", Wrapped.MutableArray.of(found)),
                                                   ("CTFontDescriptorMatchingTotalAssetSize", .number(0))])
    _ = invoke(handler, 1, parameters.objcObject)
    return true
}
