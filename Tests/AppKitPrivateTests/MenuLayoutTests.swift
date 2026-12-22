import Testing
@testable import AppKitPrivate

/// Widths as the menu font measures them on macOS 27.0.1, for the texts the tests use.
private func measure(_ text: String) -> Double {
    ["H": 9.572265625, "HHHHHHHHHH": 95.72265625, "Hello": 30.951171875, "⌘A": 20.5537109375][text] ?? Double(text.count) * 8
}

@Test func menuSizesMatchTheSystem() {
    // Values read from NSMenu.size of the system's menus.
    let empty = MenuLayout(rows: [])
    #expect(empty.contentHeight == 10 && empty.neededWidth(measure: measure) == 16)
    let one = MenuLayout(rows: [MenuRow(title: "Hello")], lineHeight: 15.5)
    #expect(one.contentHeight == 34 && one.neededWidth(measure: measure) == 63)
    #expect(MenuLayout(rows: [MenuRow(title: "H")]).neededWidth(measure: measure) == 42)
    #expect(MenuLayout(rows: [MenuRow(title: "HHHHHHHHHH")]).neededWidth(measure: measure) == 128)
    #expect(MenuLayout(rows: [MenuRow(title: "Hello"), MenuRow(title: "", isSeparator: true)]).contentHeight == 45)
    #expect(MenuLayout(rows: [MenuRow(title: "Hello"), MenuRow(title: "Hello")]).contentHeight == 58)
    #expect(MenuLayout(rows: [MenuRow(title: "Hello", keyText: "⌘A")]).neededWidth(measure: measure) == 108)
    #expect(MenuLayout(rows: [MenuRow(title: "Hello", hasSubmenu: true)]).neededWidth(measure: measure) == 94)
    #expect(MenuLayout(rows: [MenuRow(title: "Hello", indentation: 2)]).neededWidth(measure: measure) == 87)
    // A 20 point system font's line height is 23.87.
    #expect(MenuLayout(rows: [MenuRow(title: "Hello")], lineHeight: 23.87).contentHeight == 39)
}

@Test func menuRowsUnderPoints() {
    var layout = MenuLayout(rows: [MenuRow(title: "A"), MenuRow(title: "", isSeparator: true), MenuRow(title: "B", isEnabled: false), MenuRow(title: "C")])
    #expect(layout.rowTops() == [5, 29, 40, 64])
    #expect(layout.row(atY: 6) == 0 && layout.row(atY: 30) == nil && layout.row(atY: 41) == nil && layout.row(atY: 70) == 3 && layout.row(atY: 2) == nil)
    layout.scroll(by: 30, viewHeight: 60)
    #expect(layout.scroll == 30 && layout.row(atY: 40) == 3)
    layout.scroll(by: 500, viewHeight: 60)
    #expect(layout.scroll == layout.contentHeight - 60)
    layout.reveal(0, viewHeight: 60)
    #expect(layout.scroll == 0)
}

@Test func keyEquivalentTexts() {
    #expect(MenuLayout.keyEquivalentText("a", modifiers: KeyModifier.command) == "⌘A")
    #expect(MenuLayout.keyEquivalentText("W", modifiers: KeyModifier.command) == "⇧⌘W")
    #expect(MenuLayout.keyEquivalentText("a", modifiers: KeyModifier.command | KeyModifier.option | KeyModifier.control) == "⌃⌥⌘A")
    #expect(MenuLayout.keyEquivalentText("\r", modifiers: 0) == "↩" && MenuLayout.keyEquivalentText("", modifiers: KeyModifier.command) == "")
}

@Test func keyEquivalentMatching() {
    let command = KeyModifier.command
    #expect(KeyEquivalentMatch.matches(itemKey: "s", itemModifiers: command, eventKey: "s", eventModifiers: command | KeyModifier.shift))
    #expect(KeyEquivalentMatch.matches(itemKey: "s", itemModifiers: command | KeyModifier.shift, eventKey: "s", eventModifiers: command))
    #expect(!KeyEquivalentMatch.matches(itemKey: "s", itemModifiers: command, eventKey: "s", eventModifiers: command | KeyModifier.option))
    #expect(!KeyEquivalentMatch.matches(itemKey: "S", itemModifiers: command, eventKey: "s", eventModifiers: command))
    #expect(KeyEquivalentMatch.matches(itemKey: "s", itemModifiers: command, eventKey: "s", eventModifiers: command | KeyModifier.capsLock | KeyModifier.function))
    #expect(!KeyEquivalentMatch.matches(itemKey: "", itemModifiers: command, eventKey: "", eventModifiers: command))
}

private func tracker(_ rows: [MenuRow], positioned: Int? = nil) -> MenuTracker {
    MenuTracker(layout: MenuLayout(rows: rows), at: (100, 500), positioned: positioned, positionedEnabled: true, minimumWidth: 0,
                bounds: PlacementRect(x: 0, y: 0, width: 1000, height: 800), measure: measure, time: 0)
}

