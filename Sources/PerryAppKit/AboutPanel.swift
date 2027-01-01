import CPerryGeometry
import PerryObjCInterop

// The standard About panel: the app's icon, name, version, credits and
// copyright, from the options or else the main bundle. Its sizes and fonts
// were read back from macOS's own panel.

enum AboutPanel {
    /// The panel showing: each request makes a new one in its place.
    nonisolated(unsafe) private static var panel: NSPanel?

    private static let width: CGFloat = 284
    /// Credits taller than this scroll.
    private static let tallestCredits: CGFloat = 160

    static func show(options: NSObject?) {
        let bundle = NSBundle.main()
        func option(_ key: String) -> NSObject? {
            options.flatMap { Send.object($0.objcObject, "objectForKey:", key.objCArgument()) }.map(NSObject.init)
        }
        func text(_ key: String, orInfo info: String) -> String {
            (option(key) ?? bundle.infoObject(forKey: info))?.stringValue ?? ""
        }
        let name = text("ApplicationName", orInfo: "CFBundleName")
        let release = text("ApplicationVersion", orInfo: "CFBundleShortVersionString")
        let build = text("Version", orInfo: "CFBundleVersion")
        let copyright = text("Copyright", orInfo: "NSHumanReadableCopyright")

        // Laid out from the bottom up.
        var views: [NSView] = []
        var y: CGFloat = 20
        func add(_ string: String, font: NSFont, wraps: Bool = false, below gap: CGFloat) {
            guard !string.isEmpty, let label = NSTextField.label(NSTextField.objCClass, string: string) else { return }
            label.setFont(font)
            label.alignment = 1 // Centered, as Perry numbers it.
            label.setSelectable(true)
            var height = Send.size(label.objcObject, "intrinsicContentSize").height.rounded(.up)
            if wraps, let cell = label.cellObject {
                cell.wraps = true
                cell.lineBreakMode = 0
                height = max(height, cell.cellSize(forBounds: CGRect(x: 0, y: 0, width: width - 12, height: 10_000)).height.rounded(.up))
            }
            label.setFrame(CGRect(x: 6, y: y, width: width - 12, height: height))
            views.append(label)
            y += height + gap
        }
        let small = NSFont.system(size: 10)
        add(copyright, font: small, wraps: true, below: 8)
        if let credits = option("Credits") ?? bundledCredits(), let view = creditsView(credits) {
            view.setFrame(CGRect(x: 8, y: y, width: width - 16, height: view.frame.height))
            views.append(view)
            y += view.frame.height + 8
        }
        let version = release.isEmpty ? build : build.isEmpty ? release : "\(release) (\(build))"
        add(version.isEmpty ? "" : "Version \(version)", font: small, below: 8)
        add(name, font: NSFont.boldSystemFont(ofSize: 14), below: 8)
        if let icon = option("ApplicationIcon") ?? App.shared?.appApplicationIconImage() {
            let view = NSImageView(frame: CGRect(x: (width - 64) / 2, y: y, width: 64, height: 64))
            view.setImageScaling(3)
            view.setImage(icon)
            views.append(view)
            y += 64 + 8
        }

        let window = NSPanel(contentRect: CGRect(x: 0, y: 0, width: width, height: y),
                             styleMask: StyleMask.titled | StyleMask.closable, backing: 2, defer: false)
        window.releasedWhenClosed = false
        window.excludedFromWindowsMenu = true
        for view in views { window.contentView?.addSubview(view) }
        panel?.close()
        panel = window
        window.center()
        window.makeKeyAndOrderFront(nil)
    }

    /// Credits.rtfd or Credits.rtf among the app's resources.
    private static func bundledCredits() -> NSObject? {
        for type in ["rtfd", "rtf"] {
            typealias Path = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?
            let path = unsafeBitCast(ObjCRuntime.msgSend, to: Path.self)(NSBundle.main().objcObject, ObjCRuntime.selector("pathForResource:ofType:"),
                                                                         "Credits".objCArgument(), type.objCArgument())
            if let path, let credits = NSAttributedString.readRichTextFile(String(objCArgument: path)) { return credits }
        }
        return nil
    }

    private static func creditsView(_ credits: NSObject) -> NSScrollView? {
        let text = NSTextView(frame: CGRect(x: 0, y: 0, width: width - 16, height: 14))
        guard let storage = text.storage else { return nil }
        storage.setAttributedString(credits)
        text.setEditable(false)
        text.setDrawsBackground(false)
        text.autoresizingMask = 2
        text.sizeToFit()
        let height = min(max(text.frame.height, 14), tallestCredits)
        let scroll = NSScrollView(frame: CGRect(x: 8, y: 0, width: width - 16, height: height))
        scroll.setDrawsBackground(false)
        scroll.setHasVerticalScroller(text.frame.height > height)
        scroll.setDocumentView(text)
        return scroll
    }
}
