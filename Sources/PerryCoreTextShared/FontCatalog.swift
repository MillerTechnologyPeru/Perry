import PerryObjCInterop

// The fonts there are, FontConfig's and those an app registers, which
// CoreGraphics lists, and which of them a descriptor asks for.

enum FontCatalog {
    struct Entry {
        var name: String
        var family: String
        var style: String
        var fullName: String
        var path: String
        var traits: FontTraits
        /// Whether it is a variable font at one of its named places.
        var isInstance: Bool
    }

    private static let lock = Lock()
    nonisolated(unsafe) private static var listed: (generation: Int, entries: [Entry], byName: [String: Int])?

    /// Names EnableFontDescriptors has turned off, which nothing matches.
    nonisolated(unsafe) private static var disabled: Set<String> = []

    static func setEnabled(_ name: String, _ isEnabled: Bool) {
        lock.withLock {
            if isEnabled { disabled.remove(name) } else { disabled.insert(name) }
        }
    }
    static func isEnabled(_ name: String) -> Bool { lock.withLock { !disabled.contains(name) } }

    private static func list() -> (generation: Int, entries: [Entry], byName: [String: Int]) {
        lock.withLock {
            let generation = Graphics.fontGeneration?() ?? 0
            if let listed, listed.generation == generation { return listed }
            var entries: [Entry] = [], byName: [String: Int] = [:]
            for entry in Graphics.copyFonts?().map({ Wrapped.Array(objCOwned: $0).elements }) ?? [] {
                guard let entry = self.entry(entry), byName[entry.name.lowercased()] == nil else { continue }
                byName[entry.name.lowercased()] = entries.count
                entries.append(entry)
            }
            for (index, entry) in entries.enumerated() {
                for name in [entry.fullName, entry.family + " " + entry.style].map({ $0.lowercased() }) where byName[name] == nil { byName[name] = index }
            }
            let made = (generation, entries, byName)
            listed = made
            return made
        }
    }

    /// One of the faces CoreGraphics lists.
    static func entry(_ face: NSObject) -> Entry? {
        let face = Wrapped.Dictionary(face.objcObject)
        guard let name = face.object(forKey: "PostScriptName")?.text, let family = face.object(forKey: "Family")?.text,
              let path = face.object(forKey: "File")?.text else { return nil }
        func number(_ key: String) -> Double { face.object(forKey: key)?.double ?? 0 }
        let style = face.object(forKey: "Style")?.text ?? "Regular"
        // FontConfig's weights, and OS/2's classes of them.
        let weights: [(Double, Double)] = [(0, 100), (40, 200), (50, 300), (80, 400), (100, 500), (180, 600), (200, 700), (205, 800), (210, 900), (215, 1000)]
        var weightClass = 1000.0
        for (low, high) in zip(weights, weights.dropFirst()) where number("Weight") <= high.0 {
            weightClass = low.1 + (high.1 - low.1) * max(number("Weight") - low.0, 0) / (high.0 - low.0)
            break
        }
        var traits = FontTraits(weight: FontTables.weight(class: weightClass),
                                width: (FontTables.width(class: FontTables.widthClass(percent: number("Width"))) * 10).rounded() / 10,
                                slant: number("Slant") > 0 ? FontTraits.italicSlant : 0)
        if traits.slant > 0 { traits.symbolic |= FontTraits.italic }
        if traits.weight >= FontTraits.boldWeight { traits.symbolic |= FontTraits.bold }
        if traits.width >= 0.2 { traits.symbolic |= FontTraits.expanded }
        if traits.width <= -0.2 { traits.symbolic |= FontTraits.condensed }
        if number("Spacing") >= 90 { traits.symbolic |= FontTraits.monoSpace }
        return Entry(name: name, family: family, style: style, fullName: face.object(forKey: "FullName")?.text ?? family + " " + style, path: path,
                     traits: traits, isInstance: number("Instance") != 0)
    }

    /// Every face, one for each PostScript name.
    static var entries: [Entry] { list().entries }

    /// The face of a PostScript or full name.
    static func entry(named name: String) -> Entry? {
        let list = list()
        return list.byName[name.lowercased()].map { list.entries[$0] }
    }

    /// Whether there is a font of exactly this name, a variable one
    /// anywhere on its axes too, and not only one in its place.
    static func has(_ name: String) -> Bool {
        if entry(named: name) != nil { return true }
        guard name.contains("_") || name.contains("@") else { return false }
        let string = name.objCOwnedReturnValue()
        defer { ObjCRuntime.release(string) }
        return Graphics.hasFont?(string) ?? false
    }

    // MARK: Matching

    /// What a descriptor asks of a font.
    struct Request {
        var name: String?
        var family: String?
        var style: String?
        var traits: FontTraits?
        var hasSymbolicTraits = false

        init(name: String? = nil, family: String? = nil, style: String? = nil, traits: FontTraits? = nil) {
            (self.name, self.family, self.style, self.traits) = (name, family, style, traits)
            hasSymbolicTraits = traits != nil
        }

