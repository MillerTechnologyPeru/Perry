import AppKit
import Foundation
import UniformTypeIdentifiers

// The workspace and running applications. The values were read back from
// the system's own AppKit on macOS 27.0.1 with the same calls.

func runWorkspaceTests() {
    let workspace = NSWorkspace.shared
    check(workspace === NSWorkspace.shared, "one shared workspace")
    check(workspace.notificationCenter !== NotificationCenter.default, "the workspace has its own notification center")

    let configuration = NSWorkspace.OpenConfiguration()
    check(configuration.promptsUserIfNeeded && configuration.addsToRecentItems && configuration.activates, "a configuration's defaults")
    check(!configuration.hides && !configuration.hidesOthers && !configuration.isForPrinting && !configuration.createsNewApplicationInstance,
          "a configuration hides nothing")
    check(configuration.allowsRunningApplicationSubstitution && configuration.arguments.isEmpty && configuration.environment.isEmpty
          && configuration.appleEvent == nil && configuration.architecture == -1 && !configuration.requiresUniversalLinks, "more defaults")
    configuration.arguments = ["-a"]
    configuration.hides = true
    let copy = configuration.copy() as! NSWorkspace.OpenConfiguration
    check(copy !== configuration && copy.arguments == ["-a"] && copy.hides, "a copy keeps the settings")

    let finder = workspace.urlForApplication(withBundleIdentifier: "com.apple.finder")
    check(finder?.lastPathComponent == "Finder.app", "Finder is found by its identifier")
    check(workspace.urlForApplication(withBundleIdentifier: "invalid.identifier.\(getpid())") == nil, "an unknown identifier")
    check(workspace.urlForApplication(toOpen: URL(string: "https://example.com")!) != nil, "a browser opens https")
    check(workspace.urlForApplication(toOpen: UTType.plainText) != nil, "something opens plain text")
    check(!workspace.urlsForApplications(toOpen: UTType.plainText).isEmpty, "applications open plain text")

    check(workspace.isFilePackage(atPath: finder?.path ?? "/"), "an application is a package")
    check(!workspace.isFilePackage(atPath: "/tmp") && !workspace.isFilePackage(atPath: "/no/such/path"), "a folder is not")
    check(workspace.icon(forFile: "/etc/hosts").size == NSSize(width: 32, height: 32), "an icon is 32 points")
    check(workspace.icon(forFiles: []) == nil, "no files have no icon")
    check(workspace.fileLabels.count == 8 && workspace.fileLabelColors.count == 8 && workspace.fileLabels.first == "None", "the file labels")

    var removable: ObjCBool = true, writable: ObjCBool = false, unmountable: ObjCBool = true
    var description: NSString?, type: NSString?
    check(workspace.getFileSystemInfo(forPath: "/", isRemovable: &removable, isWritable: &writable, isUnmountable: &unmountable,
                                      description: &description, type: &type), "the root volume is described")
    check(type == "apfs" && !removable.boolValue && !unmountable.boolValue, "the root volume is APFS: \(type ?? "nil")")

    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("appkit-workspace-\(getpid())")
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let file = folder.appendingPathComponent("note.txt")
    try? Data("x".utf8).write(to: file)
    var copies: [URL: URL] = [:]
    // The handler runs on the main queue once the copy is made.
    workspace.duplicate([file]) { result, error in copies = result }
    check(copies.isEmpty, "the handler runs later")
    RunLoop.current.run(until: Date().addingTimeInterval(0.2))
    check(copies[file]?.lastPathComponent == "note copy.txt", "a copy is named after the file")
    workspace.duplicate([file]) { result, error in copies = result }
    RunLoop.current.run(until: Date().addingTimeInterval(0.2))
    check(copies[file]?.lastPathComponent == "note copy 2.txt", "a second copy is numbered")
    try? FileManager.default.removeItem(at: folder)

    // The system gives a program with no bundle no running application of
    // its own (process identifier -1); here it is the process, as documented.
    let current = NSRunningApplication.current
    check(current.processIdentifier == getpid() && !current.isTerminated, "the current application is this process")
    check(current.executableURL?.path == Bundle.main.executablePath, "the current program")
    check(current.launchDate != nil && current.launchDate! <= Date(), "the current application started")
    check(NSRunningApplication(processIdentifier: getpid())?.processIdentifier == getpid(), "this process by identifier")
    check(NSRunningApplication(processIdentifier: 999_999) == nil, "no process")
    let apps = workspace.runningApplications
    check(apps.contains { $0.processIdentifier == getpid() }, "this process runs")
    check(apps.contains { $0.bundleIdentifier == "com.apple.finder" }, "Finder runs")
    let finders = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder")
    check(finders.count == 1 && finders[0].localizedName == "Finder" && finders[0].bundleURL?.lastPathComponent == "Finder.app", "Finder by identifier")
    check(finders.first?.activationPolicy == .regular, "Finder has a Dock icon")
}
