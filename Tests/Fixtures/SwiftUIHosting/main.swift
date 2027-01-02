import Darwin
import Foundation
import MachO
import SwiftUI

private func require(_ condition: @autoclosure () -> Bool, _ message: String) {
    guard condition() else {
        FileHandle.standardError.write(Data((message + "\n").utf8))
        exit(1)
    }
}

private func checkFramework(_ platform: String) {
    let images = (0..<_dyld_image_count()).compactMap { _dyld_get_image_name($0).map { String(cString: $0) } }
    let swiftUI = images.filter { $0.hasSuffix("/SwiftUI.framework/SwiftUI") }
    require(swiftUI.count == 1 && swiftUI[0].contains("/platforms/\(platform)/"), "Wrong SwiftUI image: \(swiftUI)")
    let framework = "/System/Library/Frameworks/SwiftUI.framework"
    guard let flat = dlopen("\(framework)/SwiftUI", RTLD_NOW),
          let versioned = dlopen("\(framework)/Versions/A/SwiftUI", RTLD_NOW),
          let metadata = dlsym(flat, "$s7SwiftUI4TextVMa") else {
        require(false, "Could not open SwiftUI through its Darwin install names")
        return
    }
    require(metadata == dlsym(versioned, "$s7SwiftUI4TextVMa"), "SwiftUI install names resolved to different images")
}

#if os(macOS)
import AppKit

@MainActor private final class Probe: NSObject {
    var appeared = false
    var caption = ""
    var clicks = 0

    @objc func click() { clicks += 1 }
}

private struct AppKitControl: NSViewRepresentable {
    let probe: Probe
    let caption: String

    func makeNSView(context: Context) -> NSButton {
        NSButton(title: caption, target: probe, action: #selector(Probe.click))
    }

    func updateNSView(_ view: NSButton, context: Context) {
        view.title = caption
        probe.caption = caption
    }
}

private struct Content: View {
    let probe: Probe
    let caption: String

    var body: some View {
        VStack {
            Text(caption)
            AppKitControl(probe: probe, caption: caption)
        }
        .onAppear { probe.appeared = true }
    }
}

@main struct Smoke {
    @MainActor static func main() {
        checkFramework("macos")
        let app = NSApplication.shared
        let probe = Probe()
        let controller = NSHostingController(rootView: Content(probe: probe, caption: "First"))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 320, height: 200),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.contentViewController = controller
        window.makeKeyAndOrderFront(nil)

        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            controller.view.layoutSubtreeIfNeeded()
            require(probe.appeared && probe.caption == "First", "AppKit content did not appear")
            controller.rootView = Content(probe: probe, caption: "Updated")
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                controller.view.layoutSubtreeIfNeeded()
                let button = findButton(in: controller.view)
                require(probe.caption == "Updated" && button?.title == "Updated", "AppKit view did not update")
                require(controller.view.fittingSize.width > 0, "AppKit host did not report a fitting size")
                button?.performClick(nil)
                require(probe.clicks == 1, "The representable AppKit control did not deliver its action")
                print("SwiftUI AppKit smoke passed")
                exit(0)
            }
        }
        app.run()
    }

    @MainActor static func findButton(in view: NSView) -> NSButton? {
        if let button = view as? NSButton { return button }
        return view.subviews.lazy.compactMap { findButton(in: $0) }.first
    }
}
#else
import UIKit
import Combine

@MainActor private final class Probe: ObservableObject {
    var appeared = false
    var drewCanvas = false
    var selection = 0
    var caption = "First"
    var renderedCaption = ""
    var labelFrame = CGRect.null
}

private struct Content: View {
    @ObservedObject var probe: Probe
    @State private var selection = 0

    var body: some View {
        NavigationStack {
            VStack {
                Text(probe.caption)
                Picker("Mode", selection: $selection) {
                    Text("One").tag(0)
                    Text("Two").tag(1)
                }
                .pickerStyle(.segmented)
                Menu("Options") { Button("Next") { selection = 1 } }
                Canvas { context, size in
                    context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.red))
                    probe.drewCanvas = true
                }
                .frame(width: 80, height: 24)
            }
            .navigationTitle("SwiftUI smoke")
        }
        .onAppear { probe.appeared = true }
        .onChange(of: selection) { _, value in probe.selection = value }
        .onChange(of: probe.caption) { _, value in probe.renderedCaption = value }
    }
}

