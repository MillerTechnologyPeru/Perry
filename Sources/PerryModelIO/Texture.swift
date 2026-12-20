import CPerryModelIO
import Glibc
import PerryObjCInterop
import SceneCore
import SceneModel
import struct FoundationEssentials.URL

// Textures: MDLTexture and its kinds, each a peer holding SceneModel's texture
// of the matching class, which makes, flips and mips the texels. A registry
// gives each engine texture one peer, so a sampler hands back the texture it
// was given, and a texture the engine made (an asset's loaded image) gets the
// peer of its class.

@ObjCClass("MDLTexture")
open class MDLTexture: NSObject {
    var engine: ModelTexture = ModelTexture()
    /// Model I/O lets an app say a texture is a cube; the engine knows it from how the texture was made.
    var cubeOverride: Bool?
    /// CGImages handed out, and CGColors made from the engine's colors, +1 until the texture goes.
    var images: [UnsafeMutableRawPointer] = []
    var colors: [String: UnsafeMutableRawPointer] = [:]

    nonisolated(unsafe) static let registry = PeerRegistry<MDLTexture>()

    /// The one peer of an engine texture, of the class that matches it.
    static func peer(of engine: ModelTexture) -> MDLTexture {
        registry.peer(of: engine, holds: \.engine) {
            let kind: MDLTexture.Type = switch engine {
            case is ModelURLTexture: MDLURLTexture.self
            case is ModelCheckerboardTexture: MDLCheckerboardTexture.self
            case is ModelColorSwatchTexture: MDLColorSwatchTexture.self
            case is ModelNoiseTexture: MDLNoiseTexture.self
            case is ModelNormalMapTexture: MDLNormalMapTexture.self
            case is ModelSkyCubeTexture: MDLSkyCubeTexture.self
            default: MDLTexture.self
            }
            let peer = kind.init()
            peer.engine = engine
            return peer
        }
    }

    /// The engine texture of any texture object: a peer's, else none.
    static func engine(of object: NSObject?) -> ModelTexture? {
        object.flatMap { (ObjCPeers.peer(of: $0.objcObject) as? MDLTexture)?.engine }
    }

    @ObjCMethod("init") public required override init() { super.init() }

    /// A peer of a texture made here, registered.
    func registered(_ made: ModelTexture) {
        engine = made
        Self.registry.register(self, for: made)
    }

    deinit {
        images.forEach { CoreGraphics.functions?.releaseImage($0) }
        colors.values.forEach { Colors.releaseFunction?($0) }
    }

    @ObjCMethod("initWithData:topLeftOrigin:name:dimensions:rowStride:channelCount:channelEncoding:isCube:")
    public init(data: NSObject?, topLeftOrigin: Bool, name: String?, dimensions: PerryMDLInt2, rowStride: Int, channelCount: UInt,
                channelEncoding: Int, isCube: Bool) {
        super.init()
        registered(ModelTexture(data: data?.unsafeCast(to: NSData.self).array ?? [], topLeftOrigin: topLeftOrigin, name: name ?? "",
                                dimensions: dimensions.v, rowStride: rowStride, channelCount: Int(channelCount),
                                channelEncoding: TextureChannelEncoding(rawValue: channelEncoding) ?? .uInt8, isCube: isCube))
    }

    /// An image file's texture as Model I/O reads one by name: from the top-left, premultiplied, with no name.
    static func image(at url: URL?) -> MDLTexture? {
        guard let url, let texture = ModelTexture.image(contentsOf: url) else { return nil }
        return peer(of: texture)
    }

    @ObjCClassMethod("textureNamed:") static func named(_ name: String?) -> MDLTexture? { named(name, bundle: nil) }

    /// A file in the bundle, the main bundle without one, else at the path `name`.
    @ObjCClassMethod("textureNamed:bundle:") static func named(_ name: String?, bundle: NSObject?) -> MDLTexture? {
        guard let name, !name.isEmpty else { return nil }
        let bundle = bundle?.unsafeCast(to: NSBundle.self) ?? NSBundle.main()
        if let texture = image(at: URLs.engine(bundle?.url(forResource: name, withExtension: nil))) { return texture }
        return access(name, F_OK) == 0 ? image(at: URL(fileURLWithPath: name)) : nil
    }

