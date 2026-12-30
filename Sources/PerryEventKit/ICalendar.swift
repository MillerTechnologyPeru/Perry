import FoundationEssentials
import FoundationInternationalization
import Glibc

// An explicit, read-only snapshot. Do not search the user's calendar directories.
// Import standalone events. Date-only and floating values use the local
// calendar. Named zones must resolve in the system time zone database.
struct ICalendar: Sendable {
    struct Event: Sendable {
        let id: String
        let title: String
        let location: String?
        let notes: String?
        let start: Double
        let end: Double
        let allDay: Bool
    }

    let events: [Event]

    static func load() -> ICalendar? {
        guard let path = getenv("PERRY_EVENTKIT_ICS"), path.pointee == 0x2f else { return nil }
        let file = open(path, O_RDONLY | O_CLOEXEC | O_NONBLOCK)
        guard file >= 0 else { return nil }
        defer { close(file) }
        var info = stat()
        guard fstat(file, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_size > 0, info.st_size <= 4 * 1024 * 1024 else { return nil }
        let size = Int(info.st_size)
        var bytes = [UInt8](repeating: 0, count: size)
        guard bytes.withUnsafeMutableBytes({ buffer in
            var offset = 0
            while offset < size {
                let n = read(file, buffer.baseAddress!.advanced(by: offset), size - offset)
                if n < 0 && errno == EINTR { continue }
                guard n > 0 else { return false }
                offset += n
            }
            return true
        }) else { return nil }
        return ICalendar(bytes)
    }

    init?(_ bytes: [UInt8]) {
        // Unfold before decoding, since a fold may split a UTF-8 scalar.
        var lines: [[UInt8]] = []
        for var line in bytes.split(separator: 10, maxSplits: 100_000) {
            if line.last == 13 { line = line.dropLast() }
            if line.isEmpty { continue }
            guard !line.contains(10), !line.contains(0) else { return nil }
            if line.first == 32 || line.first == 9 {
                guard !lines.isEmpty else { return nil }
                lines[lines.count - 1].append(contentsOf: line.dropFirst())
            } else {
                lines.append(Array(line))
            }
        }
        var stack: [String] = []
        var fields: [String: String] = [:]
        var records: [Event] = []
        var complete = false
        for bytes in lines {
            guard !complete, let line = String(validating: bytes, as: UTF8.self),
                  let colon = line.firstIndex(of: ":") else { return nil }
            let property = line[..<colon]
            let key = property.uppercased()
            let value = String(line[line.index(after: colon)...])
            switch key {
            case "BEGIN":
                let component = value.uppercased()
                if stack.isEmpty && component != "VCALENDAR" { return nil }
                stack.append(component)
                if stack == ["VCALENDAR", "VEVENT"] { fields.removeAll() }
            case "END":
                guard stack.last == value.uppercased() else { return nil }
                if stack == ["VCALENDAR", "VEVENT"], let event = Self.event(fields) {
                    records.append(event)
                }
                stack.removeLast()
                complete = stack.isEmpty
            default:
                guard !stack.isEmpty else { return nil }
                if stack == ["VCALENDAR", "VEVENT"] {
                    let name = String(key.prefix { $0 != ";" })
                    if name == "DTSTART" || name == "DTEND" {
                        // Preserve the case of TZID values.
                        fields[name] = line
                    } else {
                        fields[name] = value
                    }
                }
            }
        }
        guard complete else { return nil }
        events = records.sorted { $0.start < $1.start }
    }

    private static func event(_ fields: [String: String]) -> Event? {
        guard fields["EXDATE"] == nil, fields["RRULE"] == nil, fields["RECURRENCE-ID"] == nil, fields["RDATE"] == nil,
              fields["STATUS"]?.uppercased() != "CANCELLED",
              let id = fields["UID"], !id.isEmpty,
              let start = timestamp(fields["DTSTART"]) else { return nil }
        let end: Date
        if let rawEnd = fields["DTEND"] {
            guard fields["DURATION"] == nil, let parsed = timestamp(rawEnd),
                  parsed.allDay == start.allDay else { return nil }
            end = parsed.date
        } else if let duration = fields["DURATION"] {
            guard let date = adding(duration, to: start) else { return nil }
            end = date
        } else {
            // RFC 5545 gives a DATE without DTEND or DURATION one calendar day.
            guard start.allDay,
                  let next = start.calendar.date(byAdding: .day, value: 1, to: start.date)
            else { return nil }
            end = next
        }
        guard end > start.date else { return nil }
        return Event(id: id, title: text(fields["SUMMARY"] ?? ""),
                     location: fields["LOCATION"].map(text), notes: fields["DESCRIPTION"].map(text),
                     start: start.date.timeIntervalSince1970, end: end.timeIntervalSince1970, allDay: start.allDay)
    }

    private static func text(_ value: String) -> String {
        var result = ""
        var iterator = value.makeIterator()
        while let ch = iterator.next() {
            if ch == "\\", let next = iterator.next() {
                result.append(next == "n" || next == "N" ? "\n" : next)
            } else {
                result.append(ch)
            }
        }
        return result
    }

    private typealias Timestamp = (date: Date, allDay: Bool, calendar: Calendar)

    // RFC 5545 durations use calendar weeks/days followed by elapsed
    // hours, minutes and seconds. P1D can therefore differ from PT24H.
    private static func adding(_ duration: String, to start: Timestamp) -> Date? {
        var input = duration[...]
        if input.first == "+" { input.removeFirst() }
        guard input.popFirst() == "P" else { return nil }
        func quantity(_ unit: Character) -> Int? {
            let digits = input.prefix { $0.isASCII && $0.isNumber }
            guard !digits.isEmpty, digits.count <= 9, input[digits.endIndex...].first == unit,
                  let value = Int(digits) else { return nil }
            input = input[digits.endIndex...].dropFirst()
            return value
        }

        let days: Int
        var seconds = 0
        if let weeks = quantity("W") {
            days = weeks * 7
        } else {
            days = quantity("D") ?? 0
            if input.first == "T" {
                guard !start.allDay else { return nil }
                input.removeFirst()
                let hours = quantity("H")
                let minutes = quantity("M")
                let remainder = minutes != nil || hours == nil ? quantity("S") : nil
                guard hours != nil || minutes != nil || remainder != nil else { return nil }
                seconds = (hours ?? 0) * 3600 + (minutes ?? 0) * 60 + (remainder ?? 0)
            }
        }
        // Bound calendar arithmetic to the span of four-digit years.
        guard input.isEmpty, days > 0 || seconds > 0, days <= 3_652_059,
              let date = start.calendar.date(byAdding: .day, value: days, to: start.date) else { return nil }
        let end = date.addingTimeInterval(Double(seconds))
        return start.calendar.component(.year, from: end) <= 9999 ? end : nil
    }

    private static func timestamp(_ property: String?) -> Timestamp? {
        guard let property, let colon = property.firstIndex(of: ":") else { return nil }
        let value = property[property.index(after: colon)...]
        var allDay = false
        var zone: TimeZone?
        for parameter in property[..<colon].split(separator: ";").dropFirst() {
            let parts = parameter.split(separator: "=", maxSplits: 1)
            guard parts.count == 2 else { return nil }
            var argument = parts[1]
            if argument.count >= 2, argument.first == "\"", argument.last == "\"" {
                argument = argument.dropFirst().dropLast()
            }
            switch parts[0].uppercased() {
            case "VALUE":
                switch argument.uppercased() {
                case "DATE": allDay = true
                case "DATE-TIME": allDay = false
                default: return nil
                }
            case "TZID":
                guard zone == nil, let named = TimeZone(identifier: String(argument)) else { return nil }
                zone = named
            default: break
            }
        }
        let utc = value.last == "Z"
        guard zone == nil || (!utc && !allDay),
              value.utf8.count == (allDay ? 8 : utc ? 16 : 15) else { return nil }
        let bytes = Array(value.utf8)
        guard allDay || bytes[8] == 84 else { return nil }
        func number(_ range: Range<Int>) -> Int {
            bytes[range].reduce(0) { $0 < 0 || !(48...57).contains($1) ? -1 : 10 * $0 + Int($1 - 48) }
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc ? .gmt : zone ?? .current
        var components = DateComponents(year: number(0..<4), month: number(4..<6), day: number(6..<8))
        if !allDay {
            components.hour = number(9..<11)
            components.minute = number(11..<13)
            components.second = number(13..<15)
        }
        guard components.isValidDate(in: calendar), let date = calendar.date(from: components) else { return nil }
        return (date, allDay, calendar)
    }
}
