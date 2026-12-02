import CPerryModelIO
import Glibc
import PerryObjCInterop
import SceneCore
import SceneModel

// MDLMesh: vertex buffers laid out by a vertex descriptor, a vertex count
// and submeshes, which an app reads and changes in place. SceneModel's
// ModelMesh does the work: its generators make the shapes, and each modifier
// runs on a view of the peer's own buffers (Bridge.swift), the peer taking
// back the buffers, descriptor and submeshes it leaves.

@ObjCClass("MDLMesh")
open class MDLMesh: MDLObject {
    var buffers: [NSObject] = []
    var count = 0
    var descriptor = MDLVertexDescriptor(VertexDescriptor.empty)
    var submeshArray: NSMutableArray? = NSMutableArray.empty()
    var allocatorObject: NSObject = MDLMeshBufferDataAllocator()

    @ObjCMethod("init") public required init() { super.init() }

    @ObjCMethod("initWithBufferAllocator:") public init(bufferAllocator: NSObject?) {
        if let bufferAllocator { allocatorObject = bufferAllocator }
        super.init()
    }

    @ObjCMethod("initWithVertexBuffer:vertexCount:descriptor:submeshes:")
    public init(vertexBuffer: NSObject?, vertexCount: UInt, descriptor: NSObject?, submeshes: NSObject?) {
        super.init()
        setUp(buffers: vertexBuffer.map { [$0] } ?? [], vertexCount: vertexCount, descriptor: descriptor, submeshes: submeshes)
    }

    @ObjCMethod("initWithVertexBuffers:vertexCount:descriptor:submeshes:")
    public init(vertexBuffers: NSObject?, vertexCount: UInt, descriptor: NSObject?, submeshes: NSObject?) {
        super.init()
        setUp(buffers: vertexBuffers.map { $0.unsafeCast(to: NSArray.self).elements } ?? [], vertexCount: vertexCount,
              descriptor: descriptor, submeshes: submeshes)
    }

    func setUp(buffers: [NSObject], vertexCount: UInt, descriptor: NSObject?, submeshes: NSObject?) {
        self.buffers = buffers
        count = Int(vertexCount)
        if let descriptor { self.descriptor = MDLVertexDescriptor(VertexDescriptor(object: descriptor)) }
        submeshArray = NSMutableArray.with(submeshes.map { $0.unsafeCast(to: NSArray.self).elements } ?? [])
        if let allocator = buffers.first?.sendAllocator() { allocatorObject = allocator }
    }

    /// A mesh of the engine's, its buffers made by `allocator`.
    convenience init(_ mesh: ModelMesh) {
        self.init()
        nameValue = mesh.name
        adopt(mesh)
    }

    // MARK: Generators

    /// The engine's allocator for a generator's `allocator` argument: Perry's own when there is none.
    static func engineAllocator(_ allocator: NSObject?) -> PeerAllocator {
        PeerAllocator(allocator ?? MDLMeshBufferDataAllocator())
    }

    /// Takes a generated mesh: its name, buffers, descriptor and submesh.
    func load(_ mesh: ModelMesh) {
        nameValue = mesh.name
        adopt(mesh)
    }

    static func geometry(_ value: Int) -> GeometryType { GeometryType(rawValue: value) ?? .triangles }

    @ObjCMethod("initBoxWithExtent:segments:inwardNormals:geometryType:allocator:")
    public init(boxWithExtent extent: PerryMDLFloat3, segments: PerryMDLUInt3, inwardNormals: Bool, geometryType: Int, allocator: NSObject?) {
        super.init()
        load(ModelMesh.box(extent: extent.v, segments: segments.v, inwardNormals: inwardNormals, geometryType: Self.geometry(geometryType),
                           allocator: Self.engineAllocator(allocator)))
    }

    @ObjCMethod("initSphereWithExtent:segments:inwardNormals:geometryType:allocator:")
    public init(sphereWithExtent extent: PerryMDLFloat3, segments: PerryMDLUInt2, inwardNormals: Bool, geometryType: Int, allocator: NSObject?) {
        super.init()
        load(ModelMesh.sphere(extent: extent.v, segments: segments.v, inwardNormals: inwardNormals, geometryType: Self.geometry(geometryType),
                              allocator: Self.engineAllocator(allocator)))
    }

