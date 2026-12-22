import AppKit
import Foundation

// The font manager and fonts made from descriptors. Values marked QUIRK were
// read from the system's AppKit (macOS 27.0.1) through its public API.

final class FontChangeTarget: NSObject {
    var converted: [String] = []
    var actions: [UInt] = []
    @objc func changeFont(_ sender: Any?) {
        guard let manager = sender as? NSFontManager else { return }
        for size: CGFloat in [12, 7] {
            let font = manager.convert(NSFont(name: "Helvetica", size: size)!)
            converted.append("\(font.fontName) \(font.pointSize)")
        }
        actions.append(manager.currentFontAction.rawValue)
    }
}

private func menuItem(tag: Int) -> NSMenuItem {
    let item = NSMenuItem()
    item.tag = tag
    return item
}

func runFontManagerTests() {
    _ = NSApplication.shared
    let manager = NSFontManager.shared
    check(manager === NSFontManager.shared, "one shared manager")
    check(manager.isEnabled && manager.action == NSSelectorFromString("changeFont:") && manager.selectedFont == nil && !manager.isMultiple, "QUIRK: the manager's defaults")
    check(manager.fontPanel(false) == nil && manager.fontMenu(false) == nil && manager.currentFontAction == .noFontChangeAction, "QUIRK: no panel, no menu, no action")
    check(Array(manager.collectionNames.prefix(4)) as? [String] == ["com.apple.AllFonts", "com.apple.UserFonts", "com.apple.Favorites", "com.apple.Recents"], "QUIRK: the standard collections")

    let helvetica = NSFont(name: "Helvetica", size: 12)!
    let system = NSFont.systemFont(ofSize: 13)
    let menlo = NSFont(name: "Menlo-Regular", size: 11)!
    // Traits and weights
    check(manager.traits(of: helvetica).rawValue == 0 && manager.weight(of: helvetica) == 5, "QUIRK: Helvetica is regular")
    check(manager.traits(of: menlo).rawValue == 1024 && manager.traits(of: NSFont(name: "Menlo-Bold", size: 11)!).rawValue == 1026, "QUIRK: Menlo is fixed pitch")
    check(manager.traits(of: NSFont.boldSystemFont(ofSize: 13)).rawValue == 2 && manager.weight(of: NSFont.boldSystemFont(ofSize: 13)) == 9, "QUIRK: the bold system font")
    check(manager.weight(of: NSFont.systemFont(ofSize: 13, weight: .light)) == 3 && manager.weight(of: NSFont.systemFont(ofSize: 13, weight: .black)) == 11, "QUIRK: system weights")
    check(manager.weight(of: NSFont.systemFont(ofSize: 13, weight: .medium)) == 6 && manager.weight(of: NSFont.systemFont(ofSize: 13, weight: .semibold)) == 8, "QUIRK: medium and semibold")
    // Adding and removing traits
    let bold = manager.convert(helvetica, toHaveTrait: .boldFontMask)
    check(bold.fontName == "Helvetica-Bold" && bold.pointSize == 12 && bold.displayName == "Helvetica Bold", "QUIRK: bold Helvetica")
    check(manager.convert(helvetica, toHaveTrait: .italicFontMask).fontName == "Helvetica-Oblique", "QUIRK: italic Helvetica is the oblique")
    check(manager.convert(helvetica, toHaveTrait: [.boldFontMask, .italicFontMask]).fontName == "Helvetica-BoldOblique", "bold and italic")
    check(manager.convert(menlo, toHaveTrait: [.boldFontMask, .italicFontMask]).fontName == "Menlo-BoldItalic", "Menlo bold italic")
    check(manager.convert(helvetica, toHaveTrait: .condensedFontMask).fontName == "Helvetica", "a trait the family lacks changes nothing")
    check(manager.convert(bold, toHaveTrait: .unboldFontMask).fontName == "Helvetica" && manager.convert(bold, toNotHaveTrait: .boldFontMask).fontName == "Helvetica", "unbold")
    check(manager.convert(NSFont(name: "Helvetica-BoldOblique", size: 12)!, toNotHaveTrait: .italicFontMask).fontName == "Helvetica-Bold", "unitalic keeps bold")
    check(manager.convert(NSFont(name: "Helvetica-Light", size: 12)!, toHaveTrait: .boldFontMask).fontName == "Helvetica-Bold", "QUIRK: light becomes bold")
    check(manager.convert(system, toHaveTrait: .boldFontMask).fontName == ".AppleSystemUIFontBold", "the system font's bold face")
    check(manager.convert(system, toHaveTrait: .italicFontMask).italicAngle == 12.5, "QUIRK: the system italic leans forward by 12.5 degrees")
    check(manager.convert(NSFont.monospacedSystemFont(ofSize: 13, weight: .regular), toHaveTrait: .boldFontMask).fontName == ".AppleSystemUIFontMonospaced-Semibold", "QUIRK: bold fixed-width system is semibold")
    check(NSFont(name: "Helvetica-Oblique", size: 12)?.italicAngle == -12 && NSFont(name: "Menlo-Italic", size: 11)?.italicAngle == -11, "QUIRK: the slants of the oblique faces")
    // Weights
    check(manager.convertWeight(true, of: helvetica).fontName == "Helvetica-Bold" && manager.convertWeight(false, of: helvetica).fontName == "Helvetica", "QUIRK: regular steps up to bold and not down")
    check(manager.convertWeight(false, of: bold).fontName == "Helvetica-Light", "QUIRK: bold steps down past regular to light")
    check(manager.convertWeight(true, of: system).fontName == ".AppleSystemUIFontMedium" && manager.convertWeight(false, of: NSFont.systemFont(ofSize: 13, weight: .medium)).fontName == ".AppleSystemUIFontLight", "QUIRK: system weights step past regular")
    check(manager.convertWeight(true, of: NSFont(name: "Helvetica-Oblique", size: 12)!).fontName == "Helvetica-Bold", "QUIRK: stepping gives the upright face")
    check(manager.convertWeight(true, of: NSFont.systemFont(ofSize: 13, weight: .black)).fontName == ".AppleSystemUIFontBlack", "the heaviest stays")
    // Families
    check(manager.font(withFamily: "Helvetica", traits: [], weight: 5, size: 14)?.fontName == "Helvetica", "regular by family")
    check(manager.font(withFamily: "helvetica", traits: .boldFontMask, weight: 3, size: 14)?.fontName == "Helvetica-Bold", "QUIRK: the bold trait wins over the weight, and the family is found in any case")
    check(manager.font(withFamily: "Helvetica", traits: [], weight: 4, size: 14)?.fontName == "Helvetica" && manager.font(withFamily: "Helvetica", traits: [], weight: 7, size: 14)?.fontName == "Helvetica", "QUIRK: ties go to regular")
    check(manager.font(withFamily: "Helvetica", traits: [], weight: 8, size: 14)?.fontName == "Helvetica-Bold" && manager.font(withFamily: "Helvetica", traits: [], weight: 1, size: 14)?.fontName == "Helvetica-Light", "QUIRK: the nearest weight")
    check(manager.font(withFamily: "Helvetica", traits: .italicFontMask, weight: 3, size: 14)?.fontName == "Helvetica-LightOblique", "italic light")
    check(manager.font(withFamily: "Menlo", traits: [], weight: 3, size: 14)?.fontName == "Menlo-Regular", "QUIRK: Menlo has no light face")
    check(manager.font(withFamily: "Nope", traits: [], weight: 5, size: 14) == nil, "an unknown family gives nil")
    check(manager.font(withFamily: "Helvetica", traits: [], weight: 5, size: 14)?.pointSize == 14, "the size")
    let members = manager.availableMembers(ofFontFamily: "Helvetica")
    check(members?.count == 6 && members?[0][0] as? String == "Helvetica" && members?[1][1] as? String == "Oblique" && members?[4][2] as? Int == 9 && members?[5][3] as? UInt == 3, "QUIRK: Helvetica's members")
    check(manager.availableMembers(ofFontFamily: "Menlo")?.map { $0[0] as? String } == ["Menlo-Regular", "Menlo-Italic", "Menlo-Bold", "Menlo-BoldItalic"], "QUIRK: Menlo's members")
    check(manager.availableMembers(ofFontFamily: "Nope") == nil, "no members of an unknown family")
    check(manager.availableFontFamilies.contains("Helvetica") && manager.availableFonts.contains("Helvetica-Bold"), "the lists")
    check(manager.localizedName(forFamily: "Helvetica", face: "Bold") == "Bold" && manager.localizedName(forFamily: "Helvetica", face: nil) == "Helvetica", "QUIRK: the face is the name")
    check(manager.fontNamed("Helvetica-Bold", hasTraits: .boldFontMask) && !manager.fontNamed("Helvetica", hasTraits: .boldFontMask) && !manager.fontNamed("Nope", hasTraits: []), "fontNamed:hasTraits:")
    check(manager.fontNamed("Menlo-Regular", hasTraits: .fixedPitchFontMask), "Menlo is fixed pitch by name")
    check(manager.availableFontNames(with: .boldFontMask)?.contains("Menlo-BoldItalic") == true, "names by traits")
    check(manager.convert(helvetica, toSize: 20).pointSize == 20 && manager.convert(helvetica, toFamily: "Menlo").fontName == "Menlo-Regular", "size and family")
    check(manager.convert(bold, toFamily: "Menlo").fontName == "Menlo-Bold" && manager.convert(helvetica, toFamily: "Nope").fontName == "Helvetica", "QUIRK: the family keeps bold, and an unknown one changes nothing")
    check(manager.convert(helvetica, toFace: "Menlo-Bold")?.fontName == "Menlo-Bold" && manager.convert(helvetica, toFace: "Nope")?.fontName == "Helvetica", "QUIRK: a face by name, or the font itself")
    check(manager.convertFontTraits(.boldFontMask) == .boldFontMask && manager.convert(system) === system, "no action, no change")
    // The selection
    manager.setSelectedFont(helvetica, isMultiple: true)
    check(manager.selectedFont == helvetica && manager.isMultiple, "the selected font")
    manager.setSelectedFont(system, isMultiple: false)
    // Actions
    let target = FontChangeTarget()
    manager.target = target
    manager.addFontTrait(menuItem(tag: 2))
    check(target.converted == ["Helvetica-Bold 12.0", "Helvetica-Bold 7.0"] && target.actions == [2] && manager.currentFontAction == .noFontChangeAction, "QUIRK: adding a trait sends the action with the change under way, which then ends")
    target.converted = []
    manager.removeFontTrait(menuItem(tag: 2))
    check(target.actions.last == 7 && target.converted == ["Helvetica 12.0", "Helvetica 7.0"], "removing a trait")
    target.converted = []
    manager.modifyFont(menuItem(tag: 3))
    check(target.converted == ["Helvetica 13.0", "Helvetica 8.0"], "QUIRK: size up is one point")
    target.converted = []
    manager.modifyFont(menuItem(tag: 4))
    check(target.converted == ["Helvetica 11.0", "Helvetica 6.0"], "QUIRK: size down is one point")
    target.converted = []
    manager.modifyFont(menuItem(tag: 5))
    check(target.converted == ["Helvetica-Bold 12.0", "Helvetica-Bold 7.0"], "heavier")
    manager.isEnabled = false
    check(manager.sendAction(), "QUIRK: a disabled manager still sends")
    manager.isEnabled = true
    manager.target = nil
    check(!manager.sendAction(), "QUIRK: nothing takes the action without a target or responder")
    // Collections and attributes
    check(manager.addCollection("Mine", options: []) && (manager.collectionNames as? [String])?.contains("Mine") == true && manager.fontDescriptors(inCollection: "Mine") == nil, "QUIRK: an added collection is listed and empty")
    check(manager.removeCollection("Mine") && !manager.removeCollection("Nope"), "removing collections")
    check((manager.convertAttributes(["NSColor": NSColor.blue])["NSColor"] as? NSColor) == NSColor.blue, "QUIRK: attributes come back unchanged")
    check(manager.availableFontNames(matching: NSFontDescriptor(fontAttributes: [NSFontDescriptor.AttributeName("NSFontFamilyAttribute"): "Menlo"])) as? [String] == ["Menlo-Regular", "Menlo-Italic", "Menlo-Bold", "Menlo-BoldItalic"], "QUIRK: names by descriptor")

    // Descriptors
    let described = helvetica.fontDescriptor
    check(described === helvetica.fontDescriptor && described.fontAttributes.count == 2, "QUIRK: one descriptor, with two attributes")
    check(described.fontAttributes[NSFontDescriptor.AttributeName("NSFontNameAttribute")] as? String == "Helvetica" && described.pointSize == 12, "QUIRK: a named font's descriptor")
    check(system.fontDescriptor.fontAttributes[NSFontDescriptor.AttributeName("NSCTFontUIUsageAttribute")] as? String == "CTFontRegularUsage", "QUIRK: the system font is described by its use")
    check(NSFont.boldSystemFont(ofSize: 11).fontDescriptor.fontAttributes[NSFontDescriptor.AttributeName("NSCTFontUIUsageAttribute")] as? String == "CTFontBoldUsage", "QUIRK: and the bold one")
    let named = NSFontDescriptor(name: "Helvetica", size: 20)
    check(NSFont(descriptor: named, size: 0)?.pointSize == 20 && NSFont(descriptor: named, size: 10)?.pointSize == 10, "QUIRK: the descriptor's size unless one is given")
    check(NSFont(descriptor: NSFontDescriptor(name: "Helvetica", size: 0), size: 0)?.pointSize == 12, "QUIRK: twelve points with no size")
    check(NSFont(descriptor: NSFontDescriptor(fontAttributes: [:]), size: 12)?.fontName == "Helvetica", "QUIRK: an empty descriptor is Helvetica")
    check(NSFont(descriptor: NSFontDescriptor(name: "Nope", size: 12), size: 12) == nil, "QUIRK: an unknown name gives nil")
    let family: [NSFontDescriptor.AttributeName: Any] = [NSFontDescriptor.AttributeName("NSFontFamilyAttribute"): "Helvetica"]
    check(NSFont(descriptor: NSFontDescriptor(fontAttributes: family), size: 12)?.fontName == "Helvetica", "a family")
    var withFace = family
    withFace[NSFontDescriptor.AttributeName("NSFontFaceAttribute")] = "Bold"
    check(NSFont(descriptor: NSFontDescriptor(fontAttributes: withFace), size: 12)?.fontName == "Helvetica-Bold", "QUIRK: a family and face")
    var withTraits: [NSFontDescriptor.AttributeName: Any] = [NSFontDescriptor.AttributeName("NSFontFamilyAttribute"): "Menlo"]
    withTraits[NSFontDescriptor.AttributeName("NSCTFontTraitsAttribute")] = ["NSCTFontSymbolicTrait": NSNumber(value: 3)]
    check(NSFont(descriptor: NSFontDescriptor(fontAttributes: withTraits), size: 12)?.fontName == "Menlo-BoldItalic", "QUIRK: a family with bold and italic traits")
    check(NSFont(descriptor: system.fontDescriptor, size: 20)?.fontName == ".AppleSystemUIFont" && NSFont(descriptor: system.fontDescriptor, size: 20)?.pointSize == 20, "a system font by its use")
}
