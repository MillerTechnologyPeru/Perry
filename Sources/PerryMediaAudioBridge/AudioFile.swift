import AudioToolbox
import Foundation

// Perry converts the caller's CFURL to a filesystem path before crossing
// into Swift. Media owns the returned file until AudioFileClose.
@_cdecl("perry_media_audio_file_open")
public func mediaAudioFileOpen(
    _ path: UnsafePointer<CChar>?, _ permissions: Int8, _ hint: UInt32, _ result: UnsafeMutableRawPointer?
) -> Int32 {
    guard let result else { return kAudio_ParamError }
    let output = result.assumingMemoryBound(to: AudioFileID?.self)
    output.pointee = nil
    guard let path, let permissions = AudioFilePermissions(rawValue: permissions) else { return kAudio_ParamError }
    let url = URL(fileURLWithPath: String(cString: path)) as NSURL
    return AudioToolbox.AudioFileOpenURL(url, permissions, hint, output)
}

@_cdecl("perry_media_audio_file_create")
public func mediaAudioFileCreate(
    _ path: UnsafePointer<CChar>?, _ type: UInt32, _ format: UnsafeRawPointer?,
    _ flags: UInt32, _ result: UnsafeMutableRawPointer?
) -> Int32 {
    guard let result else { return kAudio_ParamError }
    let output = result.assumingMemoryBound(to: AudioFileID?.self)
    output.pointee = nil
    guard let path, let format else { return kAudio_ParamError }
    let url = URL(fileURLWithPath: String(cString: path)) as NSURL
    return AudioToolbox.AudioFileCreateWithURL(url, type, format.assumingMemoryBound(to: AudioStreamBasicDescription.self),
                                               AudioFileFlags(rawValue: flags), output)
}

@_cdecl("perry_media_audio_file_close")
public func mediaAudioFileClose(_ file: UnsafeMutableRawPointer?) -> Int32 {
    guard let file else { return kAudioFileNotOpenError }
    return AudioToolbox.AudioFileClose(OpaquePointer(file))
}

@_cdecl("perry_media_audio_file_get_property_info")
public func mediaAudioFileGetPropertyInfo(
    _ file: UnsafeMutableRawPointer?, _ property: UInt32, _ size: UnsafeMutablePointer<UInt32>?,
    _ writable: UnsafeMutablePointer<UInt32>?
) -> Int32 {
    guard let file else { return kAudioFileNotOpenError }
    return AudioToolbox.AudioFileGetPropertyInfo(OpaquePointer(file), property, size, writable)
}

@_cdecl("perry_media_audio_file_get_property")
public func mediaAudioFileGetProperty(
    _ file: UnsafeMutableRawPointer?, _ property: UInt32, _ size: UnsafeMutablePointer<UInt32>?,
    _ value: UnsafeMutableRawPointer?
) -> Int32 {
    guard let file else { return kAudioFileNotOpenError }
    guard let size, let value else { return kAudio_ParamError }
    return AudioToolbox.AudioFileGetProperty(OpaquePointer(file), property, size, value)
}

@_cdecl("perry_media_audio_file_set_property")
public func mediaAudioFileSetProperty(
    _ file: UnsafeMutableRawPointer?, _ property: UInt32, _ size: UInt32, _ value: UnsafeRawPointer?
) -> Int32 {
    guard let file else { return kAudioFileNotOpenError }
    guard let value else { return kAudio_ParamError }
    return AudioToolbox.AudioFileSetProperty(OpaquePointer(file), property, size, value)
}

@_cdecl("perry_media_audio_file_read_packets")
public func mediaAudioFileReadPackets(
    _ file: UnsafeMutableRawPointer?, _ cache: UInt8, _ bytes: UnsafeMutablePointer<UInt32>?,
    _ descriptions: UnsafeMutableRawPointer?, _ start: Int64, _ packets: UnsafeMutablePointer<UInt32>?,
    _ buffer: UnsafeMutableRawPointer?, _ hasCapacity: UInt8
) -> Int32 {
    guard let file else { return kAudioFileNotOpenError }
    guard let packets, hasCapacity == 0 || bytes != nil else { return kAudio_ParamError }
    let requested = packets.pointee
    var capacity = hasCapacity == 0 ? UInt32.max : bytes!.pointee
    let status = AudioToolbox.AudioFileReadPacketData(
        OpaquePointer(file), cache != 0, &capacity, descriptions?.assumingMemoryBound(to: AudioStreamPacketDescription.self),
        start, packets, buffer)
    if status == 0 {
        bytes?.pointee = capacity
        if hasCapacity != 0, requested > 0, packets.pointee == 0 { return kAudioFileEndOfFileError }
    }
    return status
}

