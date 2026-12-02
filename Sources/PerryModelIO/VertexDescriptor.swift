import CPerryModelIO
import Glibc
import PerryObjCInterop
import SceneCore
import SceneModel

// Vertex descriptors: MDLVertexAttribute, MDLVertexBufferLayout and
// MDLVertexDescriptor, whose attributes and layouts are NSMutableArrays an
// app changes in place, as on Darwin, with 31 of each to start. Their values
// are SceneModel's VertexDescriptor, which decides offsets and strides.

@ObjCConstants
enum ModelIOConstants {
    static let MDLVertexAttributeAnisotropy = "anisotropy"
    static let MDLVertexAttributeBinormal = "binormal"
    static let MDLVertexAttributeBitangent = "bitangent"
    static let MDLVertexAttributeColor = "color"
    static let MDLVertexAttributeEdgeCrease = "edgeCrease"
    static let MDLVertexAttributeJointIndices = "jointIndices"
    static let MDLVertexAttributeJointWeights = "jointWeights"
    static let MDLVertexAttributeNormal = "normal"
    static let MDLVertexAttributeOcclusionValue = "occlusionValue"
    static let MDLVertexAttributePosition = "position"
    static let MDLVertexAttributeShadingBasisU = "shadingBasisU"
    static let MDLVertexAttributeShadingBasisV = "shadingBasisV"
    static let MDLVertexAttributeSubdivisionStencil = "subdivisionStencil"
    static let MDLVertexAttributeTangent = "tangent"
    static let MDLVertexAttributeTextureCoordinate = "textureCoordinate"
    static let MDLVertexAttributeAOCoord = "aoCoord"
    static let MDLVertexAttributeLightmapCoord = "lightmapCoord"
    static let MDLVertexAttributeUnknown = "unknown"

    static let MDLAssetLoadingOptionAssetAtTime = "MDLAssetLoadingOptionAssetAtTime"
    static let MDLAssetLoadingOptionBufferAllocator = "MDLAssetLoadingOptionBufferAllocator"
    static let MDLAssetLoadingOptionComputeBitangents = "MDLAssetLoadingOptionComputeBitangents"
    static let MDLAssetLoadingOptionComputeExtents = "MDLAssetLoadingOptionComputeExtents"
    static let MDLAssetLoadingOptionComputeFaceNormals = "MDLAssetLoadingOptionComputeFaceNormals"
    static let MDLAssetLoadingOptionComputeTangents = "MDLAssetLoadingOptionComputeTangents"
    static let MDLAssetLoadingOptionComputeVertexNormals = "MDLAssetLoadingOptionComputeVertexNormals"
    static let MDLAssetLoadingOptionDefaultUSDColorSpace = "MDLAssetLoadingOptionDefaultUSDColorSpace"
    static let MDLAssetLoadingOptionDisplayNURBSPatches = "MDLAssetLoadingOptionDisplayNURBSPatches"
    static let MDLAssetLoadingOptionNormalSmoothingThreshold = "MDLAssetLoadingOptionNormalSmoothingThreshold"
    static let MDLAssetLoadingOptionPreserveExistingNormals = "MDLAssetLoadingOptionPreserveExistingNormals"
    static let MDLAssetLoadingOptionPreserveIndexing = "MDLAssetLoadingOptionPreserveIndexing"
    static let MDLAssetLoadingOptionPreserveTopology = "MDLAssetLoadingOptionPreserveTopology"
    static let MDLAssetLoadingOptionTangentSmoothingThreshold = "MDLAssetLoadingOptionTangentSmoothingThreshold"
    static let MDLAssetLoadingOptionTangentUVSet = "MDLAssetLoadingOptionTangentUVSet"
    static let MDLAssetLoadingOptionUSDMaterialOverrideDisplayColor = "MDLAssetLoadingOptionUSDMaterialOverrideDisplayColor"
    static let MDLAssetLoadingOptionVertexDescriptor = "MDLAssetLoadingOptionVertexDescriptor"

    static let ModelIOVersionNumber: Double = 1.0

    static let kUTType3dObject = "public.3d-object"
    static let kUTTypeAlembic = "org.alembic.abc"
    static let kUTTypePolygon = "public.polygon-file-format"
    static let kUTTypeStereolithography = "public.standard-tesselated-geometry-format"
    static let kUTTypeUniversalSceneDescription = "com.pixar.universal-scene-description"
    static let kUTTypeUniversalSceneDescriptionMobile = "com.pixar.universal-scene-description-mobile"
}

