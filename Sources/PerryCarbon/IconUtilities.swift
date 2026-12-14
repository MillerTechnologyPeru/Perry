#if canImport(Glibc)
import Glibc
#endif
import CPerryCarbon
import Graphite2D
import GraphiteCore
import Synchronization

// Icon Utilities over Graphite2D: icon suites and caches, their plotting and
// hit testing in the current port, labels, and icon families' data. What they
// do is Graphite's (IconSuite, IconDrawing, IconFamily), which follows Mac OS X
// 10.5.8. An IconSuiteRef is a handle of its own, as on the Mac; its members
// are the program's handles, kept here by the suite's address.

// MARK: - Suites

private struct SuiteRecord {
    var suite = IconSuite<UInt>()
    /// An icon cache's IconGetterUPP and its data; nil for a plain suite.
    var cache: (getter: UInt, data: UInt)?
}

private let suites = Mutex([UInt: SuiteRecord]())

let iconParamErr: Int16 = -50
private let noMaskFoundErr: Int16 = -1000

typealias IconActionProc = @convention(c) (UInt32, UnsafeMutablePointer<UnsafeMutableRawPointer?>?, UnsafeMutableRawPointer?) -> Int16
typealias IconGetterProc = @convention(c) (UInt32, UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?

private func address(_ pointer: UnsafeRawPointer?) -> UInt { UInt(bitPattern: pointer) }
private func address(_ pointer: UnsafeMutableRawPointer?) -> UInt { UInt(bitPattern: pointer) }
private func handle(_ address: UInt) -> UnsafeMutableRawPointer? { UnsafeMutableRawPointer(bitPattern: address) }

private func getter(_ address: UInt) -> IconGetterProc? {
    handle(address).map { unsafeBitCast($0, to: IconGetterProc.self) }
}

/// A suite's member, or nil for one it hasn't or has as nil.
private func member(of suite: UInt, _ type: FourCharCode) -> UnsafeMutableRawPointer? {
    suites.withLock { $0[suite]?.suite.members[type].flatMap { $0 } }.flatMap(handle)
}

/// A suite's members as plotting asks for them: its own, and for an icon
/// cache those its getter gives for what it hasn't, kept if `keeping`.
private func data(of suite: UInt, keeping: Bool = false) -> IconDrawing.Data? {
    guard suites.withLock({ $0[suite] != nil }) else { return nil }
    return { type in
        if let member = member(of: suite, type) { return Handles.bytes(member) }
        guard let cache = suites.withLock({ $0[suite]?.cache }), let proc = getter(cache.getter) else { return nil }
        let fetched = proc(type.rawValue, handle(cache.data))
        if keeping, let fetched {
            suites.withLock { _ = try? $0[suite]?.suite.add(address(fetched), type: type) }
        }
        return fetched.map(Handles.bytes)
    }
}

/// What an IconGetterUPP gives, as plotting asks for it.
private func data(getter address: UnsafeRawPointer?, _ refCon: UnsafeMutableRawPointer?) -> IconDrawing.Data? {
    guard let proc = getter(UInt(bitPattern: address)) else { return nil }
    return { type in proc(type.rawValue, refCon).map(Handles.bytes) }
}

/// OSErr NewIconSuite(IconSuiteRef *): a handle of 76 bytes, as 10.5.8's is.
@c(_NewIconSuite)
public func NewIconSuite(_ suite: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int16 {
    guard let suite else { return iconParamErr }
    guard let made = Handles.make([UInt8](repeating: 0, count: 76)) else { return MacError.memoryFull.osErr }
    suites.withLock { $0[address(made)] = SuiteRecord() }
    suite.pointee = made
    return 0
}

/// OSErr AddIconToSuite(Handle, IconSuiteRef, ResType): -50 for a type no
/// suite has; a nil handle is a member too.
@c(_AddIconToSuite)
public func AddIconToSuite(_ data: UnsafeMutableRawPointer?, _ suite: UnsafeMutableRawPointer?, _ type: UInt32) -> Int16 {
    suites.withLock { records in
        guard records[address(suite)] != nil else { return iconParamErr }
        do {
            try records[address(suite)]!.suite.add(data.map(address), type: FourCharCode(type))
            return 0
        } catch {
            return (error as? MacError ?? .parameter).osErr
        }
    }
}

/// OSErr GetIconFromSuite(Handle *, IconSuiteRef, ResType): nil for a member
/// it hasn't; an icon cache's getter isn't asked.
@c(_GetIconFromSuite)
public func GetIconFromSuite(_ data: UnsafeMutablePointer<UnsafeMutableRawPointer?>?, _ suite: UnsafeMutableRawPointer?, _ type: UInt32) -> Int16 {
    guard let data else { return iconParamErr }
    let found: Result<UInt?, MacError> = suites.withLock { records in
        guard let record = records[address(suite)] else { return .failure(.parameter) }
        do { return .success(try record.suite.member(FourCharCode(type)).flatMap { $0 }) } catch { return .failure(error as? MacError ?? .parameter) }
    }
    switch found {
    case .success(let member):
        data.pointee = member.flatMap(handle)
        return 0
    case .failure(let error):
        data.pointee = nil
        return (error as? MacError ?? .parameter).osErr
    }
}

/// OSErr ForEachIconDo(IconSuiteRef, IconSelectorValue, IconActionUPP, void *):
/// each type of the selector in order, members it hasn't as nil; an action's
/// error stops the walk and is returned. What the action leaves in the
/// handle is the member.
@c(_ForEachIconDo)
public func ForEachIconDo(_ suite: UnsafeMutableRawPointer?, _ selector: UInt32, _ action: UnsafeRawPointer?,
                          _ refCon: UnsafeMutableRawPointer?) -> Int16 {
    guard let action, let visits = suites.withLock({ $0[address(suite)]?.suite.visits(IconSelector(rawValue: selector)) }) else {
        return iconParamErr
    }
    let proc = unsafeBitCast(action, to: IconActionProc.self)
    for visit in visits {
        var member = visit.member.flatMap(handle)
        let before = member
        let result = proc(visit.type.rawValue, &member, refCon)
        if member != before {
            suites.withLock { _ = try? $0[address(suite)]?.suite.add(member.map(address), type: visit.type) }
        }
        if result != 0 { return result }
    }
    return 0
}

/// OSErr DisposeIconSuite(IconSuiteRef, Boolean disposeData): the members too
/// if asked, a resource's released.
@c(_DisposeIconSuite)
public func DisposeIconSuite(_ suite: UnsafeMutableRawPointer?, _ disposeData: UInt8) -> Int16 {
    let members: [UInt]? = suites.withLock { records in
        guard var suite = records.removeValue(forKey: address(suite))?.suite else { return nil }
        return suite.removeAll()
    }
    guard let suite, let members else { return iconParamErr }
    if disposeData != 0 {
        for member in Set(members) {
            guard let member = handle(member) else { continue }
            if HomeResFile(member) != -1 { ReleaseResource(member) } else { Handles.dispose(member) }
        }
    }
    Handles.dispose(suite)
    return 0
}

/// IconLabel GetSuiteLabel(IconSuiteRef).
@c(_GetSuiteLabel)
public func GetSuiteLabel(_ suite: UnsafeMutableRawPointer?) -> Int16 {
    suites.withLock { $0[address(suite)]?.suite.label ?? 0 }
}

/// OSErr SetSuiteLabel(IconSuiteRef, IconLabel): -50 past 7.
@c(_SetSuiteLabel)
public func SetSuiteLabel(_ suite: UnsafeMutableRawPointer?, _ label: Int16) -> Int16 {
    suites.withLock { records in
        guard records[address(suite)] != nil else { return iconParamErr }
        do {
            try records[address(suite)]!.suite.setLabel(label)
            return 0
        } catch {
            return (error as? MacError ?? .parameter).osErr
        }
    }
}

/// OSErr GetLabel(short, RGBColor *, Str255): -50 past 7, the outputs as
/// they were.
@c(_GetLabel)
public func GetLabel(_ number: Int16, _ color: UnsafeMutablePointer<CPerryCarbon.RGBColor>?, _ name: UnsafeMutablePointer<UInt8>?) -> Int16 {
    do {
        let label = try IconLabel.label(number)
        color?.pointee = CPerryCarbon.RGBColor(red: label.color.red, green: label.color.green, blue: label.color.blue)
        if let name { store(PascalString(bytes: Array(label.name.utf8)), at: name) }
        return 0
    } catch {
        return (error as? MacError ?? .parameter).osErr
    }
}

/// OSErr GetIconSuite(IconSuiteRef *, SInt16 resID, IconSelectorValue): a suite
/// of the resources with the ID of each type in the selector, which may be
/// none.
@c(_GetIconSuite)
public func GetIconSuite(_ suite: UnsafeMutablePointer<UnsafeMutableRawPointer?>?, _ id: Int16, _ selector: UInt32) -> Int16 {
    guard let suite else { return iconParamErr }
    var made: UnsafeMutableRawPointer?
    let result = NewIconSuite(&made)
    guard result == 0, let made else { return result }
    let wanted = IconSelector(rawValue: selector)
    for (type, bit) in IconKind.suiteTypes where wanted.contains(bit) {
        if let resource = GetResource(type.rawValue, id) {
            _ = AddIconToSuite(resource, made, type.rawValue)
        }
    }
    suite.pointee = made
    return 0
}

/// Handle GetIcon(SInt16): the 'ICON' resource.
@c(_GetIcon)
public func GetIcon(_ id: Int16) -> UnsafeMutableRawPointer? {
    GetResource(FourCharCode("ICON").rawValue, id)
}

// MARK: - Icon caches

/// OSErr MakeIconCache(IconCacheRef *, IconGetterUPP, void *): a suite whose
/// getter gives the members it hasn't.
@c(_MakeIconCache)
public func MakeIconCache(_ cache: UnsafeMutablePointer<UnsafeMutableRawPointer?>?, _ getter: UnsafeRawPointer?,
                          _ data: UnsafeMutableRawPointer?) -> Int16 {
    guard let cache else { return iconParamErr }
    var made: UnsafeMutableRawPointer?
    let result = NewIconSuite(&made)
    guard result == 0, let made else { return result }
    suites.withLock { $0[address(made)]?.cache = (address(getter), address(data)) }
    cache.pointee = made
    return 0
}

/// OSErr LoadIconCache(const Rect *, IconAlignmentType, IconTransformType,
/// IconCacheRef): asks for what a plot would, and keeps it.
@c(_LoadIconCache)
public func LoadIconCache(_ rect: UnsafePointer<Rect>?, _ alignment: Int16, _ transform: Int16, _ cache: UnsafeMutableRawPointer?) -> Int16 {
    guard let rect, let data = data(of: address(cache), keeping: true) else { return iconParamErr }
    let plot = IconDrawing.plot(in: GraphiteCore.Rect(rect.pointee), alignment: IconAlignment(rawValue: alignment),
                                transform: IconTransform(rawValue: transform), data: data)
    return plot == nil ? noMaskFoundErr : 0
}

private func withCache(_ cache: UnsafeMutableRawPointer?, _ body: (inout (getter: UInt, data: UInt)) -> Void) -> Int16 {
    suites.withLock { records in
        guard var value = records[address(cache)]?.cache else { return iconParamErr }
        body(&value)
        records[address(cache)]!.cache = value
        return 0
    }
}

/// OSErr GetIconCacheData(IconCacheRef, void **): -50 for a plain suite.
@c(_GetIconCacheData)
public func GetIconCacheData(_ cache: UnsafeMutableRawPointer?, _ data: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int16 {
    withCache(cache) { data?.pointee = handle($0.data) }
}

@c(_SetIconCacheData)
public func SetIconCacheData(_ cache: UnsafeMutableRawPointer?, _ data: UnsafeMutableRawPointer?) -> Int16 {
    withCache(cache) { $0.data = address(data) }
}

@c(_GetIconCacheProc)
public func GetIconCacheProc(_ cache: UnsafeMutableRawPointer?, _ proc: UnsafeMutablePointer<UnsafeRawPointer?>?) -> Int16 {
    withCache(cache) { proc?.pointee = UnsafeRawPointer(bitPattern: $0.getter) }
}

@c(_SetIconCacheProc)
public func SetIconCacheProc(_ cache: UnsafeMutableRawPointer?, _ proc: UnsafeRawPointer?) -> Int16 {
    withCache(cache) { $0.getter = address(proc) }
}

// MARK: - UPPs: on Mac OS X a UPP is its procedure.

@c(_NewIconActionUPP) public func NewIconActionUPP(_ proc: UnsafeRawPointer?) -> UnsafeRawPointer? { proc }
@c(_NewIconGetterUPP) public func NewIconGetterUPP(_ proc: UnsafeRawPointer?) -> UnsafeRawPointer? { proc }
@c(_DisposeIconActionUPP) public func DisposeIconActionUPP(_ upp: UnsafeRawPointer?) {}
@c(_DisposeIconGetterUPP) public func DisposeIconGetterUPP(_ upp: UnsafeRawPointer?) {}

@c(_InvokeIconActionUPP)
public func InvokeIconActionUPP(_ type: UInt32, _ icon: UnsafeMutablePointer<UnsafeMutableRawPointer?>?,
                                _ data: UnsafeMutableRawPointer?, _ upp: UnsafeRawPointer?) -> Int16 {
    guard let upp else { return iconParamErr }
    return unsafeBitCast(upp, to: IconActionProc.self)(type, icon, data)
}

@c(_InvokeIconGetterUPP)
public func InvokeIconGetterUPP(_ type: UInt32, _ data: UnsafeMutableRawPointer?, _ upp: UnsafeRawPointer?) -> UnsafeMutableRawPointer? {
    upp.flatMap { unsafeBitCast($0, to: IconGetterProc.self)(type, data) }
}

// MARK: - Drawing in the current port

/// Composites a plot into the current port, within its clip and visible
/// regions, an 8-bit mask's alpha blended as 10.5.8 blends it; noMaskFoundErr
/// for an icon with nothing to plot.
func drawIcon(_ plot: IconPlot?) -> Int16 {
    guard let plot else { return noMaskFoundErr }
    guard let port = drawingPort(), port.isPenVisible, let pixels = port.pixels else { return 0 }
    let visible = port.clipRegion.intersection(port.visibleRegion)
    for row in 0 ..< plot.bounds.height {
        for column in 0 ..< plot.bounds.width {
            let value = plot.image.value(column: column, row: row)
            guard value >> 24 != 0 else { continue }
            let point = GraphiteCore.Point(v: plot.bounds.top + Int16(row), h: plot.bounds.left + Int16(column))
            guard pixels.bounds.contains(point), visible.contains(point), let back = pixels.color(at: point) else { continue }
            let under = UInt32(back.red >> 8) << 16 | UInt32(back.green >> 8) << 8 | UInt32(back.blue >> 8)
            let blended = IconDrawing.blend(value, over: under)
            pixels.setColor(Graphite2D.RGBColor(red: UInt16(blended >> 16 & 0xFF) * 0x101, green: UInt16(blended >> 8 & 0xFF) * 0x101,
                                                blue: UInt16(blended & 0xFF) * 0x101), at: point)
        }
    }
    if let current = carbon_current_port(), current.pointee.window != nil { carbon_port_flush(current) }
    return 0
}

/// A Point passed by value, as the word it comes in.
func point(word: UInt32) -> GraphiteCore.Point {
    withUnsafeBytes(of: word) {
        GraphiteCore.Point(v: $0.load(fromByteOffset: 0, as: Int16.self), h: $0.load(fromByteOffset: 2, as: Int16.self))
    }
}

private func plot(_ rect: UnsafePointer<Rect>?, _ alignment: Int16, _ transform: Int16, label: Int16 = 0,
                  _ data: IconDrawing.Data?) -> Int16 {
    guard let rect, let data else { return iconParamErr }
    return drawIcon(IconDrawing.plot(in: GraphiteCore.Rect(rect.pointee), alignment: IconAlignment(rawValue: alignment),
                                 transform: IconTransform(rawValue: transform), label: label, data: data))
}

private func contains(_ word: UInt32, _ rect: UnsafePointer<Rect>?, _ alignment: Int16, _ data: IconDrawing.Data?) -> UInt8 {
    guard let rect, let data else { return 0 }
    return IconDrawing.contains(point(word: word), iconRect: GraphiteCore.Rect(rect.pointee),
                                alignment: IconAlignment(rawValue: alignment), data: data) ? 1 : 0
}

private func intersects(_ test: UnsafePointer<Rect>?, _ rect: UnsafePointer<Rect>?, _ alignment: Int16, _ data: IconDrawing.Data?) -> UInt8 {
    guard let test, let rect, let data else { return 0 }
    return IconDrawing.intersects(GraphiteCore.Rect(test.pointee), iconRect: GraphiteCore.Rect(rect.pointee),
                                  alignment: IconAlignment(rawValue: alignment), data: data) ? 1 : 0
}

private func region(_ region: RgnHandle?, _ rect: UnsafePointer<Rect>?, _ alignment: Int16, _ data: IconDrawing.Data?) -> Int16 {
    guard let region, let rect, let data else { return iconParamErr }
    guard let mask = IconDrawing.region(iconRect: GraphiteCore.Rect(rect.pointee), alignment: IconAlignment(rawValue: alignment), data: data) else {
        return noMaskFoundErr
    }
    Regions.store(mask, in: region)
    return 0
}

/// A suite from resources for the ...IconID calls, and its disposal after.
private func withResourceSuite<T>(_ id: Int16, _ body: (IconDrawing.Data?) -> T) -> T {
    var suite: UnsafeMutableRawPointer?
    _ = GetIconSuite(&suite, id, IconSelector.allAvailable.rawValue)
    defer { if let suite { _ = DisposeIconSuite(suite, 0) } }
    return body(suite.flatMap { data(of: address($0)) })
}

private func suiteLabel(_ suite: UnsafeMutableRawPointer?) -> Int16 { GetSuiteLabel(suite) }

@c(_PlotIconSuite)
public func PlotIconSuite(_ rect: UnsafePointer<Rect>?, _ alignment: Int16, _ transform: Int16, _ suite: UnsafeMutableRawPointer?) -> Int16 {
    plot(rect, alignment, transform, label: suiteLabel(suite), data(of: address(suite)))
}

@c(_PlotIconMethod)
public func PlotIconMethod(_ rect: UnsafePointer<Rect>?, _ alignment: Int16, _ transform: Int16, _ getter: UnsafeRawPointer?,
                           _ refCon: UnsafeMutableRawPointer?) -> Int16 {
    plot(rect, alignment, transform, data(getter: getter, refCon))
}

@c(_PlotIconID)
public func PlotIconID(_ rect: UnsafePointer<Rect>?, _ alignment: Int16, _ transform: Int16, _ id: Int16) -> Int16 {
    withResourceSuite(id) { plot(rect, alignment, transform, $0) }
}

/// OSErr PlotIconHandle(const Rect *, IconAlignmentType, IconTransformType,
/// Handle): an 'ICN#' with its mask, or an 'ICON' masked by all it encloses;
/// nothing, and noErr, for a handle too short for either.
@c(_PlotIconHandle)
public func PlotIconHandle(_ rect: UnsafePointer<Rect>?, _ alignment: Int16, _ transform: Int16, _ icon: UnsafeMutableRawPointer?) -> Int16 {
    guard let rect, let icon else { return iconParamErr }
    let bytes = Handles.bytes(icon)
    if bytes.count >= 256 { return plot(rect, alignment, transform) { $0 == "ICN#" ? bytes : nil } }
    guard bytes.count >= 128 else { return 0 }
    return drawIcon(IconDrawing.plot(icon: bytes, in: GraphiteCore.Rect(rect.pointee), alignment: IconAlignment(rawValue: alignment),
                                 transform: IconTransform(rawValue: transform)))
}

/// OSErr PlotSICNHandle(...): 10.5.8 draws nothing.
@c(_PlotSICNHandle)
public func PlotSICNHandle(_ rect: UnsafePointer<Rect>?, _ alignment: Int16, _ transform: Int16, _ icon: UnsafeMutableRawPointer?) -> Int16 {
    rect == nil || icon == nil ? iconParamErr : 0
}

/// void PlotIcon(const Rect *, Handle): an 'ICON', opaque.
@c(_PlotIcon)
public func PlotIcon(_ rect: UnsafePointer<Rect>?, _ icon: UnsafeMutableRawPointer?) {
    guard let rect, let icon else { return }
    _ = drawIcon(IconDrawing.plot(icon: Handles.bytes(icon), in: GraphiteCore.Rect(rect.pointee), isOpaque: true))
}

@c(_PtInIconSuite)
public func PtInIconSuite(_ point: UInt32, _ rect: UnsafePointer<Rect>?, _ alignment: Int16, _ suite: UnsafeMutableRawPointer?) -> UInt8 {
    contains(point, rect, alignment, data(of: address(suite)))
}

@c(_PtInIconMethod)
public func PtInIconMethod(_ point: UInt32, _ rect: UnsafePointer<Rect>?, _ alignment: Int16, _ getter: UnsafeRawPointer?,
                           _ refCon: UnsafeMutableRawPointer?) -> UInt8 {
    contains(point, rect, alignment, data(getter: getter, refCon))
}

@c(_PtInIconID)
public func PtInIconID(_ point: UInt32, _ rect: UnsafePointer<Rect>?, _ alignment: Int16, _ id: Int16) -> UInt8 {
    withResourceSuite(id) { contains(point, rect, alignment, $0) }
}

@c(_RectInIconSuite)
public func RectInIconSuite(_ test: UnsafePointer<Rect>?, _ rect: UnsafePointer<Rect>?, _ alignment: Int16, _ suite: UnsafeMutableRawPointer?) -> UInt8 {
    intersects(test, rect, alignment, data(of: address(suite)))
}

@c(_RectInIconMethod)
public func RectInIconMethod(_ test: UnsafePointer<Rect>?, _ rect: UnsafePointer<Rect>?, _ alignment: Int16, _ getter: UnsafeRawPointer?,
                             _ refCon: UnsafeMutableRawPointer?) -> UInt8 {
    intersects(test, rect, alignment, data(getter: getter, refCon))
}

@c(_RectInIconID)
public func RectInIconID(_ test: UnsafePointer<Rect>?, _ rect: UnsafePointer<Rect>?, _ alignment: Int16, _ id: Int16) -> UInt8 {
    withResourceSuite(id) { intersects(test, rect, alignment, $0) }
}

@c(_IconSuiteToRgn)
public func IconSuiteToRgn(_ rgn: RgnHandle?, _ rect: UnsafePointer<Rect>?, _ alignment: Int16, _ suite: UnsafeMutableRawPointer?) -> Int16 {
    region(rgn, rect, alignment, data(of: address(suite)))
}

@c(_IconMethodToRgn)
public func IconMethodToRgn(_ rgn: RgnHandle?, _ rect: UnsafePointer<Rect>?, _ alignment: Int16, _ getter: UnsafeRawPointer?,
                            _ refCon: UnsafeMutableRawPointer?) -> Int16 {
    region(rgn, rect, alignment, data(getter: getter, refCon))
}

/// OSErr IconIDToRgn: noMaskFoundErr, the region as it was, for an ID with
/// no icon.
@c(_IconIDToRgn)
public func IconIDToRgn(_ rgn: RgnHandle?, _ rect: UnsafePointer<Rect>?, _ alignment: Int16, _ id: Int16) -> Int16 {
    withResourceSuite(id) { region(rgn, rect, alignment, $0) }
}

// MARK: - Icon families

/// An icon family handle's family; nil if it isn't one.
func parsedFamily(_ handle: UnsafeMutableRawPointer?) -> IconFamily? {
    guard let handle else { return nil }
    return try? IconFamily(icns: Handles.bytes(handle))
}

/// A new handle of a family's bytes.
func familyHandle(_ family: IconFamily) -> UnsafeMutableRawPointer? {
    Handles.make(family.icnsBytes)
}

/// OSErr IconSuiteToIconFamily(IconSuiteRef, IconSelectorValue, IconFamilyHandle *).
@c(_IconSuiteToIconFamily)
public func IconSuiteToIconFamily(_ suite: UnsafeMutableRawPointer?, _ selector: UInt32, _ family: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int16 {
    guard let family, let visits = suites.withLock({ $0[address(suite)]?.suite.visits(IconSelector(rawValue: selector)) }) else {
        return iconParamErr
    }
    var made = IconFamily()
    for visit in visits {
        if let member = visit.member.flatMap(handle) { made.setData(Handles.bytes(member), for: visit.type) }
    }
    guard let result = familyHandle(made) else { return MacError.memoryFull.osErr }
    family.pointee = result
    return 0
}

/// OSErr IconFamilyToIconSuite(IconFamilyHandle, IconSelectorValue, IconSuiteRef *):
/// a suite of new handles of the members' data.
@c(_IconFamilyToIconSuite)
public func IconFamilyToIconSuite(_ family: UnsafeMutableRawPointer?, _ selector: UInt32, _ suite: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int16 {
    guard let suite, let parsed = parsedFamily(family) else { return iconParamErr }
    var made: UnsafeMutableRawPointer?
    let result = NewIconSuite(&made)
    guard result == 0, let made else { return result }
    let wanted = IconSelector(rawValue: selector)
    for (type, bit) in IconKind.suiteTypes where wanted.contains(bit) {
        if let bytes = try? parsed.data(for: type), let member = Handles.make(bytes) {
            _ = AddIconToSuite(member, made, type.rawValue)
        }
    }
    suite.pointee = made
    return 0
}

/// OSErr GetIconFamilyData(IconFamilyHandle, OSType, Handle): -50, and the
/// handle emptied, for a member it hasn't; 32-bit data unpacked.
@c(_GetIconFamilyData)
public func GetIconFamilyData(_ family: UnsafeMutableRawPointer?, _ type: UInt32, _ data: UnsafeMutableRawPointer?) -> Int16 {
    guard let data, let parsed = parsedFamily(family) else { return iconParamErr }
    do {
        let bytes = try parsed.data(for: FourCharCode(type))
        return Handles.set(data, to: bytes) ? 0 : MacError.memoryFull.osErr
    } catch {
        _ = Handles.set(data, to: [])
        return (error as? MacError ?? .parameter).osErr
    }
}

/// OSErr SetIconFamilyData(IconFamilyHandle, OSType, Handle): 32-bit data
/// packed, short data padded; a nil or empty handle takes the member out.
@c(_SetIconFamilyData)
public func SetIconFamilyData(_ family: UnsafeMutableRawPointer?, _ type: UInt32, _ data: UnsafeMutableRawPointer?) -> Int16 {
    guard let family, var parsed = parsedFamily(family) else { return iconParamErr }
    parsed.setData(data.map(Handles.bytes), for: FourCharCode(type))
    return Handles.set(family, to: parsed.icnsBytes) ? 0 : MacError.memoryFull.osErr
}