@_cdecl("perry_media_audio_file_read_bytes")
public func mediaAudioFileReadBytes(
    _ file: UnsafeMutableRawPointer?, _ cache: UInt8, _ start: Int64,
    _ bytes: UnsafeMutablePointer<UInt32>?, _ buffer: UnsafeMutableRawPointer?
) -> Int32 {
    guard let file else { return kAudioFileNotOpenError }
    guard let bytes, let buffer else { return kAudio_ParamError }
    return AudioToolbox.AudioFileReadBytes(OpaquePointer(file), cache != 0, start, bytes, buffer)
}

@_cdecl("perry_media_audio_file_write_packets")
public func mediaAudioFileWritePackets(
    _ file: UnsafeMutableRawPointer?, _ cache: UInt8, _ bytes: UInt32, _ descriptions: UnsafeRawPointer?,
    _ start: Int64, _ packets: UnsafeMutablePointer<UInt32>?, _ buffer: UnsafeRawPointer?
) -> Int32 {
    guard let file else { return kAudioFileNotOpenError }
    guard let packets, let buffer else { return kAudio_ParamError }
    return AudioToolbox.AudioFileWritePackets(
        OpaquePointer(file), cache != 0, bytes, descriptions?.assumingMemoryBound(to: AudioStreamPacketDescription.self), start, packets, buffer)
}

@_cdecl("perry_media_audio_file_write_bytes")
public func mediaAudioFileWriteBytes(
    _ file: UnsafeMutableRawPointer?, _ cache: UInt8, _ start: Int64,
    _ bytes: UnsafeMutablePointer<UInt32>?, _ buffer: UnsafeRawPointer?
) -> Int32 {
    guard let file else { return kAudioFileNotOpenError }
    guard let bytes, let buffer else { return kAudio_ParamError }
    return AudioToolbox.AudioFileWriteBytes(OpaquePointer(file), cache != 0, start, bytes, buffer)
}

public typealias FileRead = @convention(c) @Sendable (UnsafeMutableRawPointer?, Int64, UInt32, UnsafeMutableRawPointer, UnsafeMutablePointer<UInt32>) -> Int32
public typealias FileWrite = @convention(c) @Sendable (UnsafeMutableRawPointer?, Int64, UInt32, UnsafeRawPointer, UnsafeMutablePointer<UInt32>) -> Int32
public typealias FileSize = @convention(c) @Sendable (UnsafeMutableRawPointer?) -> Int64
public typealias FileResize = @convention(c) @Sendable (UnsafeMutableRawPointer?, Int64) -> Int32

@_cdecl("perry_media_file_callbacks")
public func mediaFileCallbacks(
    _ user: UnsafeMutableRawPointer?, _ read: FileRead, _ write: FileWrite?, _ size: FileSize, _ resize: FileResize?,
    _ type: UInt32, _ format: UnsafeRawPointer?, _ flags: UInt32, _ result: UnsafeMutablePointer<OpaquePointer?>
) -> Int32 {
    // Media requires a non-null client pointer. Preserve a guest's null refcon.
    let address = UInt(bitPattern: user)
    let context = user ?? UnsafeMutableRawPointer(bitPattern: 1)!
    let reader: AudioFile_ReadProc = { _, position, count, buffer, actual in
        let status = read(UnsafeMutableRawPointer(bitPattern: address), position, count, buffer, actual)
        return status == kAudioFileEndOfFileError ? noErr : status
    }
    let length: AudioFile_GetSizeProc = { _ in size(UnsafeMutableRawPointer(bitPattern: address)) }
    var writer: AudioFile_WriteProc?
    if let write {
        writer = { _, position, count, buffer, actual in
            write(UnsafeMutableRawPointer(bitPattern: address), position, count, buffer, actual)
        }
    }
    var truncate: AudioFile_SetSizeProc?
    if let resize {
        truncate = { _, bytes in resize(UnsafeMutableRawPointer(bitPattern: address), bytes) }
    }
    guard let format else {
        return AudioToolbox.AudioFileOpenWithCallbacks(context, reader, writer, length, truncate, type, result)
    }
    guard let writer, let truncate else { return kAudio_ParamError }
    return AudioToolbox.AudioFileInitializeWithCallbacks(context, reader, writer, length, truncate, type,
        format.assumingMemoryBound(to: AudioStreamBasicDescription.self), AudioFileFlags(rawValue: flags), result)
}

