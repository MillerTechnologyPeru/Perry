import AppKit
import Foundation

// NSStackView. The frames were read back from the system's own AppKit with
// the same views and settings (macOS 27.0.1), a 300 by 100 stack of three
// views whose intrinsic sizes are 40x20, 60x30 and 20x10.

private final class Sized: NSView {
    let size: NSSize
    init(_ width: CGFloat, _ height: CGFloat) { size = NSSize(width: width, height: height); super.init(frame: .zero) }
    required init?(coder: NSCoder) { size = .zero; super.init(coder: coder) }
    override var intrinsicContentSize: NSSize { size }
}

private func arranged(_ orientation: NSUserInterfaceLayoutOrientation, _ distribution: NSStackView.Distribution, _ alignment: NSLayoutConstraint.Attribute,
                      spacing: CGFloat = 8, insets: NSEdgeInsets = NSEdgeInsets(), hide: Bool = false) -> (stack: NSStackView, frames: [NSRect]) {
    let stack = NSStackView(frame: NSRect(x: 0, y: 0, width: 300, height: 100))
    stack.orientation = orientation; stack.distribution = distribution; stack.alignment = alignment; stack.spacing = spacing; stack.edgeInsets = insets
    let views = [Sized(40, 20), Sized(60, 30), Sized(20, 10)]
    for view in views { stack.addArrangedSubview(view) }
    if hide { views[1].isHidden = true }
    stack.layoutSubtreeIfNeeded()
    return (stack, views.map(\.frame))
}

private func rects(_ values: [[CGFloat]]) -> [NSRect] { values.map { NSRect(x: $0[0], y: $0[1], width: $0[2], height: $0[3]) } }

