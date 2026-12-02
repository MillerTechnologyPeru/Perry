import CPerryModelIO
import PerryObjCInterop
import SceneCore
import SceneModel

// Voxels: MDLVoxelArray, a peer holding SceneModel's voxel array, which
// voxelizes an asset's or a mesh's surfaces, answers for indices and places,
// combines arrays and makes meshes of them. Indices pass as NSData of
// MDLVoxelIndex, four 32-bit integers each.

@ObjCClass("MDLVoxelArray")
open class MDLVoxelArray: MDLObject {
    var voxels = VoxelArray(indices: [], boundingBox: BoundingBox(min: .zero, max: .one), voxelExtent: 1)

    override func makeEngineObject() -> ModelObject { voxels }

    @ObjCMethod("init") public required init() { super.init() }

    @ObjCMethod("initWithAsset:divisions:patchRadius:")
    public init(asset: NSObject?, divisions: Int32, patchRadius: Float) {
        super.init()
        voxels = VoxelArray(asset: Self.engineAsset(asset), divisions: divisions, patchRadius: patchRadius)
    }

    @ObjCMethod("initWithAsset:divisions:interiorShells:exteriorShells:patchRadius:")
    public init(asset: NSObject?, divisions: Int32, interiorShells: Int32, exteriorShells: Int32, patchRadius: Float) {
        super.init()
        voxels = VoxelArray(asset: Self.engineAsset(asset), divisions: divisions, interiorShells: interiorShells,
                            exteriorShells: exteriorShells, patchRadius: patchRadius)
    }

    @ObjCMethod("initWithAsset:divisions:interiorNBWidth:exteriorNBWidth:patchRadius:")
    public init(asset: NSObject?, divisions: Int32, interiorNBWidth: Float, exteriorNBWidth: Float, patchRadius: Float) {
        super.init()
        voxels = VoxelArray(asset: Self.engineAsset(asset), divisions: divisions, interiorNBWidth: interiorNBWidth,
                            exteriorNBWidth: exteriorNBWidth, patchRadius: patchRadius)
    }

    @ObjCMethod("initWithData:boundingBox:voxelExtent:")
    public init(data: NSObject?, boundingBox: PerryMDLBoundingBox, voxelExtent: Float) {
        super.init()
        voxels = VoxelArray(indices: Self.indices(data), boundingBox: boundingBox.engine, voxelExtent: voxelExtent)
    }

    static func engineAsset(_ object: NSObject?) -> ModelAsset {
        (object.flatMap { ObjCPeers.peer(of: $0.objcObject) as? MDLAsset }?.engineAsset().asset) ?? ModelAsset()
    }

    static func engineMesh(_ object: NSObject?) -> ModelMesh? {
        object.flatMap { ObjCPeers.peer(of: $0.objcObject) as? MDLMesh }?.engineMesh()
    }

    static func engineVoxels(_ object: NSObject?) -> VoxelArray? {
        object.flatMap { ObjCPeers.peer(of: $0.objcObject) as? MDLVoxelArray }?.voxels
    }

    /// The MDLVoxelIndex values in an NSData.
    static func indices(_ object: NSObject?) -> [VoxelIndex] {
        guard let data = object?.unsafeCast(to: NSData.self), let bytes = data.bytes() else { return [] }
        let count = Int(data.length()) / MemoryLayout<VoxelIndex>.stride
        return (0..<count).map { bytes.loadUnaligned(fromByteOffset: $0 * MemoryLayout<VoxelIndex>.stride, as: VoxelIndex.self) }
    }

    /// An NSData of indices.
    static func data(_ indices: [VoxelIndex]) -> NSObject {
        indices.withUnsafeBytes { NSMutableData.make($0) }
    }

    // MARK: Voxels

    @ObjCMethod("count") func count() -> UInt { UInt(voxels.count) }
    @ObjCMethod("voxelIndices") func voxelIndices() -> NSObject? { Self.data(voxels.voxelIndices()) }

    @ObjCMethod("voxelsWithinExtent:") func voxels(within extent: PerryMDLVoxelIndexExtent) -> NSObject? {
        Self.data(voxels.voxels(within: VoxelIndexExtent(minimumExtent: extent.minimumExtent, maximumExtent: extent.maximumExtent)))
    }

    @ObjCMethod("voxelExistsAtIndex:allowAnyX:allowAnyY:allowAnyZ:allowAnyShell:")
    func voxelExists(atIndex index: PerryMDLInt4, allowAnyX: Bool, allowAnyY: Bool, allowAnyZ: Bool, allowAnyShell: Bool) -> Bool {
        voxels.voxelExists(atIndex: index.v, allowAnyX: allowAnyX, allowAnyY: allowAnyY, allowAnyZ: allowAnyZ, allowAnyShell: allowAnyShell)
    }

    @ObjCMethod("setVoxelAtIndex:") func setVoxel(atIndex index: PerryMDLInt4) { voxels.setVoxel(atIndex: index.v) }