    @ObjCMethod("initHemisphereWithExtent:segments:inwardNormals:cap:geometryType:allocator:")
    public init(hemisphereWithExtent extent: PerryMDLFloat3, segments: PerryMDLUInt2, inwardNormals: Bool, cap: Bool, geometryType: Int,
                allocator: NSObject?) {
        super.init()
        load(ModelMesh.hemisphere(extent: extent.v, segments: segments.v, inwardNormals: inwardNormals, cap: cap,
                                  geometryType: Self.geometry(geometryType), allocator: Self.engineAllocator(allocator)))
    }

    @ObjCMethod("initCylinderWithExtent:segments:inwardNormals:topCap:bottomCap:geometryType:allocator:")
    public init(cylinderWithExtent extent: PerryMDLFloat3, segments: PerryMDLUInt2, inwardNormals: Bool, topCap: Bool, bottomCap: Bool,
                geometryType: Int, allocator: NSObject?) {
        super.init()
        load(ModelMesh.cylinder(extent: extent.v, segments: segments.v, inwardNormals: inwardNormals, topCap: topCap, bottomCap: bottomCap,
                                geometryType: Self.geometry(geometryType), allocator: Self.engineAllocator(allocator)))
    }

    @ObjCMethod("initCapsuleWithExtent:cylinderSegments:hemisphereSegments:inwardNormals:geometryType:allocator:")
    public init(capsuleWithExtent extent: PerryMDLFloat3, cylinderSegments: PerryMDLUInt2, hemisphereSegments: Int32, inwardNormals: Bool,
                geometryType: Int, allocator: NSObject?) {
        super.init()
        load(ModelMesh.capsule(extent: extent.v, cylinderSegments: cylinderSegments.v, hemisphereSegments: hemisphereSegments,
                               inwardNormals: inwardNormals, geometryType: Self.geometry(geometryType),
                               allocator: Self.engineAllocator(allocator)))
    }

    @ObjCMethod("initConeWithExtent:segments:inwardNormals:cap:geometryType:allocator:")
    public init(coneWithExtent extent: PerryMDLFloat3, segments: PerryMDLUInt2, inwardNormals: Bool, cap: Bool, geometryType: Int,
                allocator: NSObject?) {
        super.init()
        load(ModelMesh.cone(extent: extent.v, segments: segments.v, inwardNormals: inwardNormals, cap: cap,
                            geometryType: Self.geometry(geometryType), allocator: Self.engineAllocator(allocator)))
    }

    @ObjCMethod("initPlaneWithExtent:segments:geometryType:allocator:")
    public init(planeWithExtent extent: PerryMDLFloat3, segments: PerryMDLUInt2, geometryType: Int, allocator: NSObject?) {
        super.init()
        load(ModelMesh.plane(extent: extent.v, segments: segments.v, geometryType: Self.geometry(geometryType),
                             allocator: Self.engineAllocator(allocator)))
    }

    @ObjCMethod("initIcosahedronWithExtent:inwardNormals:geometryType:allocator:")
    public init(icosahedronWithExtent extent: PerryMDLFloat3, inwardNormals: Bool, geometryType: Int, allocator: NSObject?) {
        super.init()
        load(ModelMesh.icosahedron(extent: extent.v, inwardNormals: inwardNormals, geometryType: Self.geometry(geometryType),
                                   allocator: Self.engineAllocator(allocator)))
    }

    /// Catmull–Clark subdivision of one submesh; a source the engine can't subdivide leaves the mesh empty.
    @ObjCMethod("initMeshBySubdividingMesh:submeshIndex:subdivisionLevels:allocator:")
    public init(meshBySubdividingMesh mesh: NSObject?, submeshIndex: Int32, subdivisionLevels: UInt32, allocator: NSObject?) {
        super.init()
        if let source = mesh.flatMap({ ObjCPeers.peer(of: $0.objcObject) as? MDLMesh }),
           let subdivided = ModelMesh.subdividing(source.engineMesh(), submeshIndex: Int(submeshIndex), levels: Int(subdivisionLevels),
                                                  allocator: Self.engineAllocator(allocator ?? source.allocatorObject)) {
            load(subdivided)
        }
    }

