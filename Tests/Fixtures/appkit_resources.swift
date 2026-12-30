// Build for macOS 14 or later. Pass a bundle path, an opaque color name
// and an image name. CotEditor 5.2.3 has "Accent Color" and "AppIcon".
import AppKit
import DeveloperToolsSupport

let arguments = CommandLine.arguments
guard arguments.count == 4, let bundle = Bundle(path: arguments[1]) else {
    fatalError("Expected a bundle path, color name and image name")
}
let color = NSColor(resource: ColorResource(name: arguments[2], bundle: bundle))
precondition(color.alphaComponent > 0)
let image = NSImage(resource: ImageResource(name: arguments[3], bundle: bundle))
precondition(image.isValid)
