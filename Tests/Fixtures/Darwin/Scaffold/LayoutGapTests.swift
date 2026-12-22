import AppKit
import Foundation

// Auto Layout: format errors, safe areas and margins, alignment insets,
// ambiguity and windows sized by their content's constraints. The values
// were read back from the system's own AppKit with the same views and calls
// (macOS 27.0.1).

/// A view whose alignment rectangle is inset from its frame.
private final class InsetView: NSView {
    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsets(top: 1, left: 2, bottom: 3, right: 4) }
}

private func pin(_ view: NSView, to guide: NSLayoutGuide) {
    view.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([view.leadingAnchor.constraint(equalTo: guide.leadingAnchor), view.topAnchor.constraint(equalTo: guide.topAnchor),
                                 view.trailingAnchor.constraint(equalTo: guide.trailingAnchor), view.bottomAnchor.constraint(equalTo: guide.bottomAnchor)])
}

func runLayoutGapTests() {
    // Formats that cannot be read raise.
    let formats = ["H:[a]-[", "H:[a]-[zz]", "H:|-[a]-|", "H:[a(==w)]", ""]
    for (index, format) in formats.enumerated() {
        checkRaises("format-\(index)", "Unable to parse constraint format", "QUIRK: the format \"\(format)\" raises") {
            _ = NSLayoutConstraint.constraints(withVisualFormat: format, metrics: [:], views: ["a": NSView()])
        }
    }
    checkRaises("format-name", "NSInvalidArgumentException", "as an invalid argument") {
        _ = NSLayoutConstraint.constraints(withVisualFormat: "H:[a]-[", metrics: nil, views: ["a": NSView()])
    }

    // Safe areas and margins.
    let view = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
    check(NSEdgeInsetsEqual(view.safeAreaInsets, NSEdgeInsets()) && view.safeAreaRect == view.bounds, "no safe area insets of its own")
    let safe = view.safeAreaLayoutGuide, margins = view.layoutMarginsGuide
    check(safe.frame == .zero && margins.frame == .zero && safe.owningView === view && margins.owningView === view && view.layoutGuides.count == 2
          && safe === view.safeAreaLayoutGuide, "QUIRK: the guides are the view's, empty until laid out")
    check(safe.identifier.rawValue == "NSViewSafeAreaLayoutGuide" && margins.identifier.rawValue == "NSViewLayoutMarginsGuide", "their identifiers")
    view.layoutSubtreeIfNeeded()
    check(safe.frame == NSRect(x: 0, y: 0, width: 200, height: 100) && margins.frame == NSRect(x: 20, y: 20, width: 160, height: 60),
          "QUIRK: the safe area fills the bounds, the margins are 20 points in")
    view.additionalSafeAreaInsets = NSEdgeInsets(top: 10, left: 5, bottom: 3, right: 2)
    view.layoutSubtreeIfNeeded()
    check(NSEdgeInsetsEqual(view.safeAreaInsets, NSEdgeInsets(top: 10, left: 5, bottom: 3, right: 2)) && view.safeAreaRect == NSRect(x: 5, y: 3, width: 193, height: 87)
          && safe.frame == NSRect(x: 5, y: 3, width: 193, height: 87) && margins.frame == NSRect(x: 25, y: 23, width: 153, height: 47),
          "additional insets move both")
    let inSafe = NSView(), inMargins = NSView()
    view.addSubview(inSafe)
    view.addSubview(inMargins)
    pin(inSafe, to: safe)
    pin(inMargins, to: margins)
    view.layoutSubtreeIfNeeded()
    check(inSafe.frame == NSRect(x: 5, y: 3, width: 193, height: 87) && inMargins.frame == NSRect(x: 25, y: 23, width: 153, height: 47), "views pinned to the guides")
    let inside = NSView(frame: NSRect(x: 20, y: 10, width: 100, height: 50))
    view.addSubview(inside)
    check(NSEdgeInsetsEqual(inside.safeAreaInsets, NSEdgeInsets()) && inside.safeAreaRect == inside.bounds, "a subview inside the safe area has no insets")

    // Alignment insets: constraints place the alignment rectangle.
    let inset = InsetView()
    inset.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(inset)
    NSLayoutConstraint.activate([inset.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 10), inset.topAnchor.constraint(equalTo: view.topAnchor, constant: 10),
                                 inset.widthAnchor.constraint(equalToConstant: 50), inset.heightAnchor.constraint(equalToConstant: 20)])
    view.layoutSubtreeIfNeeded()
    check(inset.frame == NSRect(x: 8, y: 67, width: 56, height: 24) && inset.alignmentRect(forFrame: inset.frame) == NSRect(x: 10, y: 70, width: 50, height: 20),
          "constraints place the alignment rectangle")
    let flipped = ScrollFlippedView()
    let held = InsetView()
    flipped.addSubview(held)
    let unit = NSRect(x: 0, y: 0, width: 10, height: 10)
    check(InsetView().alignmentRect(forFrame: unit) == NSRect(x: 2, y: 3, width: 4, height: 6)
          && held.alignmentRect(forFrame: unit) == NSRect(x: 2, y: 1, width: 4, height: 6) && held.frame(forAlignmentRect: unit) == NSRect(x: -2, y: -1, width: 16, height: 14),
          "QUIRK: the low edge's inset is the bottom one unless the superview is flipped")

    // Ambiguity is reported only in a window.
    let loose = NSView()
    loose.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(loose)
    loose.leadingAnchor.constraint(equalTo: view.leadingAnchor).isActive = true
    view.layoutSubtreeIfNeeded()
    check(!loose.hasAmbiguousLayout && !inSafe.hasAmbiguousLayout, "QUIRK: outside a window nothing is ambiguous")
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.titled], backing: .buffered, defer: true)
    let content = window.contentView!
    let vague = NSView(), placed = NSView()
    vague.translatesAutoresizingMaskIntoConstraints = false
    placed.translatesAutoresizingMaskIntoConstraints = false
    content.addSubview(vague)
    content.addSubview(placed)
    vague.leadingAnchor.constraint(equalTo: content.leadingAnchor).isActive = true
    NSLayoutConstraint.activate([placed.leadingAnchor.constraint(equalTo: content.leadingAnchor), placed.topAnchor.constraint(equalTo: content.topAnchor),
                                 placed.widthAnchor.constraint(equalToConstant: 10), placed.heightAnchor.constraint(equalToConstant: 10)])
    window.layoutIfNeeded()
    check(vague.hasAmbiguousLayout && !placed.hasAmbiguousLayout && !content.hasAmbiguousLayout, "in a window a view placed by one edge is ambiguous")

    // A window grows to meet its content's required constraints.
    let growing = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100), styleMask: [.titled], backing: .buffered, defer: true)
    let filler = NSView()
    growing.contentView!.addSubview(filler)
    filler.translatesAutoresizingMaskIntoConstraints = false
    let root = growing.contentView!
    NSLayoutConstraint.activate([filler.leadingAnchor.constraint(equalTo: root.leadingAnchor), filler.trailingAnchor.constraint(equalTo: root.trailingAnchor),
                                 filler.topAnchor.constraint(equalTo: root.topAnchor), filler.bottomAnchor.constraint(equalTo: root.bottomAnchor),
                                 filler.widthAnchor.constraint(equalToConstant: 300), filler.heightAnchor.constraint(equalToConstant: 150)])
    growing.layoutIfNeeded()
    check(growing.contentView!.frame.size == NSSize(width: 300, height: 150) && growing.contentLayoutRect.size == NSSize(width: 300, height: 150)
          && NSEdgeInsetsEqual(root.safeAreaInsets, NSEdgeInsets()), "QUIRK: the window takes the content's size")
    let wide = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100), styleMask: [.titled], backing: .buffered, defer: true)
    let bar = NSView()
    wide.contentView!.addSubview(bar)
    bar.translatesAutoresizingMaskIntoConstraints = false
    let wideRoot = wide.contentView!
    NSLayoutConstraint.activate([bar.widthAnchor.constraint(greaterThanOrEqualToConstant: 250), bar.leadingAnchor.constraint(equalTo: wideRoot.leadingAnchor),
                                 bar.trailingAnchor.constraint(lessThanOrEqualTo: wideRoot.trailingAnchor), bar.topAnchor.constraint(equalTo: wideRoot.topAnchor),
                                 bar.heightAnchor.constraint(equalToConstant: 20)])
    wide.layoutIfNeeded()
    check(wide.contentView!.frame.size == NSSize(width: 250, height: 100) && wide.contentMinSize == .zero, "it grows only as far as it must")
}
