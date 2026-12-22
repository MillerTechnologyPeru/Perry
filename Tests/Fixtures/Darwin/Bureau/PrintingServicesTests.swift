import AppKit
import Foundation

// PDF info and its archive, paper sizes by name, the default printer, print
// settings, taking settings from a PDF info, the older print operation and
// page layout messages, and EPS operations. The values were read back from
// the system's own AppKit on macOS 27.0.1 with the same calls.

// Messages deprecated before macOS 10.10 cannot be named in Swift, so they
// are sent through their implementations.

private func implementation<T>(_ receiver: AnyObject, _ selector: String, as type: T.Type) -> (T, Selector)? {
    let sel = NSSelectorFromString(selector)
    guard let method = class_getMethodImplementation(object_getClass(receiver), sel) else { return nil }
    return (unsafeBitCast(method, to: type), sel)
}

private func paperSize(_ name: String) -> NSSize {
    typealias SizeFor = @convention(c) (AnyObject, Selector, NSString?) -> NSSize
    guard let (send, sel) = implementation(NSPrintInfo.self, "sizeForPaperName:", as: SizeFor.self) else { return NSSize(width: -1, height: -1) }
    return send(NSPrintInfo.self, sel, name as NSString)
}

func runPrintingServicesTests() {
    // PDF info.
    let info = NSPDFInfo()
    check(info.url == nil && info.isFileExtensionHidden && info.tagNames.isEmpty && info.orientation == .portrait
          && info.attributes.count == 0, "a new PDF info")
    check(info.paperSize == NSPrintInfo.shared.paperSize, "on the shared paper: \(info.paperSize)")
    info.url = URL(fileURLWithPath: "/tmp/out.pdf")
    info.tagNames = ["Red"]
    info.orientation = .landscape
    info.paperSize = NSSize(width: 100, height: 200)
    info.attributes[NSPrintInfo.AttributeKey.copies] = 2
    let copy = info.copy() as! NSPDFInfo
    check(copy !== info && copy.url == info.url && copy.tagNames == ["Red"] && copy.orientation == .landscape
          && copy.paperSize == NSSize(width: 100, height: 200) && copy.attributes[NSPrintInfo.AttributeKey.copies] as? Int == 2, "a copy")
    copy.attributes[NSPrintInfo.AttributeKey.copies] = 5
    check(info.attributes[NSPrintInfo.AttributeKey.copies] as? Int == 2, "with its own attributes")
    let archive = try! NSKeyedArchiver.archivedData(withRootObject: info, requiringSecureCoding: false)
    let reader = try! NSKeyedUnarchiver(forReadingFrom: archive)
    reader.requiresSecureCoding = false
    let root = reader.decodeObject(forKey: NSKeyedArchiveRootObjectKey) as? NSPDFInfo
    check(root == nil, "an archived PDF info does not decode")
    let plist = try! PropertyListSerialization.propertyList(from: archive, format: nil) as! [String: Any]
    let objects = plist["$objects"] as! [Any]
    let strings = Set(objects.compactMap { $0 as? String })
    let keys = Set(objects.compactMap { ($0 as? [String: Any])?.keys }.joined())
    check(keys.isSuperset(of: ["NSURL", "NSFileExtensionHidden", "NSTagNames", "NSOrientation", "NSPaperSize", "NSAttributes"]), "the archive's keys: \(keys.sorted())")
    check(strings.contains("{100, 200}"), "the paper size is written as a string")

    // Paper names.
    check(paperSize("Letter") == NSSize(width: 612, height: 792) && paperSize("A4") == NSSize(width: 595, height: 842)
          && paperSize("Legal") == NSSize(width: 612, height: 1008), "the older paper names")
    check(paperSize("letter") == .zero && paperSize("na-letter") == .zero && paperSize("iso-a4") == .zero, "other names have no size")

    // The default printer.
    let before = NSPrintInfo.defaultPrinter?.name
    typealias SetPrinter = @convention(c) (AnyObject, Selector, NSPrinter?) -> Void
    if let (send, sel) = implementation(NSPrintInfo.self, "setDefaultPrinter:", as: SetPrinter.self) { send(NSPrintInfo.self, sel, nil) }
    check(NSPrintInfo.defaultPrinter?.name == before, "setting the default printer changes nothing")

    // Print settings.
    let printInfo = NSPrintInfo()
    printInfo.dictionary()[NSPrintInfo.AttributeKey.copies] = 3
    let settings = printInfo.printSettings
    check(settings[NSPrintInfo.SettingKey("com_apple_print_PrintSettings_PMCopies")] as? Int == 3, "copies come from the attributes: \(settings)")
    settings[NSPrintInfo.SettingKey("com_example_value")] = "kept"
    check(printInfo.printSettings[NSPrintInfo.SettingKey("com_example_value")] as? String == "kept", "values put in are kept")
    let fromPDF = NSPrintInfo()
    let pdf = NSPDFInfo()
    pdf.url = URL(fileURLWithPath: "/tmp/taken.pdf")
    pdf.orientation = .landscape
    fromPDF.takeSettings(from: pdf)
    check(fromPDF.jobDisposition == .save && (fromPDF.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] as? URL)?.lastPathComponent == "taken.pdf"
          && fromPDF.orientation == .landscape, "settings from a PDF info")

    // Print operations.
    let view = NSView(frame: NSRect(x: 0, y: 0, width: 20, height: 20))
    let operation = NSPrintOperation(view: view)
    check(operation.pdfPanel === operation.pdfPanel, "one PDF panel")
    typealias GetBool = @convention(c) (AnyObject, Selector) -> ObjCBool
    typealias SetBool = @convention(c) (AnyObject, Selector, ObjCBool) -> Void
    if let (send, sel) = implementation(operation, "setShowPanels:", as: SetBool.self) { send(operation, sel, false) }
    check(!operation.showsPrintPanel && !operation.showsProgressPanel, "hiding the panels hides both")
    check(implementation(operation, "showPanels", as: GetBool.self).map { $0.0(operation, $0.1).boolValue } == false, "and reads back")
    let eps = NSMutableData()
    let epsOperation = NSPrintOperation.epsOperation(with: view, inside: view.bounds, to: eps)
    epsOperation.showsPrintPanel = false
    epsOperation.showsProgressPanel = false
    check(epsOperation.run() && eps.length > 0 && String(decoding: eps.prefix(4), as: UTF8.self) == "%!PS", "the EPS operation writes PostScript")

    // Page layout.
    let layout = NSPageLayout()
    typealias SetView = @convention(c) (AnyObject, Selector, NSView?) -> Void
    if let (send, sel) = implementation(layout, "setAccessoryView:", as: SetView.self) { send(layout, sel, view) }
    check(layout.accessoryControllers.count == 1 && layout.accessoryControllers.first?.view === view, "an accessory view joins through a controller")
    let first = layout.accessoryControllers.first
    let other = NSView()
    if let (send, sel) = implementation(layout, "setAccessoryView:", as: SetView.self) { send(layout, sel, other) }
    check(layout.accessoryControllers.count == 1 && layout.accessoryControllers.first !== first && layout.accessoryControllers.first?.view === other,
          "another view replaces the controller")
    if let (send, sel) = implementation(layout, "setAccessoryView:", as: SetView.self) { send(layout, sel, nil) }
    let empty = layout.accessoryControllers.first?.view
    check(layout.accessoryControllers.count == 1 && empty != nil && empty !== other && empty?.subviews.isEmpty == true, "no view leaves an empty one")
}
