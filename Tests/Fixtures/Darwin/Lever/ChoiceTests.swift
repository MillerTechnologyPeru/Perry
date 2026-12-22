import AppKit
import Foundation

// Pop-up buttons, combo boxes, color wells, color lists and the color panel.
// Values marked QUIRK were read from the system's AppKit (macOS 27.0.1)
// through its public API.

/// Counts actions and keeps the last sender.
final class ChoiceLog: NSObject {
    var count = 0
    var lastSender: Any?
    @objc func chose(_ sender: Any?) {
        count += 1
        lastSender = sender
    }
}

func runChoiceTests() {
    runPopUpTests()
    runComboBoxTests()
    runColorWellTests()
    runColorListOrderTests()
    runColorPanelTests()
}

func runPopUpTests() {
    // QUIRK: a new pop-up button prefers the bottom edge, draws arrows at the bottom and changes item state as it chooses.
    let popUp = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 120, height: 25), pullsDown: false)
    check(popUp.cell is NSPopUpButtonCell, "a pop-up button's cell")
    check(!popUp.pullsDown, "a pop-up does not pull down")
    check(popUp.autoenablesItems, "items are enabled by the menu")
    check(popUp.preferredEdge == .minY, "the menu opens below")
    check(popUp.usesItemFromMenu && popUp.altersStateOfSelectedItem, "the chosen item is shown and turned on")
    check((popUp.cell as? NSPopUpButtonCell)?.arrowPosition == .arrowAtBottom, "arrows at the bottom")
    check(popUp.numberOfItems == 0 && popUp.indexOfSelectedItem == -1, "a new pop-up is empty")
    check(popUp.selectedItem == nil && popUp.titleOfSelectedItem == nil, "nothing is chosen")
    check((popUp.objectValue as? NSNumber)?.intValue == -1, "the value of an empty pop-up")

    // QUIRK: the first item added is chosen and turned on.
    popUp.addItems(withTitles: ["One", "Two", "Three"])
    check(popUp.numberOfItems == 3, "three items")
    check(popUp.indexOfSelectedItem == 0 && popUp.titleOfSelectedItem == "One", "the first item is chosen")
    check(popUp.item(at: 0)?.state == .on, "the chosen item is on")
    check(popUp.itemTitles == ["One", "Two", "Three"], "the titles")
    check(popUp.title == "One", "the shown title")
    check((popUp.objectValue as? NSNumber)?.intValue == 0, "the value is the chosen index")

    // QUIRK: items take an action of the cell's, aimed at the cell.
    check(popUp.item(at: 1)?.target === popUp.cell, "an item aims at the cell")
    check(popUp.item(at: 1)?.action != nil, "an item has the cell's action")

    popUp.selectItem(at: 2)
    check(popUp.indexOfSelectedItem == 2, "the third item is chosen")
    check(popUp.item(at: 0)?.state == .off && popUp.item(at: 2)?.state == .on, "the state follows the choice")
    popUp.selectItem(withTitle: "Two")
    check(popUp.titleOfSelectedItem == "Two", "chosen by title")

    // QUIRK: a missing tag leaves the choice alone.
    popUp.item(at: 2)?.tag = 9
    check(popUp.selectItem(withTag: 9) && popUp.indexOfSelectedItem == 2, "chosen by tag")
    check(popUp.selectedTag() == 9, "the chosen tag")
    check(!popUp.selectItem(withTag: 42) && popUp.indexOfSelectedItem == 2, "a missing tag")

    // Index lookups.
    check(popUp.indexOfItem(withTitle: "Two") == 1, "the index of a title")
    check(popUp.indexOfItem(withTag: 9) == 2, "the index of a tag")
    check(popUp.indexOfItem(withTitle: "Nine") == -1, "a missing title")
    popUp.item(at: 0)?.representedObject = "first"
    check(popUp.indexOfItem(withRepresentedObject: "first") == 0, "the index of a represented object")
    check(popUp.lastItem?.title == "Three", "the last item")

    // QUIRK: adding a title the menu has moves the item to the new place.
    popUp.addItem(withTitle: "One")
    check(popUp.itemTitles == ["Two", "Three", "One"], "an existing title moves to the end")

    // QUIRK: removing the chosen item chooses the first.
    popUp.selectItem(withTitle: "Three")
    popUp.removeItem(withTitle: "Three")
    check(popUp.indexOfSelectedItem == 0 && popUp.titleOfSelectedItem == "Two", "the first item is chosen again")

    // QUIRK: choosing outside the items chooses nothing.
    popUp.selectItem(at: 7)
    check(popUp.indexOfSelectedItem == -1, "nothing is chosen outside the items")
    popUp.selectItem(at: 1)

    // QUIRK: setting a title the menu has chooses it; a new one is added and chosen.
    popUp.title = "Two"
    check(popUp.titleOfSelectedItem == "Two", "an existing title is chosen")
    popUp.title = "Four"
    check(popUp.titleOfSelectedItem == "Four" && popUp.numberOfItems == 3, "a new title is added and chosen")

    // QUIRK: a pop-up is as wide as its widest title plus 47.5, rounded up to a half point, and 24 high.
    let cell = NSPopUpButtonCell(textCell: "", pullsDown: false)
    check(cell.cellSize == NSSize(width: 57.5, height: 24), "an empty pop-up's size")
    cell.addItems(withTitles: ["A", "Much longer title"])
    let widest = ("Much longer title" as NSString).size(withAttributes: [.font: cell.font!]).width
    check(cell.cellSize.width == (ceil((widest + 47.5) * 2) / 2), "as wide as the widest title")
    check(cell.cellSize.height == 24, "a pop-up is 24 high")
    cell.arrowPosition = .noArrow
    check(cell.cellSize.width == (ceil((widest + 24) * 2) / 2), "narrower without arrows")
    cell.arrowPosition = .arrowAtBottom
    cell.isBordered = false
    check(cell.cellSize.height == 25, "an unbordered pop-up is 25 high")

    // QUIRK: removing every item chooses nothing; the next item added is chosen.
    popUp.removeAllItems()
    check(popUp.indexOfSelectedItem == -1 && popUp.numberOfItems == 0, "no items")
    popUp.addItem(withTitle: "Again")
    check(popUp.indexOfSelectedItem == 0, "the new item is chosen")

    // A new menu: its first item is chosen and turned on.
    let menu = NSMenu(title: "")
    menu.addItem(withTitle: "Red", action: nil, keyEquivalent: "")
    menu.addItem(withTitle: "Green", action: nil, keyEquivalent: "")
    popUp.menu = menu
    check(popUp.numberOfItems == 2 && popUp.indexOfSelectedItem == 0, "the menu's first item is chosen")
    check(menu.item(at: 0)?.state == .on, "and turned on")

    // An item's action sends the button's action.
    let log = ChoiceLog()
    popUp.target = log
    popUp.action = #selector(ChoiceLog.chose(_:))
    if let green = menu.item(at: 1), let action = green.action {
        NSApplication.shared.sendAction(action, to: green.target, from: green)
    }
    check(log.count == 1 && log.lastSender as AnyObject? === popUp, "the button's action is sent")

    // QUIRK: a pull-down shows its first item, chooses nothing and leaves states alone; setting the title renames the first item.
    let pullDown = NSPopUpButton(frame: .zero, pullsDown: true)
    pullDown.addItems(withTitles: ["Actions", "Copy", "Paste"])
    check(pullDown.pullsDown, "a pull-down")
    check(pullDown.indexOfSelectedItem == -1, "a pull-down chooses nothing")
    check(pullDown.title == "Actions", "a pull-down shows its first item")
    pullDown.selectItem(at: 2)
    check(pullDown.item(at: 2)?.state == .off, "a pull-down leaves state alone")
    pullDown.title = "Edit"
    check(pullDown.item(at: 0)?.title == "Edit" && pullDown.numberOfItems == 3, "the first item is renamed")

    // The factory chooses the menu's first item.
    let factoryMenu = NSMenu(title: "")
    factoryMenu.addItem(withTitle: "Small", action: nil, keyEquivalent: "")
    factoryMenu.addItem(withTitle: "Large", action: nil, keyEquivalent: "")
    let made = NSPopUpButton(popUpMenu: factoryMenu, target: log, action: #selector(ChoiceLog.chose(_:)))
    check(made.indexOfSelectedItem == 0 && made.target === log, "a pop-up made from a menu")
    check(made.action == #selector(ChoiceLog.chose(_:)), "with its action")
}

func runComboBoxTests() {
    // QUIRK: a new combo box shows 5 rows 18 high, with a scroller and a bordered button, and its own list.
    let combo = NSComboBox(frame: NSRect(x: 0, y: 0, width: 160, height: 24))
    check(combo.cell is NSComboBoxCell, "a combo box's cell")
    check(combo.numberOfItems == 0 && combo.indexOfSelectedItem == -1, "an empty list")
    check(!combo.completes, "no completion")
    check(combo.numberOfVisibleItems == 5, "five rows shown")
    check(combo.itemHeight == 18, "rows are 18 high")
    check(combo.intercellSpacing == NSSize(width: 17, height: 0), "the spacing around rows")
    check(combo.hasVerticalScroller && combo.isButtonBordered, "a scroller and a bordered button")
    check(!combo.usesDataSource, "the list is its own")

    combo.addItems(withObjectValues: ["apple", "banana", "cherry"])
    check(combo.numberOfItems == 3, "three items")
    check(combo.itemObjectValue(at: 1) as? String == "banana", "an item")
    check(combo.objectValues.count == 3, "the items")

    combo.selectItem(at: 1)
    check(combo.indexOfSelectedItem == 1, "the chosen index")
    check(combo.stringValue == "banana", "the chosen item becomes the text")
    check(combo.objectValueOfSelectedItem as? String == "banana", "the chosen item")

    // QUIRK: typing does not change the choice.
    combo.stringValue = "typed"
    check(combo.indexOfSelectedItem == 1, "the choice stays as the text changes")

    // QUIRK: an object the list does not have leaves the choice alone and answers NSNotFound.
    combo.selectItem(withObjectValue: "durian")
    check(combo.indexOfSelectedItem == 1, "a missing object")
    check(combo.indexOfItem(withObjectValue: "durian") == NSNotFound, "NSNotFound for a missing object")
    check(combo.indexOfItem(withObjectValue: "cherry") == 2, "the index of an object")

    // QUIRK: inserting or removing before the chosen item does not move the choice.
    combo.insertItem(withObjectValue: "apricot", at: 0)
    check(combo.indexOfSelectedItem == 1, "an insertion does not move the choice")
    combo.removeItem(at: 0)
    check(combo.indexOfSelectedItem == 1, "a removal does not move the choice")

    // QUIRK: after a removal the chosen index stays unless it is past the end.
    combo.removeItem(at: 1)
    check(combo.indexOfSelectedItem == 1 && combo.numberOfItems == 2, "the chosen index stays inside the list")
    combo.selectItem(at: 1)
    combo.removeItem(at: 0)
    check(combo.indexOfSelectedItem == -1, "a chosen index past the end is dropped")
    combo.insertItem(withObjectValue: "apple", at: 0)

    // QUIRK: deselecting the chosen item empties the text.
    combo.selectItem(at: 0)
    combo.deselectItem(at: 1)
    check(combo.indexOfSelectedItem == 0, "deselecting another item does nothing")
    combo.deselectItem(at: 0)
    check(combo.indexOfSelectedItem == -1 && combo.stringValue == "", "the text is emptied")

    // QUIRK: duplicates are kept, and removing an object removes every equal item.
    combo.addItem(withObjectValue: "apple")
    check(combo.numberOfItems == 3, "a duplicate is kept")
    combo.removeItem(withObjectValue: "apple")
    check(combo.numberOfItems == 1 && combo.itemObjectValue(at: 0) as? String == "cherry", "every equal item is removed")

    // QUIRK: removing every item chooses nothing and keeps the text.
    combo.selectItem(at: 0)
    combo.removeAllItems()
    check(combo.indexOfSelectedItem == -1 && combo.stringValue == "cherry", "the text stays")

    // QUIRK: completion is a case-sensitive prefix match, and nil for empty text.
    let cell = NSComboBoxCell(textCell: "")
    cell.addItems(withObjectValues: ["Alpha", "alphabet", "Beta"])
    check(cell.completedString("al") == "alphabet", "a case-sensitive completion")
    check(cell.completedString("Al") == "Alpha", "the first match")
    check(cell.completedString("z") == nil, "no completion")
    check(cell.completedString("") == nil, "no completion for empty text")

    // QUIRK: a combo box cell is 41.5 wider than its text, rounded up to a half point, and 24 high.
    let sizing = NSComboBoxCell(textCell: "")
    check(sizing.cellSize == NSSize(width: 41.5, height: 24), "an empty combo box's size")
    sizing.stringValue = "hello"
    let width = ("hello" as NSString).size(withAttributes: [.font: sizing.font!]).width
    check(sizing.cellSize.width == ceil((width + 41.5) * 2) / 2, "as wide as the text")
}

func runColorWellTests() {
    // QUIRK: a new well is white, bordered, inactive, of the default style, and takes transparency.
    let well = NSColorWell(frame: NSRect(x: 0, y: 0, width: 44, height: 23))
    check(well.color == NSColor.white || well.color.usingColorSpace(.genericGray)?.whiteComponent == 1, "a new well is white")
    check(well.isBordered && !well.isActive, "bordered and inactive")
    check(well.colorWellStyle == .default, "the default style")
    check(well.supportsAlpha, "transparency is allowed")
    check(well.maximumLinearExposure == 0, "no extended range")
    check(well.cell == nil, "a well has no cell")

    // QUIRK: the value is the color.
    well.color = .red
    check(well.objectValue as? NSColor == .red, "the value is the color")
    well.objectValue = NSColor.blue
    check(well.color == .blue, "setting the value sets the color")

    // QUIRK: a disabled well can still be made active; an exclusive activation leaves only one active.
    let other = NSColorWell(frame: .zero)
    well.isEnabled = false
    well.activate(true)
    check(well.isActive, "a disabled well becomes active")
    other.activate(true)
    check(other.isActive && !well.isActive, "an exclusive activation")
    other.deactivate()
    check(!other.isActive, "deactivated")

    // QUIRK: a disabled well does not take a color from another; an enabled one does.
    other.color = .green
    well.takeColorFrom(other)
    check(well.color == .blue, "a disabled well keeps its color")
    well.isEnabled = true
    well.takeColorFrom(other)
    check(well.color == .green, "the color of the sender")

    // QUIRK: the style decides the size: 48 by 24, or 72 by 24 expanded.
    check(NSColorWell(style: .default).frame.size == NSSize(width: 48, height: 24), "a default well's size")
    check(NSColorWell(style: .expanded).frame.size == NSSize(width: 72, height: 24), "an expanded well's size")
    check(NSColorWell(style: .minimal).intrinsicContentSize == NSSize(width: 48, height: 24), "a minimal well's size")
}

func runColorListOrderTests() {
    let name = "ChoiceTests list"
    let list = NSColorList(name: name)
    check(list.name == name, "the name")
    check(list.isEditable, "a program's list can change")
    check(list.allKeys.isEmpty, "a new list is empty")

    list.setColor(.red, forKey: "red")
    list.setColor(.green, forKey: "green")
    list.insertColor(.blue, key: "blue", at: 0)
    check(list.allKeys == ["blue", "red", "green"], "keys in order")
    check(list.color(withKey: "green") == .green, "a color by key")
    check(list.color(withKey: "pink") == nil, "a missing key")

    // QUIRK: setting a key the list has keeps its place; inserting it moves it, counting the index without its old place.
    list.setColor(.orange, forKey: "red")
    check(list.allKeys == ["blue", "red", "green"] && list.color(withKey: "red") == .orange, "a set key keeps its place")
    list.insertColor(.purple, key: "green", at: 0)
    check(list.allKeys == ["green", "blue", "red"] && list.color(withKey: "green") == .purple, "an inserted key moves")
    list.insertColor(.purple, key: "green", at: 2)
    check(list.allKeys == ["blue", "green", "red"], "an index past the old place counts one less")

    list.removeColor(withKey: "blue")
    check(list.allKeys == ["green", "red"], "a key is removed")

    // QUIRK: a list made by a program is found by its name.
    check(NSColorList(named:name) === list, "found by name")
    check(NSColorList(named:"ChoiceTests no such list") == nil, "a missing name")
}

func runColorPanelTests() {
    // QUIRK: the shared panel is made on first use, titled "Colors", shows the wheel and transparency, and floats.
    let panel = NSColorPanel.shared
    check(NSColorPanel.sharedColorPanelExists, "the panel exists once asked for")
    check(NSColorPanel.shared === panel, "one shared panel")
    check(panel.title == "Colors", "the title")
    check(panel.mode == .wheel, "the wheel is shown")
    check(panel.showsAlpha && panel.isContinuous, "transparency is shown and actions are continuous")
    check(panel.isFloatingPanel && panel.becomesKeyOnlyIfNeeded && panel.worksWhenModal, "a floating utility panel")
    check(panel.alpha == 1, "opaque")

    // Setting the color sends the action to the target.
    let log = ChoiceLog()
    panel.setTarget(log)
    panel.setAction(#selector(ChoiceLog.chose(_:)))
    panel.color = .red
    check(log.count == 1 && log.lastSender as AnyObject? === panel, "the action is sent when the color is set")
    check(panel.color == .red, "the color")
    panel.setTarget(nil)
    panel.setAction(nil)
    panel.color = .white
}
