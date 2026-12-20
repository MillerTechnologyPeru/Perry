import CPerryGeometry
import Glibc
import PerryObjCInterop

// UIScrollView: the content offset is the bounds' origin, so subviews
// placed in content coordinates move as it changes; the view clips to its
// bounds. Insets are adjusted for the safe area, as UIKit's automatic
// behavior does, and a scroll view resting at the top stays there when
// they change.

final class ScrollViewState: ObjectState {
    var contentSize = CGSize.zero
    var contentInset = UIEdgeInsets.zero
    /// UIScrollViewContentInsetAdjustmentBehavior: automatic 0,
    /// scrollable axes 1, never 2, always 3.
    var adjustmentBehavior = 0
    /// The adjusted insets last applied to the offset.
    var appliedAdjustedInset = UIEdgeInsets.zero
    /// Weak, as Darwin's.
    let delegate = WeakObject()
    var scrollEnabled = true
    var pagingEnabled = false
    var pagingOrigin = CGPoint.zero
    var interpageSpacing = CGSize.zero
    var bounces = true
    var bouncesZoom = true
    var alwaysBounceVertical = false
    var alwaysBounceHorizontal = false
    var directionalLockEnabled = false
    var scrollsToTop = true
    var showsVerticalIndicator = true
    var showsHorizontalIndicator = true
    var indicatorStyle = 0
    var decelerationRate: CGFloat = 0.998
    var zoomScale: CGFloat = 1
    var minimumZoomScale: CGFloat = 1
    var maximumZoomScale: CGFloat = 1
    var keyboardDismissMode = 0
    var delaysContentTouches = true
    var canCancelContentTouches = true
    /// Whether a pinch or an animated zoom is under way.
    var zooming = false
    var verticalIndicatorInsets = UIEdgeInsets.zero
    var horizontalIndicatorInsets = UIEdgeInsets.zero
    var automaticallyAdjustsScrollIndicatorInsets = true
    var panGestureRecognizer: UIGestureRecognizer?
    var refreshControl: UIView?
    var tracking = false
    var dragging = false
    var decelerating = false
    var interactionActivityTrackingBaseName: String?
    var pocketStyles: [UInt: Int] = [:]
    var hiddenPocketEdges: UInt = 0
    var pocketsEnabled = false
    var adjustsInsetWhenScrollDisabled = true
    var automaticContentOffsetAdjustmentEnabled = true
    var contentScrollsAlongXAxis: Bool?
    var contentScrollsAlongYAxis: Bool?
}

@ObjCClass("UIScrollView")
open class UIScrollView: UIView {
    static let scrollStates = StateTable<ScrollViewState>()
    var scroll: ScrollViewState { UIScrollView.scrollStates[objcObject] }

    @ObjCMethod("initWithFrame:")
    override func initialize(frame: CGRect) -> Self {
        _ = super.initialize(frame: frame)
        state.geometry.masksToBounds = true
        let pan = UIScrollViewPanGestureRecognizer.objCClass.object.allocated().unsafeCast(to: UIGestureRecognizer.self)
        scroll.panGestureRecognizer = pan
        addGestureRecognizer(pan)
        return self
    }

    @ObjCMethod("initWithCoder:")
    override func initialize(coder: NSObject) -> Self {
        _ = super.initialize(coder: coder)
        let decoded = Coder(coder: coder)
        let pan = UIScrollViewPanGestureRecognizer.objCClass.object.allocated().unsafeCast(to: UIGestureRecognizer.self)
        scroll.panGestureRecognizer = pan
        addGestureRecognizer(pan)
        scroll.contentSize = decoded.size("UIContentSize")
        scroll.contentInset = decoded.insets("UIContentInset")
        scroll.alwaysBounceVertical = decoded.bool("UIAlwaysBounceVertical")
        scroll.alwaysBounceHorizontal = decoded.bool("UIAlwaysBounceHorizontal")
        if decoded.has("UIScrollDisabled") { scroll.scrollEnabled = !decoded.bool("UIScrollDisabled") }
        scroll.pagingEnabled = decoded.bool("UIPagingEnabled")
        if decoded.has("UIShowsVerticalScrollIndicator") { scroll.showsVerticalIndicator = decoded.bool("UIShowsVerticalScrollIndicator") }
        if decoded.has("UIContentInsetAdjustmentBehavior") { scroll.adjustmentBehavior = decoded.integer("UIContentInsetAdjustmentBehavior") }
        return self
    }

    @ObjCMethod("dealloc")
    override func dealloc() {
        removeIndicators()
        UIScrollView.scrollStates.remove(objcObject)
        super.dealloc()
    }

    @ObjCMethod("contentLayoutGuide") func contentLayoutGuide() -> UILayoutGuide { scrollLayoutGuide(content: true) }
    @ObjCMethod("frameLayoutGuide") func frameLayoutGuide() -> UILayoutGuide { scrollLayoutGuide(content: false) }
    @ObjCMethod("delegate") func delegate() -> NSObject? { scroll.delegate.object.map { NSObject($0) } }
    @ObjCMethod("setDelegate:") func setDelegate(_ delegate: NSObject?) { scroll.delegate.object = delegate?.objcObject }

    @ObjCMethod("interactionActivityTrackingBaseName")
    final func interactionActivityTrackingBaseName() -> String? { scroll.interactionActivityTrackingBaseName }
    @ObjCMethod("setInteractionActivityTrackingBaseName:")
    final func setInteractionActivityTrackingBaseName(_ value: String?) { scroll.interactionActivityTrackingBaseName = value }

