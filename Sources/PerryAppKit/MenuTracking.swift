import AppKitPrivate
import CPerryGeometry
import Glibc
import PerryObjCInterop

// Menus on screen: a menu pops up over the views of the window it belongs
// to, inside that window (a compositor's popups need its cooperation and
// real input, and a refused one stalls drawing), and is tracked modally as
// macOS tracks it: the mouse highlights items,
// releasing it or clicking chooses one, the arrow keys move, Return
// chooses, Escape or a click elsewhere cancels, and typing selects the
// item whose title starts with what was typed. A menu taller than the
// screen scrolls with the wheel and the arrow keys. The chosen item's
// action is sent once the menu is gone. AppKitPrivate's MenuLayout and
// MenuTracker decide where the menus go and what each event does; this
// file draws them and runs the loop that feeds them events.

/// A menu's rows, as drawn: AppKitPrivate's MenuLayout places them, and
/// the tracker keeps its highlight and scroll while the menu is open.
@ObjCClass("_PerryMenuView")
final class MenuView: NSView {
    var trackedMenu: NSMenu?
    var font = NSFont.menuFont(ofSize: 0)
    /// The items shown, one for each of the layout's rows.
    private(set) var shownItems: [NSMenuItem] = []
    var layout = MenuLayout(rows: [])

    public required init() { super.init() }

