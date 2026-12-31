import CPerryGeometry
import CSDL3
import Glibc
import PerryObjCInterop
import SDL3Swift

// NSSavePanel and NSOpenPanel, as the desktop's own file chooser: SDL's
// file dialogs (the XDG desktop portal, or zenity). The panel itself is
// never shown; it keeps what the program set and what was chosen. A modal
// panel runs the event loop until the chooser answers; a sheet answers its
// completion handler, or its modal delegate's did-end selector, when it
// does. Accessory views have nowhere to go, and are kept unshown.

/// One question to the desktop's file chooser.
enum FileDialogs {
    enum Kind {
        case save, openFiles, openFolders
    }

    final class Request {
        let finish: ([String]?) -> Void
        /// C strings SDL reads until it answers.
        var strings: [UnsafeMutablePointer<CChar>] = []
        let properties = SDL_CreateProperties()
        let type: SDL_FileDialogType
        var filters: UnsafeMutablePointer<SDL_DialogFileFilter>?

        init(kind: Kind, finish: @escaping ([String]?) -> Void) {
            self.finish = finish
            switch kind {
            case .save: type = SDL_FILEDIALOG_SAVEFILE
            case .openFiles: type = SDL_FILEDIALOG_OPENFILE
            case .openFolders: type = SDL_FILEDIALOG_OPENFOLDER
            }
        }

        func launch() {
            SDL_ShowFileDialogWithProperties(type, callback, Unmanaged.passRetained(self).toOpaque(), properties)
        }

        func keep(_ string: String) -> UnsafeMutablePointer<CChar> {
            let copy = strdup(string)!
            strings.append(copy)
            return copy
        }

        deinit {
            SDL_DestroyProperties(properties)
            strings.forEach { free($0) }
            filters?.deallocate()
        }
    }

    /// The chooser's answer, on whatever thread SDL gives it: the paths,
    /// or nil when it was cancelled or failed. `finish` runs on the main
    /// thread.
    static let callback: SDL_DialogFileCallback = { userdata, list, _ in
        guard let userdata else { return }
        let request = Unmanaged<Request>.fromOpaque(userdata).takeRetainedValue()
        var paths: [String]?
        if let list {
            var chosen: [String] = []
            var index = 0
            while let path = list[index] {
                // The Zenity backend can return an empty string on cancellation.
                if path.pointee != 0 { chosen.append(String(cString: path)) }
                index += 1
            }
            paths = chosen.isEmpty ? nil : chosen
        } else {
            let error = String(cString: SDL_GetError())
            // Zenity 4 rejects --ok-label for file selection. Retry once
            // without it on backend failure, never on user cancellation.
            if error.contains("zenity"), SDL_HasProperty(request.properties, SDL_PROP_FILE_DIALOG_ACCEPT_STRING) {
                Dispatch.onMain {
                    SDL_ClearProperty(request.properties, SDL_PROP_FILE_DIALOG_ACCEPT_STRING)
                    request.launch()
                }
                return
            }
            appKitWarning("file panel: \(error)")
        }
        Dispatch.onMain { request.finish(paths) }
    }

