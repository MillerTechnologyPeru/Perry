import CPerryCoreGraphics
import FoundationEssentials
import CoreGraphicsPrivate
import Glibc
import PerryObjCInterop

/// Bytes from a CFData or a CGDataProvider.
private func bytes(of object: Ref?) -> [UInt8]? {
    guard let object else { return nil }
    if let bytes = DataProviders.bytes(object) { return bytes }
    let wrapped = NSObject(objCArgument: object)
    guard wrapped.isKind(of: ObjCClass(named: "NSData")) else { return nil }
    return wrapped.unsafeCast(to: NSData.self).array
}

@c(_CGColorSpaceCreateWithICCData)
public func CGColorSpaceCreateWithICCData(_ data: Ref?) -> Ref? {
    guard let profile = bytes(of: data), let model = ICCProfiles.model(of: profile) else { return nil }
    return ColorSpaces.make(ColorSpaceState(model: model, name: nil, iccData: profile))
}

@c(_CGColorSpaceCreateWithICCProfile)
public func CGColorSpaceCreateWithICCProfile(_ profile: Ref?) -> Ref? { CGColorSpaceCreateWithICCData(profile) }

@c(_CGColorSpaceCreateWithColorSyncProfile)
public func CGColorSpaceCreateWithColorSyncProfile(_ profile: Ref?, _ options: Ref?) -> Ref? {
    guard let descriptor = ColorSpaces.state(profile)?.descriptor, let bytes = descriptor.iccData,
          let colorSpace = ColorSpaceDescriptor(iccData: bytes) else { return nil }
    return ColorSpaces.make(ColorSpaceState(descriptor: colorSpace))
}

/// The profile's space, or a retained alternate when the profile can't be
/// read; the component count must match the profile's.
@c(_CGColorSpaceCreateICCBased)
public func CGColorSpaceCreateICCBased(_ components: Int, _ range: UnsafePointer<CGFloat>?, _ profile: Ref?, _ alternate: Ref?) -> Ref? {
    if let space = CGColorSpaceCreateWithICCData(profile) {
        if ColorSpaces.state(space)?.components == components { return space }
        ObjCRuntime.release(space)
    }
    return alternate.flatMap { ObjCRuntime.retain($0) }
}

@c(_CGColorSpaceCopyICCData)
public func CGColorSpaceCopyICCData(_ space: Ref?) -> Ref? {
    guard let state = ColorSpaces.state(space), let profile = state.descriptor.iccData else { return nil }
    return NSData.of(profile).objCOwnedReturnValue()
}

/// The older name of CGColorSpaceCopyICCData.
@c(_CGColorSpaceCopyICCProfile)
public func CGColorSpaceCopyICCProfile(_ space: Ref?) -> Ref? { CGColorSpaceCopyICCData(space) }

/// An indexed space: lastIndex + 1 colors, each the base's components as
/// bytes. At most 256 colors, of a base that isn't itself indexed or a
/// pattern.
@c(_CGColorSpaceCreateIndexed)
public func CGColorSpaceCreateIndexed(_ base: Ref?, _ lastIndex: Int, _ table: UnsafePointer<UInt8>?) -> Ref? {
    guard let base, let baseState = ColorSpaces.state(base), baseState.model != 5, baseState.model != 6,
          lastIndex >= 0, lastIndex <= 255, let table else { return nil }
    let entries = Array(UnsafeBufferPointer(start: table, count: (lastIndex + 1) * baseState.components))
    return ColorSpaces.make(ColorSpaceState(model: 5, name: nil, base: base, table: entries))
}

/// A pattern space, colored (no base) or uncolored (a base).
@c(_CGColorSpaceCreatePattern)
public func CGColorSpaceCreatePattern(_ base: Ref?) -> Ref? {
    let descriptor = ColorSpaceDescriptor(model: 6, name: base == nil ? "kCGColorSpaceColoredPattern" : nil,
                                          components: ColorSpaces.state(base)?.components ?? 0)
    return ColorSpaces.make(ColorSpaceState(descriptor: descriptor, base: base))
}

@c(_CGColorSpaceGetBaseColorSpace)
public func CGColorSpaceGetBaseColorSpace(_ space: Ref?) -> Ref? { ColorSpaces.state(space)?.base }

@c(_CGColorSpaceCopyBaseColorSpace)
public func CGColorSpaceCopyBaseColorSpace(_ space: Ref?) -> Ref? { ObjCRuntime.retain(ColorSpaces.state(space)?.base) }