@ObjCClass("MDLVertexBufferLayout")
open class MDLVertexBufferLayout: NSObject {
    var strideValue: UInt = 0

    @ObjCMethod("init") public required override init() { super.init() }

    @ObjCMethod("initWithStride:") public init(stride: UInt) {
        strideValue = stride
        super.init()
    }

    @ObjCMethod("stride") func stride() -> UInt { strideValue }
    @ObjCMethod("setStride:") func setStride(_ stride: UInt) { strideValue = stride }

    @ObjCMethod("copyWithZone:") func copy(zone: UnsafeMutableRawPointer?) -> MDLVertexBufferLayout { MDLVertexBufferLayout(stride: strideValue) }
}

@ObjCClass("MDLVertexAttribute")
open class MDLVertexAttribute: NSObject {
    var value = VertexAttribute()

    @ObjCMethod("init") public required override init() { super.init() }

    @ObjCMethod("initWithName:format:offset:bufferIndex:")
    public init(name: String?, format: UInt, offset: UInt, bufferIndex: UInt) {
        value = VertexAttribute(name: name ?? "", format: VertexFormat(rawValue: format), offset: Int(offset), bufferIndex: Int(bufferIndex))
        super.init()
    }

    init(_ value: VertexAttribute) {
        self.value = value
        super.init()
    }

    @ObjCMethod("name") func name() -> String { value.name }
    @ObjCMethod("setName:") func setName(_ name: String?) { value.name = name ?? "" }
    @ObjCMethod("format") func format() -> UInt { value.format.rawValue }
    @ObjCMethod("setFormat:") func setFormat(_ format: UInt) { value.format = VertexFormat(rawValue: format) }
    @ObjCMethod("offset") func offset() -> UInt { UInt(value.offset) }
    @ObjCMethod("setOffset:") func setOffset(_ offset: UInt) { value.offset = Int(offset) }
    @ObjCMethod("bufferIndex") func bufferIndex() -> UInt { UInt(value.bufferIndex) }
    @ObjCMethod("setBufferIndex:") func setBufferIndex(_ index: UInt) { value.bufferIndex = Int(index) }
    @ObjCMethod("time") func time() -> Double { value.time }
    @ObjCMethod("setTime:") func setTime(_ time: Double) { value.time = time }
    @ObjCMethod("initializationValue") func initializationValue() -> PerryMDLFloat4 { PerryMDLFloat4(v: value.initializationValue) }
    @ObjCMethod("setInitializationValue:") func setInitializationValue(_ initial: PerryMDLFloat4) { value.initializationValue = initial.v }

    @ObjCMethod("copyWithZone:") func copy(zone: UnsafeMutableRawPointer?) -> MDLVertexAttribute { MDLVertexAttribute(value) }

    @ObjCMethod("description") func describe() -> String {
        "<MDLVertexAttribute name=\(value.name) format=0x\(String(value.format.rawValue, radix: 16)) offset=\(value.offset) bufferIndex=\(value.bufferIndex)>"
    }
}

extension NSObject {
    @ObjCMethod("name") func attributeName() -> String?
    @ObjCMethod("format") func attributeFormat() -> UInt
    @ObjCMethod("offset") func attributeOffset() -> UInt
    @ObjCMethod("bufferIndex") func attributeBufferIndex() -> UInt
    @ObjCMethod("stride") func layoutStride() -> UInt
}

@ObjCClass("MDLVertexDescriptor")
open class MDLVertexDescriptor: NSObject {
    var attributeArray: NSMutableArray = MDLVertexDescriptor.freshAttributes()
    var layoutArray: NSMutableArray = MDLVertexDescriptor.freshLayouts()

    static func freshAttributes() -> NSMutableArray {
        NSMutableArray.with((0..<VertexDescriptor.slotCount).map { _ in MDLVertexAttribute() })
    }

    static func freshLayouts() -> NSMutableArray {
        NSMutableArray.with((0..<VertexDescriptor.slotCount).map { _ in MDLVertexBufferLayout() })
    }

    @ObjCMethod("init") public required override init() { super.init() }

    @ObjCMethod("initWithVertexDescriptor:") public init(vertexDescriptor: NSObject?) {
        super.init()
        if let vertexDescriptor { load(VertexDescriptor(object: vertexDescriptor)) }
    }

    /// A descriptor of `value`'s attributes and layouts, as new objects.
    convenience init(_ value: VertexDescriptor) {
        self.init()
        load(value)
    }