    @ObjCClassMethod("newSubdividedMesh:submeshIndex:subdivisionLevels:")
    static func newSubdividedMesh(_ mesh: NSObject?, submeshIndex: UInt, subdivisionLevels: UInt) -> MDLMesh? {
        guard let source = mesh.flatMap({ ObjCPeers.peer(of: $0.objcObject) as? MDLMesh }),
              let subdivided = ModelMesh.subdividing(source.engineMesh(), submeshIndex: Int(submeshIndex), levels: Int(subdivisionLevels),
                                                     allocator: engineAllocator(source.allocatorObject)) else { return nil }
        return MDLMesh(subdivided)
    }

    @ObjCClassMethod("newBoxWithDimensions:segments:geometryType:inwardNormals:allocator:")
    static func newBox(dimensions: PerryMDLFloat3, segments: PerryMDLUInt3, geometryType: Int, inwardNormals: Bool, allocator: NSObject?) -> MDLMesh {
        MDLMesh(ModelMesh.newBox(dimensions: dimensions.v, segments: segments.v, geometryType: geometry(geometryType),
                                 inwardNormals: inwardNormals, allocator: engineAllocator(allocator)))
    }

    @ObjCClassMethod("newEllipsoidWithRadii:radialSegments:verticalSegments:geometryType:inwardNormals:hemisphere:allocator:")
    static func newEllipsoid(radii: PerryMDLFloat3, radialSegments: UInt, verticalSegments: UInt, geometryType: Int, inwardNormals: Bool,
                             hemisphere: Bool, allocator: NSObject?) -> MDLMesh {
        MDLMesh(ModelMesh.newEllipsoid(radii: radii.v, radialSegments: Int(radialSegments), verticalSegments: Int(verticalSegments),
                                       geometryType: geometry(geometryType), inwardNormals: inwardNormals, hemisphere: hemisphere,
                                       allocator: engineAllocator(allocator)))
    }

    @ObjCClassMethod("newCylinderWithHeight:radii:radialSegments:verticalSegments:geometryType:inwardNormals:allocator:")
    static func newCylinder(height: Float, radii: PerryMDLFloat2, radialSegments: UInt, verticalSegments: UInt, geometryType: Int,
                            inwardNormals: Bool, allocator: NSObject?) -> MDLMesh {
        MDLMesh(ModelMesh.newCylinder(height: height, radii: radii.v, radialSegments: Int(radialSegments), verticalSegments: Int(verticalSegments),
                                      geometryType: geometry(geometryType), inwardNormals: inwardNormals, allocator: engineAllocator(allocator)))
    }

    @ObjCClassMethod("newCapsuleWithHeight:radii:radialSegments:verticalSegments:hemisphereSegments:geometryType:inwardNormals:allocator:")
    static func newCapsule(height: Float, radii: PerryMDLFloat2, radialSegments: UInt, verticalSegments: UInt, hemisphereSegments: UInt,
                           geometryType: Int, inwardNormals: Bool, allocator: NSObject?) -> MDLMesh {
        MDLMesh(ModelMesh.newCapsule(height: height, radii: radii.v, radialSegments: Int(radialSegments), verticalSegments: Int(verticalSegments),
                                     hemisphereSegments: Int(hemisphereSegments), geometryType: geometry(geometryType),
                                     inwardNormals: inwardNormals, allocator: engineAllocator(allocator)))
    }

