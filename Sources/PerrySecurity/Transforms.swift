import FoundationEssentials
import PerryObjCInterop

// Security's synchronous data encoding transforms.
@ObjCConstants
enum TransformKeys {
    static let kSecBase32Encoding = "base32"
    static let kSecBase64Encoding = "base64"
    static let kSecTransformInputAttributeName = "INPUT"
    static let kSecTransformOutputAttributeName = "OUTPUT"
}

final class EncodingTransform {
    let encoding: String
    var input: Data?

    init(_ encoding: String) { self.encoding = encoding }

    func encode(_ data: Data) -> Data {
        if encoding == TransformKeys.kSecBase64Encoding { return data.base64EncodedData() }

        // RFC 4648 base32: emit five bits at a time, high bits first.
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567".utf8)
        var result = Data()
        var bits = 0
        var buffer: UInt16 = 0
        for byte in data {
            buffer = (buffer << 8) | UInt16(byte)
            bits += 8
            while bits >= 5 {
                bits -= 5
                result.append(alphabet[Int((buffer >> bits) & 31)])
            }
        }
        if bits > 0 { result.append(alphabet[Int((buffer << (5 - bits)) & 31)]) }
        while result.count % 8 != 0 { result.append(61) }
        return result
    }
}

@ObjCClass("__SecTransform")
final class SecTransformObject: NSObject {
    static let states = StateTable<EncodingTransform>()

    @ObjCMethod("dealloc")
    func dealloc() {
        SecTransformObject.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: SecTransformObject.objCClass.pointer)
    }
}

@c(_SecEncodeTransformCreate)
public func SecEncodeTransformCreate(_ type: UnsafeMutableRawPointer?,
                                     _ error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> UnsafeMutableRawPointer? {
    guard let type, NSObject(type).isString else {
        Status.report(error, Status.param)
        return nil
    }
    let encoding = NSObject(type).stringValue
    guard encoding == TransformKeys.kSecBase32Encoding || encoding == TransformKeys.kSecBase64Encoding else {
        Status.report(error, Status.unimplemented)
        return nil
    }
    let object = SecTransformObject.objCClass.ownedInstance()
    SecTransformObject.states.set(object, EncodingTransform(encoding))
    return object
}

@c(_SecTransformSetAttribute)
public func SecTransformSetAttribute(_ transform: UnsafeMutableRawPointer?, _ key: UnsafeMutableRawPointer?,
                                     _ value: UnsafeMutableRawPointer?, _ error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Bool {
    guard let state = SecTransformObject.states[transform], let key, NSObject(key).isString,
          NSObject(key).stringValue == TransformKeys.kSecTransformInputAttributeName,
          let value, NSObject(value).isData else {
        Status.report(error, Status.param)
        return false
    }
    state.input = NSData(value).data
    return true
}

@c(_SecTransformExecute)
public func SecTransformExecute(_ transform: UnsafeMutableRawPointer?,
                                _ error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> UnsafeMutableRawPointer? {
    guard let state = SecTransformObject.states[transform], let input = state.input else {
        Status.report(error, Status.param)
        return nil
    }
    return ObjCRuntime.retain(NSData.of(state.encode(input)).objcObject)
}