    @ObjCMethod("initWithFrame:")
    public required init(frame: CGRect) { super.init(frame: frame) }

    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) { super.init(coder: coder) }

    /// The room before a title, for check marks, and after it.
    static let stateColumn: CGFloat = 22
    static let trailingMargin = CGFloat(MenuLayout.titleMargins) - stateColumn

    @ObjCMethod("isFlipped") override func isFlipped() -> Bool { true }

    /// A pull-down menu's first item is its button's title, not a choice.
    var skipsFirstItem = false

    /// Reads the menu's items that show and lays them out in the font.
    func load() {
        shownItems = Array((trackedMenu?.items ?? []).dropFirst(skipsFirstItem ? 1 : 0)).filter { !$0.hidden }
        layout = MenuLayout(rows: shownItems.map(MenuView.row), lineHeight: Double(Text.lineHeight(font)))
    }

    /// An item's row: a submenu's arrow takes the place of a key equivalent.
    static func row(_ item: NSMenuItem) -> MenuRow {
        MenuRow(title: item.title, isSeparator: item.separator, isEnabled: item.enabled, hasSubmenu: item.submenu != nil,
                indentation: item.indentationLevel, keyText: item.submenu == nil ? keyEquivalentText(item) : "")
    }

    /// A text's width in the menu's font.
    func measure(_ text: String) -> Double { Double(Text.width(text, font: font)) }

    /// The width the items need.
    func neededWidth() -> CGFloat { CGFloat(layout.neededWidth(measure: measure)) }

    /// The text a key equivalent shows: its modifiers' symbols, then the key.
    static func keyEquivalentText(_ item: NSMenuItem) -> String {
        guard !item.keyEquivalent.isEmpty else { return "" }
        let mask = item.keyEquivalentModifierMask
        // Control stands in for Command only when the shortcut does not
        // already require Control. Both keys need to be shown for Ctrl+Super.
        var text = ""
        let control = mask & ModifierFlags.control != 0
        if control { text += "Ctrl+" }
        if mask & ModifierFlags.command != 0 { text += (control || !MenuBar.controlAsCommand) ? "Super+" : "Ctrl+" }
        if mask & ModifierFlags.option != 0 { text += "Alt+" }
        var key = item.keyEquivalent
        // An uppercase letter is typed with shift.
        if mask & ModifierFlags.shift != 0 || (key.count == 1 && key.uppercased() == key && key.lowercased() != key) { text += "Shift+" }
        let names: [String: String] = ["\r": "↩", "\u{1b}": "⎋", "\t": "⇥", "\u{8}": "⌫", "\u{7f}": "⌫", " ": "Space",
                                       "\u{F700}": "↑", "\u{F701}": "↓", "\u{F702}": "←", "\u{F703}": "→"]
        key = names[key] ?? key.uppercased()
        return text + key
    }

    @ObjCMethod("drawRect:")
    override func draw(_ dirty: CGRect) {
        guard let context = NSGraphicsContext.currentCG else { return }
        let dark = Appearances.currentIsDark
        let background = dark ? NSColor(white: 0.17, alpha: 1) : NSColor(white: 0.96, alpha: 1)
        background.setFill()
        NSRectFill(bounds)
        (dark ? NSColor(white: 1, alpha: 0.15) : NSColor(white: 0, alpha: 0.2)).setStroke()
        CG.strokeRect(context, bounds.insetBy(dx: 0.5, dy: 0.5))
        let text = dark ? NSColor(white: 1, alpha: 0.88) : NSColor(white: 0, alpha: 0.88)
        let disabled = dark ? NSColor(white: 1, alpha: 0.3) : NSColor(white: 0, alpha: 0.3)
        let tops = layout.rowTops()
        let scroll = CGFloat(layout.scroll)
        let inset = CGFloat(MenuLayout.inset)
        for (index, item) in shownItems.enumerated() {
            let top = CGFloat(tops[index]) - scroll
            let height = CGFloat(layout.height(of: layout.rows[index]))
            guard top + height > 0, top < bounds.height else { continue }
            if item.separator {
                (dark ? NSColor(white: 1, alpha: 0.12) : NSColor(white: 0, alpha: 0.12)).setFill()
                NSRectFill(CGRect(x: 10, y: top + height / 2, width: bounds.width - 20, height: 1))
                continue
            }
            let row = CGRect(x: inset, y: top, width: bounds.width - 2 * inset, height: height)
            let highlight = index == layout.highlighted
            if highlight {
                NSColor.selectedContentBackgroundColor().setFill()
                NSBezierPath.bezierPath(roundedRect: row, xRadius: 4, yRadius: 4).fill()
            }
            let color = !item.enabled ? disabled : highlight ? NSColor.whiteColor() : text
            let lineHeight = Text.lineHeight(font)
            let baseline = CGRect(x: 0, y: top + (height - lineHeight) / 2, width: 0, height: lineHeight)
            // The state column: a check mark, or a dash for mixed.
            if item.state != 0 {
                Text.draw([TextRun(text: item.state == 1 ? "✓" : "–", font: font, color: color)],
                          in: CGRect(x: 6, y: baseline.minY, width: 14, height: baseline.height))
            }
            let indent = MenuView.stateColumn + CGFloat(item.indentationLevel) * CGFloat(MenuLayout.indentationStep)
            Text.draw([TextRun(text: item.title, font: font, color: color)],
                      in: CGRect(x: indent, y: baseline.minY, width: bounds.width - indent - MenuView.trailingMargin, height: baseline.height),
                      style: TextStyle(alignment: 0, lineBreakMode: 4, maximumLines: 1))
            let trailing = item.submenu != nil ? "▸" : layout.rows[index].keyText
            if !trailing.isEmpty {
                let keyColor = highlight ? NSColor.whiteColor() : (item.enabled ? (dark ? NSColor(white: 1, alpha: 0.5) : NSColor(white: 0, alpha: 0.5)) : disabled)
                Text.draw([TextRun(text: trailing, font: font, color: keyColor)],
                          in: CGRect(x: 0, y: baseline.minY, width: bounds.width - 16, height: baseline.height), style: TextStyle(alignment: 2))
            }
        }
        // Arrows where the menu scrolls.
        if scroll > 0 {
            Text.draw([TextRun(text: "▴", font: font, color: text)], in: CGRect(x: 0, y: 0, width: bounds.width, height: inset + 12),
                      style: TextStyle(alignment: 1))
        }
        if scroll + bounds.height < CGFloat(layout.contentHeight) - 0.5 {
            Text.draw([TextRun(text: "▾", font: font, color: text)],
                      in: CGRect(x: 0, y: bounds.height - inset - 14, width: bounds.width, height: 14), style: TextStyle(alignment: 1))
        }
    }
}

enum MenuTracking {
    nonisolated(unsafe) static var tracking = false

    /// Brings a menu up to date before it shows: its delegate fills it,
    /// and items enable as their targets validate them.
    static func prepare(_ menu: NSMenu) {
        let delegate = menu.delegate
        if let delegate, Send.responds(delegate, "menuNeedsUpdate:") { Send.void(delegate, "menuNeedsUpdate:", menu.objcObject) }
        Send.void(menu.objcObject, "update")
    }

