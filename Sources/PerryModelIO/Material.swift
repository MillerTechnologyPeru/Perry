import CPerryModelIO
import Glibc
import PerryObjCInterop
import SceneCore
import SceneModel
import struct FoundationEssentials.URL

// Materials: MDLMaterialProperty, MDLScatteringFunction and its physically
// plausible kind, the texture sampler and filter, and MDLMaterial. Each peer
// holds SceneModel's object, which keeps the values and Model I/O's rules
// (what a function starts a material with, what setting a value does to the
// type); a registry gives each engine object one peer, so an app gets the
// same object back.

/// The peer of each engine object, while the peer lives.
final class PeerRegistry<Peer: AnyObject> {
    private final class Entry { weak var peer: Peer?; init(_ peer: Peer) { self.peer = peer } }
    private var entries: [ObjectIdentifier: Entry] = [:]

    /// The live peer of `engine`, else a new one from `make`, registered.
    func peer<Engine: AnyObject>(of engine: Engine, holds: (Peer) -> Engine, make: () -> Peer) -> Peer {
        if let peer = entries[ObjectIdentifier(engine)]?.peer, holds(peer) === engine { return peer }
        let peer = make()
        register(peer, for: engine)
        return peer
    }

    func register<Engine: AnyObject>(_ peer: Peer, for engine: Engine) {
        if entries.count > 4096 { entries = entries.filter { $0.value.peer != nil } }
        entries[ObjectIdentifier(engine)] = Entry(peer)
    }
}

/// CoreGraphics' colors, through its functions.
enum Colors {
    typealias Retain = @convention(c) (UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?
    typealias Release = @convention(c) (UnsafeMutableRawPointer?) -> Void

    nonisolated(unsafe) static let retainFunction: Retain? = Runtime.lookup?(
        "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", "_CGColorRetain").map { unsafeBitCast($0, to: Retain.self) }
    nonisolated(unsafe) static let releaseFunction: Release? = Runtime.lookup?(
        "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", "_CGColorRelease").map { unsafeBitCast($0, to: Release.self) }

    /// A new sRGB color, +1.
    static func make(_ c: SIMD4<Float>) -> UnsafeMutableRawPointer? {
        Runtime.colorFunctions?.create(Double(c.x), Double(c.y), Double(c.z), Double(c.w))
    }

    /// A color's components, as RGBA.
    static func components(_ color: UnsafeMutableRawPointer) -> SIMD4<Float>? {
        guard let functions = Runtime.colorFunctions, let values = functions.components(color) else { return nil }
        switch functions.count(color) {
        case 2: return SIMD4(Float(values[0]), Float(values[0]), Float(values[0]), Float(values[1]))
        case 4...: return SIMD4(Float(values[0]), Float(values[1]), Float(values[2]), Float(values[3]))
        default: return nil
        }
    }
}

/// URLs between Foundation's objects and FoundationEssentials' values.
enum URLs {
    static func engine(_ object: NSObject?) -> URL? {
        guard let url = object?.unsafeCast(to: NSURL.self) else { return nil }
        if url.isFileURL(), let path = url.path() { return URL(fileURLWithPath: path) }
        return url.absoluteString().flatMap { URL(string: $0) }
    }

    static func object(_ url: URL?) -> NSObject? {
        guard let url else { return nil }
        return url.isFileURL ? NSURL.file(path: url.path) : NSURL.make(string: url.absoluteString)
    }
}

@ObjCClass("MDLMaterialProperty")
open class MDLMaterialProperty: NSObject {
    var engine: ModelMaterialProperty = ModelMaterialProperty(name: "", semantic: .baseColor)
    /// The app's URL and sampler objects, returned as given.
    var urlObject: NSObject?
    var samplerObject: NSObject?
    /// The engine sampler that stood for `samplerObject` when it was set: while the engine's is that one, the
    /// property hands back the app's object.
    var samplerEngine: ModelTextureSampler?
    /// The CGColor, +1, made from the engine's color when first asked for.
    var colorObject: UnsafeMutableRawPointer?

    nonisolated(unsafe) static let registry = PeerRegistry<MDLMaterialProperty>()

    /// The one peer of an engine property.
    static func peer(of engine: ModelMaterialProperty) -> MDLMaterialProperty {
        registry.peer(of: engine, holds: \.engine) { MDLMaterialProperty(engine) }
    }