        init(_ attributes: Wrapped.Dictionary) {
            name = attributes.object(forKey: FontKeys.name)?.text
            family = attributes.object(forKey: FontKeys.family)?.text
            style = attributes.object(forKey: FontKeys.style)?.text
            if let fullName = attributes.object(forKey: FontKeys.displayName)?.text, name == nil { name = fullName }
            guard let own = attributes.object(forKey: FontKeys.traits) else { return }
            let values = Wrapped.Dictionary(own.objcObject)
            func number(_ key: String) -> Double? { values.object(forKey: key)?.double }
            guard let symbolic = number("NSCTFontSymbolicTrait") ?? number("NSCTFontWeightTrait") ?? number("NSCTFontProportionTrait")
                ?? number("NSCTFontSlantTrait") else { return }
            hasSymbolicTraits = number("NSCTFontSymbolicTrait") != nil
            var traits = FontTraits(weight: number("NSCTFontWeightTrait") ?? 0, width: number("NSCTFontProportionTrait") ?? 0,
                                    slant: number("NSCTFontSlantTrait") ?? 0)
            if hasSymbolicTraits {
                traits.symbolic = UInt32(truncatingIfNeeded: Int64(symbolic))
                if traits.weight == 0, traits.symbolic & FontTraits.bold != 0 { traits.weight = 0.4 }
                if traits.width == 0 { traits.width = traits.symbolic & FontTraits.condensed != 0 ? -0.2 : traits.symbolic & FontTraits.expanded != 0 ? 0.2 : 0 }
                if traits.slant == 0, traits.symbolic & FontTraits.italic != 0 { traits.slant = FontTraits.italicSlant }
            } else {
                if traits.weight >= FontTraits.boldWeight { traits.symbolic |= FontTraits.bold }
                if traits.slant > 0 { traits.symbolic |= FontTraits.italic }
            }
            self.traits = traits
        }

        var isEmpty: Bool { name == nil && family == nil && style == nil && traits == nil }
    }

    /// The faces a request names; its traits among them too. Bold and italic
    /// are as it says either way, the others only where it asks for them.
    static func matches(_ request: Request, ignoringTraits: Bool = false) -> [Entry] {
        let name = request.name?.lowercased(), family = request.family?.lowercased(), style = request.style?.lowercased()
        if let name, !name.hasPrefix("."), !list().byName.keys.contains(name), has(request.name!) {
            // A variable font at a place of its own.
            return varied(request.name!).map { [$0] } ?? []
        }
        return entries.filter { entry in
            if let name, entry.name.lowercased() != name, entry.fullName.lowercased() != name { return false }
            if let family, entry.family.lowercased() != family { return false }
            if let style, entry.style.lowercased() != style { return false }
            if !ignoringTraits, let traits = request.traits {
                let either = FontTraits.bold | FontTraits.italic, wanted = FontTraits.condensed | FontTraits.expanded | FontTraits.monoSpace
                if entry.traits.symbolic & either != traits.symbolic & either { return false }
                if entry.traits.symbolic & traits.symbolic & wanted != traits.symbolic & wanted { return false }
            }
            return isEnabled(entry.name)
        }
    }

    /// The entry of the font a varied name is a place of, by that name.
    private static func varied(_ name: String) -> Entry? {
        for index in name.indices.reversed() where name[index] == "_" {
            guard var entry = entry(named: String(name[..<index])) else { continue }
            entry.name = name
            return entry
        }
        return nil
    }

    /// The face most like some traits: first as wide, then as slanted, then
    /// as heavy; a font of its own before a place on another's axes.
    static func best(_ entries: [Entry], like traits: FontTraits) -> Entry? {
        func distance(_ entry: Entry) -> Double {
            let mono = (entry.traits.symbolic ^ traits.symbolic) & FontTraits.monoSpace != 0
            return abs(entry.traits.width - traits.width) * 40 + ((entry.traits.slant > 0) != (traits.slant > 0) ? 3 : 0)
                + abs(entry.traits.weight - traits.weight) * 2 + (mono ? 0.5 : 0) + (entry.isInstance ? 0.01 : 0)
        }
        return entries.enumerated().min { (distance($0.element), $0.offset) < (distance($1.element), $1.offset) }?.element
    }

    /// The face a request is best answered with. Traits no face has are let
    /// go when they needn't be had.
    static func best(_ request: Request, mandatoryTraits: Bool = false) -> Entry? {
        guard !request.isEmpty else { return nil }
        let found = matches(request)
        return best(found.isEmpty && !mandatoryTraits ? matches(request, ignoringTraits: true) : found, like: request.traits ?? FontTraits())
    }
}

/// The attributes of descriptors.
public enum FontKeys {
    public static let name = "NSFontNameAttribute", displayName = "NSFontVisibleNameAttribute", family = "NSFontFamilyAttribute"
    public static let style = "NSFontFaceAttribute", traits = "NSCTFontTraitsAttribute", size = "NSFontSizeAttribute"
    public static let variation = "NSCTFontVariationAttribute", variationAxes = "NSCTFontVariationAxesAttribute"
    public static let matrix = "NSCTFontMatrixAttribute", cascadeList = "NSCTFontCascadeListAttribute"
    public static let characterSet = "NSCTFontCharacterSetAttribute", languages = "NSCTFontLanguagesAttribute"
    public static let features = "NSCTFontFeaturesAttribute", featureSettings = "NSCTFontFeatureSettingsAttribute"
    public static let orientation = "NSCTFontOrientationAttribute", format = "NSCTFontFormatAttribute"
    public static let scope = "NSCTFontRegistrationScopeAttribute", priority = "NSCTFontPriorityAttribute"
    public static let enabled = "NSCTFontEnabledAttribute", url = "NSCTFontFileURLAttribute"
    public static let macintoshEncodings = "NSCTFontMacintoshEncodingsAttribute", downloadable = "NSCTFontDownloadableAttribute"
    /// The name CoreGraphics finds a face by that isn't registered, when
    /// another font has its name. Perry's own.
    public static let drawingName = "PerryFontDrawingNameAttribute"
}