    /// Asks the chooser. `types` are file extensions to offer; `location`
    /// is the folder, or file, it starts at.
    static func show(_ kind: Kind, over window: NSWindow?, location: String?, types: [String], multiple: Bool,
                     title: String, prompt: String, finish: @escaping ([String]?) -> Void) {
        let request = Request(kind: kind, finish: finish)
        let props = request.properties
        guard props != 0 else { finish(nil); return }
        if let parent = window?.sdlWindow?.unsafePointer {
            SDL_SetPointerProperty(props, SDL_PROP_FILE_DIALOG_WINDOW_POINTER, UnsafeMutableRawPointer(parent))
        }
        if let location { SDL_SetStringProperty(props, SDL_PROP_FILE_DIALOG_LOCATION_STRING, location) }
        if !title.isEmpty { SDL_SetStringProperty(props, SDL_PROP_FILE_DIALOG_TITLE_STRING, title) }
        if !prompt.isEmpty { SDL_SetStringProperty(props, SDL_PROP_FILE_DIALOG_ACCEPT_STRING, prompt) }
        if multiple && kind != .save { SDL_SetBooleanProperty(props, SDL_PROP_FILE_DIALOG_MANY_BOOLEAN, true) }
        // SDL rejects the whole dialog if even one extension contains
        // an unsupported character. Keep the original types on the panel.
        let extensions = types.compactMap { type -> String? in
            let ext = type.hasPrefix(".") ? String(type.dropFirst()) : type
            guard !ext.isEmpty, ext.allSatisfy({
                $0.isASCII && ($0.isLetter || $0.isNumber || "_.-".contains($0))
            }) else { return nil }
            return ext
        }
        if !extensions.isEmpty && !types.contains("*") {
            let filters = UnsafeMutablePointer<SDL_DialogFileFilter>.allocate(capacity: 1)
            let pattern = extensions.joined(separator: ";")
            // Long labels can push the chooser buttons off screen.
            let label = extensions.prefix(6).joined(separator: ", ") + (extensions.count > 6 ? "…" : "")
            filters.initialize(to: SDL_DialogFileFilter(name: request.keep(label), pattern: request.keep(pattern)))
            request.filters = filters
            SDL_SetPointerProperty(props, SDL_PROP_FILE_DIALOG_FILTERS_POINTER, filters)
            SDL_SetNumberProperty(props, SDL_PROP_FILE_DIALOG_NFILTERS_NUMBER, 1)
        }
        request.launch()
    }
}

extension NSObject {
    @ObjCMethod("panel:userEnteredFilename:confirmed:")
    fileprivate func enteredFilename(in panel: NSSavePanel, name: String, confirmed: Bool) -> String?

    @ObjCMethod("panel:isValidFilename:")
    fileprivate func acceptsFilename(in panel: NSSavePanel, path: String) -> Bool
}

@ObjCClass("NSSavePanel")
open class NSSavePanel: NSPanel {
    var directoryPath: String?
    var nameFieldStringValue = ""
    var message = ""
    var prompt = ""
    var accessory: NSObject?
    var allowedFileTypes: [String] = [] {
        didSet { contentTypes = nil }
    }
    private var contentTypes: [NSObject]?
    var allowsOtherFileTypes = false
    /// What was chosen: one path for a save panel, any number for an open
    /// panel.
    var chosen: [String] = []
    /// The answer of a modal run, while it waits.
    var modalResponse: Int?
    /// Extensions of folders that are chosen as files: a file chosen in one
    /// chooses the folder.
    var packageExtensions: Set<String> = []

    /// The extensions of the folders a chosen file chooses.
    var packageTypes: Set<String> { packageExtensions }

    /// The types the chooser filters by.
    var filterTypes: [String] { dialogKind == .openFolders ? [] : allowedFileTypes }

    /// The package a path is in, or the path.
    func package(of path: String) -> String {
        let packages = packageTypes
        guard !packages.isEmpty else { return path }
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        for (index, part) in parts.enumerated() {
            guard let dot = part.lastIndex(of: "."), packages.contains(String(part[part.index(after: dot)...])) else { continue }
            return parts[...index].joined(separator: "/")
        }
        return path
    }

    @ObjCClassMethod("savePanel")
    static func savePanel() -> NSSavePanel { NSSavePanel(contentRect: CGRect(x: 0, y: 0, width: 480, height: 320), styleMask: 3, backing: 2, defer: true) }

    var dialogKind: FileDialogs.Kind { .save }
    var allowsMultiple: Bool { false }

    /// Where the chooser starts: the directory, with the name in it for a
    /// save panel.
    var startLocation: String? {
        let directory = directoryPath ?? defaultDirectory
        guard dialogKind == .save, !nameFieldStringValue.isEmpty else { return directory.map { $0.hasSuffix("/") ? $0 : $0 + "/" } }
        return (directory ?? ".") + "/" + nameFieldStringValue
    }

    var defaultDirectory: String? {
        typealias Home = @convention(c) () -> UnsafeMutableRawPointer?
        guard let symbol = Symbols.symbol("/System/Library/Frameworks/Foundation.framework/Versions/C/Foundation", "_NSHomeDirectory"),
              let home = unsafeBitCast(symbol, to: Home.self)() else { return nil }
        return String(objCArgument: home) + "/Documents"
    }