@c(_CGColorSpaceGetColorTableCount)
public func CGColorSpaceGetColorTableCount(_ space: Ref?) -> Int {
    guard let state = ColorSpaces.state(space), state.model == 5,
          let base = ColorSpaces.state(state.base), base.components > 0 else { return 0 }
    return state.table.count / base.components
}

@c(_CGColorSpaceGetColorTable)
public func CGColorSpaceGetColorTable(_ space: Ref?, _ table: UnsafeMutablePointer<UInt8>?) {
    guard let state = ColorSpaces.state(space), state.model == 5, let table else { return }
    table.update(from: state.table, count: state.table.count)
}

// MARK: Property lists

/// Keys of an indexed space's property list, as CoreGraphics names them.
private let baseKey = "kCGIndexedBaseColorSpaceKey", tableKey = "kCGIndexedColorTableKey", lastIndexKey = "kCGLastIndexKey"

/// A space as a property list (+1): its ICC profile as data if it was made
/// from one; a named space's name; a device space's name for it; an indexed
/// space as a dictionary of its base's property list, its table and its last
/// index. Nil for a pattern space, as CoreGraphics gives for special spaces.
@c(_CGColorSpaceCopyPropertyList)
public func CGColorSpaceCopyPropertyList(_ space: Ref?) -> Ref? {
    guard let state = ColorSpaces.state(space) else { return nil }
    if let profile = state.iccData { return NSData.of(profile).objCOwnedReturnValue() }
    if let name = state.descriptor.propertyListName, state.model != 6 { return name.objCOwnedReturnValue() }
    switch state.model {
    case 0: return "kCGColorSpaceDeviceGray".objCOwnedReturnValue()
    case 1: return "kCGColorSpaceDeviceRGB".objCOwnedReturnValue()
    case 2: return "kCGColorSpaceDeviceCMYK".objCOwnedReturnValue()
    case 5:
        guard let base = state.base, let basePropertyList = CGColorSpaceCopyPropertyList(base) else { return nil }
        let entries: [(String, NSObject)] = [(baseKey, NSObject(objCOwned: basePropertyList)), (tableKey, NSData.of(state.table)),
                                             (lastIndexKey, NSObject.number(CGColorSpaceGetColorTableCount(space) - 1))]
        return NSMutableDictionary.of(entries).objCOwnedReturnValue()
    default:
        return nil
    }
}

/// The space a property list from CGColorSpaceCopyPropertyList describes;
/// ICC data and the names CGColorSpaceCreateWithName takes also work.
@c(_CGColorSpaceCreateWithPropertyList)
public func CGColorSpaceCreateWithPropertyList(_ propertyList: Ref?) -> Ref? {
    guard let propertyList else { return nil }
    let object = NSObject(objCArgument: propertyList)
    if object.isKind(of: ObjCClass(named: "NSString")) {
        switch String(objCArgument: propertyList) {
        case "kCGColorSpaceDeviceGray": return CGColorSpaceCreateDeviceGray()
        case "kCGColorSpaceDeviceRGB": return CGColorSpaceCreateDeviceRGB()
        case "kCGColorSpaceDeviceCMYK": return CGColorSpaceCreateDeviceCMYK()
        default: return CGColorSpaceCreateWithName(propertyList)
        }
    }
    if object.isKind(of: ObjCClass(named: "NSData")) { return CGColorSpaceCreateWithICCData(propertyList) }
    guard let dictionary = object.dictionary, let base = dictionary.object(baseKey).flatMap({ CGColorSpaceCreateWithPropertyList($0.objcObject) })
    else { return nil }
    defer { ObjCRuntime.release(base) }
    guard let tableObject = dictionary.object(tableKey), tableObject.isKind(of: ObjCClass(named: "NSData")),
          let lastIndex = dictionary.object(lastIndexKey)?.doubleValue else { return nil }
    let table = tableObject.unsafeCast(to: NSData.self).array
    let needed = (Int(lastIndex) + 1) * (ColorSpaces.state(base)?.components ?? 0)
    guard needed > 0, table.count >= needed else { return nil }
    return table.withUnsafeBufferPointer { CGColorSpaceCreateIndexed(base, Int(lastIndex), $0.baseAddress) }
}

