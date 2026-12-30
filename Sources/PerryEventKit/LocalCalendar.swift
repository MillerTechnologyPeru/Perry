import FoundationEssentials
import Glibc
import PerryDesktopNotifications

// Explicit opt-in to a private local calendar. A calendar import always
// takes precedence and never becomes writable.
final class LocalCalendar: Sendable {
    static let shared = LocalCalendar()
    private let directory: String
    private let reminders: LocalReminders?

    private init?() {
        guard getenv("PERRY_EVENTKIT_ICS") == nil, let raw = getenv("PERRY_EVENTKIT_LOCAL_DIR"),
              raw.pointee == 47 else { return nil }
        directory = String(cString: raw)
        var info = stat()
        guard lstat(directory, &info) == 0, info.st_mode & S_IFMT == S_IFDIR,
              info.st_uid == geteuid(), info.st_mode & 0o022 == 0,
              access(directory, R_OK | W_OK | X_OK) == 0 else { return nil }
        let enabled = getenv("PERRY_USER_NOTIFICATIONS_DESKTOP").map { String(cString: $0) != "0" } ?? true
        reminders = enabled ? LocalReminders() : nil
        refreshReminders()
    }

    private func refreshReminders() {
        guard let reminders else { return }
        Task.detached { await reminders.refresh(self) }
    }

    struct Item: Codable {
        var id = UUID().uuidString
        var title = ""
        var location: String?
        var notes: String?
        var url: String?
        var zone: String?
        var start: Double?
        var end: Double?
        var allDay = false
        var rule: ICalendar.Rule?
        var exclusions: Set<Double>?
        // Relative to each occurrence. Older local files omit this key.
        var alarmOffsets: [Double]?
    }

    private let filename = "perry-events-v1.json"
    private let limit = 4 * 1024 * 1024

