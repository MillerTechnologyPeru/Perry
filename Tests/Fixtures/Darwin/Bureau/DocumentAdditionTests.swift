import AppKit
import Foundation

// A document's presented file, lock and closing by window. Values were read
// back from the system's own AppKit on macOS 27.0.1 with the same calls.

private final class DocumentCloseListener: NSObject {
    var answers: [Bool] = []
    @objc func document(_ document: NSDocument, shouldClose: Bool, contextInfo: UnsafeMutableRawPointer?) { answers.append(shouldClose) }
}

func runDocumentAdditionTests() {
    _ = NSApplication.shared
    let document = NSDocument()
    check(document.presentedItemURL == nil && !document.isLocked, "a new document presents no file and is not locked")
    let url = URL(fileURLWithPath: NSTemporaryDirectory() + "DocumentAdditionTests-\(getpid()).txt")
    document.fileURL = url
    check(document.presentedItemURL == url, "the presented file is the document's file")

    let first = NSWindowController(window: NSWindow(contentRect: NSRect(x: 0, y: 0, width: 50, height: 50), styleMask: [.titled], backing: .buffered, defer: true))
    let second = NSWindowController(window: NSWindow(contentRect: NSRect(x: 0, y: 0, width: 50, height: 50), styleMask: [.titled], backing: .buffered, defer: true))
    document.addWindowController(first)
    document.addWindowController(second)
    let listener = DocumentCloseListener()
    let selector = #selector(DocumentCloseListener.document(_:shouldClose:contextInfo:))
    document.updateChangeCount(.changeDone)
    document.shouldCloseWindowController(first, delegate: listener, shouldClose: selector, contextInfo: nil)
    let deadline = Date().addingTimeInterval(1)
    while listener.answers.isEmpty && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
    check(listener.answers == [true], "another window may close an edited document's window: \(listener.answers)")
    document.removeWindowController(second)
    document.updateChangeCount(.changeCleared)
    document.shouldCloseWindowController(first, delegate: listener, shouldClose: selector, contextInfo: nil)
    let later = Date().addingTimeInterval(1)
    while listener.answers.count < 2 && Date() < later { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
    check(listener.answers == [true, true], "the last window of an unedited document may close: \(listener.answers)")
    document.close()
}
