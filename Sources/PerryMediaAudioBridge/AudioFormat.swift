import AudioToolbox

// Keep the C entry points independent of Swift's symbol mangling. The caller
// owns all buffers and the size pointer, as in AudioFormatGetProperty.
@_cdecl("perry_media_audio_format_get_property_info")
public func mediaAudioFormatGetPropertyInfo(
    _ property: UInt32,
    _ specifierSize: UInt32,
    _ specifier: UnsafeRawPointer?,
    _ size: UnsafeMutablePointer<UInt32>?
) -> Int32 {
    var unused: UInt32 = 0
    return withUnsafeMutablePointer(to: &unused) { fallback in
        AudioToolbox.AudioFormatGetPropertyInfo(property, specifierSize, specifier, size ?? fallback)
    }
}

@_cdecl("perry_media_audio_format_get_property")
public func mediaAudioFormatGetProperty(
    _ property: UInt32,
    _ specifierSize: UInt32,
    _ specifier: UnsafeRawPointer?,
    _ size: UnsafeMutablePointer<UInt32>?,
    _ value: UnsafeMutableRawPointer?
) -> Int32 {
    AudioToolbox.AudioFormatGetProperty(property, specifierSize, specifier, size, value)
}
