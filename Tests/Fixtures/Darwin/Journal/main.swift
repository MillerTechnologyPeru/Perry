// OSLog's store of what this process logged, built on a Mac with Xcode:
// messages sent through Logger at each kept level are read back from the
// current process's store, in order, from a position and through a
// predicate, with each message's level, category, format and
// components.
import Foundation
import OSLog

let subsystem = "org.perry.fixture.journal"
let pages = Logger(subsystem: subsystem, category: "pages")
let index = Logger(subsystem: subsystem, category: "index")

pages.notice("Opened \(3, privacy: .public) pages")
index.error("Missing \("contents", privacy: .public) entry")
pages.info("Ratio \(0.5, privacy: .public) of \(UInt64(8), privacy: .public)")
index.fault("Stopped")

func ours(_ entries: some Sequence<OSLogEntry>) -> [OSLogEntryLog] {
    entries.compactMap { $0 as? OSLogEntryLog }.filter { $0.subsystem == subsystem }
}

func describe(_ entry: OSLogEntryLog) -> String {
    let parts = entry.components.map { component -> String in
        let value: String
        switch component.argument {
        case .signed(let number): value = "signed \(number)"
        case .unsigned(let number): value = "unsigned \(number)"
        case .double(let number): value = "double \(number)"
        case .string(let text): value = "string \(text)"
        case .data: value = "data"
        case .undefined: value = "none"
        @unknown default: value = "other"
        }
        return "[\(component.formatSubstring)|\(component.placeholder)|\(value)]"
    }.joined()
    return "\(entry.level.rawValue) \(entry.category): \(entry.composedMessage) <\(entry.formatString)> \(parts)"
}

do {
    let store = try OSLogStore(scope: .currentProcessIdentifier)
    let all = ours(try store.getEntries())
    print("entries: \(all.count)")
    for entry in all { print(describe(entry)) }
    print("same process: \(all.allSatisfy { $0.processIdentifier == getpid() })")
    let later = store.position(date: all[1].date)
    print("from the second: \(ours(try store.getEntries(at: later)).count >= 3)")
    let errors = ours(try store.getEntries(matching: NSPredicate(format: "category == %@", "index")))
    print("index category: \(errors.map(\.composedMessage))")
} catch {
    print("store failed: \(error)")
}
