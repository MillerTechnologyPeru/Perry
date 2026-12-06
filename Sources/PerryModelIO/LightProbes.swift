import CPerryModelIO
import PerryObjCInterop
import SceneCore
import SceneModel
import struct FoundationEssentials.URL

// Light probes and photometric lights: MDLLightProbe and MDLPhotometricLight,
// peers holding SceneModel's lights, which project cube maps onto spherical
// harmonics, make a probe's cube maps, place probes over a data source's
// region and read IES profiles. Coefficients pass as NSData of floats.

/// Spherical harmonics coefficients as Model I/O hands them: an NSData of floats, empty before they're made.
func coefficientData(_ values: [Float]?) -> NSObject {
    (values ?? []).withUnsafeBytes { NSMutableData.make($0) }
}

@ObjCClass("MDLLightProbe")
open class MDLLightProbe: MDLLight {
    override func makeLight() -> ModelLight { LightProbe(reflectiveTexture: nil, irradianceTexture: nil) }
    var probe: LightProbe { light as! LightProbe }

    @ObjCMethod("init") public required init() { super.init() }

    @ObjCMethod("initWithReflectiveTexture:irradianceTexture:")
    public init(reflectiveTexture: NSObject?, irradianceTexture: NSObject?) {
        super.init()
        light = LightProbe(reflectiveTexture: MDLTexture.engine(of: reflectiveTexture), irradianceTexture: MDLTexture.engine(of: irradianceTexture))
    }

    @ObjCMethod("reflectiveTexture") func reflectiveTexture() -> MDLTexture? { probe.reflectiveTexture.map(MDLTexture.peer(of:)) }
    @ObjCMethod("irradianceTexture") func irradianceTexture() -> MDLTexture? { probe.irradianceTexture.map(MDLTexture.peer(of:)) }
    @ObjCMethod("sphericalHarmonicsLevel") func sphericalHarmonicsLevel() -> UInt { UInt(probe.sphericalHarmonicsLevel) }
    @ObjCMethod("sphericalHarmonicsCoefficients") func sphericalHarmonicsCoefficients() -> NSObject? {
        coefficientData(probe.sphericalHarmonicsCoefficients)
    }

    @ObjCMethod("generateSphericalHarmonicsFromIrradiance:") func generateSphericalHarmonics(fromIrradiance level: UInt) {
        probe.generateSphericalHarmonics(fromIrradiance: Int(min(level, 3)))
    }

    @ObjCClassMethod("lightProbeWithTextureSize:forLocation:lightsToConsider:objectsToConsider:reflectiveCubemap:irradianceCubemap:")
    static func lightProbe(textureSize: Int, location: NSObject?, lightsToConsider lights: NSObject?, objectsToConsider objects: NSObject?,
                           reflectiveCubemap: NSObject?, irradianceCubemap: NSObject?) -> MDLLightProbe? {
        let scene = EngineScene()
        func engineObjects(_ array: NSObject?) -> [ModelObject] {
            let elements = array?.unsafeCast(to: NSArray.self).elements ?? []
            return elements.compactMap { (ObjCPeers.peer(of: $0.objcObject) as? MDLObject).map(scene.object(for:)) }
        }
        let place = location.map(engineTransform(of:)).map { ModelTransform(matrix: $0.matrix) } ?? ModelTransform()
        guard let made = LightProbe.lightProbe(textureSize: textureSize, location: place,
                                               lightsToConsider: engineObjects(lights).compactMap { $0 as? ModelLight },
                                               objectsToConsider: engineObjects(objects),
                                               reflectiveCubemap: MDLTexture.engine(of: reflectiveCubemap),
                                               irradianceCubemap: MDLTexture.engine(of: irradianceCubemap)) else { return nil }
        // Model I/O's probe keeps an unnamed copy of the reflective cube map, not the texture it was given.
        if let given = made.reflectiveTexture, let texels = given.texelDataWithTopLeftOrigin(), let encoding = given.channelEncoding {
            let copy = ModelTexture(data: texels, topLeftOrigin: true, name: "", dimensions: given.dimensions,
                                    rowStride: given.rowStride, channelCount: given.channelCount,
                                    channelEncoding: encoding, isCube: given.isCube)
            // On macOS the reflective RGBA copy has alpha even when its texels are opaque.
            if Runtime.isMacApp && given.channelCount == 4 { copy.hasAlphaValues = true }
            made.reflectiveTexture = copy
        }
        return MDLObject.adopting(made) as? MDLLightProbe
    }
}