    @ObjCMethod("setVoxelsForMesh:divisions:patchRadius:")
    func setVoxels(for mesh: NSObject?, divisions: Int32, patchRadius: Float) {
        guard let mesh = Self.engineMesh(mesh) else { return }
        voxels.setVoxels(for: mesh, divisions: divisions, patchRadius: patchRadius)
    }

    @ObjCMethod("setVoxelsForMesh:divisions:interiorShells:exteriorShells:patchRadius:")
    func setVoxels(for mesh: NSObject?, divisions: Int32, interiorShells: Int32, exteriorShells: Int32, patchRadius: Float) {
        guard let mesh = Self.engineMesh(mesh) else { return }
        voxels.setVoxels(for: mesh, divisions: divisions, interiorShells: interiorShells, exteriorShells: exteriorShells,
                         patchRadius: patchRadius)
    }

    @ObjCMethod("setVoxelsForMesh:divisions:interiorNBWidth:exteriorNBWidth:patchRadius:")
    func setVoxels(for mesh: NSObject?, divisions: Int32, interiorNBWidth: Float, exteriorNBWidth: Float, patchRadius: Float) {
        guard let mesh = Self.engineMesh(mesh) else { return }
        voxels.setVoxels(for: mesh, divisions: divisions, interiorNBWidth: interiorNBWidth, exteriorNBWidth: exteriorNBWidth,
                         patchRadius: patchRadius)
    }

    @ObjCMethod("unionWithVoxels:") func union(with other: NSObject?) {
        if let other = Self.engineVoxels(other) { voxels.union(with: other) }
    }

    @ObjCMethod("intersectWithVoxels:") func intersect(with other: NSObject?) {
        if let other = Self.engineVoxels(other) { voxels.intersect(with: other) }
    }

    @ObjCMethod("differenceWithVoxels:") func difference(with other: NSObject?) {
        if let other = Self.engineVoxels(other) { voxels.difference(with: other) }
    }

    // MARK: Places

    @ObjCMethod("voxelIndexExtent") func voxelIndexExtent() -> PerryMDLVoxelIndexExtent {
        let extent = voxels.voxelIndexExtent
        return PerryMDLVoxelIndexExtent(minimumExtent: extent.minimumExtent, maximumExtent: extent.maximumExtent)
    }

    @ObjCMethod("boundingBox") func boundingBox() -> PerryMDLBoundingBox { PerryMDLBoundingBox(voxels.voxelBoundingBox) }

    @ObjCMethod("indexOfSpatialLocation:") func index(ofSpatialLocation location: PerryMDLFloat3) -> PerryMDLInt4 {
        PerryMDLInt4(v: voxels.index(ofSpatialLocation: location.v))
    }

    @ObjCMethod("spatialLocationOfIndex:") func spatialLocation(ofIndex index: PerryMDLInt4) -> PerryMDLFloat3 {
        PerryMDLFloat3(voxels.spatialLocation(ofIndex: index.v))
    }

    @ObjCMethod("voxelBoundingBoxAtIndex:") func voxelBoundingBox(atIndex index: PerryMDLInt4) -> PerryMDLBoundingBox {
        PerryMDLBoundingBox(voxels.voxelBoundingBox(atIndex: index.v))
    }

    // MARK: Signed shell field

    @ObjCMethod("convertToSignedShellField") func convertToSignedShellField() { voxels.convertToSignedShellField() }
    @ObjCMethod("isValidSignedShellField") func isValidSignedShellField() -> Bool { voxels.isValidSignedShellField }
    @ObjCMethod("shellFieldInteriorThickness") func shellFieldInteriorThickness() -> Float { voxels.shellFieldInteriorThickness }
    @ObjCMethod("setShellFieldInteriorThickness:") func setShellFieldInteriorThickness(_ v: Float) { voxels.shellFieldInteriorThickness = v }
    @ObjCMethod("shellFieldExteriorThickness") func shellFieldExteriorThickness() -> Float { voxels.shellFieldExteriorThickness }
    @ObjCMethod("setShellFieldExteriorThickness:") func setShellFieldExteriorThickness(_ v: Float) { voxels.shellFieldExteriorThickness = v }

    // MARK: Meshes

    @ObjCMethod("meshUsingAllocator:") func mesh(usingAllocator allocator: NSObject?) -> MDLMesh? {
        voxels.mesh(allocator: MDLMesh.engineAllocator(allocator)).map(MDLMesh.init)
    }

    @ObjCMethod("coarseMesh") func coarseMesh() -> MDLMesh? { coarseMesh(usingAllocator: nil) }

    @ObjCMethod("coarseMeshUsingAllocator:") func coarseMesh(usingAllocator allocator: NSObject?) -> MDLMesh? {
        voxels.coarseMesh(allocator: MDLMesh.engineAllocator(allocator)).map(MDLMesh.init)
    }
}
