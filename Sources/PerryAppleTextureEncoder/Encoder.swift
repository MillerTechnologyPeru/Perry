import CPerryASTC
import PerryObjCInterop

/// at_encoder_t: an object that stands for an encoder's formats, which CPerryASTC keeps by its address.
@ObjCClass("OS_at_encoder")
open class OSATEncoder: NSObject {
    var key: UnsafeMutableRawPointer?

    @ObjCMethod("init")
    public required override init() { super.init() }

    deinit { if let key { perry_ate_unregister(key) } }
}

/// at_encoder_t at_encoder_create(texelType, texelAlphaType, blockType, blockAlphaType, const float *backgroundColor):
/// an encoder (+1), or NULL for formats the library does not have an encoder for.
@c(_at_encoder_create)
public func at_encoder_create(_ texelFormat: UInt32, _ texelAlpha: UInt32, _ blockFormat: UInt32, _ blockAlpha: UInt32,
                              _ backgroundColor: UnsafePointer<Float>?) -> UnsafeMutableRawPointer? {
    guard perry_ate_valid(texelFormat, texelAlpha, blockFormat, blockAlpha) != 0 else { return nil }
    let encoder = OSATEncoder()
    let object = encoder.objcObject
    perry_ate_register(object, texelFormat, texelAlpha, blockFormat, blockAlpha)
    encoder.key = object
    return ObjCRuntime.retain(object)
}
