//
//  AppKitHosting.swift
//  OpenSwiftUI
//
//  Status: Perry's implementation
//
//  SwiftUI in a Mac app's AppKit views: NSHostingView, NSHostingController
//  and NSHostingSizingOptions. Perry's SwiftUI for x86_64 is built for Mac
//  Catalyst, so a hosting view lays its content out and draws it in
//  SwiftUI's UIKit hosting view, in a UIKit window of its own that UIKit
//  never shows, and shows that window's layer behind its subviews. The
//  hosting view sizes the window to its bounds and lays it out when either
//  changes, gives the content's ideal size as its intrinsic and fitting
//  size, and sends its mouse to the window as a touch. Its NSView
//  ancestors are AppKit's own (AppKitViews.h), so apps subclass it as they
//  do on a Mac.

#if targetEnvironment(macCatalyst)
public import AppKitViews_Perry
public import Foundation
public import OpenSwiftUICore
public import UIKit
import Darwin

// MARK: - NSHostingSizingOptions

/// Options for how hosting views and controllers reflect their
/// content's size into Auto Layout constraints.
public struct NSHostingSizingOptions: OptionSet, Sendable {
    /// The raw value.
    public let rawValue: Int

    /// Creates a new options from a raw value.
    public init(rawValue: Int) { self.rawValue = rawValue }

    /// The content's minimum size: the size that fits a proposal of zero.
    public static let minSize: NSHostingSizingOptions = .init(rawValue: 1 << 0)

    /// The content's ideal size, which is the hosting view's intrinsic
    /// content size.
    public static let intrinsicContentSize: NSHostingSizingOptions = .init(rawValue: 1 << 1)

    /// The content's maximum size: the size that fits an infinite proposal.
    public static let maxSize: NSHostingSizingOptions = .init(rawValue: 1 << 2)

    /// The content's ideal size, as a hosting controller's preferred content
    /// size.
    public static let preferredContentSize: NSHostingSizingOptions = .init(rawValue: 1 << 3)

    /// The minimum, ideal and maximum sizes.
    public static let standardBounds: NSHostingSizingOptions = [.minSize, .intrinsicContentSize, .maxSize]
}

// MARK: - NSHostingView

/// An AppKit view that hosts a SwiftUI view hierarchy.
@MainActor
@preconcurrency
open class NSHostingView<Content>: PerryNSView where Content: View {
    /// The UIKit window the content is laid out and drawn in, never shown
    /// by UIKit, whose layer is this view's backmost sublayer.
    private let contentWindow: AppKitContentWindow
    private let contentView: AppKitHostedView<Content>

    /// The root view of the SwiftUI view hierarchy.
    public var rootView: Content {
        get { contentView.rootView }
        set { contentView.rootView = newValue }
    }

    /// The options for how the hosting view reflects its content's size.
    public var sizingOptions: NSHostingSizingOptions = .standardBounds {
        didSet { invalidateIntrinsicContentSize() }
    }

    /// Creates a hosting view object that wraps the specified SwiftUI view.
    public required init(rootView: Content) {
        let content = AppKitHosting.content(rootView)
        contentWindow = content.window
        contentView = content.view
        super.init(frame: .zero)
        attachContent()
    }

    /// Creates a hosting view object from the contents of the specified
    /// archive of objects, wrapping the specified SwiftUI view.
    public init?(coder aDecoder: NSCoder, rootView: Content) {
        let content = AppKitHosting.content(rootView)
        contentWindow = content.window
        contentView = content.view
        super.init(coder: aDecoder)
        attachContent()
    }

    public required init?(coder aDecoder: NSCoder) {
        preconditionFailure("init(coder:) must be implemented in a subclass and call super.init(coder:rootView:)")
    }

    private func attachContent() {
        contentView.owner = self
        contentWindow.owner = self
        wantsLayer = true
        if let layer { layer.insertSublayer(contentWindow.layer, at: 0) }
    }

    // MARK: Layers and layout

    open override var isFlipped: Bool { true }

    open override func makeBackingLayer() -> CALayer {
        let layer = super.makeBackingLayer()
        layer.insertSublayer(contentWindow.layer, at: 0)
        return layer
    }

    open override func didAddSubview(_ subview: PerryNSView) {
        super.didAddSubview(subview)
        keepContentBehindSubviews()
    }

    open override func layout() {
        super.layout()
        updateContent()
    }

    /// Sizes the window and the content to the view's bounds, lays the
    /// content out, and puts the AppKit views SwiftUI shows in it where
    /// their places are.
    func updateContent() {
        let frame = CGRect(origin: .zero, size: bounds.size)
        if contentWindow.frame != frame { contentWindow.frame = frame }
        if contentView.frame != frame { contentView.frame = frame }
        updateInterfaceStyle()
        keepContentBehindSubviews()
        contentView.layoutIfNeeded()
        AppKitViewHost.placeAll(in: contentWindow)
        needsDisplay = true
    }

