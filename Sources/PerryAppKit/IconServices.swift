import Glibc
import PerryObjCInterop

// Icon Services' calls that outlived 32-bit Carbon, which 64-bit programs
// bind to CoreServices and ApplicationServices (both re-export Carbon, whose
// 64-bit part is AppKit's provider here). Growl asks for the application's
// icon family this way. An IconRef is an .icns file's bytes: a bundle's
// (CFBundleIconFile in its Contents/Info.plist, in Contents/Resources) or a
// .icns file's own; other files have none, which callers hear as
// noSuchIconErr. Carbon's provider has the same for 32-bit programs.
#if _pointerBitWidth(_64)

private enum IconErrors {
    static let noSuchIcon: Int16 = -2581
    static let invalidIconRef: Int16 = -2580
    static let fileNotFound: Int16 = -43
    static let parameter: Int16 = -50
    static let memoryFull: Int16 = -108
}

/// What an IconRef points to.
private struct IconRecord {
    static let magic: UInt32 = 0x6963_6e73   // 'icns'
    var magic: UInt32
    var bytes: UnsafeMutableRawPointer
    var size: Int
    var count: Int

    static func from(_ pointer: UnsafeMutableRawPointer?) -> UnsafeMutablePointer<IconRecord>? {
        guard let record = pointer?.assumingMemoryBound(to: IconRecord.self), record.pointee.magic == magic else { return nil }
        return record
    }

    /// The icon of the file at a path, if it has one.
    static func make(path: String) -> UnsafeMutablePointer<IconRecord>? {
        guard let file = iconFile(path), let loaded = read(file) else { return nil }
        let record = UnsafeMutablePointer<IconRecord>.allocate(capacity: 1)
        record.initialize(to: IconRecord(magic: magic, bytes: loaded.0, size: loaded.1, count: 1))
        return record
    }

    /// The .icns file a file's icon is in: itself, or its bundle's icon file.
    private static func iconFile(_ path: String) -> String? {
        if path.hasSuffix(".icns") { return path }
        var info = stat()
        guard stat(path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR,
              let dictionaryClass = Classes.named("NSDictionary")?.pointer,
              let plist = Send.object(dictionaryClass, "dictionaryWithContentsOfFile:", (path + "/Contents/Info.plist").objCArgument()),
              let nameObject = Send.object(plist, "objectForKey:", "CFBundleIconFile".objCArgument())
        else { return nil }
        let name = String(objCArgument: nameObject)
        guard !name.isEmpty else { return nil }
        return path + "/Contents/Resources/" + name + (name.hasSuffix(".icns") ? "" : ".icns")
    }

    /// An .icns file's bytes, in a block from malloc.
    private static func read(_ path: String) -> (UnsafeMutableRawPointer, Int)? {
        guard let file = fopen(path, "rb") else { return nil }
        defer { fclose(file) }
        guard fseek(file, 0, SEEK_END) == 0 else { return nil }
        let length = ftell(file)
        guard length > 8, fseek(file, 0, SEEK_SET) == 0, let bytes = malloc(length) else { return nil }
        guard fread(bytes, 1, length, file) == length, memcmp(bytes, "icns", 4) == 0 else {
            free(bytes)
            return nil
        }
        return (bytes, length)
    }
}

private enum IconCoreServices {
    static let path = "/System/Library/Frameworks/CoreServices.framework/Versions/A/CoreServices"
    typealias MakePath = @convention(c) (UnsafeRawPointer?, UnsafeMutablePointer<CChar>?, UInt32) -> Int32
    typealias NewHandle = @convention(c) (Int) -> UnsafeMutableRawPointer?
    static let makePath = Symbols.symbol(path, "_FSRefMakePath").map { unsafeBitCast($0, to: MakePath.self) }
    static let newHandle = Symbols.symbol(path, "_NewHandle").map { unsafeBitCast($0, to: NewHandle.self) }
}

/// OSErr GetIconRef(SInt16 vRefNum, OSType creator, OSType iconType, IconRef *):
/// the system's icons by type, which Linux doesn't have.
@c(_GetIconRef)
public func GetIconRef(_ volume: Int16, _ creator: UInt32, _ type: UInt32,
                       _ icon: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int16 {
    guard let icon else { return IconErrors.parameter }
    icon.pointee = nil
    return IconErrors.noSuchIcon
}

/// OSErr GetIconRefFromFileInfo(const FSRef *, UniCharCount, const UniChar *,
/// FSCatalogInfoBitmap, const FSCatalogInfo *, IconServicesUsageFlags,
/// IconRef *, SInt16 *outLabel).
@c(_GetIconRefFromFileInfo)
public func GetIconRefFromFileInfo(_ ref: UnsafeRawPointer?, _ nameLength: UInt, _ name: UnsafePointer<UInt16>?, _ bitmap: UInt32,
                                   _ catalog: UnsafeRawPointer?, _ usage: UInt32,
                                   _ icon: UnsafeMutablePointer<UnsafeMutableRawPointer?>?,
                                   _ label: UnsafeMutablePointer<Int16>?) -> Int16 {
    guard let icon else { return IconErrors.parameter }
    icon.pointee = nil
    label?.pointee = 0
    var path = [CChar](repeating: 0, count: 1024)
    guard let ref, let makePath = IconCoreServices.makePath, makePath(ref, &path, UInt32(path.count)) == 0 else {
        return IconErrors.fileNotFound
    }
    guard let record = IconRecord.make(path: String(decoding: path.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)) else { return IconErrors.noSuchIcon }
    icon.pointee = UnsafeMutableRawPointer(record)
    return 0
}

/// OSErr IconRefToIconFamily(IconRef, IconSelectorValue, IconFamilyHandle *):
/// a new handle of the icon family's bytes, every size the file has.
@c(_IconRefToIconFamily)
public func IconRefToIconFamily(_ icon: UnsafeMutableRawPointer?, _ selector: UInt32,
                                _ family: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int16 {
    guard let family else { return IconErrors.parameter }
    family.pointee = nil
    guard let record = IconRecord.from(icon) else { return IconErrors.invalidIconRef }
    guard let handle = IconCoreServices.newHandle?(record.pointee.size),
          let block = handle.assumingMemoryBound(to: UnsafeMutableRawPointer?.self).pointee
    else { return IconErrors.memoryFull }
    memcpy(block, record.pointee.bytes, record.pointee.size)
    family.pointee = handle
    return 0
}

@c(_AcquireIconRef)
public func AcquireIconRef(_ icon: UnsafeMutableRawPointer?) -> Int16 {
    guard let record = IconRecord.from(icon) else { return IconErrors.invalidIconRef }
    record.pointee.count += 1
    return 0
}

@c(_ReleaseIconRef)
public func ReleaseIconRef(_ icon: UnsafeMutableRawPointer?) -> Int16 {
    guard let record = IconRecord.from(icon) else { return IconErrors.invalidIconRef }
    record.pointee.count -= 1
    guard record.pointee.count <= 0 else { return 0 }
    record.pointee.magic = 0
    free(record.pointee.bytes)
    record.deallocate()
    return 0
}
#endif