/// ColorSync defaults for the standard spaces with profiles supplied by
/// Core Graphics.
@c(_CMGetDefaultProfileBySpace)
public func CMGetDefaultProfileBySpace(_ space: UInt32, _ profile: UnsafeMutablePointer<Ref?>?) -> Int16 {
    guard let profile else { return -50 }
    profile.pointee = nil
    let state: ColorSpaceState
    switch space {
    case 0x73524742, 0x52474220: // 'sRGB', 'RGB '
        state = ColorSpaceState(model: 1, name: "kCGColorSpaceSRGB")
    case 0x47524159: // 'GRAY'
        state = ColorSpaceState(model: 0, name: "kCGColorSpaceGenericGrayGamma2_2")
    default: return -176 // cmProfileNotFound
    }
    guard let data = state.descriptor.iccData else { return -176 }
    profile.pointee = ColorSpaces.make(ColorSpaceState(model: state.model, name: state.name, iccData: data))
    return 0
}

@c(_CMGetSystemProfile)
public func CMGetSystemProfile(_ profile: UnsafeMutablePointer<Ref?>?) -> Int32 {
    Int32(CMGetDefaultProfileBySpace(0x73524742, profile))
}

@c(_CMGetProfileByAVID)
public func CMGetProfileByAVID(_ display: UInt32, _ profile: UnsafeMutablePointer<Ref?>?) -> Int32 {
    guard display == 1 else {
        profile?.pointee = nil
        return -176  // cmProfileNotFound
    }
    return CMGetSystemProfile(profile)
}

/// CMError NCMGetProfileLocation(CMProfileRef, CMProfileLocation *, UInt32
/// *): the profiles here are in memory, so none has a file (cmNoProfileBase).
/// A null location asks for the size one needs.
@c(_NCMGetProfileLocation)
public func NCMGetProfileLocation(_ profile: Ref?, _ location: UnsafeMutableRawPointer?, _ size: UnsafeMutablePointer<UInt32>?) -> Int32 {
    guard ColorSpaces.state(profile) != nil, let size else { return -50 }
    // The type, then the longest of the locations, a 256-byte path.
    let needed = 258
    if let location {
        guard size.pointee >= UInt32(needed) else { return -50 }
        location.initializeMemory(as: UInt8.self, repeating: 0, count: needed)
    }
    size.pointee = UInt32(needed)
    return 0
}

@c(_CGColorSpaceCreateWithPlatformColorSpace)
public func CGColorSpaceCreateWithPlatformColorSpace(_ profile: Ref?) -> Ref? {
    guard ColorSpaces.state(profile) != nil else { return nil }
    return ObjCRuntime.retain(profile)
}

/// Legacy type distinguishes device and ICC-backed spaces within a model.
@c(_CGColorSpaceGetType)
public func CGColorSpaceGetType(_ space: Ref?) -> Int32 {
    guard let state = ColorSpaces.state(space) else { return 0 }
    if state.iccData != nil || (state.name != nil && state.descriptor.iccData != nil) { return 6 }
    return state.name?.contains("Device") == true && (0...2).contains(state.model) ? 1 : 0
}

@c(_CMOpenProfile)
public func CMOpenProfile(_ profile: UnsafeMutablePointer<Ref?>?, _ location: UnsafeRawPointer?) -> Int32 {
    guard let profile else { return -50 }
    profile.pointee = nil
    // CMProfileLocation is packed to two bytes on 32-bit Darwin.
    guard let location, location.loadUnaligned(as: Int16.self) == 6,
          let buffer = location.loadUnaligned(fromByteOffset: 2, as: UnsafeRawPointer?.self) else { return -50 }
    let length = location.loadUnaligned(fromByteOffset: 2 + MemoryLayout<UnsafeRawPointer>.size, as: UInt32.self)
    guard let count = Int(exactly: length), count >= 132 else { return -176 }
    // The ICC header gives the profile's length as a big-endian UInt32.
    let declared = UInt32(bigEndian: buffer.loadUnaligned(as: UInt32.self))
    guard let size = Int(exactly: declared), size >= 132, size <= count else { return -176 }
    let bytes = Array(UnsafeRawBufferPointer(start: buffer, count: size))
    guard let model = ICCProfiles.model(of: bytes) else { return -176 }
    profile.pointee = ColorSpaces.make(ColorSpaceState(model: model, name: nil, iccData: bytes))
    return 0
}

