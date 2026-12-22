import AppKit
import Foundation

// Window settings. Defaults and relations were read back from the system's
// own AppKit with the same calls (macOS 27.0.1).

func runWindowSettingsTests() {

    let w = NSWindow(contentRect: NSRect(x: 100, y: 200, width: 400, height: 300), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: true)
    check(w.level.rawValue == 0 && w.isMovable && !w.isMovableByWindowBackground && !w.hidesOnDeactivate && w.canHide, "default level and movement")
    check(w.collectionBehavior.rawValue == 0 && w.animationBehavior.rawValue == 0 && w.titleVisibility.rawValue == 0 && !w.titlebarAppearsTransparent
          && w.toolbarStyle.rawValue == 0, "default behaviors")
    check(w.subtitle == "" && w.representedFilename == "" && w.representedURL == nil && !w.isDocumentEdited && !w.isExcludedFromWindowsMenu, "default document state")
    check(w.backingType == .buffered && w.sharingType.rawValue == 1 && !w.isSheet && w.sheets.isEmpty && w.attachedSheet == nil, "default backing and sheets")
    check(w.resizeIncrements == NSSize(width: 1, height: 1) && w.aspectRatio == .zero && w.contentResizeIncrements == NSSize(width: 1, height: 1), "default resize steps")
    check(w.contentMaxSize.width > 1e30 && w.contentMinSize == .zero, "no content limits")
    check(w.frameDescriptor == "100 200 400 332 0 0 2048 828 ", "the saved frame string holds the frame and the screen")
    w.contentMinSize = NSSize(width: 200, height: 100)
    check(w.minSize == NSSize(width: 200, height: 132) && w.contentMinSize == NSSize(width: 200, height: 100), "content minimum adds the title bar")
    w.minSize = NSSize(width: 250, height: 120)
    check(w.contentMinSize == NSSize(width: 250, height: 88), "and the frame minimum takes it away")
    w.contentMaxSize = NSSize(width: 800, height: 600)
    check(w.maxSize == NSSize(width: 800, height: 632), "likewise the maximum")
    w.setFrame(NSRect(x: 0, y: 0, width: 100, height: 50), display: false)
    check(w.frame.size == NSSize(width: 100, height: 50), "setting a frame is not held to the limits")

    let c = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled], backing: .buffered, defer: true)
    c.center()
    check(c.frame.origin == NSPoint(x: 824, y: 386), "QUIRK: center puts the window three quarters of the way up the free height")
    let cp = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled], backing: .buffered, defer: true)
    check(cp.cascadeTopLeft(from: NSPoint(x: 100, y: 500)) == NSPoint(x: 129, y: 471), "cascading moves 29 points right and down")
    check(c.convertToBacking(NSRect(x: 1, y: 2, width: 3, height: 4)) == NSRect(x: 2, y: 4, width: 6, height: 8), "backing conversion uses the scale")

    let child = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 40, height: 30), styleMask: [.titled], backing: .buffered, defer: true)
    c.addChildWindow(child, ordered: .above)
    check(c.childWindows?.count == 1 && child.parent === c, "a child window knows its parent")
    c.removeChildWindow(child)
    check(c.childWindows?.isEmpty == true && child.parent == nil, "and loses it")


    let name = "frameworkTestsSaved"
    NSWindow.removeFrame(usingName: name)
    check(!c.setFrameUsingName(name), "no saved frame yet")
    c.setFrame(NSRect(x: 10, y: 20, width: 300, height: 200), display: false)
    c.saveFrame(usingName: name)
    c.setFrame(NSRect(x: 0, y: 0, width: 50, height: 50), display: false)
    check(c.setFrameAutosaveName(name) && c.frameAutosaveName == name && c.frame == NSRect(x: 10, y: 20, width: 300, height: 200), "a saved frame is restored by name")
    NSWindow.removeFrame(usingName: name)
    c.representedFilename = "/tmp/a.txt"
    check(c.representedURL?.path == "/tmp/a.txt", "the represented path and URL are one")
}