    /// The path a save panel saves at: with the required extension when
    /// the name has none of the allowed ones.
    func savePath(_ path: String) -> String {
        guard let required = allowedFileTypes.first, !required.isEmpty else { return path }
        let name = path.split(separator: "/").last.map(String.init) ?? path
        let ext = name.contains(".") ? String(name.split(separator: ".").last!) : ""
        if allowedFileTypes.contains(ext) || (allowsOtherFileTypes && !ext.isEmpty) { return path }
        return path + "." + required
    }

    private func splitPath(_ path: String) -> (directory: String, name: String) {
        guard let slash = path.lastIndex(of: "/") else { return (".", path) }
        let directory = slash == path.startIndex ? "/" : String(path[..<slash])
        return (directory, String(path[path.index(after: slash)...]))
    }

    // Apps may order the panel front while waiting for a selection.
    // The desktop chooser already owns presentation and keyboard focus.
    private var choosing = false

    @ObjCMethod("orderFront:")
    override func orderFront(_ sender: NSObject?) {
        if !choosing { super.orderFront(sender) }
    }

    @ObjCMethod("makeKeyAndOrderFront:")
    override func makeKeyAndOrderFront(_ sender: NSObject?) {
        if !choosing { super.makeKeyAndOrderFront(sender) }
    }

    /// Asks the chooser, then answers `done` with NSModalResponseOK (1) or
    /// NSModalResponseCancel (0).
    func present(over window: NSWindow?, done: @escaping (Int) -> Void) {
        choosing = true
        if visible { orderOut(nil) }
        FileDialogs.show(dialogKind, over: window ?? Windows.key, location: startLocation, types: filterTypes, multiple: allowsMultiple,
                         title: title, prompt: prompt) { [self] paths in
            choosing = false
            guard let paths, !paths.isEmpty else {
                done(0)
                return
            }
            let delegate = windowDelegate()
            let first = splitPath(paths[0])
            let selection: [String]
            if dialogKind == .save {
                let name = delegate.flatMap {
                    $0.responds(to: "panel:userEnteredFilename:confirmed:")
                        ? $0.enteredFilename(in: self, name: first.name, confirmed: true) : nil
                } ?? first.name
                let separator = first.directory.hasSuffix("/") ? "" : "/"
                selection = [savePath(first.directory + separator + name)]
                nameFieldStringValue = splitPath(selection[0]).name
            } else {
                selection = paths.map(package(of:))
            }
            directoryPath = splitPath(selection[0]).directory
            if let delegate, delegate.responds(to: "panel:isValidFilename:"),
               !selection.allSatisfy({ delegate.acceptsFilename(in: self, path: $0) }) {
                present(over: window, done: done)
                return
            }
            chosen = selection
            done(1)
        }
    }

    /// Runs the event loop until the chooser answers.
    func runChooser(over window: NSWindow? = nil) -> Int {
        guard let app = App.shared else { return 0 }
        modalResponse = nil
        present(over: window) { [self] response in modalResponse = response }
        // Hold the mode across the nested event loop's autorelease pools.
        let mode = ObjCRuntime.retain(Constants.NSModalPanelRunLoopMode.objCArgument())
        defer { ObjCRuntime.release(mode) }
        while modalResponse == nil {
            ObjCRuntime.autoreleasepool {
                // The desktop chooser's answer arrives on the main queue.
                // Recheck it even if no window event accompanies the reply.
                let deadline = NSDate.make(timeIntervalSinceReferenceDate: Clock.absolute + 0.05)
                if let event = Send.nextEvent(app.objcObject, mask: UInt64.max, until: deadline.objcObject, mode: mode, dequeue: true) {
                    Send.void(app.objcObject, "sendEvent:", event)
                }
            }
        }
        return modalResponse ?? 0
    }

    // MARK: Running

    @ObjCMethod("runModal") func runModal() -> Int { runChooser() }

    @ObjCMethod("runModalForDirectory:file:")
    func runModal(forDirectory directory: String?, file: String?) -> Int {
        if let directory { directoryPath = directory }
        if let file { nameFieldStringValue = file }
        return runChooser()
    }

    @ObjCMethod("beginSheetModalForWindow:completionHandler:")
    func beginSheetModal(for window: NSWindow?, completionHandler: ObjCBlock?) {
        present(over: window) { response in
            if let completionHandler { Blocks.call(completionHandler, response) }
        }
    }