    /// Preferences for UIKit's scroll-edge pockets, for each UIRectEdge.
    @ObjCMethod("_pocketStyleForEdge:")
    final func pocketStyle(forEdge edge: UInt) -> Int { scroll.pocketStyles[edge] ?? 0 }
    @ObjCMethod("_setPocketStyle:forEdge:")
    final func setPocketStyle(_ style: Int, forEdge edges: UInt) {
        for edge: UInt in [1, 2, 4, 8] where edges & edge != 0 {
            scroll.pocketStyles[edge] = style
        }
    }
    @ObjCMethod("_hiddenPocketEdges")
    final func hiddenPocketEdges() -> UInt { scroll.hiddenPocketEdges }
    @ObjCMethod("_setHiddenPocketEdges:")
    final func setHiddenPocketEdges(_ edges: UInt) { scroll.hiddenPocketEdges = edges }
    @ObjCMethod("_pocketsEnabled")
    final func pocketsEnabled() -> Bool { scroll.pocketsEnabled }
    @ObjCMethod("_setPocketsEnabled:")
    final func setPocketsEnabled(_ value: Bool) { scroll.pocketsEnabled = value }

    // MARK: Content

    @ObjCMethod("contentOffset") func contentOffset() -> CGPoint { state.bounds.origin }

    /// Moves the bounds and tells the delegate, when the offset changes.
    @ObjCMethod("setContentOffset:")
    func setContentOffset(_ offset: CGPoint) {
        var bounds = state.bounds
        guard bounds.origin != offset else { return }
        bounds.origin = offset
        sendSetBounds(bounds)
        didScroll()
    }

    /// Animated, the content glides there and the delegate hears when it
    /// arrives.
    @ObjCMethod("setContentOffset:animated:")
    func setContentOffset(_ offset: CGPoint, animated: Bool) {
        guard animated else { return sendSetContentOffset(offset) }
        Touches.animateScroll(self, to: offset)
    }

    func didEndScrollingAnimation() {
        guard let delegate = delegate(), delegate.responds(to: "scrollViewDidEndScrollingAnimation:") else { return }
        delegate.sendScrollViewDidEndScrollingAnimation(self)
    }

    func didScroll() {
        // The indicators show while the user moves the content, and follow
        // it while they show.
        let scroll = scroll
        if scroll.tracking || scroll.dragging || scroll.decelerating || scroll.zooming {
            showIndicators()
        } else {
            layOutIndicators()
        }
        guard let delegate = delegate(), delegate.responds(to: "scrollViewDidScroll:") else { return }
        delegate.sendScrollViewDidScroll(self)
    }

    @ObjCMethod("contentSize") func contentSize() -> CGSize { scroll.contentSize }
    @ObjCMethod("setContentSize:") func setContentSize(_ size: CGSize) {
        scroll.contentSize = size
        layOutIndicators()
    }

    @ObjCMethod("contentInset") func contentInset() -> UIEdgeInsets { scroll.contentInset }

    @ObjCMethod("setContentInset:")
    func setContentInset(_ inset: UIEdgeInsets) {
        scroll.contentInset = inset
        applyAdjustedInset()
    }

    @ObjCMethod("contentInsetAdjustmentBehavior") func contentInsetAdjustmentBehavior() -> Int { scroll.adjustmentBehavior }

    @ObjCMethod("setContentInsetAdjustmentBehavior:")
    func setContentInsetAdjustmentBehavior(_ behavior: Int) {
        scroll.adjustmentBehavior = behavior
        applyAdjustedInset()
    }

    @ObjCMethod("_isAutomaticContentOffsetAdjustmentEnabled")
    final func isAutomaticContentOffsetAdjustmentEnabled() -> Bool { scroll.automaticContentOffsetAdjustmentEnabled }

    @ObjCMethod("_setAutomaticContentOffsetAdjustmentEnabled:")
    final func setAutomaticContentOffsetAdjustmentEnabled(_ enabled: Bool) {
        scroll.automaticContentOffsetAdjustmentEnabled = enabled
    }

    @ObjCMethod("_adjustsContentInsetWhenScrollDisabled")
    final func adjustsContentInsetWhenScrollDisabled() -> Bool { scroll.adjustsInsetWhenScrollDisabled }
    @ObjCMethod("_setAdjustsContentInsetWhenScrollDisabled:")
    final func setAdjustsContentInsetWhenScrollDisabled(_ value: Bool) {
        scroll.adjustsInsetWhenScrollDisabled = value
        applyAdjustedInset()
    }
    @ObjCMethod("_contentScrollsAlongXAxis")
    final func contentScrollsAlongXAxis() -> Bool {
        scroll.contentScrollsAlongXAxis ?? (scroll.contentSize.width > state.bounds.width || scroll.alwaysBounceHorizontal)
    }
    @ObjCMethod("_setContentScrollsAlongXAxis:")
    final func setContentScrollsAlongXAxis(_ value: Bool) {
        scroll.contentScrollsAlongXAxis = value
        applyAdjustedInset()
    }
    @ObjCMethod("_contentScrollsAlongYAxis")
    final func contentScrollsAlongYAxis() -> Bool {
        scroll.contentScrollsAlongYAxis ?? (scroll.contentSize.height > state.bounds.height || scroll.alwaysBounceVertical)
    }
    @ObjCMethod("_setContentScrollsAlongYAxis:")
    final func setContentScrollsAlongYAxis(_ value: Bool) {
        scroll.contentScrollsAlongYAxis = value
        applyAdjustedInset()
    }

    /// The content inset plus the safe area on the edges the behavior
    /// adjusts.
    @ObjCMethod("adjustedContentInset")
    func adjustedContentInset() -> UIEdgeInsets {
        let inset = scroll.contentInset
        let safe = adjustingSafeArea
        return UIEdgeInsets(top: inset.top + safe.top, left: inset.left + safe.left,
                            bottom: inset.bottom + safe.bottom, right: inset.right + safe.right)
    }

