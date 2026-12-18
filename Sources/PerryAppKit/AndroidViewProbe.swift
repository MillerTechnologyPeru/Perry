#if os(Android)
import CPerryGeometry
import Glibc
import SwiftJava

// A native Android widget in the front window, made through JNI, to try the
// view host with: PERRY_ANDROID_VIEW_PROBE=1 in the app's environment file
// (a list with an EditText, a CheckBox and a Button in the window's
// bottom right corner, above what the program draws). PERRY_ANDROID_VIEW_PROBE=scroll
// puts it in a scroll view, half of it out of sight.
enum AndroidViewProbe {
    nonisolated(unsafe) private static var view: NSView?
    nonisolated(unsafe) private static var host: AndroidViewHost?
    nonisolated(unsafe) private static var scroller: NSView?
    nonisolated(unsafe) private static var made = false

    private static let setting: String? = getenv("PERRY_ANDROID_VIEW_PROBE").map { String(cString: $0) }

    /// Called as the windows are drawn.
    static func update(_ window: NSWindow) {
        guard let setting, let root = window.rootView, window.visible else { return }
        let size = root.bounds.size
        guard size.width > 0 else { return }
        let width = min(size.width - 32, 440), height: CGFloat = 190
        let frame = CGRect(x: size.width - width - 16, y: 56, width: width, height: height)
        if !made {
            made = true
            let probe = NSView(frame: frame)
            var parent = root
            if setting == "scroll" {
                // A scroll view's clip shows part of the widget: the host clips it too.
                let clip = NSView(frame: CGRect(x: frame.minX, y: frame.minY, width: width, height: height / 2))
                root.addSubview(clip)
                probe.frame = CGRect(x: 0, y: -height / 4, width: width, height: height)
                scroller = clip
                parent = clip
            }
            parent.addSubview(probe)
            view = probe
            host = AndroidViewHost(view: probe) { activity in makeWidget(activity) }
        }
        if let scroller {
            let clip = CGRect(x: frame.minX, y: frame.minY, width: width, height: height / 2)
            if scroller.frame != clip { scroller.setFrame(clip) }
            if let view, view.frame.width != width { view.setFrame(CGRect(x: 0, y: -height / 4, width: width, height: height)) }
        } else if let view, view.frame != frame {
            view.setFrame(frame)
        }
    }

    private static func makeWidget(_ activity: Activity) -> View? {
        let column = LinearLayout(activity)
        column.setOrientation(1)
        column.setBackgroundColor(Int32(bitPattern: 0xFF303030))
        let edit = EditText(activity)
        edit.setHint("native EditText".javaCharSequence)
        edit.setSingleLine(true)
        edit.setTextColor(-1)
        edit.setHintTextColor(Int32(bitPattern: 0xFFAAAAAA))
        column.addView(edit)
        let check = CheckBox(activity)
        check.setText("native CheckBox".javaCharSequence)
        check.setTextColor(-1)
        column.addView(check)
        let button = Button(activity)
        button.setText("native Button".javaCharSequence)
        column.addView(button)
        return column
    }
}
#endif
