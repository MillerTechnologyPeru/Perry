import CPerryModelIO
import PerryObjCInterop
import SceneCore
import SceneModel

// The bridge between the peers and SceneModel, which does Model I/O's work. The peers keep the Objective-C objects an
// app sees and changes in place: buffers, descriptors and their arrays, submeshes, materials. An operation hands the
// engine a view of them, buffers read and written where they are, and takes back what the engine made: a buffer the
// engine made through a peer allocator is already an Objective-C object, and any other is copied into one.

// MARK: Buffers

/// Any Objective-C mesh buffer, Perry's or an app's (MetalKit's, over a Metal buffer), as the engine's buffer: its
/// bytes read and written in place through its map.
final class PeerBuffer: ModelMeshBuffer {
    let object: NSObject
    private let allocatorOverride: (any ModelMeshBufferAllocator)?

    /// `allocator`, when given, stands for the buffer's own: a mesh's first buffer carries the mesh's allocator.
    init(_ object: NSObject, allocator: (any ModelMeshBufferAllocator)? = nil) {
        self.object = object
        allocatorOverride = allocator
    }

    var length: Int {
        if let data = ObjCPeers.peer(of: object.objcObject) as? MDLMeshBufferData { return data.count }
        return Int(object.sendLength())
    }

    var type: MeshBufferType { MeshBufferType(rawValue: object.sendType()) ?? .vertex }

    var allocator: any ModelMeshBufferAllocator {
        allocatorOverride ?? PeerAllocator(object.sendAllocator() ?? MDLMeshBufferDataAllocator())
    }

    var zone: (any ModelMeshBufferZone)? { object.sendZone().map(PeerZone.init) }

    func withUnsafeBytes<Result, Failure: Error>(
        _ body: (UnsafeRawBufferPointer) throws(Failure) -> Result
    ) throws(Failure) -> Result {
        try withBytes(of: object) { (pointer, count) throws(Failure) -> Result in
            try body(UnsafeRawBufferPointer(start: pointer, count: pointer == nil ? 0 : count))
        }
    }

    func withUnsafeMutableBytes<Result, Failure: Error>(
        _ body: (UnsafeMutableRawBufferPointer) throws(Failure) -> Result
    ) throws(Failure) -> Result {
        try withBytes(of: object) { (pointer, count) throws(Failure) -> Result in
            try body(UnsafeMutableRawBufferPointer(start: pointer, count: pointer == nil ? 0 : count))
        }
    }
}

/// An Objective-C buffer zone.
final class PeerZone: ModelMeshBufferZone {
    let object: NSObject

    init(_ object: NSObject) { self.object = object }

    var capacity: Int { Int(object.sendCapacity()) }
    var allocator: any ModelMeshBufferAllocator { PeerAllocator(object.sendAllocator() ?? MDLMeshBufferDataAllocator()) }
}

/// An Objective-C buffer allocator, Perry's or an app's: the engine's new buffers are its buffers.
final class PeerAllocator: ModelMeshBufferAllocator {
    let object: NSObject

    init(_ object: NSObject) { self.object = object }

    /// Perry's own allocator, whose buffers are made here without a message.
    private var isOwn: Bool { ObjCPeers.peer(of: object.objcObject) is MDLMeshBufferDataAllocator }

    func makeZone(capacity: Int) -> any ModelMeshBufferZone {
        if !isOwn, let zone = object.sendNewZone(capacity: UInt(capacity)) { return PeerZone(zone) }
        return PeerZone(MDLMeshBufferZoneDefault(capacity: UInt(capacity), allocator: object))
    }

    func makeZone(sizes: [Int], types: [MeshBufferType]) -> any ModelMeshBufferZone {
        makeZone(capacity: sizes.reduce(0, +))
    }

    func makeBuffer(length: Int, type: MeshBufferType) -> any ModelMeshBuffer {
        if !isOwn, let buffer = object.sendNewBuffer(length: UInt(length), type: type.rawValue) { return PeerBuffer(buffer) }
        let buffer = MDLMeshBufferData(type: type.rawValue, length: UInt(length))
        buffer.allocatorObject = object
        return PeerBuffer(buffer)
    }

