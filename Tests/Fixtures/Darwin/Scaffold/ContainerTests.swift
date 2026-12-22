import AppKit
import Foundation

// NSBox and NSSplitView. The values were read back from the system's own
// AppKit with the same views and calls (macOS 27.0.1), outside any window.

/// Records what a split view asks and answers with fixed limits.
private final class SplitLimits: NSObject, NSSplitViewDelegate {
    var log: [String] = []
    func splitView(_ splitView: NSSplitView, constrainMinCoordinate proposedMinimumPosition: CGFloat, ofSubviewAt dividerIndex: Int) -> CGFloat {
        log.append("min \(proposedMinimumPosition) \(dividerIndex)")
        return 40
    }
    func splitView(_ splitView: NSSplitView, constrainMaxCoordinate proposedMaximumPosition: CGFloat, ofSubviewAt dividerIndex: Int) -> CGFloat {
        log.append("max \(proposedMaximumPosition) \(dividerIndex)")
        return 150
    }
    func splitView(_ splitView: NSSplitView, constrainSplitPosition proposedPosition: CGFloat, ofSubviewAt dividerIndex: Int) -> CGFloat {
        log.append("pos \(proposedPosition) \(dividerIndex)")
        return proposedPosition
    }
}

/// Lays the panes out itself.
private final class SplitResizer: NSObject, NSSplitViewDelegate {
    var oldSizes: [NSSize] = []
    func splitView(_ splitView: NSSplitView, resizeSubviewsWithOldSize oldSize: NSSize) { oldSizes.append(oldSize) }
}

