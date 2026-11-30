import CPerryFoundation
import FoundationEssentials
import FoundationInternationalization
import PerryObjCInterop
import _FoundationICU

// What a date format pattern is made of, for the private functions SwiftUI's
// date text uses: the pattern's fields and literal text, the calendar units
// it shows, and its skeleton. Each answers as Darwin's does, including
// where Darwin's own reading is loose.

@ObjCConstants
enum DatePatternKeys {
    static let NSDateFormatterPatternCharacterKey = "kCFDateFormatterPatternCharacterKey"
    static let NSDateFormatterPatternLiteralKey = "kCFDateFormatterPatternLiteralKey"
    static let NSDateFormatterPatternStringKey = "kCFDateFormatterPatternStringKey"
    static let NSDateFormatterPatternRangeKey = "kCFDateFormatterPatternRangeKey"
}

enum DatePatterns {
    /// A field (a run of one ASCII letter) or literal text, with its range in
    /// the pattern's UTF-16 units. Quoted text is literal, without its quotes,
    /// and two quotes are one; literal text between fields is one component.
    struct Component {
        var literal: Bool
        var text: String
        var location: Int
        var length: Int
    }

    static func components(of pattern: String) -> [Component] {
        let units = Array(pattern.utf16)
        var components: [Component] = []
        var index = 0
        func isLetter(_ unit: UInt16) -> Bool { (0x41...0x5a).contains(unit) || (0x61...0x7a).contains(unit) }
        func appendLiteral(_ text: [UInt16], from start: Int) {
            if let last = components.last, last.literal, last.location + last.length == start {
                components[components.count - 1].text += String(decoding: text, as: UTF16.self)
                components[components.count - 1].length = index - last.location
            } else {
                components.append(Component(literal: true, text: String(decoding: text, as: UTF16.self),
                                            location: start, length: index - start))
            }
        }
        while index < units.count {
            let unit = units[index], start = index
            if isLetter(unit) {
                while index < units.count, units[index] == unit { index += 1 }
                components.append(Component(literal: false, text: String(decoding: units[start..<index], as: UTF16.self),
                                            location: start, length: index - start))
            } else if unit == 0x27 {
                var text: [UInt16] = []
                index += 1
                if index < units.count, units[index] == 0x27 {
                    // '' outside quotes: one quote.
                    text.append(0x27)
                    index += 1
                } else {
                    while index < units.count {
                        if units[index] == 0x27 {
                            if index + 1 < units.count, units[index + 1] == 0x27 {
                                text.append(0x27)
                                index += 2
                                continue
                            }
                            index += 1
                            break
                        }
                        text.append(units[index])
                        index += 1
                    }
                }
                appendLiteral(text, from: start)
            } else {
                while index < units.count, !isLetter(units[index]), units[index] != 0x27 { index += 1 }
                appendLiteral(Array(units[start..<index]), from: start)
            }
        }
        return components
    }

    /// The NSCalendarUnits whose fields the format has. Darwin's reads every
    /// character, quoted or not, and leaves out quarters, fractional seconds
    /// and the stand-alone and local weekdays.
    static func units(of format: String) -> UInt {
        var units: UInt = 0
        for character in format.unicodeScalars {
            switch character {
            case "G": units |= 1 << 1
            case "y", "u", "U", "r": units |= 1 << 2
            case "M", "L", "Q", "q": units |= 1 << 3
            case "d", "D": units |= 1 << 4
            case "h", "H", "k", "K": units |= 1 << 5
            case "m": units |= 1 << 6
            case "s": units |= 1 << 7
            case "E": units |= 1 << 9
            case "F": units |= 1 << 10
            case "W": units |= 1 << 12
            case "w": units |= 1 << 13
            case "Y": units |= 1 << 14
            case "z", "Z", "v", "V", "O", "X", "x": units |= 1 << 21
            default: break
            }
        }
        return units
    }

    /// The template's skeleton, as ICU's date-time pattern generator makes
    /// it: its fields, canonically ordered, without literal text. The same
    /// for every locale.
    static func skeleton(of template: String) -> String? {
        guard !template.isEmpty else { return nil }
        return ICU.withUChars(template) { chars, length in
            ICU.string { swift_udatpg_getSkeleton(nil, chars, length, $0, $1, $2) }
        }
    }
}

/// CFOptionFlags _CFCalendarGetUnitsFromDateFormat(CFStringRef format).
@c(__CFCalendarGetUnitsFromDateFormat)
public func _CFCalendarGetUnitsFromDateFormat(_ format: id?) -> UInt {
    Strings.value(of: format).map(DatePatterns.units) ?? 0
}

/// CFStringRef _CFDateFormatterCreateSkeletonFromTemplate(CFStringRef template,
/// CFLocaleRef, CFOptionFlags), +1; NULL for an empty template.
@c(__CFDateFormatterCreateSkeletonFromTemplate)
public func _CFDateFormatterCreateSkeletonFromTemplate(_ template: id?, _ locale: id?, _ options: UInt) -> id? {
    guard let template = Strings.value(of: template), let skeleton = DatePatterns.skeleton(of: template) else { return nil }
    return Strings.make(skeleton)
}

extension DatePatterns {
    /// +[NSDateFormatter _componentsFromFormatString:]'s array, +1: one
    /// dictionary per component, with its text, whether it is literal, and
    /// its range.
    static func componentsArray(_ format: String) -> id {
        let literalKey = Strings.make(DatePatternKeys.NSDateFormatterPatternLiteralKey)
        let stringKey = Strings.make(DatePatternKeys.NSDateFormatterPatternStringKey)
        let rangeKey = Strings.make(DatePatternKeys.NSDateFormatterPatternRangeKey)
        defer { [literalKey, stringKey, rangeKey].forEach { ObjC.release($0) } }
        let dictionaries = components(of: format).map { component -> id in
            var range = NSRange(location: UInt(component.location), length: UInt(component.length))
            let text = Strings.make(component.text)
            let literal = Numbers.make(nil, .bool(component.literal))!
            let value = Values.make(UnsafeMutableRawPointer(Values.valueClass), bytes: &range, type: NSRange.objCTypeEncoding)!
            defer { [text, value].forEach { ObjC.release($0) } }
            return Dictionaries.make([(literalKey, literal), (rangeKey, value), (stringKey, text)])
        }
        defer { dictionaries.forEach { ObjC.release($0) } }
        return Arrays.make(dictionaries)
    }
}