    @ObjCMethod("beginWithCompletionHandler:")
    func begin(completionHandler: ObjCBlock?) { beginSheetModal(for: nil, completionHandler: completionHandler) }

    /// The sheet of Mac OS X 10.5 and before: the delegate is sent
    /// -savePanelDidEnd:returnCode:contextInfo: (or the selector given).
    @ObjCMethod("beginSheetForDirectory:file:modalForWindow:modalDelegate:didEndSelector:contextInfo:")
    func beginSheet(forDirectory directory: String?, file: String?, modalFor window: NSWindow?, modalDelegate: NSObject?,
                    didEndSelector: ObjCSelector?, contextInfo: UnsafeMutableRawPointer?) {
        if let directory { directoryPath = directory }
        if let file { nameFieldStringValue = file }
        presentSheet(over: window, modalDelegate: modalDelegate, didEndSelector: didEndSelector, contextInfo: contextInfo)
    }

    func presentSheet(over window: NSWindow?, modalDelegate: NSObject?, didEndSelector: ObjCSelector?, contextInfo: UnsafeMutableRawPointer?) {
        let delegate = modalDelegate.map { ObjCRuntime.retain($0.objcObject) } ?? nil
        present(over: window) { [self] response in
            if let delegate, let didEndSelector {
                typealias F = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer, Int, UnsafeMutableRawPointer?) -> Void
                unsafeBitCast(ObjCRuntime.msgSend, to: F.self)(delegate, didEndSelector.pointer, objcObject, response, contextInfo)
            }
            ObjCRuntime.release(delegate)
        }
    }

    @ObjCMethod("ok:") func ok(_ sender: NSObject?) {}
    @ObjCMethod("cancel:") func cancel(_ sender: NSObject?) {}

    // MARK: What was chosen

    @ObjCMethod("URL") func url() -> NSObject? { chosen.first.flatMap { NSURL.make(fileURLWithPath: $0) } }
    @ObjCMethod("filename") func filename() -> String? { chosen.first }
    /// Every path chosen, which AppKit's save panels answer too (one, or
    /// none): Xcode 3 asks any panel for these before -filename.
    @ObjCMethod("filenames") func filenames() -> NSObject { NSMutableArray.of(chosen.map { NSObject(objCReturnValue: $0.objCReturnValue()) }) }
    @ObjCMethod("directory") func directory() -> String? { directoryPath ?? defaultDirectory }
    @ObjCMethod("setDirectory:") func setDirectory(_ path: String?) { directoryPath = path }
    @ObjCMethod("directoryURL") func panelDirectoryURL() -> NSObject? { directory().flatMap { NSURL.make(fileURLWithPath: $0) } }
    @ObjCMethod("setDirectoryURL:")
    func setDirectoryURL(_ url: NSObject?) { directoryPath = url.flatMap { Send.object($0.objcObject, "path") }.map { String(objCArgument: $0) } }

    // MARK: Settings

    @ObjCMethod("nameFieldStringValue") func panelNameFieldStringValue() -> String { nameFieldStringValue }
    @ObjCMethod("setNameFieldStringValue:") func setNameFieldStringValue(_ value: String?) { nameFieldStringValue = value ?? "" }
    @ObjCMethod("message") func panelMessage() -> String { message }
    @ObjCMethod("setMessage:") func setMessage(_ message: String?) { self.message = message ?? "" }
    @ObjCMethod("prompt") func panelPrompt() -> String { prompt }
    @ObjCMethod("setPrompt:") func setPrompt(_ prompt: String?) { self.prompt = prompt ?? "" }
    @ObjCMethod("setNameFieldLabel:") func setNameFieldLabel(_ label: String?) {}

    /// File types by extension (UTIs are kept as they are).
    @ObjCMethod("allowedFileTypes") func panelAllowedFileTypes() -> NSObject? {
        allowedFileTypes.isEmpty ? nil : NSMutableArray.of(allowedFileTypes.map { NSObject(objCReturnValue: $0.objCReturnValue()) })
    }
    @ObjCMethod("setAllowedFileTypes:")
    func setAllowedFileTypes(_ types: NSObject?) {
        allowedFileTypes = types?.as(NSArray.self)?.elements.map(\.stringValue) ?? []
    }
    @ObjCMethod("allowedContentTypes")
    func allowedContentTypes() -> NSObject {
        if let contentTypes { return NSMutableArray.of(contentTypes) }
        guard let type = ObjCRuntime.registeredClassPair("UTType")?.cls else { return NSMutableArray.of([]) }
        return NSMutableArray.of(allowedFileTypes.compactMap { name -> NSObject? in
            let selector = name.contains(".") ? "typeWithIdentifier:" : "typeWithFilenameExtension:"
            return Send.object(type, selector, name.objCArgument()).map(NSObject.init)
        })
    }

    @ObjCMethod("setAllowedContentTypes:")
    func setAllowedContentTypes(_ types: NSObject?) {
        // The desktop chooser filters by extension. Keep the objects too:
        // a type with no preferred extension must still round-trip.
        let values = types?.as(NSArray.self)?.elements ?? []
        allowedFileTypes = values.compactMap { value in
            guard let ext = Send.object(value.objcObject, "preferredFilenameExtension") else { return nil }
            let name = String(objCArgument: ext)
            return name.isEmpty ? nil : name
        }
        contentTypes = values
    }
    @ObjCMethod("requiredFileType") func requiredFileType() -> String? { allowedFileTypes.first }
    @ObjCMethod("setRequiredFileType:")
    func setRequiredFileType(_ type: String?) { allowedFileTypes = type.map { $0.isEmpty ? [] : [$0] } ?? [] }
    @ObjCMethod("allowsOtherFileTypes") func panelAllowsOtherFileTypes() -> Bool { allowsOtherFileTypes }
    @ObjCMethod("setAllowsOtherFileTypes:") func setAllowsOtherFileTypes(_ value: Bool) { allowsOtherFileTypes = value }
    @ObjCMethod("setCanCreateDirectories:") func setCanCreateDirectories(_ value: Bool) {}
    @ObjCMethod("setCanSelectHiddenExtension:") func setCanSelectHiddenExtension(_ value: Bool) {}
    @ObjCMethod("setShowsHiddenFiles:") func setShowsHiddenFiles(_ value: Bool) {}
    @ObjCMethod("setExtensionHidden:") func setExtensionHidden(_ value: Bool) {}
    @ObjCMethod("isExtensionHidden") func isExtensionHidden() -> Bool { false }
    @ObjCMethod("setTreatsFilePackagesAsDirectories:") func setTreatsFilePackagesAsDirectories(_ value: Bool) {}
    @ObjCMethod("setShowsTagField:") func setShowsTagField(_ value: Bool) {}
    @ObjCMethod("isExpanded") func isExpanded() -> Bool { true }
    @ObjCMethod("accessoryView") func panelAccessoryView() -> NSObject? { accessory }
    @ObjCMethod("setAccessoryView:") func setAccessoryView(_ view: NSObject?) { accessory = view }
    @ObjCMethod("validateVisibleColumns") func validateVisibleColumns() {}
}