    func makeBuffer(bytes: UnsafeRawBufferPointer, type: MeshBufferType) -> any ModelMeshBuffer {
        PeerBuffer(PerryModelIO.makeBuffer(bytes, type: type.rawValue, allocator: object))
    }

    func makeBuffer(zone: (any ModelMeshBufferZone)?, length: Int, type: MeshBufferType) -> (any ModelMeshBuffer)? {
        makeBuffer(length: length, type: type)
    }

    func makeBuffer(zone: (any ModelMeshBufferZone)?, bytes: UnsafeRawBufferPointer, type: MeshBufferType) -> (any ModelMeshBuffer)? {
        makeBuffer(bytes: bytes, type: type)
    }
}

/// The Objective-C object of an engine buffer: a peer buffer's own, or a copy of another's bytes from `allocator`.
func objectBuffer(_ buffer: any ModelMeshBuffer, allocator: NSObject?) -> NSObject {
    if let peer = buffer as? PeerBuffer { return peer.object }
    return buffer.withUnsafeBytes { makeBuffer($0, type: buffer.type.rawValue, allocator: allocator) }
}

extension NSObject {
    @ObjCMethod("zone") func sendZone() -> NSObject?
    @ObjCMethod("capacity") func sendCapacity() -> UInt
    @ObjCMethod("newZone:") func sendNewZone(capacity: UInt) -> NSObject?
}

// MARK: Vertex descriptors

extension VertexAttribute {
    /// The values of any attribute object.
    init(object: NSObject) {
        if let attribute = ObjCPeers.peer(of: object.objcObject) as? MDLVertexAttribute {
            self = attribute.value
        } else {
            self.init(name: object.attributeName() ?? "", format: VertexFormat(rawValue: object.attributeFormat()),
                      offset: Int(object.attributeOffset()), bufferIndex: Int(object.attributeBufferIndex()))
        }
    }

    /// A new attribute object of these values.
    var object: MDLVertexAttribute { MDLVertexAttribute(self) }
}

extension VertexDescriptor {
    /// The values of any vertex descriptor object: every slot, used or not.
    init(object: NSObject) {
        if let descriptor = ObjCPeers.peer(of: object.objcObject) as? MDLVertexDescriptor {
            self = descriptor.value
        } else {
            let attributes = object.descriptorAttributes().map { $0.unsafeCast(to: NSArray.self).elements } ?? []
            let layouts = object.descriptorLayouts().map { $0.unsafeCast(to: NSArray.self).elements } ?? []
            self.init(attributes: attributes.map(VertexAttribute.init(object:)),
                      layouts: layouts.map { VertexBufferLayout(stride: Int($0.layoutStride())) })
        }
    }
}

// MARK: Meshes

extension MDLMesh {

    /// The engine's view of the mesh: its buffers read in place, and its submeshes', in their order.
    func engineMesh() -> ModelMesh {
        let allocator = PeerAllocator(allocatorObject)
        let vertexBuffers = buffers.enumerated().map { index, buffer in PeerBuffer(buffer, allocator: index == 0 ? allocator : nil) }
        let mesh = ModelMesh(vertexBuffers: vertexBuffers, vertexCount: count, descriptor: descriptor.value,
                             submeshes: submeshes.map { $0.engineSubmesh() }, name: nameValue)
        return mesh
    }

    /// Runs an engine operation on the mesh and takes back what it changed.
    func apply(_ operation: (ModelMesh) -> Void) {
        let peers = submeshes
        let mesh = engineMesh()
        operation(mesh)
        adopt(mesh, submeshPeers: peers)
    }

    /// Takes the engine mesh's buffers, count, descriptor and submeshes. A submesh is matched to the peer at its
    /// place, which keeps its identity and material; the rest are new peers.
    func adopt(_ mesh: ModelMesh, submeshPeers peers: [MDLSubmesh] = []) {
        if let peer = mesh.allocator as? PeerAllocator { allocatorObject = peer.object }
        buffers = mesh.vertexBuffers.map { objectBuffer($0, allocator: allocatorObject) }
        count = mesh.vertexCount
        if descriptor.value != mesh.vertexDescriptor { descriptor = MDLVertexDescriptor(mesh.vertexDescriptor) }
        let adopted = mesh.submeshes.enumerated().map { index, submesh -> MDLSubmesh in
            let peer = index < peers.count ? peers[index] : MDLSubmesh()
            peer.adopt(submesh, allocator: allocatorObject)
            return peer
        }
        if adopted.map(\.objcObject) != peers.map(\.objcObject) || submeshArray == nil {
            submeshArray = NSMutableArray.with(adopted)
        }
    }
}