    /// The part of the safe area the content insets take in: the content
    /// does not see it as unsafe again.
    var adjustingSafeArea: UIEdgeInsets {
        let scroll = scroll
        guard scroll.adjustmentBehavior != 2, scroll.scrollEnabled || scroll.adjustsInsetWhenScrollDisabled else { return .zero }
        let safe = safeAreaInsets()
        if scroll.adjustmentBehavior == 3 { return safe }
        let vertical = scroll.contentScrollsAlongYAxis ?? (scroll.adjustmentBehavior == 0 || contentScrollsAlongYAxis())
        let horizontal = contentScrollsAlongXAxis()
        return UIEdgeInsets(top: vertical ? safe.top : 0, left: horizontal ? safe.left : 0,
                            bottom: vertical ? safe.bottom : 0, right: horizontal ? safe.right : 0)
    }

    /// Keeps a scroll view resting at the top or left edge there when the
    /// adjusted insets change.
    func applyAdjustedInset() {
        let old = scroll.appliedAdjustedInset, new = adjustedContentInset()
        guard old != new else { return }
        scroll.appliedAdjustedInset = new
        if scroll.automaticContentOffsetAdjustmentEnabled {
            var offset = state.bounds.origin
            if offset.y == -old.top { offset.y = -new.top }
            if offset.x == -old.left { offset.x = -new.left }
            sendSetContentOffset(offset)
        }
        if let delegate = delegate(), delegate.responds(to: "scrollViewDidChangeAdjustedContentInset:") {
            delegate.sendScrollViewDidChangeAdjustedContentInset(self)
        }
    }

    @ObjCMethod("adjustedContentInsetDidChange") func adjustedContentInsetDidChange() {}

    @ObjCMethod("safeAreaInsetsDidChange")
    override func safeAreaInsetsDidChange() { applyAdjustedInset() }

    /// The least scrolling that shows `rect`, within the content.
    @ObjCMethod("scrollRectToVisible:animated:")
    func scrollRectToVisible(_ rect: CGRect, animated: Bool) {
        let bounds = state.bounds, inset = adjustedContentInset(), size = scroll.contentSize
        /// One axis: the offset that brings start...end into the visible
        /// part, its start first when it does not fit, within the content.
        func axis(_ offset: CGFloat, _ start: CGFloat, _ end: CGFloat, _ length: CGFloat, _ before: CGFloat, _ after: CGFloat,
                  _ content: CGFloat) -> CGFloat {
            var target = offset
            if start < offset + before {
                target = start - before
            } else if end > offset + length - after {
                target = min(end - length + after, start - before)
            }
            // Adding zero turns a negative zero into zero.
            return min(max(target, -before), max(-before, content + after - length)) + 0
        }
        let x = axis(bounds.minX, rect.minX, rect.maxX, bounds.width, inset.left, inset.right, size.width)
        let y = axis(bounds.minY, rect.minY, rect.maxY, bounds.height, inset.top, inset.bottom, size.height)
        setContentOffset(CGPoint(x: x, y: y), animated: animated)
    }

    @ObjCMethod("flashScrollIndicators") func flashScrollIndicators() { showIndicators(fadeAfter: 1) }

    // MARK: Layout

    @ObjCMethod("layoutSubviews")
    override func layoutSubviews() {
        applyAdjustedInset()
        layOutIndicators()
    }

    // MARK: Properties

    @ObjCMethod("isScrollEnabled") func isScrollEnabled() -> Bool { scroll.scrollEnabled }
    @ObjCMethod("setScrollEnabled:")
    func setScrollEnabled(_ enabled: Bool) {
        scroll.scrollEnabled = enabled
        if !scroll.adjustsInsetWhenScrollDisabled { applyAdjustedInset() }
    }
    @ObjCMethod("_pagingOrigin") final func pagingOrigin() -> CGPoint { scroll.pagingOrigin }
    @ObjCMethod("_setPagingOrigin:") final func setPagingOrigin(_ origin: CGPoint) { scroll.pagingOrigin = origin }

    @ObjCMethod("_interpageSpacing") final func interpageSpacing() -> CGSize { scroll.interpageSpacing }
    @ObjCMethod("_setInterpageSpacing:") final func setInterpageSpacing(_ spacing: CGSize) { scroll.interpageSpacing = spacing }

