import AppKit
import Foundation

// Documents and the document controller. The values were read back from the
// system's own AppKit on macOS 27.0.1 with the same calls, in a program
// with no bundle (so no document types).

private final class TextDocument: NSDocument {
    var text = ""
    override func read(from data: Data, ofType typeName: String) throws { text = String(decoding: data, as: UTF8.self) }
    override func data(ofType typeName: String) throws -> Data { Data(text.utf8) }
}

/// A document of the kind written before documents were kept by URL. Swift
/// cannot override the old methods, so they are added at run time.
private final class LegacyDocument: NSDocument {
    var text = ""

    static let addOldMethods: Void = {
        let write: @convention(block) (LegacyDocument, NSString) -> NSData? = { document, _ in
            Data(("legacy " + document.text).utf8) as NSData
        }
        let read: @convention(block) (LegacyDocument, NSData, NSString) -> Bool = { document, data, _ in
            document.text = String(decoding: data as Data, as: UTF8.self)
            return true
        }
        class_addMethod(LegacyDocument.self, NSSelectorFromString("dataRepresentationOfType:"), imp_implementationWithBlock(write), "@@:@")
        class_addMethod(LegacyDocument.self, NSSelectorFromString("loadDataRepresentation:ofType:"), imp_implementationWithBlock(read), "B@:@@")
    }()
}

private final class CloseReceiver: NSObject {
    var answers: [Bool] = []
    @objc func document(_ document: NSDocument, shouldClose: Bool, contextInfo: UnsafeMutableRawPointer?) { answers.append(shouldClose) }
}

/// Makes a document by sending alloc and one of the creation initializers,
/// as a document controller does. Swift subclasses of the framework's
/// classes do not inherit its convenience initializers (see the README).
private func makeDocument<Document: NSDocument>(_ type: Document.Type, _ initializer: String, _ arguments: NSObject...) -> Document? {
    typealias Alloc = @convention(c) (AnyClass, Selector) -> OpaquePointer
    typealias InitOne = @convention(c) (OpaquePointer, Selector, NSObject, AutoreleasingUnsafeMutablePointer<NSError?>?) -> OpaquePointer?
    typealias InitTwo = @convention(c) (OpaquePointer, Selector, NSObject, NSObject, AutoreleasingUnsafeMutablePointer<NSError?>?) -> OpaquePointer?
    let alloc = NSSelectorFromString("alloc"), selector = NSSelectorFromString(initializer)
    guard let allocate = class_getMethodImplementation(object_getClass(type), alloc),
          let initialize = class_getMethodImplementation(type, selector) else { return nil }
    let object = unsafeBitCast(allocate, to: Alloc.self)(type, alloc)
    let made = arguments.count == 1
        ? unsafeBitCast(initialize, to: InitOne.self)(object, selector, arguments[0], nil)
        : unsafeBitCast(initialize, to: InitTwo.self)(object, selector, arguments[0], arguments[1], nil)
    return made.map { Unmanaged<Document>.fromOpaque(UnsafeRawPointer($0)).takeRetainedValue() }
}

private func temporaryFile(_ name: String) -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("appkit-documents-\(getpid())-\(name)")
    try? FileManager.default.removeItem(at: url)
    return url
}

