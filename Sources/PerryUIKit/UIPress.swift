import CPerryGeometry
import PerryObjCInterop

// UIPress, a physical button press (a remote's, a game controller's or a
// key's), and UITransformEvent, a trackpad's pinch, rotation and pan.
// Nothing here produces either yet: keys go through UIKeyCommand and text
// input, and no trackpad gestures arrive. Both answer as Darwin's do for a
// press or transform with no source.

/// UIPressPhase: began 0, changed 1, stationary 2, ended 3, cancelled 4.
/// UIPressType: up arrow 0, down arrow 1, left arrow 2, right arrow 3,
/// select 4, menu 5, play/pause 6.
@ObjCClass("UIPress")
open class UIPress: NSObject {
    var time = 0.0
    var pressPhase = 0
    var pressType = 0
    var pressWindow: NSObject?
    var pressResponder: NSObject?
    var recognizers: [NSObject] = []
    var pressForce: CGFloat = 0
    var pressKey: NSObject?

    @ObjCMethod("init") public required override init() { super.init() }

    @ObjCMethod("timestamp") func timestamp() -> Double { time }
    @ObjCMethod("phase") func phase() -> Int { pressPhase }
    @ObjCMethod("type") func type() -> Int { pressType }
    @ObjCMethod("window") func window() -> NSObject? { pressWindow }
    @ObjCMethod("responder") func responder() -> NSObject? { pressResponder }
    @ObjCMethod("gestureRecognizers") func gestureRecognizers() -> NSMutableArray { NSMutableArray.of(recognizers) }
    /// 0 or 1 for digital buttons, as Darwin's.
    @ObjCMethod("force") func force() -> CGFloat { pressForce }
    @ObjCMethod("key") func key() -> NSObject? { pressKey }
}

/// UIEventTypeTransform (10), whose subtype is none (0); its phase is
/// UITouchPhase's.
@ObjCClass("UITransformEvent")
open class UITransformEvent: UIEvent {
    @ObjCMethod("type") override func type() -> Int { 10 }
    @ObjCMethod("phase") func phase() -> Int { 0 }
    /// Radians, positive clockwise.
    @ObjCMethod("rotation") func rotation() -> CGFloat { 0 }
    @ObjCMethod("scale") func scale() -> CGFloat { 1 }
    @ObjCMethod("translation") func translation() -> CGPoint { CGPoint(x: 0, y: 0) }
    @ObjCMethod("transform") func transform() -> CGAffineTransform { .identity }
    @ObjCMethod("locationInView:") func location(in view: NSObject?) -> CGPoint { CGPoint(x: 0, y: 0) }
}
