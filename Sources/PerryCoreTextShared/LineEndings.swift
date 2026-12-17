/// The characters that end a line of text, as AppKit's and UIKit's layout
/// has them: a line feed, a carriage return, both as one, a vertical tab, a
/// form feed, a next line, and Unicode's line and paragraph separators.
public enum LineEndings {
    public static func endsLine(_ unit: UInt16) -> Bool { (0x0A ... 0x0D).contains(unit) || unit == 0x85 || unit == 0x2028 || unit == 0x2029 }

    /// How long the line ending at an index is: 0 if there is none.
    public static func length(in units: [UInt16], at index: Int) -> Int {
        guard units.indices.contains(index), endsLine(units[index]) else { return 0 }
        return units[index] == 0x0D && index + 1 < units.count && units[index + 1] == 0x0A ? 2 : 1
    }

    /// Whether a paragraph ends before an index, which the other line
    /// endings don't do.
    public static func endsParagraph(in units: [UInt16], before index: Int) -> Bool {
        guard index > 0, index <= units.count else { return false }
        if units[index - 1] == 0x0D { return index == units.count || units[index] != 0x0A }
        return units[index - 1] == 0x0A || units[index - 1] == 0x2029
    }

    /// The text between line endings, empty lines too. (Swift's
    /// `split(separator: "\n")` finds no "\r\n", which is one Character.)
    public static func lines(of text: String) -> [String] {
        let units = Array(text.utf16)
        var lines: [String] = []
        var start = 0, index = 0
        while index < units.count {
            let length = length(in: units, at: index)
            if length > 0 {
                lines.append(String(decoding: units[start..<index], as: UTF16.self))
                start = index + length
            }
            index += max(length, 1)
        }
        lines.append(String(decoding: units[start...], as: UTF16.self))
        return lines
    }

    /// The same for the texts of runs, where a carriage return and the line
    /// feed after it can be in two: they still end one line.
    public static func lines(ofRuns texts: [String]) -> [[String]] {
        var afterReturn = false
        return texts.map { text in
            let units = text.utf16
            let isPair = afterReturn && units.first == 0x0A
            if let last = units.last { afterReturn = last == 0x0D }
            return lines(of: isPair ? String(text.unicodeScalars.dropFirst()) : text)
        }
    }
}
