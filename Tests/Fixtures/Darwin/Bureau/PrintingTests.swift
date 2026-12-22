import AppKit
import Foundation

// Print settings, print operations, the page setup and print panels and the
// help manager. The values were read back from the system's own AppKit on
// macOS 27.0.1 with the same calls.

/// A view that gives its own pages: three strips of its bounds.
private final class PagedView: NSView {
    var pagesDrawn: [Int] = []
    override func knowsPageRange(_ range: NSRangePointer) -> Bool {
        range.pointee = NSRange(location: 1, length: 3)
        return true
    }
    override func rectForPage(_ page: Int) -> NSRect { NSRect(x: 0, y: CGFloat(page - 1) * 10, width: 30, height: 10) }
    override func draw(_ dirtyRect: NSRect) {
        pagesDrawn.append(NSPrintOperation.current?.currentPage ?? 0)
        NSColor.red.setFill()
        dirtyRect.fill()
    }
}

private final class RunReceiver: NSObject {
    var answers: [Bool] = []
    @objc func printOperationDidRun(_ operation: NSPrintOperation, success: Bool, contextInfo: UnsafeMutableRawPointer?) { answers.append(success) }
}

func runPrintingTests() {
    let sheetWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100), styleMask: [.titled], backing: .buffered, defer: true)
    let info = NSPrintInfo()
    check(info.paperSize == NSSize(width: 612, height: 792), "the default paper is US Letter")
    check(info.paperName?.rawValue == "na-letter" && info.localizedPaperName == "US Letter", "the default paper is named")
    check(info.orientation == .portrait && info.scalingFactor == 1, "the default is upright and unscaled")
    check([info.leftMargin, info.rightMargin, info.topMargin, info.bottomMargin] == [0, 0, 0, 0], "the default margins are zero")
    check(info.isHorizontallyCentered && info.isVerticallyCentered, "the default is centered")
    check(info.horizontalPagination == .clip && info.verticalPagination == .automatic, "the default pagination")
    check(info.jobDisposition == .spool && !info.isSelectionOnly, "the default job is spooled")
    check(info.imageablePageBounds == NSRect(x: 18, y: 40, width: 576, height: 734), "the imageable bounds of US Letter")
    check(info.dictionary()[NSPrintInfo.AttributeKey.horizontalPagination] as? Int == 2, "pagination is kept under the attribute key")
    check(info.dictionary()[NSPrintInfo.AttributeKey("NSHorizonalPagination")] != nil, "the pagination key keeps its spelling")
    check(NSPrintInfo.AttributeKey.horizontalPagination.rawValue == "NSHorizonalPagination", "the pagination constant keeps its spelling")

    check(NSPrintInfo.shared === NSPrintInfo.shared && NSPrintInfo.shared !== info, "the shared settings are one object")

    func near(_ size: NSSize, _ width: CGFloat, _ height: CGFloat) -> Bool { abs(size.width - width) <= 1 && abs(size.height - height) <= 1 }
    info.orientation = .landscape
    check(info.paperSize == NSSize(width: 792, height: 612), "landscape turns the paper")
    info.paperSize = NSSize(width: 100, height: 200)
    check(info.orientation == .portrait && info.paperSize == NSSize(width: 100, height: 200), "an upright size makes the paper upright")
    check(info.paperName?.rawValue != "na-letter", "an odd size is not US Letter")
    info.paperSize = NSSize(width: 595.28, height: 841.89)
    check(info.paperName?.rawValue == "iso-a4" && info.orientation == .portrait, "the A4 size is named and sets the orientation")
    info.paperName = NSPrinter.PaperName("na-legal")
    check(near(info.paperSize, 612, 1008), "naming a paper sets its size")
    info.paperName = NSPrinter.PaperName("no such paper")
    check(info.paperName?.rawValue == "na-legal" && near(info.paperSize, 612, 1008), "an unknown paper name is ignored")
    let turned = NSPrintInfo()
    turned.paperSize = NSSize(width: 842, height: 595)
    check(turned.paperName?.rawValue == "iso-a4" && turned.orientation == .landscape, "a known paper on its side is landscape")
    turned.paperName = NSPrinter.PaperName("na-legal")
    check(near(turned.paperSize, 1008, 612), "a paper named in landscape lies on its side")

    info.leftMargin = 5
    check(info.dictionary()[NSPrintInfo.AttributeKey.leftMargin] as? Double == 5, "a margin is kept in the dictionary")
    let copy = info.copy() as! NSPrintInfo
    check(copy !== info && copy.leftMargin == 5 && copy.paperSize == info.paperSize, "a copy has the same settings")
    copy.leftMargin = 9
    check(info.leftMargin == 5, "a copy is separate")

    let fromDictionary = NSPrintInfo(dictionary: [.topMargin: 11])
    check(fromDictionary.topMargin == 11 && fromDictionary.leftMargin == 0 && fromDictionary.paperSize.width == 612, "a dictionary is laid over the defaults")

    let archive = try? NSKeyedArchiver.archivedData(withRootObject: info, requiringSecureCoding: false)
    let decoded = archive.flatMap { try? NSKeyedUnarchiver.unarchiveTopLevelObjectWithData($0) } as? NSPrintInfo
    check(decoded?.leftMargin == 5 && decoded?.paperSize == info.paperSize, "settings survive an archive")
    let top = archive.flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) } as? [String: Any]
    let root = (top?["$objects"] as? [Any])?.dropFirst().first as? [String: Any]
    check(root?["NSAttributes"] != nil, "settings are archived under NSAttributes")

    // An operation copies its settings and starts with the panels shown.
    let view = NSView(frame: NSRect(x: 0, y: 0, width: 10, height: 10))
    check(NSPrintOperation.current == nil, "no operation runs at first")
    let operation = NSPrintOperation(view: view)
    check(operation.showsPrintPanel && operation.showsProgressPanel, "an operation shows its panels")
    check(operation.jobTitle == nil && !operation.isCopyingOperation && !operation.canSpawnSeparateThread, "an operation's defaults")
    check(operation.printInfo !== NSPrintInfo.shared, "an operation copies the shared settings")
    check(operation.pageOrder == .ascendingPageOrder && operation.currentPage == 0, "pages go up from none")
    check(operation.preferredRenderingQuality == .best && operation.view === view, "an operation keeps its view")

    let pdf = NSMutableData()
    let pdfOperation = NSPrintOperation.pdfOperation(with: view, inside: view.bounds, to: pdf)
    check(pdfOperation.isCopyingOperation && pdfOperation.showsPrintPanel, "a PDF operation copies")
    check(pdfOperation.run(), "a PDF operation runs")
    check(pdf.length > 0 && String(decoding: (pdf as Data).prefix(5), as: UTF8.self) == "%PDF-", "a PDF operation writes PDF")
    check(NSPrintOperation.current == nil, "the operation is over after it runs")

    let paged = PagedView(frame: NSRect(x: 0, y: 0, width: 30, height: 30))
    let pagedURL = FileManager.default.temporaryDirectory.appendingPathComponent("appkit-printing-\(getpid()).pdf")
    try? FileManager.default.removeItem(at: pagedURL)
    let saving = NSPrintInfo()
    saving.jobDisposition = .save
    saving.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = pagedURL
    let savingOperation = NSPrintOperation(view: paged, printInfo: saving)
    savingOperation.showsPrintPanel = false
    savingOperation.showsProgressPanel = false
    let receiver = RunReceiver()
    savingOperation.runModal(for: sheetWindow, delegate: receiver, didRun: #selector(RunReceiver.printOperationDidRun(_:success:contextInfo:)), contextInfo: nil)
    check(receiver.answers == [true], "the delegate hears that the job ran")
    let document = CGPDFDocument(pagedURL as CFURL)
    check(document?.numberOfPages == 3, "a view's own pages are each printed")
    check(paged.pagesDrawn == [1, 2, 3], "each page is drawn as the current page")
    check(savingOperation.pageRange == NSRange(location: 1, length: 3), "the operation knows the pages it printed")
    try? FileManager.default.removeItem(at: pagedURL)

    NSPrintOperation.current = operation
    check(NSPrintOperation.current === operation, "the current operation can be set")
    operation.cleanUp()
    check(NSPrintOperation.current == nil, "cleaning up clears the current operation")

    let layout = NSPageLayout()
    check(layout.accessoryControllers.isEmpty && layout.printInfo == nil, "a page layout starts empty")
    let panel = NSPrintPanel()
    check(panel.options == [.showsCopies, .showsPageRange], "a print panel shows copies and the page range")
    check(panel.defaultButtonTitle() == nil && panel.jobStyleHint == nil && panel.helpAnchor == nil, "a print panel's defaults")

    check(NSPrinter(name: "no such printer \(getpid())") == nil, "an unknown printer is not found")
    check(NSPrinter.printerNames.count == NSPrinter.printerTypes.count, "each printer has a kind")

    let help = NSHelpManager.shared
    check(help === NSHelpManager.shared && !NSHelpManager.isContextHelpModeActive, "one help manager, not in help mode")
    help.setContextHelp(NSAttributedString(string: "hi"), for: view)
    check(help.contextHelp(for: view)?.string == "hi", "context help is kept")
    help.removeContextHelp(for: view)
    check(help.contextHelp(for: view) == nil, "context help is removed")
}