    // Lock the directory across the complete read-modify-rename operation.
    // Use a new descriptor per call so threads in one process also serialize.
    private func accessItems(_ change: ((inout [Item]) -> Bool)? = nil) -> [Item]? {
        let dir = open(directory, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard dir >= 0 else { return nil }
        defer { close(dir) }
        var directoryInfo = stat()
        guard fstat(dir, &directoryInfo) == 0, directoryInfo.st_uid == geteuid(),
              directoryInfo.st_mode & 0o022 == 0,
              flock(dir, change == nil ? LOCK_SH : LOCK_EX) == 0 else { return nil }
        var items: [Item] = []
        let input = openat(dir, filename, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        if input >= 0 {
            defer { close(input) }
            var info = stat()
            guard fstat(input, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
                  info.st_uid == geteuid(), info.st_size > 0, info.st_size <= limit else { return nil }
            var data = Data(count: Int(info.st_size))
            guard data.withUnsafeMutableBytes({ read(input, $0.baseAddress, $0.count) }) == info.st_size,
                  let values = try? JSONDecoder().decode([Item].self, from: data),
                  values.allSatisfy({ $0.valid }) else { return nil }
            items = values
        } else if errno != ENOENT { return nil }
        guard let change else { return items }
        guard change(&items), let data = try? JSONEncoder().encode(items), data.count <= limit else { return nil }
        let temporary = ".perry-" + UUID().uuidString
        let output = openat(dir, temporary, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, mode_t(0o600))
        guard output >= 0 else { return nil }
        defer { close(output) }
        guard data.withUnsafeBytes({ write(output, $0.baseAddress, $0.count) }) == data.count,
              fsync(output) == 0, renameat(dir, temporary, dir, filename) == 0 else {
            _ = unlinkat(dir, temporary, 0)
            return nil
        }
        return items
    }

    func events(from lower: Double?, to upper: Double?, forReminders: Bool = false) -> [Item] {
        guard let items = accessItems() else { return [] }
        var budget = 8192
        var result: [Item] = []
        for item in items {
            var lower = lower, upper = upper
            if forReminders {
                // Expand by fire time, including events starting after the window.
                guard let offsets = item.alarmOffsets, let first = offsets.min(), let last = offsets.max() else { continue }
                lower = lower.map { $0 - last }
                upper = upper.map { $0 - first }
            }
            guard let rule = item.rule else { result.append(item); continue }
            // A predicate without dates cannot safely expand an open series.
            guard let lower, let upper, lower.isFinite, upper.isFinite, lower < upper,
                  let start = item.start, let end = item.end, start < upper, budget > 0 else { continue }
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = item.zone.flatMap { TimeZone(identifier: $0) } ?? .current
            let first = Date(timeIntervalSince1970: start)
            let last = Date(timeIntervalSince1970: end)
            let days = calendar.dateComponents([.day], from: first, to: last).day ?? 0
            let skipped = Set((item.exclusions ?? []).map { Date(timeIntervalSince1970: $0) })
            // Count-limited series must count from the start, before exclusions.
            let range = Date(timeIntervalSince1970: lower)..<Date(timeIntervalSince1970: upper)
            let dates = ICalendar.expand(start: first, calendar: calendar, rule: rule, skipped: skipped,
                                         budget: &budget, range: rule.count == 0 ? range : nil) { date in
                if item.allDay && days > 0 { return calendar.date(byAdding: .day, value: days, to: date) }
                return date.addingTimeInterval(end - start)
            }
            for (date, finish) in dates ?? [] where date < range.upperBound && finish > range.lowerBound {
                var occurrence = item
                occurrence.start = date.timeIntervalSince1970
                occurrence.end = finish.timeIntervalSince1970
                result.append(occurrence)
            }
        }
        return result
    }

    func store(_ item: Item, existing: Bool, remove: Bool, future: Bool = false) -> Bool {
        guard remove || item.valid else { return false }
        let changed = accessItems { items in
            if let index = items.firstIndex(where: { $0.id == item.id }) {
                guard existing else { return false }
                if let rule = items[index].rule {
                    // EKSpanThisEvent must never overwrite or delete the master.
                    guard remove, let start = item.start, let first = items[index].start,
                          start >= first, start <= (rule.until?.timeIntervalSince1970 ?? .infinity) else { return false }
                    var skipped = items[index].exclusions ?? []
                    if future {
                        guard !skipped.contains(start) else { return false }
                        if start == first {
                            items.remove(at: index)
                            return true
                        }
                        // UNTIL is inclusive. Replace COUNT without shifting earlier exceptions.
                        let cutoff = Date(timeIntervalSince1970: start - 1)
                        items[index].rule = ICalendar.Rule(frequency: rule.frequency, interval: rule.interval,
                                                          count: 0, until: cutoff, weekdays: rule.weekdays,
                                                          weekStart: rule.weekStart)
                        items[index].exclusions = skipped.filter { $0 < start }
                        return true
                    }
                    guard skipped.count < 512, skipped.insert(start).inserted else { return false }
                    items[index].exclusions = skipped
                } else if future {
                    return false
                } else if remove {
                    items.remove(at: index)
                } else {
                    items[index] = item
                }
            } else {
                guard !existing, !remove else { return false }
                items.append(item)
            }
            return true
        } != nil
        if changed { refreshReminders() }
        return changed
    }
}

extension LocalCalendar.Item {
    // Editors can hide the time controls while retaining their values.
    // Cover every selected local day, preserving an already exclusive end.
    mutating func normalizeAllDayDates() -> Bool {
        guard allDay else { return true }
        guard let start, let end, start.isFinite, end.isFinite, start <= end else { return false }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone.flatMap { TimeZone(identifier: $0) } ?? .current
        let first = calendar.startOfDay(for: Date(timeIntervalSince1970: start))
        let finish = Date(timeIntervalSince1970: end)
        guard let last = calendar.dateInterval(of: .day, for: finish) else { return false }
        self.start = first.timeIntervalSince1970
        self.end = finish == last.start && finish > first ? end : last.end.timeIntervalSince1970
        return true
    }

    var valid: Bool {
        guard let start, let end, start.isFinite, end.isFinite, start < end else { return false }
        if let alarmOffsets, !alarmOffsets.allSatisfy(\.isFinite) { return false }
        if let rule {
            guard (1...3_652_059).contains(rule.interval), (0...512).contains(rule.count),
                  rule.weekdays.isEmpty, (exclusions?.count ?? 0) <= 512 else { return false }
            if let until = rule.until {
                guard rule.count == 0, until.timeIntervalSince1970 >= start else { return false }
            }
        }
        return !id.isEmpty
    }
}

extension ICalendar.Rule {
    static func local(frequency: Int, interval: Int, count: Int, until: Double?) -> Self? {
        guard let frequency = Frequency(rawValue: frequency), (1...3_652_059).contains(interval),
              (0...512).contains(count), until?.isFinite != false else { return nil }
        return Self(frequency: frequency, interval: interval, count: count,
                    until: until.map { Date(timeIntervalSince1970: $0) }, weekdays: [], weekStart: 2)
    }
}

// One scheduler per local calendar while the host process is alive.
// Re-read on every wake so deleted occurrences cannot fire from stale timers.
private actor LocalReminders {
    private var checkedThrough = Date().timeIntervalSince1970
    private var wake: Task<Void, Never>?
    private lazy var desktop = DesktopNotifications { _, _ in }

    func refresh(_ calendar: LocalCalendar) {
        wake?.cancel()
        let now = Date().timeIntervalSince1970
        let horizon = now + 3600
        var next = horizon
        let since = max(checkedThrough, now - 60)
        for event in calendar.events(from: since, to: horizon, forReminders: true) {
            guard let start = event.start, let offsets = event.alarmOffsets else { continue }
            for offset in Set(offsets) {
                let due = start + offset
                guard due > since else { continue }
                if due > now {
                    next = min(next, due)
                    continue
                }
                desktop.post(.init(identifier: "\(event.id):\(start):\(offset)", appName: "Calendar",
                                   summary: event.title.isEmpty ? "Calendar event" : event.title,
                                   hasDefaultAction: false))
            }
        }
        checkedThrough = max(checkedThrough, now)
        let delay = max(0.05, next - Date().timeIntervalSince1970)
        wake = Task {
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            refresh(calendar)
        }
    }
}
