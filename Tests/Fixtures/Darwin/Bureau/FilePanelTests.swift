import AppKit
import Foundation
import UniformTypeIdentifiers

// Panels and the file panels. The defaults were read back from the
// system's own AppKit on macOS 27.0.1 with the same calls; the system's
// panels then show a window, where these ask the platform's file chooser,
// and with none installed they are cancelled.

func runFilePanelTests() {
    let rect = NSRect(x: 0, y: 0, width: 200, height: 100)
    let panel = NSPanel(contentRect: rect, styleMask: [.titled], backing: .buffered, defer: true)
    check(!panel.isFloatingPanel && !panel.becomesKeyOnlyIfNeeded && !panel.worksWhenModal, "a panel's defaults")
    check(!panel.canBecomeMain, "a panel does not become main")
    panel.isFloatingPanel = true
    panel.worksWhenModal = true
    check(panel.isFloatingPanel && panel.worksWhenModal, "a panel keeps its settings")

    check(NSSavePanel().styleMask.contains(.titled) && type(of: NSOpenPanel()) == NSOpenPanel.self, "panels are made with init")
    let factoryPanel = (NSOpenPanel.self as AnyObject).perform(NSSelectorFromString("openPanel"))?.takeUnretainedValue()
    check(factoryPanel is NSOpenPanel, "+openPanel makes an open panel")
    let save = NSSavePanel(contentRect: rect, styleMask: [.titled], backing: .buffered, defer: true)
    check(save.nameFieldStringValue == "Untitled" && save.message == "" && save.prompt == "Save", "a save panel's texts")
    check(save.title == "Save" && save.nameFieldLabel == "Save As:", "a save panel's title and label")
    check(!save.allowsOtherFileTypes && save.canCreateDirectories && !save.canSelectHiddenExtension && save.isExtensionHidden,
          "a save panel's flags")
    check(!save.treatsFilePackagesAsDirectories && !save.showsHiddenFiles && save.showsTagField && !save.isExpanded, "more flags")
    check(save.allowedContentTypes.isEmpty && save.allowedFileTypes == nil && save.tagNames == [], "a save panel allows any type")
    check(save.directoryURL != nil, "a save panel has a folder")
    save.directoryURL = URL(fileURLWithPath: "/tmp")
    check(save.directoryURL?.path == "/tmp", "the folder can be set")
    check(save.url?.lastPathComponent == "Untitled", "an unrun save panel suggests its name")

    save.allowedFileTypes = ["txt", "public.png"]
    check(save.allowedContentTypes.map { $0.identifier } == ["public.plain-text", "public.png"], "file types give content types")
    check(save.allowedFileTypes == ["txt", "public.png"], "file types are kept as set")
    save.allowedContentTypes = [UTType.pdf]
    check(save.allowedFileTypes == ["com.adobe.pdf"], "content types give their identifiers")

    save.message = "m"
    save.message = nil
    check(save.message == "", "a reset message is empty")
    save.title = "Export"
    check(save.title == "Export", "a title can be set")

    // The methods of Mac OS X 10.5 and before, which Swift cannot call.
    save.perform(NSSelectorFromString("setRequiredFileType:"), with: "rtf")
    check(save.allowedFileTypes == ["rtf"], "a required file type is the one allowed type")
    save.perform(NSSelectorFromString("setDirectory:"), with: "/usr")
    check(save.directoryURL?.path == "/usr", "a directory by path")
    check((save.perform(NSSelectorFromString("directory"))?.takeUnretainedValue() as? String) == "/usr", "the directory by path")

    let open = NSOpenPanel(contentRect: rect, styleMask: [.titled], backing: .buffered, defer: true)
    check(open.canChooseFiles && !open.canChooseDirectories && !open.allowsMultipleSelection && open.resolvesAliases, "an open panel's defaults")
    check(open.canDownloadUbiquitousContents && open.canResolveUbiquitousConflicts && !open.isAccessoryViewDisclosed, "cloud defaults")
    check(open.prompt == "Open" && open.title == "Open" && !open.canCreateDirectories && open.urls.isEmpty, "an open panel's texts")
}