    @ObjCMethod("isPagingEnabled") func isPagingEnabled() -> Bool { scroll.pagingEnabled }
    @ObjCMethod("setPagingEnabled:") func setPagingEnabled(_ enabled: Bool) { scroll.pagingEnabled = enabled }
    @ObjCMethod("bounces") func bounces() -> Bool { scroll.bounces }
    @ObjCMethod("setBounces:") func setBounces(_ bounces: Bool) { scroll.bounces = bounces }
    @ObjCMethod("bouncesZoom") func bouncesZoom() -> Bool { scroll.bouncesZoom }
    @ObjCMethod("setBouncesZoom:") func setBouncesZoom(_ bounces: Bool) { scroll.bouncesZoom = bounces }
    @ObjCMethod("alwaysBounceVertical") func alwaysBounceVertical() -> Bool { scroll.alwaysBounceVertical }
    @ObjCMethod("setAlwaysBounceVertical:") func setAlwaysBounceVertical(_ bounces: Bool) { scroll.alwaysBounceVertical = bounces }
    @ObjCMethod("alwaysBounceHorizontal") func alwaysBounceHorizontal() -> Bool { scroll.alwaysBounceHorizontal }
    @ObjCMethod("setAlwaysBounceHorizontal:") func setAlwaysBounceHorizontal(_ bounces: Bool) { scroll.alwaysBounceHorizontal = bounces }
    @ObjCMethod("isDirectionalLockEnabled") func isDirectionalLockEnabled() -> Bool { scroll.directionalLockEnabled }
    @ObjCMethod("setDirectionalLockEnabled:") func setDirectionalLockEnabled(_ enabled: Bool) { scroll.directionalLockEnabled = enabled }
    @ObjCMethod("scrollsToTop") func scrollsToTop() -> Bool { scroll.scrollsToTop }
    @ObjCMethod("setScrollsToTop:") func setScrollsToTop(_ scrolls: Bool) { scroll.scrollsToTop = scrolls }
    @ObjCMethod("showsVerticalScrollIndicator") func showsVerticalScrollIndicator() -> Bool { scroll.showsVerticalIndicator }
    @ObjCMethod("setShowsVerticalScrollIndicator:") func setShowsVerticalScrollIndicator(_ shows: Bool) { scroll.showsVerticalIndicator = shows }
    @ObjCMethod("showsHorizontalScrollIndicator") func showsHorizontalScrollIndicator() -> Bool { scroll.showsHorizontalIndicator }
    @ObjCMethod("setShowsHorizontalScrollIndicator:") func setShowsHorizontalScrollIndicator(_ shows: Bool) {
        scroll.showsHorizontalIndicator = shows
    }
    @ObjCMethod("indicatorStyle") func indicatorStyle() -> Int { scroll.indicatorStyle }
    @ObjCMethod("setIndicatorStyle:") func setIndicatorStyle(_ style: Int) { scroll.indicatorStyle = style }
    @ObjCMethod("decelerationRate") func decelerationRate() -> CGFloat { scroll.decelerationRate }
    @ObjCMethod("setDecelerationRate:") func setDecelerationRate(_ rate: CGFloat) { scroll.decelerationRate = rate }
    @ObjCMethod("zoomScale") func zoomScale() -> CGFloat { scroll.zoomScale }
    /// Scales the zooming view, about the middle of what shows.
    @ObjCMethod("setZoomScale:") func setZoomScale(_ scale: CGFloat) {
        let bounds = state.bounds
        applyZoom(clampedZoom(scale), keeping: CGPoint(x: bounds.width / 2, y: bounds.height / 2))
    }
    @ObjCMethod("setZoomScale:animated:") func setZoomScale(_ scale: CGFloat, animated: Bool) {
        guard animated else { return setZoomScale(scale) }
        let bounds = state.bounds
        animateZoom(to: clampedZoom(scale), keeping: CGPoint(x: bounds.width / 2, y: bounds.height / 2))
    }
    @ObjCMethod("minimumZoomScale") func minimumZoomScale() -> CGFloat { scroll.minimumZoomScale }
    @ObjCMethod("setMinimumZoomScale:") func setMinimumZoomScale(_ scale: CGFloat) { scroll.minimumZoomScale = scale }
    @ObjCMethod("maximumZoomScale") func maximumZoomScale() -> CGFloat { scroll.maximumZoomScale }
    @ObjCMethod("setMaximumZoomScale:") func setMaximumZoomScale(_ scale: CGFloat) { scroll.maximumZoomScale = scale }
    @ObjCMethod("isZooming") func isZooming() -> Bool { scroll.zooming }
    @ObjCMethod("isZoomBouncing") func isZoomBouncing() -> Bool { false }
    @ObjCMethod("keyboardDismissMode") func keyboardDismissMode() -> Int { scroll.keyboardDismissMode }
    @ObjCMethod("setKeyboardDismissMode:") func setKeyboardDismissMode(_ mode: Int) { scroll.keyboardDismissMode = mode }
    @ObjCMethod("delaysContentTouches") func delaysContentTouches() -> Bool { scroll.delaysContentTouches }
    @ObjCMethod("setDelaysContentTouches:") func setDelaysContentTouches(_ delays: Bool) { scroll.delaysContentTouches = delays }
    @ObjCMethod("canCancelContentTouches") func canCancelContentTouches() -> Bool { scroll.canCancelContentTouches }
    @ObjCMethod("setCanCancelContentTouches:") func setCanCancelContentTouches(_ cancels: Bool) { scroll.canCancelContentTouches = cancels }
    @ObjCMethod("verticalScrollIndicatorInsets") func verticalScrollIndicatorInsets() -> UIEdgeInsets { scroll.verticalIndicatorInsets }
    @ObjCMethod("setVerticalScrollIndicatorInsets:") func setVerticalScrollIndicatorInsets(_ insets: UIEdgeInsets) {
        scroll.verticalIndicatorInsets = insets
    }
    @ObjCMethod("horizontalScrollIndicatorInsets") func horizontalScrollIndicatorInsets() -> UIEdgeInsets { scroll.horizontalIndicatorInsets }
    @ObjCMethod("setHorizontalScrollIndicatorInsets:") func setHorizontalScrollIndicatorInsets(_ insets: UIEdgeInsets) {
        scroll.horizontalIndicatorInsets = insets
    }
    @ObjCMethod("scrollIndicatorInsets") func scrollIndicatorInsets() -> UIEdgeInsets { scroll.verticalIndicatorInsets }
    @ObjCMethod("setScrollIndicatorInsets:") func setScrollIndicatorInsets(_ insets: UIEdgeInsets) {
        scroll.verticalIndicatorInsets = insets
        scroll.horizontalIndicatorInsets = insets
    }
    @ObjCMethod("automaticallyAdjustsScrollIndicatorInsets") func automaticallyAdjustsScrollIndicatorInsets() -> Bool {
        scroll.automaticallyAdjustsScrollIndicatorInsets
    }
    @ObjCMethod("setAutomaticallyAdjustsScrollIndicatorInsets:") func setAutomaticallyAdjustsScrollIndicatorInsets(_ adjusts: Bool) {
        scroll.automaticallyAdjustsScrollIndicatorInsets = adjusts
    }
    @ObjCMethod("panGestureRecognizer") func panGestureRecognizer() -> UIGestureRecognizer? { scroll.panGestureRecognizer }
    @ObjCMethod("pinchGestureRecognizer") func pinchGestureRecognizer() -> UIGestureRecognizer? { nil }
    @ObjCMethod("refreshControl") func refreshControl() -> UIView? { scroll.refreshControl }
    @ObjCMethod("setRefreshControl:") func setRefreshControl(_ control: UIView?) { scroll.refreshControl = control }
    @ObjCMethod("isTracking") func isTracking() -> Bool { scroll.tracking }
    @ObjCMethod("isDragging") func isDragging() -> Bool { scroll.dragging }
    @ObjCMethod("isDecelerating") func isDecelerating() -> Bool { scroll.decelerating }
    @ObjCMethod("isScrollAnimating")
    final func isScrollAnimating() -> Bool { Touches.isScrollAnimating(self) }
    @ObjCMethod("_effectiveHorizontalVelocity")
    final func effectiveHorizontalVelocity() -> CGFloat { Touches.effectiveScrollVelocity(self).x }
    @ObjCMethod("_effectiveVerticalVelocity")
    final func effectiveVerticalVelocity() -> CGFloat { Touches.effectiveScrollVelocity(self).y }
}