    @ObjCClassMethod("textureNamed:assetResolver:") static func named(_ name: String?, assetResolver: NSObject?) -> MDLTexture? {
        guard let name, let assetResolver else { return nil }
        return image(at: URLs.engine(assetResolver.sendResolveAssetNamed(name)))
    }

    @ObjCMethod("name") func name() -> String { engine.name }
    @ObjCMethod("setName:") func setName(_ v: String?) { engine.name = v ?? "" }
    @ObjCMethod("dimensions") func dimensions() -> PerryMDLInt2 { PerryMDLInt2(v: engine.dimensions) }
    @ObjCMethod("rowStride") func rowStride() -> Int { engine.rowStride }
    @ObjCMethod("channelCount") func channelCount() -> UInt { UInt(engine.channelCount) }
    @ObjCMethod("mipLevelCount") func mipLevelCount() -> UInt { UInt(engine.mipLevelCount) }
    @ObjCMethod("channelEncoding") func channelEncoding() -> Int { engine.channelEncoding?.rawValue ?? 0 }
    @ObjCMethod("isCube") func isCube() -> Bool { cubeOverride ?? engine.isCube }
    @ObjCMethod("setIsCube:") func setIsCube(_ v: Bool) { cubeOverride = v }
    @ObjCMethod("hasAlphaValues") func hasAlphaValues() -> Bool { engine.hasAlphaValues }
    @ObjCMethod("setHasAlphaValues:") func setHasAlphaValues(_ v: Bool) { engine.hasAlphaValues = v }

    static func data(_ bytes: [UInt8]?) -> NSObject? { bytes.map { NSMutableData.make($0) } }

    @ObjCMethod("texelDataWithTopLeftOrigin") func topLeftData() -> NSObject? { Self.data(engine.texelDataWithTopLeftOrigin()) }
    @ObjCMethod("texelDataWithBottomLeftOrigin") func bottomLeftData() -> NSObject? { Self.data(engine.texelDataWithBottomLeftOrigin()) }

    @ObjCMethod("texelDataWithTopLeftOriginAtMipLevel:create:") func topLeftData(atMipLevel level: Int, create: Bool) -> NSObject? {
        Self.data(engine.texelDataWithTopLeftOrigin(atMipLevel: level, create: create))
    }

    @ObjCMethod("texelDataWithBottomLeftOriginAtMipLevel:create:") func bottomLeftData(atMipLevel level: Int, create: Bool) -> NSObject? {
        Self.data(engine.texelDataWithBottomLeftOrigin(atMipLevel: level, create: create))
    }

    @ObjCMethod("imageFromTexture") func image() -> UnsafeMutableRawPointer? { image(atLevel: 0) }

    /// A CGImage of a level, which the texture keeps: eight-bit or float RGBA, as Model I/O makes; nil for others.
    @ObjCMethod("imageFromTextureAtLevel:") func image(atLevel level: UInt) -> UnsafeMutableRawPointer? {
        guard let buffer = engine.imageFromTexture(atLevel: Int(level)),
              let image = CoreGraphics.image(buffer) else { return nil }
        images.append(image)
        return image
    }

    /// Writes the first level as a PNG file, whatever type is asked for.
    @ObjCMethod("writeToURL:") func write(to url: NSObject?) -> Bool {
        guard let location = URLs.engine(url) else { return false }
        return engine.write(to: location)
    }

    @ObjCMethod("writeToURL:level:") func write(to url: NSObject?, level: UInt) -> Bool { level == 0 && write(to: url) }
    @ObjCMethod("writeToURL:type:") func write(to url: NSObject?, type: NSObject?) -> Bool { write(to: url) }
    @ObjCMethod("writeToURL:type:level:") func write(to url: NSObject?, type: NSObject?, level: UInt) -> Bool { write(to: url, level: level) }

