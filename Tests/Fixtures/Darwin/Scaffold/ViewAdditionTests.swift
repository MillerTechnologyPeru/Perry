import AppKit
import Foundation
import QuartzCore

// A view's drawing, printing, animation, corner, layout region and key view
// members, and the haptic and compression helpers views use. The values were
// read back from the system's own AppKit with the same views and calls
// (macOS 27.0.1), outside any window unless said otherwise.

private func close(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) < 1e-6 }

@available(macOS 27.0, *)
private final class FixedCornerView: NSView {
    var configuration: NSViewCornerConfiguration?
    override var cornerConfiguration: NSViewCornerConfiguration? { configuration }
}

private func checkViewDefaults() {
    let view = NSView(frame: NSRect(x: 10, y: 20, width: 100, height: 50))
    check(!view.canDrawConcurrently && view.backgroundFilters.isEmpty && NSView.defaultMenu == nil, "a plain view draws on the main thread, unfiltered, with no menu")
    check(!view.preservesContentDuringLiveResize && view.rectPreservedDuringLiveResize == .zero, "a plain view keeps nothing during live resize")
    check(view.rectForSmartMagnification(at: NSPoint(x: 5, y: 5), in: view.bounds) == .zero, "no rectangle for smart magnification")
    check(NSView.isCompatibleWithResponsiveScrolling, "a view that does not lock focus scrolls responsively")
    check(view.preparedContentRect == .zero, "nothing is prepared until asked")
    view.prepareContent(in: NSRect(x: 1, y: 2, width: 3, height: 4))
    check(view.preparedContentRect == NSRect(x: 1, y: 2, width: 3, height: 4), "the prepared rectangle is kept")
    check(!view.allowsVibrancy && view.focusRingMaskBounds == .zero, "no vibrancy and no focus ring mask")
    check(view.pressureConfiguration == nil, "no pressure configuration until set")
    let pressure = NSPressureConfiguration(pressureBehavior: .primaryDeepClick)
    view.pressureConfiguration = pressure
    check(view.pressureConfiguration === pressure && pressure.pressureBehavior == .primaryDeepClick, "the pressure configuration is kept")
    check(view.identifier == nil, "no identifier until set")
    view.identifier = NSUserInterfaceItemIdentifier("name")
    check(view.identifier?.rawValue == "name", "the identifier is kept")
    if #available(macOS 27.0, *) {
        check(view.exclusiveGestureBehavior == .inherit && !view.prefersCompactControlSizeMetrics, "gestures inherit, and controls are not compact")
    }

    // Turning about the center keeps the center where it was.
    view.frameCenterRotation = 90
    check(close(view.frame.origin.x, 85) && close(view.frame.origin.y, -5) && close(view.frameRotation, 90), "the frame turns about its center")
    check(close(view.frameCenterRotation, 90), "the center rotation is the frame's rotation")
}

private func checkViewPrinting() {
    let view = NSView(frame: NSRect(x: 0, y: 0, width: 40, height: 30))
    var range = NSRange(location: 7, length: 7)
    check(!view.knowsPageRange(&range) && view.rectForPage(1) == .zero, "a plain view does not paginate itself")
    check(close(view.heightAdjustLimit, 0.2) && close(view.widthAdjustLimit, 0.2), "pages may be adjusted by a fifth")
    var bottom: CGFloat = 0
    view.adjustPageHeightNew(&bottom, top: 0, bottom: 25, limit: 20)
    check(bottom == 25, "the page height is left as it is")
    check(view.locationOfPrintRect(NSRect(x: 0, y: 0, width: 10, height: 10)) == NSPoint(x: 0, y: -10), "outside an operation the place is below the origin")
    check(view.locationOfPrintRect(NSRect(x: 3, y: 4, width: 30, height: 70)) == NSPoint(x: 0, y: -70), "by the rectangle's height")
    check(view.pageFooter.string == "\tPage 0 of -1", "outside an operation the footer counts no pages")
    check(view.pageHeader.string.hasPrefix("Untitled\t") && view.printJobTitle == "Untitled", "a view outside a window prints untitled")
    check(!view.dataWithPDF(inside: view.bounds).isEmpty && !view.dataWithEPS(inside: view.bounds).isEmpty, "the view writes PDF and EPS")
}

private func checkViewAnimations() {
    check(NSView.defaultAnimation(forKey: "frameOrigin") is CABasicAnimation, "the frame's origin animates")
    check(NSView.defaultAnimation(forKey: "alphaValue") is CABasicAnimation, "the alpha value animates")
    check(NSView.defaultAnimation(forKey: "hidden") is CATransition, "hiding fades")
    check(NSView.defaultAnimation(forKey: NSAnimationTriggerOrderIn) is CATransition, "ordering in fades")
    check(NSView.defaultAnimation(forKey: "frame") == nil && NSView.defaultAnimation(forKey: "tag") == nil, "the whole frame and other keys do not")
    check((NSView.defaultAnimation(forKey: "boundsSize") as? CAAnimation)?.fillMode == .backwards, "the default animations fill backwards")
    let view = NSView()
    let own = CABasicAnimation()
    view.animations = ["frameOrigin": own]
    check(view.animation(forKey: "frameOrigin") as AnyObject === own, "a view's own animation comes first")
    check(view.animation(forKey: "alphaValue") is CABasicAnimation, "then the class's default")
}