func runDocumentTests() {
    let document = TextDocument()
    check(document.displayName == "Untitled", "an untitled document is Untitled")
    check(!document.isDocumentEdited && document.fileType == nil && document.fileURL == nil, "a new document has nothing")

    // The change count is signed: undoing past a save leaves the document edited.
    var seen: [Bool] = []
    for change in [NSDocument.ChangeType.changeDone, .changeUndone, .changeUndone, .changeCleared, .changeRedone] {
        document.updateChangeCount(change)
        seen.append(document.isDocumentEdited)
    }
    check(seen == [true, false, true, false, true], "done, undone, undone, cleared, redone: \(seen)")
    document.updateChangeCount(.changeCleared)
    document.updateChangeCount(.changeReadOtherContents)
    check(document.isDocumentEdited, "other contents make the document edited")
    document.updateChangeCount(.changeCleared)
    document.updateChangeCount(.changeAutosaved)
    check(!document.isDocumentEdited && !document.hasUnautosavedChanges, "an autosave of nothing")
    document.updateChangeCount(.changeDone)
    check(document.hasUnautosavedChanges, "a change is not autosaved")
    document.updateChangeCount(.changeAutosaved)
    check(document.isDocumentEdited && !document.hasUnautosavedChanges, "an autosave leaves the change unsaved")
    document.updateChangeCount(.changeCleared)
    document.updateChangeCount(NSDocument.ChangeType(rawValue: 256)!)
    check(document.isDocumentEdited && document.hasUnautosavedChanges, "a discardable change is a change")
    document.updateChangeCount(NSDocument.ChangeType(rawValue: 257)!)
    check(!document.isDocumentEdited && !document.hasUnautosavedChanges, "a discardable undo counts back")

    check(document.undoManager != nil && document.hasUndoManager, "the undo manager is made when asked for")
    let noUndo = TextDocument()
    noUndo.hasUndoManager = false
    check(noUndo.undoManager == nil, "no undo manager when the document has none")

    check(TextDocument.readableTypes.isEmpty && TextDocument.writableTypes.isEmpty, "no types without a bundle")
    check(!TextDocument.isNativeType("x") && !TextDocument.autosavesInPlace && !TextDocument.autosavesDrafts
          && !TextDocument.preservesVersions && !TextDocument.usesUbiquitousStorage, "class defaults")
    check(document.windowNibName == nil && document.windowControllers.isEmpty && !document.isDraft && !document.isInViewingMode
          && document.isEntireFileLoaded && !document.keepBackupFile && document.autosavingFileType == nil, "instance defaults")
    check(document.defaultDraftName() == "Untitled", "the draft name")

    do {
        try document.read(from: URL(fileURLWithPath: "/nonexistent/x.txt"), ofType: "x")
        check(false, "reading a missing file fails")
    } catch {
        let error = error as NSError
        check(error.domain == NSCocoaErrorDomain && error.code == 260, "a missing file: \(error.domain) \(error.code)")
    }

    document.fileURL = URL(fileURLWithPath: "/tmp/Some File.txt")
    check(document.displayName == "Some File.txt", "a document is named by its file")
    document.displayName = "Custom"
    check(document.displayName == "Custom", "a display name set")
    document.fileType = "public.plain-text"
    check(document.autosavingFileType == "public.plain-text", "autosaves are of the document's type")
    check(document.fileNameExtension(forType: "public.plain-text", saveOperation: .saveOperation) == "txt", "the extension of plain text")
    check(document.fileNameExtension(forType: "unknown.x", saveOperation: .saveOperation) == nil, "an unknown type has no extension")
    check(document.writableTypes(for: .saveOperation).isEmpty, "no writable types without a bundle")

    // Saving makes the file the document's and clears the changes.
    let url = temporaryFile("saved.txt")
    let saving = TextDocument()
    saving.text = "hello"
    saving.updateChangeCount(.changeDone)
    var answered = false
    saving.save(to: url, ofType: "public.plain-text", for: .saveOperation) { error in
        check(error == nil, "the save succeeds")
        answered = true
    }
    check(answered, "the handler is called before the save returns")
    check(saving.fileURL == url && !saving.isDocumentEdited && saving.fileType == "public.plain-text"
          && saving.fileModificationDate != nil, "a saved document")
    check((try? String(contentsOf: url, encoding: .utf8)) == "hello", "the file holds the data")
    if let read = makeDocument(TextDocument.self, "initWithContentsOfURL:ofType:error:", url as NSURL, "public.plain-text" as NSString) {
        check(read.text == "hello" && read.fileURL == url && !read.isDocumentEdited && read.fileModificationDate != nil, "a document read")
    } else {
        check(false, "the saved file reads")
    }
    saving.text = "again"
    saving.save(to: url, ofType: "public.plain-text", for: .saveOperation) { _ in }
    check((try? String(contentsOf: url, encoding: .utf8)) == "again", "saving over a file replaces it")

    let copying = TextDocument()
    copying.updateChangeCount(.changeDone)
    copying.save(to: temporaryFile("copy.txt"), ofType: "x", for: .saveToOperation) { _ in }
    check(copying.fileURL == nil && copying.isDocumentEdited, "saving a copy leaves the document as it was")

    let printing = TextDocument()
    check(printing.printInfo === NSPrintInfo.shared, "a document prints with the shared settings")
    let info = NSPrintInfo()
    printing.printInfo = info
    check(printing.printInfo !== info, "print settings set are copied")
    check(makeDocument(TextDocument.self, "initWithType:error:", "abc" as NSString)?.fileType == "abc", "a document of a type")

    // The undo manager's groups count as changes once they close.
    let undoing = TextDocument()
    let manager = undoing.undoManager!
    manager.registerUndo(withTarget: undoing) { _ in }
    check(!undoing.isDocumentEdited && manager.groupingLevel == 1, "a group still open is not a change")
    RunLoop.current.run(until: Date().addingTimeInterval(0.1))
    check(undoing.isDocumentEdited, "a closed group is a change")
    manager.undo()
    check(!undoing.isDocumentEdited, "an undo counts back")

    // A document of the older kind is written and read through its own methods.
    let legacyURL = temporaryFile("legacy.txt")
    LegacyDocument.addOldMethods
    let legacy = LegacyDocument()
    legacy.text = "text"
    legacy.save(to: legacyURL, ofType: "public.plain-text", for: .saveOperation) { error in check(error == nil, "a legacy save succeeds") }
    check((try? String(contentsOf: legacyURL, encoding: .utf8)) == "legacy text", "dataRepresentationOfType: writes")
    let legacyRead = makeDocument(LegacyDocument.self, "initWithContentsOfURL:ofType:error:", legacyURL as NSURL, "public.plain-text" as NSString)
    check(legacyRead?.text == "legacy text", "loadDataRepresentation:ofType: reads")

    let receiver = CloseReceiver()
    let closing = TextDocument()
    closing.canClose(withDelegate: receiver, shouldClose: #selector(CloseReceiver.document(_:shouldClose:contextInfo:)), contextInfo: nil)
    check(receiver.answers == [true], "an unedited document may close: \(receiver.answers)")

    let controller = NSDocumentController.shared
    check(controller === NSDocumentController.shared, "one shared controller")
    check(controller.documents.isEmpty && controller.defaultType == nil && controller.documentClassNames.isEmpty
          && controller.maximumRecentDocumentCount == 10 && controller.autosavingDelay == 0 && !controller.hasEditedDocuments
          && controller.currentDocument == nil, "controller defaults")
    saving.updateChangeCount(.changeDone)
    controller.addDocument(saving)
    controller.addDocument(saving)
    check(controller.documents.count == 1 && controller.document(for: url) === saving && controller.hasEditedDocuments, "a document added once")
    saving.close()
    check(controller.documents.isEmpty, "a closed document leaves the controller")
    check(controller.documentClass(forType: "x") == nil, "no class for an unknown type")
    check(controller.displayName(forType: "public.plain-text") == "text", "the name of plain text")
    check((try? controller.typeForContents(of: URL(fileURLWithPath: "/etc/hosts"))) == "public.data", "a file without an extension")
    check((try? controller.typeForContents(of: url)) == "public.plain-text", "a text file")
    do {
        _ = try controller.makeUntitledDocument(ofType: "x")
        check(false, "no document of an unknown type")
    } catch {
        let error = error as NSError
        check(error.domain == NSCocoaErrorDomain && error.code == 256, "an unknown type: \(error.domain) \(error.code)")
    }

    // Recent documents, newest first, at most ten (documented; the system
    // keeps none for a program without a bundle).
    controller.clearRecentDocuments(nil)
    for index in 0..<12 { controller.noteNewRecentDocumentURL(URL(fileURLWithPath: "/tmp/r\(index).txt")) }
    controller.noteNewRecentDocumentURL(URL(fileURLWithPath: "/tmp/r5.txt"))
    let recent = controller.recentDocumentURLs.map(\.lastPathComponent)
    check(recent == ["r5.txt", "r11.txt", "r10.txt", "r9.txt", "r8.txt", "r7.txt", "r6.txt", "r4.txt", "r3.txt", "r2.txt"], "recent: \(recent)")
    controller.clearRecentDocuments(nil)
    check(controller.recentDocumentURLs.isEmpty, "recent documents cleared")

    for file in [url, legacyURL] { try? FileManager.default.removeItem(at: file) }
}