    /// A CGColor of an engine color, made once and kept.
    func color(_ key: String, _ value: SIMD4<Float>?) -> UnsafeMutableRawPointer? {
        guard let value else { return nil }
        if let color = colors[key] { return color }
        let color = Colors.make(value)
        colors[key] = color
        return color
    }

    /// Forgets a kept color when the engine's changes.
    func forget(_ key: String) {
        if let color = colors.removeValue(forKey: key) { Colors.releaseFunction?(color) }
    }
}

@ObjCClass("MDLURLTexture")
open class MDLURLTexture: MDLTexture {
    var urlObject: NSObject?
    var file: ModelURLTexture? { engine as? ModelURLTexture }

    @ObjCMethod("init") public required init() { super.init() }

    @ObjCMethod("initWithURL:name:") public init(url: NSObject?, name: String?) {
        super.init()
        urlObject = url
        registered(ModelURLTexture(url: URLs.engine(url) ?? URL(fileURLWithPath: ""), name: name ?? ""))
    }

    @ObjCMethod("URL") func url() -> NSObject? { urlObject ?? URLs.object(file?.url) }

    /// A new URL is a new file, read when its texels are next asked for.
    @ObjCMethod("setURL:") func setURL(_ v: NSObject?) {
        urlObject = v
        registered(ModelURLTexture(url: URLs.engine(v) ?? URL(fileURLWithPath: ""), name: engine.name))
    }
}

@ObjCClass("MDLCheckerboardTexture")
open class MDLCheckerboardTexture: MDLTexture {
    var checkerboard: ModelCheckerboardTexture? { engine as? ModelCheckerboardTexture }

    @ObjCMethod("init") public required init() { super.init() }

    @ObjCMethod("initWithDivisions:name:dimensions:channelCount:channelEncoding:color1:color2:")
    public init(divisions: Float, name: String?, dimensions: PerryMDLInt2, channelCount: Int32, channelEncoding: Int,
                color1: UnsafeMutableRawPointer?, color2: UnsafeMutableRawPointer?) {
        super.init()
        registered(ModelCheckerboardTexture(divisions: divisions, name: name ?? "", dimensions: dimensions.v, channelCount: Int(channelCount),
                                            channelEncoding: TextureChannelEncoding(rawValue: channelEncoding) ?? .uInt8,
                                            color1: color1.flatMap(Colors.components) ?? SIMD4(0, 0, 0, 1),
                                            color2: color2.flatMap(Colors.components) ?? SIMD4(1, 1, 1, 1)))
    }

    @ObjCMethod("divisions") func divisions() -> Float { checkerboard?.divisions ?? 0 }
    @ObjCMethod("setDivisions:") func setDivisions(_ v: Float) { checkerboard?.divisions = v }
    @ObjCMethod("color1") func color1() -> UnsafeMutableRawPointer? { color("color1", checkerboard?.color1) }
    @ObjCMethod("color2") func color2() -> UnsafeMutableRawPointer? { color("color2", checkerboard?.color2) }

    @ObjCMethod("setColor1:") func setColor1(_ v: UnsafeMutableRawPointer?) {
        forget("color1")
        if let rgba = v.flatMap(Colors.components) { checkerboard?.color1 = rgba }
    }

    @ObjCMethod("setColor2:") func setColor2(_ v: UnsafeMutableRawPointer?) {
        forget("color2")
        if let rgba = v.flatMap(Colors.components) { checkerboard?.color2 = rgba }
    }
}

@ObjCClass("MDLColorSwatchTexture")
open class MDLColorSwatchTexture: MDLTexture {
    @ObjCMethod("init") public required init() { super.init() }

    @ObjCMethod("initWithColorTemperatureGradientFrom:toColorTemperature:name:textureDimensions:")
    public init(colorTemperatureGradientFrom from: Float, toColorTemperature to: Float, name: String?, textureDimensions: PerryMDLInt2) {
        super.init()
        registered(ModelColorSwatchTexture(colorTemperatureGradientFrom: from, toColorTemperature: to, name: name,
                                           textureDimensions: textureDimensions.v))
    }