    @ObjCMethod("init") public required override init() {
        super.init()
        registered()
    }

    init(_ engine: ModelMaterialProperty) {
        self.engine = engine
        super.init()
    }

    /// A new property of `engine`, registered as its peer.
    private func registered() { Self.registry.register(self, for: engine) }

    static func semantic(_ value: UInt) -> MaterialSemantic { MaterialSemantic(rawValue: value) }

    @ObjCMethod("initWithName:semantic:") public init(name: String?, semantic: UInt) {
        engine = ModelMaterialProperty(name: name ?? "", semantic: Self.semantic(semantic))
        super.init()
        registered()
    }

    @ObjCMethod("initWithName:semantic:float:") public init(name: String?, semantic: UInt, float: Float) {
        engine = ModelMaterialProperty(name: name ?? "", semantic: Self.semantic(semantic), float: float)
        super.init()
        registered()
    }

    @ObjCMethod("initWithName:semantic:float2:") public init(name: String?, semantic: UInt, float2: PerryMDLFloat2) {
        engine = ModelMaterialProperty(name: name ?? "", semantic: Self.semantic(semantic), float2: float2.v)
        super.init()
        registered()
    }

    @ObjCMethod("initWithName:semantic:float3:") public init(name: String?, semantic: UInt, float3: PerryMDLFloat3) {
        engine = ModelMaterialProperty(name: name ?? "", semantic: Self.semantic(semantic), float3: float3.v)
        super.init()
        registered()
    }

    @ObjCMethod("initWithName:semantic:float4:") public init(name: String?, semantic: UInt, float4: PerryMDLFloat4) {
        engine = ModelMaterialProperty(name: name ?? "", semantic: Self.semantic(semantic), float4: float4.v)
        super.init()
        registered()
    }

    @ObjCMethod("initWithName:semantic:matrix4x4:") public init(name: String?, semantic: UInt, matrix4x4: PerryMDLFloat4x4) {
        engine = ModelMaterialProperty(name: name ?? "", semantic: Self.semantic(semantic), matrix: matrix4x4.engine)
        super.init()
        registered()
    }

    @ObjCMethod("initWithName:semantic:URL:") public init(name: String?, semantic: UInt, url: NSObject?) {
        engine = ModelMaterialProperty(name: name ?? "", semantic: Self.semantic(semantic))
        engine.urlValue = URLs.engine(url)
        urlObject = url
        super.init()
        registered()
    }

    @ObjCMethod("initWithName:semantic:string:") public init(name: String?, semantic: UInt, string: String?) {
        engine = ModelMaterialProperty(name: name ?? "", semantic: Self.semantic(semantic), string: string ?? "")
        super.init()
        registered()
    }

    @ObjCMethod("initWithName:semantic:textureSampler:") public init(name: String?, semantic: UInt, textureSampler: NSObject?) {
        engine = ModelMaterialProperty(name: name ?? "", semantic: Self.semantic(semantic))
        super.init()
        registered()
        setTextureSampler(textureSampler ?? MDLTextureSampler())
    }

    @ObjCMethod("initWithName:semantic:color:") public init(name: String?, semantic: UInt, color: UnsafeMutableRawPointer?) {
        let rgba = color.flatMap(Colors.components) ?? SIMD4(0, 0, 0, 1)
        engine = ModelMaterialProperty(name: name ?? "", semantic: Self.semantic(semantic), color: rgba)
        colorObject = color.flatMap { Colors.retainFunction?($0) }
        super.init()
        registered()
    }

    deinit {
        if let colorObject { Colors.releaseFunction?(colorObject) }
    }

    @ObjCMethod("setProperties:") func setProperties(_ other: MDLMaterialProperty?) {
        guard let other else { return }
        engine.setProperties(other.engine)
        urlObject = other.urlObject
        (samplerObject, samplerEngine) = (other.samplerObject, other.samplerEngine)
        setColorObject(nil)
    }

    func setColorObject(_ color: UnsafeMutableRawPointer?) {
        if let colorObject { Colors.releaseFunction?(colorObject) }
        colorObject = color
    }

    /// No value and no name: what a scattering function has for the properties Model I/O leaves unset.
    var isUnset: Bool { engine.type == .none && engine.name.isEmpty }

