import PerryAssetCatalog
import PerryObjCInterop

// NSDataAsset: a data set in an asset catalog, bytes the app keeps there
// (scripts, a JSON list) rather than loose in its bundle.

@ObjCClass("NSDataAsset")
open class NSDataAsset: NSObject {
    private var name = ""
    private var contents: NSObject?
    private var type = "public.data"

    @ObjCMethod("initWithName:")
    public init?(name: String?) {
        super.init()
        guard load(name, in: NSBundle.main()) else { return nil }
    }

    /// In the bundle given, the main bundle when none is.
    @ObjCMethod("initWithName:bundle:")
    public init?(name: String?, bundle: NSObject?) {
        super.init()
        guard load(name, in: bundle ?? NSBundle.main()) else { return nil }
    }

    private func load(_ name: String?, in bundle: NSObject) -> Bool {
        // The Mac's renditions are idiom 7 in catalogs.
        guard let name, let resources = Send.object(bundle.objcObject, "resourcePath").map(String.init(objCArgument:)),
              let (bytes, type) = AppKitAssets.catalog(resources: resources)?.data(named: name, idiom: 7) else { return false }
        self.name = name
        contents = bytes.withUnsafeBytes { NSData.make(bytes: $0.baseAddress, length: UInt($0.count)) }
        if let type { self.type = type }
        return true
    }

    @ObjCMethod("name") func assetName() -> String { name }
    @ObjCMethod("data") func data() -> NSObject? { contents }
    @ObjCMethod("typeIdentifier") func typeIdentifier() -> String { type }
}