    @ObjCMethod("initWithColorGradientFrom:toColor:name:textureDimensions:")
    public init(colorGradientFrom from: UnsafeMutableRawPointer?, toColor to: UnsafeMutableRawPointer?, name: String?,
                textureDimensions: PerryMDLInt2) {
        super.init()
        registered(ModelColorSwatchTexture(colorGradientFrom: from.flatMap(Colors.components) ?? SIMD4(0, 0, 0, 1),
                                           to: to.flatMap(Colors.components) ?? SIMD4(1, 1, 1, 1), name: name,
                                           textureDimensions: textureDimensions.v))
    }
}

@ObjCClass("MDLNoiseTexture")
open class MDLNoiseTexture: MDLTexture {
    @ObjCMethod("init") public required init() { super.init() }

    @ObjCMethod("initScalarNoiseWithSmoothness:name:textureDimensions:channelCount:channelEncoding:grayscale:")
    public init(scalarNoiseWithSmoothness smoothness: Float, name: String?, textureDimensions: PerryMDLInt2, channelCount: Int32,
                channelEncoding: Int, grayscale: Bool) {
        super.init()
        registered(ModelNoiseTexture(scalarNoiseWithSmoothness: smoothness, name: name, textureDimensions: textureDimensions.v,
                                     channelCount: Int(channelCount), channelEncoding: TextureChannelEncoding(rawValue: channelEncoding) ?? .uInt8,
                                     grayscale: grayscale))
    }

    @ObjCMethod("initVectorNoiseWithSmoothness:name:textureDimensions:channelEncoding:")
    public init(vectorNoiseWithSmoothness smoothness: Float, name: String?, textureDimensions: PerryMDLInt2, channelEncoding: Int) {
        super.init()
        registered(ModelNoiseTexture(vectorNoiseWithSmoothness: smoothness, name: name, textureDimensions: textureDimensions.v,
                                     channelEncoding: TextureChannelEncoding(rawValue: channelEncoding) ?? .uInt8))
    }

    @ObjCMethod("initCellularNoiseWithFrequency:name:textureDimensions:channelEncoding:")
    public init(cellularNoiseWithFrequency frequency: Float, name: String?, textureDimensions: PerryMDLInt2, channelEncoding: Int) {
        super.init()
        registered(ModelNoiseTexture(cellularNoiseWithFrequency: frequency, name: name, textureDimensions: textureDimensions.v,
                                     channelEncoding: TextureChannelEncoding(rawValue: channelEncoding) ?? .uInt8))
    }
}

@ObjCClass("MDLNormalMapTexture")
open class MDLNormalMapTexture: MDLTexture {
    @ObjCMethod("init") public required init() { super.init() }

    /// A normal map of a Perry texture's texels; an app's own texture object has none to read here.
    @ObjCMethod("initByGeneratingNormalMapWithTexture:name:smoothness:contrast:")
    public init(byGeneratingNormalMapWithTexture source: NSObject?, name: String?, smoothness: Float, contrast: Float) {
        super.init()
        registered(ModelNormalMapTexture(byGeneratingNormalMapWith: MDLTexture.engine(of: source) ?? ModelTexture(), name: name,
                                         smoothness: smoothness, contrast: contrast))
    }
}

@ObjCClass("MDLSkyCubeTexture")
open class MDLSkyCubeTexture: MDLTexture {
    var sky: ModelSkyCubeTexture? { engine as? ModelSkyCubeTexture }

    @ObjCMethod("init") public required init() { super.init() }

