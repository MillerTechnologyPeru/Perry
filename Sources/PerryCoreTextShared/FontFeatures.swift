import PerryObjCInterop
import SwiftText

// The typographic features Core Text tells of and sets: OpenType's, each
// under the type and selector Apple's older fonts gave the same feature.

enum FontFeatures {
    struct Selector {
        var identifier: Int?
        var name: String
        var tag: String?
        var value = 1
        var isDefault = false
    }

    struct FeatureType {
        var identifier: Int?
        var name: String
        var isExclusive = false
        var selectors: [Selector]
    }

    private static func type(_ identifier: Int, _ name: String, exclusive: (Int, String)? = nil, _ selectors: [(Int, String, String)],
                             on: Set<String> = []) -> FeatureType {
        var all = selectors.map { Selector(identifier: $0.0, name: $0.1, tag: $0.2, isDefault: on.contains($0.2)) }
        if let exclusive { all.append(Selector(identifier: exclusive.0, name: exclusive.1, tag: nil, isDefault: true)) }
        return FeatureType(identifier: identifier, name: name, isExclusive: exclusive != nil,
                           selectors: all.sorted { $0.identifier! < $1.identifier! })
    }

    /// Every type with a number, as Core Text lists them.
    private static let numbered: [FeatureType] = [
        FeatureType(identifier: 0, name: "All Typographic Features", selectors: [Selector(identifier: 0, name: "On", tag: nil, isDefault: true)]),
        type(1, "Ligatures", [(2, "Common Ligatures", "liga"), (4, "Rare Ligatures", "dlig"), (18, "Contextual Ligatures", "clig"),
                              (22, "Historical Ligatures", "hlig")], on: ["liga", "clig"]),
        type(3, "Letter Case", [(14, "Unicase", "unic")]),
        type(4, "Vertical Substitution Forms", [(0, "On", "vert")], on: ["vert"]),
        type(6, "Number Spacing", exclusive: (4, "Default"), [(0, "Monospaced Numbers", "tnum"), (1, "Proportional Numbers", "pnum")]),
        type(10, "Vertical Position", exclusive: (0, "Normal Vertical Position"),
             [(1, "Superiors/Superscripts", "sups"), (2, "Inferiors/Subscripts", "subs"), (3, "Ordinals", "ordn"), (4, "Scientific Inferiors", "sinf")]),
        type(11, "Contextual Fractional Forms", exclusive: (0, "No Fractional Forms"), [(1, "Vertical", "afrc"), (2, "Diagonal", "frac")]),
        type(14, "Typographic Extras", [(4, "Slashed Zero", "zero")]),
        type(15, "Mathematical Extras", [(10, "Mathematical Greek Letter Forms", "mgrk")]),
        type(17, "Alternates", exclusive: (0, "No Alternates"), [(1, "Alternate 1", "aalt")]),
        type(19, "Style Options", exclusive: (0, "No Style Options"), [(4, "Titling Capitals", "titl")]),
        type(20, "Character Shape", exclusive: (16, "Default"),
             [(0, "Traditional Forms", "trad"), (1, "Simplified Forms", "smpl"), (2, "JIS1978 Forms", "jp78"), (3, "JIS1983 Forms", "jp83"),
              (4, "JIS1990 Forms", "jp90"), (10, "Expert Forms", "expt"), (11, "JIS2004 Forms", "jp04"), (12, "Hojo Kanji Forms", "hojo"),
              (13, "NLC Kanji Forms", "nlck"), (14, "Traditional Name Forms", "tnam")]),
        type(21, "Number Case", exclusive: (2, "Default"), [(0, "Old-Style Figures", "onum"), (1, "Lining Figures", "lnum")]),
        type(22, "Text Spacing", exclusive: (7, "Default"),
             [(0, "Proportional Widths", "pkna"), (1, "Full Width", "fwid"), (2, "Half Width", "hwid"), (3, "Third Width", "twid"),
              (4, "Quarter Width", "qwid"), (5, "Alternate Proportional Widths", "palt"), (6, "Alternate Half Width", "halt"), (8, "No Kerning", "kern")]),
        type(23, "Transliteration", exclusive: (0, "None"), [(1, "Hanja to Hangul", "hngl")]),
        type(28, "Ruby Glyphs", [(2, "On", "ruby")]),
        type(32, "Italics", [(2, "On", "ital")]),
        type(33, "Case-Sensitive Layout", [(0, "Capital Forms", "case"), (2, "Capital Spacing", "cpsp")]),
        type(34, "Optimized Kana Alternates", [(0, "Horizontal Alternates", "hkna"), (2, "Vertical Alternates", "vkna")]),
        type(35, "Alternative Stylistic Sets", (1 ... 20).map { ($0 * 2, "Stylistic Set \($0)", ($0 < 10 ? "ss0" : "ss") + "\($0)") }),
        type(36, "Contextual Alternates", [(0, "Contextual Alternates", "calt"), (2, "Swash Alternates", "swsh"),
                                           (4, "Contextual Swash Alternates", "cswh")], on: ["calt"]),
        type(37, "Lower Case", exclusive: (0, "Default"), [(1, "Small Capitals", "smcp"), (2, "Petite Capitals", "pcap")]),
        type(38, "Upper Case", exclusive: (0, "Default"), [(1, "Small Capitals", "c2sc"), (2, "Petite Capitals", "c2pc")]),
        type(40, "Historical Forms", [(0, "On", "hist")]),
    ]