func runContainerTests() {
    // A new box.
    let box = NSBox(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
    check(box.boxType == .primary && box.titlePosition == .atTop && box.borderType == .grooveBorder && box.title == "Title", "QUIRK: a new box's settings")
    check(box.contentViewMargins == NSSize(width: 5, height: 5) && !box.isTransparent && box.borderWidth == 1 && box.cornerRadius == 0
          && !box.isFlipped && box.titleFont.pointSize == 11 && box.titleCell is NSTextFieldCell, "its margins, border and title font")
    guard let content = box.contentView else { return check(false, "a box has a content view") }
    check(content.frame == NSRect(x: 5, y: 5, width: 190, height: 78) && content.autoresizingMask == [.width, .height] && box.subviews.contains(content),
          "QUIRK: the content view fills the area below the title")
    check(box.borderRect == NSRect(x: 0, y: 0, width: 200, height: 88), "the border runs below the title")
    let text = ("Title" as NSString).size(withAttributes: [.font: box.titleFont]).width
    check(box.titleRect == NSRect(x: 7, y: 86, width: text + 8, height: 14), "QUIRK: the title's rectangle")
    check(NSBox().contentView != nil && NSBox().frame == .zero, "a box made without a frame has a content view too")

    box.titlePosition = .noTitle
    check(content.frame == NSRect(x: 5, y: 5, width: 190, height: 90) && box.borderRect == NSRect(x: 0, y: 0, width: 200, height: 100)
          && box.titleRect == .zero, "without a title the content takes its room")
    box.titlePosition = .belowTop
    check(content.frame == NSRect(x: 5, y: 5, width: 190, height: 85) && box.titleRect.minY == 88 && box.borderRect.height == 100,
          "QUIRK: a title inside the top takes 5 points")
    box.titlePosition = .aboveBottom
    check(content.frame == NSRect(x: 5, y: 10, width: 190, height: 85) && box.titleRect.minY == -2, "and inside the bottom")
    box.titlePosition = .belowBottom
    check(content.frame == NSRect(x: 5, y: 17, width: 190, height: 78) && box.borderRect == NSRect(x: 0, y: 12, width: 200, height: 88)
          && box.titleRect.minY == 0, "a title below the bottom")
    box.titlePosition = .atTop
    box.title = ""
    check(box.titleRect.width == 8 && content.frame.height == 78, "an empty title still takes its place")
    box.title = "Hello"
    box.contentViewMargins = NSSize(width: 10, height: 20)
    check(content.frame == NSRect(x: 10, y: 20, width: 180, height: 48), "the margins lay the content out again")
    box.setFrameSize(NSSize(width: 300, height: 200))
    check(content.frame == NSRect(x: 10, y: 20, width: 280, height: 148), "the content resizes with the box")
    box.boxType = .custom
    check(content.frame == NSRect(x: 10, y: 20, width: 280, height: 148) && box.titleRect == .zero && box.borderRect == NSRect(x: 0, y: 0, width: 300, height: 200),
          "a custom box shows no title and leaves the content where it was")
    box.boxType = .separator
    check(box.contentView == nil, "QUIRK: a separator has no content view")
    box.boxType = NSBox.BoxType(rawValue: 1)!
    check(box.titleRect.minY == 186, "a secondary box shows its title")
    box.boxType = .primary
    box.contentViewMargins = NSSize(width: 5, height: 5)
    let inner = NSView(frame: NSRect(x: 0, y: 0, width: 10, height: 10))
    box.contentView = inner
    check(inner.frame == NSRect(x: 5, y: 5, width: 290, height: 178) && content.superview == nil, "a new content view fills the content area")
    box.setFrameFromContentFrame(NSRect(x: 10, y: 10, width: 100, height: 50))
    check(box.frame == NSRect(x: 5, y: 5, width: 110, height: 72) && inner.frame == NSRect(x: 5, y: 5, width: 100, height: 50), "a frame from a content frame")
    box.sizeToFit()
    check(box.frame.height == 22 && inner.frame.height == 0 && inner.frame.origin == NSPoint(x: 5, y: 5), "an empty box fits its title")

    let custom = NSBox(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
    custom.boxType = .custom
    custom.contentView = NSView()
    check(custom.contentView?.frame == NSRect(x: 6, y: 6, width: 188, height: 88), "QUIRK: a custom box's content is inside its border width too")
    let plain = NSBox(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
    plain.titlePosition = .noTitle
    plain.setFrameFromContentFrame(NSRect(x: 10, y: 10, width: 100, height: 50))
    check(plain.frame == NSRect(x: 5, y: 5, width: 110, height: 60), "without a title, only the margins")
    plain.borderType = .noBorder
    check(plain.contentView?.frame == NSRect(x: 5, y: 5, width: 100, height: 50), "the border type leaves the layout alone")

    // A new split view.
    let split = NSSplitView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
    check(!split.isVertical && split.dividerStyle == .thick && split.dividerThickness == 9 && split.isFlipped && split.arrangesAllSubviews
          && split.autosaveName == nil && split.holdingPriorityForSubview(at: 0) == .defaultLow && split.delegate == nil, "QUIRK: a new split view's settings")
    check(split.dividerColor.alphaComponent == 0, "QUIRK: its dividers are drawn in a clear colour")
    let a = NSView(frame: NSRect(x: 0, y: 0, width: 50, height: 50)), c = NSView(frame: NSRect(x: 0, y: 0, width: 30, height: 30))
    split.addSubview(a)
    split.addSubview(c)
    check(a.frame.width == 50 && split.arrangedSubviews == [a, c], "subviews are panes, not laid out as they are added")
    split.adjustSubviews()
    check(a.frame == NSRect(x: 0, y: 0, width: 200, height: 57) && c.frame == NSRect(x: 0, y: 66, width: 200, height: 34),
          "panes keep their shares, the last takes the rest")
    split.isVertical = true
    check(a.frame.height == 57, "turning vertical lays nothing out")
    split.adjustSubviews()
    check(a.frame == NSRect(x: 0, y: 0, width: 95.5, height: 100) && c.frame == NSRect(x: 104.5, y: 0, width: 95.5, height: 100), "QUIRK: shares land on half points")
    check(split.minPossiblePositionOfDivider(at: 0) == 0 && split.maxPossiblePositionOfDivider(at: 0) == 191, "a divider's range")
    check(split.minPossiblePositionOfDivider(at: 5) == -1 && split.maxPossiblePositionOfDivider(at: 5) == -1, "QUIRK: no divider has no range")
    split.setPosition(60, ofDividerAt: 0)
    check(a.frame == NSRect(x: 0, y: 0, width: 60, height: 100) && c.frame == NSRect(x: 69, y: 0, width: 131, height: 100), "moving a divider")
    split.setPosition(500, ofDividerAt: 0)
    check(a.frame.width == 191 && c.frame == NSRect(x: 200, y: 0, width: 0, height: 100), "not past the end")
    split.setPosition(-5, ofDividerAt: 0)
    check(a.frame.width == 0 && c.frame == NSRect(x: 9, y: 0, width: 191, height: 100) && !split.isSubviewCollapsed(a), "QUIRK: a pane squeezed to nothing is not collapsed")
    split.setPosition(100, ofDividerAt: 0)
    let limits = SplitLimits()
    split.delegate = limits
    split.setPosition(10, ofDividerAt: 0)
    check(a.frame.width == 40 && c.frame == NSRect(x: 49, y: 0, width: 151, height: 100) && limits.log == ["min 0.0 0", "max 191.0 0", "pos 40.0 0"],
          "QUIRK: the delegate limits a divider moved in code")
    split.setFrameSize(NSSize(width: 300, height: 100))
    check(a.frame == NSRect(x: 0, y: 0, width: 61, height: 100) && c.frame == NSRect(x: 70, y: 0, width: 230, height: 100), "resizing keeps the shares")
    split.dividerStyle = .paneSplitter
    check(split.dividerThickness == 10, "the pane splitter style")
    split.dividerStyle = .thin
    check(split.dividerThickness == 1 && a.frame.width == 61, "the thin style; changing it lays nothing out")
    split.setHoldingPriority(.defaultHigh, forSubviewAt: 0)
    check(split.holdingPriorityForSubview(at: 0) == .defaultHigh && split.holdingPriorityForSubview(at: 1) == .defaultLow, "holding priorities")

    let resizer = SplitResizer()
    split.delegate = resizer
    split.setFrameSize(NSSize(width: 320, height: 100))
    check(resizer.oldSizes == [NSSize(width: 300, height: 100)] && a.frame.width == 61, "a delegate can lay the panes out itself")

    // Arranged subviews.
    let arranged = NSSplitView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
    arranged.isVertical = true
    let x1 = NSView(), x2 = NSView(), x3 = NSView()
    arranged.addArrangedSubview(x1)
    arranged.addArrangedSubview(x2)
    check(arranged.subviews == [x1, x2] && x1.frame == .zero, "QUIRK: added panes are not laid out")
    arranged.insertArrangedSubview(x3, at: 0)
    check(arranged.arrangedSubviews == [x3, x1, x2], "inserting a pane first")
    arranged.removeArrangedSubview(x1)
    check(arranged.arrangedSubviews == [x3, x2] && x1.superview == nil, "QUIRK: removing a pane removes the subview")
    arranged.arrangesAllSubviews = false
    check(arranged.arrangedSubviews.count == 2, "the panes stay when not every subview is one")
    let only = NSSplitView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
    only.arrangesAllSubviews = false
    only.addSubview(NSView())
    check(only.arrangedSubviews.isEmpty, "a subview added then is not a pane")

    // A hidden pane collapses: it keeps its frame, the next one starts after its divider.
    let hiding = NSSplitView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
    hiding.isVertical = true
    let h = NSView(frame: NSRect(x: 0, y: 0, width: 40, height: 40)), k = NSView(frame: NSRect(x: 0, y: 0, width: 40, height: 40))
    hiding.addSubview(h)
    hiding.addSubview(k)
    hiding.adjustSubviews()
    h.isHidden = true
    hiding.adjustSubviews()
    check(h.frame.width == 95.5 && k.frame == NSRect(x: 9, y: 0, width: 191, height: 100) && hiding.isSubviewCollapsed(h), "a hidden pane collapses")
    hiding.autosaveName = "Panes"
    check(hiding.autosaveName == "Panes", "the autosave name")
}