    /// Replaces the arrays with new objects of `value`'s.
    func load(_ value: VertexDescriptor) {
        attributeArray = NSMutableArray.with(value.attributes.map { MDLVertexAttribute($0) })
        layoutArray = NSMutableArray.with(value.layouts.map { MDLVertexBufferLayout(stride: UInt($0.stride)) })
    }

    /// The values of whatever objects the arrays hold.
    var value: VertexDescriptor {
        VertexDescriptor(attributes: attributeArray.elements.map(VertexAttribute.init(object:)),
                         layouts: layoutArray.elements.map { VertexBufferLayout(stride: Int($0.layoutStride())) })
    }

    @ObjCMethod("attributes") func attributes() -> NSMutableArray { attributeArray }
    @ObjCMethod("setAttributes:") func setAttributes(_ array: NSObject?) {
        attributeArray = array.map { NSMutableArray.with($0.unsafeCast(to: NSArray.self).elements) } ?? NSMutableArray.empty()
    }
    @ObjCMethod("layouts") func layouts() -> NSMutableArray { layoutArray }
    @ObjCMethod("setLayouts:") func setLayouts(_ array: NSObject?) {
        layoutArray = array.map { NSMutableArray.with($0.unsafeCast(to: NSArray.self).elements) } ?? NSMutableArray.empty()
    }

    @ObjCMethod("attributeNamed:") func attribute(named name: String?) -> NSObject? {
        guard let name else { return nil }
        return attributeArray.elements.first { VertexAttribute(object: $0).name == name }
    }

    /// The app's object goes in the slot the engine picks: the attribute of the same name and time, else the first
    /// unused one, else a new one at the end.
    @ObjCMethod("addOrReplaceAttribute:") func addOrReplace(attribute: NSObject?) {
        guard let attribute else { return }
        let before = value
        var after = before
        after.addOrReplaceAttribute(VertexAttribute(object: attribute))
        if let index = before.attributes.indices.first(where: { before.attributes[$0] != after.attributes[$0] }) {
            attributeArray.replace(at: UInt(index), with: attribute)
        } else if after.attributes.count > before.attributes.count {
            attributeArray.add(attribute)
        } else if let index = before.attributes.firstIndex(of: VertexAttribute(object: attribute)) {
            attributeArray.replace(at: UInt(index), with: attribute)
        }
    }

    @ObjCMethod("removeAttributeNamed:") func removeAttribute(named name: String?) {
        guard let name else { return }
        for (index, element) in attributeArray.elements.enumerated() where VertexAttribute(object: element).name == name {
            attributeArray.replace(at: UInt(index), with: MDLVertexAttribute())
        }
    }

    @ObjCMethod("reset") func reset() {
        attributeArray = Self.freshAttributes()
        layoutArray = Self.freshLayouts()
    }

    /// The engine's offsets, set on the app's objects.
    @ObjCMethod("setPackedOffsets") func setPackedOffsets() {
        var packed = value
        packed.setPackedOffsets()
        for (element, attribute) in zip(attributeArray.elements, packed.attributes) {
            element.setAttributeOffset(UInt(attribute.offset))
        }
    }

    /// The engine's strides, set on the app's objects.
    @ObjCMethod("setPackedStrides") func setPackedStrides() {
        let before = value
        var packed = before
        packed.setPackedStrides()
        for (index, layout) in layoutArray.elements.enumerated()
        where index < packed.layouts.count && packed.layouts[index] != before.layouts[index] {
            layout.setLayoutStride(UInt(packed.layouts[index].stride))
        }
    }

    @ObjCMethod("copyWithZone:") func copy(zone: UnsafeMutableRawPointer?) -> MDLVertexDescriptor { MDLVertexDescriptor(value) }

    @ObjCMethod("description") func describe() -> String {
        let value = value
        return "<MDLVertexDescriptor attributes: " + value.validAttributes
            .map { "\($0.name) 0x\(String($0.format.rawValue, radix: 16)) +\($0.offset) [\($0.bufferIndex)]" }.joined(separator: ", ")
            + "; strides: \(value.layouts.map(\.stride).filter { $0 > 0 })>"
    }
}

extension NSObject {
    @ObjCMethod("setOffset:") func setAttributeOffset(_ offset: UInt)
    @ObjCMethod("setStride:") func setLayoutStride(_ stride: UInt)
    @ObjCMethod("attributes") func descriptorAttributes() -> NSObject?
    @ObjCMethod("layouts") func descriptorLayouts() -> NSObject?
}