    @ObjCMethod("semantic") func semantic() -> UInt { engine.semantic.rawValue }
    @ObjCMethod("setSemantic:") func setSemantic(_ value: UInt) { engine.semantic = Self.semantic(value) }
    @ObjCMethod("type") func type() -> UInt { engine.type.rawValue }
    @ObjCMethod("setType:") func setType(_ value: UInt) { engine.type = MaterialPropertyType(rawValue: value) ?? .none }
    @ObjCMethod("name") func name() -> String { engine.name }
    @ObjCMethod("setName:") func setName(_ value: String?) { engine.name = value ?? "" }

    @ObjCMethod("stringValue") func string() -> String? { engine.stringValue }
    @ObjCMethod("setStringValue:") func setString(_ value: String?) { engine.stringValue = value }

    @ObjCMethod("URLValue") func url() -> NSObject? { urlObject ?? URLs.object(engine.urlValue) }

    @ObjCMethod("setURLValue:") func setURL(_ value: NSObject?) {
        urlObject = value
        engine.urlValue = URLs.engine(value)
    }

    /// The sampler set, while the engine's is still the one that stands for it; else the peer of the engine's (a
    /// bake's, a loaded image's).
    @ObjCMethod("textureSamplerValue") func textureSampler() -> NSObject? {
        guard let sampler = engine.textureSamplerValue else { return nil }
        if let samplerObject, samplerEngine === sampler { return samplerObject }
        let peer = MDLTextureSampler.peer(of: sampler)
        (samplerObject, samplerEngine) = (peer, sampler)
        return peer
    }

    /// A Perry sampler is shared with the engine, so a texture set on it later shows; an app's own sampler object
    /// stands behind an empty engine sampler.
    @ObjCMethod("setTextureSamplerValue:") func setTextureSampler(_ value: NSObject?) {
        samplerObject = value
        samplerEngine = value.map { (ObjCPeers.peer(of: $0.objcObject) as? MDLTextureSampler)?.engine ?? ModelTextureSampler() }
        engine.textureSamplerValue = samplerEngine
    }

    @ObjCMethod("color") func color() -> UnsafeMutableRawPointer? {
        guard let rgba = engine.color else { return nil }
        if colorObject == nil { colorObject = Colors.make(rgba) }
        return colorObject
    }

    @ObjCMethod("setColor:") func setColor(_ color: UnsafeMutableRawPointer?) {
        engine.color = color.flatMap(Colors.components)
        setColorObject(color.flatMap { Colors.retainFunction?($0) })
    }

    @ObjCMethod("floatValue") func floatValue() -> Float { engine.floatValue }
    @ObjCMethod("setFloatValue:") func setFloatValue(_ v: Float) { engine.floatValue = v }
    @ObjCMethod("float2Value") func float2Value() -> PerryMDLFloat2 { PerryMDLFloat2(v: engine.float2Value) }
    @ObjCMethod("setFloat2Value:") func setFloat2Value(_ v: PerryMDLFloat2) { engine.float2Value = v.v }
    @ObjCMethod("float3Value") func float3Value() -> PerryMDLFloat3 { PerryMDLFloat3(engine.float3Value) }
    @ObjCMethod("setFloat3Value:") func setFloat3Value(_ v: PerryMDLFloat3) { engine.float3Value = v.v }
    @ObjCMethod("float4Value") func float4Value() -> PerryMDLFloat4 { PerryMDLFloat4(v: engine.float4Value) }
    @ObjCMethod("setFloat4Value:") func setFloat4Value(_ v: PerryMDLFloat4) { engine.float4Value = v.v }
    @ObjCMethod("matrix4x4") func matrix4x4() -> PerryMDLFloat4x4 { PerryMDLFloat4x4(engine.matrix4x4) }
    @ObjCMethod("setMatrix4x4:") func setMatrix4x4(_ v: PerryMDLFloat4x4) { engine.matrix4x4 = v.engine }
    @ObjCMethod("luminance") func luminance() -> Float { engine.luminance }
    @ObjCMethod("setLuminance:") func setLuminance(_ v: Float) { engine.luminance = v }

