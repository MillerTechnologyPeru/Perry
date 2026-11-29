import CPerryGeometry
import Glibc
import PerryObjCInterop

// SKTextureAtlas: textures by name from one or more pictures. Xcode compiles a "Name.atlas" folder of pictures into
// "Name.atlasc": pages of them packed together and a property list of where each is ("images": a page's "path" and
// its "subimages", each a "name" and a "textureRect" in the page's pixels, from its top left, turned a quarter
// clockwise when "textureRotated"), which is read here as swift-sprite reads it (github.com/PureSwift/swift-sprite,
// MIT). A folder that was not compiled is its pictures, one a texture. A texture is named by its file's name without
// its scale ("hero@2x.png" is "hero.png"), and found by that or without its extension. Pictures trimmed of their
// transparent edges are their trimmed parts.

final class SKTextureAtlasState: ObjectState {
    var textures: [String: SKTexture] = [:]
}

@ObjCClass("SKTextureAtlas")
open class SKTextureAtlas: NSObject {
    static let states = StateTable<SKTextureAtlasState>()
    var atlas: SKTextureAtlasState { SKTextureAtlas.states[objcObject] }

    @ObjCMethod("dealloc")
    func dealloc() {
        SKTextureAtlas.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: SKTextureAtlas.objCClass.pointer)
    }

    /// Atlases read, by name: one is read once.
    nonisolated(unsafe) private static var named: [String: SKTextureAtlas] = [:]

    @ObjCClassMethod("atlasNamed:")
    static func atlas(_ cls: ObjCClass, named name: String) -> SKTextureAtlas {
        if let known = named[name] { return known }
        let made = cls.object.allocated().unsafeCast(to: SKTextureAtlas.self)
        made.atlas.textures = SKTextureAtlas.read(name)
        if made.atlas.textures.isEmpty { SKActions.trace("no texture atlas \(name)") }
        named[name] = made
        return made
    }

    /// An atlas of pictures by name (UIImages or NSImages, or their paths).
    @ObjCClassMethod("atlasWithDictionary:")
    static func atlas(_ cls: ObjCClass, dictionary: NSDictionary) -> SKTextureAtlas {
        let made = cls.object.allocated().unsafeCast(to: SKTextureAtlas.self)
        for key in dictionary.keys() {
            guard let value = dictionary.object(forKey: key) else { continue }
            let image = value.responds(to: "UTF8String") ? Platform.image(contentsOfFile: value.stringValue) : value
            made.atlas.textures[textureName(key)] = SKTexture.texture(SKTexture.objCClass, image: image)
        }
        return made
    }

    /// By its name, with or without its extension.
    @ObjCMethod("textureNamed:")
    func texture(named name: String) -> SKTexture {
        let key = SKTextureAtlas.textureName(name)
        if let found = atlas.textures[key] { return found }
        let bare = SKTextureAtlas.withoutExtension(key)
        return atlas.textures.first { SKTextureAtlas.withoutExtension($0.key) == bare }?.value ?? SKTexture.make(SKTexture.objCClass, image: nil)
    }

    @ObjCMethod("textureNames") func textureNames() -> NSObject {
        NSMutableArray.of(atlas.textures.keys.sorted().map { NSObject(objCReturnValue: $0.objCReturnValue()) })
    }

    /// Its pictures are read already: the handler is called now.
    @ObjCMethod("preloadWithCompletionHandler:")
    func preload(completionHandler handler: ObjCBlock?) { SKTextureAtlas.call(handler) }

    @ObjCClassMethod("preloadTextureAtlases:withCompletionHandler:")
    static func preload(_ cls: ObjCClass, textureAtlases: NSArray?, withCompletionHandler handler: ObjCBlock?) { call(handler) }

    /// Reads the atlases now; the handler is given none it lacks, and them.
    @ObjCClassMethod("preloadTextureAtlasesNamed:withCompletionHandler:")
    static func preload(_ cls: ObjCClass, textureAtlasesNamed names: NSArray?, withCompletionHandler handler: ObjCBlock?) {
        let atlases = (names?.elements ?? []).filter { $0.responds(to: "UTF8String") }.map { atlas(cls, named: $0.stringValue) }
        guard let handler else { return }
        typealias Invoke = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void
        handler.function(as: Invoke.self)(handler.object, nil, NSMutableArray.of(atlases).objcObject)
    }

    private static func call(_ handler: ObjCBlock?) {
        guard let handler else { return }
        typealias Invoke = @convention(c) (UnsafeMutableRawPointer) -> Void
        handler.function(as: Invoke.self)(handler.object)
    }

    /// A texture's name for a picture's file name: without its scale ("@2x").
    static func textureName(_ file: String) -> String {
        var name = withoutExtension(file)
        let suffix = file.dropFirst(name.count)
        if name.count > 3, name.hasSuffix("x"), name[name.index(name.endIndex, offsetBy: -3)] == "@",
           name[name.index(name.endIndex, offsetBy: -2)].isNumber {
            name.removeLast(3)
        }
        return name + suffix
    }

    /// A name without a picture's extension.
    static func withoutExtension(_ file: String) -> String {
        guard let dot = file.lastIndex(of: "."), ["png", "jpg", "jpeg"].contains(file[file.index(after: dot)...].lowercased()) else { return file }
        return String(file[..<dot])
    }

    // MARK: Reading

    /// The textures of the atlas `name` in the main bundle: compiled, else a folder of pictures.
    static func read(_ name: String) -> [String: SKTexture] {
        guard let base = NSBundle.main().resourcePath() else { return [:] }
        let compiled = "\(base)/\(name).atlasc"
        if let plist = files(in: compiled).first(where: { $0.hasSuffix(".plist") }), let bytes = SCNFile.read("\(compiled)/\(plist)") {
            return readCompiled(bytes, directory: compiled)
        }
        let folder = "\(base)/\(name).atlas"
        var textures: [String: SKTexture] = [:]
        // A picture of the main screen's scale first, as a picture of a name is chosen.
        let scale = Int(Platform.screenScale.rounded())
        for file in files(in: folder).sorted() where withoutExtension(file) != file {
            let key = textureName(file)
            let preferred = scale > 1 ? file.contains("@\(scale)x") : !file.contains("@")
            guard textures[key] == nil || preferred else { continue }
            textures[key] = SKTexture.texture(SKTexture.objCClass, image: Platform.image(contentsOfFile: "\(folder)/\(file)"))
        }
        return textures
    }

    /// A compiled atlas's property list: its pages, and where each texture is on its page.
    private static func readCompiled(_ bytes: [UInt8], directory: String) -> [String: SKTexture] {
        guard let root = KeyedNib.parse(bytes) ?? PropertyLists.xml(bytes), case .dictionary(let top) = root,
              case .array(let images)? = top["images"] else { return [:] }
        var textures: [String: SKTexture] = [:]
        for case .dictionary(let page) in images {
            guard case .string(let path)? = page["path"], case .array(let subimages)? = page["subimages"],
                  let image = Platform.image(contentsOfFile: "\(directory)/\(path)"), let picture = Platform.cgImage(image) else { continue }
            let scale = max(Platform.scale(image), 1)
            let width = CGFloat(CG.imageGetWidth(picture)), height = CGFloat(CG.imageGetHeight(picture))
            guard width > 0, height > 0 else { continue }
            for case .dictionary(let subimage) in subimages {
                guard case .string(let name)? = subimage["name"], case .string(let rectText)? = subimage["textureRect"] else { continue }
                let r = numbers(rectText)
                guard r.count == 4 else { continue }
                var rotated = false
                if case .bool(let value)? = subimage["textureRotated"] { rotated = value }
                // In the page's pixels from its top left; a turned picture takes its height across.
                let w = rotated ? r[3] : r[2], h = rotated ? r[2] : r[3]
                let texture = SKTexture.make(SKTexture.objCClass, image: picture)
                texture.state.rect = CGRect(x: r[0] / width, y: 1 - (r[1] + h) / height, width: w / width, height: h / height)
                texture.state.rotated = rotated
                texture.state.scale = scale
                textures[textureName(name)] = texture
            }
        }
        return textures
    }

    private static func numbers(_ text: String) -> [CGFloat] {
        text.split(whereSeparator: { !"0123456789.-eE".contains($0) }).compactMap { Double($0) }.map { CGFloat($0) }
    }

    private static func files(in directory: String) -> [String] {
        guard let handle = opendir(directory) else { return [] }
        defer { closedir(handle) }
        var names: [String] = []
        while let entry = readdir(handle) {
            let name = withUnsafeBytes(of: entry.pointee.d_name) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
            if !name.hasPrefix(".") { names.append(name) }
        }
        return names
    }
}