@_cdecl("perry_media_AudioFileCountUserData")
public func mediaAudioFileCountUserData(_ file: OpaquePointer, _ id: UInt32, _ size: UnsafeMutablePointer<UInt32>?) -> Int32 {
    guard let size else { return kAudio_ParamError }
    return AudioToolbox.AudioFileCountUserData(file, id, size)
}

@_cdecl("perry_media_AudioFileGetUserDataSize")
public func mediaAudioFileGetUserDataSize(_ file: OpaquePointer, _ id: UInt32, _ index: UInt32, _ size: UnsafeMutablePointer<UInt32>?) -> Int32 {
    guard let size else { return kAudio_ParamError }
    return AudioToolbox.AudioFileGetUserDataSize(file, id, index, size)
}

@_cdecl("perry_media_AudioFileGetUserDataSize64")
public func mediaAudioFileGetUserDataSize64(_ file: OpaquePointer, _ id: UInt32, _ index: UInt32, _ large: UnsafeMutablePointer<UInt64>?) -> Int32 {
    guard let large else { return kAudio_ParamError }
    return AudioToolbox.AudioFileGetUserDataSize64(file, id, index, large)
}

@_cdecl("perry_media_AudioFileGetUserData")
public func mediaAudioFileGetUserData(_ file: OpaquePointer, _ id: UInt32, _ index: UInt32, _ size: UnsafeMutablePointer<UInt32>?, _ data: UnsafeMutableRawPointer?) -> Int32 {
    guard let size, let data else { return kAudio_ParamError }
    return AudioToolbox.AudioFileGetUserData(file, id, index, size, data)
}

@_cdecl("perry_media_AudioFileGetUserDataAtOffset")
public func mediaAudioFileGetUserDataAtOffset(_ file: OpaquePointer, _ id: UInt32, _ index: UInt32, _ offset: Int64, _ size: UnsafeMutablePointer<UInt32>?, _ data: UnsafeMutableRawPointer?) -> Int32 {
    guard let size, let data else { return kAudio_ParamError }
    return AudioToolbox.AudioFileGetUserDataAtOffset(file, id, index, offset, size, data)
}

@_cdecl("perry_media_AudioFileSetUserData")
public func mediaAudioFileSetUserData(_ file: OpaquePointer, _ id: UInt32, _ index: UInt32, _ bytes: UInt32, _ input: UnsafeRawPointer?) -> Int32 {
    guard let input else { return kAudio_ParamError }
    return AudioToolbox.AudioFileSetUserData(file, id, index, bytes, input)
}

@_cdecl("perry_media_AudioFileRemoveUserData")
public func mediaAudioFileRemoveUserData(_ file: OpaquePointer, _ id: UInt32, _ index: UInt32) -> Int32 {
    return AudioToolbox.AudioFileRemoveUserData(file, id, index)
}

@_cdecl("perry_media_AudioFileOptimize")
public func mediaAudioFileOptimize(_ file: OpaquePointer) -> Int32 {
    return AudioToolbox.AudioFileOptimize(file)
}

@_cdecl("perry_media_AudioFileWritePacketsWithDependencies")
public func mediaAudioFileWritePacketsWithDependencies(_ file: OpaquePointer, _ cache: UInt8, _ bytes: UInt32, _ descriptions: UnsafeRawPointer?, _ dependencies: UnsafeRawPointer?, _ offset: Int64, _ size: UnsafeMutablePointer<UInt32>?, _ input: UnsafeRawPointer?) -> Int32 {
    guard let dependencies, let size, let input else { return kAudio_ParamError }
    return AudioToolbox.AudioFileWritePacketsWithDependencies(file, cache != 0, bytes, descriptions?.assumingMemoryBound(to: AudioStreamPacketDescription.self),
        dependencies.assumingMemoryBound(to: AudioStreamPacketDependencyDescription.self), offset, size, input)
}

public typealias FileLookup = @convention(c) (UnsafePointer<CChar>, UnsafePointer<CChar>) -> UnsafeRawPointer?

// Only guest Core Foundation objects may cross the Darwin ABI.
private struct GuestFileInfo {
    let lookup: FileLookup

