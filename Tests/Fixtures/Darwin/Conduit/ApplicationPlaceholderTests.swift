import AppKit
import Foundation

// The application's, responder's, cursor's, screen's and box's members that
// were placeholders, checked against what the system's AppKit was observed to
// do on macOS 27.0.1. The same program passes built against the system's
// framework.

/// A responder at the end of a chain that records the editing messages it gets.
private final class EditingSink: NSResponder {
    var log: [String] = []
    override func insertText(_ insertString: Any) { log.append("insert \(insertString)") }
    override func moveForward(_ sender: Any?) { log.append("moveForward") }
    override func restoreUserActivityState(_ userActivity: NSUserActivity) { log.append("restore") }
    override func beginGesture(with event: NSEvent) { log.append("begin") }
    override func endGesture(with event: NSEvent) { log.append("end") }
    override func presentError(_ error: Error) -> Bool {
        log.append("present \((error as NSError).code)")
        return true
    }
}

/// A responder that changes the errors it is given before they go on.
private final class ErrorChanger: NSResponder {
    override func willPresentError(_ error: Error) -> Error {
        NSError(domain: "changed", code: (error as NSError).code + 1)
    }
}

/// A responder that names a restorable key path.
private final class Titled: NSResponder {
    @objc var title = "start"
    override class var restorableStateKeyPaths: [String] { ["title"] }
}

/// The objects of a keyed archive, as text, without its class records.
private func archivedKeys(_ object: Any) -> [String: Any] {
    guard let data = try? NSKeyedArchiver.archivedData(withRootObject: object, requiringSecureCoding: false),
          let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
          let objects = plist["$objects"] as? [Any], objects.count > 1,
          let root = objects[1] as? [String: Any] else { return [:] }
    return root
}

