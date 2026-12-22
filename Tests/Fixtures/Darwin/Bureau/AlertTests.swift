import AppKit
import Foundation

// Alerts. The values were read back from the system's own AppKit on
// macOS 27.0.1 with the same calls; button presses are made by the test.

private final class AlertSheetListener: NSObject {
    var codes: [Int] = []
    @objc func alertDidEnd(_ alert: NSAlert, returnCode: Int, contextInfo: UnsafeMutableRawPointer?) { codes.append(returnCode) }
}

private final class AlertHelpDelegate: NSObject, NSAlertDelegate {
    var asked = 0
    func alertShowHelp(_ alert: NSAlert) -> Bool { asked += 1; return true }
}

func runAlertTests() {
    let alert = NSAlert()
    check(alert.messageText.isEmpty && alert.informativeText.isEmpty && alert.alertStyle == .warning, "an alert's defaults")
    check(!alert.showsHelp && alert.helpAnchor == nil && !alert.showsSuppressionButton && alert.accessoryView == nil, "more defaults")
    check(alert.buttons.map(\.title) == ["OK"] && alert.buttons.first?.tag == 0, "an alert with no buttons shows OK, answering 0")
    check(alert.suppressionButton != nil && alert.suppressionButton?.state == .off, "the check box exists before it shows")
    check(alert.icon.size == NSSize(width: 128, height: 128), "the icon is the application's")
    alert.icon = nil
    check(alert.icon != nil, "the icon comes back")

    let save = alert.addButton(withTitle: "Save")
    let cancel = alert.addButton(withTitle: "Cancel")
    let dontSave = alert.addButton(withTitle: "Don't Save")
    check(alert.buttons == [save, cancel, dontSave], "added buttons replace OK")
    check([save, cancel, dontSave].map(\.tag) == [1000, 1001, 1002], "the buttons answer from 1000")
    check(save.keyEquivalent == "\r" && cancel.keyEquivalent == "\u{1b}", "Return and Escape")
    check(dontSave.keyEquivalent == "d" && dontSave.keyEquivalentModifierMask == .command, "Command-D for Don't Save")
    check(save.target === alert && save.action != nil, "the buttons act on the alert")

    alert.messageText = "Hello"
    alert.informativeText = "Info"
    alert.showsSuppressionButton = true
    alert.layout()
    check(alert.window.frame.width == 260, "the panel is 260 points wide: \(alert.window.frame)")
    check(save.frame.height == 28 && save.frame.width == 228, "three buttons fill a column: \(save.frame)")
    check(save.frame.minY > dontSave.frame.minY && dontSave.frame.minY > cancel.frame.minY, "the first button is on top and the second at the bottom")
    check(alert.suppressionButton?.superview != nil, "the check box shows")

    let two = NSAlert()
    two.messageText = "Two"
    let ok = two.addButton(withTitle: "OK")
    let no = two.addButton(withTitle: "Cancel")
    two.layout()
    check(ok.frame.width == 110 && no.frame.width == 110 && ok.frame.minX > no.frame.minX, "two buttons side by side, the first at the right")

    let error = NSError(domain: "D", code: 3, userInfo: [NSLocalizedDescriptionKey: "Desc", NSLocalizedRecoverySuggestionErrorKey: "Sugg",
                                                         NSLocalizedRecoveryOptionsErrorKey: ["A", "B"]])
    let errorAlert = NSAlert(error: error)
    check(errorAlert.messageText == "Desc" && errorAlert.informativeText == "Sugg" && errorAlert.buttons.map(\.title) == ["A", "B"],
          "an error's alert")
    check(errorAlert.alertStyle == .critical, "an error's alert is critical")
    let plain = NSAlert(error: NSError(domain: "D", code: 3))
    check(plain.informativeText.isEmpty && plain.buttons.map(\.title) == ["OK"], "an error without suggestion or options")

    let modal = NSAlert()
    modal.addButton(withTitle: "A")
    modal.addButton(withTitle: "B")
    modal.addButton(withTitle: "C")
    modal.addButton(withTitle: "D")
    DispatchQueue.main.async { modal.buttons[3].performClick(nil) }
    check(modal.runModal().rawValue == 1003, "the fourth button answers 1003")
    let implicit = NSAlert()
    DispatchQueue.main.async { implicit.buttons.first?.performClick(nil) }
    check(implicit.runModal().rawValue == 0, "the implicit OK answers 0")

    let window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 400, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    let sheet = NSAlert()
    sheet.addButton(withTitle: "One")
    sheet.addButton(withTitle: "Two")
    var answer: NSApplication.ModalResponse?
    sheet.beginSheetModal(for: window) { answer = $0 }
    sheet.buttons[1].performClick(nil)
    RunLoop.current.run(until: Date().addingTimeInterval(0.5))
    check(answer?.rawValue == 1001, "the sheet's handler hears the second button: \(String(describing: answer))")

    let listener = AlertSheetListener()
    let older = NSAlert()
    older.addButton(withTitle: "One")
    older.beginSheetModal(for: window, modalDelegate: listener, didEnd: #selector(AlertSheetListener.alertDidEnd(_:returnCode:contextInfo:)), contextInfo: nil)
    older.buttons[0].performClick(nil)
    RunLoop.current.run(until: Date().addingTimeInterval(0.5))
    check(listener.codes == [1000], "the older sheet tells its delegate: \(listener.codes)")
    window.close()
}