    @ObjCClassMethod("newEllipticalConeWithHeight:radii:radialSegments:verticalSegments:geometryType:inwardNormals:allocator:")
    static func newEllipticalCone(height: Float, radii: PerryMDLFloat2, radialSegments: UInt, verticalSegments: UInt, geometryType: Int,
                                  inwardNormals: Bool, allocator: NSObject?) -> MDLMesh {
        MDLMesh(ModelMesh.newEllipticalCone(height: height, radii: radii.v, radialSegments: Int(radialSegments),
                                            verticalSegments: Int(verticalSegments), geometryType: geometry(geometryType),
                                            inwardNormals: inwardNormals, allocator: engineAllocator(allocator)))
    }

    @ObjCClassMethod("newPlaneWithDimensions:segments:geometryType:allocator:")
    static func newPlane(dimensions: PerryMDLFloat2, segments: PerryMDLUInt2, geometryType: Int, allocator: NSObject?) -> MDLMesh {
        MDLMesh(ModelMesh.newPlane(dimensions: dimensions.v, segments: segments.v, geometryType: geometry(geometryType),
                                   allocator: engineAllocator(allocator)))
    }

    @ObjCClassMethod("newIcosahedronWithRadius:inwardNormals:geometryType:allocator:")
    static func newIcosahedron(radius: Float, inwardNormals: Bool, geometryType: Int, allocator: NSObject?) -> MDLMesh {
        MDLMesh(ModelMesh.newIcosahedron(radius: radius, inwardNormals: inwardNormals, geometryType: geometry(geometryType),
                                         allocator: engineAllocator(allocator)))
    }

    @ObjCClassMethod("newIcosahedronWithRadius:inwardNormals:allocator:")
    static func newIcosahedron(radius: Float, inwardNormals: Bool, allocator: NSObject?) -> MDLMesh {
        MDLMesh(ModelMesh.newIcosahedron(radius: radius, inwardNormals: inwardNormals, allocator: engineAllocator(allocator)))
    }

    // MARK: Properties

    var submeshes: [MDLSubmesh] {
        submeshArray?.elements.compactMap { ObjCPeers.peer(of: $0.objcObject) as? MDLSubmesh } ?? []
    }

    @ObjCMethod("vertexDescriptor") func vertexDescriptor() -> MDLVertexDescriptor { descriptor }

    /// A new layout: the engine converts the attributes it shares with the old one by name to their new formats and
    /// places, and initializes the rest.
    @ObjCMethod("setVertexDescriptor:") func setVertexDescriptor(_ newDescriptor: NSObject?) {
        guard let newDescriptor else { return }
        let value = VertexDescriptor(object: newDescriptor)
        apply { $0.vertexDescriptor = value }
    }

    @ObjCMethod("vertexCount") func vertexCount() -> UInt { UInt(count) }

    /// As in Model I/O, a new count changes nothing else: the buffers keep their size.
    @ObjCMethod("setVertexCount:") func setVertexCount(_ newCount: UInt) { count = Int(newCount) }

    @ObjCMethod("vertexBuffers") func vertexBuffers() -> NSObject { NSArray.of(buffers) }
    @ObjCMethod("setVertexBuffers:") func setVertexBuffers(_ array: NSObject?) {
        buffers = array.map { $0.unsafeCast(to: NSArray.self).elements } ?? []
    }

    @ObjCMethod("submeshes") func submeshesObject() -> NSObject? { submeshArray }
    @ObjCMethod("setSubmeshes:") func setSubmeshes(_ array: NSObject?) {
        submeshArray = array.map { NSMutableArray.with($0.unsafeCast(to: NSArray.self).elements) }
    }

    @ObjCMethod("allocator") func allocator() -> NSObject { allocatorObject }

    override func makeEngineObject() -> ModelObject { engineMesh() }

    /// The engine's box, min 0 and max -1 for a mesh that references no vertices, as Model I/O reports it.
    @ObjCMethod("boundingBox") func boundingBox() -> PerryMDLBoundingBox { PerryMDLBoundingBox(engineMesh().boundingBox) }

    // MARK: Attribute data

    /// Every vertex's value of the attribute named `name`, as four floats.
    func read(named name: String) -> [SIMD4<Float>]? { engineMesh().attributeValues(named: name) }

