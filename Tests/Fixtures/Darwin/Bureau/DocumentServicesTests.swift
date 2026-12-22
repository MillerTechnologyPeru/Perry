import AppKit
import Foundation

// Documents' activities and file access, moving and locking their files,
// printing to PDF, presenting their files, handoff, scripting, restoring
// windows, document controllers' archiving and Share item, and persistent
// documents. The values were read back from the system's own AppKit on
// macOS 27.0.1 with the same calls.

private final class ServicesDocument: NSDocument {
    var text = "hello"
    var settingsSeen: [[NSPrintInfo.AttributeKey: Any]] = []
    override func data(ofType typeName: String) throws -> Data { Data(text.utf8) }
    override func read(from data: Data, ofType typeName: String) throws { text = String(decoding: data, as: UTF8.self) }
    override func printOperation(withSettings printSettings: [NSPrintInfo.AttributeKey: Any]) throws -> NSPrintOperation {
        settingsSeen.append(printSettings)
        return NSPrintOperation(view: NSView(frame: NSRect(x: 0, y: 0, width: 10, height: 10)), printInfo: printInfo)
    }
    override func makeWindowControllers() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 10, height: 10), styleMask: [], backing: .buffered, defer: true)
        window.identifier = NSUserInterfaceItemIdentifier("services")
        addWindowController(NSWindowController(window: window))
    }
}

private func spin(_ seconds: TimeInterval = 0.2) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

private func isImmutable(_ url: URL) -> Bool {
    (try? FileManager.default.attributesOfItem(atPath: url.path)[.immutable] as? Bool) ?? false
}

