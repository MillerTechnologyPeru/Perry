import AudioToolbox
import Foundation

@_cdecl("perry_sound_create")
public func mediaSoundCreate(_ path: UnsafePointer<CChar>, _ result: UnsafeMutablePointer<UInt32>) -> Int32 {
    AudioServicesCreateSystemSoundID(URL(fileURLWithPath: String(cString: path)) as NSURL, result)
}

@_cdecl("perry_sound_dispose")
public func mediaSoundDispose(_ id: UInt32) -> Int32 {
    AudioServicesDisposeSystemSoundID(id)
}

public typealias SoundFinished = @convention(c) @Sendable (UInt32, UnsafeMutableRawPointer?) -> Void

@_cdecl("perry_sound_play")
public func mediaSoundPlay(_ id: UInt32, _ alert: UInt8, _ completion: @escaping SoundFinished, _ context: UnsafeMutableRawPointer?) {
    let address = UInt(bitPattern: context)
    let done: @Sendable () -> Void = { completion(id, UnsafeMutableRawPointer(bitPattern: address)) }
    if alert != 0 { AudioServicesPlayAlertSoundWithCompletion(id, done) }
    else { AudioServicesPlaySystemSoundWithCompletion(id, done) }
}

@_cdecl("perry_sound_property")
public func mediaSoundProperty(_ operation: UInt32, _ id: UInt32, _ length: UInt32, _ specifier: UnsafeRawPointer?,
                               _ size: UnsafeMutablePointer<UInt32>?, _ data: UnsafeMutableRawPointer?) -> Int32 {
    guard let specifier, length == 4 else { return kAudio_ParamError }
    switch operation {
    case 0:
        var writable: DarwinBoolean = false
        let status = AudioServicesGetPropertyInfo(id, length, specifier, size, &writable)
        if status == 0 { data?.storeBytes(of: UInt8(writable.boolValue ? 1 : 0), as: UInt8.self) }
        return status
    case 1:
        guard let size else { return kAudio_ParamError }
        return AudioServicesGetProperty(id, length, specifier, size, data)
    default:
        guard let size, let data, size.pointee == 4 else { return kAudio_ParamError }
        return AudioServicesSetProperty(id, length, specifier, size.pointee, data)
    }
}