private struct Caption: View {
    @ObservedObject var probe: Probe

    var body: some View {
        Text(probe.caption)
            .frame(width: 200, height: 100)
            .background(GeometryReader { space in
                Color.clear.onAppear { probe.labelFrame = space.frame(in: .global) }
            })
            .opacity(0.9)
            // A curve that isn't a spring, for the text as it changes.
            .animation(.easeInOut(duration: 0.2), value: probe.caption)
    }
}

@MainActor private final class Delegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        #if targetEnvironment(macCatalyst)
        checkFramework("maccatalyst")
        #else
        checkFramework("ios")
        #endif
        let probe = Probe()
        let host = UIHostingController(rootView: Content(probe: probe))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 500))
        window.rootViewController = host
        self.window = window
        // A button's label: text centered in a space larger than it, under an effect.
        let label = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 500))
        label.rootViewController = UIHostingController(rootView: Caption(probe: probe))
        label.isHidden = false
        // A sheet's background.
        let material = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 500))
        material.rootViewController = UIHostingController(
            rootView: Color.clear.frame(width: 200, height: 100).background(.ultraThinMaterial))
        material.isHidden = false
        window.makeKeyAndVisible()

        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            host.view.layoutIfNeeded()
            _ = UIGraphicsImageRenderer(size: window.bounds.size).image { context in
                window.layer.render(in: context.cgContext)
            }
            require(probe.appeared && probe.drewCanvas, "UIKit content or Canvas did not draw")
            let image = ImageRenderer(content: Rectangle().fill(.red).frame(width: 24, height: 16)).cgImage
            require(image?.width == 24 && image?.height == 16, "ImageRenderer returned the wrong size")

            self.checkCentered(label, in: probe.labelFrame)

            let backdrop = self.descendants(of: material).first { "\(type(of: $0.layer))".contains("CABackdropLayer") }
            require(backdrop?.layer.filters?.isEmpty == false && backdrop?.bounds.size == CGSize(width: 200, height: 100),
                    "The material has no backdrop: \(backdrop.map { "\($0)" } ?? "nothing")")
            require(UIImage(systemName: "location") != nil, "The location symbol has no drawing")

            let views = self.descendants(of: window)
            guard let picker = views.compactMap({ $0 as? UISegmentedControl }).first else {
                require(false, "The UIKit picker did not mount")
                return
            }
            let actions = views.compactMap { ($0 as? UIButton)?.menu }.flatMap(\.children)
            require(actions.contains { $0.title == "Next" }, "The UIKit menu action was missing")
            picker.selectedSegmentIndex = 1
            picker.sendActions(for: .valueChanged)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                require(probe.selection == 1, "Picker selection did not update SwiftUI")
                require(probe.objectWillChange === probe.objectWillChange, "ObservableObject publisher identity changed")
                probe.objectWillChange.send()
                probe.caption = "Updated"
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    require(probe.renderedCaption == "Updated", "Manual ObservableObject change did not update SwiftUI")
                    self.checkCentered(label, in: probe.labelFrame)
                    print("SwiftUI UIKit smoke passed")
                    exit(0)
                }
            }
        }
        return true
    }

    private func checkCentered(_ label: UIWindow, in space: CGRect) {
        let text = descendants(of: label).first { "\(type(of: $0))".contains("CGDrawingView") }
        let middle = text.map { $0.convert(CGPoint(x: $0.bounds.midX, y: $0.bounds.midY), to: label) }
        require(middle.map { abs($0.x - space.midX) < 2 && abs($0.y - space.midY) < 2 } ?? false,
                "Centered text was drawn about \(middle.map { "\($0)" } ?? "nothing"), in \(space)")
    }

    private func descendants(of view: UIView) -> [UIView] {
        [view] + view.subviews.flatMap { descendants(of: $0) }
    }
}

@main struct Smoke {
    @MainActor static func main() {
        _ = UIApplicationMain(CommandLine.argc, CommandLine.unsafeArgv, nil, NSStringFromClass(Delegate.self))
    }
}
#endif