/// XML property lists, as an atlas compiled by an older Xcode keeps its description: dictionaries, arrays,
/// strings, numbers and Booleans.
enum PropertyLists {
    static func xml(_ bytes: [UInt8]) -> KeyedNib.Plist? {
        let text = String(decoding: bytes, as: UTF8.self)
        var index = text.startIndex
        func skip() { while index < text.endIndex, text[index].isWhitespace { index = text.index(after: index) } }
        func tag() -> String? {
            skip()
            guard index < text.endIndex, text[index] == "<", let close = text[index...].firstIndex(of: ">") else { return nil }
            let name = String(text[text.index(after: index)..<close])
            index = text.index(after: close)
            return name
        }
        func content(until end: String) -> String {
            let closing = "</\(end)>"
            var at = index
            while at < text.endIndex, !text[at...].hasPrefix(closing) { at = text.index(after: at) }
            guard at < text.endIndex else { return "" }
            let value = String(text[index..<at])
            index = text.index(at, offsetBy: closing.count)
            return unescape(value)
        }
        func value(_ opening: String) -> KeyedNib.Plist? {
            switch opening {
            case "dict":
                var entries: [String: KeyedNib.Plist] = [:]
                while let next = tag(), next != "/dict" {
                    guard next == "key" else { return nil }
                    let key = content(until: "key")
                    guard let open = tag(), let parsed = value(open) else { return nil }
                    entries[key] = parsed
                }
                return .dictionary(entries)
            case "array":
                var items: [KeyedNib.Plist] = []
                while let next = tag(), next != "/array" {
                    guard let parsed = value(next) else { return nil }
                    items.append(parsed)
                }
                return .array(items)
            case "dict/", "array/": return opening == "dict/" ? .dictionary([:]) : .array([])
            case "string": return .string(content(until: "string"))
            case "integer": return .integer(Int64(content(until: "integer").filter { !$0.isWhitespace }) ?? 0)
            case "real": return .real(Double(content(until: "real").filter { !$0.isWhitespace }) ?? 0)
            case "true/": return .bool(true)
            case "false/": return .bool(false)
            default: return nil
            }
        }
        while let opening = tag() {
            if opening.hasPrefix("?") || opening.hasPrefix("!") || opening.hasPrefix("plist") { continue }
            return value(opening)
        }
        return nil
    }

    /// Text with XML's escapes for <, > and & undone.
    private static func unescape(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var result = "", rest = Substring(text)
        while let amp = rest.firstIndex(of: "&") {
            result += rest[..<amp]
            rest = rest[amp...]
            if let (escape, character) = [("&lt;", "<"), ("&gt;", ">"), ("&amp;", "&"), ("&quot;", "\""), ("&apos;", "'")].first(where: { rest.hasPrefix($0.0) }) {
                result += character
                rest = rest.dropFirst(escape.count)
            } else {
                result += "&"
                rest = rest.dropFirst()
            }
        }
        return result + rest
    }
}
