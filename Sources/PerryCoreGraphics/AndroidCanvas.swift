#if PERRY_ANDROID_CANVAS
import AndroidSilica

enum AndroidCanvas {
    static func probe() -> Bool { (try? AndroidCanvasRenderer(bitmap: Size(width: 1, height: 1))) != nil }
}
#endif
