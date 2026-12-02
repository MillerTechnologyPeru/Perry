import CPerryModelIO
import Glibc
import PerryObjCInterop
import SceneCore
import SceneModel
import struct FoundationEssentials.URL

// MDLAsset: top-level objects, which SceneModel's ModelAsset loads from and
// exports to OBJ, PLY, STL and USD files. A load adopts the engine's objects
// as peers, their buffers made by the asset's allocator; an export, a
// lookup or the bounds runs on an engine copy of the peers. The asset's
// resolver finds the files it names: a material library, and the images
// loadTextures reads.

@ObjCClass("MDLAsset")
open class MDLAsset: NSObject {
    var list: NSMutableArray = NSMutableArray.empty()
    var url: NSObject?
    var allocatorObject: NSObject = MDLMeshBufferDataAllocator()
    var descriptorObject: MDLVertexDescriptor?
    var frameIntervalValue: Double = 0
    var startTimeValue: Double = 0
    var endTimeValue: Double = 0
    var originalsObject: NSObject = MDLObjectContainer()
    var animationsObject: NSObject = MDLObjectContainer()
    /// What finds the files the asset names; a relative resolver of the asset until one is set.
    var resolverObject: NSObject?
    /// The engine's asset a load made, which keeps the packages (USDZ archives) its textures come from.
    var loaded: ModelAsset?

    @ObjCMethod("init") public required override init() { super.init() }

    @ObjCMethod("initWithBufferAllocator:") public init(bufferAllocator: NSObject?) {
        if let bufferAllocator { allocatorObject = bufferAllocator }
        super.init()
    }

    @ObjCMethod("initWithURL:") public init(url: NSObject?) {
        super.init()
        load(url, preserveTopology: false, error: nil)
    }

    @ObjCMethod("initWithURL:vertexDescriptor:bufferAllocator:")
    public init(url: NSObject?, vertexDescriptor: NSObject?, bufferAllocator: NSObject?) {
        if let bufferAllocator { allocatorObject = bufferAllocator }
        super.init()
        descriptorObject = vertexDescriptor.map { MDLVertexDescriptor(VertexDescriptor(object: $0)) }
        load(url, preserveTopology: false, error: nil)
    }

    @ObjCMethod("initWithURL:vertexDescriptor:bufferAllocator:preserveTopology:error:")
    public init(url: NSObject?, vertexDescriptor: NSObject?, bufferAllocator: NSObject?, preserveTopology: Bool,
                error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) {
        if let bufferAllocator { allocatorObject = bufferAllocator }
        super.init()
        descriptorObject = vertexDescriptor.map { MDLVertexDescriptor(VertexDescriptor(object: $0)) }
        load(url, preserveTopology: preserveTopology, error: error)
    }

    /// Loads a file's objects through the engine; an NSError in `error` if it can't.
    func load(_ url: NSObject?, preserveTopology: Bool, error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) {
        error?.pointee = nil
        self.url = url
        guard let location = URLs.engine(url) else {
            storeError(error, "No URL")
            return
        }
        do {
            let asset = try ModelAsset(url: location, vertexDescriptor: descriptorObject?.value,
                                       bufferAllocator: PeerAllocator(allocatorObject), preserveTopology: preserveTopology,
                                       resolver: PeerResolver(resolver()))
            loaded = asset
            for object in asset.objects { list.add(MDLObject.adopting(object)) }
            let animations = MDLObjectContainer()
            for animation in asset.animations.objects { animations.add(MDLObject.adopting(animation)) }
            animationsObject = animations
            (startTimeValue, endTimeValue, frameIntervalValue) = (asset.startTime, asset.endTime, asset.frameInterval)
        } catch let failure {
            modelIOWarning("cannot load \(location.path): \(failure)")
            storeError(error, "\(failure)", code: 1)
        }
    }

    @ObjCClassMethod("canImportFileExtension:") static func canImport(fileExtension: String?) -> Bool {
        fileExtension.map(ModelAsset.canImport(fileExtension:)) ?? false
    }

    @ObjCClassMethod("canExportFileExtension:") static func canExport(fileExtension: String?) -> Bool {
        fileExtension.map(ModelAsset.canExport(fileExtension:)) ?? false
    }

    /// Probes over the data source's region, on a grid of `density` to a unit of length, with no harmonics or cube maps,
    /// as Model I/O leaves them.
    @ObjCClassMethod("placeLightProbesWithDensity:heuristic:usingIrradianceDataSource:")
    static func placeLightProbes(density: Float, heuristic: Int, usingIrradianceDataSource dataSource: NSObject?) -> NSObject {
        guard let dataSource else { return NSArray.of([]) }
        let probes = ModelAsset.placeLightProbes(density: density, heuristic: ProbePlacement(rawValue: heuristic) ?? .uniformGrid,
                                                 dataSource: PeerIrradianceSource(dataSource))
        return NSArray.of(probes.map(MDLObject.adopting))
    }

    /// The engine's copy of the asset's objects, and the scene that maps them back to the peers.
    func engineAsset() -> (asset: ModelAsset, scene: EngineScene) {
        let asset = ModelAsset(bufferAllocator: PeerAllocator(allocatorObject))
        let scene = EngineScene()
        for object in objects { asset.add(scene.object(for: object)) }
        let animations = animationsObject.containerObjects().map { $0.unsafeCast(to: NSArray.self).elements } ?? []
        for case let animation as MDLObject in animations.map({ ObjCPeers.peer(of: $0.objcObject) }) {
            asset.animations.add(scene.object(for: animation))
        }
        (asset.startTime, asset.endTime, asset.frameInterval) = (startTimeValue, endTimeValue, frameIntervalValue)
        return (asset, scene)
    }