@Test func trackingPlacesTheMenu() {
    let menu = tracker([MenuRow(title: "A"), MenuRow(title: "B")])
    #expect(menu.levels[0].frame == PlacementRect(x: 100, y: 442, width: 40, height: 58))
    let positioned = tracker([MenuRow(title: "A"), MenuRow(title: "B")], positioned: 1)
    #expect(positioned.levels[0].layout.highlighted == 1 && positioned.levels[0].frame.minX == 80)
    let low = MenuTracker(layout: MenuLayout(rows: [MenuRow(title: "A")]), at: (990, 5), positioned: nil, positionedEnabled: true, minimumWidth: 120,
                          bounds: PlacementRect(x: 0, y: 0, width: 1000, height: 800), measure: measure, time: 0)
    #expect(low.levels[0].frame == PlacementRect(x: 880, y: 0, width: 120, height: 34))
}

@Test func trackingWithTheMouse() {
    let menu = tracker([MenuRow(title: "A"), MenuRow(title: "B"), MenuRow(title: "Sub", hasSubmenu: true)])
    menu.submenuLayout = { _, _ in (MenuLayout(rows: [MenuRow(title: "Inner")]), 70) }
    var closed: [Int] = []
    menu.didClose = { closed.append($0) }
    // The release of the opening click, too soon and unmoved, chooses nothing.
    #expect(menu.handle(.mouseUp(x: 110, y: 490), time: 0.1) == nil)
    #expect(menu.handle(.moved(x: 110, y: 465), time: 0.2) == nil && menu.levels[0].layout.highlighted == 1)
    #expect(menu.handle(.moved(x: 110, y: 440), time: 0.3) == nil && menu.levels.count == 2)
    let sub = menu.levels[1].frame
    #expect(sub.minX == menu.levels[0].frame.maxX - 3 && sub.width == 70)
    #expect(menu.handle(.moved(x: 110, y: 490), time: 0.4) == nil && menu.levels.count == 1 && closed == [1])
    #expect(menu.handle(.mouseUp(x: 110, y: 465), time: 0.5) == .chosen(depth: 0, row: 1))
    let other = tracker([MenuRow(title: "A")])
    #expect(other.handle(.mouseDown(x: 900, y: 10), time: 1) == .cancelled)
    #expect(other.handle(.outside(isMouseDown: true), time: 1) == .cancelled)
}

@Test func trackingWithKeys() {
    let menu = tracker([MenuRow(title: "Apple"), MenuRow(title: "", isSeparator: true), MenuRow(title: "Banana", isEnabled: false),
                        MenuRow(title: "Cherry"), MenuRow(title: "More", hasSubmenu: true)])
    menu.submenuLayout = { _, _ in (MenuLayout(rows: [MenuRow(title: "x", isEnabled: false), MenuRow(title: "Inner")]), 60) }
    #expect(menu.handle(.key(code: 0x7D, characters: "", command: false), time: 0) == nil && menu.levels[0].layout.highlighted == 0)
    #expect(menu.handle(.key(code: 0x7D, characters: "", command: false), time: 0) == nil && menu.levels[0].layout.highlighted == 3)
    #expect(menu.handle(.key(code: 0x7E, characters: "", command: false), time: 0) == nil && menu.levels[0].layout.highlighted == 0)
    #expect(menu.handle(.key(code: 0x77, characters: "", command: false), time: 0) == nil && menu.levels[0].layout.highlighted == 4)
    #expect(menu.handle(.key(code: 0x7C, characters: "", command: false), time: 0) == nil && menu.levels.count == 2)
    #expect(menu.levels[1].layout.highlighted == 1)
    #expect(menu.handle(.key(code: 0x7B, characters: "", command: false), time: 0) == nil && menu.levels.count == 1)
    #expect(menu.handle(.key(code: 0, characters: "c", command: false), time: 2) == nil && menu.levels[0].layout.highlighted == 3)
    #expect(menu.handle(.key(code: 0, characters: "a", command: true), time: 2.1) == nil && menu.levels[0].layout.highlighted == 3)
    #expect(menu.handle(.key(code: 0x24, characters: "\r", command: false), time: 3) == .chosen(depth: 0, row: 3))
    let none = tracker([MenuRow(title: "A")])
    #expect(none.handle(.key(code: 0x24, characters: "\r", command: false), time: 0) == .cancelled)
    #expect(tracker([MenuRow(title: "A")]).handle(.key(code: 0x35, characters: "\u{1b}", command: false), time: 0) == .cancelled)
}

@Test func menuBarTitles() {
    #expect(MenuBarModel.applicationName { $0 == "CFBundleExecutable" ? "tool" : nil } == "tool")
    #expect(MenuBarModel.applicationName { ["CFBundleName": "Name", "CFBundleExecutable": "tool"][$0] } == "Name")
    #expect(MenuBarModel.applicationName { _ in nil } == "Application")
    #expect(MenuBarModel.barTitle(itemTitle: "", submenuTitle: "", index: 0, applicationName: "App") == "App")
    #expect(MenuBarModel.barTitle(itemTitle: "", submenuTitle: "File", index: 1, applicationName: "App") == "File")
    let tree = [MenuBarEntry(title: "App", submenu: [MenuBarEntry(title: "About"), MenuBarEntry(title: "Quit")])]
    #expect(MenuBarModel.entry(at: [0, 1], in: tree)?.title == "Quit" && MenuBarModel.entry(at: [0, 5], in: tree) == nil)
}
