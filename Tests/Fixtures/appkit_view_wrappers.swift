// Build for macOS 13.3 or later with -parse-as-library.
import AppKit

@MainActor private final class Controller: NSViewController {
    @ViewLoading var label: String
    @ViewLoading var number: Int
    @ViewLoading var optional: Int? = nil
    var loads = 0

    override func loadView() {
        loads += 1
        view = NSView()
        label = "Loaded"
    }
}

@MainActor private final class MeasuringView: NSView {
    @Invalidating(.display, .intrinsicContentSize) var count = 0
    var measurements: [Int] = []

    override func invalidateIntrinsicContentSize() {
        if needsDisplay { measurements.append(count) }
    }
}

@main struct ViewWrappers {
    @MainActor static func main() {
        let controller = Controller(nibName: nil, bundle: nil)
        controller.number = 42
        precondition(controller.loads == 0)
        precondition(controller.number == 42 && controller.label == "Loaded")
        precondition(controller.optional == nil && controller.loads == 1)

        let view = MeasuringView()
        view.needsDisplay = false
        view.count = 0
        precondition(!view.needsDisplay && view.measurements.isEmpty)
        view.count += 1
        precondition(view.needsDisplay && view.measurements == [1])
    }
}