@c(_CMCopyProfile)
public func CMCopyProfile(_ target: UnsafeMutablePointer<Ref?>?, _ location: UnsafeRawPointer?, _ source: Ref?) -> Int32 {
    guard let target else { return -50 }
    target.pointee = nil
    guard let state = ColorSpaces.state(source), let bytes = state.descriptor.iccData else { return -176 }

    // A null location or cmNoProfileBase requests a memory-only profile.
    switch location?.loadUnaligned(as: Int16.self) ?? 0 {
    case 0:
        break
    case 2: // cmHandleBasedProfile
        typealias ResizeHandle = @convention(c) (Ref, Int) -> Void
        typealias HandleSize = @convention(c) (Ref) -> Int
        let coreServices = "/System/Library/Frameworks/CoreServices.framework/Versions/A/CoreServices"
        guard let handle = location?.loadUnaligned(fromByteOffset: 2, as: Ref?.self),
              let resize = providerSymbolLookup?(coreServices, "_SetHandleSize"),
              let size = providerSymbolLookup?(coreServices, "_GetHandleSize") else { return -50 }
        unsafeBitCast(resize, to: ResizeHandle.self)(handle, bytes.count)
        guard unsafeBitCast(size, to: HandleSize.self)(handle) == bytes.count,
              let storage = handle.load(as: Ref?.self) else { return -108 }
        bytes.withUnsafeBytes { buffer in
            if let base = buffer.baseAddress { storage.copyMemory(from: base, byteCount: buffer.count) }
        }
    default:
        return -50
    }

    target.pointee = ColorSpaces.make(ColorSpaceState(model: state.model, name: state.name, iccData: bytes))
    return 0
}

@c(_CMGetProfileHeader)
public func CMGetProfileHeader(_ profile: Ref?, _ header: UnsafeMutableRawPointer?) -> Int32 {
    guard let header, let state = ColorSpaces.state(profile),
          let bytes = state.descriptor.iccData, bytes.count >= 128 else { return -50 }
    bytes.withUnsafeBytes { data in
        guard let source = data.baseAddress else { return }
        header.copyMemory(from: source, byteCount: 128)
        // ICC files are big-endian. The ColorSync C structure exposes native integers.
        for offset in Array(stride(from: 0, to: 24, by: 4)) + Array(stride(from: 36, to: 84, by: 4)) {
            let value = UInt32(bigEndian: source.loadUnaligned(fromByteOffset: offset, as: UInt32.self))
            header.storeBytes(of: value, toByteOffset: offset, as: UInt32.self)
        }
        for offset in stride(from: 24, to: 36, by: 2) {
            let value = UInt16(bigEndian: source.loadUnaligned(fromByteOffset: offset, as: UInt16.self))
            header.storeBytes(of: value, toByteOffset: offset, as: UInt16.self)
        }
    }
    return 0
}

@c(_CMCloseProfile)
public func CMCloseProfile(_ profile: Ref?) -> Int32 {
    guard let profile else { return -50 }
    ObjCRuntime.release(profile)
    return 0
}

// ColorSync profiles share the retained ICC data used by the legacy CM APIs.
// The tag directory uses big-endian 32-bit offsets relative to the header.
private func profileTags(_ bytes: [UInt8]) -> [(name: String, range: Range<Int>)]? {
    func number(_ offset: Int) -> Int {
        Int(UInt32(bigEndian: bytes.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self) }))
    }
    guard bytes.count >= 132 else { return nil }
    let length = number(0), count = number(128)
    guard length >= 132, length <= bytes.count, count <= (length - 132) / 12 else { return nil }
    var tags: [(String, Range<Int>)] = []
    for i in 0..<count {
        let record = 132 + 12 * i
        let offset = number(record + 4), size = number(record + 8)
        guard offset >= 132 + count * 12, offset <= length, size <= length - offset else { return nil }
        tags.append((String(decoding: bytes[record..<(record + 4)], as: UTF8.self), offset..<(offset + size)))
    }
    return tags
}

@c(_ColorSyncProfileCreate)
public func ColorSyncProfileCreate(_ data: Ref?, _ error: UnsafeMutablePointer<Ref?>?) -> Ref? {
    error?.pointee = nil
    guard let profile = bytes(of: data), let model = ICCProfiles.model(of: profile),
          profileTags(profile) != nil else { return nil }
    return ColorSpaces.make(ColorSpaceState(model: model, name: nil, iccData: profile))
}

@c(_ColorSyncProfileCopyData)
public func ColorSyncProfileCopyData(_ profile: Ref?, _ error: UnsafeMutablePointer<Ref?>?) -> Ref? {
    error?.pointee = nil
    return CGColorSpaceCopyICCData(profile)
}

