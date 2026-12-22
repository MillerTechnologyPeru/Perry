import AppKit
import Foundation

// The glass effect view holds one content view, pinned to its edges.

func runGlassEffectTests() {
    guard #available(macOS 26.0, *) else { return }
    let glass = NSGlassEffectView(frame: NSRect(x: 0, y: 0, width: 120, height: 80))
    check(glass.contentView == nil && glass.tintColor == nil && glass.style == .regular, "no content, no tint, the regular style")
    let content = NSView(frame: .zero)
    glass.contentView = content
    check(content.superview === glass, "the content goes inside the glass")
    glass.layoutSubtreeIfNeeded()
    check(content.frame == glass.bounds, "and fills it")
    glass.contentView = nil
    check(content.superview == nil, "removing it takes it out")
    glass.tintColor = .red
    glass.style = .clear
    check(glass.tintColor == .red && glass.style == .clear, "tint and style are kept")
}