func runDocumentServicesTests() {
    _ = NSApplication.shared
    let document = ServicesDocument()
    check(document.savePanelShowsFileFormatsControl && !document.autosavingIsImplicitlyCancellable && !document.isBrowsingVersions
          && !document.allowsDocumentSharing, "the plain flags")
    check(document.previewRepresentableActivityItems == nil, "no preview items until set")
    let preview = NSPreviewRepresentingActivityItem(item: "x" as NSString, title: nil, image: nil, icon: nil)
    document.previewRepresentableActivityItems = [preview]
    check(document.previewRepresentableActivityItems?.first === preview, "preview items are kept")
    check(document.observedPresentedItemUbiquityAttributes == [.ubiquitousItemIsSharedKey, .ubiquitousSharedItemCurrentUserRoleKey,
                                                              .ubiquitousSharedItemCurrentUserPermissionsKey, .ubiquitousSharedItemOwnerNameComponentsKey,
                                                              .ubiquitousItemUploadingErrorKey], "the watched attributes")
    let queue = document.presentedItemOperationQueue
    check(queue !== OperationQueue.main && queue.name == "NSDocument File Presenting" && document.presentedItemOperationQueue === queue, "the presenter queue")
    check(document.userActivity?.activityType == "com.apple.appkit.document" && document.userActivity === document.userActivity, "the handoff activity")
    check(NSDocument.restorableStateKeyPaths == [] && NSDocument.allowedClasses(forRestorableStateKeyPath: "x").isEmpty, "no restorable state")
    var stopped = false
    document.stopBrowsingVersions { stopped = true }
    spin()
    check(stopped, "leaving the versions browser calls the handler")

    // Activities.
    var order: [String] = []
    document.performActivity(withSynchronousWaiting: false) { done in order.append("activity"); done() }
    document.continueActivity { order.append("continue") }
    document.performAsynchronousFileAccess { done in order.append("access"); done() }
    document.continueAsynchronousWorkOnMainThread { order.append("main") }
    check(order == ["continue", "access"], "continuing and file access run at once: \(order)")
    spin()
    check(order == ["continue", "access", "activity", "main"], "the activity and main thread work run later: \(order)")

    // PDF.
    let first = document.pdfPrintOperation, second = document.pdfPrintOperation
    check(first !== second && document.settingsSeen.count == 2, "each PDF operation is new")
    check(document.settingsSeen.first?.count == 1 && document.settingsSeen.first?[.jobDisposition] as? NSPrintInfo.JobDisposition == .save,
          "with only the save disposition: \(document.settingsSeen.first ?? [:])")

    // Files.
    let folder = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("DocumentServicesTests-\(getpid())")
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let original = folder.appendingPathComponent("a.txt")
    try? "file".write(to: original, atomically: true, encoding: .utf8)
    let opened = ServicesDocument()
    opened.fileURL = original
    opened.fileType = "public.plain-text"
    check((try? opened.read(from: original, ofType: "public.plain-text")) != nil && opened.text == "file", "a document of a file")
    check(opened.lastComponentOfFileName == "a.txt", "the file's name: \(opened.lastComponentOfFileName)")
    let activity = NSUserActivity(activityType: "test")
    opened.updateUserActivityState(activity)
    check((activity.userInfo?[NSUserActivityDocumentURLKey] as? URL)?.lastPathComponent == "a.txt", "the activity gets the file's URL")
    var failure: Error?
    opened.fileURL = folder.appendingPathComponent("missing.txt")
    opened.move(to: folder.appendingPathComponent("b.txt")) { failure = $0 }
    spin()
    check((failure as NSError?)?.code == NSFileNoSuchFileError && opened.fileURL?.lastPathComponent == "missing.txt", "moving a missing file fails")
    opened.fileURL = original
    let moved = folder.appendingPathComponent("c.txt")
    failure = nil
    opened.move(to: moved) { failure = $0 }
    spin()
    check(failure == nil && opened.fileURL == moved && FileManager.default.fileExists(atPath: moved.path), "the file moves")
    opened.lock { (error: Error?) in failure = error }
    spin()
    check(failure == nil && isImmutable(moved), "locking marks the file immutable")
    failure = NSError(domain: "unset", code: 0)
    opened.unlock { (error: Error?) in failure = error }
    spin()
    check(failure == nil, "unlocking reports no error")
    try? FileManager.default.setAttributes([.immutable: false], ofItemAtPath: moved.path)
    opened.presentedItemDidMove(to: folder.appendingPathComponent("z.txt"))
    check(opened.fileURL == moved, "a move by another process is followed later")
    spin()
    check(opened.fileURL?.lastPathComponent == "z.txt", "on the main thread")
    opened.fileURL = moved
    var saved = false
    opened.savePresentedItemChanges { error in saved = error == nil }
    check(saved, "nothing to save")
    var relinquished = false
    opened.relinquishPresentedItem(toReader: { _ in relinquished = true })
    check(relinquished, "readers go at once")
    opened.lastComponentOfFileName = "renamed.txt"
    check(opened.fileURL == folder.appendingPathComponent("renamed.txt"), "a new name keeps the folder")
    let untitled = ServicesDocument()
    untitled.lastComponentOfFileName = "x.txt"
    check(untitled.fileURL?.path == (NSHomeDirectory() as NSString).appendingPathComponent("x.txt"), "an untitled document's file goes in the home folder")
    let specifier = opened.objectSpecifier as? NSNameSpecifier
    check(specifier?.key == "orderedDocuments" && specifier?.name == opened.displayName, "named among the ordered documents")
    try? FileManager.default.removeItem(at: folder)

    // Windows.
    var restored: NSWindow?
    let state = try! NSKeyedUnarchiver(forReadingFrom: NSKeyedArchiver.archivedData(withRootObject: 1 as NSNumber, requiringSecureCoding: false))
    let windowed = ServicesDocument()
    windowed.restoreWindow(withIdentifier: NSUserInterfaceItemIdentifier("services"), state: state) { window, _ in restored = window }
    check(restored?.identifier?.rawValue == "services" && windowed.windowControllers.count == 1, "restoring makes the windows")
    restored = nil
    windowed.restoreWindow(withIdentifier: NSUserInterfaceItemIdentifier("other"), state: state) { window, _ in restored = window }
    check(restored === windowed.windowControllers.first?.window, "an unknown identifier gives the first window")

    // Document controllers.
    let controller = NSDocumentController.shared
    check(!controller.allowsAutomaticShareMenu, "no automatic Share menu")
    let share = controller.standardShareMenuItem()
    check(share.title == "Share" && share.action == NSSelectorFromString("submenuAction:") && share.submenu?.title == "Share"
          && share.submenu?.numberOfItems == 0, "the Share item: \(share.title)")
    let empty = NSKeyedArchiver(requiringSecureCoding: false)
    empty.finishEncoding()
    check(NSDocumentController(coder: try! NSKeyedUnarchiver(forReadingFrom: empty.encodedData)) === controller, "decoding gives the shared controller")
}

