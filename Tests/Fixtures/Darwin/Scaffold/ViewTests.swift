import AppKit
import CoreGraphics
import Foundation

// Behavior of NSView as the documentation describes it. Numbers for rotation,
// flipping, autoresizing and the layer were also read back from the system's
// own AppKit with the same calls.

final class FlippedView: NSView { override var isFlipped: Bool { true } }
final class TaggedView: NSView {
    var number = -1
    override var tag: Int { number }
}
final class RecordingView: NSView {
    var log: [String] = []
    override func viewWillMove(toSuperview newSuperview: NSView?) { log.append("willMoveToSuperview \(newSuperview != nil)") }
    override func viewDidMoveToSuperview() { log.append("didMoveToSuperview") }
    override func viewWillMove(toWindow newWindow: NSWindow?) { log.append("willMoveToWindow \(newWindow != nil)") }
    override func viewDidMoveToWindow() { log.append("didMoveToWindow \(window != nil)") }
    override func didAddSubview(_ subview: NSView) { log.append("didAdd") }
    override func willRemoveSubview(_ subview: NSView) { log.append("willRemove") }
    override func layout() { log.append("layout"); super.layout() }
    override func viewWillDraw() { log.append("willDraw"); super.viewWillDraw() }
}

private func near(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) < 1e-9 }
private func near(_ a: NSPoint, _ b: NSPoint) -> Bool { near(a.x, b.x) && near(a.y, b.y) }
private func near(_ a: NSRect, _ b: NSRect) -> Bool { near(a.minX, b.minX) && near(a.minY, b.minY) && near(a.width, b.width) && near(a.height, b.height) }