private func checkResponderPlaceholders() {
    let responder = NSResponder()
    check(responder.wantsScrollEventsForSwipeTracking(on: .horizontal) == false, "a responder does not track swipes")
    check(responder.wantsForwardedScrollEvents(for: .vertical) == false, "a responder does not take forwarded scroll events")
    check(responder.supplementalTarget(forAction: #selector(NSResponder.mouseDown(with:)), sender: nil) == nil, "there is no supplemental target")
    check(NSResponder.restorableStateKeyPaths.isEmpty, "a responder saves no key paths")
    check(NSResponder.allowedClasses(forRestorableStateKeyPath: "x").isEmpty, "no classes are allowed for a key path")
    responder.flushBufferedKeyEvents()

    // Answered by a plain responder, or not, as the system's is.
    for name in ["flushBufferedKeyEvents", "showContextHelp:", "beginGestureWithEvent:", "endGestureWithEvent:", "presentError:",
                 "willPresentError:", "presentError:modalForWindow:delegate:didPresentSelector:contextInfo:", "performMnemonic:",
                 "interfaceStyle", "setInterfaceStyle:", "encodeRestorableStateWithCoder:", "encodeRestorableStateWithCoder:backgroundQueue:",
                 "restoreStateWithCoder:", "supplementalTargetForAction:sender:", "insertText:", "doCommandBySelector:",
                 "restoreUserActivityState:", "encodeWithCoder:"] {
        check(responder.responds(to: Selector(name)), "a responder answers \(name)")
    }
    for name in ["newWindowForTab:", "showWritingTools:", "performTextFinderAction:", "moveForward:", "insertNewline:", "selectAll:"] {
        check(!responder.responds(to: Selector(name)), "a plain responder does not answer \(name)")
    }
    check(NSResponder.conforms(to: NSCoding.self), "a responder can be archived")
    let writingTools = Selector(("showWritingTools:"))
    check(NSApplication.instancesRespond(to: writingTools), "the application answers showWritingTools:")
    NSApplication.shared.perform(writingTools, with: nil)
    check(true, "showWritingTools: with no key window does nothing")

    // The deprecated members, which Swift does not import.
    let mnemonic = responder.perform(Selector(("performMnemonic:")), with: "x")
    check(mnemonic == nil, "performMnemonic: answers no")
    typealias SetStyle = @convention(c) (AnyObject, Selector, UInt) -> Void
    typealias GetStyle = @convention(c) (AnyObject, Selector) -> UInt
    let setStyle = Selector(("setInterfaceStyle:")), getStyle = Selector(("interfaceStyle"))
    unsafeBitCast(responder.method(for: setStyle), to: SetStyle.self)(responder, setStyle, 2)
    check(unsafeBitCast(responder.method(for: getStyle), to: GetStyle.self)(responder, getStyle) == 0, "the interface style stays none")

    // Editing commands and text go up the chain; activities are not passed on.
    let first = NSResponder(), sink = EditingSink()
    first.nextResponder = sink
    first.insertText("hi")
    first.doCommand(by: #selector(NSResponder.moveForward(_:)))
    first.doCommand(by: Selector(("noSuchCommand:")))
    first.restoreUserActivityState(NSUserActivity(activityType: "test.activity"))
    let event = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                                   subtype: 0, data1: 0, data2: 0)!
    first.beginGesture(with: event)
    first.endGesture(with: event)
    check(sink.log == ["insert hi", "moveForward", "begin", "end"], "text, commands and gestures go up the chain: \(sink.log)")
    let lone = NSResponder()
    lone.insertText("dropped")
    lone.doCommand(by: #selector(NSResponder.moveLeft(_:)))

    // Errors are offered to each responder on the way up.
    sink.log = []
    let changer = ErrorChanger()
    changer.nextResponder = sink
    let error = NSError(domain: "test", code: 7)
    check(changer.presentError(error), "the answer comes from up the chain")
    check(sink.log == ["present 8"], "the error is changed before it goes on: \(sink.log)")
    check((responder.willPresentError(error) as NSError) === error, "a plain responder shows the error as it is")

    // Restorable state is the class's key paths.
    let plainCoder = NSKeyedArchiver(requiringSecureCoding: false)
    responder.encodeRestorableState(with: plainCoder)
    plainCoder.finishEncoding()
    let plainTop = (try? PropertyListSerialization.propertyList(from: plainCoder.encodedData, format: nil) as? [String: Any])?["$top"] as? [String: Any]
    check(plainTop?.isEmpty == true, "a plain responder writes no state")
    let titled = Titled()
    titled.title = "saved"
    let coder = NSKeyedArchiver(requiringSecureCoding: false)
    titled.encodeRestorableState(with: coder)
    coder.finishEncoding()
    let titledTop = (try? PropertyListSerialization.propertyList(from: coder.encodedData, format: nil) as? [String: Any])?["$top"] as? [String: Any]
    check(titledTop?.isEmpty == true, "the restorable key paths are not written by the responder itself")
    if let reader = try? NSKeyedUnarchiver(forReadingFrom: coder.encodedData) {
        titled.title = "kept"
        titled.restoreState(with: reader)
        check(titled.title == "kept", "restoring an empty state changes nothing")
    }

    // Archiving writes the next responder as a reference.
    let keys = archivedKeys(responder)
    check(keys["NSNextResponder"] != nil, "the next responder is archived")
}

private func checkApplicationPlaceholders() {
    let app = NSApplication.shared
    if #available(macOS 26.0, *) {
        check(app.applicationShouldSuppressHighDynamicRangeContent, "high dynamic range content is suppressed")
    }
    check(app.tryToPerform(#selector(NSApplication.unhideWithoutActivation), with: nil), "the application performs its own actions")
    check(!app.tryToPerform(Selector(("noSuchAction:")), with: nil), "an action nobody has is not performed")
    check(app.validRequestor(forSendType: .string, returnType: nil) == nil, "there is no requestor without a delegate")
    for name in ["orderFrontCharacterPalette:", "runPageLayout:", "showHelp:", "activateContextHelpMode:", "toggleTouchBarCustomizationPalette:",
                 "runModalForWindow:relativeToWindow:", "beginModalSessionForWindow:relativeToWindow:", "disableRelaunchOnLogin",
                 "enableRelaunchOnLogin", "extendStateRestoration", "completeStateRestoration"] {
        check(app.responds(to: Selector(name)), "the application answers \(name)")
    }
    check(!app.responds(to: Selector(("application:printFiles:"))), "the application does not answer the delegate's printFiles")
    check(NSApplication.responds(to: Selector(("detachDrawingThread:toTarget:withObject:"))), "the class detaches drawing threads")

    // The Windows menu.
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100), styleMask: [.titled], backing: .buffered, defer: true)
    let previous = app.windowsMenu
    let menu = NSMenu(title: "Window")
    app.windowsMenu = menu
    app.addWindowsItem(window, title: "First", filename: false)
    check(menu.items.count == 1 && menu.items.first?.title == "First", "the window gets an item")
    check(menu.items.first?.action == #selector(NSWindow.makeKeyAndOrderFront(_:)) && menu.items.first?.target === window,
          "the item brings the window forward")
    app.addWindowsItem(window, title: "Other", filename: false)
    check(menu.items.map(\.title) == ["First"], "a window with an item keeps it")
    window.title = "Renamed"
    app.updateWindowsItem(window)
    check(menu.items.map(\.title) == ["First"], "updating keeps the title given")
    app.removeWindowsItem(window)
    check(menu.items.isEmpty, "the item is taken out")
    app.windowsMenu = previous

    // Searching user interface strings.
    func search(_ needle: String, _ text: String, _ range: NSRange? = nil) -> NSRange? {
        var found = NSRange(location: 9, length: 9)
        let hit = app.searchString(needle, inUserInterfaceItemString: text, range: range ?? NSRange(location: 0, length: (text as NSString).length), found: &found)
        if !hit { check(found.location == NSNotFound && found.length == 0, "a miss reports no range for \(needle)") }
        return hit ? found : nil
    }
    check(search("lo", "Hello World") == nil, "a match must start a word")
    check(search("WOR", "Hello World") == NSRange(location: 6, length: 5), "case is ignored and the whole word is found")
    check(search("Hel", "Hello World") == NSRange(location: 0, length: 5), "the first word matches")
    check(search("hello w", "Hello World") == NSRange(location: 0, length: 5), "the found range is the word the match starts in")
    check(search("wor", "Hello World", NSRange(location: 0, length: 9)) == NSRange(location: 6, length: 3), "the word is cut at the range's end")
    check(search("wor", "Hello-World") == NSRange(location: 6, length: 5), "punctuation starts a word")
    check(search("Wor", "HelloWorld") == nil, "a capital inside a word does not start one")
    check(search("", "Hello") == nil, "an empty string matches nothing")
    check(search("cafe", "Café") == nil, "accents count")
    check(search("w", "Hello World", NSRange(location: 6, length: 5)) == NSRange(location: 6, length: 5), "a match inside the range")
    check(search("o", "Hello World", NSRange(location: 6, length: 5)) == nil, "the inside of a word is not a start")
    check(search("w", "Hello World", NSRange(location: 7, length: 4)) == nil, "word starts are judged in the whole string")

    // There is no window state to restore.
    var called = false
    let state = try? NSKeyedUnarchiver(forReadingFrom: NSKeyedArchiver.archivedData(withRootObject: 1, requiringSecureCoding: false))
    if let state {
        check(!app.restoreWindow(withIdentifier: NSUserInterfaceItemIdentifier("nope"), state: state) { _, _ in called = true },
              "an unknown window is not restored")
    }
    check(!called, "the handler is not called for a window that is not restored")
}

private func checkCursorPlaceholders() {
    check(NSCursor.zoomIn === NSCursor.zoomIn && NSCursor.zoomOut === NSCursor.zoomOut, "the zoom cursors are shared")
    check(NSCursor.zoomIn !== NSCursor.zoomOut && NSCursor.zoomIn !== NSCursor.arrow, "the zoom cursors are distinct")
    check(NSCursor.columnResize === NSCursor.columnResize && NSCursor.rowResize !== NSCursor.columnResize, "the resize cursors are shared")
    check(NSCursor.columnResize === NSCursor.resizeLeftRight && NSCursor.rowResize === NSCursor.resizeUpDown,
          "the divider cursors are the both-ways resize cursors")
    check(NSCursor.columnResize(directions: .all) === NSCursor.columnResize, "both ways is the plain column resize cursor")
    check(NSCursor.columnResize(directions: .left) === NSCursor.resizeLeft && NSCursor.columnResize(directions: .right) === NSCursor.resizeRight,
          "one way is the matching resize cursor")
    check(NSCursor.columnResize(directions: []) === NSCursor.arrow && NSCursor.rowResize(directions: []) === NSCursor.arrow,
          "no direction is the arrow")
    check(NSCursor.rowResize(directions: .up) === NSCursor.resizeUp && NSCursor.rowResize(directions: .down) === NSCursor.resizeDown,
          "up and down are the matching resize cursors")
    check(NSCursor.frameResize(position: .topLeft, directions: .all) === NSCursor.frameResize(position: .topLeft, directions: .all),
          "a frame resize cursor is shared")
    check(NSCursor.frameResize(position: .top, directions: .inward) === NSCursor.frameResize(position: .bottom, directions: .outward),
          "an edge dragged in looks like the opposite edge dragged out")
    check(NSCursor.frameResize(position: .topLeft, directions: .inward) !== NSCursor.frameResize(position: .topLeft, directions: .outward),
          "in and out differ")
    check(NSCursor.frameResize(position: .left, directions: []) === NSCursor.arrow, "a frame with no direction is the arrow")
    check(NSCursor.supportsSecureCoding, "cursors are archived securely")

    let image = NSImage(size: NSSize(width: 16, height: 16))
    let cursor = NSCursor(image: image, hotSpot: NSPoint(x: 3, y: 4))
    let keys = archivedKeys(cursor)
    check(keys["NSHotSpot"] != nil && keys["NSImage"] != nil, "a cursor archives its image and hot spot")
    if let data = try? NSKeyedArchiver.archivedData(withRootObject: cursor, requiringSecureCoding: true),
       let back = try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSCursor.self, from: data) {
        check(back.hotSpot == NSPoint(x: 3, y: 4) && back.image.size == NSSize(width: 16, height: 16), "a cursor reads back")
    } else {
        check(false, "a cursor archives and reads back")
    }
    // With the application made, a standard cursor archives its shape and reads back as itself.
    _ = NSApplication.shared
    for standard in [NSCursor.arrow, NSCursor.iBeam, NSCursor.zoomIn, NSCursor.columnResize(directions: .left)] {
        let shape = archivedKeys(standard)["NSCursorType"] as? Int
        let data = try? NSKeyedArchiver.archivedData(withRootObject: standard, requiringSecureCoding: true)
        let back = data.flatMap { try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSCursor.self, from: $0) }
        check(back === standard, "a standard cursor reads back as the shared one")
        check(shape != nil, "a standard cursor archives its shape")
    }
    check(archivedKeys(NSCursor.arrow)["NSCursorType"] as? Int == 0 && archivedKeys(NSCursor.zoomIn)["NSCursorType"] as? Int == 42,
          "the shapes are numbered as the system numbers them")
    check(archivedKeys(cursor)["NSCursorType"] == nil, "a custom cursor archives no shape")

    let hinted = NSCursor(image: image, foregroundColorHint: .red, backgroundColorHint: nil, hotSpot: NSPoint(x: 1, y: 2))
    check(hinted.hotSpot == NSPoint(x: 1, y: 2) && hinted.image === image, "the colour hints are ignored")
}

