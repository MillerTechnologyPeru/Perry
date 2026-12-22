import AppKit
import Foundation

// The older printer questions, the Printing Manager's objects and the older
// print panel sheet. Values were read back from the system's own AppKit on
// macOS 27.0.1 with the same calls.

private final class PrintPanelListener: NSObject {
    var codes: [Int] = []
    @objc func panelDidEnd(_ panel: NSPrintPanel, returnCode: Int, contextInfo: UnsafeMutableRawPointer?) { codes.append(returnCode) }
}

func runPrintingAdditionTests() {
    let info = NSPrintInfo()
    let session = info.pmPrintSession()
    check(info.pmPrintSession() == session, "the session is made once")
    check(info.pmPageFormat() == info.pmPageFormat() && info.pmPrintSettings() == info.pmPrintSettings(), "the format and settings are made once")
    var paper = PMRect()
    check(PMGetAdjustedPaperRect(OpaquePointer(info.pmPageFormat()), &paper) == noErr && paper.right > paper.left, "the format has a paper")
    info.updateFromPMPageFormat()
    info.updateFromPMPrintSettings()

    check(NSPrinter.perform(Selector(("printerWithName:domain:includeUnavailable:")), with: "No Such Printer Here", with: nil) == nil,
          "no printer of an unknown name")

    let panel = NSPrintPanel()
    let view = NSView(frame: .zero)
    // The older panel methods are unavailable to Swift callers, so they are sent as messages.
    panel.perform(Selector(("setAccessoryView:")), with: view)
    check(panel.perform(Selector(("accessoryView")))?.takeUnretainedValue() === view, "the accessory view is kept")
    panel.perform(Selector(("updateFromPrintInfo")))
    panel.perform(Selector(("finalWritePrintInfo")))
}