    @ObjCMethod("exportAssetToURL:") func export(to url: NSObject?) -> Bool { export(to: url, error: nil) }

    @ObjCMethod("exportAssetToURL:error:") func export(to url: NSObject?, error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Bool {
        error?.pointee = nil
        guard let location = URLs.engine(url) else {
            storeError(error, "No URL")
            return false
        }
        do {
            try engineAsset().asset.export(to: location)
            return true
        } catch let failure {
            storeError(error, "\(failure)", code: 1)
            return false
        }
    }

    @ObjCMethod("objectAtPath:") func object(atPath path: String?) -> MDLObject? {
        guard let path else { return nil }
        let (asset, scene) = engineAsset()
        return asset.object(atPath: path).flatMap { scene.peer(of: $0) }
    }

    var objects: [MDLObject] { list.elements.compactMap { ObjCPeers.peer(of: $0.objcObject) as? MDLObject } }

    @ObjCMethod("childObjectsOfClass:") func childObjects(of cls: ObjCClass?) -> NSObject {
        var found: [NSObject] = []
        func visit(_ object: NSObject) {
            if cls.map({ object.sendIsKind(of: $0) }) ?? true { found.append(object) }
            if let node = ObjCPeers.peer(of: object.objcObject) as? MDLObject { node.childObjects.forEach(visit) }
        }
        list.elements.forEach(visit)
        return NSArray.of(found)
    }

    /// The engine's bounds of every mesh, min 0 and max -1 without one.
    @ObjCMethod("boundingBoxAtTime:") func boundingBox(atTime time: Double) -> PerryMDLBoundingBox {
        PerryMDLBoundingBox(engineAsset().asset.boundingBox(at: time))
    }

    @ObjCMethod("boundingBox") func boundingBox() -> PerryMDLBoundingBox { boundingBox(atTime: 0) }

    @ObjCMethod("frameInterval") func frameInterval() -> Double { frameIntervalValue }
    @ObjCMethod("setFrameInterval:") func setFrameInterval(_ v: Double) { frameIntervalValue = v }
    @ObjCMethod("startTime") func startTime() -> Double { startTimeValue }
    @ObjCMethod("setStartTime:") func setStartTime(_ v: Double) { startTimeValue = v }
    @ObjCMethod("endTime") func endTime() -> Double { endTimeValue }
    @ObjCMethod("setEndTime:") func setEndTime(_ v: Double) { endTimeValue = v }
    @ObjCMethod("URL") func urlObject() -> NSObject? { url }
    @ObjCMethod("bufferAllocator") func bufferAllocator() -> NSObject { allocatorObject }
    @ObjCMethod("vertexDescriptor") func vertexDescriptor() -> MDLVertexDescriptor? { descriptorObject }
    @ObjCMethod("masters") func masters() -> NSObject { originalsObject }
    @ObjCMethod("setMasters:") func setMasters(_ v: NSObject?) { if let v { originalsObject = v } }
    @ObjCMethod("originals") func originals() -> NSObject { originalsObject }
    @ObjCMethod("setOriginals:") func setOriginals(_ v: NSObject?) { if let v { originalsObject = v } }
    @ObjCMethod("animations") func animations() -> NSObject { animationsObject }
    @ObjCMethod("setAnimations:") func setAnimations(_ v: NSObject?) { if let v { animationsObject = v } }
    @ObjCMethod("resolver") func resolver() -> NSObject {
        if let resolverObject { return resolverObject }
        let resolver = MDLRelativeAssetResolver()
        resolver.assetPeer = self
        resolverObject = resolver
        return resolver
    }

    @ObjCMethod("setResolver:") func setResolver(_ v: NSObject?) { resolverObject = v }

    /// The engine loads the images the materials name: first through the asset it loaded, whose packages hold a
    /// USDZ file's images, then through the peers' objects, which takes the materials of objects added since. A
    /// material's properties are the engine's, so what a load sets shows through their peers.
    @ObjCMethod("loadTextures") func loadTextures() {
        let resolver = PeerResolver(resolver())
        if let loaded {
            loaded.resolver = resolver
            loaded.loadTextures()
        }
        let asset = engineAsset().asset
        asset.resolver = resolver
        asset.loadTextures()
    }

    @ObjCMethod("addObject:") func add(_ object: NSObject?) { if let object { list.add(object) } }
    @ObjCMethod("removeObject:") func remove(_ object: NSObject?) { if let object { list.removeIdentical(object) } }
    @ObjCMethod("count") func count() -> UInt { list.count() }

    @ObjCMethod("objectAtIndexedSubscript:") func object(atIndexedSubscript index: UInt) -> NSObject? {
        index < list.count() ? list.object(at: index) : nil
    }

    @ObjCMethod("objectAtIndex:") func object(at index: UInt) -> NSObject? { object(atIndexedSubscript: index) }

    @ObjCMethod("countByEnumeratingWithState:objects:count:")
    func countByEnumerating(state: UnsafeMutableRawPointer?, objects: UnsafeMutableRawPointer?, count: UInt) -> UInt {
        list.sendCountByEnumerating(state: state, objects: objects, count: count)
    }

    @ObjCMethod("copyWithZone:") func copy(zone: UnsafeMutableRawPointer?) -> MDLAsset {
        let copy = MDLAsset(bufferAllocator: allocatorObject)
        copy.list = NSMutableArray.with(list.elements)
        copy.url = url
        copy.descriptorObject = descriptorObject
        (copy.resolverObject, copy.loaded) = (resolverObject, loaded)
        (copy.frameIntervalValue, copy.startTimeValue, copy.endTimeValue) = (frameIntervalValue, startTimeValue, endTimeValue)
        return copy
    }
}