    /// Shows `menu` with `item`'s row at `location` in `view` (or its top
    /// left there), tracks it, and returns the item chosen, after sending
    /// its action.
    @discardableResult
    static func popUp(_ menu: NSMenu, positioning item: NSMenuItem?, at location: CGPoint, in view: NSView?, minimumWidth: CGFloat = 0,
                      font: NSFont? = nil, skipsFirstItem: Bool = false, performs: Bool = true) -> NSMenuItem? {
        // A menu popped up against a status item's button is the item's:
        // the desktop's menu bar opens it under the item.
        if let item = StatusItems.item(showing: view) {
            item.popUpMenu(menu)
            return nil
        }
        guard !tracking, let parent = view?.window ?? Windows.key, parent.sdlWindow != nil else { return nil }
        prepare(menu)
        let menuView = MenuView(frame: .zero)
        menuView.trackedMenu = menu
        menuView.skipsFirstItem = skipsFirstItem
        if let font { menuView.font = font } else if let font = menu.font { menuView.font = font }
        menuView.load()
        let items = menuView.shownItems
        guard !items.isEmpty else { return nil }
        let delegate = menu.delegate
        if let delegate, Send.responds(delegate, "menuWillOpen:") { Send.void(delegate, "menuWillOpen:", menu.objcObject) }

        // Within the window, y upwards: the menu draws over the window's
        // views, kept inside it, and scrolls when it is taller.
        guard let root = parent.rootView else { return nil }
        let point = view.map { $0.convert(location, to: nil) } ?? location
        let bounds = CGRect(origin: .zero, size: parent.frame.size).insetBy(dx: 2, dy: 2)
        let positioned = item.flatMap { target in items.firstIndex { $0 === target } }
        let menus = AppKitPrivate.MenuTracker(layout: menuView.layout, at: (x: Double(point.x), y: Double(point.y)), positioned: positioned,
                                              positionedEnabled: item?.enabled == true, minimumWidth: Double(max(minimumWidth, menu.minimumWidth)),
                                              bounds: PlacementRect(bounds), measure: menuView.measure, time: Clock.now)
        Trace.log("menu of \(items.count) items at \(CGRect(menus.levels[0].frame)) in window \(parent.windowNumber)")

        tracking = true
        let chosen = Tracker(window: parent, root: root, menus: menus, first: menuView).run()
        tracking = false
        Windows.layersChanged()
        if let delegate, Send.responds(delegate, "menuDidClose:") { Send.void(delegate, "menuDidClose:", menu.objcObject) }
        if let chosen, performs { perform(chosen) }
        return chosen
    }

    /// Sets a menu view's frame from one in window coordinates, y upwards.
    static func place(_ view: MenuView, at frame: PlacementRect, in root: NSView) {
        let frame = CGRect(frame)
        let origin = root.convert(frame.origin, from: nil)
        view.setFrame(CGRect(x: origin.x, y: root.flipped ? origin.y - frame.height : origin.y, width: frame.width, height: frame.height))
    }

    /// Sends a chosen item's action: to its target, or along the responder
    /// chain from the key window's first responder.
    @discardableResult
    static func perform(_ item: NSMenuItem) -> Bool {
        guard let action = item.action, let app = App.shared else { return false }
        let sent = app.sendAction(action, to: item.target.map(NSObject.init), from: item)
        Trace.log("menu item \(item.title): \(action.name) \(sent ? "sent" : "had no receiver")")
        return sent
    }

    /// What an event is to the menu tracker, in window coordinates, y
    /// upwards. A move in another window is off every menu, and a click
    /// there dismisses them.
    static func trackingEvent(_ event: NSEvent, inWindow: Bool) -> MenuTrackingEvent? {
        let x = Double(event.locationInWindow.x), y = Double(event.locationInWindow.y)
        switch event.type {
        case .mouseMoved, .leftMouseDragged, .rightMouseDragged:
            return inWindow ? .moved(x: x, y: y) : .moved(x: -.infinity, y: -.infinity)
        case .leftMouseUp, .rightMouseUp:
            return inWindow ? .mouseUp(x: x, y: y) : .outside(isMouseDown: false)
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            return inWindow ? .mouseDown(x: x, y: y) : .outside(isMouseDown: true)
        case .scrollWheel:
            return inWindow ? .scroll(x: x, y: y, deltaY: Double(event.scrollingDeltaY)) : nil
        case .keyDown:
            return .key(code: event.keyCode, characters: event.characters, command: event.modifierFlags & ModifierFlags.command != 0)
        default:
            return nil
        }
    }