    /// An attribute data object over the engine's: its buffer's bytes, through the buffer's map.
    func attributeData(_ data: VertexAttributeData) -> MDLVertexAttributeData {
        let buffer = objectBuffer(data.buffer, allocator: allocatorObject)
        let map: NSObject? = (ObjCPeers.peer(of: buffer.objcObject) as? MDLMeshBufferData)?.map() ?? buffer.sendMap()
        let start = map.flatMap { ObjCPeers.peer(of: $0.objcObject) as? MDLMeshBufferMap }?.pointer ?? map?.sendBytes()
        return MDLVertexAttributeData(map: map, start: start.map { $0 + data.offset }, stride: data.stride, format: data.format.rawValue,
                                      bufferSize: data.bufferSize - data.offset)
    }

    @ObjCMethod("vertexAttributeDataForAttributeNamed:") func vertexAttributeData(named name: String?) -> MDLVertexAttributeData? {
        guard let name, let data = engineMesh().vertexAttributeData(named: name) else { return nil }
        return attributeData(data)
    }

    /// The attribute converted to `format`, in a new buffer from the mesh's allocator.
    @ObjCMethod("vertexAttributeDataForAttributeNamed:asFormat:")
    func vertexAttributeData(named name: String?, asFormat format: UInt) -> MDLVertexAttributeData? {
        guard let name, let data = engineMesh().vertexAttributeData(named: name, as: VertexFormat(rawValue: format)) else { return nil }
        return attributeData(data)
    }

    /// An app's attribute data object as the engine's: a copy of the bytes it covers, as the one attribute of a
    /// mesh of its own.
    static func engineAttributeData(_ object: NSObject) -> VertexAttributeData? {
        guard let start = object.sendDataStart() else { return nil }
        let format = VertexFormat(rawValue: object.sendFormat())
        let size = max(Int(object.attributeDataBufferSize()), 0)
        let stride = Int(object.sendStride())
        let buffer = ModelDataBuffer(type: .vertex, bytes: Array(UnsafeRawBufferPointer(start: start, count: size)))
        var descriptor = VertexDescriptor()
        descriptor.attributes[0] = VertexAttribute(name: "data", format: format, offset: 0, bufferIndex: 0)
        descriptor.layouts[0] = VertexBufferLayout(stride: stride)
        let holder = ModelMesh(vertexBuffer: buffer, vertexCount: stride > 0 ? size / stride : 0, descriptor: descriptor, submeshes: [])
        return holder.vertexAttributeData(named: "data")
    }

    // MARK: Modifiers

    @ObjCMethod("addAttributeWithName:format:") func addAttribute(name: String?, format: UInt) {
        guard let name else { return }
        apply { $0.addAttribute(named: name, format: VertexFormat(rawValue: format)) }
    }

    @ObjCMethod("addAttributeWithName:format:type:data:stride:")
    func addAttribute(name: String?, format: UInt, type: String?, data: NSObject?, stride: Int) {
        addAttribute(name: name, format: format, type: type, data: data, stride: stride, time: 0)
    }

    @ObjCMethod("addAttributeWithName:format:type:data:stride:time:")
    func addAttribute(name: String?, format: UInt, type: String?, data: NSObject?, stride: Int, time: Double) {
        guard let name else { return }
        let bytes = data.map { $0.unsafeCast(to: NSData.self).array } ?? []
        apply { $0.addAttribute(named: name, format: VertexFormat(rawValue: format), type: type ?? name, data: bytes, stride: stride, time: time) }
    }

    @ObjCMethod("removeAttributeNamed:") func removeAttribute(named name: String?) {
        guard let name else { return }
        apply { $0.removeAttribute(named: name) }
    }

    @ObjCMethod("replaceAttributeNamed:withData:") func replaceAttribute(named name: String?, data: NSObject?) {
        guard let name, let data = data.flatMap(Self.engineAttributeData) else { return }
        apply { $0.replaceAttribute(named: name, with: data) }
    }

