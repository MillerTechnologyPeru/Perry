#if PERRY_ANDROID_CANVAS
import AndroidSilica
import Glibc
import SwiftJava
import SwiftJavaJNICore

/// AndroidKit's renderer, which draws with android.graphics.Canvas through swift-java.
enum AndroidCanvas {
    /// Draws a red square into a bitmap and reads a pixel back, to show on a device that the JVM is reachable
    /// from this library and the renderer works. Writes the answer to stderr, which is logcat.
    static func probe() {
        func say(_ text: String) { "perry: AndroidCanvas: \(text)\n".withCString { _ = write(2, $0, strlen($0)) } }
        do {
            let jvm = try JavaVirtualMachine.shared()
            _ = try jvm.environment()
            let renderer = try AndroidCanvasRenderer(bitmap: Size(width: 8, height: 8))
            renderer.setFillColor(Color(red: 1, green: 0, blue: 0, alpha: 1))
            renderer.fill(Path(Rect(x: 0, y: 0, width: 8, height: 8)), rule: .winding)
            guard let image = renderer.makeImage() else { return say("no image") }
            let pixel = image.data.prefix(4).map { String($0) }.joined(separator: ",")
            say("rendered \(image.width)x\(image.height), first pixel RGBA \(pixel)")
        } catch {
            say("failed: \(error)")
        }
    }
}
#endif