private func checkScreenPlaceholders() {
    guard let screen = NSScreen.main else { return check(false, "there is a main screen") }
    var depths: [Int32] = []
    var pointer = screen.supportedWindowDepths
    while pointer.pointee.rawValue != 0 {
        depths.append(pointer.pointee.rawValue)
        pointer += 1
    }
    check(depths == [264, 516, 520, 528, 544], "the supported depths: \(depths)")
    check(screen.canRepresent(NSDisplayGamut(rawValue: 1)!), "a screen shows sRGB")
    if #available(macOS 27.0, *) {
        check(screen.touchCapabilities.isEmpty, "the screen takes no touches")
    }
    let link = screen.displayLink(target: screen, selector: #selector(getter: NSScreen.frame))
    link.invalidate()
}

private func checkBoxPlaceholders() {
    let box = NSBox()
    let set = Selector(("setTitleWithMnemonic:"))
    for (given, shown) in [("&File && Edit", "File && Edit"), ("A&&b", "A&b"), ("a&b&c", "ab&c"), ("ab&", "ab"), ("&", ""), ("plain", "plain")] {
        _ = box.perform(set, with: given)
        check(box.title == shown, "\(given) is shown as \(shown), not \(box.title)")
    }
}

func runApplicationPlaceholderTests() {
    checkResponderPlaceholders()
    checkApplicationPlaceholders()
    checkCursorPlaceholders()
    checkScreenPlaceholders()
    checkBoxPlaceholders()
}