/// An app's MDLLightProbeIrradianceDataSource as the engine's.
final class PeerIrradianceSource: LightProbeIrradianceDataSource {
    let object: NSObject

    init(_ object: NSObject) { self.object = object }

    var boundingBox: BoundingBox {
        get { object.sendBoundingBox().engine }
        set { object.sendSetBoundingBox(PerryMDLBoundingBox(newValue)) }
    }

    var sphericalHarmonicsLevel: Int {
        object.responds(to: "sphericalHarmonicsLevel") ? Int(object.sendSphericalHarmonicsLevel()) : 2
    }

    func sphericalHarmonicsCoefficients(at position: SIMD3<Float>) -> [Float] {
        guard object.responds(to: "sphericalHarmonicsCoefficientsAtPosition:"),
              let data = object.sendSphericalHarmonicsCoefficients(at: PerryMDLFloat3(position))?.unsafeCast(to: NSData.self),
              let bytes = data.bytes() else { return [] }
        let count = Int(data.length()) / MemoryLayout<Float>.stride
        return (0..<count).map { bytes.loadUnaligned(fromByteOffset: $0 * MemoryLayout<Float>.stride, as: Float.self) }
    }
}

extension NSObject {
    @ObjCMethod("boundingBox") func sendBoundingBox() -> PerryMDLBoundingBox
    @ObjCMethod("setBoundingBox:") func sendSetBoundingBox(_ box: PerryMDLBoundingBox)
    @ObjCMethod("sphericalHarmonicsLevel") func sendSphericalHarmonicsLevel() -> UInt
    @ObjCMethod("sphericalHarmonicsCoefficientsAtPosition:") func sendSphericalHarmonicsCoefficients(at position: PerryMDLFloat3) -> NSObject?
}

@ObjCClass("MDLPhotometricLight")
open class MDLPhotometricLight: MDLPhysicallyPlausibleLight {
    override func makeLight() -> ModelLight { PhotometricLight() }
    var photometric: PhotometricLight { light as! PhotometricLight }

    @ObjCMethod("init") public required init() { super.init() }

    /// The light of the IES profile at the URL. Model I/O makes a light whatever the URL, with the defaults when it
    /// can't read a profile there, and so does this.
    @ObjCMethod("initWithIESProfile:") public init(iesProfile url: NSObject?) {
        super.init()
        if let location = URLs.engine(url), let made = PhotometricLight(iesProfile: location) {
            light = made
        } else {
            modelIOWarning("URL provided for IES initialization not valid")
        }
    }

    @ObjCMethod("lightCubeMap") func lightCubeMap() -> MDLTexture? { photometric.lightCubeMap.map(MDLTexture.peer(of:)) }
    @ObjCMethod("sphericalHarmonicsLevel") func sphericalHarmonicsLevel() -> UInt { UInt(photometric.sphericalHarmonicsLevel) }
    @ObjCMethod("sphericalHarmonicsCoefficients") func sphericalHarmonicsCoefficients() -> NSObject? {
        coefficientData(photometric.sphericalHarmonicsCoefficients)
    }

    @ObjCMethod("generateCubemapFromLight:") func generateCubemap(fromLight size: UInt) { photometric.generateCubemap(fromLight: Int(size)) }
    @ObjCMethod("generateSphericalHarmonicsFromLight:") func generateSphericalHarmonics(fromLight level: UInt) {
        photometric.generateSphericalHarmonics(fromLight: Int(level))
    }

    @ObjCMethod("generateTexture:") func generateTexture(_ size: UInt) -> MDLTexture {
        MDLTexture.peer(of: photometric.generateTexture(Int(size)))
    }
}