@ObjCClass("NSOpenPanel")
open class NSOpenPanel: NSSavePanel {
    var canChooseFiles = true
    var canChooseDirectories = false
    var allowsMultipleSelection = false

    // The desktop chooser only offers local files. Preserve the caller's
    // iCloud policies per panel even when no download or resolution is needed.
    private var downloadsUbiquitousContents = true
    private var resolvesUbiquitousConflicts = true

    @ObjCMethod("canDownloadUbiquitousContents")
    func canDownloadUbiquitousContents() -> Bool { downloadsUbiquitousContents }
    @ObjCMethod("setCanDownloadUbiquitousContents:")
    func setCanDownloadUbiquitousContents(_ value: Bool) { downloadsUbiquitousContents = value }
    @ObjCMethod("canResolveUbiquitousConflicts")
    func canResolveUbiquitousConflicts() -> Bool { resolvesUbiquitousConflicts }
    @ObjCMethod("setCanResolveUbiquitousConflicts:")
    func setCanResolveUbiquitousConflicts(_ value: Bool) { resolvesUbiquitousConflicts = value }

    @ObjCClassMethod("openPanel")
    static func openPanel() -> NSOpenPanel { NSOpenPanel(contentRect: CGRect(x: 0, y: 0, width: 480, height: 320), styleMask: 3, backing: 2, defer: true) }

