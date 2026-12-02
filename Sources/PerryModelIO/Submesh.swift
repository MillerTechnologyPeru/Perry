import CPerryModelIO
import Glibc
import PerryObjCInterop
import SceneCore
import SceneModel

// MDLSubmesh: an index buffer, its index type and geometry type and a
// material; its topology; and MDLVertexAttributeData, a view of one
// attribute's values in a vertex buffer. SceneModel's ModelSubmesh reads and
// converts the indices.

@ObjCClass("MDLSubmeshTopology")
open class MDLSubmeshTopology: NSObject {
    var faceTopologyBuffer: NSObject?
    var faces: UInt = 0
    var vertexCreaseIndicesBuffer: NSObject?
    var vertexCreasesBuffer: NSObject?
    var vertexCreases: UInt = 0
    var edgeCreaseIndicesBuffer: NSObject?
    var edgeCreasesBuffer: NSObject?
    var edgeCreases: UInt = 0
    var holesBuffer: NSObject?
    var holes: UInt = 0

    @ObjCMethod("init") public required override init() { super.init() }

    /// The engine's face corner counts for the submesh's primitives.
    @ObjCMethod("initWithSubmesh:") public init(submesh: NSObject?) {
        super.init()
        guard let submesh = submesh.flatMap({ ObjCPeers.peer(of: $0.objcObject) as? MDLSubmesh }) else { return }
        let topology = ModelSubmeshTopology(submesh: submesh.engineSubmesh())
        faces = UInt(topology.faceCount)
        faceTopologyBuffer = topology.faceTopology.map { objectBuffer($0, allocator: nil) }
    }

    @ObjCMethod("faceTopology") func faceTopology() -> NSObject? { faceTopologyBuffer }
    @ObjCMethod("setFaceTopology:") func setFaceTopology(_ v: NSObject?) { faceTopologyBuffer = v }
    @ObjCMethod("faceCount") func faceCount() -> UInt { faces }
    @ObjCMethod("setFaceCount:") func setFaceCount(_ v: UInt) { faces = v }
    @ObjCMethod("vertexCreaseIndices") func vertexCreaseIndices() -> NSObject? { vertexCreaseIndicesBuffer }
    @ObjCMethod("setVertexCreaseIndices:") func setVertexCreaseIndices(_ v: NSObject?) { vertexCreaseIndicesBuffer = v }
    @ObjCMethod("vertexCreases") func vertexCreasesObject() -> NSObject? { vertexCreasesBuffer }
    @ObjCMethod("setVertexCreases:") func setVertexCreases(_ v: NSObject?) { vertexCreasesBuffer = v }
    @ObjCMethod("vertexCreaseCount") func vertexCreaseCount() -> UInt { vertexCreases }
    @ObjCMethod("setVertexCreaseCount:") func setVertexCreaseCount(_ v: UInt) { vertexCreases = v }
    @ObjCMethod("edgeCreaseIndices") func edgeCreaseIndices() -> NSObject? { edgeCreaseIndicesBuffer }
    @ObjCMethod("setEdgeCreaseIndices:") func setEdgeCreaseIndices(_ v: NSObject?) { edgeCreaseIndicesBuffer = v }
    @ObjCMethod("edgeCreases") func edgeCreasesObject() -> NSObject? { edgeCreasesBuffer }
    @ObjCMethod("setEdgeCreases:") func setEdgeCreases(_ v: NSObject?) { edgeCreasesBuffer = v }
    @ObjCMethod("edgeCreaseCount") func edgeCreaseCount() -> UInt { edgeCreases }
    @ObjCMethod("setEdgeCreaseCount:") func setEdgeCreaseCount(_ v: UInt) { edgeCreases = v }
    @ObjCMethod("holes") func holesObject() -> NSObject? { holesBuffer }
    @ObjCMethod("setHoles:") func setHoles(_ v: NSObject?) { holesBuffer = v }
    @ObjCMethod("holeCount") func holeCount() -> UInt { holes }
    @ObjCMethod("setHoleCount:") func setHoleCount(_ v: UInt) { holes = v }
}

@ObjCClass("MDLSubmesh")
open class MDLSubmesh: NSObject {
    var nameValue = ""
    var buffer: NSObject?
    var count: UInt = 0
    var bits: UInt = 16
    var geometry = GeometryType.triangles.rawValue
    var materialObject: NSObject?
    var topologyObject: NSObject?

    @ObjCMethod("init") public required override init() { super.init() }

    @ObjCMethod("initWithName:indexBuffer:indexCount:indexType:geometryType:material:")
    public init(name: String?, indexBuffer: NSObject?, indexCount: UInt, indexType: UInt, geometryType: Int, material: NSObject?) {
        (nameValue, buffer, count, bits, geometry, materialObject) = (name ?? "", indexBuffer, indexCount, indexType, geometryType, material)
        super.init()
    }

    @ObjCMethod("initWithIndexBuffer:indexCount:indexType:geometryType:material:")
    public init(indexBuffer: NSObject?, indexCount: UInt, indexType: UInt, geometryType: Int, material: NSObject?) {
        (buffer, count, bits, geometry, materialObject) = (indexBuffer, indexCount, indexType, geometryType, material)
        super.init()
    }

