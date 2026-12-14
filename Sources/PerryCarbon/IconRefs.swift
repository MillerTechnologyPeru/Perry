#if canImport(Glibc)
import Glibc
#endif
import CPerryCarbon
import Graphite2D
import GraphiteCore
import Synchronization

// Icon Services' IconRefs over Graphite2D's IconRegistry, which follows Mac
// OS X 10.5.8: registered by creator and type, counted by their owners,
// overridden, composited and varied. An IconRef is the address of Graphite's
// IconReference, kept here while it is valid. A file's icon is its bundle's
// or a .icns file's own (icons.c finds which), and PlotIconRefInContext draws
// an IconRef's family through Core Graphics (icons.c).

private struct Services {
    let registry = IconRegistry()
    var references: [UInt: IconReference] = [:]
}

/// The registry and its IconRefs, which aren't Sendable, behind a lock of
/// their own.
nonisolated(unsafe) private var state = Services()
private let lock = Mutex(())

private enum services {
    static func withLock<T>(_ body: (inout Services) -> T) -> T {
        lock.withLock { _ in body(&state) }
    }
}

private let invalidIconRefErr: Int16 = -2580
private let noSuchIconErr: Int16 = -2581
private let noIconDataAvailableErr: Int16 = -2582
private let fnfErr: Int16 = -43
private let resourceNotFound: Int16 = -5012
private let iconParam: Int16 = -50

private func pointer(_ reference: IconReference, in state: inout Services) -> UnsafeMutableRawPointer {
    let pointer = Unmanaged.passUnretained(reference).toOpaque()
    state.references[UInt(bitPattern: pointer)] = reference
    return pointer
}

/// Forgets IconRefs no longer valid, so their addresses are free.
private func prune(_ state: inout Services) {
    state.references = state.references.filter { $0.value.isValid }
}

private func code(_ error: MacError) -> Int16 { error.osErr }

/// Runs `body` with a valid IconRef's reference: invalidIconRefErr otherwise.
private func withReference(_ icon: UnsafeMutableRawPointer?, _ body: (IconReference, inout Services) throws(MacError) -> Void) -> Int16 {
    services.withLock { state in
        guard let reference = state.references[UInt(bitPattern: icon)], reference.isValid else { return invalidIconRefErr }
        do {
            try body(reference, &state)
            prune(&state)
            return 0
        } catch {
            prune(&state)
            return code(error as? MacError ?? .parameter)
        }
    }
}

/// A valid IconRef's reference, or nil.
private func reference(_ icon: UnsafeMutableRawPointer?) -> IconReference? {
    services.withLock { state in state.references[UInt(bitPattern: icon)].flatMap { $0.isValid ? $0 : nil } }
}

/// Hands a reference back through an IconRef *.
private func give(_ reference: IconReference, to icon: UnsafeMutablePointer<UnsafeMutableRawPointer?>?, _ state: inout Services) {
    icon?.pointee = pointer(reference, in: &state)
}

// MARK: - Files

private func readFile(_ path: String) -> [UInt8]? {
    guard let file = fopen(path, "rb") else { return nil }
    defer { fclose(file) }
    var bytes: [UInt8] = []
    var buffer = [UInt8](repeating: 0, count: 65536)
    while true {
        let count = fread(&buffer, 1, buffer.count, file)
        if count > 0 { bytes += buffer[0 ..< count] }
        if count < buffer.count { break }
    }
    return bytes
}

private func writeFile(_ path: String, _ bytes: [UInt8]) -> Bool {
    guard let file = fopen(path, "wb") else { return false }
    defer { fclose(file) }
    return fwrite(bytes, 1, bytes.count, file) == bytes.count
}

/// The icon family in a .icns file: fnfErr if there is no file, -50 if it
/// isn't one.
private func readFamily(_ path: String?) throws(MacError) -> IconFamily {
    guard let path, let bytes = readFile(path) else { throw .fileNotFound }
    do { return try IconFamily(icns: bytes) } catch { throw .parameter }
}

/// The icon a file shows: its bundle's or its own, if it is a .icns file.
private func fileIcon(_ path: String) -> IconFamily? {
    var file = [CChar](repeating: 0, count: 1024)
    guard path.withCString({ carbon_icon_path($0, &file, file.count) }) else { return nil }
    return try? readFamily(String(cString: file))
}

