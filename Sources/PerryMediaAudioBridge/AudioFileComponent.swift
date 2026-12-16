@_spi(CAudioComponent) import AudioToolbox

// An external plug-in and its caller share a guest ABI. Keep guest CF
// objects, FSRefs and function pointers opaque to the native Swift runtime.
@_cdecl("perry_media_file_method")
public func mediaFileMethod(_ handle: UnsafeMutableRawPointer, _ selector: Int16,
                            _ context: UnsafeMutablePointer<UnsafeMutableRawPointer?>) -> OpaquePointer? {
    guard let (method, storage) = AudioFileComponentMethod(bridgeUnit(handle).0, selector) else { return nil }
    context.pointee = storage
    return method
}
