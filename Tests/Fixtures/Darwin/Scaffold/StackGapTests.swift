import AppKit
import Foundation

// NSStackView rows that are too short, views that are not visible and
// baseline alignment. The values were read back from the system's own
// AppKit with the same views and calls (macOS 27.0.1), outside any window.

/// A view with a size and a baseline of its own.
private final class Lettered: NSView {
    let size: NSSize, baseline: CGFloat
    init(_ width: CGFloat, _ height: CGFloat, baseline: CGFloat) {
        (size, self.baseline) = (NSSize(width: width, height: height), baseline)
        super.init(frame: .zero)
    }
    required init?(coder: NSCoder) { nil }
    override var intrinsicContentSize: NSSize { size }
    override var firstBaselineOffsetFromTop: CGFloat { baseline }
    override var lastBaselineOffsetFromBottom: CGFloat { size.height - baseline }
}

/// A row of three views laid out at the width, after `setUp`.
private func row(width: CGFloat, _ setUp: (NSStackView, [NSView]) -> Void = { _, _ in }) -> (NSStackView, [NSView]) {
    let views = [Lettered(50, 20, baseline: 15), Lettered(60, 30, baseline: 20), Lettered(70, 20, baseline: 10)]
    let stack = NSStackView(views: views)
    stack.orientation = .horizontal
    setUp(stack, views)
    stack.frame = NSRect(x: 0, y: 0, width: width, height: 40)
    stack.layoutSubtreeIfNeeded()
    return (stack, views)
}

func runStackGapTests() {
    let (fitting, plain) = row(width: 196)
    check(fitting.fittingSize == NSSize(width: 196, height: 30) && plain.map(\.frame) == [NSRect(x: 0, y: 10, width: 50, height: 20),
          NSRect(x: 58, y: 5, width: 60, height: 30), NSRect(x: 126, y: 10, width: 70, height: 20)], "a row that fits")
    let (_, squeezed) = row(width: 150)
    check(squeezed[2].frame == NSRect(x: 126, y: 10, width: 70, height: 20), "QUIRK: views that resist compression overflow a short row")
    let (_, yielding) = row(width: 150) { _, views in views[2].setContentCompressionResistancePriority(.defaultLow, for: .horizontal) }
    check(yielding[2].frame == NSRect(x: 126, y: 10, width: 24, height: 20) && yielding[0].frame.width == 50, "one that resists less shrinks")
    let (_, held) = row(width: 150) { stack, views in stack.setVisibilityPriority(NSStackView.VisibilityPriority(500), for: views[1]) }
    check(!held[1].isHidden && held[1].frame.width == 60, "QUIRK: a lower visibility priority alone hides nothing")
    let (hiding, gone) = row(width: 196) { stack, views in stack.setVisibilityPriority(.notVisible, for: views[2]) }
    check(gone[2].isHidden && hiding.detachedViews == [gone[2]] && hiding.views.count == 3 && hiding.fittingSize == NSSize(width: 118, height: 30),
          "QUIRK: a view that is not visible is detached")
    hiding.setVisibilityPriority(.mustHold, for: gone[2])
    hiding.layoutSubtreeIfNeeded()
    check(!gone[2].isHidden && hiding.detachedViews.isEmpty, "and comes back")
    let (_, first) = row(width: 196) { stack, _ in stack.alignment = .firstBaseline }
    check(first.map(\.frame.minY) == [15, 10, 10], "QUIRK: first baselines line up from the top")
    let (_, last) = row(width: 196) { stack, _ in stack.alignment = .lastBaseline }
    check(last.map(\.frame.minY) == [5, 0, 0], "QUIRK: last baselines line up from the bottom")
}
