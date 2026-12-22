import AppKit
import Foundation

// The status bar and its items. Values marked QUIRK were read from the
// system's AppKit (macOS 27.0.1) through its public API.

func runStatusBarTests() {
    _ = NSApplication.shared
    let bar = NSStatusBar.system
    check(bar === NSStatusBar.system, "the system bar is one object")
    check(bar.thickness == 22 && !bar.isVertical, "QUIRK: the system bar is 22 points thick and horizontal")
    check(NSStatusBar().thickness == 20, "QUIRK: another bar is 20 points thick")

    let item = bar.statusItem(withLength: NSStatusItem.variableLength)
    check(item.length == -1 && item.isVisible && item.behavior.isEmpty && item.statusBar === bar, "a new item")
    check(item.menu == nil && item.view == nil && item.target == nil && item.action == nil, "with no menu, view or action")
    guard let button = item.button else { return check(false, "a new item has a button") }
    check(button.title == "" && !button.isBordered && button.imagePosition == .imageLeading && !button.appearsDisabled,
          "QUIRK: the button is untitled and borderless, its image leading")
    check(button.frame.size == NSSize(width: 16, height: 22), "QUIRK: an empty variable-length item is 16 wide, not \(button.frame.size)")
    check(button.window != nil, "the button sits in a window of its own")
    let serial = Int(item.autosaveName.dropFirst("Item-".count))
    check(item.autosaveName.hasPrefix("Item-") && serial != nil, "QUIRK: items are named Item-N")

    button.title = "Hello"
    check(item.length == -1 && button.frame.width == button.intrinsicContentSize.width + 16 && button.frame.height == 22,
          "QUIRK: a variable-length item is its button's width plus 16")
    item.length = 50
    check(item.length == 50 && button.frame.width == 50, "a fixed length sizes the button")

    let square = bar.statusItem(withLength: NSStatusItem.squareLength)
    check(square.length == -2 && square.button?.frame.size == NSSize(width: 22, height: 22), "a square item is as wide as the bar is thick")
    check(square.autosaveName == "Item-\(serial! + 1)", "QUIRK: the next item has the next number")
    square.autosaveName = "foo"
    check(square.autosaveName == "foo", "a name of the app's")
    square.autosaveName = nil
    check(square.autosaveName == "Item-\(serial! + 1)", "QUIRK: nil brings back the item's own name")
    square.behavior = .removalAllowed
    check(square.behavior == .removalAllowed, "the behavior")

    item.isVisible = false
    check(!item.isVisible, "hiding an item")
    item.title = "X"
    check(button.title == "X" && item.title == "X", "the item's title is its button's")
    item.isEnabled = false
    check(!button.isEnabled && !item.isEnabled, "the item's enabled flag is its button's")
    let picture = NSImage(size: NSSize(width: 18, height: 18))
    item.image = picture
    check(button.image === picture && item.image === picture, "the item's image is its button's")
    item.toolTip = "tip"
    check(item.toolTip == "tip", "a tool tip")
    item.highlightMode = true
    check(item.highlightMode, "the highlight mode")
    check(item.sendAction(on: .leftMouseDown) == 4, "QUIRK: the first mask is the left mouse up")
    check(item.sendAction(on: .leftMouseUp) == 2, "then the one set before")
    item.target = bar
    item.action = #selector(NSStatusBar.removeStatusItem(_:))
    check(button.target === bar && button.action == #selector(NSStatusBar.removeStatusItem(_:)), "the item's target and action are its button's")

    bar.removeStatusItem(item)
    check(item.statusBar === bar && item.button === button, "QUIRK: a removed item keeps its bar and button")

    let fixed = bar.statusItem(withLength: 40)
    fixed.button?.title = "A much longer title"
    check(fixed.button?.frame.width == 40, "a fixed length does not follow the title")
    let custom = NSView(frame: NSRect(x: 0, y: 0, width: 30, height: 10))
    fixed.view = custom
    check(fixed.view === custom && fixed.button == nil, "QUIRK: an item showing a view has no button")
    fixed.view = nil
    check(fixed.button != nil, "without the view the button is back")

    let menu = NSMenu(title: "M")
    menu.addItem(withTitle: "One", action: nil, keyEquivalent: "")
    fixed.menu = menu
    check(fixed.menu === menu, "an item's menu")
}