    @ObjCMethod("copyWithZone:") func copy(zone: UnsafeMutableRawPointer?) -> MDLMaterialProperty {
        let copy = MDLMaterialProperty.peer(of: engine.copy())
        copy.urlObject = urlObject
        (copy.samplerObject, copy.samplerEngine) = (samplerObject, samplerEngine)
        return copy
    }
}

@ObjCClass("MDLTextureFilter")
open class MDLTextureFilter: NSObject {
    /// The filter's values, which the samplers it is set on take whenever they change.
    var value = ModelTextureFilter() {
        didSet { owners = owners.filter { $0.sampler?.engine.hardwareFilter = value; return $0.sampler != nil } }
    }
    private final class Owner { weak var sampler: MDLTextureSampler?; init(_ sampler: MDLTextureSampler) { self.sampler = sampler } }
    private var owners: [Owner] = []

    func attach(_ sampler: MDLTextureSampler) {
        owners = owners.filter { $0.sampler != nil && $0.sampler !== sampler } + [Owner(sampler)]
    }

    @ObjCMethod("init") public required override init() { super.init() }

    @ObjCMethod("sWrapMode") func sWrapMode() -> UInt { value.sWrapMode.rawValue }
    @ObjCMethod("setSWrapMode:") func setSWrapMode(_ v: UInt) { value.sWrapMode = ModelTextureWrapMode(rawValue: v) ?? .clamp }
    @ObjCMethod("tWrapMode") func tWrapMode() -> UInt { value.tWrapMode.rawValue }
    @ObjCMethod("setTWrapMode:") func setTWrapMode(_ v: UInt) { value.tWrapMode = ModelTextureWrapMode(rawValue: v) ?? .clamp }
    @ObjCMethod("rWrapMode") func rWrapMode() -> UInt { value.rWrapMode.rawValue }
    @ObjCMethod("setRWrapMode:") func setRWrapMode(_ v: UInt) { value.rWrapMode = ModelTextureWrapMode(rawValue: v) ?? .clamp }
    @ObjCMethod("minFilter") func minFilter() -> UInt { value.minFilter.rawValue }
    @ObjCMethod("setMinFilter:") func setMinFilter(_ v: UInt) { value.minFilter = ModelTextureFilterMode(rawValue: v) ?? .linear }
    @ObjCMethod("magFilter") func magFilter() -> UInt { value.magFilter.rawValue }
    @ObjCMethod("setMagFilter:") func setMagFilter(_ v: UInt) { value.magFilter = ModelTextureFilterMode(rawValue: v) ?? .linear }
    @ObjCMethod("mipFilter") func mipFilter() -> UInt { value.mipFilter.rawValue }
    @ObjCMethod("setMipFilter:") func setMipFilter(_ v: UInt) { value.mipFilter = ModelMipMapFilterMode(rawValue: v) ?? .linear }
}

/// A sampler: SceneModel's, which materials share, with the objects an app set on it. A Perry texture, filter or
/// transform is the engine's too; an app's own texture object is kept, and the engine sees none.
@ObjCClass("MDLTextureSampler")
open class MDLTextureSampler: NSObject {
    var engine = ModelTextureSampler()
    var textureObject: NSObject?
    var filterObject: NSObject?
    var transformObject: NSObject?

    nonisolated(unsafe) static let registry = PeerRegistry<MDLTextureSampler>()

    static func peer(of engine: ModelTextureSampler) -> MDLTextureSampler {
        registry.peer(of: engine, holds: \.engine) { MDLTextureSampler(engine) }
    }

    @ObjCMethod("init") public required override init() {
        super.init()
        Self.registry.register(self, for: engine)
    }

    init(_ engine: ModelTextureSampler) {
        self.engine = engine
        super.init()
    }

    @ObjCMethod("texture") func texture() -> NSObject? {
        if let texture = engine.texture { return MDLTexture.peer(of: texture) }
        return textureObject.flatMap { MDLTexture.engine(of: $0) == nil ? $0 : nil }
    }

    @ObjCMethod("setTexture:") func setTexture(_ v: NSObject?) {
        textureObject = v
        engine.texture = MDLTexture.engine(of: v)
    }

    @ObjCMethod("hardwareFilter") func hardwareFilter() -> NSObject? {
        if filterObject == nil, let value = engine.hardwareFilter {
            let filter = MDLTextureFilter()
            filter.value = value
            filter.attach(self)
            filterObject = filter
        }
        return filterObject
    }

    @ObjCMethod("setHardwareFilter:") func setHardwareFilter(_ v: NSObject?) {
        filterObject = v
        let filter = v.flatMap { ObjCPeers.peer(of: $0.objcObject) as? MDLTextureFilter }
        filter?.attach(self)
        engine.hardwareFilter = v == nil ? nil : filter?.value ?? ModelTextureFilter()
    }