@c(_ColorSyncProfileCopyTagSignatures)
public func ColorSyncProfileCopyTagSignatures(_ profile: Ref?) -> Ref? {
    guard let state = ColorSpaces.state(profile), let data = state.descriptor.iccData,
          let tags = profileTags(data) else { return nil }
    return NSMutableArray.of(tags.map { NSObject.string($0.name) }).objCOwnedReturnValue()
}

@c(_ColorSyncProfileCopyTag)
public func ColorSyncProfileCopyTag(_ profile: Ref?, _ signature: Ref?) -> Ref? {
    guard let signature, let state = ColorSpaces.state(profile), let data = state.descriptor.iccData,
          let tags = profileTags(data) else { return nil }
    let name = String(objCArgument: signature)
    guard let item = tags.first(where: { $0.name == name }) else { return nil }
    return NSData.of(Array(data[item.range])).objCOwnedReturnValue()
}

@c(_ColorSyncProfileCreateWithDisplayID)
public func ColorSyncProfileCreateWithDisplayID(_ display: UInt32) -> Ref? {
    CGDisplayCopyColorSpace(display)
}

@c(_ColorSyncProfileCopyHeader)
public func ColorSyncProfileCopyHeader(_ profile: Ref?) -> Ref? {
    var header = [UInt8](repeating: 0, count: 128)
    guard header.withUnsafeMutableBytes({ CMGetProfileHeader(profile, $0.baseAddress) }) == 0 else { return nil }
    return NSData.of(header).objCOwnedReturnValue()
}

/// The desc tag contains an ASCII textDescriptionType (ICC v2) or
/// multiLocalizedUnicodeType (v4). Offsets in the latter start at the tag.
private func profileDescription(_ data: [UInt8]) -> String? {
    guard let tag = profileTags(data)?.first(where: { $0.name == "desc" }) else { return nil }
    let bytes = Array(data[tag.range])
    func number(_ offset: Int) -> Int? {
        Int(exactly: UInt32(bigEndian: bytes.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self) }))
    }
    guard bytes.count >= 12, let count = number(8), count > 0 else { return nil }
    if bytes.starts(with: "desc".utf8) {
        guard count <= bytes.count - 12, bytes[11 + count] == 0 else { return nil }
        return String(validating: bytes[12..<(11 + count)], as: UTF8.self)
    }
    guard bytes.starts(with: "mluc".utf8), bytes.count >= 16, number(12) == 12,
          count <= (bytes.count - 16) / 12 else { return nil }
    let locale = Locale.current
    let language = locale.language.languageCode?.identifier ?? "en"
    let region = locale.region?.identifier
    var localized: String?
    var english: String?
    var fallback: String?
    for index in 0..<count {
        let record = 16 + index * 12
        guard let length = number(record + 4), let offset = number(record + 8),
              offset >= 16 + count * 12, offset <= bytes.count, length <= bytes.count - offset,
              length > 0, length.isMultiple(of: 2) else { continue }
        let units = stride(from: offset, to: offset + length, by: 2).map {
            UInt16(bytes[$0]) << 8 | UInt16(bytes[$0 + 1])
        }
        guard let value = String(validating: units, as: UTF16.self) else { continue }
        let code = String(decoding: bytes[record..<(record + 2)], as: UTF8.self)
        if code == language {
            if String(decoding: bytes[(record + 2)..<(record + 4)], as: UTF8.self) == region { return value }
            if localized == nil { localized = value }
        }
        if code == "en", english == nil { english = value }
        if fallback == nil { fallback = value }
    }
    return localized ?? english ?? fallback
}

@c(_ColorSyncProfileCopyDescriptionString)
public func ColorSyncProfileCopyDescriptionString(_ profile: Ref?) -> Ref? {
    guard let data = ColorSpaces.state(profile)?.descriptor.iccData else { return nil }
    return profileDescription(data)?.objCOwnedReturnValue()
}

@ObjCConstants
enum ColorSyncKeys {
    static let kColorSyncProfileHeader = "com.apple.ColorSync.ProfileHeader"
    static let kColorSyncProfileURL = "com.apple.ColorSync.ProfileURL"
    static let kColorSyncProfileDescription = "com.apple.ColorSync.ProfileDescription"
    static let kColorSyncSRGBProfile = "com.apple.ColorSync.sRGB"
    static let kColorSyncGenericRGBProfile = "com.apple.ColorSync.GenericRGB"
    static let kColorSyncGenericGrayProfile = "com.apple.ColorSync.GenericGray"
    static let kColorSyncDisplayP3Profile = "com.apple.ColorSync.DisplayP3"
    static let kColorSyncAdobeRGB1998Profile = "com.apple.ColorSync.AdobeRGB1998"
}