// Core Data is loaded by name, and only here, near the end of the run: it
// brings in system frameworks whose classes the earlier tests must not see.

private func objects(_ value: Any?) -> [AnyObject] { (value as? [AnyObject]) ?? [] }

func runPersistentDocumentTests() {
    guard dlopen("/System/Library/Frameworks/CoreData.framework/CoreData", RTLD_NOW) != nil,
          let contextClass = NSClassFromString("NSManagedObjectContext") as? NSObject.Type else { return check(false, "Core Data loads") }
    let persistent = NSPersistentDocument()
    check(objects(persistent.managedObjectModel?.value(forKey: "entities")).isEmpty && persistent.managedObjectModel != nil, "an empty model")
    let context = persistent.managedObjectContext
    let coordinator = context?.value(forKey: "persistentStoreCoordinator") as AnyObject?
    check(coordinator != nil && objects(coordinator?.value(forKey: "persistentStores")).isEmpty
          && (context?.value(forKey: "undoManager") as AnyObject?) === persistent.undoManager, "a context with no stores, sharing the undo manager")
    check(persistent.persistentStoreType(forFileType: "public.xml") == "XML" && persistent.persistentStoreType(forFileType: "SQLite") == "XML",
          "every type is XML")
    let stores = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("PersistentDocumentTests-\(getpid())")
    try? FileManager.default.createDirectory(at: stores, withIntermediateDirectories: true)
    let storeURL = stores.appendingPathComponent("s.store")
    let added = (try? persistent.configurePersistentStoreCoordinator(for: storeURL, ofType: "x", modelConfiguration: nil, storeOptions: nil)) != nil
    let store = objects(coordinator?.value(forKey: "persistentStores")).first
    check(added && store?.value(forKey: "type") as? String == "XML"
          && (store?.value(forKey: "options") as? [String: Any])?["NSPersistentStoreRemoveStoreOnCleanup"] as? Bool == true, "the store is added")
    check((try? persistent.configurePersistentStoreCoordinator(for: storeURL, ofType: "x", modelConfiguration: nil, storeOptions: nil)) == nil,
          "the same store cannot be added twice")
    let written = stores.appendingPathComponent("t.store")
    let writer = NSPersistentDocument()
    check((try? writer.write(to: written, ofType: "x", for: .saveAsOperation, originalContentsURL: nil)) != nil
          && FileManager.default.fileExists(atPath: written.path), "a new document writes a store")
    func storeCount(_ document: NSPersistentDocument) -> Int {
        objects((document.managedObjectContext?.value(forKey: "persistentStoreCoordinator") as AnyObject?)?.value(forKey: "persistentStores")).count
    }
    let reader = NSPersistentDocument()
    check((try? reader.read(from: written, ofType: "x")) != nil && storeCount(reader) == 1, "reading adds the store")
    check((try? reader.revert(toContentsOf: written, ofType: "x")) != nil && storeCount(reader) == 1, "reverting reads it again")
    typealias InitWithType = @convention(c) (AnyObject, Selector, UInt) -> Unmanaged<AnyObject>
    let initSelector = NSSelectorFromString("initWithConcurrencyType:")
    let allocated = contextClass.perform(NSSelectorFromString("alloc")).takeUnretainedValue()
    let initialize = unsafeBitCast(class_getMethodImplementation(contextClass, initSelector), to: InitWithType.self)
    let ownContext = initialize(allocated, initSelector, 2).takeRetainedValue()
    let given = NSPersistentDocument()
    given.setValue(ownContext, forKey: "managedObjectContext")
    check((given.managedObjectContext as AnyObject?) === ownContext
          && given.undoManager === (ownContext.value(forKey: "undoManager") as AnyObject?), "a context given is kept")
    try? FileManager.default.removeItem(at: stores)
}