    open override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateInterfaceStyle()
    }

    /// The content is light or dark as this view's effective appearance
    /// is: an app can make a window, or a view, Dark Aqua.
    private func updateInterfaceStyle() {
        let style: UIUserInterfaceStyle = AppKitColors.isDark(effectiveAppearance) ? .dark : .light
        if contentWindow.overrideUserInterfaceStyle != style { contentWindow.overrideUserInterfaceStyle = style }
    }

    private func keepContentBehindSubviews() {
        guard let layer else { return }
        let contentLayer = contentWindow.layer
        if contentLayer.superlayer !== layer || layer.sublayers?.first !== contentLayer {
            layer.insertSublayer(contentLayer, at: 0)
        }
    }

    // MARK: Size

    open override var intrinsicContentSize: CGSize {
        guard sizingOptions.contains(.intrinsicContentSize) else {
            return CGSize(width: -1, height: -1)
        }
        return idealSize
    }

    open override var fittingSize: CGSize { idealSize }

    /// The size the content takes when nothing is proposed.
    var idealSize: CGSize {
        contentView.sizeThatFits(CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude))
    }

    // MARK: The mouse

    open override func mouseDown(_ event: Any) {
        AppKitHosting.pointer(contentWindow, "_perryPointerDownAt:", at: location(of: event))
    }

    open override func mouseDragged(_ event: Any) {
        AppKitHosting.pointer(contentWindow, "_perryPointerMovedTo:", at: location(of: event))
    }

    open override func mouseUp(_ event: Any) {
        AppKitHosting.pointer(contentWindow, "_perryPointerUpAt:", at: location(of: event))
    }

    /// The event's location in this view, which is the content window's.
    private func location(of event: Any) -> CGPoint {
        convert(AppKitHosting.locationInWindow(event as AnyObject), from: nil)
    }
}

// MARK: - NSHostingController

/// An AppKit view controller that hosts a SwiftUI view hierarchy.
@MainActor
@preconcurrency
open class NSHostingController<Content>: PerryNSViewController where Content: View {
    private let hostingView: NSHostingView<Content>

    /// The root view of the SwiftUI view hierarchy managed by this view
    /// controller.
    public var rootView: Content {
        get { hostingView.rootView }
        set { hostingView.rootView = newValue }
    }

    /// The options for how the hosting controller reflects its content's
    /// size.
    public var sizingOptions: NSHostingSizingOptions = .standardBounds {
        didSet {
            hostingView.sizingOptions = sizingOptions
            updatePreferredContentSize()
        }
    }

    /// Creates a hosting controller object that wraps the specified SwiftUI
    /// view.
    public init(rootView: Content) {
        hostingView = NSHostingView(rootView: rootView)
        super.init(nibName: nil, bundle: nil)
    }

    /// Creates a hosting controller object from the contents of the
    /// specified archive of objects, wrapping the specified SwiftUI view.
    public init?(coder: NSCoder, rootView: Content) {
        hostingView = NSHostingView(rootView: rootView)
        super.init(coder: coder)
    }

    public required init?(coder: NSCoder) {
        preconditionFailure("init(coder:) must be implemented in a subclass and call super.init(coder:rootView:)")
    }

    open override func loadView() {
        view = hostingView
        updatePreferredContentSize()
    }

    /// The size of the content that fits the proposed size.
    public func sizeThatFits(in size: CGSize) -> CGSize {
        hostingView.contentSizeThatFits(size)
    }

    private func updatePreferredContentSize() {
        guard sizingOptions.contains(.preferredContentSize) else { return }
        preferredContentSize = hostingView.idealSize
    }
}

extension NSHostingView {
    func contentSizeThatFits(_ size: CGSize) -> CGSize {
        contentView.sizeThatFits(size)
    }
}

// MARK: - The UIKit side

/// SwiftUI's UIKit hosting view, which tells the AppKit view it is shown in
/// when it needs laying out or its size changes.
final class AppKitHostedView<Content>: _UIHostingView<Content> where Content: View {
    weak var owner: PerryNSView?

    required init(rootView: Content) {
        super.init(rootView: rootView)
    }

    required init?(coder: NSCoder) {
        preconditionFailure("init(coder:) is not available")
    }

    override func setNeedsLayout() {
        super.setNeedsLayout()
        owner?.needsLayout = true
    }

    override func invalidateIntrinsicContentSize() {
        super.invalidateIntrinsicContentSize()
        owner?.invalidateIntrinsicContentSize()
    }
}

/// The UIKit window a hosting view's content is in, which knows the AppKit
/// view showing it.
final class AppKitContentWindow: UIWindow {
    weak var owner: PerryNSView?
}

/// What hosting views share: their content, and messages to AppKit and to
/// Perry's UIKit by name.
enum AppKitHosting {
    /// A clear window, not shown by UIKit, with the hosting view in it.
    /// Perry's UIKit is told it's shown in AppKit: a window is hidden until
    /// shown, and a hidden window's layer, which the hosting view shows,
    /// isn't drawn.
    @MainActor
    static func content<Content: View>(_ rootView: Content) -> (window: AppKitContentWindow, view: AppKitHostedView<Content>) {
        let window = AppKitContentWindow(frame: .zero)
        let showInAppKit = NSSelectorFromString("_perryShowInAppKit")
        if window.responds(to: showInAppKit) {
            typealias Send = @convention(c) (AnyObject, Selector) -> Void
            unsafeBitCast(messenger, to: Send.self)(window, showInAppKit)
        }
        window.backgroundColor = .clear
        let view = AppKitHostedView(rootView: rootView)
        view.backgroundColor = .clear
        window.addSubview(view)
        return (window, view)
    }

    static let messenger = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "objc_msgSend")!

    /// `-[NSEvent locationInWindow]`.
    static func locationInWindow(_ event: AnyObject) -> CGPoint {
        typealias Get = @convention(c) (AnyObject, Selector) -> CGPoint
        return unsafeBitCast(messenger, to: Get.self)(event, NSSelectorFromString("locationInWindow"))
    }

    /// Perry's UIWindow's `-_perryPointer…:` messages, which touch the
    /// window at a point in it.
    @MainActor
    static func pointer(_ window: UIWindow, _ name: String, at point: CGPoint) {
        let selector = NSSelectorFromString(name)
        guard window.responds(to: selector) else { return }
        typealias Send = @convention(c) (AnyObject, Selector, CGPoint) -> Void
        unsafeBitCast(messenger, to: Send.self)(window, selector, point)
    }
}
#endif
