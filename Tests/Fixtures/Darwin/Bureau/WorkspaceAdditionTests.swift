import AppKit
import Foundation

// The workspace's desktop pictures, accessibility settings and older
// methods. The values were read back from the system's own AppKit on
// macOS 27.0.1 with the same calls.

func runWorkspaceAdditionTests() {
    let workspace = NSWorkspace.shared
    if let screen = NSScreen.main {
        check(workspace.desktopImageURL(for: screen)?.path.hasPrefix("/System/Library/CoreServices/DefaultDesktop") == true
              || workspace.desktopImageURL(for: screen) != nil, "a screen has a desktop picture")
        check(workspace.desktopImageOptions(for: screen) != nil, "a screen's desktop options")
    }
    check(!workspace.isSwitchControlEnabled, "Switch Control is off")

    check(workspace.fullPath(forApplication: "TextEdit") == "/System/Applications/TextEdit.app", "TextEdit by name")
    check(workspace.fullPath(forApplication: "TextEdit.app") == "/System/Applications/TextEdit.app", "TextEdit by bundle name")
    check(workspace.fullPath(forApplication: "Finder") == "/System/Library/CoreServices/Finder.app", "Finder by name")
    check(workspace.fullPath(forApplication: "NoSuchApplication\(getpid())") == nil, "an unknown name")
    check(workspace.absolutePathForApplication(withBundleIdentifier: "com.apple.TextEdit") == "/System/Applications/TextEdit.app", "TextEdit by identifier")
    check(!workspace.launchApplication("NoSuchApplication\(getpid())"), "an unknown application is not launched")

    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("WorkspaceAdditions-\(getpid())")
    try? FileManager.default.removeItem(at: folder)
    try? FileManager.default.createDirectory(at: folder.appendingPathComponent("sub"), withIntermediateDirectories: true)
    let path = folder.path
    try? "x".write(toFile: path + "/a.txt", atomically: true, encoding: .utf8)
    try? "x".write(toFile: path + "/noext", atomically: true, encoding: .utf8)
    check(!workspace.openFile(path + "/missing.zzz"), "a missing file is not opened")

    var application: NSString?
    var type: NSString?
    check(workspace.getInfoForFile(path + "/a.txt", application: &application, type: &type) && type == "txt"
          && application == "/System/Applications/TextEdit.app", "a text file's info: \(String(describing: application)) \(String(describing: type))")
    check(workspace.getInfoForFile(path + "/noext", application: &application, type: &type) && type == "''", "a file of no extension")
    check(!workspace.getInfoForFile(path + "/missing.rtf", application: &application, type: &type) && type == "rtf" && application == nil,
          "a missing file still has an extension")
    check(workspace.getInfoForFile(path + "/sub", application: &application, type: &type) && type == ""
          && application == "/System/Library/CoreServices/Finder.app", "a folder is Finder's")

    check((try? workspace.type(ofFile: path + "/a.txt")) == "public.plain-text", "a text file's type")
    check((try? workspace.type(ofFile: path)) == "public.folder", "a folder's type")
    check((try? workspace.type(ofFile: path + "/noext")) == "public.data", "a file of no extension is data")
    do {
        _ = try workspace.type(ofFile: path + "/missing")
        check(false, "a missing file has no type")
    } catch {
        check((error as NSError).domain == NSCocoaErrorDomain && (error as NSError).code == 260, "a missing file's error: \((error as NSError).domain) \((error as NSError).code)")
    }
    check(workspace.localizedDescription(forType: "public.plain-text") == "text" && workspace.localizedDescription(forType: "bogus.x") == nil,
          "type descriptions")
    check(workspace.preferredFilenameExtension(forType: "public.jpeg") == "jpeg" && workspace.preferredFilenameExtension(forType: "bogus") == nil,
          "preferred extensions")
    check(workspace.filenameExtension("txt", isValidForType: "public.text") && workspace.filenameExtension("TXT", isValidForType: "public.plain-text")
          && !workspace.filenameExtension("jpg", isValidForType: "public.plain-text"), "valid extensions")
    check(workspace.type("public.plain-text", conformsToType: "public.text") && workspace.type("bogus", conformsToType: "bogus")
          && !workspace.type("public.text", conformsToType: "public.plain-text") && !workspace.type("bogus", conformsToType: "public.data"),
          "conformance")
    check(workspace.icon(forFileType: "txt").size == NSSize(width: 32, height: 32) && workspace.icon(forFileType: "'TEXT'").size.width == 32,
          "icons for file types")

    var tag = 77
    check(workspace.performFileOperation(.copyOperation, source: path, destination: path + "/sub", files: ["a.txt"], tag: &tag) && tag == 0,
          "a copy")
    tag = 77
    check(!workspace.performFileOperation(.copyOperation, source: path, destination: path + "/sub", files: ["a.txt"], tag: &tag) && tag == -1,
          "a copy over a file fails")
    tag = 77
    check(workspace.performFileOperation(.duplicateOperation, source: path, destination: "", files: ["a.txt"], tag: &tag) && tag == 0
          && FileManager.default.fileExists(atPath: path + "/a copy.txt"), "a duplicate beside the file")
    check(workspace.performFileOperation(.moveOperation, source: path, destination: path + "/sub", files: ["a copy.txt"], tag: &tag)
          && FileManager.default.fileExists(atPath: path + "/sub/a copy.txt"), "a move")
    check(workspace.performFileOperation(.destroyOperation, source: path + "/sub", destination: "", files: ["a copy.txt"], tag: &tag)
          && !FileManager.default.fileExists(atPath: path + "/sub/a copy.txt"), "a file destroyed")
    tag = 77
    check(!workspace.performFileOperation(.compressOperation, source: path, destination: "", files: ["noext"], tag: &tag) && tag == -1,
          "compressing is not done")
    try? FileManager.default.removeItem(at: folder)

    let paths = (workspace.mountedLocalVolumePaths() as? [String]) ?? []
    check(paths.first == "/", "the root volume is listed first")
    check(workspace.activeApplication() == nil || workspace.activeApplication()?["NSApplicationProcessIdentifier"] != nil,
          "the active application is described")
}