    /// Those that are told of by their tags alone.
    private static let tagged: [String: String] = [
        "cpct": "'cpct'", "dnom": "Denominators", "dtls": "'dtls'", "flac": "'flac'", "jalt": "Justification Alternates", "lfbd": "Left Bounds",
        "nalt": "Alternate Annotation Forms", "numr": "Numerators", "opbd": "'opbd'", "ornm": "Ornaments", "rand": "'rand'", "rtbd": "Right Bounds",
        "salt": "Stylistic Alternates", "ssty": "'ssty'", "stch": "'stch'",
    ]

    private static func taggedName(_ tag: String) -> String? {
        if let name = tagged[tag] { return name }
        return tag.hasPrefix("cv") ? Int(tag.dropFirst(2)).map { "Character Variant \($0)" } : nil
    }

    /// The types a face has features of.
    static func types(_ tables: FontTables?) -> [FeatureType] {
        let features = tables?.features ?? [:]
        var types: [FeatureType] = numbered.compactMap { type in
            var type = type
            type.selectors = type.selectors.compactMap { selector in
                guard let tag = selector.tag else { return selector }
                guard let own = features[tag] else { return nil }
                var selector = selector
                if let own { selector.name = own }
                return selector
            }
            return type.identifier == 0 || type.selectors.contains { $0.tag != nil } ? type : nil
        }
        for tag in features.keys.sorted() {
            guard let name = taggedName(tag) else { continue }
            types.append(FeatureType(identifier: nil, name: (features[tag] ?? nil) ?? name, isExclusive: true,
                                     selectors: [Selector(name: "Off", tag: tag, value: 0, isDefault: true), Selector(name: "On", tag: tag)]))
        }
        return types
    }

    /// CTFontCopyFeatures' dictionaries.
    static func dictionaries(_ tables: FontTables?) -> [NSObject] {
        types(tables).map { type in
            let selectors = type.selectors.map { selector in
                let dictionary = Wrapped.MutableDictionary.of([("CTFeatureSelectorName", .string(selector.name))])
                if let identifier = selector.identifier { dictionary.set(.number(identifier), forKey: "CTFeatureSelectorIdentifier") }
                if selector.isDefault { dictionary.set(.number(1), forKey: "CTFeatureSelectorDefault") }
                // Alternates have no one tag's value.
                if let tag = selector.tag, tag != "aalt" {
                    dictionary.set(.string(tag), forKey: "CTFeatureOpenTypeTag")
                    dictionary.set(.number(selector.value), forKey: "CTFeatureOpenTypeValue")
                }
                return dictionary
            }
            let dictionary = Wrapped.MutableDictionary.of([("CTFeatureTypeName", .string(type.name)), ("CTFeatureTypeSelectors", Wrapped.MutableArray.of(selectors))])
            if let identifier = type.identifier { dictionary.set(.number(identifier), forKey: "CTFeatureTypeIdentifier") }
            if type.isExclusive { dictionary.set(.number(1), forKey: "CTFeatureTypeExclusive") }
            return dictionary
        }
    }

    // MARK: Settings

    /// One of kCTFontFeatureSettingsAttribute's: by a type and selector, by
    /// an OpenType tag, or both; or a tag alone.
    private struct Setting {
        var type: Int?, selector: Int?, tag: String?, value: Int

