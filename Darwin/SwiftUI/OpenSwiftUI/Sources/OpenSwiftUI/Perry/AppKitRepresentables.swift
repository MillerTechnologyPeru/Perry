//
//  AppKitRepresentables.swift
//  OpenSwiftUI
//
//  Status: Perry's implementation
//
//  NSViewRepresentable, for a Mac app's AppKit views in SwiftUI. Perry's
//  SwiftUI for x86_64 is built for Mac Catalyst and lays its views out as
//  UIKit's, so the AppKit view a representable makes is held by a UIKit
//  view SwiftUI places and sizes, with the AppKit view's intrinsic size. The
//  AppKit view itself is a subview of the NSHostingView showing the
//  content (AppKitHosting.swift), over the content, in the frame its
//  holder has there: that keeps it in AppKit's window, where it draws and
//  gets events as it would on a Mac. A holder no longer in a hosting
//  view's content takes its AppKit view out of the hosting view.

#if targetEnvironment(macCatalyst)
public import AppKitViews_Perry
public import Foundation
public import OpenSwiftUICore
public import UIKit
import OpenAttributeGraphShims

// MARK: - NSViewRepresentable

/// A wrapper that you use to integrate an AppKit view into your SwiftUI
/// view hierarchy.
@preconcurrency
@MainActor
public protocol NSViewRepresentable: View where Body == Never {
    /// The type of view to present.
    associatedtype NSViewType: PerryNSView

    /// Creates the view object and configures its initial state.
    func makeNSView(context: Context) -> NSViewType

    /// Updates the state of the specified view with new information from
    /// SwiftUI.
    func updateNSView(_ nsView: NSViewType, context: Context)

    @_spi(Private)
    func _resetNSView(_ nsView: NSViewType, coordinator: Coordinator, destroy: () -> Void)

    /// Cleans up the presented AppKit view (and coordinator) in
    /// anticipation of their removal.
    static func dismantleNSView(_ nsView: NSViewType, coordinator: Coordinator)

    /// A type to coordinate with the view.
    associatedtype Coordinator = Void

    /// Creates the custom instance that you use to communicate changes from
    /// your view to other parts of your SwiftUI interface.
    func makeCoordinator() -> Coordinator

    func _identifiedViewTree(in nsView: NSViewType) -> _IdentifiedViewTree

    /// Returns the size of the composite view, given a proposed size and
    /// the view's subviews.
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSViewType, context: Context) -> CGSize?

    func _overrideSizeThatFits(_ size: inout CGSize, in proposedSize: _ProposedSize, nsView: NSViewType)

    func _overrideLayoutTraits(_ layoutTraits: inout _LayoutTraits, for nsView: NSViewType)

    static func _modifyBridgedViewInputs(_ inputs: inout _ViewInputs)

    static var _invalidatesSizeOnConstraintChanges: Bool { get }

    static func _layoutOptions(_ provider: NSViewType) -> LayoutOptions

    typealias Context = NSViewRepresentableContext<Self>

    typealias LayoutOptions = _PlatformViewRepresentableLayoutOptions
}

extension NSViewRepresentable where Coordinator == () {
    public func makeCoordinator() -> Coordinator {
        _openSwiftUIEmptyStub()
    }
}

extension NSViewRepresentable {
    public func _resetNSView(_ nsView: NSViewType, coordinator: Coordinator, destroy: () -> Void) {
        destroy()
    }

    public static func dismantleNSView(_ nsView: NSViewType, coordinator: Coordinator) {
        _openSwiftUIEmptyStub()
    }

    nonisolated public static func _makeView(view: _GraphValue<Self>, inputs: _ViewInputs) -> _ViewOutputs {
        typealias Adapter = AppKitViewRepresentableAdaptor<Self>
        precondition(Metadata(Self.self).isValueType, "NSViewRepresentables must be value types: \(Self.self)")
        return Adapter._makeView(view: view.unsafeBitCast(to: Adapter.self), inputs: inputs)
    }

    nonisolated public static func _makeViewList(view: _GraphValue<Self>, inputs: _ViewListInputs) -> _ViewListOutputs {
        .unaryViewList(view: view, inputs: inputs)
    }

    public func _identifiedViewTree(in nsView: NSViewType) -> _IdentifiedViewTree {
        .empty
    }

    public func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSViewType, context: Context) -> CGSize? {
        nil
    }

    public func _overrideSizeThatFits(_ size: inout CGSize, in proposedSize: _ProposedSize, nsView: NSViewType) {
        _openSwiftUIEmptyStub()
    }

    public func _overrideLayoutTraits(_ layoutTraits: inout _LayoutTraits, for nsView: NSViewType) {
        _openSwiftUIEmptyStub()
    }

    public static func _modifyBridgedViewInputs(_ inputs: inout _ViewInputs) {
        _openSwiftUIEmptyStub()
    }

    public static var _invalidatesSizeOnConstraintChanges: Bool {
        true
    }

    public static func _layoutOptions(_ provider: NSViewType) -> LayoutOptions {
        .init(rawValue: 1)
    }

    /// Declares the content and behavior of this view.
    public var body: Never {
        bodyError()
    }
}

// MARK: - The adaptor

/// An NSViewRepresentable as a representable of UIKit views: the UIKit view
/// it makes holds the representable's AppKit view.
private struct AppKitViewRepresentableAdaptor<Base>: PlatformViewRepresentable where Base: NSViewRepresentable {
    var base: Base

    typealias PlatformViewProvider = AppKitViewHost

    typealias Coordinator = Base.Coordinator

    static var dynamicProperties: DynamicPropertyCache.Fields {
        DynamicPropertyCache.fields(of: Base.self)
    }