    /// The modal loop: events go to AppKitPrivate's tracker until an item is
    /// chosen or the menus are dismissed, and each open menu has a view,
    /// kept in step with the tracker's levels.
    final class Tracker {
        let window: NSWindow
        let root: NSView
        let menus: AppKitPrivate.MenuTracker
        /// The views of the open menus, the top one first.
        var views: [MenuView]
        /// A submenu's view, made as the tracker asked for its layout, until it is placed.
        private var opening: MenuView?

        init(window: NSWindow, root: NSView, menus: AppKitPrivate.MenuTracker, first: MenuView) {
            (self.window, self.root, self.menus, views) = (window, root, menus, [first])
            first.layout = menus.levels[0].layout
            MenuTracking.place(first, at: menus.levels[0].frame, in: root)
            root.addSubview(first)
            Windows.layersChanged()
            menus.submenuLayout = { [unowned self] depth, row in submenu(beside: row, of: depth) }
            menus.didClose = { [unowned self] depth in closed(depth) }
        }

        /// A row's submenu, brought up to date and laid out, to open beside it.
        private func submenu(beside row: Int, of depth: Int) -> (layout: MenuLayout, width: Double)? {
            let parent = views[depth]
            guard let submenu = parent.shownItems[row].submenu else { return nil }
            MenuTracking.prepare(submenu)
            let delegate = submenu.delegate
            if let delegate, Send.responds(delegate, "menuWillOpen:") { Send.void(delegate, "menuWillOpen:", submenu.objcObject) }
            let view = MenuView(frame: .zero)
            view.trackedMenu = submenu
            view.font = submenu.font ?? parent.font
            view.load()
            guard !view.shownItems.isEmpty else { return nil }
            opening = view
            return (view.layout, Double(max(view.neededWidth(), submenu.minimumWidth)))
        }

        /// The tracker closed the menu at a depth: its view goes.
        private func closed(_ depth: Int) {
            while views.count > depth {
                let view = views.removeLast()
                view.removeFromSuperview()
                if let menu = view.trackedMenu, let delegate = menu.delegate, Send.responds(delegate, "menuDidClose:") {
                    Send.void(delegate, "menuDidClose:", menu.objcObject)
                }
            }
            Windows.layersChanged()
        }

        /// Places a submenu the tracker opened, and redraws the menus whose
        /// highlight or scroll changed.
        private func update() {
            if let opening, menus.levels.count > views.count {
                MenuTracking.place(opening, at: menus.levels[views.count].frame, in: root)
                root.addSubview(opening)
                views.append(opening)
                Windows.layersChanged()
            }
            opening = nil
            for (view, level) in zip(views, menus.levels)
            where view.layout.highlighted != level.layout.highlighted || view.layout.scroll != level.layout.scroll {
                view.layout = level.layout
                view.setNeedsDisplay(true)
            }
        }

        func run() -> NSMenuItem? {
            defer { menus.close(after: 0); views[0].removeFromSuperview() }
            guard let app = App.shared else { return nil }
            let future = NSDate.distantFuture()
            while true {
                guard let event = Send.nextEvent(app.objcObject, mask: UInt64.max, until: future.objcObject, mode: nil, dequeue: true)
                    .flatMap({ NSEvent.objCInstance($0, ownership: .retain) }) else { continue }
                let inWindow = event.window === window || event.window == nil
                if let input = MenuTracking.trackingEvent(event, inWindow: inWindow) {
                    let outcome = menus.handle(input, time: Clock.now)
                    update()
                    switch outcome {
                    case .cancelled: return nil
                    case .chosen(let depth, let row):
                        // A brief flash of the chosen row, as macOS gives.
                        Windows.drawIfNeeded()
                        return views[depth].shownItems[row]
                    case nil: break
                    }
                }
                if window.sdlWindow == nil || !window.visible { return nil }
            }
        }
    }
}

fileprivate extension PlacementRect {
    init(_ rect: CGRect) { self.init(x: Double(rect.minX), y: Double(rect.minY), width: Double(rect.width), height: Double(rect.height)) }
}

fileprivate extension CGRect {
    init(_ rect: PlacementRect) { self.init(x: CGFloat(rect.x), y: CGFloat(rect.y), width: CGFloat(rect.width), height: CGFloat(rect.height)) }
}