    func function<T>(_ name: String, as type: T.Type) -> T? {
        guard let address = lookup("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation", name) else { return nil }
        return unsafeBitCast(address, to: type)
    }

    func string(_ guest: UnsafeRawPointer) -> NSString? {
        typealias Length = @convention(c) (UnsafeRawPointer) -> Int
        typealias Copy = @convention(c) (UnsafeRawPointer, UnsafeMutablePointer<CChar>, Int, UInt32) -> UInt8
        guard let length = function("_CFStringGetLength", as: Length.self),
              let copy = function("_CFStringGetCString", as: Copy.self) else { return nil }
        let count = length(guest)
        guard count >= 0, count <= (Int.max - 1) / 4 else { return nil }
        var buffer = [CChar](repeating: 0, count: count * 4 + 1)
        let capacity = buffer.count
        guard copy(guest, &buffer, capacity, 0x08000100) != 0 else { return nil }
        return buffer.withUnsafeBufferPointer { NSString(utf8String: $0.baseAddress!) }
    }

    func export(_ value: AnyObject) -> UnsafeRawPointer? {
        typealias Create = @convention(c) (UnsafeRawPointer?, UnsafePointer<CChar>, UInt32) -> UnsafeRawPointer?
        typealias ArrayCreate = @convention(c) (UnsafeRawPointer?, UnsafePointer<UnsafeRawPointer?>?, Int, UnsafeRawPointer) -> UnsafeRawPointer?
        typealias Release = @convention(c) (UnsafeRawPointer) -> Void
        guard let create = function("_CFStringCreateWithCString", as: Create.self) else { return nil }
        if let string = value as? String { return create(nil, string, 0x08000100) }
        guard let strings = value as? [String],
              let array = function("_CFArrayCreate", as: ArrayCreate.self),
              let release = function("_CFRelease", as: Release.self),
              let callbacks = lookup("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation", "_kCFTypeArrayCallBacks")
        else { return nil }
        var objects: [UnsafeRawPointer?] = []
        defer { for case let object? in objects { release(object) } }
        for string in strings {
            guard let object = create(nil, string, 0x08000100) else { return nil }
            objects.append(object)
        }
        return array(nil, objects, objects.count, callbacks)
    }
}

@_cdecl("perry_media_file_global")
public func mediaFileGlobal(_ id: UInt32, _ length: UInt32, _ specifier: UnsafeMutableRawPointer?,
                            _ size: UnsafeMutablePointer<UInt32>, _ output: UnsafeMutableRawPointer?,
                            _ lookup: FileLookup) -> Int32 {
    let guest = GuestFileInfo(lookup: lookup)
    func query(_ spec: UnsafeMutableRawPointer?) -> Int32 {
        guard let output else { return AudioToolbox.AudioFileGetGlobalInfoSize(id, length, spec, size) }
        switch id {
        case kAudioFileGlobalInfo_AllExtensions, kAudioFileGlobalInfo_AllUTIs, kAudioFileGlobalInfo_AllMIMETypes,
             kAudioFileGlobalInfo_FileTypeName, kAudioFileGlobalInfo_ExtensionsForType, kAudioFileGlobalInfo_UTIsForType,
             kAudioFileGlobalInfo_MIMETypesForType:
            var object: UnsafeRawPointer?
            let status = AudioToolbox.AudioFileGetGlobalInfo(id, length, spec, size, &object)
            guard status == noErr, let object else { return status }
            let value = Unmanaged<AnyObject>.fromOpaque(object).takeRetainedValue()
            guard let result = guest.export(value) else { return kAudioFileUnspecifiedError }
            output.storeBytes(of: result, as: UnsafeRawPointer.self)
            return noErr
        default:
            return AudioToolbox.AudioFileGetGlobalInfo(id, length, spec, size, output)
        }
    }
    switch id {
    case kAudioFileGlobalInfo_TypesForExtension, kAudioFileGlobalInfo_TypesForUTI, kAudioFileGlobalInfo_TypesForMIMEType:
        guard length == MemoryLayout<UnsafeRawPointer>.size,
              let pointer = specifier?.loadUnaligned(as: UnsafeRawPointer?.self),
              let string = guest.string(pointer) else { return kAudioFileBadPropertySizeError }
        var address = Unmanaged.passUnretained(string).toOpaque()
        return withExtendedLifetime(string) { query(&address) }
    default:
        return query(specifier)
    }
}
