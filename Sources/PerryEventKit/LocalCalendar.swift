import FoundationEssentials
import Glibc

// Explicit opt-in to a private local calendar. A calendar import always
// takes precedence and never becomes writable.
final class LocalCalendar: Sendable {
    static let shared = LocalCalendar()
    private let directory: String

    private init?() {
        guard getenv("PERRY_EVENTKIT_ICS") == nil, let raw = getenv("PERRY_EVENTKIT_LOCAL_DIR"),
              raw.pointee == 47 else { return nil }
        directory = String(cString: raw)
        var info = stat()
        guard lstat(directory, &info) == 0, info.st_mode & S_IFMT == S_IFDIR,
              info.st_uid == geteuid(), info.st_mode & 0o022 == 0,
              access(directory, R_OK | W_OK | X_OK) == 0 else { return nil }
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

    func events() -> [Item] { accessItems() ?? [] }

    func store(_ item: Item, existing: Bool, remove: Bool) -> Bool {
        guard remove || item.valid else { return false }
        return accessItems { items in
            if let index = items.firstIndex(where: { $0.id == item.id }) {
                guard existing else { return false }
                if remove { items.remove(at: index) } else { items[index] = item }
            } else {
                guard !existing, !remove else { return false }
                items.append(item)
            }
            return true
        } != nil
    }
}

extension LocalCalendar.Item {
    var valid: Bool {
        guard let start, let end, start.isFinite, end.isFinite, start < end else { return false }
        return !id.isEmpty
    }
}
