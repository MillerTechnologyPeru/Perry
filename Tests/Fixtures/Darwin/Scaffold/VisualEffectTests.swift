import AppKit
import Foundation

// NSVisualEffectView. Defaults were read back from the system AppKit (macOS 27.0.1).

func runVisualEffectTests() {
    let v = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: 50, height: 50))
    check(v.material.rawValue == 0 && v.blendingMode.rawValue == 0 && v.state.rawValue == 0 && !v.isEmphasized && v.maskImage == nil, "QUIRK: defaults of a new effect view")
    check(!v.isFlipped && !v.isOpaque, "an effect view is not flipped or opaque")
    for raw in [3, 4, 7, 13, 18] {
        v.material = NSVisualEffectView.Material(rawValue: raw)!
        check(v.material.rawValue == raw && v.interiorBackgroundStyle.rawValue == 0, "the interior background style is normal for material \(raw)")
    }
    v.state = .active
    v.blendingMode = .withinWindow
    check(v.state.rawValue == 1 && v.blendingMode.rawValue == 1, "state and blending mode are kept")
}