/// UIScrollView's messages, and its delegate's.
extension NSObject {
    @ObjCMethod("setBounds:") func sendSetBounds(_ bounds: CGRect)
    @ObjCMethod("setContentOffset:") func sendSetContentOffset(_ offset: CGPoint)
    @ObjCMethod("scrollViewDidScroll:") func sendScrollViewDidScroll(_ scrollView: UIScrollView)
    @ObjCMethod("scrollViewDidEndScrollingAnimation:") func sendScrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView)
    @ObjCMethod("scrollViewDidChangeAdjustedContentInset:") func sendScrollViewDidChangeAdjustedContentInset(_ scrollView: UIScrollView)
}

// MARK: - Gesture recognizers

final class GestureRecognizerState: ObjectState {
    /// The view the recognizer is attached to; not retained.
    var view: UnsafeMutableRawPointer?
    /// Weak, as Darwin's.
    let delegate = WeakObject()
    var targets: [(target: UnsafeMutableRawPointer, action: UnsafeRawPointer)] = []
    /// UIGestureRecognizerState: possible 0.
    var state = 0
    var enabled = true
    var cancelsTouchesInView = true
    var delaysTouchesBegan = false
    var delaysTouchesEnded = true
    var name: String?
    var allowedTouchTypes: NSObject?
    var allowedPressTypes: NSObject?
    var requiresExclusiveTouchType = true
    /// A swipe recognizer's direction (right 1, left 2, up 4, down 8, or several), and where and when its touch began.
    var swipeDirection: UInt = 1
    var swipeStart: (point: CGPoint, time: Double)?
    /// A tap recognizer's taps and fingers needed, and the taps counted so far with when the last one lifted.
    var tapsRequired: UInt = 1
    var touchesRequired: UInt = 1
    var taps: (count: UInt, time: Double) = (0, 0)
}

/// The recognizer's targets and its view; touches drive recognizers in the
/// live view.
@ObjCClass("UIGestureRecognizer")
open class UIGestureRecognizer: NSObject {
    static let states = StateTable<GestureRecognizerState>()
    var state: GestureRecognizerState { UIGestureRecognizer.states[objcObject] }

