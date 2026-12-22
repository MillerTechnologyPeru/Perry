import AppKit
import Foundation

// The application's further members: modal sessions, old-style sheets and the Window menu.

private final class SheetEnd: NSObject {
    var codes: [Int] = []
    var context: UnsafeMutableRawPointer?
    @objc func sheetDidEnd(_ sheet: NSWindow, returnCode: Int, contextInfo: UnsafeMutableRawPointer?) {
        codes.append(returnCode)
        context = contextInfo
    }
}

func runApplicationMoreTests() {
    let app = NSApplication.shared
    check(app.context == nil && !app.isRegisteredForRemoteNotifications && app.enabledRemoteNotificationTypes == [], "no context and no remote notifications")
    check(!app.isAutomaticCustomizeTouchBarMenuItemEnabled, "no touch bar item")
    check(app.orderedDocuments.isEmpty, "no documents are open")

    // A modal session runs while nothing stops it.
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100), styleMask: [.titled], backing: .buffered, defer: true)
    let session = app.beginModalSession(for: window)
    check(app.modalWindow === window && window.isVisible, "the session's window is shown and modal")
    check(app.runModalSession(session) == .continue, "the session goes on")
    app.stopModal(withCode: .OK)
    check(app.runModalSession(session) == .OK, "once stopped it gives the code")
    app.endModalSession(session)
    check(app.modalWindow == nil, "ending it leaves no modal window")
    window.orderOut(nil)

    // An old-style sheet tells its delegate's selector with the code and context.
    let parent = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 200), styleMask: [.titled], backing: .buffered, defer: true)
    let sheet = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 100, height: 50), styleMask: [.titled], backing: .buffered, defer: true)
    let end = SheetEnd()
    var marker = 7
    withUnsafeMutablePointer(to: &marker) { context in
        app.beginSheet(sheet, modalFor: parent, modalDelegate: end, didEnd: #selector(SheetEnd.sheetDidEnd(_:returnCode:contextInfo:)), contextInfo: context)
        check(parent.attachedSheet === sheet, "the sheet is attached")
        app.endSheet(sheet, returnCode: 42)
        check(end.codes == [42] && end.context == UnsafeMutableRawPointer(context), "the delegate hears the code and the context")
    }
    check(parent.attachedSheet == nil, "the sheet is gone")

}
