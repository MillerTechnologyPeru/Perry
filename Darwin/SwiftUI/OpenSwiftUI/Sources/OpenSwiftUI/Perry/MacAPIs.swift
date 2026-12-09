//
//  MacAPIs.swift
//  OpenSwiftUI
//
//  Status: Perry's implementation, interim
//
//  SwiftUI's macOS-only API that Mac apps bind (Ghostty), declared as
//  SwiftUI declares it, for the Mac Catalyst build that stands in for a Mac
//  app's SwiftUI:
//
//  - Pointer styles are kept but not shown: no pointer is drawn here.
//  - An exit command (Escape) isn't sent, so its action never runs.
//  - An NSImage is shown as its CGImage, and a rendered image is given as one.
//  - A text field's selection binding is left as it is.
//  - A concentric rectangle's corners are its minimum radius, or a fixed
//    radius: no container's corners are known to be concentric with.

#if targetEnvironment(macCatalyst)
public import AppKitViews_Perry
public import CoreGraphics
public import Foundation
public import OpenSwiftUICore
public import UIKit

// MARK: - Pointer styles

/// The pointer's look over a view.
public struct PointerStyle: Sendable, Equatable {
    enum Kind: Sendable, Equatable {
        case standard, link, horizontalText, verticalText, grabIdle, grabActive
        case columnResize(HorizontalDirection.Set.RawValue)
        case rowResize(VerticalDirection.Set.RawValue)
    }

    let kind: Kind

    public static var `default`: PointerStyle { PointerStyle(kind: .standard) }
    public static var link: PointerStyle { PointerStyle(kind: .link) }
    public static var horizontalText: PointerStyle { PointerStyle(kind: .horizontalText) }
    public static var verticalText: PointerStyle { PointerStyle(kind: .verticalText) }
    public static var grabIdle: PointerStyle { PointerStyle(kind: .grabIdle) }
    public static var grabActive: PointerStyle { PointerStyle(kind: .grabActive) }
    public static var columnResize: PointerStyle { columnResize(directions: .all) }
    public static var rowResize: PointerStyle { rowResize(directions: .all) }

    public static func columnResize(directions: HorizontalDirection.Set) -> PointerStyle {
        PointerStyle(kind: .columnResize(directions.rawValue))
    }

    public static func rowResize(directions: VerticalDirection.Set) -> PointerStyle {
        PointerStyle(kind: .rowResize(directions.rawValue))
    }
}

extension View {
    /// The pointer's style over the view; not shown here.
    nonisolated public func pointerStyle(_ style: PointerStyle?) -> some View { self }

    /// The action for the exit command (Escape); never sent here.
    nonisolated public func onExitCommand(perform action: (() -> Void)?) -> some View { self }
}

// MARK: - NSImage

extension Image {
    /// The image's CGImage at its size; an empty image if it has none.
    public init(nsImage: PerryNSImage) {
        var rect = CGRect(origin: .zero, size: nsImage.size)
        if let cgImage = nsImage.cgImage(forProposedRect: &rect, context: nil, hints: nil) {
            let scale = rect.width > 0 ? CGFloat(cgImage.width) / rect.width : 1
            self.init(uiImage: UIImage(cgImage: cgImage, scale: max(scale, 1), orientation: .up))
        } else {
            self.init(uiImage: UIImage())
        }
    }
}

extension ImageRenderer {
    /// The rendered image as an NSImage, at its size in points.
    @MainActor
    final public var nsImage: PerryNSImage? {
        guard let cgImage else { return nil }
        let size = CGSize(width: CGFloat(cgImage.width) / scale, height: CGFloat(cgImage.height) / scale)
        return PerryNSImage(cgImage: cgImage, size: size)
    }
}

// MARK: - Text selection

/// A selection in text: a range, or several.
public struct TextSelection: Sendable, Equatable, Hashable {
    public enum Indices: Sendable, Equatable, Hashable {
        case selection(Range<String.Index>)
        case multiSelection(RangeSet<String.Index>)
    }

    public var indices: Indices
    public var affinity: TextSelectionAffinity = .automatic

    public init(range: Range<String.Index>) {
        indices = .selection(range)
    }

    public init(insertionPoint: String.Index) {
        indices = .selection(insertionPoint..<insertionPoint)
    }

    public init(ranges: RangeSet<String.Index>) {
        indices = .multiSelection(ranges)
    }

    public var isInsertion: Bool {
        if case .selection(let range) = indices { return range.isEmpty }
        return false
    }
}

/// Which side of a line break a selection's insertion point is on.
public enum TextSelectionAffinity: Sendable, Equatable, Hashable {
    case automatic, upstream, downstream
}

extension TextField where Label == Text {
    /// A text field whose selection is bound; the selection is left as it is.
    nonisolated public init(
        _ titleKey: LocalizedStringKey,
        text: Binding<String>,
        selection: Binding<TextSelection?>,
        prompt: Text? = nil,
        axis: Axis? = nil
    ) {
        self.init(text: text, prompt: prompt, axis: axis ?? .horizontal) { Text(titleKey) }
    }
}

// MARK: - Corners

extension Edge {
    /// A rectangle's corner.
    public enum Corner: Sendable, Equatable, Hashable, CaseIterable {
        case topLeading, topTrailing, bottomLeading, bottomTrailing

        /// How a corner is rounded: by a fixed radius, or concentric with its
        /// container's, at least a minimum.
        public struct Style: Sendable, Equatable, Hashable, ExpressibleByIntegerLiteral {
            var radius: CGFloat
            var concentric: Bool

            public init(integerLiteral value: Int) {
                radius = CGFloat(value)
                concentric = false
            }

            init(radius: CGFloat, concentric: Bool) {
                self.radius = radius
                self.concentric = concentric
            }

            public static func fixed(_ radius: CGFloat) -> Style { Style(radius: radius, concentric: false) }

            public static var concentric: Style { Style(radius: 0, concentric: true) }

            public static func concentric(minimum: Style?) -> Style {
                Style(radius: minimum?.radius ?? 0, concentric: true)
            }
        }
    }
}

/// A rectangle whose corners are concentric with its container's.
public struct ConcentricRectangle: Shape {
    var corners: Edge.Corner.Style
    var isUniform: Bool

    nonisolated public init(corners: Edge.Corner.Style = .concentric, isUniform: Bool = false) {
        self.corners = corners
        self.isUniform = isUniform
    }

    nonisolated public func path(in rect: CGRect) -> Path {
        let radius = min(corners.radius, rect.width / 2, rect.height / 2)
        return radius > 0 ? Path(roundedRect: rect, cornerRadius: radius) : Path(rect)
    }
}
#endif