    @ObjCMethod("initWithName:indexBuffer:indexCount:indexType:geometryType:material:topology:")
    public init(name: String?, indexBuffer: NSObject?, indexCount: UInt, indexType: UInt, geometryType: Int, material: NSObject?,
                topology: NSObject?) {
        (nameValue, buffer, count, bits, geometry, materialObject, topologyObject) =
            (name ?? "", indexBuffer, indexCount, indexType, geometryType, material, topology)
        super.init()
    }

    /// Another submesh's indices in `indexType` and as `geometryType`, as the engine converts them.
    @ObjCMethod("initWithMDLSubmesh:indexType:geometryType:")
    public init?(mdlSubmesh: NSObject?, indexType: UInt, geometryType: Int) {
        guard let source = mdlSubmesh.flatMap({ ObjCPeers.peer(of: $0.objcObject) as? MDLSubmesh }) else { return nil }
        let converted = ModelSubmesh(converting: source.engineSubmesh(), indexType: IndexBitDepth(rawValue: indexType) ?? .uInt32,
                                     geometryType: GeometryType(rawValue: geometryType) ?? .triangles)
        super.init()
        adopt(converted, allocator: source.buffer?.sendAllocator())
        materialObject = source.materialObject
        topologyObject = source.topologyObject
    }

    /// The indices, as 32-bit values.
    var indices: [UInt32] { engineSubmesh().indices }

    /// The indices as a triangle list; nil for points and lines.
    var triangleIndices: [UInt32]? { engineSubmesh().triangleIndices }

    @ObjCMethod("indexBuffer") func indexBuffer() -> NSObject? { buffer }

    @ObjCMethod("indexBufferAsIndexType:") func indexBuffer(asIndexType indexType: UInt) -> NSObject? {
        guard let buffer, let type = IndexBitDepth(rawValue: indexType) else { return buffer }
        return objectBuffer(engineSubmesh().indexBuffer(as: type), allocator: buffer.sendAllocator())
    }

    @ObjCMethod("indexCount") func indexCount() -> UInt { count }
    @ObjCMethod("indexType") func indexType() -> UInt { bits }
    @ObjCMethod("geometryType") func geometryType() -> Int { geometry }
    @ObjCMethod("material") func material() -> NSObject? { materialObject }
    @ObjCMethod("setMaterial:") func setMaterial(_ v: NSObject?) { materialObject = v }
    @ObjCMethod("topology") func topology() -> NSObject? { topologyObject }
    @ObjCMethod("setTopology:") func setTopology(_ v: NSObject?) { topologyObject = v }
    @ObjCMethod("name") func name() -> String { nameValue }
    @ObjCMethod("setName:") func setName(_ v: String?) { nameValue = v ?? "" }

    @ObjCMethod("description") func describe() -> String {
        "<MDLSubmesh \(nameValue): \(count) indices of \(bits) bits, geometry \(geometry)>"
    }
}

extension NSObject {
    @ObjCMethod("allocator") func sendAllocator() -> NSObject?
}

@ObjCClass("MDLVertexAttributeData")
open class MDLVertexAttributeData: NSObject {
    var mapObject: NSObject?
    var start: UnsafeMutableRawPointer?
    var strideValue: UInt = 0
    var formatValue: UInt = 0
    var size: UInt = 0

    @ObjCMethod("init") public required override init() { super.init() }

    init(map: NSObject?, start: UnsafeMutableRawPointer?, stride: Int, format: UInt, bufferSize: Int) {
        (mapObject, self.start, strideValue, formatValue, size) = (map, start, UInt(stride), format, UInt(max(bufferSize, 0)))
        super.init()
    }

    @ObjCMethod("map") func map() -> NSObject? { mapObject }
    @ObjCMethod("setMap:") func setMap(_ v: NSObject?) { mapObject = v }
    @ObjCMethod("dataStart") func dataStart() -> UnsafeMutableRawPointer? { start }
    @ObjCMethod("setDataStart:") func setDataStart(_ v: UnsafeMutableRawPointer?) { start = v }
    @ObjCMethod("stride") func stride() -> UInt { strideValue }
    @ObjCMethod("setStride:") func setStride(_ v: UInt) { strideValue = v }
    @ObjCMethod("format") func format() -> UInt { formatValue }
    @ObjCMethod("setFormat:") func setFormat(_ v: UInt) { formatValue = v }
    @ObjCMethod("bufferSize") func bufferSize() -> UInt { size }
    @ObjCMethod("setBufferSize:") func setBufferSize(_ v: UInt) { size = v }
}

extension NSObject {
    @ObjCMethod("dataStart") func sendDataStart() -> UnsafeMutableRawPointer?
    @ObjCMethod("stride") func sendStride() -> UInt
    @ObjCMethod("format") func sendFormat() -> UInt
    @ObjCMethod("bufferSize") func attributeDataBufferSize() -> UInt
}