    @ObjCMethod("updateAttributeNamed:withData:") func updateAttribute(named name: String?, data: NSObject?) {
        guard let name, let data = data.flatMap(Self.engineAttributeData) else { return }
        apply { $0.updateAttribute(named: name, with: data) }
    }

    @ObjCMethod("makeVerticesUnique") func makeVerticesUnique() { apply { $0.makeVerticesUnique() } }

    @ObjCMethod("makeVerticesUniqueAndReturnError:")
    func makeVerticesUnique(error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Bool {
        apply { $0.makeVerticesUnique() }
        return true
    }

    @ObjCMethod("addNormalsWithAttributeNamed:creaseThreshold:")
    func addNormals(attributeName: String?, creaseThreshold: Float) {
        apply { $0.addNormals(named: attributeName ?? VertexAttributeName.normal, creaseThreshold: creaseThreshold) }
    }

    @ObjCMethod("addTangentBasisForTextureCoordinateAttributeNamed:tangentAttributeNamed:bitangentAttributeNamed:")
    func addTangentBasis(textureCoordinateAttributeName uv: String?, tangentAttributeName: String?, bitangentAttributeName: String?) {
        guard let uv, let tangentAttributeName, let bitangentAttributeName else { return }
        apply { $0.addTangentBasis(textureCoordinateNamed: uv, tangentNamed: tangentAttributeName, bitangentNamed: bitangentAttributeName) }
    }

    @ObjCMethod("addTangentBasisForTextureCoordinateAttributeNamed:normalAttributeNamed:tangentAttributeNamed:")
    func addTangentBasis(textureCoordinateAttributeName uv: String?, normalAttributeName: String?, tangentAttributeName: String?) {
        guard let uv, let normalAttributeName, let tangentAttributeName else { return }
        apply { $0.addTangentBasis(textureCoordinateNamed: uv, normalNamed: normalAttributeName, tangentNamed: tangentAttributeName) }
    }

    @ObjCMethod("addOrthTanBasisForTextureCoordinateAttributeNamed:normalAttributeNamed:tangentAttributeNamed:")
    func addOrthTanBasis(textureCoordinateAttributeName uv: String?, normalAttributeName: String?, tangentAttributeName: String?) {
        guard let uv, let normalAttributeName, let tangentAttributeName else { return }
        apply { $0.addOrthogonalTangentBasis(textureCoordinateNamed: uv, normalNamed: normalAttributeName, tangentNamed: tangentAttributeName) }
    }

    @ObjCMethod("addUnwrappedTextureCoordinatesForAttributeNamed:") func addUnwrappedTextureCoordinates(named name: String?) {
        apply { $0.addUnwrappedTextureCoordinates(named: name ?? VertexAttributeName.textureCoordinate) }
    }

    @ObjCMethod("flipTextureCoordinatesInAttributeNamed:") func flipTextureCoordinates(named name: String?) {
        guard let name else { return }
        apply { $0.flipTextureCoordinates(named: name) }
    }

    // MARK: Baking

    /// Runs an engine bake on the mesh, placed in its hierarchy, with the objects and lights to consider, and takes
    /// back what it changed.
    func bake(objects: NSObject?, lights: NSObject? = nil, _ body: (ModelMesh, [ModelObject], [ModelLight]) -> Bool) -> Bool {
        let peers = submeshes
        let scene = EngineScene()
        _ = scene.object(for: root)
        guard let mesh = scene.object(for: self) as? ModelMesh else { return false }
        func nodes(_ array: NSObject?) -> [ModelObject] {
            (array?.unsafeCast(to: NSArray.self).elements ?? [])
                .compactMap { ObjCPeers.peer(of: $0.objcObject) as? MDLObject }.map { scene.object(for: $0) }
        }
        let done = body(mesh, nodes(objects), nodes(lights).compactMap { $0 as? ModelLight })
        adopt(mesh, submeshPeers: peers)
        return done
    }

    @ObjCMethod("generateAmbientOcclusionTextureWithSize:raysPerSample:attenuationFactor:objectsToConsider:vertexAttributeNamed:materialPropertyNamed:")
    func generateAmbientOcclusionTexture(size: PerryMDLInt2, rays: Int, attenuation: Float, objects: NSObject?, attribute: String?,
                                         property: String?) -> Bool {
        guard let attribute, let property else { return false }
        return bake(objects: objects) { mesh, objects, _ in
            mesh.generateAmbientOcclusionTexture(size: size.v, raysPerSample: rays, attenuationFactor: attenuation, objectsToConsider: objects,
                                                 vertexAttributeNamed: attribute, materialPropertyNamed: property)
        }
    }

    @ObjCMethod("generateAmbientOcclusionTextureWithQuality:attenuationFactor:objectsToConsider:vertexAttributeNamed:materialPropertyNamed:")
    func generateAmbientOcclusionTexture(quality: Float, attenuation: Float, objects: NSObject?, attribute: String?, property: String?) -> Bool {
        guard let attribute, let property else { return false }
        return bake(objects: objects) { mesh, objects, _ in
            mesh.generateAmbientOcclusionTexture(quality: quality, attenuationFactor: attenuation, objectsToConsider: objects,
                                                 vertexAttributeNamed: attribute, materialPropertyNamed: property)
        }
    }

    @ObjCMethod("generateAmbientOcclusionVertexColorsWithRaysPerSample:attenuationFactor:objectsToConsider:vertexAttributeNamed:")
    func generateAmbientOcclusionVertexColors(rays: Int, attenuation: Float, objects: NSObject?, attribute: String?) -> Bool {
        guard let attribute else { return false }
        return bake(objects: objects) { mesh, objects, _ in
            mesh.generateAmbientOcclusionVertexColors(raysPerSample: rays, attenuationFactor: attenuation, objectsToConsider: objects,
                                                      vertexAttributeNamed: attribute)
        }
    }

    @ObjCMethod("generateAmbientOcclusionVertexColorsWithQuality:attenuationFactor:objectsToConsider:vertexAttributeNamed:")
    func generateAmbientOcclusionVertexColors(quality: Float, attenuation: Float, objects: NSObject?, attribute: String?) -> Bool {
        guard let attribute else { return false }
        return bake(objects: objects) { mesh, objects, _ in
            mesh.generateAmbientOcclusionVertexColors(quality: quality, attenuationFactor: attenuation, objectsToConsider: objects,
                                                      vertexAttributeNamed: attribute)
        }
    }

    @ObjCMethod("generateLightMapTextureWithTextureSize:lightsToConsider:objectsToConsider:vertexAttributeNamed:materialPropertyNamed:")
    func generateLightMapTexture(size: PerryMDLInt2, lights: NSObject?, objects: NSObject?, attribute: String?, property: String?) -> Bool {
        guard let attribute, let property else { return false }
        return bake(objects: objects, lights: lights) {
            $0.generateLightMapTexture(size: size.v, lightsToConsider: $2, objectsToConsider: $1, vertexAttributeNamed: attribute,
                                       materialPropertyNamed: property)
        }
    }

    @ObjCMethod("generateLightMapTextureWithQuality:lightsToConsider:objectsToConsider:vertexAttributeNamed:materialPropertyNamed:")
    func generateLightMapTexture(quality: Float, lights: NSObject?, objects: NSObject?, attribute: String?, property: String?) -> Bool {
        guard let attribute, let property else { return false }
        return bake(objects: objects, lights: lights) {
            $0.generateLightMapTexture(quality: quality, lightsToConsider: $2, objectsToConsider: $1, vertexAttributeNamed: attribute,
                                       materialPropertyNamed: property)
        }
    }

    @ObjCMethod("generateLightMapVertexColorsWithLightsToConsider:objectsToConsider:vertexAttributeNamed:")
    func generateLightMapVertexColors(lights: NSObject?, objects: NSObject?, attribute: String?) -> Bool {
        guard let attribute else { return false }
        return bake(objects: objects, lights: lights) {
            $0.generateLightMapVertexColors(lightsToConsider: $2, objectsToConsider: $1, vertexAttributeNamed: attribute)
        }
    }
}
