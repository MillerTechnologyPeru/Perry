import CPerryModelIO
import PerryObjCInterop
import SceneModel
import struct FoundationEssentials.URL

// Asset resolvers: what finds the files an asset names (an OBJ file's
// materials, their images). Model I/O's three answer as Apple's do, which
// check no file: a relative resolver joins a name to the asset's directory, a
// path resolver to its path, and a bundle resolver asks its bundle. The engine
// reaches any resolver, Perry's or an app's, through its messages.

@ObjCClass("MDLRelativeAssetResolver")
open class MDLRelativeAssetResolver: NSObject {
    weak var assetPeer: MDLAsset?

    @ObjCMethod("init") public required override init() { super.init() }

    @ObjCMethod("initWithAsset:") public init(asset: NSObject?) {
        assetPeer = asset.flatMap { ObjCPeers.peer(of: $0.objcObject) as? MDLAsset }
        super.init()
    }

    @ObjCMethod("asset") func asset() -> MDLAsset? { assetPeer }
    @ObjCMethod("setAsset:") func setAsset(_ v: NSObject?) { assetPeer = v.flatMap { ObjCPeers.peer(of: $0.objcObject) as? MDLAsset } }

    /// The asset's directory, without the trailing slash; nil if the asset has no file URL.
    private var directory: String? {
        guard let path = assetPeer?.url?.unsafeCast(to: NSURL.self).path(), let slash = path.lastIndex(of: "/") else { return nil }
        return String(path[..<slash])
    }

    /// Model I/O resolves any name of an asset with a URL, and none without one.
    @ObjCMethod("canResolveAssetNamed:") func canResolve(named name: String?) -> Bool { directory != nil }

    /// An absolute path as it is; another name in the asset's directory, whether or not the file is there.
    @ObjCMethod("resolveAssetNamed:") func resolve(named name: String?) -> NSObject? {
        let name = name ?? ""
        if name.hasPrefix("/") { return NSURL.file(path: name) }
        return directory.map { NSURL.file(path: $0 + "/" + name) }
    }
}

@ObjCClass("MDLPathAssetResolver")
open class MDLPathAssetResolver: NSObject {
    var pathValue: String = ""

    @ObjCMethod("init") public required override init() { super.init() }

    @ObjCMethod("initWithPath:") public init(path: String?) {
        pathValue = path ?? ""
        super.init()
    }

    @ObjCMethod("path") func path() -> String { pathValue }
    @ObjCMethod("setPath:") func setPath(_ v: String?) { pathValue = v ?? "" }

    @ObjCMethod("canResolveAssetNamed:") func canResolve(named name: String?) -> Bool { true }

    /// The name joined to the path, an absolute name too, whether or not the file is there.
    @ObjCMethod("resolveAssetNamed:") func resolve(named name: String?) -> NSObject? {
        NSURL.file(path: pathValue + "/" + (name ?? ""))
    }
}

/// Model I/O's bundle resolver takes an NSBundle, though it's declared with a path, finds a name with
/// -URLForResource:withExtension:, and says it can resolve none.
@ObjCClass("MDLBundleAssetResolver")
open class MDLBundleAssetResolver: NSObject {
    var bundle: NSObject?

    @ObjCMethod("init") public required override init() { super.init() }

    @ObjCMethod("initWithBundle:") public init(bundle: NSObject?) {
        self.bundle = bundle
        super.init()
    }

    @ObjCMethod("path") func path() -> String? { nil }
    @ObjCMethod("setPath:") func setPath(_ v: String?) {}

    @ObjCMethod("canResolveAssetNamed:") func canResolve(named name: String?) -> Bool { false }

    @ObjCMethod("resolveAssetNamed:") func resolve(named name: String?) -> NSObject? {
        guard let name, let bundle = bundle?.unsafeCast(to: NSBundle.self) else { return nil }
        return bundle.url(forResource: name, withExtension: nil)
    }
}

/// Any resolver object as the engine's.
final class PeerResolver: ModelAssetResolver {
    let object: NSObject

    init(_ object: NSObject) { self.object = object }

    func canResolve(name: String) -> Bool { object.sendCanResolveAssetNamed(name) }
    func resolve(name: String) -> URL? { URLs.engine(object.sendResolveAssetNamed(name)) }
}

extension NSObject {
    @ObjCMethod("canResolveAssetNamed:") func sendCanResolveAssetNamed(_ name: String) -> Bool
    @ObjCMethod("resolveAssetNamed:") func sendResolveAssetNamed(_ name: String) -> NSObject?
}
