import PerryObjCInterop
import QuartzCorePrivate

@ObjCClass("CAEDRMetadata")
open class CAEDRMetadata: NSObject {
    private var state: EDRMetadataState = .hlg(ambientViewingEnvironment: nil)

    @ObjCMethod("init") public required override init() { super.init() }

    private static func bytes(_ data: NSObject?) -> [UInt8]? {
        CoreImageMessages.withBytes(of: data?.objcObject) { Array(UnsafeRawBufferPointer(start: $0, count: $1)) }
    }

    private static func make(_ cls: ObjCClass, _ state: EDRMetadataState) -> CAEDRMetadata {
        let metadata = cls.object.allocated().initialized().unsafeCast(to: CAEDRMetadata.self)
        metadata.state = state
        return metadata
    }

    @ObjCClassMethod("HDR10MetadataWithDisplayInfo:contentInfo:opticalOutputScale:")
    static func hdr10(_ cls: ObjCClass, display: NSObject?, content: NSObject?, scale: Float) -> CAEDRMetadata {
        make(cls, .hdr10(display: bytes(display), content: bytes(content), opticalScale: scale))
    }

    @ObjCClassMethod("HDR10MetadataWithMinLuminance:maxLuminance:opticalOutputScale:")
    static func hdr10(_ cls: ObjCClass, minimum: Float, maximum: Float, scale: Float) -> CAEDRMetadata {
        make(cls, .luminance(minimum: minimum, maximum: maximum, opticalScale: scale))
    }

    @ObjCClassMethod("HLGMetadataWithAmbientViewingEnvironment:")
    static func hlg(_ cls: ObjCClass, ambient: NSObject?) -> CAEDRMetadata {
        make(cls, .hlg(ambientViewingEnvironment: bytes(ambient)))
    }

    @ObjCClassMethod("HLGMetadata") static func hlg(_ cls: ObjCClass) -> CAEDRMetadata {
        make(cls, .hlg(ambientViewingEnvironment: nil))
    }

    @ObjCClassMethod("isAvailable") static func isAvailable() -> Bool { false }
    @ObjCClassMethod("supportsSecureCoding") static func supportsSecureCoding() -> Bool { true }

    @ObjCMethod("copyWithZone:")
    func copy(zone: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? { ObjCRuntime.retain(objcObject) }

    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject) {
        super.init()
        func decodeInt(_ key: String) -> Int {
            let call = unsafeBitCast(ObjCRuntime.msgSend, to: (@convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer?, UnsafeMutableRawPointer?) -> Int).self)
            return call(coder.objcObject, ObjCRuntime.selector("decodeIntegerForKey:"), key.objCArgument())
        }
        func decodeFloat(_ key: String) -> Float {
            let call = unsafeBitCast(ObjCRuntime.msgSend, to: (@convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer?, UnsafeMutableRawPointer?) -> Float).self)
            return call(coder.objcObject, ObjCRuntime.selector("decodeFloatForKey:"), key.objCArgument())
        }
        func decodeBytes(_ key: String) -> [UInt8]? {
            let call = unsafeBitCast(ObjCRuntime.msgSend, to: (@convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer?, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?).self)
            let data = call(coder.objcObject, ObjCRuntime.selector("decodeObjectOfClass:forKey:"), ObjCRuntime.classObject("NSData"), key.objCArgument())
            return Self.bytes(data.map(NSObject.init))
        }
        switch decodeInt("kind") {
        case 0: state = .hdr10(display: decodeBytes("display"), content: decodeBytes("content"), opticalScale: decodeFloat("scale"))
        case 1: state = .luminance(minimum: decodeFloat("minimum"), maximum: decodeFloat("maximum"), opticalScale: decodeFloat("scale"))
        default: state = .hlg(ambientViewingEnvironment: decodeBytes("ambient"))
        }
    }

    @ObjCMethod("encodeWithCoder:")
    func encode(with coder: NSObject) {
        func encodeInt(_ value: Int, key: String) {
            let call = unsafeBitCast(ObjCRuntime.msgSend, to: (@convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer?, Int, UnsafeMutableRawPointer?) -> Void).self)
            call(coder.objcObject, ObjCRuntime.selector("encodeInteger:forKey:"), value, key.objCArgument())
        }
        func encodeFloat(_ value: Float, key: String) {
            let call = unsafeBitCast(ObjCRuntime.msgSend, to: (@convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer?, Float, UnsafeMutableRawPointer?) -> Void).self)
            call(coder.objcObject, ObjCRuntime.selector("encodeFloat:forKey:"), value, key.objCArgument())
        }
        func encodeBytes(_ value: [UInt8]?, key: String) {
            guard let value else { return }
            let make = unsafeBitCast(ObjCRuntime.msgSend, to: (@convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer?, UnsafeRawPointer?, Int) -> UnsafeMutableRawPointer?).self)
            let data = value.withUnsafeBytes { make(ObjCRuntime.classObject("NSData"), ObjCRuntime.selector("dataWithBytes:length:"), $0.baseAddress, $0.count) }
            let call = unsafeBitCast(ObjCRuntime.msgSend, to: (@convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer?, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void).self)
            call(coder.objcObject, ObjCRuntime.selector("encodeObject:forKey:"), data, key.objCArgument())
        }
        switch state {
        case let .hdr10(display, content, scale):
            encodeInt(0, key: "kind")
            encodeBytes(display, key: "display")
            encodeBytes(content, key: "content")
            encodeFloat(scale, key: "scale")
        case let .luminance(minimum, maximum, scale):
            encodeInt(1, key: "kind")
            encodeFloat(minimum, key: "minimum")
            encodeFloat(maximum, key: "maximum")
            encodeFloat(scale, key: "scale")
        case let .hlg(ambient):
            encodeInt(2, key: "kind")
            encodeBytes(ambient, key: "ambient")
        }
    }
}