    @ObjCMethod("transform") func transform() -> NSObject? {
        if transformObject == nil, let transform = engine.transform { transformObject = MDLTransform(transform) }
        return transformObject
    }

    @ObjCMethod("setTransform:") func setTransform(_ v: NSObject?) {
        transformObject = v
        engine.transform = v.flatMap { (ObjCPeers.peer(of: $0.objcObject) as? MDLTransform)?.engine }
    }
}

@ObjCClass("MDLScatteringFunction")
open class MDLScatteringFunction: NSObject {
    lazy var engine: ScatteringFunction = makeEngine()

    func makeEngine() -> ScatteringFunction { ScatteringFunction() }

    @ObjCMethod("init") public required override init() { super.init() }

    /// A function's property, nil for one Model I/O leaves unset.
    func peer(_ property: ModelMaterialProperty) -> MDLMaterialProperty? {
        let peer = MDLMaterialProperty.peer(of: property)
        return peer.isUnset ? nil : peer
    }

    @ObjCMethod("name") func name() -> String { engine.name }
    @ObjCMethod("setName:") func setName(_ v: String?) { engine.name = v ?? "" }
    @ObjCMethod("baseColor") func baseColor() -> MDLMaterialProperty? { peer(engine.baseColor) }
    @ObjCMethod("emission") func emission() -> MDLMaterialProperty? { peer(engine.emission) }
    @ObjCMethod("specular") func specular() -> MDLMaterialProperty? { peer(engine.specular) }
    @ObjCMethod("materialIndexOfRefraction") func materialIndexOfRefraction() -> MDLMaterialProperty? { peer(engine.materialIndexOfRefraction) }
    @ObjCMethod("interfaceIndexOfRefraction") func interfaceIndexOfRefraction() -> MDLMaterialProperty? { peer(engine.interfaceIndexOfRefraction) }
    @ObjCMethod("normal") func normal() -> MDLMaterialProperty? { peer(engine.normal) }
    @ObjCMethod("ambientOcclusion") func ambientOcclusion() -> MDLMaterialProperty? { peer(engine.ambientOcclusion) }
    @ObjCMethod("ambientOcclusionScale") func ambientOcclusionScale() -> MDLMaterialProperty? { peer(engine.ambientOcclusionScale) }
}

@ObjCClass("MDLPhysicallyPlausibleScatteringFunction")
open class MDLPhysicallyPlausibleScatteringFunction: MDLScatteringFunction {
    override func makeEngine() -> ScatteringFunction { PhysicallyPlausibleScatteringFunction() }
    var plausible: PhysicallyPlausibleScatteringFunction { engine as! PhysicallyPlausibleScatteringFunction }

    @ObjCMethod("version") func version() -> Int { plausible.version }
    @ObjCMethod("subsurface") func subsurface() -> MDLMaterialProperty? { peer(plausible.subsurface) }
    @ObjCMethod("metallic") func metallic() -> MDLMaterialProperty? { peer(plausible.metallic) }
    @ObjCMethod("specularAmount") func specularAmount() -> MDLMaterialProperty? { peer(plausible.specularAmount) }
    @ObjCMethod("specularTint") func specularTint() -> MDLMaterialProperty? { peer(plausible.specularTint) }
    @ObjCMethod("roughness") func roughness() -> MDLMaterialProperty? { peer(plausible.roughness) }
    @ObjCMethod("anisotropic") func anisotropic() -> MDLMaterialProperty? { peer(plausible.anisotropic) }
    @ObjCMethod("anisotropicRotation") func anisotropicRotation() -> MDLMaterialProperty? { peer(plausible.anisotropicRotation) }
    @ObjCMethod("sheen") func sheen() -> MDLMaterialProperty? { peer(plausible.sheen) }
    @ObjCMethod("sheenTint") func sheenTint() -> MDLMaterialProperty? { peer(plausible.sheenTint) }
    @ObjCMethod("clearcoat") func clearcoat() -> MDLMaterialProperty? { peer(plausible.clearcoat) }
    @ObjCMethod("clearcoatGloss") func clearcoatGloss() -> MDLMaterialProperty? { peer(plausible.clearcoatGloss) }
}

@ObjCClass("MDLMaterial")
open class MDLMaterial: NSObject {
    var engine = ModelMaterial(name: "", scatteringFunction: ScatteringFunction())
    var function = MDLScatteringFunction()
    var base: MDLMaterial?

