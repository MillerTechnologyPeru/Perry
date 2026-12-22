import AppKit
import Foundation

// A drawer: a window of its own beside its parent, opened and closed on an edge.

private final class DrawerLog: NSObject, NSDrawerDelegate {
    var log: [String] = []
    var allowOpen = true
    func drawerShouldOpen(_ sender: NSDrawer) -> Bool { log.append("shouldOpen"); return allowOpen }
    func drawerWillOpen(_ notification: Notification) { log.append("willOpen") }
    func drawerDidOpen(_ notification: Notification) { log.append("didOpen") }
    func drawerWillClose(_ notification: Notification) { log.append("willClose") }
    func drawerDidClose(_ notification: Notification) { log.append("didClose") }
}

func runDrawerTests() {
    let parent = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 300, height: 200), styleMask: [.titled], backing: .buffered, defer: true)
    parent.orderFront(nil)
    let drawer = NSDrawer(contentSize: NSSize(width: 80, height: 150), preferredEdge: .minX)
    check(drawer.state == 0 && drawer.preferredEdge == .minX, "a drawer starts closed, on its preferred edge")
    drawer.open()
    check(drawer.state == 0, "with no parent it does not open")

    let log = DrawerLog()
    drawer.delegate = log
    drawer.parentWindow = parent
    drawer.contentView = NSView(frame: NSRect(x: 0, y: 0, width: 80, height: 150))
    log.allowOpen = false
    drawer.open()
    check(drawer.state == 0 && log.log == ["shouldOpen"], "the delegate can keep it closed")

    log.allowOpen = true
    log.log = []
    drawer.open()
    check(drawer.state == 2 && drawer.edge == .minX, "it opens on its preferred edge")
    check(log.log == ["shouldOpen", "willOpen", "didOpen"], "the delegate hears it open")
    let host = parent.childWindows?.first
    check(host != nil && host?.contentView === drawer.contentView, "it shows in a child window of the parent")
    if let host { check(host.frame.maxX <= parent.frame.minX, "the child window is left of the parent") }

    log.log = []
    drawer.toggle(nil)
    check(drawer.state == 0 && log.log == ["willClose", "didClose"], "toggling an open drawer closes it")
    check(parent.childWindows?.isEmpty ?? true, "and its window goes")
    check(parent.drawers?.contains(drawer) ?? false, "the parent lists its drawers")
    parent.orderOut(nil)
}