private func checkViewCorners() {
    guard #available(macOS 27.0, *) else { return }
    let container = FixedCornerView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
    container.configuration = .corners(radius: .fixed(30))
    check(container.effectiveCornerRadii?.topLeft == 30 && container.effectiveCornerRadii?.bottomRight == 30, "a fixed radius is used as it is")
    let child = FixedCornerView(frame: NSRect(x: 10, y: 10, width: 50, height: 50))
    child.configuration = .corners(radius: .containerConcentric)
    container.addSubview(child)
    let radii = child.effectiveCornerRadii
    check(radii?.bottomLeft == 20, "a corner 10 points inside the container's follows its curve")
    check(radii?.topLeft == 0 && radii?.topRight == 0, "a corner far from the container's is square")
    let capsule = FixedCornerView(frame: NSRect(x: 0, y: 0, width: 100, height: 40))
    capsule.configuration = .capsule
    check(capsule.effectiveCornerRadii?.topLeft == 20, "a capsule's ends are half its height")
    capsule.configuration = .capsule(maximumRadius: 5)
    capsule.invalidateCornerConfiguration()
    check(capsule.effectiveCornerRadii?.bottomRight == 5, "up to the maximum radius")
    let plain = NSView()
    check(plain.cornerConfiguration == nil && plain.effectiveCornerRadii == nil, "a plain view has no corner configuration")
    let radius = NSViewCornerRadius.fixed(4)
    check(radius.copy() as AnyObject !== radius, "a radius copies into a new object")
}

@available(macOS 26.0, *)
private func checkLayoutRegions() {
    let view = NSView(frame: NSRect(x: 0, y: 0, width: 100, height: 50))
    check(view.rect(for: .safeArea()) == view.bounds, "the safe area of a lone view is its bounds")
    check(view.rect(for: .margins()) == NSRect(x: 20, y: 20, width: 60, height: 10), "the margins are 20 points in")
    let insets = view.edgeInsets(for: .margins())
    check(insets.top == 20 && insets.left == 20 && insets.bottom == 20 && insets.right == 20, "on every side")
    let small = NSView(frame: NSRect(x: 0, y: 0, width: 30, height: 30))
    check(small.rect(for: .margins()) == NSRect(x: 15, y: 15, width: 0, height: 0), "margins that overlap leave an empty region in the middle")
    let guide = view.layoutGuide(for: .margins(cornerAdaptation: .horizontal))
    check(view.layoutGuide(for: .margins(cornerAdaptation: .horizontal)) === guide && view.layoutGuides.contains(guide), "one guide is kept for each region")
    check(view.layoutGuide(for: .safeArea(cornerAdaptation: .vertical)) !== guide, "another region has another guide")
    check(view.layoutGuide(for: .safeArea()) === view.safeAreaLayoutGuide && view.layoutGuide(for: .margins()) === view.safeAreaLayoutGuide, "regions clear of no corners answer the safe area guide")
}

private func checkKeyViewsAndOpaqueAncestor() {
    let first = NSView(), second = NSButton()
    first.nextKeyView = second
    check(second.previousKeyView === first, "the loop runs both ways")
    check(second.previousValidKeyView == nil || second.previousValidKeyView === first, "the previous valid view is one that can be key")
    check(first.opaqueAncestor == nil, "a view outside a window has no opaque ancestor")
}

private func checkHapticsAndCompression() {
    let performer = NSHapticFeedbackManager.defaultPerformer
    check(performer === NSHapticFeedbackManager.defaultPerformer, "the application shares one performer")
    performer.perform(.alignment, performanceTime: .now)
    check(NSAlignmentFeedbackFilter.inputEventMask.rawValue == 0x11046, "the filter takes the events of a drag")
    let filter = NSAlignmentFeedbackFilter()
    check(filter.alignmentFeedbackTokenForHorizontalMovement(in: nil, previousX: 0, alignedX: 10, defaultX: 15) != nil, "5 points from the aligned place snaps")
    check(filter.alignmentFeedbackTokenForHorizontalMovement(in: nil, previousX: 0, alignedX: 10, defaultX: 16) == nil, "6 points does not")
    check(filter.alignmentFeedbackTokenForMovement(in: nil, previousPoint: .zero, alignedPoint: NSPoint(x: 3, y: 3), defaultPoint: NSPoint(x: 5, y: 5)) != nil, "near on both axes snaps")
    let both = NSUserInterfaceCompressionOptions(options: [.hideImages, .hideText])
    check(both.contains(.hideImages) && !both.contains(.reduceMetrics) && both.intersects(.hideText), "compression options hold what they were made with")
    check(both == NSUserInterfaceCompressionOptions(options: [.hideText, .hideImages]), "options with the same members are equal")
    check(both.union(.reduceMetrics).contains(.reduceMetrics) && !both.subtracting(.hideText).contains(.hideText), "options add and subtract")
    check(NSUserInterfaceCompressionOptions().isEmpty && both.copy() as AnyObject === both, "empty options are empty, and options copy as themselves")
}

func runViewAdditionTests() {
    _ = NSApplication.shared
    checkViewDefaults()
    checkViewPrinting()
    checkViewAnimations()
    checkViewCorners()
    if #available(macOS 26.0, *) { checkLayoutRegions() }
    checkKeyViewsAndOpaqueAncestor()
    checkHapticsAndCompression()
}
