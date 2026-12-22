import AppKit
import Foundation

// Font descriptors. Values marked QUIRK were read from the system's AppKit
// (macOS 27.0.1) through its public API.

/// -fontDescriptorWithSymbolicTraits: through the runtime, which can show the
/// nil the system answers where the header promises a descriptor.
func traitsDescriptor(_ descriptor: NSFontDescriptor, _ traits: NSFontDescriptor.SymbolicTraits) -> NSFontDescriptor? {
    typealias Lookup = @convention(c) (NSFontDescriptor, Selector, UInt32) -> NSFontDescriptor?
    let selector = NSSelectorFromString("fontDescriptorWithSymbolicTraits:")
    return unsafeBitCast(descriptor.method(for: selector), to: Lookup.self)(descriptor, selector, traits.rawValue)
}

func runFontDescriptorTests() {
    let name = NSFontDescriptor.AttributeName.name
    let bold = NSFontDescriptor(name: "Helvetica-Bold", size: 14)
    check(bold.postscriptName == "Helvetica-Bold" && bold.pointSize == 14, "name and size")
    check(bold.fontAttributes.count == 2 && bold.object(forKey: .size) as? Double == 14, "attributes hold a name and a size")
    check(bold.symbolicTraits.contains(.bold) && !bold.symbolicTraits.contains(.italic), "a bold face is bold")
    check(bold.symbolicTraits.rawValue == 2147483650, "QUIRK: the family class (sans serif) is in the top bits")
    check(bold.object(forKey: .family) as? String == "Helvetica", "the family comes from the font")
    check(bold.matrix == nil && !bold.requiresFontAssetRequest, "no matrix, no asset request")

    // The empty descriptor names the default font.
    let empty = NSFontDescriptor(fontAttributes: [:])
    check(empty.postscriptName == "Helvetica" && empty.pointSize == 0 && empty.requiresFontAssetRequest, "QUIRK: an empty descriptor is Helvetica")
    check(empty.object(forKey: .size) == nil && empty.object(forKey: .face) as? String == "Regular", "an empty descriptor has no size and the Regular face")
    check(traitsDescriptor(empty, .bold)?.postscriptName == "Helvetica-Bold", "bold of the default font")

    // Changed copies
    check(bold.withSize(20).pointSize == 20 && bold.withSize(20).postscriptName == "Helvetica-Bold", "another size keeps the name")
    check(traitsDescriptor(bold, .italic)?.postscriptName == "Helvetica-Oblique" && traitsDescriptor(bold, .italic)?.pointSize == 14, "italic replaces bold, and the size stays")
    check(traitsDescriptor(bold, [.bold, .italic])?.postscriptName == "Helvetica-BoldOblique", "bold italic")
    check(traitsDescriptor(NSFontDescriptor(name: "Zapfino", size: 10), .bold) == nil, "QUIRK: no bold Zapfino gives nil")
    check(traitsDescriptor(NSFontDescriptor(name: "Helvetica", size: 10), .condensed) == nil, "QUIRK: no condensed Helvetica gives nil")
    let courier = NSFontDescriptor(fontAttributes: [.family: "Courier"])
    check(courier.postscriptName == "Courier" && traitsDescriptor(courier, .bold)?.postscriptName == "Courier-Bold", "family Courier resolves")
    check(traitsDescriptor(courier, .bold)?.object(forKey: .family) as? String == "Courier", "the family stays")
    let styled = bold.withFamily("Times").withFace("Italic")
    check(styled.object(forKey: .family) as? String == "Times" && styled.object(forKey: .face) as? String == "Italic" && styled.pointSize == 14, "family and face")
    check(bold.addingAttributes([.size: 9]).pointSize == 9 && bold.pointSize == 14, "added attributes win, the original stays")
    let transform = AffineTransform(scaleByX: 2, byY: 3)
    check(bold.withMatrix(transform).matrix == transform, "matrix")
    check(NSFontDescriptor(name: "Menlo", matrix: transform).matrix == transform, "name and matrix")
    check(NSFontDescriptor(fontAttributes: [.name: "Menlo"]).postscriptName == "Menlo", "from attributes")

    // Traits of other faces
    check(NSFontDescriptor(name: "Menlo-Bold", size: 10).symbolicTraits.rawValue == 2147484674, "QUIRK: Menlo Bold is sans serif, fixed pitch and bold")
    check(NSFontDescriptor(name: "Times-Roman", size: 10).symbolicTraits.rawValue == 268435456, "QUIRK: Times Roman is an old-style serif")
    check(NSFontDescriptor(name: "NoSuchFont", size: 10).symbolicTraits.rawValue == 0, "an unknown font has no traits")
    check(NSFontDescriptor(name: "Helvetica-Oblique", size: 12).symbolicTraits.contains(.italic), "oblique is italic")

    // Matching
    check(NSFontDescriptor(name: "Helvetica", size: 12).matchingFontDescriptor(withMandatoryKeys: [name])?.postscriptName == "Helvetica", "matching by name")
    check(NSFontDescriptor(name: "NoSuchFont", size: 12).matchingFontDescriptor(withMandatoryKeys: [name]) == nil, "no match for an unknown name")
    let family = NSFontDescriptor(fontAttributes: [.family: "Helvetica"]).matchingFontDescriptors(withMandatoryKeys: [.family])
    check(family.count == 6 && family.allSatisfy { ($0.postscriptName ?? "").hasPrefix("Helvetica") && $0.fontAttributes.count == 1 }, "QUIRK: Helvetica has six faces, each described by its name")
    check(NSFontDescriptor(fontAttributes: [.family: "Helvetica", .face: "Bold"]).matchingFontDescriptor(withMandatoryKeys: nil)?.postscriptName == "Helvetica-Bold", "family and face")

    // Design
    let system = NSFontDescriptor(name: ".AppleSystemUIFont", size: 12).withDesign(.monospaced)
    check(system != nil && system?.postscriptName != ".AppleSystemUIFont" && system?.pointSize == 12, "the system font in a design")
    check((system?.object(forKey: .traits) as? [String: Any])?["NSCTFontUIFontDesignTrait"] as? String == NSFontDescriptor.SystemDesign.monospaced.rawValue, "the traits hold the design")
    check(NSFontDescriptor(name: "Helvetica-Bold", size: 14).withDesign(.monospaced) == nil, "QUIRK: another font has no design")

    // Identity, copying, coding
    check(NSFontDescriptor(name: "Helvetica", size: 12) == NSFontDescriptor(name: "Helvetica", size: 12), "equal attributes are equal")
    check(NSFontDescriptor(name: "Helvetica", size: 12) != NSFontDescriptor(name: "Helvetica", size: 13), "other sizes differ")
    check(NSFontDescriptor(name: "Helvetica", size: 12).hash == NSFontDescriptor(name: "Helvetica", size: 12).hash, "equal ones hash alike")
    check((bold.copy() as AnyObject) === bold, "a descriptor is its own copy")
    // The system's own class of the same name is loaded as well, so the archive is told which one to read.
    let archive = try? NSKeyedArchiver.archivedData(withRootObject: bold, requiringSecureCoding: true)
    var decoded: NSFontDescriptor?
    if let archive, let reader = try? NSKeyedUnarchiver(forReadingFrom: archive) {
        reader.requiresSecureCoding = true
        reader.setClass(NSFontDescriptor.self, forClassName: "NSFontDescriptor")
        decoded = reader.decodeObject(of: NSFontDescriptor.self, forKey: NSKeyedArchiveRootObjectKey)
    }
    check(decoded == bold && NSFontDescriptor.supportsSecureCoding, "secure coding round trip")
    let plain = NSFontDescriptor()
    check(plain.fontAttributes.isEmpty, "init has no attributes")
}
