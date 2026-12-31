import CPerryGeometry
import Glibc
import PerryObjCInterop

// The document architecture: NSDocument, a file's model and its windows, and
// NSDocumentController, which makes and keeps an app's documents from the
// document types its Info.plist declares (CFBundleDocumentTypes: type name,
// extensions, NSDocumentClass). Documents read and write through the
// subclass's readFromData:ofType:error: and dataOfType:error: (or the URL
// forms), show in the windows controllers its makeWindowControllers makes
// (by default one loading windowNibName with the document as owner), and
// are untitled until saved. Save and Open use the desktop chooser. Paths
// to open at launch come from PERRY_APPKIT_OPEN, joined by ":"; an app
// with no document types is given them through its delegate.

@ObjCWrapper("NSData")
class DocumentData: NSObject {
    @ObjCClassMethod("dataWithContentsOfFile:") static func contents(ofFile path: String) -> DocumentData?
    @ObjCMethod("writeToFile:atomically:") func write(toFile path: String, atomically: Bool) -> Bool
}

@ObjCWrapper("NSURL")
class DocumentURL: NSObject {
    @ObjCClassMethod("fileURLWithPath:") static func make(path: String) -> DocumentURL?
    @ObjCMethod("path") func path() -> String?
    @ObjCMethod("lastPathComponent") func lastPathComponent() -> String?
    @ObjCMethod("pathExtension") func pathExtension() -> String?
}

@ObjCWrapper("NSError")
class DocumentError: NSObject {
    @ObjCClassMethod("errorWithDomain:code:userInfo:") static func make(domain: String, code: Int, userInfo: NSObject?) -> DocumentError
}