    @ObjCMethod("dealloc")
    func dealloc() {
        UIGestureRecognizer.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: UIGestureRecognizer.objCClass.pointer)
    }

    @ObjCMethod("initWithTarget:action:")
    func initialize(target: NSObject?, action: ObjCSelector?) -> Self {
        if let target, let action { state.targets.append((target.objcObject, action.pointer)) }
        return self
    }

    @ObjCMethod("addTarget:action:")
    func addTarget(_ target: NSObject?, action: ObjCSelector?) {
        // A nil target or action adds nothing, as on iOS.
        if let target, let action { state.targets.append((target.objcObject, action.pointer)) }
    }

    @ObjCMethod("removeTarget:action:")
    func removeTarget(_ target: NSObject?, action: ObjCSelector?) {
        state.targets.removeAll { (target == nil || $0.target == target!.objcObject) && (action == nil || $0.action == action!.pointer) }
    }

    @ObjCMethod("view") func view() -> UIView? { state.view.map(UIView.wrap) }
    @ObjCMethod("delegate") func delegate() -> NSObject? { state.delegate.object.map { NSObject($0) } }
    @ObjCMethod("setDelegate:") func setDelegate(_ delegate: NSObject?) { state.delegate.object = delegate?.objcObject }
    @ObjCMethod("state") func recognizerState() -> Int { state.state }
    @ObjCMethod("isEnabled") func isEnabled() -> Bool { state.enabled }
    @ObjCMethod("setEnabled:") func setEnabled(_ enabled: Bool) { state.enabled = enabled }
    @ObjCMethod("cancelsTouchesInView") func cancelsTouchesInView() -> Bool { state.cancelsTouchesInView }
    @ObjCMethod("setCancelsTouchesInView:") func setCancelsTouchesInView(_ cancels: Bool) { state.cancelsTouchesInView = cancels }
    @ObjCMethod("delaysTouchesBegan") func delaysTouchesBegan() -> Bool { state.delaysTouchesBegan }
    @ObjCMethod("setDelaysTouchesBegan:") func setDelaysTouchesBegan(_ delays: Bool) { state.delaysTouchesBegan = delays }
    @ObjCMethod("delaysTouchesEnded") func delaysTouchesEnded() -> Bool { state.delaysTouchesEnded }
    @ObjCMethod("setDelaysTouchesEnded:") func setDelaysTouchesEnded(_ delays: Bool) { state.delaysTouchesEnded = delays }
    @ObjCMethod("name") func name() -> String? { state.name }
    @ObjCMethod("setName:") func setName(_ name: String?) { state.name = name }
    @ObjCMethod("numberOfTouches") func numberOfTouches() -> UInt { Touches.current == nil ? 0 : 1 }
    @ObjCMethod("requireGestureRecognizerToFail:") func requireToFail(_ other: UIGestureRecognizer?) {}

    /// Where the touch is, in `view` (the window if nil).
    @ObjCMethod("locationInView:")
    func location(in view: UIView?) -> CGPoint { Touches.current?.location(in: view) ?? .zero }

    @ObjCMethod("allowedTouchTypes") func allowedTouchTypes() -> NSObject? { state.allowedTouchTypes }
    @ObjCMethod("setAllowedTouchTypes:") func setAllowedTouchTypes(_ types: NSObject?) { state.allowedTouchTypes = types }
    @ObjCMethod("allowedPressTypes") func allowedPressTypes() -> NSObject? { state.allowedPressTypes }
    @ObjCMethod("setAllowedPressTypes:") func setAllowedPressTypes(_ types: NSObject?) { state.allowedPressTypes = types }
    @ObjCMethod("requiresExclusiveTouchType") func requiresExclusiveTouchType() -> Bool { state.requiresExclusiveTouchType }
    @ObjCMethod("setRequiresExclusiveTouchType:")
    func setRequiresExclusiveTouchType(_ requires: Bool) { state.requiresExclusiveTouchType = requires }

    // MARK: UIGestureRecognizerSubclass

    /// Subclasses set the state as they recognize; the targets hear of each
    /// state from began to ended (recognized) or cancelled.
    @ObjCMethod("setState:")
    func setRecognizerState(_ newState: Int) {
        if getenv("PERRY_UIKIT_TOUCH_TRACE") != nil {
            let actions = state.targets.map { ObjCSelector($0.action).name }
            let line = "perry: UIKit: touch: recognizer \(objcObject) state \(state.state) -> \(newState), actions \(actions)\n"
            line.withCString { _ = write(2, $0, strlen($0)) }
        }
        let old = state.state
        let begins = old == 0 && (newState == 1 || newState == 3)
        // Beginning, or recognizing at once, takes the delegate's consent, or
        // the view's. Without it the recognizer fails.
        guard !begins || shouldBegin() else {
            state.state = 5
            return
        }
        if begins { UIPanGestureRecognizer.begins(self) }
        state.state = newState
        // It also prevents the touch's others.
        if begins { Touches.recognizerBegan(self) }
        guard (1...4).contains(newState) else { return }
        typealias Send = @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer?, UnsafeMutableRawPointer?) -> Void
        for (target, action) in state.targets {
            unsafeBitCast(ObjCRuntime.msgSend, to: Send.self)(target, action, objcObject)
        }
    }

    /// The delegate's answer, or the view's if the delegate has none.
    private func shouldBegin() -> Bool {
        if let delegate = delegate(), delegate.responds(to: "gestureRecognizerShouldBegin:") {
            return delegate.sendGestureRecognizerShouldBegin(self)
        }
        return view()?.sendGestureRecognizerShouldBegin(self) ?? true
    }

    /// Whether its delegate, if it has a say, lets it hear of `touch`.
    func receives(_ touch: UITouch) -> Bool {
        guard let delegate = delegate(), delegate.responds(to: "gestureRecognizer:shouldReceiveTouch:") else { return true }
        return delegate.sendGestureRecognizer(self, shouldReceive: touch)
    }

    @ObjCMethod("reset") func reset() {}
    @ObjCMethod("ignoreTouch:forEvent:") func ignoreTouch(_ touch: NSObject?, for event: NSObject?) {}
    @ObjCMethod("ignorePress:forEvent:") func ignorePress(_ press: NSObject?, for event: NSObject?) {}
    @ObjCMethod("shouldReceiveEvent:") func shouldReceiveEvent(_ event: NSObject?) -> Bool { state.enabled }
    @ObjCMethod("canPreventGestureRecognizer:") func canPrevent(_ other: NSObject?) -> Bool { true }
    @ObjCMethod("canBePreventedByGestureRecognizer:") func canBePrevented(by other: NSObject?) -> Bool { true }
    @ObjCMethod("shouldRequireFailureOfGestureRecognizer:") func shouldRequireFailure(of other: NSObject?) -> Bool { false }
    @ObjCMethod("shouldBeRequiredToFailByGestureRecognizer:")
    func shouldBeRequiredToFail(by other: NSObject?) -> Bool { false }
    @ObjCMethod("touchesBegan:withEvent:") func touchesBegan(_ touches: NSObject?, with event: NSObject?) {}
    @ObjCMethod("touchesMoved:withEvent:") func touchesMoved(_ touches: NSObject?, with event: NSObject?) {}
    @ObjCMethod("touchesEnded:withEvent:") func touchesEnded(_ touches: NSObject?, with event: NSObject?) {}
    @ObjCMethod("touchesCancelled:withEvent:") func touchesCancelled(_ touches: NSObject?, with event: NSObject?) {}
    @ObjCMethod("pressesBegan:withEvent:") func pressesBegan(_ presses: NSObject?, with event: NSObject?) {}
    @ObjCMethod("pressesChanged:withEvent:") func pressesChanged(_ presses: NSObject?, with event: NSObject?) {}
    @ObjCMethod("pressesEnded:withEvent:") func pressesEnded(_ presses: NSObject?, with event: NSObject?) {}
    @ObjCMethod("pressesCancelled:withEvent:") func pressesCancelled(_ presses: NSObject?, with event: NSObject?) {}
}

