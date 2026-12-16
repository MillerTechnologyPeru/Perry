import Glibc
import PerryAssetCatalog
import PerryObjCInterop

// NSDataAsset: a data set in an asset catalog, bytes the app keeps there
// (scripts, a JSON list) rather than loose in its bundle.

final class DataAssetState: ObjectState {
    var name = ""
    var contents: NSData?
    var type = "public.data"

    init() {}
}

@ObjCClass("NSDataAsset")
open class NSDataAsset: NSObject {
    static let states = StateTable<DataAssetState>()
    var state: DataAssetState { NSDataAsset.states[objcObject] }

    @ObjCMethod("dealloc")
    func dealloc() {
        NSDataAsset.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: NSDataAsset.objCClass.pointer)
    }

    @ObjCMethod("initWithName:")
    func initialize(name: String) -> Self? { load(name, in: NSBundle.main()) }

    @ObjCMethod("initWithName:bundle:")
    func initialize(name: String, bundle: NSBundle?) -> Self? { load(name, in: bundle ?? NSBundle.main()) }

    private func load(_ name: String, in bundle: NSBundle) -> Self? {
        let catalog = bundle === NSBundle.main() ? AssetCatalog.main : AssetCatalog.catalog(in: bundle)
        // Catalyst's are the Mac's, idiom 7 in catalogs; the iPad's 2, the
        // phone's 1.
        let idiom: UInt16 = MainProgram.idiom == 5 ? 7 : MainProgram.idiom == 1 ? 2 : 1
        if let (bytes, type) = catalog?.data(named: name, idiom: idiom) {
            state.name = name
            state.contents = bytes.withUnsafeBytes { NSData.make(bytes: $0.baseAddress, length: UInt($0.count)) }
            state.type = type ?? "public.data"
            return self
        }
        // One Scripts/extract-assets.sh decoded on a Mac.
        guard let file = catalog?.extractedDataFile(named: name), let data = NSData.contents(ofFile: file) else {
            if getenv("PERRY_UIKIT_IMAGE_TRACE") != nil { uikitWarning("NSDataAsset: no data set named \(name) in \(bundle.bundlePath())") }
            return nil
        }
        if getenv("PERRY_UIKIT_IMAGE_TRACE") != nil { uikitWarning("NSDataAsset: \(name) from \(file)") }
        state.name = name
        state.contents = data
        return self
    }

    @ObjCMethod("name") func name() -> String { state.name }
    @ObjCMethod("data") func data() -> NSData? { state.contents }
    @ObjCMethod("typeIdentifier") func typeIdentifier() -> String { state.type }
}