    @ObjCMethod("initWithName:channelEncoding:textureDimensions:turbidity:sunElevation:upperAtmosphereScattering:groundAlbedo:")
    public init(name: String?, channelEncoding: Int, textureDimensions: PerryMDLInt2, turbidity: Float, sunElevation: Float,
                upperAtmosphereScattering: Float, groundAlbedo: Float) {
        super.init()
        registered(ModelSkyCubeTexture(name: name, channelEncoding: TextureChannelEncoding(rawValue: channelEncoding) ?? .uInt8,
                                       textureDimensions: textureDimensions.v, turbidity: turbidity, sunElevation: sunElevation,
                                       upperAtmosphereScattering: upperAtmosphereScattering, groundAlbedo: groundAlbedo))
    }

    @ObjCMethod("initWithName:channelEncoding:textureDimensions:turbidity:sunElevation:sunAzimuth:upperAtmosphereScattering:groundAlbedo:")
    public init(name: String?, channelEncoding: Int, textureDimensions: PerryMDLInt2, turbidity: Float, sunElevation: Float,
                sunAzimuth: Float, upperAtmosphereScattering: Float, groundAlbedo: Float) {
        super.init()
        let sky = ModelSkyCubeTexture(name: name, channelEncoding: TextureChannelEncoding(rawValue: channelEncoding) ?? .uInt8,
                                      textureDimensions: textureDimensions.v, turbidity: turbidity, sunElevation: sunElevation,
                                      upperAtmosphereScattering: upperAtmosphereScattering, groundAlbedo: groundAlbedo)
        if sunAzimuth != 0 {
            sky.sunAzimuth = sunAzimuth
            sky.updateTexture()
        }
        registered(sky)
    }

    @ObjCMethod("updateTexture") func updateTexture() { sky?.updateTexture() }

    @ObjCMethod("turbidity") func turbidity() -> Float { sky?.turbidity ?? 0 }
    @ObjCMethod("setTurbidity:") func setTurbidity(_ v: Float) { sky?.turbidity = v }
    @ObjCMethod("sunElevation") func sunElevation() -> Float { sky?.sunElevation ?? 0 }
    @ObjCMethod("setSunElevation:") func setSunElevation(_ v: Float) { sky?.sunElevation = v }
    @ObjCMethod("sunAzimuth") func sunAzimuth() -> Float { sky?.sunAzimuth ?? 0 }
    @ObjCMethod("setSunAzimuth:") func setSunAzimuth(_ v: Float) { sky?.sunAzimuth = v }
    @ObjCMethod("upperAtmosphereScattering") func upperAtmosphereScattering() -> Float { sky?.upperAtmosphereScattering ?? 0 }
    @ObjCMethod("setUpperAtmosphereScattering:") func setUpperAtmosphereScattering(_ v: Float) { sky?.upperAtmosphereScattering = v }
    @ObjCMethod("groundAlbedo") func groundAlbedo() -> Float { sky?.groundAlbedo ?? 0 }
    @ObjCMethod("setGroundAlbedo:") func setGroundAlbedo(_ v: Float) { sky?.groundAlbedo = v }
    @ObjCMethod("horizonElevation") func horizonElevation() -> Float { sky?.horizonElevation ?? 0 }
    @ObjCMethod("setHorizonElevation:") func setHorizonElevation(_ v: Float) { sky?.horizonElevation = v }
    @ObjCMethod("groundColor") func groundColor() -> UnsafeMutableRawPointer? { color("groundColor", sky?.groundColor) }

    @ObjCMethod("setGroundColor:") func setGroundColor(_ v: UnsafeMutableRawPointer?) {
        forget("groundColor")
        sky?.groundColor = v.flatMap(Colors.components)
    }

    @ObjCMethod("gamma") func gamma() -> Float { sky?.gamma ?? 0 }
    @ObjCMethod("setGamma:") func setGamma(_ v: Float) { sky?.gamma = v }
    @ObjCMethod("exposure") func exposure() -> Float { sky?.exposure ?? 0 }
    @ObjCMethod("setExposure:") func setExposure(_ v: Float) { sky?.exposure = v }
    @ObjCMethod("brightness") func brightness() -> Float { sky?.brightness ?? 0 }
    @ObjCMethod("setBrightness:") func setBrightness(_ v: Float) { sky?.brightness = v }
    @ObjCMethod("contrast") func contrast() -> Float { sky?.contrast ?? 0 }
    @ObjCMethod("setContrast:") func setContrast(_ v: Float) { sky?.contrast = v }
    @ObjCMethod("saturation") func saturation() -> Float { sky?.saturation ?? 0 }
    @ObjCMethod("setSaturation:") func setSaturation(_ v: Float) { sky?.saturation = v }