final class PanState {
    /// Where translation is measured from, in the window.
    var origin = CGPoint.zero
    /// Recent touch locations, for velocity.
    var samples: [(point: CGPoint, time: Double)] = []
}

/// A pan: begins once the touch has moved ten points, if its delegate
/// agrees, then changes with each move and ends as the touch lifts.
/// Translation and velocity are the touch's, which views here don't rotate
/// or scale.
@ObjCClass("UIPanGestureRecognizer")
open class UIPanGestureRecognizer: UIGestureRecognizer {
    nonisolated(unsafe) static var pans: [UnsafeMutableRawPointer: PanState] = [:]
    var pan: PanState {
        if let pan = UIPanGestureRecognizer.pans[objcObject] { return pan }
        let pan = PanState()
        UIPanGestureRecognizer.pans[objcObject] = pan
        return pan
    }

    /// A pan its delegate agreed to: translation counts from here on, and
    /// the delegate was asked with the one from where the touch began.
    static func begins(_ recognizer: UIGestureRecognizer) {
        guard let pan = pans[recognizer.objcObject], let point = Touches.current?.location(in: nil) else { return }
        pan.origin = point
    }

    /// Points the touch moves before the pan begins.
    static var hysteresis: CGFloat { 10 }

    @ObjCMethod("dealloc")
    override func dealloc() {
        UIPanGestureRecognizer.pans[objcObject] = nil
        super.dealloc()
    }

    private var location: CGPoint? { Touches.current?.location(in: nil) }

    private func sample() {
        guard let point = location else { return }
        let now = Clock.now
        pan.samples.append((point, now))
        // The last tenth of a second, and at least the last two.
        while pan.samples.count > 2, let first = pan.samples.first, now - first.time > 0.1 { pan.samples.removeFirst() }
    }

    @ObjCMethod("touchesBegan:withEvent:")
    override func touchesBegan(_ touches: NSObject?, with event: NSObject?) {
        guard let point = location else { return }
        pan.origin = point
        pan.samples = [(point, Clock.now)]
    }

    @ObjCMethod("touchesMoved:withEvent:")
    override func touchesMoved(_ touches: NSObject?, with event: NSObject?) {
        guard let point = location else { return }
        sample()
        switch state.state {
        case 0:
            let start = pan.origin
            guard hypot(point.x - start.x, point.y - start.y) >= UIPanGestureRecognizer.hysteresis else { return }
            sendSetState(1)
        case 1, 2:
            sendSetState(2)
        default:
            break
        }
    }

    @ObjCMethod("touchesEnded:withEvent:")
    override func touchesEnded(_ touches: NSObject?, with event: NSObject?) {
        sample()
        switch state.state {
        case 1, 2: sendSetState(3)
        case 0: sendSetState(5)
        default: break
        }
    }

    @ObjCMethod("touchesCancelled:withEvent:")
    override func touchesCancelled(_ touches: NSObject?, with event: NSObject?) {
        if state.state == 1 || state.state == 2 { sendSetState(4) } else if state.state == 0 { sendSetState(5) }
    }

    @ObjCMethod("translationInView:")
    func translation(in view: UIView?) -> CGPoint {
        guard let point = location else { return .zero }
        return CGPoint(x: point.x - pan.origin.x, y: point.y - pan.origin.y)
    }

    @ObjCMethod("setTranslation:inView:")
    func setTranslation(_ translation: CGPoint, in view: UIView?) {
        guard let point = location else { return }
        pan.origin = CGPoint(x: point.x - translation.x, y: point.y - translation.y)
    }

    /// Points per second, over the last tenth of a second (or the last two
    /// moves, if slower).
    @ObjCMethod("velocityInView:")
    func velocity(in view: UIView?) -> CGPoint {
        guard let first = pan.samples.first, let last = pan.samples.last, last.time > first.time else { return .zero }
        let elapsed = CGFloat(last.time - first.time)
        return CGPoint(x: (last.point.x - first.point.x) / elapsed, y: (last.point.y - first.point.y) / elapsed)
    }

    @ObjCMethod("minimumNumberOfTouches") func minimumNumberOfTouches() -> UInt { 1 }
    @ObjCMethod("setMinimumNumberOfTouches:") func setMinimumNumberOfTouches(_ count: UInt) {}
    @ObjCMethod("maximumNumberOfTouches") func maximumNumberOfTouches() -> UInt { UInt.max }
    @ObjCMethod("setMaximumNumberOfTouches:") func setMaximumNumberOfTouches(_ count: UInt) {}
}

@ObjCClass("UIScrollViewPanGestureRecognizer")
open class UIScrollViewPanGestureRecognizer: UIPanGestureRecognizer {}

/// A pointer hovering over the view, which has no pointer here: it never
/// begins.
@ObjCClass("UIHoverGestureRecognizer")
open class UIHoverGestureRecognizer: UIGestureRecognizer {}

/// A tap: recognized when the touch lifts, unless it moved ten points.
/// One that needs several taps counts those that follow each other closely
/// and fails for each touch before the last; one that needs several fingers
/// fails, as there is one pointer here.
@ObjCClass("UITapGestureRecognizer")
open class UITapGestureRecognizer: UIGestureRecognizer {
    @ObjCMethod("touchesBegan:withEvent:")
    override func touchesBegan(_ touches: NSObject?, with event: NSObject?) {
        tapStart = Touches.current?.location(in: nil)
    }