// MARK: Objects

extension MDLObject {
    /// A peer of the engine's object, of the matching class, holding the engine's camera or light, with its name,
    /// transform and children: what a load or other engine work hands an app.
    static func adopting(_ object: ModelObject) -> MDLObject {
        let peer: MDLObject
        switch object {
        case let mesh as ModelMesh:
            peer = MDLMesh(mesh)
        case let camera as ModelCamera:
            let made = MDLCamera()
            made.camera = camera
            peer = made
        case let voxels as VoxelArray:
            let made = MDLVoxelArray()
            made.voxels = voxels
            peer = made
        case let skeleton as ModelSkeleton:
            peer = MDLSkeleton.peer(of: skeleton)
        case let animation as ModelPackedJointAnimation:
            peer = MDLPackedJointAnimation.peer(of: animation)
        case let light as ModelLight:
            let made: MDLLight = switch light {
            case is LightProbe: MDLLightProbe()
            case is PhotometricLight: MDLPhotometricLight()
            case is AreaLight: MDLAreaLight()
            case is PhysicallyPlausibleLight: MDLPhysicallyPlausibleLight()
            default: MDLLight()
            }
            made.light = light
            peer = made
        default:
            peer = MDLObject()
        }
        peer.nameValue = object.name
        peer.isHidden = object.isHidden
        switch object.transform {
        case let transform as ModelTransform: peer.setTransform(MDLTransform(transform))
        case let stack as ModelTransformStack: peer.setTransform(MDLTransformStack(stack))
        case let peerTransform as PeerTransform: peer.setTransform(peerTransform.object)
        default: break
        }
        // Model I/O sets a bind component for MDLComponent, after the transform.
        if let bind = object.animationBind { peer.setComponent(MDLAnimationBindComponent.peer(of: bind), named: "MDLComponent") }
        for child in object.childList { peer.addChild(adopting(child)) }
        return peer
    }
}

// MARK: Submeshes

extension MDLSubmesh {

    /// The engine's view of the submesh, its index buffer read in place.
    func engineSubmesh() -> ModelSubmesh {
        ModelSubmesh(name: nameValue, indexBuffer: PeerBuffer(buffer ?? MDLMeshBufferData(type: MeshBufferType.index.rawValue, length: 0)),
                     indexCount: Int(count), indexType: IndexBitDepth(rawValue: bits) ?? .uInt32,
                     geometryType: GeometryType(rawValue: geometry) ?? .triangles,
                     material: materialObject.flatMap { ObjCPeers.peer(of: $0.objcObject) as? MDLMaterial }?.engine)
    }

    /// Takes an engine submesh's indices, name, geometry and material.
    func adopt(_ submesh: ModelSubmesh, allocator: NSObject?) {
        nameValue = submesh.name
        buffer = objectBuffer(submesh.indexBuffer, allocator: allocator)
        count = UInt(submesh.indexCount)
        bits = submesh.indexType.rawValue
        geometry = submesh.geometryType.rawValue
        // A material the engine doesn't know (an app's own object) stays as it is.
        if let material = submesh.material { materialObject = MDLMaterial.peer(of: material) }
    }
}

// MARK: Geometry

extension PerryMDLFloat4x4 {
    init(_ matrix: Matrix4x4) {
        self.init(c0: matrix.columns.0, c1: matrix.columns.1, c2: matrix.columns.2, c3: matrix.columns.3)
    }

    var engine: Matrix4x4 { Matrix4x4(c0, c1, c2, c3) }
}

extension PerryMDLBoundingBox {
    /// The engine's box; an engine box with max below min is Perry's empty one.
    init(_ box: BoundingBox) {
        self.init(maxBounds: box.max, minBounds: box.min)
    }

    var engine: BoundingBox { BoundingBox(min: minBounds, max: maxBounds) }
}
