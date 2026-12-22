import AppKit
import Foundation

// Application settings and the modal loop. Defaults were read back from the
// system AppKit (macOS 27.0.1).

func runAppSettingsTests() {
    let app = NSApplication.shared
    check(app.presentationOptions.rawValue == 0 && app.userInterfaceLayoutDirection == .leftToRight && !app.isFullKeyboardAccessEnabled, "default presentation")
    check(app.occlusionState.rawValue == 8192 && app.isProtectedDataAvailable && app.modalWindow == nil, "QUIRK: occlusion is visible without windows")
    let informational = app.requestUserAttention(.informationalRequest), critical = app.requestUserAttention(.criticalRequest)
    check(critical == informational + 1, "QUIRK: attention requests of either kind are numbered in order")
    app.cancelUserAttentionRequest(informational)
    app.cancelUserAttentionRequest(critical)

    var seen = 0
    app.enumerateWindows(options: []) { _, _ in seen += 1 }
    check(seen == app.windows.count, "every window is enumerated")
}