/// The members of a resource ID in a file's resource fork, as GetIconSuite
/// would take them.
private func resourceFamily(_ spec: UnsafePointer<FSSpec>?, _ id: Int16) -> IconFamily? {
    let file = FSpOpenResFile(spec, 1)
    guard file != -1 else { return nil }
    let current = CurResFile()
    UseResFile(file)
    defer {
        CloseResFile(file)
        UseResFile(current)
    }
    var family = IconFamily()
    for (type, _) in IconKind.suiteTypes {
        if let resource = Get1Resource(type.rawValue, id) { family.setData(Handles.bytes(resource), for: type) }
    }
    return family.members.isEmpty ? nil : family
}

// MARK: - Getting IconRefs

/// OSErr GetIconRef(SInt16 vRefNum, OSType creator, OSType type, IconRef *):
/// the one registered, or a generic one; either gains an owner.
@c(_GetIconRef)
public func GetIconRef(_ volume: Int16, _ creator: UInt32, _ type: UInt32, _ icon: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int16 {
    guard let icon else { return iconParam }
    return services.withLock { state in
        give(state.registry.reference(creator: FourCharCode(creator), type: FourCharCode(type)), to: icon, &state)
        return 0
    }
}

/// OSErr GetIconRefFromTypeInfo(OSType creator, OSType type, CFStringRef
/// extension, CFStringRef MIMEType, IconServicesUsageFlags, IconRef *).
@c(_GetIconRefFromTypeInfo)
public func GetIconRefFromTypeInfo(_ creator: UInt32, _ type: UInt32, _ extensionName: UnsafeRawPointer?, _ mimeType: UnsafeRawPointer?,
                                   _ usage: UInt32, _ icon: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int16 {
    GetIconRef(0, creator, type, icon)
}

/// OSErr GetIconRefFromFolder(SInt16 vRefNum, SInt32 parentFolderID, SInt32
/// folderID, SInt8 attributes, SInt8 accessPrivileges, IconRef *): a folder's
/// generic icon.
@c(_GetIconRefFromFolder)
public func GetIconRefFromFolder(_ volume: Int16, _ parent: Int32, _ folder: Int32, _ attributes: Int8, _ access: Int8,
                                 _ icon: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int16 {
    GetIconRef(volume, 0x6D61_6373, 0x666C_6472, icon)      // 'macs', 'fldr'
}

/// OSStatus GetIconRefFromComponent(Component, IconRef *): a generic icon.
@c(_GetIconRefFromComponent)
public func GetIconRefFromComponent(_ component: UnsafeRawPointer?, _ icon: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    Int32(GetIconRef(0, 0, 0, icon))
}

/// OSStatus GetIconRefFromFileInfo(const FSRef *, UniCharCount, const UniChar *,
/// FSCatalogInfoBitmap, const FSCatalogInfo *, IconServicesUsageFlags,
/// IconRef *, SInt16 *label): a file's own icon, noSuchIconErr for one with
/// none.
@c(_GetIconRefFromFileInfo)
public func GetIconRefFromFileInfo(_ ref: UnsafeRawPointer?, _ nameLength: UInt, _ name: UnsafePointer<UInt16>?, _ bitmap: UInt32,
                                   _ catalog: UnsafeRawPointer?, _ usage: UInt32, _ icon: UnsafeMutablePointer<UnsafeMutableRawPointer?>?,
                                   _ label: UnsafeMutablePointer<Int16>?) -> Int32 {
    guard let icon else { return Int32(iconParam) }
    icon.pointee = nil
    label?.pointee = 0
    guard let path = CoreServicesFiles.path(of: ref) else { return Int32(fnfErr) }
    guard let family = fileIcon(path) else { return Int32(noSuchIconErr) }
    return services.withLock { state in
        give(state.registry.reference(family: family), to: icon, &state)
        return 0
    }
}

/// OSErr GetIconRefFromFile(const FSSpec *, IconRef *, SInt16 *label).
@c(_GetIconRefFromFile)
public func GetIconRefFromFile(_ spec: UnsafePointer<FSSpec>?, _ icon: UnsafeMutablePointer<UnsafeMutableRawPointer?>?,
                               _ label: UnsafeMutablePointer<Int16>?) -> Int16 {
    guard let icon else { return iconParam }
    icon.pointee = nil
    label?.pointee = 0
    guard let path = path(of: spec) else { return fnfErr }
    guard let family = fileIcon(path) else { return noSuchIconErr }
    return services.withLock { state in
        give(state.registry.reference(family: family), to: icon, &state)
        return 0
    }
}

/// OSStatus GetIconRefFromIconFamilyPtr(const IconFamilyResource *, Size, IconRef *):
/// noIconDataAvailableErr for bytes that aren't a family.
@c(_GetIconRefFromIconFamilyPtr)
public func GetIconRefFromIconFamilyPtr(_ bytes: UnsafeRawPointer?, _ size: Int, _ icon: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let icon else { return Int32(iconParam) }
    guard let bytes, size >= 8, let family = try? IconFamily(icns: UnsafeRawBufferPointer(start: bytes, count: size)) else {
        return Int32(noIconDataAvailableErr)
    }
    return services.withLock { state in
        give(state.registry.reference(family: family), to: icon, &state)
        return 0
    }
}

// MARK: - Registering

private func register(_ family: IconFamily, _ creator: UInt32, _ type: UInt32, _ icon: UnsafeMutablePointer<UnsafeMutableRawPointer?>?,
                      file: String? = nil) -> Int16 {
    services.withLock { state in
        let reference = file.map { state.registry.register(file: $0, family: family, creator: FourCharCode(creator), type: FourCharCode(type)) }
            ?? state.registry.register(family, creator: FourCharCode(creator), type: FourCharCode(type))
        give(reference, to: icon, &state)
        return 0
    }
}

@c(_RegisterIconRefFromIconFamily)
public func RegisterIconRefFromIconFamily(_ creator: UInt32, _ type: UInt32, _ family: UnsafeMutableRawPointer?,
                                          _ icon: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int16 {
    guard let parsed = parsedFamily(family) else { return noIconDataAvailableErr }
    return register(parsed, creator, type, icon)
}

/// OSErr RegisterIconRefFromResource(OSType, OSType, const FSSpec *, SInt16, IconRef *):
/// the file's icon resources of the ID; -5012 if it has none.
@c(_RegisterIconRefFromResource)
public func RegisterIconRefFromResource(_ creator: UInt32, _ type: UInt32, _ spec: UnsafePointer<FSSpec>?, _ id: Int16,
                                        _ icon: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int16 {
    guard let family = resourceFamily(spec, id) else { return resourceNotFound }
    return register(family, creator, type, icon)
}

/// OSStatus RegisterIconRefFromFSRef(OSType, OSType, const FSRef *, IconRef *): a
/// .icns file, the same IconRef again for a file registered before.
@c(_RegisterIconRefFromFSRef)
public func RegisterIconRefFromFSRef(_ creator: UInt32, _ type: UInt32, _ ref: UnsafeRawPointer?,
                                     _ icon: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    let path = CoreServicesFiles.path(of: ref)
    do {
        return Int32(register(try readFamily(path), creator, type, icon, file: path))
    } catch {
        return (error as? MacError ?? .parameter).status
    }
}

@c(_RegisterIconRefFromIconFile)
public func RegisterIconRefFromIconFile(_ creator: UInt32, _ type: UInt32, _ spec: UnsafePointer<FSSpec>?,
                                        _ icon: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int16 {
    let path = path(of: spec)
    do {
        return register(try readFamily(path), creator, type, icon, file: path)
    } catch {
        return (error as? MacError ?? .parameter).osErr
    }
}

/// OSErr UnregisterIconRef(OSType creator, OSType type): the IconRef is
/// invalid from then on.
@c(_UnregisterIconRef)
public func UnregisterIconRef(_ creator: UInt32, _ type: UInt32) -> Int16 {
    services.withLock { state in
        defer { prune(&state) }
        do {
            try state.registry.unregister(creator: FourCharCode(creator), type: FourCharCode(type))
            return 0
        } catch {
            return (error as? MacError ?? .parameter).osErr
        }
    }
}

// MARK: - Owners

@c(_GetIconRefOwners)
public func GetIconRefOwners(_ icon: UnsafeMutableRawPointer?, _ owners: UnsafeMutablePointer<UInt16>?) -> Int16 {
    withReference(icon) { reference, _ in owners?.pointee = reference.owners }
}

@c(_AcquireIconRef)
public func AcquireIconRef(_ icon: UnsafeMutableRawPointer?) -> Int16 {
    withReference(icon) { (reference, state) throws(MacError) in try state.registry.acquire(reference) }
}

@c(_ReleaseIconRef)
public func ReleaseIconRef(_ icon: UnsafeMutableRawPointer?) -> Int16 {
    withReference(icon) { (reference, state) throws(MacError) in try state.registry.release(reference) }
}

@c(_IsValidIconRef)
public func IsValidIconRef(_ icon: UnsafeMutableRawPointer?) -> UInt8 {
    reference(icon) != nil ? 1 : 0
}

// MARK: - Overrides, composites and variants

@c(_OverrideIconRef)
public func OverrideIconRef(_ icon: UnsafeMutableRawPointer?, _ newIcon: UnsafeMutableRawPointer?) -> Int16 {
    guard let replacement = reference(newIcon) else { return invalidIconRefErr }
    return withReference(icon) { (reference, state) throws(MacError) in try state.registry.override(reference, with: replacement.data) }
}

@c(_OverrideIconRefFromResource)
public func OverrideIconRefFromResource(_ icon: UnsafeMutableRawPointer?, _ spec: UnsafePointer<FSSpec>?, _ id: Int16) -> Int16 {
    guard let family = resourceFamily(spec, id) else { return reference(icon) == nil ? invalidIconRefErr : resourceNotFound }
    return withReference(icon) { (reference, state) throws(MacError) in try state.registry.override(reference, with: family) }
}

@c(_RemoveIconRefOverride)
public func RemoveIconRefOverride(_ icon: UnsafeMutableRawPointer?) -> Int16 {
    withReference(icon) { (reference, state) throws(MacError) in try state.registry.removeOverride(reference) }
}

/// OSErr UpdateIconRef(IconRef): a registered icon has nothing to read
/// again, noSuchIconErr.
@c(_UpdateIconRef)
public func UpdateIconRef(_ icon: UnsafeMutableRawPointer?) -> Int16 {
    withReference(icon) { (reference, state) throws(MacError) in try state.registry.update(reference) }
}

@c(_CompositeIconRef)
public func CompositeIconRef(_ background: UnsafeMutableRawPointer?, _ foreground: UnsafeMutableRawPointer?,
                             _ composite: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int16 {
    guard let composite else { return iconParam }
    return services.withLock { state in
        guard let back = state.references[UInt(bitPattern: background)], let front = state.references[UInt(bitPattern: foreground)] else {
            return invalidIconRefErr
        }
        do {
            give(try state.registry.composite(background: back, foreground: front), to: composite, &state)
            return 0
        } catch {
            return (error as? MacError ?? .parameter).osErr
        }
    }
}

/// OSErr IsIconRefComposite(IconRef, IconRef *background, IconRef *foreground):
/// nil for both of an IconRef that isn't one.
@c(_IsIconRefComposite)
public func IsIconRefComposite(_ icon: UnsafeMutableRawPointer?, _ background: UnsafeMutablePointer<UnsafeMutableRawPointer?>?,
                               _ foreground: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int16 {
    withReference(icon) { reference, state in
        background?.pointee = reference.composite.map { pointer($0.background, in: &state) }
        foreground?.pointee = reference.composite.map { pointer($0.foreground, in: &state) }
    }
}

/// IconRef GetIconRefVariant(IconRef, OSType variant, IconTransformType *).
@c(_GetIconRefVariant)
public func GetIconRefVariant(_ icon: UnsafeMutableRawPointer?, _ variant: UInt32, _ transform: UnsafeMutablePointer<Int16>?) -> UnsafeMutableRawPointer? {
    services.withLock { state in
        guard let reference = state.references[UInt(bitPattern: icon)], reference.isValid,
              let (result, made) = try? state.registry.variant(of: reference, kind: FourCharCode(variant)) else { return nil }
        transform?.pointee = made.rawValue
        return pointer(result, in: &state)
    }
}

// MARK: - What an IconRef has

@c(_GetIconSizesFromIconRef)
public func GetIconSizesFromIconRef(_ selector: UInt32, _ sizes: UnsafeMutablePointer<UInt32>?, _ usage: UInt32,
                                    _ icon: UnsafeMutableRawPointer?) -> Int16 {
    withReference(icon) { reference, _ in sizes?.pointee = reference.sizes(IconSelector(rawValue: selector)).rawValue }
}

@c(_IsDataAvailableInIconRef)
public func IsDataAvailableInIconRef(_ type: UInt32, _ icon: UnsafeMutableRawPointer?) -> UInt8 {
    reference(icon)?.hasData(FourCharCode(type)) == true ? 1 : 0
}

@c(_IsIconRefMaskEmpty)
public func IsIconRefMaskEmpty(_ icon: UnsafeMutableRawPointer?) -> UInt8 {
    reference(icon)?.isMaskEmpty ?? true ? 1 : 0
}

/// OSErr IconRefToIconFamily(IconRef, IconSelectorValue, IconFamilyHandle *):
/// the members of the selector's sizes; with all of them, the members of no
/// size too.
@c(_IconRefToIconFamily)
public func IconRefToIconFamily(_ icon: UnsafeMutableRawPointer?, _ selector: UInt32, _ family: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int16 {
    guard let family else { return iconParam }
    family.pointee = nil
    guard let reference = reference(icon) else { return invalidIconRefErr }
    let wanted = IconSelector(rawValue: selector)
    var made = IconFamily()
    for (type, bytes) in reference.data.members {
        guard IconKind.selector(of: type).map(wanted.contains) ?? (wanted == .allAvailable) else { continue }
        made.members[type] = bytes
    }
    guard let handle = familyHandle(made) else { return MacError.memoryFull.osErr }
    family.pointee = handle
    return 0
}

/// An IconRef's data for plotting: a composite's foreground's where it has
/// it, else its background's.
private func data(of reference: IconReference) -> IconDrawing.Data {
    { type in
        if let composite = reference.composite {
            return composite.foreground.member(type) ?? composite.background.member(type)
        }
        return reference.member(type)
    }
}

/// OSErr PlotIconRef(const Rect *, IconAlignmentType, IconTransformType,
/// IconServicesUsageFlags, IconRef).
@c(_PlotIconRef)
public func PlotIconRef(_ rect: UnsafePointer<Rect>?, _ alignment: Int16, _ transform: Int16, _ usage: UInt32,
                        _ icon: UnsafeMutableRawPointer?) -> Int16 {
    guard let rect else { return iconParam }
    guard let reference = reference(icon) else { return invalidIconRefErr }
    let area = GraphiteCore.Rect(rect.pointee)
    if let composite = reference.composite {
        for part in [composite.background, composite.foreground] {
            _ = drawIcon(IconDrawing.plot(in: area, alignment: IconAlignment(rawValue: alignment),
                                          transform: IconTransform(rawValue: transform), data: { part.member($0) }))
        }
        return 0
    }
    return drawIcon(IconDrawing.plot(in: area, alignment: IconAlignment(rawValue: alignment),
                                     transform: IconTransform(rawValue: transform), data: data(of: reference)))
}

/// Boolean PtInIconRef(const Point *, const Rect *, IconAlignmentType,
/// IconServicesUsageFlags, IconRef).
@c(_PtInIconRef)
public func PtInIconRef(_ point: UnsafePointer<Point>?, _ rect: UnsafePointer<Rect>?, _ alignment: Int16, _ usage: UInt32,
                        _ icon: UnsafeMutableRawPointer?) -> UInt8 {
    guard let point, let rect, let reference = reference(icon) else { return 0 }
    return IconDrawing.contains(GraphiteCore.Point(v: point.pointee.v, h: point.pointee.h), iconRect: GraphiteCore.Rect(rect.pointee),
                                alignment: IconAlignment(rawValue: alignment), data: data(of: reference)) ? 1 : 0
}

@c(_RectInIconRef)
public func RectInIconRef(_ test: UnsafePointer<Rect>?, _ rect: UnsafePointer<Rect>?, _ alignment: Int16, _ usage: UInt32,
                          _ icon: UnsafeMutableRawPointer?) -> UInt8 {
    guard let test, let rect, let reference = reference(icon) else { return 0 }
    return IconDrawing.intersects(GraphiteCore.Rect(test.pointee), iconRect: GraphiteCore.Rect(rect.pointee),
                                  alignment: IconAlignment(rawValue: alignment), data: data(of: reference)) ? 1 : 0
}

/// OSErr IconRefToRgn(RgnHandle, const Rect *, IconAlignmentType,
/// IconServicesUsageFlags, IconRef): 10.5.8 looks only at the 1-bit masks,
/// not the 8-bit ones hit testing uses.
@c(_IconRefToRgn)
public func IconRefToRgn(_ region: RgnHandle?, _ rect: UnsafePointer<Rect>?, _ alignment: Int16, _ usage: UInt32,
                         _ icon: UnsafeMutableRawPointer?) -> Int16 {
    guard let region, let rect else { return iconParam }
    guard let reference = reference(icon) else { return invalidIconRefErr }
    let data = data(of: reference)
    let mask = IconDrawing.region(iconRect: GraphiteCore.Rect(rect.pointee), alignment: IconAlignment(rawValue: alignment)) { type in
        (["s8mk", "l8mk", "h8mk", "t8mk"] as [GraphiteCore.FourCharCode]).contains(type) ? nil : data(type)
    }
    Regions.store(mask ?? Graphite2D.Region(), in: region)
    return 0
}

// MARK: - Core Graphics' coordinates

#if arch(i386) || arch(arm) || arch(powerpc)
private typealias Coordinate = Float
#else
private typealias Coordinate = Double
#endif

private struct IconCGPoint { var x, y: Coordinate }
private struct IconCGRect { var x, y, width, height: Coordinate }

private func rect(_ cg: UnsafeRawPointer?) -> GraphiteCore.Rect? {
    guard let value = cg?.loadUnaligned(as: IconCGRect.self) else { return nil }
    return GraphiteCore.Rect(top: Int16(clamping: Int(value.y.rounded(.down))), left: Int16(clamping: Int(value.x.rounded(.down))),
                             bottom: Int16(clamping: Int((value.y + value.height).rounded(.down))),
                             right: Int16(clamping: Int((value.x + value.width).rounded(.down))))
}

/// Boolean IconRefContainsCGPoint(const CGPoint *, const CGRect *,
/// IconAlignmentType, IconServicesUsageFlags, IconRef).
@c(_IconRefContainsCGPoint)
public func IconRefContainsCGPoint(_ point: UnsafeRawPointer?, _ iconRect: UnsafeRawPointer?, _ alignment: Int16, _ usage: UInt32,
                                   _ icon: UnsafeMutableRawPointer?) -> UInt8 {
    guard let value = point?.loadUnaligned(as: IconCGPoint.self), let area = rect(iconRect), let reference = reference(icon) else { return 0 }
    let at = GraphiteCore.Point(v: Int16(clamping: Int(value.y.rounded(.down))), h: Int16(clamping: Int(value.x.rounded(.down))))
    return IconDrawing.contains(at, iconRect: area, alignment: IconAlignment(rawValue: alignment), data: data(of: reference)) ? 1 : 0
}

@c(_IconRefIntersectsCGRect)
public func IconRefIntersectsCGRect(_ test: UnsafeRawPointer?, _ iconRect: UnsafeRawPointer?, _ alignment: Int16, _ usage: UInt32,
                                    _ icon: UnsafeMutableRawPointer?) -> UInt8 {
    guard let tested = rect(test), let area = rect(iconRect), let reference = reference(icon) else { return 0 }
    return IconDrawing.intersects(tested, iconRect: area, alignment: IconAlignment(rawValue: alignment), data: data(of: reference)) ? 1 : 0
}

private typealias ShapeCreate = @convention(c) () -> UnsafeMutableRawPointer?
private typealias ShapeUnionRect = @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer?) -> Int32
private let graphics = "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics"

/// HIShapeRef IconRefToHIShape(const CGRect *, IconAlignmentType,
/// IconServicesUsageFlags, IconRef): the mask's pixels.
@c(_IconRefToHIShape)
public func IconRefToHIShape(_ iconRect: UnsafeRawPointer?, _ alignment: Int16, _ usage: UInt32, _ icon: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let area = rect(iconRect), let reference = reference(icon),
          let create = carbon_function(graphics, "_HIShapeCreateMutable").map({ unsafeBitCast($0, to: ShapeCreate.self) }),
          let union = carbon_function(graphics, "_HIShapeUnionWithRect").map({ unsafeBitCast($0, to: ShapeUnionRect.self) }),
          let shape = create() else { return nil }
    let mask = IconDrawing.region(iconRect: area, alignment: IconAlignment(rawValue: alignment), data: data(of: reference)) ?? Graphite2D.Region()
    for row in mask.rectangles {
        var piece = IconCGRect(x: Coordinate(row.left), y: Coordinate(row.top), width: Coordinate(row.width), height: Coordinate(row.height))
        _ = union(shape, &piece)
    }
    return shape
}

/// Swift's half of PlotIconRefInContext: an IconRef's family as .icns
/// bytes, malloc'd for icons.c to free.
@c @implementation
public func carbon_icon_ref_icns(_ icon: UnsafeMutableRawPointer?, _ bytes: UnsafeMutablePointer<UnsafeMutablePointer<UInt8>?>?,
                                 _ size: UnsafeMutablePointer<Int>?) -> Bool {
    guard let reference = reference(icon), let bytes, let size else { return false }
    let data = reference.data.icnsBytes
    guard let storage = malloc(data.count)?.assumingMemoryBound(to: UInt8.self) else { return false }
    data.withUnsafeBufferPointer { storage.update(from: $0.baseAddress!, count: data.count) }
    bytes.pointee = storage
    size.pointee = data.count
    return true
}

// MARK: - Icon files

/// OSErr ReadIconFile(const FSSpec *, IconFamilyHandle *).
@c(_ReadIconFile)
public func ReadIconFile(_ spec: UnsafePointer<FSSpec>?, _ family: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int16 {
    read(path(of: spec), family)
}

/// OSStatus ReadIconFromFSRef(const FSRef *, IconFamilyHandle *).
@c(_ReadIconFromFSRef)
public func ReadIconFromFSRef(_ ref: UnsafeRawPointer?, _ family: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    Int32(read(CoreServicesFiles.path(of: ref), family))
}

private func read(_ path: String?, _ family: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int16 {
    guard let family else { return iconParam }
    do {
        guard let handle = familyHandle(try readFamily(path)) else { return MacError.memoryFull.osErr }
        family.pointee = handle
        return 0
    } catch {
        return (error as? MacError ?? .parameter).osErr
    }
}

/// OSErr WriteIconFile(IconFamilyHandle, const FSSpec *).
@c(_WriteIconFile)
public func WriteIconFile(_ family: UnsafeMutableRawPointer?, _ spec: UnsafePointer<FSSpec>?) -> Int16 {
    guard let family, let path = path(of: spec) else { return iconParam }
    return writeFile(path, Handles.bytes(family)) ? 0 : fnfErr
}

// MARK: - Settings

@c(_FlushIconRefs) public func FlushIconRefs(_ creator: UInt32, _ type: UInt32) -> Int16 { 0 }
@c(_FlushIconRefsByVolume) public func FlushIconRefsByVolume(_ volume: Int16) -> Int16 { 0 }

@c(_GetCustomIconsEnabled)
public func GetCustomIconsEnabled(_ volume: Int16, _ enabled: UnsafeMutablePointer<UInt8>?) -> Int16 {
    guard let enabled else { return iconParam }
    enabled.pointee = services.withLock { $0.registry.customIconsEnabled(volume: volume) } ? 1 : 0
    return 0
}

@c(_SetCustomIconsEnabled)
public func SetCustomIconsEnabled(_ volume: Int16, _ enabled: UInt8) -> Int16 {
    services.withLock { $0.registry.setCustomIconsEnabled(enabled != 0, volume: volume) }
    return 0
}
