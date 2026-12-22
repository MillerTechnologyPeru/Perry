import Testing
import Foundation
@testable import AppKitPrivate

@Test func savePathAddsTheRequiredExtension() {
    #expect(FilePanelRules.savePath("/a/b", allowedExtensions: ["txt"], allowsOtherTypes: false) == "/a/b.txt")
    #expect(FilePanelRules.savePath("/a/b.TXT", allowedExtensions: ["txt"], allowsOtherTypes: false) == "/a/b.TXT")
    #expect(FilePanelRules.savePath("/a/b.rtf", allowedExtensions: ["txt"], allowsOtherTypes: false) == "/a/b.rtf.txt")
    #expect(FilePanelRules.savePath("/a/b.rtf", allowedExtensions: ["txt"], allowsOtherTypes: true) == "/a/b.rtf")
    #expect(FilePanelRules.savePath("/a/b", allowedExtensions: [], allowsOtherTypes: false) == "/a/b")
}

@Test func packagesChooseTheFolder() {
    #expect(FilePanelRules.package(of: "/p/App.xcodeproj/project.pbxproj", packageExtensions: ["xcodeproj"]) == "/p/App.xcodeproj")
    #expect(FilePanelRules.package(of: "/p/file.txt", packageExtensions: ["xcodeproj"]) == "/p/file.txt")
    #expect(FilePanelRules.package(of: "/p/x.xcodeproj", packageExtensions: []) == "/p/x.xcodeproj")
}

@Test func pathsSplitAndExtensions() {
    #expect(FilePanelRules.split("/a/b.txt") == ("/a", "b.txt"))
    #expect(FilePanelRules.split("/b") == ("/", "b"))
    #expect(FilePanelRules.split("b") == (".", "b"))
    #expect(FilePanelRules.pathExtension("/a/.hidden") == "")
    #expect(FilePanelRules.pathExtension("/a.b/c") == "")
}

@Test func openPanelsChooseFilesOrFolders() {
    #expect(FilePanelRules.openKind(canChooseFiles: true, canChooseDirectories: false, onlyPackages: false) == .openFiles)
    #expect(FilePanelRules.openKind(canChooseFiles: false, canChooseDirectories: true, onlyPackages: false) == .openFolders)
    #expect(FilePanelRules.openKind(canChooseFiles: true, canChooseDirectories: true, onlyPackages: false) == .openFiles)
    #expect(FilePanelRules.openKind(canChooseFiles: true, canChooseDirectories: false, onlyPackages: true) == .openFolders)
    #expect(FilePanelRules.filterExtensions(["txt", ".md"], kind: .openFiles, packageExtensions: []) == ["txt", "md"])
    #expect(FilePanelRules.filterExtensions(["txt"], kind: .openFolders, packageExtensions: []).isEmpty)
    #expect(FilePanelRules.filterExtensions(["txt", "pkg"], kind: .openFiles, packageExtensions: ["pkg"]).isEmpty)
    #expect(FilePanelRules.filterExtensions(["public.text"], kind: .openFiles, packageExtensions: []).isEmpty)
}

private final class RecordingChooser: FileChooser {
    var requests: [FileChooserRequest] = []
    func choose(_ request: FileChooserRequest, answer: @escaping ([String]?) -> Void) {
        requests.append(request)
        answer(["/chosen"])
    }
}

@Test func aChooserCanBeInstalled() {
    #expect(FileChoosers.current == nil)
    let chooser = RecordingChooser()
    FileChoosers.current = chooser
    var answer: [String]?
    FileChoosers.current?.choose(FileChooserRequest(kind: .save, location: "/a/b", extensions: [], allowsMultiple: false)) { answer = $0 }
    #expect(answer == ["/chosen"] && chooser.requests.first?.location == "/a/b")
    FileChoosers.current = nil
}
