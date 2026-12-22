import AppKit
import Foundation

// Dock tiles. The values were read back from the system's own AppKit on
// macOS 27.0.1 with the same calls, in a program without a bundle.

func runDockTileTests() {
    let app = NSApplication.shared
    let tile = app.dockTile
    check(app.dockTile === tile && tile.owner === app, "the application has one tile")
    check(tile.size == NSSize(width: 128, height: 128), "a tile is 128 points")
    check(!tile.showsApplicationBadge && tile.badgeLabel == nil && tile.contentView == nil, "the application tile's defaults")
    tile.badgeLabel = "3"
    check(tile.badgeLabel == "3", "a badge")
    tile.badgeLabel = ""
    check(tile.badgeLabel == "", "an empty badge is kept")
    tile.badgeLabel = nil
    tile.showsApplicationBadge = true
    check(!tile.showsApplicationBadge, "the application's tile does not take the badge setting")

    let view = NSView(frame: NSRect(x: 0, y: 0, width: 10, height: 10))
    tile.contentView = view
    check(tile.contentView === view && view.frame == NSRect(x: 0, y: 0, width: 128, height: 128), "the view is sized to the tile")
    tile.display()
    tile.contentView = nil
    tile.display()

    check(app.applicationIconImage.size == NSSize(width: 128, height: 128), "the icon is tile-sized")
    let icon = NSImage(size: NSSize(width: 64, height: 64))
    app.applicationIconImage = icon
    check(app.applicationIconImage !== icon && app.applicationIconImage.size == NSSize(width: 64, height: 64), "the icon set is copied")
    app.applicationIconImage = nil
    check(app.applicationIconImage.size == NSSize(width: 128, height: 128), "nil brings the icon back")

    let first = app.requestUserAttention(.criticalRequest)
    let second = app.requestUserAttention(.informationalRequest)
    check(second == first + 1, "requests are numbered in order: \(first) \(second)")
    app.cancelUserAttentionRequest(first)
    app.cancelUserAttentionRequest(second)

    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.titled], backing: .buffered, defer: true)
    let windowTile = window.dockTile
    check(window.dockTile === windowTile && windowTile.owner === window && windowTile !== tile, "a window has its own tile")
    check(windowTile.size == NSSize(width: 128, height: 128) && windowTile.showsApplicationBadge, "a window tile shows the application's badge")
    windowTile.showsApplicationBadge = false
    check(!windowTile.showsApplicationBadge, "a window tile takes the badge setting")
}
