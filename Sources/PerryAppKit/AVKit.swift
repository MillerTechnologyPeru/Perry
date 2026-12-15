import CPerryGeometry
import PerryObjCInterop

// A Mac app's AVKit, which AppKit's provider is: AVRoutePickerView, the
// button that lists AirPlay's devices. Perry finds no devices but this
// computer's own output, so the button has nothing to pick from: it is a
// view that draws nothing, keeping what the app sets on it.

@ObjCClass("AVRoutePickerView")
open class AVRoutePickerView: NSView {
    var bordered = true
    var delegate: NSObject?
    var player: NSObject?
    var prioritizesVideoDevices = false
    var buttonColors: [Int: NSObject] = [:]

    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) { super.init(coder: coder) }

    public required init() { super.init() }

    @ObjCMethod("initWithFrame:")
    public required init(frame: CGRect) { super.init(frame: frame) }

    @ObjCMethod("isRoutePickerButtonBordered") func isRoutePickerButtonBordered() -> Bool { bordered }
    @ObjCMethod("setRoutePickerButtonBordered:") func setRoutePickerButtonBordered(_ value: Bool) { bordered = value }
    @ObjCMethod("delegate") func routePickerDelegate() -> NSObject? { delegate }
    @ObjCMethod("setDelegate:") func setRoutePickerDelegate(_ value: NSObject?) { delegate = value }
    @ObjCMethod("player") func routePickerPlayer() -> NSObject? { player }
    @ObjCMethod("setPlayer:") func setRoutePickerPlayer(_ value: NSObject?) { player = value }
    @ObjCMethod("prioritizesVideoDevices") func routePickerPrioritizesVideoDevices() -> Bool { prioritizesVideoDevices }
    @ObjCMethod("setPrioritizesVideoDevices:") func setRoutePickerPrioritizesVideoDevices(_ value: Bool) { prioritizesVideoDevices = value }

    /// The button's color in a state (normal 0, active 1).
    @ObjCMethod("routePickerButtonColorForState:")
    func routePickerButtonColor(forState state: Int) -> NSObject? { buttonColors[state] }

    @ObjCMethod("setRoutePickerButtonColor:forState:")
    func setRoutePickerButtonColor(_ color: NSObject?, forState state: Int) { buttonColors[state] = color }
}