    @ObjCMethod("touchesMoved:withEvent:")
    override func touchesMoved(_ touches: NSObject?, with event: NSObject?) {
        guard let start = tapStart, let point = Touches.current?.location(in: nil) else { return }
        if hypot(point.x - start.x, point.y - start.y) >= 10 { state.state = 5 }
    }

    @ObjCMethod("touchesEnded:withEvent:")
    override func touchesEnded(_ touches: NSObject?, with event: NSObject?) {
        guard state.state == 0 else { return }
        guard state.touchesRequired <= 1 else { return state.state = 5 }
        let now = Clock.now
        let count = now - state.taps.time <= 0.4 ? state.taps.count + 1 : 1
        guard count >= state.tapsRequired else {
            state.taps = (count, now)
            return state.state = 5
        }
        state.taps = (0, 0)
        sendSetState(3)
    }

    /// Where the touch began, by recognizer object.
    var tapStart: CGPoint? {
        get { UITapGestureRecognizer.starts[objcObject] }
        set { UITapGestureRecognizer.starts[objcObject] = newValue }
    }
    nonisolated(unsafe) static var starts: [UnsafeMutableRawPointer: CGPoint] = [:]

    @ObjCMethod("numberOfTapsRequired") func numberOfTapsRequired() -> UInt { state.tapsRequired }
    @ObjCMethod("setNumberOfTapsRequired:") func setNumberOfTapsRequired(_ count: UInt) { state.tapsRequired = max(count, 1) }
    @ObjCMethod("numberOfTouchesRequired") func numberOfTouchesRequired() -> UInt { state.touchesRequired }
    @ObjCMethod("setNumberOfTouchesRequired:") func setNumberOfTouchesRequired(_ count: UInt) { state.touchesRequired = max(count, 1) }
}

@ObjCClass("UILongPressGestureRecognizer")
open class UILongPressGestureRecognizer: UIGestureRecognizer {
    @ObjCMethod("minimumPressDuration") func minimumPressDuration() -> Double { 0.5 }
    @ObjCMethod("setMinimumPressDuration:") func setMinimumPressDuration(_ duration: Double) {}
    // Kept as asked: a long press is one touch held, however it is set up.
    @ObjCMethod("setNumberOfTapsRequired:") func setNumberOfTapsRequired(_ taps: UInt) {}
    @ObjCMethod("allowableMovement") func allowableMovement() -> CGFloat { 10 }
    @ObjCMethod("setAllowableMovement:") func setAllowableMovement(_ movement: CGFloat) {}
}

/// A swipe: recognized once the touch has gone forty points, mostly along one of the recognizer's directions and
/// within half a second of touching; one that goes another way, or too slowly, fails.
@ObjCClass("UISwipeGestureRecognizer")
open class UISwipeGestureRecognizer: UIGestureRecognizer {
    @ObjCMethod("direction") func direction() -> UInt { state.swipeDirection }
    @ObjCMethod("setDirection:") func setDirection(_ direction: UInt) { state.swipeDirection = direction }
    @ObjCMethod("numberOfTouchesRequired") func numberOfTouchesRequired() -> UInt { 1 }
    @ObjCMethod("setNumberOfTouchesRequired:") func setNumberOfTouchesRequired(_ count: UInt) {}

    @ObjCMethod("touchesBegan:withEvent:")
    override func touchesBegan(_ touches: NSObject?, with event: NSObject?) {
        state.swipeStart = Touches.current.map { ($0.location(in: nil), Clock.now) }
    }

    @ObjCMethod("touchesMoved:withEvent:")
    override func touchesMoved(_ touches: NSObject?, with event: NSObject?) {
        guard state.state == 0, let start = state.swipeStart, let point = Touches.current?.location(in: nil) else { return }
        let dx = point.x - start.point.x, dy = point.y - start.point.y
        guard max(abs(dx), abs(dy)) >= 40 else { return }
        let way: UInt = abs(dx) >= abs(dy) ? (dx > 0 ? 1 : 2) : (dy < 0 ? 4 : 8)
        if state.swipeDirection & way != 0, Clock.now - start.time <= 0.5 {
            sendSetState(3)
        } else {
            state.state = 5
        }
    }

    @ObjCMethod("touchesEnded:withEvent:")
    override func touchesEnded(_ touches: NSObject?, with event: NSObject?) { state.swipeStart = nil }
}

@ObjCClass("UIPinchGestureRecognizer")
open class UIPinchGestureRecognizer: UIGestureRecognizer {
    @ObjCMethod("scale") func scale() -> CGFloat { 1 }
    @ObjCMethod("setScale:") func setScale(_ scale: CGFloat) {}
}

// MARK: - A rotation gesture

/// Two fingers turning: there is one pointer here, so it never begins.
@ObjCClass("UIRotationGestureRecognizer")
open class UIRotationGestureRecognizer: UIGestureRecognizer {
    @ObjCMethod("rotation") func rotation() -> CGFloat { 0 }
    @ObjCMethod("setRotation:") func setRotation(_ rotation: CGFloat) {}
    @ObjCMethod("velocity") func velocity() -> CGFloat { 0 }
}

@ObjCCategory("UIPanGestureRecognizerScrollTypes")
extension UIPanGestureRecognizer {
    @ObjCMethod("allowedScrollTypesMask") func allowedScrollTypesMask() -> Int { 0 }
    @ObjCMethod("setAllowedScrollTypesMask:") func setAllowedScrollTypesMask(_ mask: Int) {}
}
