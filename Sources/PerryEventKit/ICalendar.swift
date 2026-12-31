import FoundationEssentials
import FoundationInternationalization
import Glibc

// An explicit, read-only snapshot. Do not search the user's calendar directories.
// Date-only and floating values use the local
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
        let rule: Rule?
        var originalStart: Double?
    }

    private struct Series: Sendable {
        let id: String
        let fields: [String: String]
        let additions: Set<Date>
        let exclusions: [String]
    }

    let events: [Event]
    private let ongoing: [Series]

    func events(from lower: Double, to upper: Double) -> [Event] {
        guard lower.isFinite, upper.isFinite, lower < upper else { return [] }
        var result = events.filter { $0.start < upper && $0.end > lower }
        guard !ongoing.isEmpty else { return result }
        var budget = 8192
        let start = Date(timeIntervalSince1970: lower)
        let end = Date(timeIntervalSince1970: upper)
        let range = start..<end
        for series in ongoing {
            if budget == 0 { break }
            if let matches = Self.occurrences(series.fields, additions: series.additions, exclusions: series.exclusions,
                                               budget: &budget, range: range) {
                result.append(contentsOf: matches)
            }
        }
        return result.sorted { $0.start < $1.start }
    }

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
        var deferred: [Series] = []
        var inclusions: [String] = []
        var exclusions: [String] = []
        var masters: [Series] = []
        var exceptions: [String: [[String: String]]] = [:]
        // Bound work across the entire snapshot, including excluded dates.
        var budget = 8192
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
                if stack == ["VCALENDAR", "VEVENT"] {
                    fields.removeAll()
                    inclusions.removeAll()
                    exclusions.removeAll()
                }
            case "END":
                guard stack.last == value.uppercased() else { return nil }
                if stack == ["VCALENDAR", "VEVENT"] {
                    if let id = fields["UID"], !id.isEmpty {
                        if fields["RECURRENCE-ID"] != nil {
                            if !inclusions.isEmpty { fields["RDATE"] = "" }
                            exceptions[id, default: []].append(fields)
                        } else if inclusions.isEmpty {
                            masters.append(Series(id: id, fields: fields, additions: [], exclusions: exclusions))
                        } else if let start = Self.timestamp(fields["DTSTART"]),
                                  let dates = Self.dateList(inclusions, allDay: start.allDay), dates.count <= budget {
                            budget -= dates.count
                            masters.append(Series(id: id, fields: fields, additions: dates, exclusions: exclusions))
                        }
                    }
                }
                stack.removeLast()
                complete = stack.isEmpty
            default:
                guard !stack.isEmpty else { return nil }
                if stack == ["VCALENDAR", "VEVENT"] {
                    let name = String(key.prefix { $0 != ";" })
                    if name == "RDATE" {
                        inclusions.append(line)
                    } else if name == "EXDATE" {
                        exclusions.append(line)
                    } else if (name == "RRULE" || name == "RECURRENCE-ID"), fields[name] != nil {
                        fields[name] = ""
                    } else if name == "DTSTART" || name == "DTEND" || name == "RECURRENCE-ID" {
                        // Preserve the case of TZID values.
                        fields[name] = line
                    } else {
                        fields[name] = value
                    }
                }
            }
        }
        guard complete else { return nil }
        // A detached instance may precede its master. Exclude its original
        // slot before expansion and index its new time independently, so
        // moves across query boundaries work even for open-ended series.
        var seenMasters = Set<String>()
        let ambiguous = Set(masters.compactMap { master -> String? in
            guard exceptions[master.id] != nil else { return nil }
            return seenMasters.insert(master.id).inserted ? nil : master.id
        })
        for master in masters where !ambiguous.contains(master.id) {
            var skipped = master.exclusions
            var moved: [Event] = []
            if let changes = exceptions.removeValue(forKey: master.id) {
                guard master.fields["RRULE"] != nil || !master.additions.isEmpty, changes.count <= 512,
                      let start = Self.timestamp(master.fields["DTSTART"]),
                      let replacements = Self.detached(changes, allDay: start.allDay, skipped: &skipped)
                else { continue }
                moved = replacements
            }
            let expanded = Self.occurrences(master.fields, additions: master.additions,
                                            exclusions: skipped, budget: &budget) { series in
                guard deferred.count < 8192 else { return }
                deferred.append(series)
                records.append(contentsOf: moved)
            }
            if let expanded {
                records.append(contentsOf: expanded)
                records.append(contentsOf: moved)
            }
        }
        ongoing = deferred
        events = records.sorted { $0.start < $1.start }
    }

    private static func detached(_ changes: [[String: String]], allDay: Bool,
                                 skipped: inout [String]) -> [Event]? {
        var seen = Set<Date>()
        var moved: [Event] = []
        for fields in changes {
            // Ambiguous edits and RANGE=THISANDFUTURE cannot be applied
            // as single exceptions. Keep skipping those series.
            guard let property = fields["RECURRENCE-ID"],
                  !property.uppercased().contains(";RANGE="),
                  let original = timestamp(property), original.allDay == allDay,
                  seen.insert(original.date).inserted, fields["RRULE"] == nil, fields["RDATE"] == nil else { return nil }
            skipped.append(property)
            if fields["STATUS"]?.uppercased() == "CANCELLED" { continue }
            var budget = 1
            guard var event = occurrences(fields, exclusions: [], budget: &budget)?.first else { return nil }
            event.originalStart = original.date.timeIntervalSince1970
            moved.append(event)
        }
        return moved
    }

    struct Rule: Sendable, Codable {
        // EKRecurrenceFrequency raw values
        enum Frequency: Int, Sendable, Codable { case daily = 0, weekly, monthly, yearly }
        let frequency: Frequency
        let interval: Int
        let count: Int
        let until: Date?
        let weekdays: [Int]
        let weekStart: Int
        var monthDay: Int?
        var isOpen: Bool { count == 0 && until == nil }
    }

    // COUNT includes DTSTART and applies before EXDATE removes occurrences.
    private static func rule(_ value: String, start: Timestamp, utcLimit: Bool) -> Rule? {
        var parts: [String: String] = [:]
        for pair in value.uppercased().split(separator: ";", omittingEmptySubsequences: false) {
            let fields = pair.split(separator: "=", maxSplits: 1)
            guard fields.count == 2 else { return nil }
            let name = String(fields[0])
            guard ["FREQ", "COUNT", "UNTIL", "INTERVAL", "BYDAY", "BYMONTHDAY", "WKST"].contains(name), parts[name] == nil else { return nil }
            parts[name] = String(fields[1])
        }
        guard let interval = Int(parts["INTERVAL"] ?? "1"), (1...3_652_059).contains(interval) else { return nil }
        let frequency: Rule.Frequency
        switch parts["FREQ"] {
        case "DAILY": frequency = .daily
        case "WEEKLY": frequency = .weekly
        case "MONTHLY": frequency = .monthly
        case "YEARLY": frequency = .yearly
        default: return nil
        }
        // EventKit numbers Sunday as 1. RFC 5545 defaults to Monday.
        let names = ["SU", "MO", "TU", "WE", "TH", "FR", "SA"]
        guard let first = names.firstIndex(of: parts["WKST"] ?? "MO") else { return nil }
        var weekdays: [Int] = []
        if let list = parts["BYDAY"] {
            guard frequency == .weekly, list.utf8.count <= 20 else { return nil }
            for name in list.split(separator: ",", omittingEmptySubsequences: false) {
                guard let day = names.firstIndex(of: String(name)) else { return nil }
                if !weekdays.contains(day + 1) { weekdays.append(day + 1) }
            }
            // A start outside the recurrence pattern is undefined.
            guard weekdays.contains(start.calendar.component(.weekday, from: start.date)) else { return nil }
        }
        var monthDay: Int?
        if let raw = parts["BYMONTHDAY"] {
            // A single monthly position, counting backwards from the end
            // for negative values. DTSTART must match the first occurrence.
            guard frequency == .monthly, let day = Int(raw), day != 0, (-31...31).contains(day),
                  let days = start.calendar.range(of: .day, in: .month, for: start.date),
                  start.calendar.component(.day, from: start.date) == (day > 0 ? day : days.upperBound + day)
            else { return nil }
            monthDay = day
        }
        func makeRule(count: Int = 0, until: Date? = nil) -> Rule {
            Rule(frequency: frequency, interval: interval, count: count, until: until,
                 weekdays: weekdays, weekStart: first + 1, monthDay: monthDay)
        }
        if let raw = parts["UNTIL"] {
            // Zoned and UTC starts require a UTC limit. Floating date-times
            // and all-day events use the same local form as DTSTART.
            let header = start.allDay ? "UNTIL;VALUE=DATE:" : "UNTIL:"
            guard parts["COUNT"] == nil, raw.hasSuffix("Z") == utcLimit,
                  let end = timestamp(header + raw), end.date >= start.date else { return nil }
            return makeRule(until: end.date)
        }
        guard let raw = parts["COUNT"] else {
            return makeRule()
        }
        guard let count = Int(raw), (1...512).contains(count) else { return nil }
        return makeRule(count: count)
    }

    // Repeated properties and comma-separated values form a single date set.
    // Count inputs before deduplication to bound work even for repeated dates.
    private static func dateList(_ lines: [String], allDay: Bool) -> Set<Date>? {
        var dates = Set<Date>()
        var count = 0
        for line in lines {
            guard let colon = line.firstIndex(of: ":"), line[...colon].utf8.count <= 256 else { return nil }
            let header = String(line[...colon])
            let values = line[line.index(after: colon)...]
            for value in values.split(separator: ",", maxSplits: 512, omittingEmptySubsequences: false) {
                count += 1
                guard count <= 512, let stamp = timestamp(header + value), stamp.allDay == allDay else { return nil }
                dates.insert(stamp.date)
            }
        }
        return dates
    }

    private static func occurrences(_ fields: [String: String], additions: Set<Date> = [], exclusions: [String],
                                    budget: inout Int, range: Range<Date>? = nil,
                                    deferSeries: (Series) -> Void = { _ in }) -> [Event]? {
        guard fields["EXRULE"] == nil,
              fields["STATUS"]?.uppercased() != "CANCELLED",
              let id = fields["UID"], !id.isEmpty,
              let start = timestamp(fields["DTSTART"]) else { return nil }
        var recurrence: Rule?
        if let value = fields["RRULE"] {
            guard let property = fields["DTSTART"],
                  let parsed = rule(value, start: start, utcLimit: property.hasSuffix("Z") ||
                                    property.uppercased().contains(";TZID=")) else { return nil }
            // Only a store query supplies an upper bound for an ongoing series.
            if parsed.isOpen && range == nil {
                deferSeries(Series(id: id, fields: fields, additions: additions, exclusions: exclusions))
                return nil
            }
            recurrence = parsed
        } else if additions.isEmpty && !exclusions.isEmpty { return nil }

        guard let skipped = dateList(exclusions, allDay: start.allDay) else { return nil }
        let calendar = start.calendar
        let finish: (Date) -> Date?
        if let rawEnd = fields["DTEND"] {
            guard fields["DURATION"] == nil, let end = timestamp(rawEnd),
                  end.allDay == start.allDay, end.date > start.date else { return nil }
            // DTEND specifies the same exact duration for every occurrence.
            let seconds = end.date.timeIntervalSince(start.date)
            finish = { $0.addingTimeInterval(seconds) }
        } else if let duration = fields["DURATION"] {
            finish = { adding(duration, to: ($0, start.allDay, calendar)) }
        } else {
            guard start.allDay else { return nil }
            finish = { calendar.date(byAdding: .day, value: 1, to: $0) }
        }

        let title = text(fields["SUMMARY"] ?? "")
        let location = fields["LOCATION"].map(text)
        let notes = fields["DESCRIPTION"].map(text)
        // RDATE extends the set independently of the rule's COUNT and UNTIL.
        // An explicit date may even precede DTSTART in a deferred series.
        var intervals: [(Date, Date)] = []
        if range.map({ start.date < $0.upperBound }) ?? true {
            guard let generated = expand(start: start.date, calendar: calendar, rule: recurrence, skipped: skipped,
                                         budget: &budget, range: range, finish: finish) else { return nil }
            intervals = generated
        }
        if !additions.isEmpty {
            let existing = Set(intervals.map { $0.0 })
            for date in additions.sorted() where !skipped.contains(date) && !existing.contains(date) {
                guard let end = finish(date), end > date else { return nil }
                if let range {
                    if date >= range.upperBound || end <= range.lowerBound { continue }
                    guard budget > 0 else { break }
                    budget -= 1
                }
                intervals.append((date, end))
            }
        }
        return intervals.map { date, end in
            Event(id: id, title: title, location: location, notes: notes,
                  start: date.timeIntervalSince1970, end: end.timeIntervalSince1970,
                  allDay: start.allDay, rule: recurrence)
        }
    }

    // Imported and locally created events share the same occurrence dates,
    // including month-end skips and wall-clock behavior across DST changes.
    static func expand(start: Date, calendar: Calendar, rule recurrence: Rule?, skipped: Set<Date>,
                       budget: inout Int, range: Range<Date>?, finish: (Date) -> Date?) -> [(Date, Date)]? {
        var step = 0, count = 1
        var unit = Calendar.Component.day
        var offsets = [0]
        if let parsed = recurrence {
            step = parsed.interval
            switch parsed.frequency {
            case .daily: break
            case .weekly:
                step *= 7
                if !parsed.weekdays.isEmpty {
                    // Rotate the active week around DTSTART. Earlier weekdays
                    // belong to the next active week, even for INTERVAL > 1.
                    let weekday = calendar.component(.weekday, from: start)
                    let origin = (weekday - parsed.weekStart + 7) % 7
                    offsets = parsed.weekdays.map { day in
                        let delta = (day - parsed.weekStart + 7) % 7 - origin
                        return delta < 0 ? delta + step : delta
                    }.sorted()
                }
            case .monthly: unit = .month
            case .yearly:
                // Use the same month-end checks for February 29. Keep the
                // original interval in years for EKRecurrenceRule clients.
                unit = .month
                step *= 12
            }
            if range != nil {
                count = min(512, budget)
            } else if let until = parsed.until {
                // Count candidate periods, including the period containing UNTIL.
                // Comparing month starts avoids rounding down for a shorter month.
                guard let first = calendar.dateInterval(of: unit, for: start)?.start,
                      let last = calendar.dateInterval(of: unit, for: until)?.start,
                      let span = calendar.dateComponents([unit], from: first, to: last).value(for: unit)
                else { return nil }
                count = (span / step) * offsets.count + offsets.filter { $0 <= span % step }.count
            } else {
                count = parsed.count
            }
            if range == nil {
                guard count <= 512, count <= budget else { return nil }
                budget -= count
            }
        }
        var firstIndex = 0
        if let range {
            guard start < range.upperBound,
                  let initialEnd = finish(start), initialEnd > start else { return nil }
            // Seek from DTSTART, allowing for events already in progress and
            // changes to UTC offsets during calendar-day durations.
            let lookback = initialEnd.timeIntervalSince(start) + 2 * 86400
            let earliest = max(start, range.lowerBound.addingTimeInterval(-lookback))
            guard let span = calendar.dateComponents([unit], from: start, to: earliest).value(for: unit),
                  span >= 0, span <= 3_652_059 else { return nil }
            firstIndex = (span / step) * offsets.count
        }

        var result: [(Date, Date)] = []
        // A 12-month step from February 29 can skip seven years across
        // a non-leap century. Keep retries bounded even for invalid dates.
        let maxIndex = (unit == .month ? 8 : 2) * count
        let maxOffset = unit == .month ? 119_987 : 3_652_059
        var index = firstIndex, remaining = count
        while remaining > 0 {
            let date: Date
            var validDay = true
            if index == 0 {
                date = start
            } else {
                // Anchor each candidate to DTSTART. A nonexistent local time
                // during a clock change must not consume a COUNT slot.
                let offset = step * (index / offsets.count) + offsets[index % offsets.count]
                if range != nil && offset > maxOffset { break }
                guard index - firstIndex <= maxIndex, offset <= maxOffset,
                      let next = calendar.date(byAdding: unit, value: offset, to: start),
                      calendar.component(.year, from: next) <= 9999 else { return nil }
                if let day = recurrence?.monthDay, day < 0 {
                    guard let days = calendar.range(of: .day, in: .month, for: next) else { return nil }
                    let target = days.upperBound + day
                    validDay = days.contains(target)
                    // Retain an in-month candidate for range and budget checks
                    // even when this month is too short for the requested day.
                    // The original day number can land in a DST gap in the
                    // new month. Use DTSTART's clock, not the clamped date's.
                    var components = calendar.dateComponents([.hour, .minute, .second], from: start)
                    components.year = calendar.component(.year, from: next)
                    components.month = calendar.component(.month, from: next)
                    components.day = max(days.lowerBound, target)
                    guard let adjusted = calendar.date(from: components) else { return nil }
                    validDay = validDay && calendar.component(.day, from: adjusted) == target
                    date = adjusted
                } else {
                    date = next
                    if unit == .month {
                        validDay = calendar.component(.day, from: date) == calendar.component(.day, from: start)
                    }
                }
            }
            index += 1
            if let range {
                if date >= range.upperBound { break }
                if let until = recurrence?.until, date > until { break }
                budget -= 1
                remaining -= 1
            } else if let until = recurrence?.until {
                if date > until { break }
                remaining -= 1
            }
            // Calendar clamps the 31st to the end of shorter months. RFC 5545
            // skips these invalid dates without consuming an occurrence.
            if !validDay { continue }
            if index > 1 && calendar.dateComponents([.hour, .minute], from: date) !=
                calendar.dateComponents([.hour, .minute], from: start) { continue }
            if range == nil && recurrence?.until == nil { remaining -= 1 }
            if skipped.contains(date) { continue }
            guard let end = finish(date), end > date else { return nil }
            if let range, end <= range.lowerBound { continue }
            result.append((date, end))
        }
        return result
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