extension NSObject {
    @ObjCMethod("readFromData:ofType:error:")
    func sendReadFromData(_ data: NSObject?, _ type: String?, _ error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Bool
    @ObjCMethod("dataOfType:error:")
    func sendDataOfType(_ type: String?, _ error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> NSObject?
    @ObjCMethod("fileWrapperOfType:error:")
    func sendFileWrapperOfType(_ type: String?, _ error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> NSObject?
    @ObjCMethod("writeToURL:options:originalContentsURL:error:")
    func sendWriteWrapper(_ url: NSObject?, _ options: UInt, _ original: NSObject?, _ error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Bool
    @ObjCMethod("readFromURL:ofType:error:")
    func sendReadFromURL(_ url: NSObject?, _ type: String?, _ error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Bool
    @ObjCMethod("writeToURL:ofType:error:")
    func sendWriteToURL(_ url: NSObject?, _ type: String?, _ error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Bool
    @ObjCMethod("groupingLevel") func sendUndoGroupingLevel() -> Int
    @ObjCMethod("updateChangeCount:") func sendChangeCount(_ change: Int)
    @ObjCMethod("init") func sendInit() -> NSObject?
    @ObjCMethod("initWithType:error:")
    func sendInitWithType(_ type: String?, _ error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> NSObject?
    @ObjCMethod("makeWindowControllers") func sendMakeWindowControllers()
    @ObjCMethod("showWindows") func sendShowWindows()
    @ObjCMethod("windowControllerDidLoadNib:") func sendWindowControllerDidLoadNib(_ controller: NSObject?)
    @ObjCMethod("windowControllerWillLoadNib:") func sendWindowControllerWillLoadNib(_ controller: NSObject?)
    @ObjCMethod("addWindowController:") func sendAddWindowController(_ controller: NSObject?)
    @ObjCMethod("displayName") func sendDisplayName() -> String
    @ObjCMethod("windowNibName") func sendWindowNibName() -> String?

    // A document controller's steps, sent so a subclass's overrides run
    // (Interface Builder's keeps its own document types).
    @ObjCMethod("typeForContentsOfURL:error:")
    func sendTypeForContentsOfURL(_ url: NSObject?, _ error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> String?
    @ObjCMethod("makeDocumentWithContentsOfURL:ofType:error:")
    func sendMakeDocument(_ url: NSObject?, _ type: String?, _ error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> NSObject?
    @ObjCMethod("makeUntitledDocumentOfType:error:")
    func sendMakeUntitledDocument(_ type: String?, _ error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> NSObject?
    @ObjCMethod("documentForURL:") func sendDocumentForURL(_ url: NSObject?) -> NSObject?
    @ObjCMethod("addDocument:") func sendAddDocument(_ document: NSObject?)
    @ObjCMethod("defaultType") func sendDefaultType() -> String?
    @ObjCMethod("documentClassForType:") func sendDocumentClassForType(_ type: String?) -> ObjCClass?
}

/// A document type from the Info.plist.
struct DocumentType {
    var legacyName: String
    var contentTypes: [String]
    var extensions: [String]
    var className: String
    var role: String
    /// A folder the app treats as one file (LSTypeIsPackage).
    var isPackage = false

    var name: String { contentTypes.first ?? legacyName }

    func matches(_ type: String?) -> Bool {
        guard let type else { return false }
        return type == legacyName || contentTypes.contains(type)
    }
}

@ObjCClass("NSDocument")
open class NSDocument: NSObject {
    var fileURL: NSObject?
    private var modificationDate: NSObject?
    var fileType: String?
    var customDisplayName: String?
    var changeCount = 0
    var controllers: [NSWindowController] = []
    var undoManager: NSObject?
    private var documentPrintInfo: NSObject?
    var draft = false
    var closed = false

    // An activity can itself request file access. Each queue serializes
    // its own blocks until the client invokes the supplied completion.
    private final class AccessQueue {
        private var busy = false
        private var pending: [ObjCBlock] = []
        private var insideSynchronousAccess = false

        func perform(_ body: ObjCBlock, wait: Bool) {
            guard Dispatch.isMainThread else {
                let start = { self.perform(body, wait: wait) }
                return wait ? Dispatch.onMainAndWait(start) : Dispatch.onMain(start)
            }
            if wait {
                while busy { RunLoop.run(for: 0.01) }
            } else if busy {
                pending.append(body)
                return
            }
            busy = true
            let completion = Blocks.make { _, _ in
                if Dispatch.isMainThread { self.finish() }
                else { Dispatch.onMain { self.finish() } }
            }
            Blocks.call(body, completion)
        }

        func sync(_ body: @escaping () -> Void) {
            guard Dispatch.isMainThread else { return Dispatch.onMainAndWait { self.sync(body) } }
            if insideSynchronousAccess { return body() }
            while busy { RunLoop.run(for: 0.01) }
            busy = true
            insideSynchronousAccess = true
            body()
            insideSynchronousAccess = false
            finish()
        }

        private func finish() {
            busy = false
            if !pending.isEmpty { perform(pending.removeFirst(), wait: false) }
        }
    }

    private let fileAccess = AccessQueue()
    private let activities = AccessQueue()

    @ObjCMethod("performSynchronousFileAccessUsingBlock:")
    final func performSynchronousFileAccess(_ body: ObjCBlock?) {
        if let body { fileAccess.sync { Blocks.call(body) } }
    }

    @ObjCMethod("performAsynchronousFileAccessUsingBlock:")
    final func performAsynchronousFileAccess(_ body: ObjCBlock?) {
        if let body { fileAccess.perform(body, wait: false) }
    }

    @ObjCMethod("performActivityWithSynchronousWaiting:usingBlock:")
    final func performActivity(wait: Bool, using body: ObjCBlock?) {
        if let body { activities.perform(body, wait: wait) }
    }

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("willPresentError:")
    func willPresentError(_ error: NSObject?) -> NSObject? { error }

    @ObjCMethod("presentError:")
    func presentError(_ error: NSObject?) -> Bool {
        let presented = Send.object(objcObject, "willPresentError:", error?.objcObject)
        return Send.bool(NSDocumentController.shared().objcObject, "presentError:", presented)
    }

    // The other initializers send -init, as AppKit's do, so a subclass's
    // runs (Xcode's file documents set their flags there, among them that
    // the document is of a file on disk, without which Save asks for a
    // name).

    @ObjCMethod("initWithType:error:")
    func initialize(type: String?, error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> NSObject? {
        guard let document = sendInit()?.as(NSDocument.self) else { return nil }
        document.fileType = type
        return document
    }

    /// A document of a file, as documents before Mac OS X 10.4 were made
    /// (Xcode's editor's): its path and type, read through -readFromFile:
    /// ofType: (or -readFromURL:ofType:error:); none if it can't be read.
    @ObjCMethod("initWithContentsOfFile:ofType:")
    func initialize(contentsOfFile path: String?, ofType type: String?) -> NSObject? {
        initialize(contentsOfURL: path.flatMap { DocumentURL.make(path: $0) }, ofType: type)
    }

    @ObjCMethod("initWithContentsOfURL:ofType:")
    func initialize(contentsOfURL url: NSObject?, ofType type: String?) -> NSObject? {
        guard let url, let document = sendInit()?.as(NSDocument.self) else { return nil }
        document.fileURL = url
        document.fileType = type
        guard NSDocumentController.read(document, url, type, nil) else { return nil }
        return document
    }

    // MARK: Class properties

    @ObjCClassMethod("autosavesInPlace") class func autosavesInPlace() -> Bool { false }
    @ObjCClassMethod("autosavesDrafts") class func autosavesDrafts() -> Bool { false }
    @ObjCClassMethod("preservesVersions") class func preservesVersions() -> Bool { false }
    @ObjCClassMethod("canConcurrentlyReadDocumentsOfType:") class func canConcurrentlyRead(ofType type: String?) -> Bool { false }
    @ObjCClassMethod("isNativeType:") class func isNativeType(_ type: String?) -> Bool { true }
    @ObjCClassMethod("readableTypes") class func readableTypes() -> NSObject { Documents.types(className: className()) }
    @ObjCClassMethod("writableTypes") class func writableTypes() -> NSObject { Documents.types(className: className()) }
    private class func className() -> String { objCClassName }

    // MARK: Properties

    @ObjCMethod("fileURL") func documentFileURL() -> NSObject? { fileURL }
    @ObjCMethod("setFileURL:")
    func setFileURL(_ url: NSObject?) {
        fileURL = url
        synchronizeWindowTitles()
    }
    /// The file as a path, as documents before Mac OS X 10.4 kept it.
    @ObjCMethod("fileName") func fileName() -> String? { fileURL?.unsafeCast(to: DocumentURL.self).path() }
    @ObjCMethod("setFileName:")
    func setFileName(_ path: String?) {
        setFileURL(path.flatMap { DocumentURL.make(path: $0) })
    }
    @ObjCMethod("fileType") func documentFileType() -> String? { fileType }
    @ObjCMethod("setFileType:") func setFileType(_ type: String?) { fileType = type }
    @ObjCMethod("fileModificationDate") func fileModificationDate() -> NSObject? { modificationDate }
    @ObjCMethod("setFileModificationDate:") func setFileModificationDate(_ date: NSObject?) { modificationDate = date }
    /// AppKit identifies a document by its display name in the
    /// application's orderedDocuments collection.
    @ObjCMethod("objectSpecifier")
    func objectSpecifier() -> NSObject? {
        typealias Object = UnsafeMutableRawPointer
        typealias Make = @convention(c) (Object, UnsafeRawPointer, Object?, Object?, Object?, Object?) -> Object?
        guard let allocated = Send.object(Classes.named("NSNameSpecifier")?.pointer, "alloc") else { return nil }
        let description = Send.object(Classes.named("NSScriptClassDescription")?.pointer,
                                      "classDescriptionForClass:", NSApplication.objCClass.pointer)
        let selector = ObjCRuntime.selector("initWithContainerClassDescription:containerSpecifier:key:name:")
        let make = unsafeBitCast(ObjCRuntime.msgSend, to: Make.self)
        guard let specifier = make(allocated, selector, description, nil,
                                   "orderedDocuments".objCArgument(), sendDisplayName().objCArgument()) else { return nil }
        return NSObject(objcObject: specifier, ownership: .adopt)
    }

    @ObjCMethod("displayName") func displayName() -> String {
        if let customDisplayName { return customDisplayName }
        if let name = (fileURL.map { $0.unsafeCast(to: DocumentURL.self) })?.lastPathComponent() { return name }
        return "Untitled"
    }
    @ObjCMethod("setDisplayName:")
    func setDisplayName(_ name: String?) {
        customDisplayName = name
        synchronizeWindowTitles()
    }
    @ObjCMethod("isDraft") func isDraft() -> Bool { draft }
    @ObjCMethod("setDraft:") func setDraft(_ value: Bool) { draft = value }
    @ObjCMethod("isInViewingMode") func isInViewingMode() -> Bool { false }
    @ObjCMethod("isEntireFileLoaded") func isEntireFileLoaded() -> Bool { true }
    @ObjCMethod("autosavingFileType") func autosavingFileType() -> String? { fileType }
    @ObjCMethod("autosavesInPlace") func instanceAutosavesInPlace() -> Bool { Send.bool(ObjCRuntime.classObject(type(of: self).objCClassName), "autosavesInPlace") }
    @ObjCMethod("hasUnautosavedChanges") func hasUnautosavedChanges() -> Bool { changeCount != 0 }

    @ObjCMethod("autosaveWithImplicitCancellability:completionHandler:")
    final func autosave(implicitlyCancellable: Bool, completion: ObjCBlock?) {
        var error: UnsafeMutableRawPointer?
        if Send.bool(objcObject, "hasUnautosavedChanges") {
            // Only write the original for documents opting into in-place saves.
            // Drafts and separate recovery files need a different destination.
            var saved = false
            fileAccess.sync {
                guard Send.bool(self.objcObject, "autosavesInPlace"), let fileURL = self.fileURL, let fileType = self.fileType else { return }
                saved = unsafeBitCast(ObjCRuntime.msgSend, to: URLSaver.self)(
                    self.objcObject, ObjCRuntime.selector("saveToURL:ofType:forSaveOperation:error:"),
                    fileURL.objcObject, fileType.objCArgument(), 4, &error)
            }
            if !saved && error == nil {
                error = DocumentError.make(domain: "NSCocoaErrorDomain", code: 512, userInfo: nil).objcObject
            }
        }
        if let completion { Blocks.call(completion, error) }
    }

    @ObjCMethod("isDocumentEdited") func isDocumentEdited() -> Bool { changeCount != 0 }
    @ObjCMethod("updateChangeCount:") func updateChangeCount(_ change: Int) {
        // NSChangeDone 0, NSChangeUndone 1, NSChangeCleared 2, NSChangeRedone 5.
        switch change {
        case 0, 5: changeCount += 1
        case 1: changeCount = max(changeCount - 1, 0)
        case 2: changeCount = 0
        default: break
        }
    }
    @ObjCMethod("undoManager") func documentUndoManager() -> NSObject? {
        if undoManager == nil,
           let object = Send.object(Send.object(ObjCRuntime.classObject("NSUndoManager"), "alloc"), "init") {
            setUndoManager(NSObject(objcObject: object, ownership: .adopt))
        }
        return undoManager
    }

    private static let undoNotifications = [
        ("NSUndoManagerWillCloseUndoGroupNotification", "_perryDocumentWillCloseUndoGroup:"),
        ("NSUndoManagerDidUndoChangeNotification", "_perryDocumentDidUndo:"),
        ("NSUndoManagerDidRedoChangeNotification", "_perryDocumentDidRedo:")
    ]

    @ObjCMethod("setUndoManager:") func setUndoManager(_ manager: NSObject?) {
        guard undoManager?.objcObject != manager?.objcObject else { return }
        let center = NSNotificationCenter.defaultCenter()
        for (name, selector) in Self.undoNotifications {
            if let undoManager { center.removeObserver(self, name: name, object: undoManager) }
            if let manager { center.addObserver(self, selector: ObjCSelector(selector), name: name, object: manager) }
        }
        undoManager = manager
    }

    // Older document subclasses inspect the open group in updateChangeCount:.
    @ObjCMethod("_perryDocumentWillCloseUndoGroup:")
    func willCloseUndoGroup(_ notification: NSNotification) {
        guard let manager = undoManager, manager.sendUndoGroupingLevel() == 1,
              !Send.bool(manager.objcObject, "isUndoing"), !Send.bool(manager.objcObject, "isRedoing") else { return }
        sendChangeCount(0)
    }

    @ObjCMethod("_perryDocumentDidUndo:")
    func didUndo(_ notification: NSNotification) { sendChangeCount(1) }

    @ObjCMethod("_perryDocumentDidRedo:")
    func didRedo(_ notification: NSNotification) { sendChangeCount(5) }

    @ObjCMethod("hasUndoManager") func hasUndoManager() -> Bool { true }
    @ObjCMethod("setHasUndoManager:") func setHasUndoManager(_ value: Bool) {}
    @ObjCMethod("printInfo")
    func printInfo() -> NSObject? {
        if let documentPrintInfo { return documentPrintInfo }
        let info = NSPrintInfo(dictionary: NSPrintInfo.sharedPrintInfo().dictionary())
        documentPrintInfo = info
        return info
    }

    @ObjCMethod("setPrintInfo:") func setPrintInfo(_ info: NSObject?) { documentPrintInfo = info }

    // MARK: Windows

    /// Let each attached controller invalidate its own state without loading
    /// a window or marking the document contents as edited.
    @ObjCMethod("invalidateRestorableState")
    func invalidateRestorableState() {
        for controller in controllers {
            Send.void(controller.objcObject, "invalidateRestorableState")
        }
    }

    private func synchronizeWindowTitles() {
        for controller in controllers {
            Send.void(controller.objcObject, "synchronizeWindowTitleWithDocumentName")
        }
    }

    @ObjCMethod("windowNibName") func windowNibName() -> String? { nil }
    @ObjCMethod("windowControllers") func windowControllers() -> NSObject { NSMutableArray.of(controllers.map { NSObject($0.objcObject) }) }
    // The controller's document is set by -setDocument:, sent so a
    // subclass's runs, as AppKit's does (Xcode's file editors install the
    // document's text there).
    @ObjCMethod("addWindowController:") func addWindowController(_ controller: NSObject?) {
        guard let controller = controller?.as(NSWindowController.self), !controllers.contains(where: { $0 === controller }) else { return }
        controllers.append(controller)
        if controller.document !== self { Send.void(controller.objcObject, "setDocument:", objcObject) }
    }
    @ObjCMethod("removeWindowController:") func removeWindowController(_ controller: NSObject?) {
        guard let controller = controller?.as(NSWindowController.self) else { return }
        controllers.removeAll { $0 === controller }
        if controller.document === self { Send.void(controller.objcObject, "setDocument:", nil) }
    }
    @ObjCMethod("makeWindowControllers") func makeWindowControllers() {
        let nibName = self.sendWindowNibName()
        Trace.log("documents: makeWindowControllers nib \(nibName ?? "nil")")
        guard let name = nibName else { return }
        let cls = ObjCRuntime.classObject("NSWindowController")
        let controller = Send.object(cls, "alloc").flatMap { allocated in
            typealias F = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?
            return unsafeBitCast(ObjCRuntime.msgSend, to: F.self)(allocated, ObjCRuntime.selector("initWithWindowNibName:owner:"), name.objCArgument(), objcObject)
        }
        Trace.log("documents: nib \(name), controller \(controller.map { "\($0)" } ?? "nil")")
        if let controller { Send.void(objcObject, "addWindowController:", controller) }
    }
    @ObjCMethod("showWindows") func showWindows() {
        for controller in controllers { Send.void(controller.objcObject, "showWindow:", objcObject) }
    }
    /// The first controller's window, loaded now if it isn't yet: programs ask
    /// for it to have their nib loaded.
    @ObjCMethod("windowForSheet") func windowForSheet() -> NSWindow? {
        controllers.first.flatMap { Send.object($0.objcObject, "window") }.flatMap { NSObject($0).as(NSWindow.self) }
    }
    @ObjCMethod("windowControllerWillLoadNib:") func windowControllerWillLoadNib(_ controller: NSObject?) {}
    @ObjCMethod("windowControllerDidLoadNib:") func windowControllerDidLoadNib(_ controller: NSObject?) {}
    @ObjCMethod("setWindow:") func setWindow(_ window: NSWindow?) {}

    // MARK: Reading and writing

    /// The file's contents, through -readFromFileWrapper:ofType:error: when
    /// the document's class reads file wrappers (Interface Builder's do),
    /// else -readFromData:ofType:error:, as AppKit reads them.
    @ObjCMethod("readFromURL:ofType:error:")
    func read(from url: NSObject?, type: String?, error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Bool {
        if Methods.overrides(objcObject, "readFromFileWrapper:ofType:error:", of: NSDocument.objCClass.pointer) {
            typealias Make = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer?, UInt,
                                             UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> UnsafeMutableRawPointer?
            typealias Read = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?,
                                             UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Bool
            guard let allocated = Send.object(Classes.named("NSFileWrapper")?.pointer, "alloc"),
                  let wrapper = unsafeBitCast(ObjCRuntime.msgSend, to: Make.self)(allocated, ObjCRuntime.selector("initWithURL:options:error:"),
                                                                                    url?.objcObject, 0, error) else { return false }
            defer { ObjCRuntime.release(wrapper) }
            return unsafeBitCast(ObjCRuntime.msgSend, to: Read.self)(objcObject, ObjCRuntime.selector("readFromFileWrapper:ofType:error:"),
                                                                      wrapper, type?.objCArgument(), error)
        }
        guard let path = url?.unsafeCast(to: DocumentURL.self).path(), let data = DocumentData.contents(ofFile: path) else {
            // NSFileReadNoSuchFileError.
            error?.pointee = DocumentError.make(domain: "NSCocoaErrorDomain", code: 260, userInfo: nil).objcObject
            return false
        }
        return self.sendReadFromData(data, type, error)
    }

    /// Reading a file by path, before Mac OS X 10.4: the file's contents.
    @ObjCMethod("readFromFile:ofType:")
    func read(fromFile path: String?, type: String?) -> Bool {
        read(from: path.flatMap { DocumentURL.make(path: $0) }, type: type, error: nil)
    }

    /// A regular file's contents, through -readFromData:ofType:error:.
    @ObjCMethod("readFromFileWrapper:ofType:error:")
    func read(fromFileWrapper wrapper: NSObject?, type: String?, error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Bool {
        guard let wrapper, Send.bool(wrapper.objcObject, "isRegularFile"), let data = Send.object(wrapper.objcObject, "regularFileContents") else {
            // NSFileReadUnknownError.
            error?.pointee = DocumentError.make(domain: "NSCocoaErrorDomain", code: 256, userInfo: nil).objcObject
            return false
        }
        return self.sendReadFromData(NSObject(data), type, error)
    }

    @ObjCMethod("readFromData:ofType:error:")
    func read(fromData data: NSObject?, type: String?, error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Bool {
        // NSFeatureUnsupportedError.
        error?.pointee = DocumentError.make(domain: "NSCocoaErrorDomain", code: 3328, userInfo: nil).objcObject
        return false
    }

    @ObjCMethod("dataOfType:error:")
    func data(ofType type: String?, error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> NSObject? {
        error?.pointee = DocumentError.make(domain: "NSCocoaErrorDomain", code: 3328, userInfo: nil).objcObject
        return nil
    }

    @ObjCMethod("fileWrapperOfType:error:")
    func fileWrapper(ofType type: String?, error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> NSObject? {
        guard let data = sendDataOfType(type, error),
              let allocated = Send.object(Classes.named("NSFileWrapper")?.pointer, "alloc"),
              let wrapper = Send.object(allocated, "initRegularFileWithContents:", data.objcObject) else { return nil }
        return NSObject(objcObject: wrapper, ownership: .adopt)
    }

    /// Whether the document's class has its own method for a selector.
    private func overrides(_ selector: String) -> Bool {
        Methods.overrides(objcObject, selector, of: NSDocument.objCClass.pointer)
    }

    private typealias URLError = UnsafeMutablePointer<UnsafeMutableRawPointer?>?
    private typealias PathWriter = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Bool
    private typealias PathSaver = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, Int) -> Bool
    private typealias OriginalSaver = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?,
                                                      UnsafeMutableRawPointer?, Int) -> Bool
    private typealias LegacyURLWriter = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer?,
                                                         UnsafeMutableRawPointer?, Int) -> Bool
    private typealias SavePanelRunner = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, Int, UnsafeMutableRawPointer?,
                                                        UnsafeRawPointer?, UnsafeMutableRawPointer?) -> Void
    private typealias SaveWithDelegate = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer?,
                                                         UnsafeMutableRawPointer?, Int, UnsafeMutableRawPointer?,
                                                         UnsafeRawPointer?, UnsafeMutableRawPointer?) -> Void
    private typealias URLSaver = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?,
                                                 Int, URLError) -> Bool
    private typealias OriginalURLSaver = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?,
                                                         Int, UnsafeMutableRawPointer?, URLError) -> Bool

    private func path(_ url: NSObject?) -> String? { url?.unsafeCast(to: DocumentURL.self).path() }

    private func write(_ data: NSObject?, toFile path: String?, error: URLError) -> Bool {
        guard let data, let path, data.unsafeCast(to: DocumentData.self).write(toFile: path, atomically: true) else {
            // NSFileWriteUnknownError.
            if error?.pointee == nil { error?.pointee = DocumentError.make(domain: "NSCocoaErrorDomain", code: 512, userInfo: nil).objcObject }
            return false
        }
        return true
    }

    /// The document's contents to a file: through -writeToFile:ofType: when
    /// the class has its own (a document from before Mac OS X 10.4, as
    /// Xcode's are), then a custom file wrapper, else -dataOfType:error:.
    @ObjCMethod("writeToURL:ofType:error:")
    func write(to url: NSObject?, type: String?, error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Bool {
        if overrides("writeToFile:ofType:"), let path = path(url) {
            return unsafeBitCast(ObjCRuntime.msgSend, to: PathWriter.self)(objcObject, ObjCRuntime.selector("writeToFile:ofType:"),
                                                                            path.objCArgument(), type?.objCArgument())
        }
        if overrides("fileWrapperOfType:error:") {
            Trace.log("documents: requesting file wrapper for \(type ?? "nil")")
            guard let wrapper = self.sendFileWrapperOfType(type, error) else {
                if error?.pointee == nil { error?.pointee = DocumentError.make(domain: "NSCocoaErrorDomain", code: 512, userInfo: nil).objcObject }
                return false
            }
            Trace.log("documents: writing wrapper to \(path(url) ?? "nil")")
            // NSFileWrapperWritingAtomic. A document may return a directory
            // wrapper for a package or a regular file for a flat document.
            return wrapper.sendWriteWrapper(url, 1, fileURL, error)
        }
        return write(self.sendDataOfType(type, error), toFile: path(url), error: error)
    }

    /// As -writeToURL:ofType:error:, or through -writeToFile:ofType:
    /// originalFile:saveOperation: when the class has its own.
    @ObjCMethod("writeToURL:ofType:forSaveOperation:originalContentsURL:error:")
    func write(to url: NSObject?, type: String?, operation: Int, original: NSObject?, error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Bool {
        if overrides("writeToFile:ofType:originalFile:saveOperation:"), let path = path(url) {
            return unsafeBitCast(ObjCRuntime.msgSend, to: OriginalSaver.self)(
                objcObject, ObjCRuntime.selector("writeToFile:ofType:originalFile:saveOperation:"),
                path.objCArgument(), type?.objCArgument(), self.path(original)?.objCArgument(), operation)
        }
        if overrides("writeToURL:ofType:forSaveOperation:") {
            return unsafeBitCast(ObjCRuntime.msgSend, to: LegacyURLWriter.self)(
                objcObject, ObjCRuntime.selector("writeToURL:ofType:forSaveOperation:"),
                url?.objcObject, type?.objCArgument(), operation)
        }
        return self.sendWriteToURL(url, type, error)
    }

    @ObjCMethod("writeSafelyToURL:ofType:forSaveOperation:error:")
    func writeSafely(to url: NSObject?, type: String?, operation: Int, error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Bool {
        unsafeBitCast(ObjCRuntime.msgSend, to: OriginalURLSaver.self)(
            objcObject, ObjCRuntime.selector("writeToURL:ofType:forSaveOperation:originalContentsURL:error:"),
            url?.objcObject, type?.objCArgument(), operation, fileURL?.objcObject, error)
    }

    /// Saves to a file and, unless it's a copy (NSSaveToOperation), makes it
    /// the document's file with no changes to save. A class with its own
    /// -writeWithBackupToFile:ofType:saveOperation: saves through that.
    @ObjCMethod("saveToURL:ofType:forSaveOperation:error:")
    func save(to url: NSObject?, type: String?, operation: Int, error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Bool {
        Trace.log("documents: saving \(type ?? "nil") at \(path(url) ?? "nil")")
        let saved: Bool
        if overrides("writeWithBackupToFile:ofType:saveOperation:"), let path = path(url) {
            saved = unsafeBitCast(ObjCRuntime.msgSend, to: PathSaver.self)(
                objcObject, ObjCRuntime.selector("writeWithBackupToFile:ofType:saveOperation:"), path.objCArgument(), type?.objCArgument(), operation)
        } else {
            saved = unsafeBitCast(ObjCRuntime.msgSend, to: URLSaver.self)(
                objcObject, ObjCRuntime.selector("writeSafelyToURL:ofType:forSaveOperation:error:"),
                url?.objcObject, type?.objCArgument(), operation, error)
        }
        guard saved else { return false }
        if operation != 2 {
            Send.void(objcObject, "setFileURL:", url?.objcObject)
            Send.void(objcObject, "setFileType:", type?.objCArgument())
            // NSChangeCleared, sent so a subclass's runs.
            sendChangeCount(2)
        }
        return true
    }

    // Saving by path, as documents did before Mac OS X 10.4: each step the
    // next one down, for a class that sends them to super.

    @ObjCMethod("writeWithBackupToFile:ofType:saveOperation:")
    func writeWithBackup(toFile path: String?, type: String?, operation: Int) -> Bool {
        unsafeBitCast(ObjCRuntime.msgSend, to: OriginalSaver.self)(
            objcObject, ObjCRuntime.selector("writeToFile:ofType:originalFile:saveOperation:"),
            path?.objCArgument(), type?.objCArgument(), self.path(fileURL)?.objCArgument(), operation)
    }

    @ObjCMethod("writeToFile:ofType:originalFile:saveOperation:")
    func write(toFile path: String?, type: String?, originalFile: String?, operation: Int) -> Bool {
        unsafeBitCast(ObjCRuntime.msgSend, to: PathWriter.self)(objcObject, ObjCRuntime.selector("writeToFile:ofType:"),
                                                                 path?.objCArgument(), type?.objCArgument())
    }

    @ObjCMethod("writeToFile:ofType:")
    func write(toFile path: String?, type: String?) -> Bool {
        if overrides("dataRepresentationOfType:") {
            typealias Representation = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?
            let data = unsafeBitCast(ObjCRuntime.msgSend, to: Representation.self)(objcObject, ObjCRuntime.selector("dataRepresentationOfType:"),
                                                                                    type?.objCArgument())
            return write(data.map { NSObject($0) }, toFile: path, error: nil)
        }
        var error: UnsafeMutableRawPointer?
        return write(self.sendDataOfType(type, &error), toFile: path, error: nil)
    }

    @ObjCMethod("dataRepresentationOfType:") func dataRepresentation(ofType type: String?) -> NSObject? { nil }
    @ObjCMethod("keepBackupFile") func keepBackupFile() -> Bool { false }
    @ObjCMethod("fileAttributesToWriteToFile:ofType:saveOperation:")
    func fileAttributes(toFile path: String?, type: String?, operation: Int) -> NSObject? { nil }

    @ObjCMethod("prepareSavePanel:") func prepareSavePanel(_ panel: NSObject?) -> Bool { true }
    @ObjCMethod("fileNameExtensionWasHiddenInLastRunSavePanel")
    func fileNameExtensionWasHiddenInLastRunSavePanel() -> Bool { false }

    @ObjCMethod("writableTypesForSaveOperation:")
    func writableTypes(for operation: Int) -> NSObject {
        Documents.types(className: type(of: self).objCClassName)
    }

    @ObjCMethod("fileNameExtensionForType:saveOperation:")
    func fileNameExtension(for type: String?, operation: Int) -> String? {
        guard let entry = Documents.declared.first(where: { $0.matches(type) }) else { return nil }
        if let ext = entry.extensions.first(where: { !$0.isEmpty && $0 != "*" }) { return ext }
        guard let type, entry.contentTypes.contains(type),
              let symbol = NSWorkspace.typesFunction("_UTTypeCopyPreferredTagWithClass") else { return nil }
        typealias Tag = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?
        guard let tag = unsafeBitCast(symbol, to: Tag.self)(type.objCArgument(), "public.filename-extension".objCArgument()) else { return nil }
        defer { ObjCRuntime.release(tag) }
        return String(objCArgument: tag)
    }

    private func notifySave(_ delegate: NSObject?, selector: ObjCSelector?, saved: Bool, context: UnsafeMutableRawPointer?) {
        guard let delegate, let selector else { return }
        typealias DidSave = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer, Bool,
                                           UnsafeMutableRawPointer?) -> Void
        unsafeBitCast(ObjCRuntime.msgSend, to: DidSave.self)(delegate.objcObject, selector.pointer, objcObject, saved, context)
    }

    private func requestSave(to url: NSObject, type: String?, operation: Int, delegate: NSObject?,
                             selector: ObjCSelector?, context: UnsafeMutableRawPointer?) {
        unsafeBitCast(ObjCRuntime.msgSend, to: SaveWithDelegate.self)(
            objcObject, ObjCRuntime.selector("saveToURL:ofType:forSaveOperation:delegate:didSaveSelector:contextInfo:"),
            url.objcObject, type?.objCArgument(), operation, delegate?.objcObject, selector?.pointer, context)
    }

    private func requestSavePanel(operation: Int, delegate: NSObject?, selector: ObjCSelector?, context: UnsafeMutableRawPointer?) {
        unsafeBitCast(ObjCRuntime.msgSend, to: SavePanelRunner.self)(
            objcObject, ObjCRuntime.selector("runModalSavePanelForSaveOperation:delegate:didSaveSelector:contextInfo:"),
            operation, delegate?.objcObject, selector?.pointer, context)
    }

    @ObjCMethod("runModalSavePanelForSaveOperation:delegate:didSaveSelector:contextInfo:")
    func runSavePanel(for operation: Int, delegate: NSObject?, didSave selector: ObjCSelector?, context: UnsafeMutableRawPointer?) {
        typealias WritableTypes = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, Int) -> UnsafeMutableRawPointer?
        let types = unsafeBitCast(ObjCRuntime.msgSend, to: WritableTypes.self)(
            objcObject, ObjCRuntime.selector("writableTypesForSaveOperation:"), operation)
        let writable = types.flatMap { NSObject($0).as(NSArray.self) }?.elements.map(\.stringValue) ?? []
        let currentType = fileType
        let chosenType = currentType.flatMap { writable.contains($0) ? $0 : nil } ?? writable.first ?? currentType
        let panel = NSSavePanel.savePanel()
        panel.nameFieldStringValue = self.sendDisplayName()
        if let extensionName = fileNameExtension(for: chosenType, operation: operation) {
            panel.allowedFileTypes = [extensionName]
        }
        if let path = fileName(), let slash = path.lastIndex(of: "/") {
            panel.directoryPath = String(path[..<slash])
        }
        guard Send.bool(objcObject, "prepareSavePanel:", panel.objcObject) else {
            notifySave(delegate, selector: selector, saved: false, context: context)
            return
        }

        panel.present(over: windowForSheet()) { response in
            guard response == 1, let url = panel.url() else {
                self.notifySave(delegate, selector: selector, saved: false, context: context)
                return
            }
            self.requestSave(to: url, type: chosenType, operation: operation, delegate: delegate, selector: selector, context: context)
        }
    }

    @ObjCMethod("saveToURL:ofType:forSaveOperation:delegate:didSaveSelector:contextInfo:")
    func save(to url: NSObject?, type: String?, operation: Int, delegate: NSObject?,
              didSave selector: ObjCSelector?, context: UnsafeMutableRawPointer?) {
        var error: UnsafeMutableRawPointer?
        let saved = url.map {
            unsafeBitCast(ObjCRuntime.msgSend, to: URLSaver.self)(
                objcObject, ObjCRuntime.selector("saveToURL:ofType:forSaveOperation:error:"),
                $0.objcObject, type?.objCArgument(), operation, &error)
        } ?? false
        if !saved, let error { _ = Send.bool(objcObject, "presentError:", error) }
        notifySave(delegate, selector: selector, saved: saved, context: context)
    }

    @ObjCMethod("saveDocumentWithDelegate:didSaveSelector:contextInfo:")
    func saveDocument(delegate: NSObject?, didSave selector: ObjCSelector?, context: UnsafeMutableRawPointer?) {
        if let fileURL, let fileType {
            requestSave(to: fileURL, type: fileType, operation: 0, delegate: delegate, selector: selector, context: context)
        } else {
            requestSavePanel(operation: 1, delegate: delegate, selector: selector, context: context)
        }
    }

    @ObjCMethod("saveDocument:") func saveDocument(_ sender: NSObject?) {
        typealias Save = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer?,
                                         UnsafeRawPointer?, UnsafeMutableRawPointer?) -> Void
        unsafeBitCast(ObjCRuntime.msgSend, to: Save.self)(
            objcObject, ObjCRuntime.selector("saveDocumentWithDelegate:didSaveSelector:contextInfo:"), nil, nil, nil)
    }
    @ObjCMethod("saveDocumentAs:") func saveDocumentAs(_ sender: NSObject?) {
        requestSavePanel(operation: 1, delegate: nil, selector: nil, context: nil)
    }

    @ObjCMethod("saveDocumentTo:") func saveDocumentTo(_ sender: NSObject?) {
        requestSavePanel(operation: 2, delegate: nil, selector: nil, context: nil)
    }
    // A format change can arrive as NSAutosaveInPlaceOperation with
    // the old URL and a new type. Keep the original, reserve a sibling
    // without replacing existing files, and retarget subsequent saves.
    private func saveConversion(path: String, type: String, ext: String,
                                error: UnsafeMutablePointer<UnsafeMutableRawPointer?>) -> Bool {
        guard !ext.isEmpty, !ext.contains("/"), !ext.utf8.contains(0) else { return false }
        let name = path.split(separator: "/").last ?? ""
        let stem = name.lastIndex(of: ".").map { String(path[..<$0]) } ?? path
        for number in 1...1000 {
            let suffix = number == 1 ? "" : " \(number)"
            let target = stem + suffix + "." + ext
            guard let destination = DocumentURL.make(path: target) else { return false }
            let fd = Glibc.open(target, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
            if fd < 0 {
                if errno == EEXIST { continue }
                return false
            }
            defer { _ = Glibc.close(fd) }
            let saved = unsafeBitCast(ObjCRuntime.msgSend, to: URLSaver.self)(
                objcObject, ObjCRuntime.selector("saveToURL:ofType:forSaveOperation:error:"),
                destination.objcObject, type.objCArgument(), 4, error)
            if !saved {
                var original = stat(), current = stat()
                if fstat(fd, &original) == 0, lstat(target, &current) == 0,
                   original.st_dev == current.st_dev, original.st_ino == current.st_ino, current.st_size == 0 {
                    _ = unlink(target)
                }
            }
            return saved
        }
        return false
    }

    @ObjCMethod("saveToURL:ofType:forSaveOperation:completionHandler:")
    func save(to url: NSObject?, type: String?, operation: Int, completionHandler: ObjCBlock?) {
        var error: UnsafeMutableRawPointer?
        if operation == 4, let type, let fileType, type != fileType,
           let source = path(url), source == path(fileURL),
           let ext = fileNameExtension(for: type, operation: operation),
           ext.lowercased() != url?.unsafeCast(to: DocumentURL.self).pathExtension()?.lowercased() {
            if !saveConversion(path: source, type: type, ext: ext, error: &error), error == nil {
                error = DocumentError.make(domain: "NSCocoaErrorDomain", code: 512, userInfo: nil).objcObject
            }
        } else {
            let saved = self.sendWriteToURL(url, type, &error)
            if saved, operation != 3 { changeCount = 0 }
        }
        if let completionHandler {
            Dispatch.onMain {
                typealias Invoke = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer?) -> Void
                completionHandler.function(as: Invoke.self)(completionHandler.object, error)
            }
        }
    }
    /// Writes run synchronously here. There is no interaction lock to
    /// release when a document finishes preparing its data for a save.
    @ObjCMethod("unblockUserInteraction") func unblockUserInteraction() {}

    @ObjCMethod("revertDocumentToSaved:") func revertDocumentToSaved(_ sender: NSObject?) {}
    @ObjCMethod("validateUserInterfaceItem:") func validateUserInterfaceItem(_ item: NSObject?) -> Bool { true }
    @ObjCMethod("validateMenuItem:") func validateMenuItem(_ item: NSObject?) -> Bool { true }

    // MARK: Closing

    @ObjCMethod("canCloseDocumentWithDelegate:shouldCloseSelector:contextInfo:")
    func canClose(delegate: NSObject?, shouldCloseSelector: ObjCSelector?, contextInfo: UnsafeMutableRawPointer?) {
        guard let delegate, let selector = shouldCloseSelector else { return }
        typealias F = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer, Bool, UnsafeMutableRawPointer?) -> Void
        unsafeBitCast(ObjCRuntime.msgSend, to: F.self)(delegate.objcObject, selector.pointer, objcObject, true, contextInfo)
    }

    /// Whether closing a window controller's window may go ahead, answered
    /// as -canCloseDocumentWithDelegate:… answers (document:shouldClose:
    /// contextInfo:).
    @ObjCMethod("shouldCloseWindowController:delegate:shouldCloseSelector:contextInfo:")
    func shouldClose(windowController: NSObject?, delegate: NSObject?, shouldCloseSelector: ObjCSelector?,
                     contextInfo: UnsafeMutableRawPointer?) {
        canClose(delegate: delegate, shouldCloseSelector: shouldCloseSelector, contextInfo: contextInfo)
    }

    @ObjCMethod("close") func close() {
        guard !closed else { return }
        closed = true
        for controller in controllers {
            controller.document = nil
            controller.window.map { Send.void($0.objcObject, "close") }
        }
        controllers = []
        setUndoManager(nil)
        NSDocumentController.shared().remove(self)
    }
}

enum Documents {
    /// The Info.plist's document types that name a document class: a type
    /// without one (a game's data files, opened by the app itself) is not
    /// the document controller's, and makes no app document-based.
    nonisolated(unsafe) static var declared: [DocumentType] = {
        guard let types = NSBundle.main().infoObject(forKey: "CFBundleDocumentTypes")?.as(NSArray.self) else { return [] }
        return types.elements.compactMap { entry in
            guard let entry = entry.as(NSDictionary.self) else { return nil }
            func string(_ key: String) -> String? { entry.object(forKeyObject: key.objCObject)?.stringValue }
            guard let className = string("NSDocumentClass"), !className.isEmpty else { return nil }
            let extensions = (entry.object(forKeyObject: "CFBundleTypeExtensions".objCObject)?.as(NSArray.self)?.elements ?? []).map(\.stringValue)
            let contentTypes = (entry.object(forKeyObject: "LSItemContentTypes".objCObject)?.as(NSArray.self)?.elements ?? [])
                .map(\.stringValue).filter { !$0.isEmpty }
            let package = entry.object(forKeyObject: "LSTypeIsPackage".objCObject).map { Send.bool($0.objcObject, "boolValue") } ?? false
            return DocumentType(legacyName: pasteboardType(string("CFBundleTypeName") ?? ""), contentTypes: contentTypes, extensions: extensions,
                                className: className, role: string("CFBundleTypeRole") ?? "", isPackage: package)
        }
    }()

    /// A type named after a pasteboard type, as TextEdit names its RTF type
    /// NSRTFPboardType, is that pasteboard type: before UTIs AppKit named
    /// the type by the constant's value, which the program compares with.
    static func pasteboardType(_ name: String) -> String {
        switch name {
        case "NSRTFPboardType": AppKitNames.NSRTFPboardType
        case "NSRTFDPboardType": AppKitNames.NSRTFDPboardType
        case "NSHTMLPboardType": AppKitNames.NSHTMLPboardType
        case "NSPDFPboardType": AppKitNames.NSPDFPboardType
        case "NSPICTPboardType": AppKitNames.NSPICTPboardType
        case "NSTIFFPboardType": AppKitNames.NSTIFFPboardType
        case "NSTabularTextPboardType": AppKitNames.NSTabularTextPboardType
        default: name
        }
    }

    /// The names of the types a document class handles.
    static func types(className: String) -> NSObject {
        let names = declared.filter { $0.className == className || className == "NSDocument" }
            .flatMap { $0.contentTypes.isEmpty ? [$0.legacyName] : $0.contentTypes }
        return NSMutableArray.of(names.map(\.objCObject))
    }
}

extension String {
    /// An NSString of the string, as an object.
    var objCObject: NSObject { NSObject(objCArgument()!) }
}

@ObjCClass("NSDocumentController")
open class NSDocumentController: NSObject {
    @ObjCMethod("willPresentError:")
    func willPresentError(_ error: NSObject?) -> NSObject? { error }

    @ObjCMethod("presentError:")
    func presentError(_ error: NSObject?) -> Bool {
        let presented = Send.object(objcObject, "willPresentError:", error?.objcObject)
        return Send.bool(App.shared?.objcObject, "presentError:", presented)
    }

    nonisolated(unsafe) static var sharedController: NSDocumentController?
    var documents: [NSDocument] = []
    var current: NSDocument?
    var recent: [NSObject] = []
    var createsUI = true
    /// The Info.plist's document types, made at the first -_types.
    private var typeEntries: NSObject?

    @ObjCMethod("init")
    public required override init() {
        super.init()
        if NSDocumentController.sharedController == nil { NSDocumentController.sharedController = self }
    }

    /// The shared controller, made from the class asked the first time, as
    /// AppKit's is (Interface Builder's tools ask their own subclass), with
    /// +alloc and -init so the subclass sets itself up.
    @ObjCClassMethod("sharedDocumentController")
    static func shared(_ cls: ObjCClass) -> NSDocumentController {
        if let controller = sharedController { return controller }
        let made = cls.object.allocated().initialized()
        if sharedController == nil { sharedController = made.as(NSDocumentController.self) }
        return sharedController ?? made.unsafeCast(to: NSDocumentController.self)
    }
    static func shared() -> NSDocumentController { shared(NSDocumentController.objCClass) }

    func remove(_ document: NSDocument) {
        documents.removeAll { $0 === document }
        if current === document { current = documents.last }
    }

    @ObjCMethod("documents") func allDocuments() -> NSObject { NSMutableArray.of(documents.map { NSObject($0.objcObject) }) }
    @ObjCMethod("currentDocument") func currentDocument() -> NSObject? { (current ?? documents.last).map { NSObject($0.objcObject) } }
    @ObjCMethod("addDocument:") func addDocument(_ document: NSObject?) {
        guard let document = document?.as(NSDocument.self), !documents.contains(where: { $0 === document }) else { return }
        documents.append(document)
        current = document
    }
    @ObjCMethod("removeDocument:") func removeDocument(_ document: NSObject?) { document?.as(NSDocument.self).map { remove($0) } }
    @ObjCMethod("hasEditedDocuments") func hasEditedDocuments() -> Bool { documents.contains { $0.changeCount != 0 } }
    @ObjCMethod("documentForURL:") func document(for url: NSObject?) -> NSObject? {
        guard let path = url?.unsafeCast(to: DocumentURL.self).path() else { return nil }
        return documents.first { ($0.fileURL?.unsafeCast(to: DocumentURL.self).path()) == path }.map { NSObject($0.objcObject) }
    }
    @ObjCMethod("documentForWindow:") func document(forWindow window: NSObject?) -> NSObject? {
        documents.first { $0.controllers.contains { $0.window?.objcObject == window?.objcObject } }.map { NSObject($0.objcObject) }
    }

    // MARK: Types

    /// The first type the app can edit, which untitled documents are of;
    /// none when it only views (NetNewsWire 3's styles), so it opens no
    /// untitled document at launch, as AppKit's.
    @ObjCMethod("defaultType") func defaultType() -> String? { Documents.declared.first { $0.role != "Viewer" && $0.role != "None" }?.name }
    /// AppKit's private list of the app's document types: a dictionary of
    /// each Info.plist CFBundleDocumentTypes entry's keys, mutable, as Xcode
    /// 2's PBXDocumentController reads it and adds its plug-ins' types.
    @ObjCMethod("_types") func privateTypes() -> NSObject {
        if let typeEntries { return typeEntries }
        let entries = NSBundle.main().infoObject(forKey: "CFBundleDocumentTypes")?.as(NSArray.self)?.elements ?? []
        let made = NSMutableArray.of(entries.compactMap { entry in
            Send.object(entry.objcObject, "mutableCopy").map { NSObject(objcObject: $0, ownership: .adopt) }
        })
        typeEntries = made
        return made
    }
    @ObjCMethod("documentClassNames") func documentClassNames() -> NSObject { NSMutableArray.of(Documents.declared.map { $0.className.objCObject }) }
    @ObjCMethod("displayNameForType:") func displayName(forType type: String?) -> String? { type }
    @ObjCMethod("documentClassForType:") func documentClass(forType type: String?) -> ObjCClass? {
        guard let entry = Documents.declared.first(where: { $0.matches(type) }) else { return nil }
        return ObjCClass(named: entry.className)
    }
    @ObjCMethod("typeForContentsOfURL:error:")
    func type(forContentsOf url: NSObject?, error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> String? {
        let documentURL = url?.unsafeCast(to: DocumentURL.self)
        let ext = documentURL?.pathExtension()?.lowercased() ?? ""
        let matches = Documents.declared.filter { $0.extensions.contains { $0.lowercased() == ext } }
        if let first = matches.first {
            // An app can use the same extension for a regular file and a package.
            if matches.contains(where: { $0.isPackage != first.isPackage }), let path = documentURL?.path() {
                var info = stat()
                if stat(path, &info) == 0 {
                    let directory = info.st_mode & S_IFMT == S_IFDIR
                    if let match = matches.first(where: { $0.isPackage == directory }) { return match.name }
                }
            }
            return first.name
        }
        // Modern applications declare LSItemContentTypes without listing
        // extensions. Prefer an exact UTI to a broader type such as public.data.
        let workspace = NSWorkspace.sharedWorkspace()
        if let path = documentURL?.path(), let identifier = workspace.type(ofFile: path, error: nil) {
            let types = Documents.declared.flatMap(\.contentTypes)
            if types.contains(identifier) { return identifier }
            if let type = types.first(where: { workspace.type(identifier, conformsTo: $0) }) { return type }
        }
        if let any = defaultType() ?? Documents.declared.first?.name { return any }
        // NSFileReadUnknownError.
        error?.pointee = DocumentError.make(domain: "NSCocoaErrorDomain", code: 256, userInfo: nil).objcObject
        return nil
    }

    // MARK: Making and opening

    @ObjCMethod("makeUntitledDocumentOfType:error:")
    func makeUntitledDocument(ofType type: String?, error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> NSObject? {
        guard let cls = sendDocumentClassForType(type) else {
            // NSFileReadUnknownError.
            error?.pointee = DocumentError.make(domain: "NSCocoaErrorDomain", code: 256, userInfo: nil).objcObject
            return nil
        }
        let allocated = Send.object(cls.pointer, "alloc")
        return allocated.flatMap { NSObject($0).sendInitWithType(type, error) }
    }

    @ObjCMethod("makeDocumentWithContentsOfURL:ofType:error:")
    func makeDocument(contentsOf url: NSObject?, type: String?, error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> NSObject? {
        guard let cls = sendDocumentClassForType(type) else {
            error?.pointee = DocumentError.make(domain: "NSCocoaErrorDomain", code: 256, userInfo: nil).objcObject
            return nil
        }
        guard let document = Send.object(cls.pointer, "alloc").flatMap({ Send.object($0, "init") }).map({ NSObject($0) }) else { return nil }
        Send.void(document.objcObject, "setFileType:", type?.objCArgument())
        Send.void(document.objcObject, "setFileURL:", url?.objcObject)
        guard Self.read(document, url, type, error) else { return nil }
        return document
    }

    /// Reads a document's file: through -readFromFile:ofType: if its class
    /// reads that way, as documents before Mac OS X 10.4 did, else
    /// -readFromURL:ofType:error:.
    static func read(_ document: NSObject, _ url: NSObject?, _ type: String?, _ error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Bool {
        if Methods.overrides(document.objcObject, "readFromFile:ofType:", of: NSDocument.objCClass.pointer),
           let path = url?.unsafeCast(to: DocumentURL.self).path() {
            typealias Read = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Bool
            return unsafeBitCast(ObjCRuntime.msgSend, to: Read.self)(document.objcObject, ObjCRuntime.selector("readFromFile:ofType:"),
                                                                      path.objCArgument(), type?.objCArgument())
        }
        return document.sendReadFromURL(url, type, error)
    }

    // MARK: Before Mac OS X 10.4: documents by path

    @ObjCMethod("makeDocumentWithContentsOfFile:ofType:")
    func makeDocument(contentsOfFile path: String?, type: String?) -> NSObject? {
        guard let path, let url = DocumentURL.make(path: path) else { return nil }
        return makeDocument(contentsOf: NSObject(url.objcObject), type: type, error: nil)
    }

    @ObjCMethod("documentForFileName:")
    func document(forFileName path: String?) -> NSObject? {
        guard let path else { return nil }
        return documents.first { $0.fileName() == path }.map { NSObject($0.objcObject) }
    }

    @ObjCMethod("typeFromFileExtension:")
    func type(fromFileExtension ext: String?) -> String? {
        let ext = ext?.lowercased() ?? ""
        return Documents.declared.first { $0.extensions.contains { $0.lowercased() == ext } }?.name
    }

    @ObjCMethod("fileExtensionsFromType:")
    func fileExtensions(fromType type: String?) -> NSObject {
        NSMutableArray.of((Documents.declared.first { $0.matches(type) }?.extensions ?? []).map(\.objCObject))
    }

    @ObjCMethod("openDocumentWithContentsOfFile:display:")
    func openDocument(contentsOfFile path: String?, display: Bool) -> NSObject? {
        guard let path, let url = DocumentURL.make(path: path) else { return nil }
        var error: UnsafeMutableRawPointer?
        return openDocument(contentsOf: NSObject(url.objcObject), display: display, error: &error)
    }

    /// By URL, before Mac OS X 10.4: by path.
    @ObjCMethod("openDocumentWithContentsOfURL:display:")
    func openDocument(contentsOf url: NSObject?, display: Bool) -> NSObject? {
        guard let path = url?.unsafeCast(to: DocumentURL.self).path() else { return nil }
        typealias Open = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer?, Bool) -> UnsafeMutableRawPointer?
        return unsafeBitCast(ObjCRuntime.msgSend, to: Open.self)(objcObject, ObjCRuntime.selector("openDocumentWithContentsOfFile:display:"),
                                                                  path.objCArgument(), display).map(NSObject.init)
    }

    @ObjCMethod("makeDocumentForURL:withContentsOfURL:ofType:error:")
    func makeDocument(forURL url: NSObject?, contentsOf contents: NSObject?, type: String?,
                      error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> NSObject? {
        makeDocument(contentsOf: contents ?? url, type: type, error: error)
    }

    /// Adds the document and, to display it, makes its windows and shows them.
    func present(_ document: NSObject, display: Bool) {
        sendAddDocument(document)
        Trace.log("documents: presenting \(document) display \(display)")
        guard display else { return }
        document.sendMakeWindowControllers()
        Trace.log("documents: \(document.as(NSDocument.self)?.controllers.count ?? -1) window controllers")
        document.sendShowWindows()
    }

    @ObjCMethod("openUntitledDocumentAndDisplay:error:")
    func openUntitledDocument(display: Bool, error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> NSObject? {
        guard let type = sendDefaultType(), let document = sendMakeUntitledDocument(type, error) else { return nil }
        document.as(NSDocument.self)?.draft = true
        present(document, display: display)
        return document
    }

    @ObjCMethod("openDocumentWithContentsOfURL:display:error:")
    func openDocument(contentsOf url: NSObject?, display: Bool, error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> NSObject? {
        if let open = sendDocumentForURL(url) {
            if display { open.sendShowWindows() }
            return open
        }
        guard let type = sendTypeForContentsOfURL(url, error),
              let document = sendMakeDocument(url, type, error) else { return nil }
        present(document, display: display)
        noteNewRecentDocumentURL(url)
        return document
    }

    @ObjCMethod("openDocumentWithContentsOfURL:display:completionHandler:")
    func openDocument(contentsOf url: NSObject?, display: Bool, completionHandler: ObjCBlock?) {
        var error: UnsafeMutableRawPointer?
        let document = openDocument(contentsOf: url, display: display, error: &error)
        guard let completionHandler else { return }
        let alreadyOpen = false
        Dispatch.onMain {
            typealias Invoke = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer?, Bool, UnsafeMutableRawPointer?) -> Void
            completionHandler.function(as: Invoke.self)(completionHandler.object, document?.objcObject, alreadyOpen, error)
        }
    }

    @ObjCMethod("openUntitledDocumentOfType:display:") func openUntitledDocument(ofType type: String?, display: Bool) -> NSObject? {
        guard let document = sendMakeUntitledDocument(type, nil) else { return nil }
        present(document, display: display)
        return document
    }

    @ObjCMethod("newDocument:") func newDocument(_ sender: NSObject?) {
        var error: UnsafeMutableRawPointer?
        _ = openUntitledDocument(display: true, error: &error)
    }

    /// Open…: the documents chosen in the open panel, each opened through
    /// the controller's own methods, which a subclass may override.
    @ObjCMethod("openDocument:") func openDocument(_ sender: NSObject?) {
        guard let urls = Send.object(objcObject, "URLsFromRunningOpenPanel").map(NSObject.init)?.as(NSArray.self) else { return }
        for url in urls.elements { open(url) }
    }

    /// Opens the document at `url` by -openDocumentWithContentsOfURL:display:error:.
    func open(_ url: NSObject) {
        let base = NSDocumentController.objCClass.pointer
        if Methods.overrides(objcObject, "openDocumentWithContentsOfURL:display:", of: base)
            || Methods.overrides(objcObject, "openDocumentWithContentsOfFile:display:", of: base) {
            if openDocument(contentsOf: url, display: true) == nil {
                appKitWarning("NSDocumentController: couldn't open \(url.describedByObject() ?? "a document")")
            }
            return
        }
        typealias Open = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer, Bool,
                                         UnsafeMutablePointer<UnsafeMutableRawPointer?>) -> UnsafeMutableRawPointer?
        var error: UnsafeMutableRawPointer?
        let document = unsafeBitCast(ObjCRuntime.msgSend, to: Open.self)(objcObject, ObjCRuntime.selector("openDocumentWithContentsOfURL:display:error:"),
                                                                          url.objcObject, true, &error)
        if document == nil { appKitWarning("NSDocumentController: couldn't open \(url.describedByObject() ?? "a document")") }
    }

    /// The open panel the controller runs: any of its document types, more
    /// than one at a time; the URLs chosen, or nil for Cancel.
    @ObjCMethod("URLsFromRunningOpenPanel")
    func urlsFromRunningOpenPanel() -> NSObject? {
        let panel = NSOpenPanel.openPanel()
        panel.setAllowsMultipleSelection(true)
        typealias Run = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer, UnsafeMutableRawPointer?) -> Int
        let response = unsafeBitCast(ObjCRuntime.msgSend, to: Run.self)(objcObject, ObjCRuntime.selector("runModalOpenPanel:forTypes:"),
                                                                        panel.objcObject, nil)
        return response == 1 ? panel.urls() : nil
    }

    @ObjCMethod("fileNamesFromRunningOpenPanel")
    func fileNamesFromRunningOpenPanel() -> NSObject? {
        guard let urls = urlsFromRunningOpenPanel()?.as(NSArray.self) else { return nil }
        return NSMutableArray.of(urls.elements.compactMap { Send.object($0.objcObject, "path").map(NSObject.init) })
    }

    /// Runs the panel for the types given, or for every type the app opens.
    /// A package (a folder the app treats as a file, as an Xcode project)
    /// is chosen by choosing a file in it.
    @ObjCMethod("runModalOpenPanel:forTypes:")
    func runModalOpenPanel(_ panel: NSObject?, forTypes types: NSObject?) -> Int {
        guard let panel = panel?.as(NSOpenPanel.self) else { return 0 }
        if let types { panel.setAllowedFileTypes(types) }
        panel.packageExtensions = Set(Documents.declared.filter(\.isPackage).flatMap(\.extensions))
        return panel.runModal()
    }

    @ObjCMethod("saveAllDocuments:") func saveAllDocuments(_ sender: NSObject?) {
        for document in documents { document.saveDocument(sender) }
    }
    @ObjCMethod("closeAllDocumentsWithDelegate:didCloseAllSelector:contextInfo:")
    func closeAll(delegate: NSObject?, didCloseAllSelector: ObjCSelector?, contextInfo: UnsafeMutableRawPointer?) {
        for document in documents { document.close() }
    }
    @ObjCMethod("reviewUnsavedDocumentsWithAlertTitle:cancellable:delegate:didReviewAllSelector:contextInfo:")
    func reviewUnsaved(title: String?, cancellable: Bool, delegate: NSObject?, selector: ObjCSelector?, contextInfo: UnsafeMutableRawPointer?) {
        guard let delegate, let selector else { return }
        typealias F = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer, Bool, UnsafeMutableRawPointer?) -> Void
        unsafeBitCast(ObjCRuntime.msgSend, to: F.self)(delegate.objcObject, selector.pointer, objcObject, true, contextInfo)
    }

    // MARK: Recent documents

    @ObjCMethod("noteNewRecentDocumentURL:") func noteNewRecentDocumentURL(_ url: NSObject?) {
        guard let url else { return }
        recent.removeAll { $0.objcObject == url.objcObject }
        recent.insert(url, at: 0)
    }
    @ObjCMethod("noteNewRecentDocument:") func noteNewRecentDocument(_ document: NSObject?) { noteNewRecentDocumentURL(document?.as(NSDocument.self)?.fileURL) }
    @ObjCMethod("recentDocumentURLs") func recentDocumentURLs() -> NSObject { NSMutableArray.of(recent) }
    @ObjCMethod("clearRecentDocuments:") func clearRecentDocuments(_ sender: NSObject?) { recent = [] }
    @ObjCMethod("maximumRecentDocumentCount") func maximumRecentDocumentCount() -> Int { 10 }
    @ObjCMethod("validateUserInterfaceItem:") func validateUserInterfaceItem(_ item: NSObject?) -> Bool { true }
    @ObjCMethod("validateMenuItem:") func validateMenuItem(_ item: NSObject?) -> Bool { true }
    @ObjCMethod("autosavingDelay") func autosavingDelay() -> Double { 0 }
    @ObjCMethod("setAutosavingDelay:") func setAutosavingDelay(_ delay: Double) {}
    @ObjCMethod("currentDirectory") func currentDirectory() -> String? { nil }
    /// Whether opening a document makes its windows, before Mac OS X 10.4.
    @ObjCMethod("shouldCreateUI") func shouldCreateUI() -> Bool { createsUI }
    @ObjCMethod("setShouldCreateUI:") func setShouldCreateUI(_ value: Bool) { createsUI = value }

    // MARK: Launching

    /// Apps can handle an untitled launch themselves without declaring
    /// document types. For example, a terminal opens its first session.
    static func openAtLaunch(delegate: UnsafeMutableRawPointer?) {
        Trace.log("documents: \(Documents.declared.count) types \(Documents.declared.map(\.name))")
        let paths = launchPaths
        open(paths: paths, delegate: delegate)
        let handlesUntitled = paths.isEmpty && Send.responds(delegate, "applicationOpenUntitledFile:")
        openUntitled(delegate: delegate, whateverItsDocuments: handlesUntitled)
    }

    /// The files PERRY_APPKIT_OPEN names, as whole paths.
    static var launchPaths: [String] {
        guard let list = getenv("PERRY_APPKIT_OPEN").map({ String(cString: $0) }), !list.isEmpty else { return [] }
        let here = getcwd(nil, 0).map { pointer in defer { free(pointer) }; return String(cString: pointer) } ?? ""
        return list.split(separator: ":").map { $0.hasPrefix("/") ? String($0) : here + "/" + $0 }
    }

    /// Opens files the app is given, at launch or once running: as
    /// documents where it has document types; else by its delegate's
    /// -application:openFiles: or, a file at a time, -application:openFile:.
    static func open(paths: [String], delegate: UnsafeMutableRawPointer?) {
        guard !paths.isEmpty else { return }
        guard Documents.declared.isEmpty else {
            let controller = shared()
            for path in paths {
                if let url = DocumentURL.make(path: path) { controller.open(NSObject(url.objcObject)) }
            }
            return
        }
        let app = App.shared?.objcObject
        if Send.responds(delegate, "application:openFiles:") {
            Send.void(delegate, "application:openFiles:", app, NSMutableArray.of(paths.map(NSObject.string)).objcObject)
        } else if Send.responds(delegate, "application:openFile:") {
            for path in paths { Send.void(delegate, "application:openFile:", app, NSObject.string(path).objcObject) }
        }
    }

    /// An untitled document, unless the delegate declines: at launch, for
    /// an app with document types and none open; and when the app is asked
    /// forward with no window to show, where `whateverItsDocuments` also
    /// asks the delegate of an app that keeps its documents itself, as
    /// TextMate does, to open one.
    static func openUntitled(delegate: UnsafeMutableRawPointer?, whateverItsDocuments: Bool = false) {
        if Documents.declared.isEmpty {
            guard whateverItsDocuments else { return }
        } else {
            guard shared().documents.isEmpty else { return }
        }
        if Send.responds(delegate, "applicationShouldOpenUntitledFile:"),
           !Send.bool(delegate, "applicationShouldOpenUntitledFile:", App.shared?.objcObject) { return }
        if Send.responds(delegate, "applicationOpenUntitledFile:") {
            _ = Send.bool(delegate, "applicationOpenUntitledFile:", App.shared?.objcObject)
            return
        }
        guard !Documents.declared.isEmpty else { return }
        let controller = shared()
        // Sent, for a subclass's override (TextEdit's, which marks the
        // document transient, for a file opened later to replace).
        typealias Open = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, Bool,
                                         UnsafeMutablePointer<UnsafeMutableRawPointer?>) -> UnsafeMutableRawPointer?
        var error: UnsafeMutableRawPointer?
        _ = unsafeBitCast(ObjCRuntime.msgSend, to: Open.self)(controller.objcObject, ObjCRuntime.selector("openUntitledDocumentAndDisplay:error:"),
                                                              true, &error)
    }
}

/// The application forwards the document actions, as it is in their
/// responder chain.
@ObjCCategory("NSDocumentActions")
extension NSApplication {
    @ObjCMethod("newDocument:") func newDocument(_ sender: NSObject?) { NSDocumentController.shared().newDocument(sender) }
    @ObjCMethod("openDocument:") func openDocument(_ sender: NSObject?) { NSDocumentController.shared().openDocument(sender) }
}
