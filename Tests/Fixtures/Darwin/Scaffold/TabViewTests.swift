import AppKit
import Foundation

// NSTabView and NSTabViewItem. The values were read back from the system's
// own AppKit with the same views and calls (macOS 27.0.1), outside any window.

/// Records what a tab view asks and tells, refusing one item.
private final class TabLog: NSObject, NSTabViewDelegate {
    var log: [String] = []
    var refused: NSTabViewItem?
    func tabView(_ tabView: NSTabView, shouldSelect tabViewItem: NSTabViewItem?) -> Bool {
        log.append("should \(tabViewItem?.label ?? "")")
        return tabViewItem !== refused
    }
    func tabView(_ tabView: NSTabView, willSelect tabViewItem: NSTabViewItem?) { log.append("will \(tabViewItem?.label ?? "")") }
    func tabView(_ tabView: NSTabView, didSelect tabViewItem: NSTabViewItem?) { log.append("did \(tabViewItem?.label ?? "")") }
    func tabViewDidChangeNumberOfTabViewItems(_ tabView: NSTabView) { log.append("count \(tabView.numberOfTabViewItems)") }
}

func runTabViewTests() {
    let tabs = NSTabView(frame: NSRect(x: 0, y: 0, width: 300, height: 200))
    check(tabs.tabViewType == .topTabsBezelBorder && tabs.tabPosition == .top && tabs.tabViewBorderType == .bezel && tabs.font.pointSize == 13
          && tabs.allowsTruncatedLabels && tabs.drawsBackground && tabs.controlSize == .regular && tabs.isFlipped, "QUIRK: a new tab view's settings")
    check(tabs.contentRect == NSRect(x: 10, y: 33, width: 280, height: 154) && tabs.minimumSize == NSSize(width: 20, height: 36), "QUIRK: the content area below the tabs")
    check(tabs.subviews.isEmpty && tabs.selectedTabViewItem == nil && tabs.tabViewItems.isEmpty, "no items")

    let log = TabLog()
    tabs.delegate = log
    let a = NSTabViewItem(identifier: "a"), b = NSTabViewItem(identifier: "b")
    a.label = "Alpha"
    b.label = "Beta"
    let aView = NSView(), bView = NSView()
    a.view = aView
    b.view = bView
    check(a.tabState == .backgroundTab && a.tabView == nil && (a.identifier as? String) == "a", "an item outside a tab view")
    let plain = NSTabViewItem()
    check(plain.identifier == nil && plain.label.isEmpty && plain.view != nil, "QUIRK: a new item has a view of its own")

    tabs.addTabViewItem(a)
    check(tabs.selectedTabViewItem === a && log.log == ["should Alpha", "will Alpha", "did Alpha", "count 1"], "the first item added is selected")
    check(aView.superview === tabs && aView.frame == tabs.contentRect && a.tabState == .selectedTab && a.tabView === tabs, "its view fills the content area")
    tabs.addTabViewItem(b)
    check(tabs.selectedTabViewItem === a && log.log.last == "count 2" && bView.superview == nil && b.tabState == .backgroundTab, "the next is not")

    log.log = []
    tabs.selectTabViewItem(b)
    check(log.log == ["should Beta", "will Beta", "did Beta"] && aView.superview == nil && bView.superview === tabs && bView.frame == tabs.contentRect,
          "selecting swaps the views")
    log.log = []
    log.refused = a
    tabs.selectTabViewItem(at: 0)
    check(log.log == ["should Alpha"] && tabs.selectedTabViewItem === b, "the delegate can refuse")
    log.refused = nil
    log.log = []
    tabs.selectTabViewItem(b)
    check(log.log.isEmpty, "selecting the selected item does nothing")

    check(tabs.indexOfTabViewItem(a) == 0 && tabs.indexOfTabViewItem(NSTabViewItem()) == NSNotFound && tabs.indexOfTabViewItem(withIdentifier: "b") == 1
          && tabs.indexOfTabViewItem(withIdentifier: "z") == NSNotFound && tabs.tabViewItem(at: 1) === b, "finding items")
    tabs.selectNextTabViewItem(nil)
    check(tabs.selectedTabViewItem === b, "there is no next after the last")
    tabs.selectPreviousTabViewItem(nil)
    check(tabs.selectedTabViewItem === a, "the previous")
    tabs.selectPreviousTabViewItem(nil)
    check(tabs.selectedTabViewItem === a, "there is none before the first")
    tabs.selectLastTabViewItem(nil)
    check(tabs.selectedTabViewItem === b, "the last")
    tabs.selectFirstTabViewItem(nil)
    check(tabs.selectedTabViewItem === a, "the first")
    tabs.selectTabViewItem(withIdentifier: "b")
    check(tabs.selectedTabViewItem === b, "by identifier")

    log.log = []
    let c = NSTabViewItem(identifier: "c")
    c.label = "Gamma"
    tabs.insertTabViewItem(c, at: 0)
    check(tabs.tabViewItems.map(\.label) == ["Gamma", "Alpha", "Beta"] && log.log == ["count 3"] && tabs.selectedTabViewItem === b, "inserting")
    log.log = []
    tabs.removeTabViewItem(b)
    check(log.log == ["should Alpha", "will Alpha", "did Alpha", "count 2"] && tabs.selectedTabViewItem === a && bView.superview == nil && b.tabView == nil,
          "removing the selected item selects the one in its place")
    checkRaises("tab-remove", "NSInternalInconsistencyException", "QUIRK: removing an item the tab view lacks raises") {
        NSTabView(frame: .zero).removeTabViewItem(NSTabViewItem())
    }

    tabs.tabViewType = .noTabsNoBorder
    check(tabs.contentRect == NSRect(x: 0, y: 0, width: 300, height: 200) && tabs.minimumSize == .zero && aView.frame == tabs.contentRect, "no tabs, no border")
    tabs.tabViewType = .noTabsLineBorder
    check(tabs.contentRect == NSRect(x: 1, y: 1, width: 298, height: 198) && tabs.minimumSize == NSSize(width: 2, height: 2), "a line border")
    tabs.tabViewType = .noTabsBezelBorder
    check(tabs.contentRect == NSRect(x: 10, y: 7, width: 280, height: 180), "a bezel")
    tabs.tabViewType = .leftTabsBezelBorder
    check(tabs.contentRect == NSRect(x: 32, y: 7, width: 258, height: 180) && tabs.tabPosition == .left && tabs.tabViewBorderType == .bezel, "tabs at the left")
    tabs.tabViewType = .bottomTabsBezelBorder
    check(tabs.contentRect == NSRect(x: 10, y: 7, width: 280, height: 162), "tabs at the bottom")
    tabs.tabViewType = .topTabsBezelBorder
    tabs.tabPosition = .none
    check(tabs.tabViewType == .noTabsBezelBorder && tabs.contentRect == NSRect(x: 10, y: 7, width: 280, height: 180), "no tab position")
    tabs.tabPosition = .top
    tabs.tabViewBorderType = .line
    check(tabs.tabViewType == .topTabsBezelBorder && tabs.contentRect == NSRect(x: 10, y: 33, width: 280, height: 154), "tabs keep the bezel")
    tabs.tabViewBorderType = .bezel
    tabs.setFrameSize(NSSize(width: 400, height: 300))
    check(tabs.contentRect == NSRect(x: 10, y: 33, width: 380, height: 254) && aView.frame == tabs.contentRect, "the view follows a resize")
    let size = a.sizeOfLabel(false)
    let text = ("Alpha" as NSString).size(withAttributes: [.font: tabs.font])
    check(size.height == text.height && size == a.sizeOfLabel(true) && abs(size.width - text.width - 4) < 0.01,
          "QUIRK: a label's size")
    check(tabs.tabViewItem(at: NSPoint(x: 200, y: 10)) != nil && tabs.tabViewItem(at: NSPoint(x: 5, y: 150)) == nil, "the tabs are across the top middle")
    tabs.controlSize = .small
    check(tabs.contentRect == NSRect(x: 10, y: 29, width: 380, height: 258), "QUIRK: small tabs take less room")
}