    @ObjCMethod("highDynamicRangeCompression") func highDynamicRangeCompression() -> PerryMDLFloat2 {
        PerryMDLFloat2(v: sky?.highDynamicRangeCompression ?? .zero)
    }

    @ObjCMethod("setHighDynamicRangeCompression:") func setHighDynamicRangeCompression(_ v: PerryMDLFloat2) {
        sky?.highDynamicRangeCompression = v.v
    }
}

/// CoreGraphics' image functions, for a texture's CGImage.
enum CoreGraphics {
    typealias ColorSpaceCreate = @convention(c) () -> UnsafeMutableRawPointer?
    typealias ProviderCreate = @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer?, Int, UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?
    typealias ImageCreate = @convention(c) (Int, Int, Int, Int, Int, UnsafeMutableRawPointer?, UInt32, UnsafeMutableRawPointer?,
                                            UnsafeRawPointer?, Bool, Int32) -> UnsafeMutableRawPointer?
    typealias Release = @convention(c) (UnsafeMutableRawPointer?) -> Void

    struct Functions {
        let deviceRGB: ColorSpaceCreate
        let makeProvider: ProviderCreate
        let makeImage: ImageCreate
        let releaseSpace: Release
        let releaseProvider: Release
        let releaseImage: Release
    }

    static let functions: Functions? = {
        let path = "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics"
        guard let lookup = Runtime.lookup, let deviceRGB = lookup(path, "_CGColorSpaceCreateDeviceRGB"),
              let makeProvider = lookup(path, "_CGDataProviderCreateWithData"), let makeImage = lookup(path, "perry_native_CGImageCreate"),
              let releaseSpace = lookup(path, "_CGColorSpaceRelease"), let releaseProvider = lookup(path, "_CGDataProviderRelease"),
              let releaseImage = lookup(path, "_CGImageRelease") else { return nil }
        return Functions(deviceRGB: unsafeBitCast(deviceRGB, to: ColorSpaceCreate.self),
                         makeProvider: unsafeBitCast(makeProvider, to: ProviderCreate.self),
                         makeImage: unsafeBitCast(makeImage, to: ImageCreate.self),
                         releaseSpace: unsafeBitCast(releaseSpace, to: Release.self),
                         releaseProvider: unsafeBitCast(releaseProvider, to: Release.self),
                         releaseImage: unsafeBitCast(releaseImage, to: Release.self))
    }()

    /// A new CGImage, +1, of eight-bit RGBA (premultiplied last, big-endian words) or float RGBA (premultiplied last,
    /// little-endian float components), as Model I/O makes them; nil for other pixels.
    static func image(_ buffer: ImageBuffer) -> UnsafeMutableRawPointer? {
        let (bitsPerComponent, bitmapInfo): (Int, UInt32)
        switch buffer.format {
        case .rgba8: (bitsPerComponent, bitmapInfo) = (8, 0x4001)
        case .rgba32Float: (bitsPerComponent, bitmapInfo) = (32, 0x2101)
        default: return nil
        }
        guard let functions, let space = functions.deviceRGB() else { return nil }
        defer { functions.releaseSpace(space) }
        let provider = buffer.pixels.withUnsafeBytes { functions.makeProvider(nil, $0.baseAddress, $0.count, nil) }
        guard let provider else { return nil }
        defer { functions.releaseProvider(provider) }
        return functions.makeImage(buffer.width, buffer.height, bitsPerComponent, bitsPerComponent * 4, buffer.bytesPerRow, space,
                                   bitmapInfo, provider, nil, true, 0)
    }
}
