import PerryObjCInterop

// AVRouteDetector, which tells whether there are AirPlay devices to play
// to besides this computer's own output. Perry finds none, so it never
// detects more than one route and never posts its change notification.

@ObjCClass("AVRouteDetector")
open class AVRouteDetector: NSObject {
    var detectionEnabled = false
    var detectsCustomRoutes = false

    @ObjCMethod("init") public required override init() { super.init() }

    @ObjCMethod("isRouteDetectionEnabled") func isRouteDetectionEnabled() -> Bool { detectionEnabled }
    @ObjCMethod("setRouteDetectionEnabled:") func setRouteDetectionEnabled(_ value: Bool) { detectionEnabled = value }
    @ObjCMethod("multipleRoutesDetected") func multipleRoutesDetected() -> Bool { false }
    @ObjCMethod("detectsCustomRoutes") func routeDetectorDetectsCustomRoutes() -> Bool { detectsCustomRoutes }
    @ObjCMethod("setDetectsCustomRoutes:") func setRouteDetectorDetectsCustomRoutes(_ value: Bool) { detectsCustomRoutes = value }
}

@ObjCConstants
enum RouteDetectorConstants {
    static let AVRouteDetectorMultipleRoutesDetectedDidChangeNotification = "AVRouteDetectorMultipleRoutesDetectedDidChangeNotification"
}
