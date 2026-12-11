import CPerryCarbon
import GraphiteCore
import GraphiteText
import Synchronization

// The font a QuickDraw font number draws in. The Mac's classic numbers (3 is
// Geneva) are the installed family of that name, or the one most like it. A
// number the Font Manager gave a font, activated or found by name, is that
// font. With no font to be had, text is in Graphite's built-in one.

/// The font files of the system's font folders.
let fontFinder = FontFinder()

/// The classic families, each drawn in the installed family of its name or
/// the one most like it.
let installed = FontRegistry(lookUp: fontFinder.lookUp)

/// A registry for each of the Font Manager's own fonts asked for so far.
private let numbered = Mutex<[Int16: FontRegistry]>([:])

/// The registry `family` is drawn from.
func fontRegistry(family: Int16) -> FontRegistry {
    numbered.withLock { cache in
        if let registry = cache[family] { return registry }
        var data: UnsafePointer<UInt8>?
        var length = 0
        var index: Int32 = 0
        guard carbon_font_data(family, &data, &length, &index), let data,
              let face = try? FreeTypeFace(data: UnsafeRawBufferPointer(start: data, count: length), index: Int(index))
        else { return installed }
        let registry = FontRegistry()
        registry.register(face, number: family)
        cache[family] = registry
        return registry
    }
}

/// GetFNum: a family's number by its name; 0 for a name with no font.
@c(_GetFNum)
public func GetFNum(_ name: UnsafePointer<UInt8>?, _ family: UnsafeMutablePointer<Int16>?) {
    guard let family else { return }
    family.pointee = 0
    guard let name else { return }
    let wanted = MacRoman.decode(UnsafeBufferPointer(start: name + 1, count: Int(name.pointee)))
    family.pointee = installed.number(of: wanted) ?? wanted.withCString { carbon_family_number($0) }
}

/// The name of a classic font number, as a Pascal string; empty for another.
@c @implementation
public func carbon_classic_font_name(_ family: Int16, _ name: UnsafeMutablePointer<UInt8>?) {
    guard let name else { return }
    let bytes = (installed.name(of: family) ?? "").utf8.prefix(255)
    name[0] = UInt8(bytes.count)
    for (offset, byte) in bytes.enumerated() { name[offset + 1] = byte }
}
