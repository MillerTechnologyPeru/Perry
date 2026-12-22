import AppKit
import Foundation

// NSScrollView, NSClipView, NSScroller and NSRulerView. The values were read
// back from the system's own AppKit with the same views and calls (macOS
// 27.0.1), outside any window.

final class ScrollFlippedView: NSView {
    override var isFlipped: Bool { true }
}

/// A wheel or trackpad scroll by the deltas.
private final class WheelEvent: NSEvent {
    let deltas: NSPoint, precise: Bool
    init(_ dx: CGFloat, _ dy: CGFloat, precise: Bool = true) { (deltas, self.precise) = (NSPoint(x: dx, y: dy), precise); super.init() }
    override var type: NSEvent.EventType { .scrollWheel }
    override var scrollingDeltaX: CGFloat { deltas.x }
    override var scrollingDeltaY: CGFloat { deltas.y }
    override var hasPreciseScrollingDeltas: Bool { precise }
    required init?(coder: NSCoder) { nil }
}

/// Records the scroll events that reach it.
private final class WheelCatcher: NSView {
    var caught = 0
    override func scrollWheel(with event: NSEvent) { caught += 1 }
}

private func insets(_ value: NSEdgeInsets) -> [CGFloat] { [value.top, value.left, value.bottom, value.right] }