    private static func nsView(of provider: PlatformViewProvider) -> Base.NSViewType {
        unsafeDowncast(provider.nsView, to: Base.NSViewType.self)
    }

    func makeViewProvider(context: Context) -> PlatformViewProvider {
        AppKitViewHost(nsView: base.makeNSView(context: .init(context)))
    }

    func updateViewProvider(_ provider: PlatformViewProvider, context: Context) {
        base.updateNSView(Self.nsView(of: provider), context: .init(context))
        provider.invalidateIntrinsicContentSize()
        provider.setNeedsLayout()
    }

    func resetViewProvider(_ provider: PlatformViewProvider, coordinator: Coordinator, destroy: () -> Void) {
        base._resetNSView(Self.nsView(of: provider), coordinator: coordinator, destroy: destroy)
    }

    static func dismantleViewProvider(_ provider: PlatformViewProvider, coordinator: Coordinator) {
        Base.dismantleNSView(nsView(of: provider), coordinator: coordinator)
        provider.nsView.removeFromSuperview()
    }

    func makeCoordinator() -> Coordinator {
        base.makeCoordinator()
    }

    func _identifiedViewTree(in provider: PlatformViewProvider) -> _IdentifiedViewTree {
        base._identifiedViewTree(in: Self.nsView(of: provider))
    }

    func sizeThatFits(_ proposal: ProposedViewSize, provider: PlatformViewProvider, context: Context) -> CGSize? {
        base.sizeThatFits(proposal, nsView: Self.nsView(of: provider), context: .init(context))
    }

    func overrideSizeThatFits(_ size: inout CGSize, in proposedSize: _ProposedSize, platformView: PlatformViewProvider) {
        base._overrideSizeThatFits(&size, in: proposedSize, nsView: Self.nsView(of: platformView))
    }

    func overrideLayoutTraits(_ traits: inout _LayoutTraits, for provider: PlatformViewProvider) {
        base._overrideLayoutTraits(&traits, for: Self.nsView(of: provider))
    }

    static func modifyBridgedViewInputs(_ inputs: inout _ViewInputs) {
        Base._modifyBridgedViewInputs(&inputs)
    }

    static func shouldEagerlyUpdateSafeArea(_ provider: PlatformViewProvider) -> Bool {
        false
    }

    static func layoutOptions(_ provider: PlatformViewProvider) -> LayoutOptions {
        Base._layoutOptions(nsView(of: provider))
    }
}

// MARK: - NSViewRepresentableContext

/// Contextual information about the state of the system that you use to
/// create and update your AppKit view.
@preconcurrency
@MainActor
public struct NSViewRepresentableContext<View> where View: NSViewRepresentable {
    var values: RepresentableContextValues

    /// An instance you use to communicate your AppKit view's behavior and
    /// state out to SwiftUI objects.
    public let coordinator: View.Coordinator

    /// The current transaction.
    public var transaction: Transaction {
        values.transaction
    }

    /// Environment data that describes the current state of the system.
    public var environment: EnvironmentValues {
        switch values.environmentStorage {
        case let .eager(environmentValues):
            environmentValues
        case let .lazy(attribute, anyRuleContext):
            Update.ensure { anyRuleContext[attribute] }
        }
    }

    init<R>(_ context: PlatformViewRepresentableContext<R>) where R: PlatformViewRepresentable, R.Coordinator == View.Coordinator {
        values = context.values
        coordinator = context.coordinator
    }

    /// Animates changes using the animation in the current transaction:
    /// here, makes them at once.
    public func animate(changes: () -> Void, completion: (() -> Void)? = nil) {
        changes()
        completion?()
    }
}

// MARK: - The holder

/// The UIKit view SwiftUI lays out in place of an AppKit view, which puts
/// the AppKit view in the NSHostingView showing it, in its own frame there.
final class AppKitViewHost: UIView {
    let nsView: PerryNSView

    init(nsView: PerryNSView) {
        self.nsView = nsView
        super.init(frame: .zero)
        backgroundColor = .clear
    }

    required init?(coder: NSCoder) {
        preconditionFailure("init(coder:) is not available")
    }

    /// The AppKit view's, which have the same no-metric value, -1.
    override var intrinsicContentSize: CGSize {
        nsView.intrinsicContentSize
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        let intrinsic = nsView.intrinsicContentSize
        return CGSize(width: intrinsic.width < 0 ? size.width : intrinsic.width,
                      height: intrinsic.height < 0 ? size.height : intrinsic.height)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        place()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        place()
    }

    /// Puts the AppKit view in the hosting view whose content this view is
    /// in, in this view's frame there; out of it, when this view is in no
    /// hosting view's content or isn't shown.
    func place() {
        guard let window = window as? AppKitContentWindow, let owner = window.owner, !isHiddenInContent(window) else {
            if nsView.superview != nil { nsView.removeFromSuperview() }
            return
        }
        // The hosting view is flipped, and its content window fills it, so
        // the window's coordinates are the hosting view's.
        let frame = convert(bounds, to: window)
        if nsView.superview !== owner { owner.addSubview(nsView) }
        if nsView.frame != frame { nsView.frame = frame }
    }

    private func isHiddenInContent(_ window: UIWindow) -> Bool {
        var view: UIView? = self
        while let current = view, current !== window {
            if current.isHidden || current.alpha == 0 { return true }
            view = current.superview
        }
        return false
    }

    /// Places every holder in a content window, once its content is laid
    /// out: one whose ancestors moved hasn't been laid out itself.
    static func placeAll(in window: UIWindow) {
        var views: [UIView] = [window]
        while let view = views.popLast() {
            if let host = view as? AppKitViewHost { host.place() }
            views.append(contentsOf: view.subviews)
        }
    }
}
#endif