@c(_ColorSyncProfileCreateWithName)
public func ColorSyncProfileCreateWithName(_ name: Ref?) -> Ref? {
    guard let name else { return nil }
    let space: String
    switch String(objCArgument: name) {
    case ColorSyncKeys.kColorSyncSRGBProfile: space = "kCGColorSpaceSRGB"
    case ColorSyncKeys.kColorSyncGenericRGBProfile: space = "kCGColorSpaceGenericRGB"
    case ColorSyncKeys.kColorSyncGenericGrayProfile: space = "kCGColorSpaceGenericGray"
    case ColorSyncKeys.kColorSyncDisplayP3Profile: space = "kCGColorSpaceDisplayP3"
    case ColorSyncKeys.kColorSyncAdobeRGB1998Profile: space = "kCGColorSpaceAdobeRGB1998"
    default: return nil
    }
    guard let descriptor = ColorSpaceDescriptor(named: space) else { return nil }
    return ColorSpaces.make(ColorSpaceState(descriptor: descriptor))
}

@c(_ColorSyncProfileCreateWithURL)
public func ColorSyncProfileCreateWithURL(_ url: Ref?, _ error: UnsafeMutablePointer<Ref?>?) -> Ref? {
    error?.pointee = nil
    guard let url, let path = NSURL(objCArgument: url).path(), let data = NSData.make(contentsOfFile: path) else { return nil }
    return withExtendedLifetime(data) { ColorSyncProfileCreate(data.objcObject, error) }
}

/// What a ColorSync iteration calls for each profile. Here, not with the
/// displays in Displays.swift, which armv7 leaves out.
public typealias ColorSyncDeviceProfileIterator = @convention(c) (Ref, Ref?) -> Bool

extension NSURL {
    @ObjCClassMethod("fileURLWithPath:") static func profileURL(path: String) -> NSURL?
}

/// File-backed profiles in the system ICC directories and the user's ColorSync folder.
@c(_ColorSyncIterateInstalledProfiles)
public func ColorSyncIterateInstalledProfiles(_ callback: ColorSyncDeviceProfileIterator?, _ seed: UnsafeMutablePointer<UInt32>?,
                                              _ context: Ref?, _ error: UnsafeMutablePointer<Ref?>?) {
    error?.pointee = nil
    var directories = ["/usr/share/color/icc", "/usr/share/color/icc/colord", "/usr/share/color/icc/ghostscript",
                       "/usr/local/share/color/icc"]
    if let home = getenv("HOME") { directories.append(String(cString: home) + "/Library/ColorSync/Profiles") }
    var files: [String] = []
    var generation = Hasher()
    for directory in directories {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: directory) else { continue }
        for name in names.sorted() where name.lowercased().hasSuffix(".icc") || name.lowercased().hasSuffix(".icm") {
            let path = directory + "/" + name
            var info = stat()
            guard stat(path, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { continue }
            generation.combine(path)
            generation.combine(info.st_size)
            generation.combine(info.st_mtim.tv_sec)
            generation.combine(info.st_mtim.tv_nsec)
            files.append(path)
        }
    }
    let current = UInt32(truncatingIfNeeded: generation.finalize()) | 1
    if seed?.pointee == current { return }
    seed?.pointee = current
    guard let callback else { return }
    for path in files {
        guard let url = NSURL.profileURL(path: path),
              let profile = ColorSyncProfileCreateWithURL(url.objcObject, nil) else { continue }
        defer { ObjCRuntime.release(profile) }
        guard let header = ColorSyncProfileCopyHeader(profile) else { continue }
        defer { ObjCRuntime.release(header) }
        guard let description = ColorSyncProfileCopyDescriptionString(profile) else { continue }
        defer { ObjCRuntime.release(description) }
        let info = NSMutableDictionary.of([
            (ColorSyncKeys.kColorSyncProfileURL, url),
            (ColorSyncKeys.kColorSyncProfileHeader, NSObject(objCArgument: header)),
            (ColorSyncKeys.kColorSyncProfileDescription, NSObject(objCArgument: description))
        ])
        if !withExtendedLifetime(info, { callback(info.objcObject, context) }) { break }
    }
}