func runScrollViewTests() {
    // A new scroll view.
    let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
    check(scroll.isFlipped && !scroll.contentView.isFlipped, "a scroll view is flipped, its empty clip view not")
    check(scroll.contentView.frame == NSRect(x: 0, y: 0, width: 200, height: 100) && scroll.subviews == [scroll.contentView], "the clip view fills it")
    check(scroll.lineScroll == 10 && scroll.pageScroll == 10 && scroll.verticalLineScroll == 10 && scroll.horizontalPageScroll == 10, "line and page scrolls")
    check(!scroll.hasVerticalScroller && scroll.verticalScroller == nil && !scroll.autohidesScrollers, "no scrollers, which do not hide")
    check(scroll.borderType == .noBorder && scroll.drawsBackground && scroll.scrollerStyle == .overlay, "no border, a background, overlay scrollers")
    check(scroll.magnification == 1 && scroll.minMagnification == 0.25 && scroll.maxMagnification == 4 && !scroll.allowsMagnification, "magnification")
    check(scroll.usesPredominantAxisScrolling && scroll.automaticallyAdjustsContentInsets && scroll.verticalScrollElasticity == .automatic, "scrolling settings")
    check(scroll.findBarPosition == .aboveContent, "find bar settings")
    check(scroll.contentSize == NSSize(width: 200, height: 100) && scroll.documentVisibleRect == .zero, "the content size without a document")

    // Borders inset the clip view.
    scroll.borderType = .bezelBorder
    check(scroll.contentView.frame == NSRect(x: 1, y: 1, width: 198, height: 98), "a bezel border takes a point")
    scroll.borderType = .lineBorder
    check(scroll.contentView.frame == NSRect(x: 1, y: 1, width: 198, height: 98), "a line border takes a point")
    scroll.borderType = .grooveBorder
    check(scroll.contentView.frame == NSRect(x: 2, y: 2, width: 196, height: 96), "QUIRK: a groove border takes two")
    scroll.borderType = .noBorder

    // Frame and content sizes.
    func frame(_ border: NSBorderType, _ size: NSControl.ControlSize, _ style: NSScroller.Style, vertical: Bool = true) -> NSSize {
        NSScrollView.frameSize(forContentSize: NSSize(width: 100, height: 100), horizontalScrollerClass: NSScroller.self,
                               verticalScrollerClass: vertical ? NSScroller.self : nil, borderType: border, controlSize: size, scrollerStyle: style)
    }
    check(frame(.bezelBorder, .regular, .legacy) == NSSize(width: 119, height: 119), "legacy scrollers and a border add to the content")
    check(frame(.noBorder, .small, .legacy) == NSSize(width: 113, height: 113), "small legacy scrollers are 13 points")
    check(frame(.lineBorder, .regular, .overlay, vertical: false) == NSSize(width: 102, height: 102), "overlay scrollers take no room")
    check(NSScrollView.contentSize(forFrameSize: NSSize(width: 100, height: 100), horizontalScrollerClass: nil, verticalScrollerClass: NSScroller.self,
                                   borderType: .grooveBorder, controlSize: .regular, scrollerStyle: .legacy) == NSSize(width: 81, height: 98),
          "QUIRK: a groove border counts one point a side in the content size")
    check(NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy) == 17 && NSScroller.scrollerWidth(for: .mini, scrollerStyle: .legacy) == 13
          && NSScroller.scrollerWidth(for: .small, scrollerStyle: .overlay) == 15 && NSScroller.scrollerWidth(for: .large, scrollerStyle: .overlay) == 17,
          "scroller widths by size and style")
    check(NSScroller.preferredScrollerStyle == .overlay && NSScroller.isCompatibleWithOverlayScrollers, "the preferred style")

    // A document.
    let document = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
    scroll.documentView = document
    let clip = scroll.contentView
    check(clip.documentView === document && document.superview === clip && !clip.isFlipped, "the document is the clip view's, flipped as it is")
    check(clip.bounds == NSRect(x: 0, y: 0, width: 200, height: 100) && scroll.documentVisibleRect == NSRect(x: 0, y: 0, width: 200, height: 100), "it starts at its origin")
    clip.scroll(to: NSPoint(x: 50, y: 70))
    check(clip.bounds.origin == NSPoint(x: 50, y: 70) && scroll.documentVisibleRect == NSRect(x: 50, y: 70, width: 200, height: 100), "scrolling moves the bounds")
    check(clip.constrainBoundsRect(NSRect(x: -10, y: 500, width: 200, height: 100)) == NSRect(x: 0, y: 200, width: 200, height: 100), "the bounds stay within the document")
    check(clip.constrainBoundsRect(NSRect(x: 900, y: -40, width: 200, height: 100)) == NSRect(x: 200, y: 0, width: 200, height: 100), "at either end")
    check(clip.documentRect == document.frame && document.enclosingScrollView === scroll && scroll.enclosingScrollView == nil, "the document rect and the enclosing scroll view")

    scroll.documentView = NSView(frame: NSRect(x: 0, y: 0, width: 50, height: 40))
    check(scroll.contentView.bounds.origin == .zero, "a new document starts at its origin")
    check(clip.constrainBoundsRect(NSRect(x: 30, y: 30, width: 200, height: 100)) == NSRect(x: 0, y: 0, width: 200, height: 100),
          "QUIRK: a short document that is not flipped sits at the bottom")
    scroll.documentView = ScrollFlippedView(frame: NSRect(x: 0, y: 0, width: 50, height: 40))
    check(clip.isFlipped && clip.constrainBoundsRect(NSRect(x: 30, y: 30, width: 200, height: 100)).origin == .zero, "a short flipped document sits at the top")
    check(NSClipView(frame: NSRect(x: 0, y: 0, width: 10, height: 10)).documentRect == .zero, "QUIRK: a clip view without a document has an empty document rect")

    // Scrollers.
    let big = ScrollFlippedView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
    scroll.documentView = big
    scroll.hasVerticalScroller = true
    scroll.hasHorizontalScroller = true
    guard let vertical = scroll.verticalScroller, let horizontal = scroll.horizontalScroller else { return check(false, "the scrollers are made") }
    check(vertical.frame == NSRect(x: 183, y: 0, width: 17, height: 100) && horizontal.frame == NSRect(x: 0, y: 83, width: 200, height: 17),
          "overlay scrollers lie over the clip view's edges")
    check(scroll.contentView.frame == NSRect(x: 0, y: 0, width: 200, height: 100) && !vertical.isHidden, "and take no room from it")
    scroll.contentView.scroll(to: NSPoint(x: 100, y: 100))
    scroll.reflectScrolledClipView(scroll.contentView)
    check(abs(vertical.knobProportion - 1.0 / 3) < 1e-9 && vertical.doubleValue == 0.5 && horizontal.knobProportion == 0.5 && horizontal.doubleValue == 0.5,
          "the scrollers show the part in view")
    scroll.scrollerStyle = .legacy
    check(vertical.scrollerStyle == .legacy, "the scrollers take the scroll view's style")
    scroll.borderType = .grooveBorder
    check(scroll.contentView.frame == NSRect(x: 2, y: 2, width: 179, height: 79) && vertical.frame == NSRect(x: 181, y: 2, width: 17, height: 79)
          && horizontal.frame == NSRect(x: 2, y: 81, width: 179, height: 17), "legacy scrollers sit beside the clip view")
    scroll.borderType = .noBorder
    scroll.scrollerStyle = .overlay

    let autohide = NSScrollView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
    autohide.hasVerticalScroller = true
    check(!autohide.verticalScroller!.isHidden && !autohide.verticalScroller!.isEnabled, "a scroller with nothing to scroll shows, disabled")
    autohide.autohidesScrollers = true
    check(!autohide.verticalScroller!.isHidden, "QUIRK: one that hides still shows without a document")
    let fits = NSScrollView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
    fits.hasVerticalScroller = true
    fits.autohidesScrollers = true
    fits.documentView = NSView(frame: NSRect(x: 0, y: 0, width: 10, height: 10))
    check(fits.verticalScroller!.isHidden, "and hides with a document that fits")
    autohide.scrollerStyle = .legacy
    autohide.borderType = .lineBorder
    check(autohide.contentView.frame == NSRect(x: 1, y: 1, width: 198, height: 98), "a legacy scroller that hides takes no room while there is nothing to scroll")

    // A scroller on its own.
    let scroller = NSScroller(frame: NSRect(x: 0, y: 0, width: 15, height: 200))
    check(scroller.knobProportion == 0 && scroller.doubleValue == 0 && !scroller.isEnabled && scroller.scrollerStyle == .legacy
          && scroller.usableParts == .noScrollerParts && scroller.hitPart == .noPart && scroller.isFlipped, "QUIRK: a new scroller is disabled and empty")
    scroller.knobProportion = 0.25
    scroller.doubleValue = 0.5
    check(scroller.rect(for: .knob) == NSRect(x: 1, y: 75.5, width: 11, height: 48.5) && scroller.rect(for: .knobSlot) == NSRect(x: 1, y: 3, width: 11, height: 194),
          "QUIRK: the knob and its slot")
    check(scroller.rect(for: .decrementPage) == NSRect(x: 1, y: 3, width: 11, height: 72.5) && scroller.rect(for: .incrementLine) == .zero, "the page areas; no arrows")
    let across = NSScroller(frame: NSRect(x: 0, y: 0, width: 200, height: 15))
    across.knobProportion = 0.25
    across.doubleValue = 0.5
    check(across.rect(for: .knob) == NSRect(x: 76, y: 1, width: 48.5, height: 11) && across.rect(for: .knobSlot) == NSRect(x: 3, y: 1, width: 194, height: 11),
          "a horizontal scroller's knob")
    check(scroller.testPart(NSPoint(x: 5, y: 100)) == .noPart, "a disabled scroller has no parts to hit")
    scroller.isEnabled = true
    check(scroller.testPart(NSPoint(x: 5, y: 100)) == .knob && scroller.usableParts == .allScrollerParts,
          "an enabled one does")
    scroller.doubleValue = 2
    scroller.knobProportion = 3
    check(scroller.doubleValue == 1 && scroller.knobProportion == 1, "the value and proportion are clamped")

    // Content insets.
    let inset = NSScrollView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
    inset.documentView = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
    inset.contentInsets = NSEdgeInsets(top: 10, left: 5, bottom: 3, right: 2)
    check(insets(inset.contentView.contentInsets) == [10, 5, 3, 2], "the clip view takes the content insets")
    check(inset.contentView.constrainBoundsRect(NSRect(x: -50, y: -50, width: 200, height: 100)) == NSRect(x: -5, y: -3, width: 200, height: 100)
          && inset.contentView.constrainBoundsRect(NSRect(x: 900, y: 900, width: 200, height: 100)) == NSRect(x: 202, y: 210, width: 200, height: 100),
          "QUIRK: the bounds may scroll into the insets")

    // Rulers.
    check(NSScrollView.rulerViewClass === NSRulerView.self, "rulers are NSRulerViews")
    let ruled = NSScrollView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
    ruled.documentView = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
    ruled.hasVerticalRuler = true
    guard let ruler = ruled.verticalRulerView else { return check(false, "a vertical ruler is made") }
    check(ruler.orientation == .verticalRuler && ruler.ruleThickness == 17 && ruler.reservedThicknessForMarkers == 0 && ruler.requiredThickness == 17
          && ruler.scrollView === ruled && !ruler.isFlipped && ruler.markers == nil && ruler.clientView == nil, "QUIRK: a vertical ruler's settings")
    check(ruler.superview == nil && !ruled.rulersVisible, "rulers start hidden")
    ruled.rulersVisible = true
    check(ruler.superview === ruled && ruler.frame == NSRect(x: 0, y: 0, width: 17, height: 100), "a shown vertical ruler is at the left")
    check(ruled.contentView.frame == NSRect(x: 0, y: 0, width: 200, height: 100) && insets(ruled.contentView.contentInsets) == [0, 17, 0, 0],
          "QUIRK: the clip view keeps its frame and is inset by the ruler")
    ruled.hasHorizontalRuler = true
    guard let top = ruled.horizontalRulerView else { return check(false, "a horizontal ruler is made") }
    check(top.orientation == .horizontalRuler && top.requiredThickness == 32 && top.isFlipped && top.frame == NSRect(x: 0, y: 0, width: 200, height: 32),
          "a horizontal ruler is across the top")
    check(insets(ruled.contentView.contentInsets) == [32, 17, 0, 0], "both rulers inset the clip view")
    ruled.hasVerticalScroller = true
    check(ruled.verticalScroller!.frame == NSRect(x: 183, y: 32, width: 17, height: 68), "the scroller starts below the horizontal ruler")
    ruled.rulersVisible = false
    check(ruler.superview == nil && insets(ruled.contentView.contentInsets) == [0, 0, 0, 0], "hidden rulers leave")
    let standalone = NSRulerView(frame: NSRect(x: 0, y: 0, width: 50, height: 50))
    check(standalone.orientation == .horizontalRuler && standalone.reservedThicknessForMarkers == 15 && standalone.requiredThickness == 32, "QUIRK: a ruler made with a frame")
    standalone.reservedThicknessForMarkers = 5
    standalone.reservedThicknessForAccessoryView = 6
    check(standalone.requiredThickness == 28, "the required thickness adds the parts")
    check(standalone.measurementUnits.rawValue == (Locale.current.measurementSystem == .us ? "Inches" : "Centimeters"), "QUIRK: the units follow the locale")
    checkRaises("ruler-marker", "NSInternalInconsistencyException", "QUIRK: a ruler without a client view refuses markers") {
        standalone.addMarker((NSRulerMarker.self as NSObject.Type).init() as! NSRulerMarker)
    }

    // Magnification.
    let zoom = NSScrollView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
    zoom.documentView = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
    zoom.magnification = 2
    check(zoom.magnification == 2 && zoom.contentView.bounds == NSRect(x: 50, y: 25, width: 100, height: 50), "magnifying shrinks the bounds about their centre")
    zoom.magnification = 10
    check(zoom.magnification == 4, "up to the maximum")
    zoom.setMagnification(2, centeredAt: NSPoint(x: 200, y: 150))
    check(zoom.contentView.bounds == NSRect(x: 0, y: 0, width: 100, height: 50), "a point keeps its place in the view, within the document")
    zoom.magnify(toFit: NSRect(x: 0, y: 0, width: 400, height: 300))
    check(abs(zoom.magnification - 1.0 / 3) < 1e-9 && abs(zoom.contentView.bounds.width - 600) < 1e-6 && abs(zoom.contentView.bounds.minX) < 1e-6,
          "magnifying to fit a rectangle")

    // Scrolling views into view.
    let page = NSScrollView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
    let content = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
    let inner = NSView(frame: NSRect(x: 0, y: 0, width: 10, height: 10))
    content.addSubview(inner)
    page.documentView = content
    check(inner.enclosingScrollView === page, "a view deeper in the document has the scroll view too")
    content.scroll(NSPoint(x: 30, y: 40))
    check(page.contentView.bounds.origin == NSPoint(x: 30, y: 40), "scrollPoint puts the point at the clip view's origin")
    check(content.scrollToVisible(NSRect(x: 350, y: 250, width: 20, height: 20)) && page.contentView.bounds.origin == NSPoint(x: 170, y: 170),
          "scrollRectToVisible moves as little as shows the rectangle")
    check(!content.scrollToVisible(NSRect(x: 350, y: 250, width: 20, height: 20)) && content.visibleRect == NSRect(x: 170, y: 170, width: 200, height: 100),
          "and nothing when it shows")

    // A document that fills its scroll view keeps its size until the scroll view's changes.
    let filling = NSScrollView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
    let sizable = NSView(frame: NSRect(x: 0, y: 0, width: 50, height: 40))
    sizable.autoresizingMask = [.width, .height]
    filling.documentView = sizable
    check(sizable.frame.size == NSSize(width: 50, height: 40), "a document keeps its size when set")
    filling.setFrameSize(NSSize(width: 300, height: 150))
    check(sizable.frame.size == NSSize(width: 150, height: 90) && filling.contentView.frame.size == NSSize(width: 300, height: 150), "and resizes with it")

}

/// Scrolling by the mouse: wheel turns and clicks in a scroller. The system
/// handles these only for views in a window on screen, so these follow the
/// documented behaviour rather than a recorded run.
func runScrollInteractionTests() {
    let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
    scroll.documentView = ScrollFlippedView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
    scroll.hasVerticalScroller = true
    scroll.contentView.scroll(to: NSPoint(x: 100, y: 100))
    guard let vertical = scroll.verticalScroller else { return check(false, "the scroller is made") }
    // A click low in the vertical scroller's slot moves the knob there, and the document with it.
    let click = vertical.convert(NSPoint(x: 8, y: 98), to: nil)
    (vertical as NSResponder).mouseDown(with: NSEvent.mouseEvent(with: .leftMouseDown, location: click, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                                                 context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
    check(vertical.doubleValue == 1 && scroll.contentView.bounds.origin == NSPoint(x: 100, y: 200), "clicking a scroller's slot scrolls the document")


}