    nonisolated(unsafe) static let registry = PeerRegistry<MDLMaterial>()

    /// The one peer of an engine material, its function's peer of the function's class.
    static func peer(of engine: ModelMaterial) -> MDLMaterial {
        registry.peer(of: engine, holds: \.engine) {
            let function: MDLScatteringFunction = engine.scatteringFunction is PhysicallyPlausibleScatteringFunction
                ? MDLPhysicallyPlausibleScatteringFunction() : MDLScatteringFunction()
            function.engine = engine.scatteringFunction
            let material = MDLMaterial()
            (material.engine, material.function) = (engine, function)
            material.base = engine.baseMaterial.map(peer(of:))
            return material
        }
    }

    @ObjCMethod("init") public required override init() {
        super.init()
        Self.registry.register(self, for: engine)
    }

    @ObjCMethod("initWithName:scatteringFunction:") public init(name: String?, scatteringFunction: NSObject?) {
        if let own = scatteringFunction.flatMap({ ObjCPeers.peer(of: $0.objcObject) as? MDLScatteringFunction }) { function = own }
        engine = ModelMaterial(name: name ?? "", scatteringFunction: function.engine)
        super.init()
        Self.registry.register(self, for: engine)
    }

    /// A physically plausible material, as the generators give meshes.
    convenience init(physicallyPlausible name: String) {
        self.init(name: name, scatteringFunction: MDLPhysicallyPlausibleScatteringFunction())
    }

    var properties: [MDLMaterialProperty] { engine.properties.map(MDLMaterialProperty.peer(of:)) }

    @ObjCMethod("setProperty:") func setProperty(_ property: NSObject?) {
        guard let property = property.flatMap({ ObjCPeers.peer(of: $0.objcObject) as? MDLMaterialProperty }) else { return }
        engine.setProperty(property.engine)
    }

    @ObjCMethod("removeProperty:") func removeProperty(_ property: NSObject?) {
        guard let property = property.flatMap({ ObjCPeers.peer(of: $0.objcObject) as? MDLMaterialProperty }) else { return }
        engine.removeProperty(property.engine)
    }

    @ObjCMethod("removeAllProperties") func removeAllProperties() { engine.removeAllProperties() }

    @ObjCMethod("propertyNamed:") func property(named name: String?) -> MDLMaterialProperty? {
        name.flatMap { engine.property(named: $0) }.map(MDLMaterialProperty.peer(of:))
    }

    @ObjCMethod("propertyWithSemantic:") func property(withSemantic semantic: UInt) -> MDLMaterialProperty? {
        engine.property(with: MaterialSemantic(rawValue: semantic)).map(MDLMaterialProperty.peer(of:))
    }

    @ObjCMethod("scatteringFunction") func scatteringFunction() -> MDLScatteringFunction { function }
    @ObjCMethod("name") func name() -> String { engine.name }
    @ObjCMethod("setName:") func setName(_ v: String?) { engine.name = v ?? "" }
    @ObjCMethod("baseMaterial") func baseMaterial() -> MDLMaterial? { base }
    @ObjCMethod("setBaseMaterial:") func setBaseMaterial(_ v: MDLMaterial?) {
        base = v
        engine.baseMaterial = v?.engine
    }
    @ObjCMethod("count") func count() -> UInt { UInt(engine.count) }
    @ObjCMethod("materialFace") func materialFace() -> UInt { engine.materialFace.rawValue }
    @ObjCMethod("setMaterialFace:") func setMaterialFace(_ v: UInt) { engine.materialFace = MaterialFace(rawValue: v) ?? .front }

    @ObjCMethod("objectAtIndexedSubscript:") func object(atIndexedSubscript index: UInt) -> MDLMaterialProperty? {
        engine[Int(index)].map(MDLMaterialProperty.peer(of:))
    }

    @ObjCMethod("objectForKeyedSubscript:") func object(forKeyedSubscript name: String?) -> MDLMaterialProperty? { property(named: name) }

    @ObjCMethod("countByEnumeratingWithState:objects:count:")
    func countByEnumerating(state: UnsafeMutableRawPointer?, objects: UnsafeMutableRawPointer?, count: UInt) -> UInt {
        NSArray.of(properties).sendCountByEnumerating(state: state, objects: objects, count: count)
    }
}