        init?(_ object: NSObject) {
            guard let dictionary = object.as(Wrapped.Dictionary.self) else {
                // "-liga" turns nothing off in Core Text.
                let text = object.text
                guard text.utf8.count == 4, !text.hasPrefix("-") else { return nil }
                (tag, value) = (text, 1)
                return
            }
            func number(_ key: String) -> Int? { dictionary.object(forKey: key)?.double.map { Int($0) } }
            (type, selector) = (number("CTFeatureTypeIdentifier"), number("CTFeatureSelectorIdentifier"))
            (tag, value) = (dictionary.object(forKey: "CTFeatureOpenTypeTag")?.text, number("CTFeatureOpenTypeValue") ?? 1)
            if tag == nil, type == nil || selector == nil { return nil }
        }

        var dictionary: NSObject {
            let dictionary = Wrapped.MutableDictionary.empty()
            if let tag {
                dictionary.set(.string(tag), forKey: "CTFeatureOpenTypeTag")
                dictionary.set(.number(value), forKey: "CTFeatureOpenTypeValue")
            }
            if let type, let selector {
                dictionary.set(.number(type), forKey: "CTFeatureTypeIdentifier")
                dictionary.set(.number(selector), forKey: "CTFeatureSelectorIdentifier")
            }
            return dictionary
        }
    }

    /// What some settings come to in a face: those it has and that change
    /// something, the later before the earlier, in the order of their types.
    static func settings(_ objects: [NSObject], in tables: FontTables?) -> [NSObject] {
        let types = types(tables)
        var kept: [(key: String, order: Int, setting: Setting)] = []
        for var setting in objects.compactMap(Setting.init) {
            let type: FeatureType, selector: Selector, isOn: Bool
            if let tag = setting.tag {
                guard let found = types.first(where: { $0.selectors.contains { $0.tag == tag } }),
                      let on = found.selectors.first(where: { $0.tag == tag && $0.value != 0 }) else { continue }
                (type, selector, isOn) = (found, on, setting.value != 0)
                // "No Kerning" has the tag of what it turns off.
                if tag != "kern", let identifier = type.identifier, let on = selector.identifier {
                    (setting.type, setting.selector) = (identifier, isOn ? on : type.isExclusive ? nil : on + 1)
                }
            } else {
                // The selector after one that isn't exclusive turns it off.
                guard let found = types.first(where: { $0.identifier == setting.type }), let wanted = setting.selector else { continue }
                if let on = found.selectors.first(where: { $0.identifier == wanted }) {
                    (type, selector, isOn) = (found, on, true)
                } else if !found.isExclusive, let on = found.selectors.first(where: { $0.identifier == wanted - 1 }) {
                    (type, selector, isOn) = (found, on, false)
                } else {
                    continue
                }
            }
            let number = type.identifier.map(String.init) ?? ""
            let key = type.identifier != nil && type.isExclusive ? number : number + "/" + (selector.tag ?? "")
            kept.removeAll { $0.key == key }
            let isDefault = setting.tag == "kern" ? isOn : type.isExclusive && type.identifier != nil ? selector.isDefault || !isOn : selector.isDefault == isOn
            if type.identifier == nil ? isOn : !isDefault { kept.append((key, type.identifier ?? Int.max, setting)) }
        }
        return kept.enumerated().sorted { ($0.element.order, $0.offset) < ($1.element.order, $1.offset) }.map(\.element.setting.dictionary)
    }

    /// The features a font's settings have the shaper use.
    static func shaping(_ settings: [NSObject]) -> [FontFeature] {
        settings.compactMap(Setting.init).compactMap { setting in
            if let tag = setting.tag { return FontFeature(tag, setting.value) }
            guard let selectors = numbered.first(where: { $0.identifier == setting.type })?.selectors, let wanted = setting.selector else { return nil }
            if let tag = selectors.first(where: { $0.identifier == wanted })?.tag { return tag == "kern" ? FontFeature("kern", 0) : FontFeature(tag) }
            return selectors.first { $0.identifier == wanted - 1 }?.tag.map { FontFeature($0, 0) }
        }
    }
}

@c(_CTFontCopyFeatures)
public func CTFontCopyFeatures(_ font: ObjectRef?) -> ObjectRef? {
    ProviderFont(font).flatMap { Wrapped.MutableArray.of(FontFeatures.dictionaries($0.tables)).objCOwnedReturnValue() }
}

/// The settings that differ from the font's own (+1); NULL for none.
@c(_CTFontCopyFeatureSettings)
public func CTFontCopyFeatureSettings(_ font: ObjectRef?) -> ObjectRef? {
    guard let features = ProviderFont(font)?.settings.features, !features.isEmpty else { return nil }
    return Wrapped.MutableArray.of(features).objCOwnedReturnValue()
}
