@_spi(Resources) import DeveloperToolsSupport
import Foundation

// These allocating initializers can return existing catalog objects.
// Match Swift's consuming resource argument and metatype context.
@available(macOS 14, *)
extension NSColor {
    @_silgen_name("$sSo7NSColorC6AppKitE8resourceAB21DeveloperToolsSupport13ColorResourceV_tcfC")
    public static func _perryColor(resource: __owned ColorResource) -> NSColor {
        guard let color = NSColor(named: resource.name, bundle: resource.bundle) else {
            fatalError("No color named '\(resource.name)' in \(resource.bundle)")
        }
        return color
    }
}

@available(macOS 14, *)
extension NSImage {
    @_silgen_name("$sSo7NSImageC6AppKitE8resourceAB21DeveloperToolsSupport13ImageResourceV_tcfC")
    public static func _perryImage(resource: __owned ImageResource) -> NSImage {
        guard let image = resource.bundle.image(forResource: NSImage.Name(resource.name)) else {
            fatalError("No image named '\(resource.name)' in \(resource.bundle)")
        }
        return image
    }
}
