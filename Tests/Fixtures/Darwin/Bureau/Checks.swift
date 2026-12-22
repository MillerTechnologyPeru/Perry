import Foundation

/// Prints a check's name and whether it held, a line the reference run on
/// Apple's AppKit records. Object addresses in the name, which change from
/// run to run, print as 0x0.
func check(_ condition: @autoclosure () -> Bool, _ message: String, line: Int = #line) {
    let name = message.replacingOccurrences(of: "0x[0-9a-f]{6,}", with: "0x0", options: .regularExpression)
    print("\(name): \(condition() ? "yes" : "no")")
    fflush(stdout)
}

/// The group of checks that is running, which a copy of the program that
/// checkRaises starts runs alone.
nonisolated(unsafe) var currentGroup = ""

/// Runs the groups in order, or in a copy started by checkRaises only the
/// group that started it.
func runGroups(_ groups: KeyValuePairs<String, () -> Void>) {
    // A run that was stopped leaves AppKit asking, when the next one
    // finishes launching, whether to reopen its windows; that question would
    // wait for an answer. The fixtures restore nothing.
    UserDefaults.standard.register(defaults: ["ApplePersistenceIgnoreState": true])
    let only = ProcessInfo.processInfo.environment["APPKIT_TEST_GROUP"]
    for (name, run) in groups where only == nil || only == name {
        currentGroup = name
        run()
    }
}

/// Runs `body` in a copy of this program and checks that it stops with an
/// Objective-C exception of the name: Swift cannot catch one itself. The
/// copy runs the current group up to here.
func checkRaises(_ id: String, _ name: String, _ message: String, line: Int = #line, _ body: () -> Void) {
    if ProcessInfo.processInfo.environment["APPKIT_TEST_RAISE"] == id {
        body()
        exit(0)
    }
    guard ProcessInfo.processInfo.environment["APPKIT_TEST_RAISE"] == nil else { return }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
    process.arguments = Array(CommandLine.arguments.dropFirst())
    process.environment = ProcessInfo.processInfo.environment.merging(["APPKIT_TEST_RAISE": id, "APPKIT_TEST_GROUP": currentGroup]) { $1 }
    let errors = Pipe()
    process.standardError = errors
    process.standardOutput = FileHandle.nullDevice
    do { try process.run() } catch { check(false, "\(message): \(error)", line: line); return }
    let output = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    process.waitUntilExit()
    check(process.terminationStatus != 0 && output.contains(name), message, line: line)
}