func runViewTests() {
    // A new view.
    let plain = NSView()
    check(plain.frame == .zero && plain.bounds == .zero, "a view made with init has an empty frame")
    check(plain.superview == nil && plain.window == nil && plain.subviews.isEmpty, "and no place in a tree")
    check(plain.tag == -1 && !plain.isFlipped && !plain.isOpaque && !plain.isHidden && plain.alphaValue == 1, "with the default tag, flip, opacity, visibility and alpha")
    check(plain.autoresizingMask.isEmpty && plain.autoresizesSubviews && plain.translatesAutoresizingMaskIntoConstraints, "no mask, subviews resize, mask becomes constraints")
    check(plain.needsLayout && !plain.needsDisplay && !plain.wantsLayer && plain.layer == nil, "needs layout at first, nothing else")
    let framed = NSView(frame: NSRect(x: 10, y: 20, width: 30, height: 40))
    check(framed.frame == NSRect(x: 10, y: 20, width: 30, height: 40) && framed.bounds == NSRect(x: 0, y: 0, width: 30, height: 40), "initWithFrame sets the frame; the bounds start at the origin")

    // The subview tree.
    let root = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
    let a = NSView(frame: NSRect(x: 10, y: 10, width: 100, height: 100))
    let b = NSView(frame: NSRect(x: 20, y: 20, width: 30, height: 30))
    root.addSubview(a); a.addSubview(b)
    check(a.superview === root && b.superview === a && root.subviews.count == 1 && a.subviews[0] === b, "addSubview builds the tree")
    check(b.nextResponder === a && a.nextResponder === root && root.nextResponder == nil, "a view's next responder is its superview")
    check(b.isDescendant(of: root) && b.isDescendant(of: b) && !root.isDescendant(of: b), "isDescendantOf includes the view itself")
    let sibling = NSView(); root.addSubview(sibling)
    check(b.ancestorShared(with: sibling) === root && b.ancestorShared(with: a) === a, "the shared ancestor is the closest view that holds both")
    check(plain.ancestorShared(with: root) == nil, "views of different trees share none")
    let x = NSView(), y = NSView(), z = NSView()
    root.addSubview(x); root.addSubview(y)
    root.addSubview(z, positioned: .below, relativeTo: y)
    check(root.subviews.map { $0 === z ? "z" : $0 === y ? "y" : $0 === x ? "x" : "?" }.joined().hasSuffix("xzy"), "positioned: below puts the view under the other one")
    root.addSubview(z, positioned: .above, relativeTo: y)
    check(root.subviews.last === z, "positioned: above puts it over")
    root.addSubview(x)
    check(root.subviews.last === x && root.subviews.filter { $0 === x }.count == 1, "adding a subview again brings it to the front")
    let other = NSView(); other.addSubview(x)
    check(x.superview === other && !root.subviews.contains { $0 === x }, "adding to another view moves it")
    let replacement = NSView()
    root.replaceSubview(a, with: replacement)
    check(a.superview == nil && root.subviews[0] === replacement, "replaceSubview puts the new view where the old one was")
    b.removeFromSuperview(); a.removeFromSuperview()
    check(b.superview == nil && b.nextResponder == nil, "removeFromSuperview detaches and clears the responder chain")
    let set1 = NSView(), set2 = NSView(), set3 = NSView()
    let holder = NSView(); holder.addSubview(set1); holder.addSubview(set2)
    holder.subviews = [set3, set2]
    check(holder.subviews.count == 2 && holder.subviews[0] === set3 && holder.subviews[1] === set2 && set1.superview == nil && set3.superview === holder, "setting subviews swaps the set and the order")

    // Hierarchy callbacks happen in a fixed order.
    let record = RecordingView(), parent = RecordingView()
    parent.addSubview(record)
    check(record.log == ["willMoveToSuperview true", "didMoveToSuperview"] && parent.log == ["didAdd"], "adding calls the move hooks, then didAddSubview")
    record.removeFromSuperview()
    check(record.log.suffix(2) == ["willMoveToSuperview false", "didMoveToSuperview"] && parent.log.last == "willRemove", "removing calls willRemoveSubview first and then the move hooks")

    // Tags.
    let tagRoot = TaggedView(), tagChild = TaggedView(), tagGrandchild = TaggedView()
    tagRoot.number = 1; tagChild.number = 2; tagGrandchild.number = 3
    tagRoot.addSubview(tagChild); tagChild.addSubview(tagGrandchild)
    check(tagRoot.viewWithTag(1) === tagRoot && tagRoot.viewWithTag(3) === tagGrandchild && tagRoot.viewWithTag(9) == nil, "viewWithTag: finds the view itself and views below it")
    check(plain.viewWithTag(0) == nil && plain.viewWithTag(-1) === plain, "plain views have the tag -1")

    // Frame, bounds and scale.
    let v = NSView(frame: NSRect(x: 100, y: 50, width: 80, height: 40))
    let host = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 300)); host.addSubview(v)
    check(v.convert(NSPoint(x: 10, y: 5), to: host) == NSPoint(x: 110, y: 55), "a point converts by the frame origin")
    check(v.convert(NSPoint(x: 110, y: 55), from: host) == NSPoint(x: 10, y: 5), "and back")
    v.setBoundsOrigin(NSPoint(x: 5, y: 3))
    check(v.bounds == NSRect(x: 5, y: 3, width: 80, height: 40) && v.convert(NSPoint(x: 10, y: 5), to: host) == NSPoint(x: 105, y: 52), "the bounds origin shifts the contents")
    v.setBoundsSize(NSSize(width: 160, height: 80))
    check(v.bounds == NSRect(x: 10, y: 6, width: 160, height: 80) && v.frame == NSRect(x: 100, y: 50, width: 80, height: 40), "bigger bounds scale the contents down and keep the frame; the origin keeps its place in the frame")
    check(v.convert(NSPoint(x: 10, y: 5), to: host) == NSPoint(x: 100, y: 49.5), "converting uses the scale")
    check(v.convert(NSSize(width: 10, height: 10), to: host) == NSSize(width: 5, height: 5), "sizes scale too")
    v.setFrameSize(NSSize(width: 100, height: 50))
    check(v.bounds == NSRect(x: 10, y: 6, width: 200, height: 100), "a new frame size keeps the scale")
    v.setBoundsSize(NSSize(width: 0, height: 10)); v.setBoundsSize(NSSize(width: -5, height: 10))
    check(v.bounds.width == 200, "a bounds size that is not positive changes nothing")
    v.bounds = NSRect(x: 0, y: 0, width: 100, height: 50); v.setBoundsOrigin(.zero)
    v.bounds = NSRect(x: 5, y: 5, width: 50, height: 25)
    check(v.convert(NSPoint(x: 5, y: 5), to: host) == NSPoint(x: 100, y: 50) && v.convert(NSPoint(x: 55, y: 30), to: host) == NSPoint(x: 200, y: 100), "setBounds places the rectangle over the frame")
    check(v.isRotatedOrScaledFromBase && !v.isRotatedFromBase, "a scaled view is scaled but not rotated")
    v.bounds = NSRect(x: 0, y: 0, width: 100, height: 50)
    v.setBoundsOrigin(NSPoint(x: 4, y: 6)); v.translateOrigin(to: NSPoint(x: 1, y: 1))
    check(v.bounds.origin == NSPoint(x: 3, y: 5), "translateOriginToPoint: moves the bounds origin back by the amount")
    v.setBoundsOrigin(.zero); v.scaleUnitSquare(to: NSSize(width: 2, height: 2))
    check(v.bounds.size == NSSize(width: 50, height: 25), "scaleUnitSquareToSize: halves the bounds for a factor of two")

    // Rotation.
    let r = NSView(frame: NSRect(x: 100, y: 50, width: 80, height: 40)); host.addSubview(r)
    r.frameRotation = 90
    check(r.frame == NSRect(x: 100, y: 50, width: 80, height: 40) && r.frameRotation == 90, "frame rotation leaves the frame property alone")
    check(near(r.convert(NSPoint(x: 10, y: 5), to: host), NSPoint(x: 95, y: 60)), "a quarter turn counterclockwise about the frame origin")
    check(near(r.convert(NSPoint(x: 95, y: 60), from: host), NSPoint(x: 10, y: 5)), "and back")
    r.frameRotation = 30
    check(near(r.convert(NSPoint(x: 10, y: 0), to: host), NSPoint(x: 108.66025403784438, y: 55)), "thirty degrees")
    check(near(r.convert(NSRect(x: 0, y: 0, width: 10, height: 10), to: host), NSRect(x: 95, y: 50, width: 13.660254037844386, height: 13.660254037844386)), "a rectangle converts to the box around its corners")
    check(r.isRotatedFromBase && r.isRotatedOrScaledFromBase, "a rotated view is rotated from base")
    let child = NSView(frame: NSRect(x: 0, y: 0, width: 5, height: 5)); r.addSubview(child)
    check(child.isRotatedFromBase, "and so are its subviews")
    r.frameRotation = 0
    check(!r.isRotatedFromBase && !child.isRotatedFromBase, "turning back makes them unrotated")
    r.boundsRotation = 90
    check(near(r.convert(NSPoint(x: 10, y: 5), to: host), NSPoint(x: 95, y: 60)) && r.boundsRotation == 90, "bounds rotation turns the contents too")
    check(near(r.bounds, NSRect(x: 0, y: -80, width: 40, height: 80)), "the bounds are the box around the rotated frame")
    r.setBoundsOrigin(NSPoint(x: 3, y: 4))
    check(near(r.convert(NSPoint(x: 10, y: 5), to: host), NSPoint(x: 92, y: 56)) && near(r.bounds, NSRect(x: 4, y: -83, width: 40, height: 80)), "a bounds origin shifts a rotated view's contents")
    r.setBoundsOrigin(.zero); r.boundsRotation = 0
    r.rotate(byDegrees: 30); r.rotate(byDegrees: 30)
    check(near(r.boundsRotation, 60), "rotate(byDegrees:) adds to the bounds rotation")
    r.boundsRotation = 0

    // Hit testing hits the deepest visible view, the front-most among overlaps.
    let top = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
    let hitA = NSView(frame: NSRect(x: 10, y: 10, width: 100, height: 100))
    let hitB = NSView(frame: NSRect(x: 20, y: 20, width: 30, height: 30))
    top.addSubview(hitA); hitA.addSubview(hitB)
    check(top.hitTest(NSPoint(x: 40, y: 40)) === hitB && top.hitTest(NSPoint(x: 15, y: 15)) === hitA && top.hitTest(NSPoint(x: 399, y: 299)) === top, "hitTest: finds the deepest view")
    check(top.hitTest(NSPoint(x: 500, y: 500)) == nil && top.hitTest(NSPoint(x: 400, y: 10)) == nil, "and nothing outside the frame, whose far edge is outside")
    check(hitA.hitTest(NSPoint(x: 40, y: 40)) === hitB, "the point is in the superview's coordinates for the view it is sent to")
    let overlap = NSView(frame: hitA.frame); top.addSubview(overlap)
    check(top.hitTest(NSPoint(x: 15, y: 15)) === overlap, "a view later in the subviews is in front")
    overlap.isHidden = true
    check(top.hitTest(NSPoint(x: 15, y: 15)) === hitA && overlap.isHidden && !hitA.isHidden, "a hidden view is skipped")
    hitA.isHidden = true
    check(top.hitTest(NSPoint(x: 40, y: 40)) === top && hitB.isHiddenOrHasHiddenAncestor && !hitB.isHidden, "and so is everything under it")
    hitA.isHidden = false; overlap.removeFromSuperview()
    let rotated = NSView(frame: NSRect(x: 200, y: 100, width: 100, height: 20)); top.addSubview(rotated)
    rotated.frameRotation = 90
    check(top.hitTest(NSPoint(x: 195, y: 150)) === rotated && top.hitTest(NSPoint(x: 250, y: 110)) === top, "a rotated view is hit where it is drawn")
    check(top.isMousePoint(NSPoint(x: 1, y: 1), in: NSRect(x: 0, y: 0, width: 2, height: 2)) && !top.isMousePoint(NSPoint(x: 2, y: 1), in: NSRect(x: 0, y: 0, width: 2, height: 2)), "mouse:inRect: takes the far edges to be outside")

    // Flipped coordinates.
    let flipped = FlippedView(frame: NSRect(x: 100, y: 50, width: 80, height: 40)); host.addSubview(flipped)
    check(flipped.convert(NSPoint(x: 10, y: 5), to: host) == NSPoint(x: 110, y: 85), "a flipped view in an unflipped one measures y from its top")
    check(flipped.convert(NSRect(x: 0, y: 0, width: 10, height: 5), to: host) == NSRect(x: 100, y: 85, width: 10, height: 5), "a rectangle flips to the box it covers")
    let flippedHost = FlippedView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
    let inside = NSView(frame: NSRect(x: 100, y: 50, width: 80, height: 40)); flippedHost.addSubview(inside)
    check(inside.convert(NSPoint(x: 10, y: 5), to: flippedHost) == NSPoint(x: 110, y: 85), "an unflipped view in a flipped one flips too")
    let flippedChild = NSView(frame: NSRect(x: 0, y: 0, width: 10, height: 10)); flipped.addSubview(flippedChild)
    check(flipped.hitTest(NSPoint(x: 150, y: 60)) === flipped && host.hitTest(NSPoint(x: 105, y: 85)) === flippedChild, "hit testing follows the flip")
    flipped.setBoundsOrigin(NSPoint(x: 0, y: 3))
    check(flipped.convert(NSPoint(x: 10, y: 5), to: host) == NSPoint(x: 110, y: 88), "bounds origin and flip together")
    flipped.setBoundsOrigin(.zero); flipped.boundsRotation = 90
    check(near(flipped.convert(NSPoint(x: 10, y: 5), to: host), NSPoint(x: 95, y: 80)), "and bounds rotation and flip")
    flipped.boundsRotation = 0

    // Conversion between views, and to the window.
    let far = NSView(frame: NSRect(x: 250, y: 200, width: 50, height: 50)); host.addSubview(far)
    check(far.convert(NSPoint(x: 1, y: 2), from: v) == v.convert(NSPoint(x: 1, y: 2), to: far), "from and to agree")
    check(v.convert(NSPoint(x: 5, y: 5), to: nil) == v.convert(NSPoint(x: 5, y: 5), to: host), "a nil view stands for the window's base")
    check(far.convert(NSRect(x: 0, y: 0, width: 5, height: 5), to: nil) == NSRect(x: 250, y: 200, width: 5, height: 5), "rectangles too")

    // Autoresizing: the change is shared among the flexible parts in proportion to their sizes.
    let sup = NSView(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
    let sub = NSView(frame: NSRect(x: 10, y: 10, width: 20, height: 20)); sup.addSubview(sub)
    sub.autoresizingMask = [.width, .minXMargin]
    sup.setFrameSize(NSSize(width: 160, height: 100))
    check(sub.frame == NSRect(x: 30, y: 10, width: 60, height: 20), "a margin of 10 and a width of 20 share a change of 60 as 20 and 40")
    sub.autoresizingMask = [.width, .height, .minYMargin, .maxYMargin]
    sup.setFrameSize(NSSize(width: 160, height: 200))
    check(sub.frame == NSRect(x: 30, y: 20, width: 60, height: 40), "three vertical parts of 10, 20 and 70 share 100 as 10, 20 and 70")
    sub.autoresizingMask = []
    sup.setFrameSize(NSSize(width: 100, height: 100))
    check(sub.frame == NSRect(x: 30, y: 20, width: 60, height: 40), "a view with no mask stays")
    sub.frame = NSRect(x: 10, y: 10, width: 20, height: 20); sub.autoresizingMask = [.maxXMargin, .maxYMargin]
    sup.setFrameSize(NSSize(width: 200, height: 200))
    check(sub.frame == NSRect(x: 10, y: 10, width: 20, height: 20), "flexible far margins leave the view where it is")
    sub.autoresizingMask = [.width]; sup.autoresizesSubviews = false
    sup.setFrameSize(NSSize(width: 300, height: 300))
    check(sub.frame == NSRect(x: 10, y: 10, width: 20, height: 20), "a superview that does not autoresize leaves its subviews")
    sup.autoresizesSubviews = true
    sub.frame = NSRect(x: 0, y: 0, width: 0, height: 0); sub.autoresizingMask = [.minXMargin, .width]
    sup.setFrameSize(NSSize(width: 340, height: 300))
    check(sub.frame.minX == 20 && sub.frame.width == 20, "parts that are all zero share the change equally")
    sub.frame = NSRect(x: 10, y: 10, width: 20, height: 20); sub.autoresizingMask = [.width]
    sup.setFrameSize(NSSize(width: 10, height: 300))
    check(sub.frame.width == 0, "a width never goes below zero")
    let counter = RecordingViewResize(frame: NSRect(x: 0, y: 0, width: 10, height: 10)); counter.addSubview(NSView())
    counter.setFrameSize(NSSize(width: 20, height: 10))
    check(counter.resized == [NSSize(width: 10, height: 10)], "resizeSubviews(withOldSize:) gets the old size")
    counter.setFrameSize(NSSize(width: 20, height: 10))
    check(counter.resized.count == 1, "and is not called when the size did not change")

    // Layer backing.
    let backed = NSView(frame: NSRect(x: 5, y: 6, width: 7, height: 8))
    backed.wantsLayer = true
    check(backed.wantsLayer && backed.layer != nil, "wantsLayer makes a backing layer")
    check(backed.layer?.frame == NSRect(x: 5, y: 6, width: 7, height: 8) && backed.layer?.anchorPoint == .zero, "which has the view's frame")
    backed.frame = NSRect(x: 1, y: 2, width: 3, height: 4); backed.alphaValue = 0.5; backed.isHidden = true
    check(backed.layer?.frame == NSRect(x: 1, y: 2, width: 3, height: 4) && backed.layer?.opacity == 0.5 && backed.layer?.isHidden == true, "the layer follows the frame, alpha and visibility")
    backed.alphaValue = 7
    check(backed.alphaValue == 7, "alpha is kept as given")
    let backedChild = NSView(); backedChild.wantsLayer = true; backed.addSubview(backedChild)
    check(backedChild.layer?.superlayer === backed.layer, "a layer-backed subview's layer is a sublayer of its superview's")
    backedChild.removeFromSuperview()
    check(backedChild.layer?.superlayer == nil, "removing the view removes the sublayer")
    let late = NSView(); backed.addSubview(late); late.wantsLayer = true
    check(late.layer?.superlayer === backed.layer, "turning wantsLayer on later joins the superview's layer")
    backed.wantsLayer = false
    check(!backed.wantsLayer && backed.layer == nil, "turning it off drops the backing layer")
    let hosting = NSView(frame: NSRect(x: 1, y: 1, width: 5, height: 5)); let own = CALayer()
    hosting.layer = own
    hosting.wantsLayer = true
    check(hosting.layer === own && own.frame == NSRect(x: 1, y: 1, width: 5, height: 5), "a layer set by hand stays the view's layer, and takes its frame")
    hosting.frame = NSRect(x: 9, y: 9, width: 9, height: 9)
    check(own.frame == NSRect(x: 9, y: 9, width: 9, height: 9), "and follows it")
    final class CustomBacking: NSView { override func makeBackingLayer() -> CALayer { CAShapeLayer() } }
    let custom = CustomBacking(); custom.wantsLayer = true
    check(custom.layer is CAShapeLayer, "a subclass chooses the kind of backing layer")

    // Layout and display plumbing.
    let lay = RecordingView(frame: NSRect(x: 0, y: 0, width: 50, height: 50)), layChild = RecordingView(frame: NSRect(x: 0, y: 0, width: 5, height: 5))
    lay.addSubview(layChild); lay.log = []; layChild.log = []
    lay.layoutSubtreeIfNeeded()
    check(lay.log == ["layout"] && layChild.log == ["layout"] && !lay.needsLayout && !layChild.needsLayout, "a view that needs layout lays out, its subviews after it")
    lay.layoutSubtreeIfNeeded()
    check(lay.log == ["layout"], "and not again until marked")
    layChild.needsLayout = true
    check(!lay.needsLayout && layChild.needsLayout, "marking a view does not mark its superview")
    lay.log = []; layChild.log = []; lay.layoutSubtreeIfNeeded()
    check(lay.log.isEmpty && layChild.log == ["layout"] && !layChild.needsLayout, "but a pass from the superview reaches the marked subview")
    lay.needsDisplay = true
    check(!lay.needsDisplay, "a view in no window cannot need display")
    lay.setNeedsDisplay(NSRect(x: 0, y: 0, width: 1, height: 1))
    check(!lay.needsDisplay, "not even for a part of it")
    lay.display(); lay.displayIfNeeded()
    check(!lay.log.contains("willDraw"), "and displaying such a view does nothing")

    // Tracking areas.
    let tracked = NSView(frame: NSRect(x: 0, y: 0, width: 20, height: 20))
    let area = NSTrackingArea(rect: NSRect(x: 0, y: 0, width: 10, height: 10), options: [.mouseEnteredAndExited, .activeAlways], owner: tracked, userInfo: ["k": 1])
    check(area.rect == NSRect(x: 0, y: 0, width: 10, height: 10) && area.options == [.mouseEnteredAndExited, .activeAlways] && area.owner === tracked && area.userInfo?["k"] as? Int == 1, "a tracking area keeps what it was made with")
    check(NSTrackingArea.Options.mouseEnteredAndExited.rawValue == 1 && NSTrackingArea.Options.activeAlways.rawValue == 0x80 && NSTrackingArea.Options.inVisibleRect.rawValue == 0x200, "option values are the platform's")
    tracked.addTrackingArea(area); tracked.addTrackingArea(area)
    check(tracked.trackingAreas.count == 1 && tracked.trackingAreas[0] === area, "areas are added once")
    tracked.removeTrackingArea(area)
    check(tracked.trackingAreas.isEmpty, "and removed")
    weak var weakOwner: NSView?
    var orphan: NSTrackingArea?
    autoreleasepool {
        let temporary = NSView()
        weakOwner = temporary
        orphan = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways], owner: temporary, userInfo: nil)
    }
    check(weakOwner == nil && orphan != nil, "an area does not keep its owner alive")

    // The responder chain runs up the superviews.
    final class KeyCatcher: NSView { var got = 0; override func keyDown(with event: NSEvent) { got += 1 } }
    let catcher = KeyCatcher(), leaf = NSView(); catcher.addSubview(leaf)
    leaf.keyDown(with: NSEvent())
    check(catcher.got == 1, "an event the view does not handle goes to its superview")
    check(!plain.acceptsFirstMouse(for: nil) && !plain.acceptsFirstResponder, "a plain view accepts neither first mouse nor first responder")

    // Selectors are the platform's.
    for name in ["initWithFrame:", "frame", "setFrame:", "setFrameOrigin:", "setFrameSize:", "bounds", "setBounds:", "setBoundsOrigin:", "setBoundsSize:", "frameRotation", "setFrameRotation:", "boundsRotation", "setBoundsRotation:", "isFlipped", "isOpaque", "isHidden", "setHidden:", "hitTest:", "convertPoint:fromView:", "convertPoint:toView:", "convertSize:fromView:", "convertRect:toView:", "viewWithTag:", "tag", "addSubview:", "addSubview:positioned:relativeTo:", "removeFromSuperview", "replaceSubview:with:", "subviews", "superview", "window", "isDescendantOf:", "ancestorSharedWithView:", "autoresizingMask", "setAutoresizingMask:", "autoresizesSubviews", "resizeSubviewsWithOldSize:", "resizeWithOldSuperviewSize:", "needsLayout", "setNeedsLayout:", "layout", "layoutSubtreeIfNeeded", "needsDisplay", "setNeedsDisplay:", "setNeedsDisplayInRect:", "display", "displayIfNeeded", "drawRect:", "wantsLayer", "setWantsLayer:", "layer", "setLayer:", "makeBackingLayer", "alphaValue", "setAlphaValue:", "addTrackingArea:", "removeTrackingArea:", "trackingAreas", "updateTrackingAreas", "translateOriginToPoint:", "scaleUnitSquareToSize:", "rotateByAngle:", "isRotatedFromBase", "isHiddenOrHasHiddenAncestor", "mouse:inRect:", "viewWillMoveToWindow:", "viewDidMoveToSuperview"] {
        check(plain.responds(to: Selector((name))), "\(name) is a selector of NSView")
    }
}

final class RecordingViewResize: NSView {
    var resized: [NSSize] = []
    override func resizeSubviews(withOldSize oldSize: NSSize) { resized.append(oldSize); super.resizeSubviews(withOldSize: oldSize) }
}