func runStackViewTests() {
    // The values were read on a screen of scale 2, which edges round to.
    var r = arranged(.horizontal, .gravityAreas, .centerY)
    check(r.frames == rects([[0, 40, 40, 20], [48, 35, 60, 30], [116, 45, 20, 10]]), "a row of gravity areas packs the views at the leading edge, centered")
    check(r.stack.fittingSize == NSSize(width: 136, height: 30) && !r.stack.isFlipped, "it fits the views and the spacing, and is not flipped")
    check(arranged(.horizontal, .fill, .centerY).frames == rects([[0, 40, 204, 20], [212, 35, 60, 30], [280, 45, 20, 10]]), "fill stretches the first of the equally hugging views")
    check(arranged(.horizontal, .fillEqually, .centerY).frames == rects([[0, 40, 94.5, 20], [102.5, 35, 95, 30], [205.5, 45, 94.5, 10]]), "fill equally shares the length, edges on whole pixels")
    check(arranged(.horizontal, .fillEqually, .centerY).stack.fittingSize.width == 196, "and fits three of the longest")
    check(arranged(.horizontal, .fillProportionally, .centerY).frames == rects([[0, 40, 94.5, 20], [102.5, 35, 142, 30], [252.5, 45, 47.5, 10]]), "fill proportionally follows the lengths")
    check(arranged(.horizontal, .equalSpacing, .centerY).frames == rects([[0, 40, 40, 20], [130, 35, 60, 30], [280, 45, 20, 10]]), "equal spacing spreads the gaps")
    check(arranged(.horizontal, .equalCentering, .centerY).frames == rects([[0, 40, 40, 20], [125, 35, 60, 30], [280, 45, 20, 10]]), "equal centering spaces the centers")
    check(arranged(.horizontal, .equalCentering, .centerY).stack.fittingSize.width == 146, "and fits the widest gap between centers")
    check(arranged(.horizontal, .gravityAreas, .top).frames == rects([[0, 80, 40, 20], [48, 70, 60, 30], [116, 90, 20, 10]]), "top alignment")
    check(arranged(.horizontal, .gravityAreas, .bottom).frames == rects([[0, 0, 40, 20], [48, 0, 60, 30], [116, 0, 20, 10]]), "bottom alignment")
    check(arranged(.horizontal, .gravityAreas, .top, spacing: 0).frames.map(\.minX) == [0, 40, 100], "no spacing")
    let insets = NSEdgeInsets(top: 3, left: 5, bottom: 7, right: 9)
    check(arranged(.horizontal, .gravityAreas, .centerY, insets: insets).frames == rects([[5, 40, 40, 20], [53, 35, 60, 30], [121, 45, 20, 10]]), "the insets along the row count")
    check(arranged(.horizontal, .gravityAreas, .centerY, insets: insets).stack.fittingSize == NSSize(width: 150, height: 30), "the insets across it do not, for a centered row")
    check(arranged(.horizontal, .gravityAreas, .top, insets: insets).frames == rects([[5, 77, 40, 20], [53, 67, 60, 30], [121, 87, 20, 10]]), "QUIRK: the inset across counts on the near side when the views are aligned to it")
    check(arranged(.horizontal, .gravityAreas, .bottom, insets: insets).frames.map(\.minY) == [0, 0, 0], "QUIRK: and not on the far side")
    check(arranged(.horizontal, .fill, .top, insets: insets).frames == rects([[5, 77, 190, 20], [203, 67, 60, 30], [271, 87, 20, 10]]), "fill with insets")

    check(arranged(.vertical, .gravityAreas, .centerX).frames == rects([[130, 80, 40, 20], [120, 42, 60, 30], [140, 24, 20, 10]]), "a column runs from the top")
    check(arranged(.vertical, .gravityAreas, .centerX).stack.fittingSize == NSSize(width: 60, height: 76), "it fits the widest view and the heights")
    check(arranged(.vertical, .gravityAreas, .leading).frames.map(\.minX) == [0, 0, 0], "leading alignment")
    check(arranged(.vertical, .gravityAreas, .trailing).frames.map(\.minX) == [260, 240, 280], "trailing alignment")
    check(arranged(.vertical, .fill, .centerX).frames == rects([[130, 56, 40, 44], [120, 18, 60, 30], [140, 0, 20, 10]]), "a filled column")
    check(arranged(.vertical, .fillEqually, .leading, insets: insets).frames == rects([[5, 75, 40, 22], [5, 37, 60, 30], [5, 7, 20, 22]]), "a view longer than its equal share keeps its length")
    check(arranged(.vertical, .gravityAreas, .leading, insets: insets).stack.fittingSize == NSSize(width: 65, height: 86), "insets along a column count")

    // Hiding, spacing, bookkeeping.
    r = arranged(.horizontal, .gravityAreas, .centerY, hide: true)
    check(r.frames[2] == NSRect(x: 48, y: 45, width: 20, height: 10) && r.stack.fittingSize == NSSize(width: 68, height: 20), "a hidden view is left out")
    check(r.stack.detachedViews.count == 1 && r.stack.arrangedSubviews.count == 3 && r.stack.subviews.count == 3, "detached views stay arranged subviews")
    let stack = NSStackView(frame: NSRect(x: 0, y: 0, width: 300, height: 100))
    let a = Sized(40, 20), b = Sized(60, 30)
    stack.addArrangedSubview(a); stack.addArrangedSubview(b)
    check(stack.customSpacing(after: a) == CGFloat(Float.greatestFiniteMagnitude) && stack.spacing == 8 && stack.orientation == .horizontal
          && stack.alignment == .centerY && stack.distribution == .gravityAreas && stack.detachesHiddenViews, "defaults")
    check(stack.huggingPriority(for: .horizontal).rawValue == 249.99998 && stack.clippingResistancePriority(for: .vertical).rawValue == 1000
          && stack.visibilityPriority(for: a).rawValue == 1000, "default priorities")
    stack.setCustomSpacing(20, after: a)
    stack.layoutSubtreeIfNeeded()
    check(b.frame.minX == 60 && stack.customSpacing(after: a) == 20, "custom spacing")
    stack.removeArrangedSubview(a)
    check(a.superview === stack && stack.arrangedSubviews.count == 1, "removing an arranged view leaves it a subview")
    a.removeFromSuperview()
    b.removeFromSuperview()
    check(stack.arrangedSubviews.isEmpty, "removing a subview stops arranging it")
    let made = NSStackView(views: [Sized(1, 1), Sized(2, 2)])
    check(made.arrangedSubviews.count == 2 && made.views.count == 2 && !made.hasEqualSpacing, "the factory arranges the views")
    check(arranged(.horizontal, .gravityAreas, .centerY).stack.needsLayout == false, "laid out")
    r.stack.spacing = 1
    check(r.stack.needsLayout, "a changed setting marks for layout")

    // Inside Auto Layout: the stack takes the size its views need.
    let host = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
    let inner = NSStackView(views: [Sized(40, 20), Sized(60, 30)])
    inner.translatesAutoresizingMaskIntoConstraints = false
    host.addSubview(inner)
    NSLayoutConstraint.activate([inner.leadingAnchor.constraint(equalTo: host.leadingAnchor), inner.topAnchor.constraint(equalTo: host.topAnchor)])
    host.layoutSubtreeIfNeeded()
    check(inner.frame == NSRect(x: 0, y: 170, width: 108, height: 30), "a constrained stack takes its fitting size")
    check(inner.arrangedSubviews[1].frame == NSRect(x: 48, y: 0, width: 60, height: 30), "and arranges its views in it")
}