    /// Folders for a panel that chooses only folders, or only packages
    /// (folders the app treats as files, as Xcode's projects). Files
    /// otherwise, of any type: the desktop's choosers choose files or
    /// folders, not both, and go into a folder rather than choosing it, so
    /// a file chosen in a package chooses the package (a project's
    /// project.pbxproj chooses the project).
    override var dialogKind: FileDialogs.Kind {
        (canChooseDirectories && !canChooseFiles) || choosesOnlyPackages ? .openFolders : .openFiles
    }

    /// The panel's packages and the app's.
    override var packageTypes: Set<String> {
        packageExtensions.union(Documents.declared.filter(\.isPackage).flatMap(\.extensions))
    }

    /// Whether every type the panel allows is a package.
    var choosesOnlyPackages: Bool {
        !allowedFileTypes.isEmpty && packageTypes.isSuperset(of: allowedFileTypes)
    }

    /// No filter when packages may be chosen, so their files show, nor
    /// for a type named as a UTI (com.apple.xcode.project), which no
    /// file name matches.
    override var filterTypes: [String] {
        dialogKind == .openFolders || !packageTypes.isDisjoint(with: allowedFileTypes)
            || allowedFileTypes.contains { $0.contains(".") && !$0.hasPrefix(".") } ? [] : allowedFileTypes
    }
    override var allowsMultiple: Bool { allowsMultipleSelection }

    @ObjCMethod("URLs") func urls() -> NSObject { NSMutableArray.of(chosen.compactMap { NSURL.make(fileURLWithPath: $0) }) }
    @ObjCMethod("canChooseFiles") func panelCanChooseFiles() -> Bool { canChooseFiles }
    @ObjCMethod("setCanChooseFiles:") func setCanChooseFiles(_ value: Bool) { canChooseFiles = value }
    @ObjCMethod("canChooseDirectories") func panelCanChooseDirectories() -> Bool { canChooseDirectories }
    @ObjCMethod("setCanChooseDirectories:") func setCanChooseDirectories(_ value: Bool) { canChooseDirectories = value }
    @ObjCMethod("allowsMultipleSelection") func panelAllowsMultipleSelection() -> Bool { allowsMultipleSelection }
    @ObjCMethod("setAllowsMultipleSelection:") func setAllowsMultipleSelection(_ value: Bool) { allowsMultipleSelection = value }
    @ObjCMethod("setResolvesAliases:") func setResolvesAliases(_ value: Bool) {}

    func setTypes(_ types: NSObject?) {
        if let types { setAllowedFileTypes(types) }
    }

    @ObjCMethod("runModalForTypes:")
    func runModal(forTypes types: NSObject?) -> Int {
        setTypes(types)
        return runChooser()
    }

    @ObjCMethod("runModalForDirectory:file:types:")
    func runModal(forDirectory directory: String?, file: String?, types: NSObject?) -> Int {
        setTypes(types)
        return runModal(forDirectory: directory, file: file)
    }

    /// The sheet of Mac OS X 10.5 and before: the delegate is sent
    /// -openPanelDidEnd:returnCode:contextInfo: (or the selector given).
    @ObjCMethod("beginSheetForDirectory:file:types:modalForWindow:modalDelegate:didEndSelector:contextInfo:")
    func beginSheet(forDirectory directory: String?, file: String?, types: NSObject?, modalFor window: NSWindow?, modalDelegate: NSObject?,
                    didEndSelector: ObjCSelector?, contextInfo: UnsafeMutableRawPointer?) {
        setTypes(types)
        if let directory { directoryPath = directory }
        presentSheet(over: window, modalDelegate: modalDelegate, didEndSelector: didEndSelector, contextInfo: contextInfo)
    }

    @ObjCMethod("beginForDirectory:file:types:modelessDelegate:didEndSelector:contextInfo:")
    func begin(forDirectory directory: String?, file: String?, types: NSObject?, modelessDelegate: NSObject?, didEndSelector: ObjCSelector?,
               contextInfo: UnsafeMutableRawPointer?) {
        beginSheet(forDirectory: directory, file: file, types: types, modalFor: nil, modalDelegate: modelessDelegate,
                   didEndSelector: didEndSelector, contextInfo: contextInfo)
    }
}
