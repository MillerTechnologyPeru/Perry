import CPerryGeometry
import PerryObjCInterop

// Mac apps' alone: armv7 runs only iOS apps, so it has none of this.
#if !arch(arm)
// HIServices' accessibility API, which ApplicationServices re-exports. There
// is no accessibility server here, so this process isn't trusted to use it:
// an element can be made for any process, but its attributes, actions and
// notifications answer kAXErrorAPIDisabled, as an untrusted app's do. An
// observer can be made, and is its own run loop source, which a run loop
// leaves alone. AXValues and text markers are values: those a program makes
// (Chromium's text markers, its own accessibility's) hold what they're given.

private let axSuccess: Int32 = 0
private let axIllegalArgument: Int32 = -25201
private let axAPIDisabled: Int32 = -25211

let axUIElementTypeID: UInt = 0x114, axObserverTypeID: UInt = 0x115, axValueTypeID: UInt = 0x116
let axTextMarkerTypeID: UInt = 0x117, axTextMarkerRangeTypeID: UInt = 0x118

@ObjCConstants
enum HIServicesAccessibilityConstants {
    static let kAXTrustedCheckOptionPrompt = "AXTrustedCheckOptionPrompt"
}

/// Boolean AXIsProcessTrustedWithOptions(CFDictionaryRef): no, and there is
/// no one to prompt.
@c(_AXIsProcessTrustedWithOptions)
public func AXIsProcessTrustedWithOptions(_ options: Ref?) -> UInt8 { 0 }

/// Boolean AXIsProcessTrusted(void): no, as with options.
@c(_AXIsProcessTrusted)
public func AXIsProcessTrusted() -> UInt8 { 0 }

/// Boolean AXAPIEnabled(void): no, there is no accessibility server.
@c(_AXAPIEnabled)
public func AXAPIEnabled() -> UInt8 { 0 }

// MARK: Elements

final class AXElementState: @unchecked Sendable {
    let pid: Int32
    init(pid: Int32) { self.pid = pid }
}

@ObjCClass("AXUIElement")
public final class AXUIElementObject: NSObject {
    static let states = StateTable<AXElementState>()

    @ObjCMethod("dealloc")
    func dealloc() {
        AXUIElementObject.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: AXUIElementObject.objCClass.pointer)
    }

    @ObjCMethod("_cfTypeID") func cfTypeID() -> UInt { axUIElementTypeID }
}

@c(_AXUIElementGetTypeID) public func AXUIElementGetTypeID() -> UInt { axUIElementTypeID }

@c(_AXUIElementCreateApplication)
public func AXUIElementCreateApplication(_ pid: Int32) -> Ref {
    makeObject(AXUIElementObject.objCClass, AXUIElementObject.states, AXElementState(pid: pid))
}

/// The API answers an untrusted process this, after checking the element.
private func untrusted(_ element: Ref?, _ out: UnsafeMutablePointer<Ref?>? = nil) -> Int32 {
    out?.pointee = nil
    return AXUIElementObject.states[element] == nil ? axIllegalArgument : axAPIDisabled
}

@c(_AXUIElementCopyAttributeNames)
public func AXUIElementCopyAttributeNames(_ element: Ref?, _ names: UnsafeMutablePointer<Ref?>?) -> Int32 { untrusted(element, names) }

@c(_AXUIElementCopyAttributeValue)
public func AXUIElementCopyAttributeValue(_ element: Ref?, _ attribute: Ref?, _ value: UnsafeMutablePointer<Ref?>?) -> Int32 {
    untrusted(element, value)
}

@c(_AXUIElementSetAttributeValue)
public func AXUIElementSetAttributeValue(_ element: Ref?, _ attribute: Ref?, _ value: Ref?) -> Int32 { untrusted(element) }

@c(_AXUIElementCopyParameterizedAttributeNames)
public func AXUIElementCopyParameterizedAttributeNames(_ element: Ref?, _ names: UnsafeMutablePointer<Ref?>?) -> Int32 {
    untrusted(element, names)
}

@c(_AXUIElementCopyParameterizedAttributeValue)
public func AXUIElementCopyParameterizedAttributeValue(_ element: Ref?, _ attribute: Ref?, _ parameter: Ref?,
                                                       _ value: UnsafeMutablePointer<Ref?>?) -> Int32 {
    untrusted(element, value)
}

@c(_AXUIElementCopyActionNames)
public func AXUIElementCopyActionNames(_ element: Ref?, _ names: UnsafeMutablePointer<Ref?>?) -> Int32 { untrusted(element, names) }

@c(_AXUIElementPerformAction)
public func AXUIElementPerformAction(_ element: Ref?, _ action: Ref?) -> Int32 { untrusted(element) }

// MARK: Observers

final class AXObserverState: @unchecked Sendable {
    let pid: Int32
    init(pid: Int32) { self.pid = pid }
}

@ObjCClass("AXObserver")
public final class AXObserverObject: NSObject {
    static let states = StateTable<AXObserverState>()

    @ObjCMethod("dealloc")
    func dealloc() {
        AXObserverObject.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: AXObserverObject.objCClass.pointer)
    }

    @ObjCMethod("_cfTypeID") func cfTypeID() -> UInt { axObserverTypeID }
}

/// An observer of a process's notifications, which none are sent to here.
@c(_AXObserverCreateWithInfoCallback)
public func AXObserverCreateWithInfoCallback(_ pid: Int32, _ callback: UnsafeRawPointer?, _ observer: UnsafeMutablePointer<Ref?>?) -> Int32 {
    guard let observer, callback != nil else { return axIllegalArgument }
    observer.pointee = makeObject(AXObserverObject.objCClass, AXObserverObject.states, AXObserverState(pid: pid))
    return axSuccess
}

@c(_AXObserverAddNotification)
public func AXObserverAddNotification(_ observer: Ref?, _ element: Ref?, _ notification: Ref?, _ context: UnsafeMutableRawPointer?) -> Int32 {
    guard AXObserverObject.states[observer] != nil else { return axIllegalArgument }
    return untrusted(element)
}

/// The observer itself: a source that never fires, which a run loop takes
/// and leaves alone. It lives as long as the observer.
@c(_AXObserverGetRunLoopSource)
public func AXObserverGetRunLoopSource(_ observer: Ref?) -> Ref? { AXObserverObject.states[observer] == nil ? nil : observer }

// MARK: Values

/// kAXValueTypeCGPoint 1, CGSize 2, CGRect 3, CFRange 4, AXError 5; their
/// sizes (0 for kAXValueTypeIllegal).
private func axValueSize(_ type: UInt32) -> Int {
    switch type {
    case 1, 2, 4: return 16
    case 3: return 32
    case 5: return 4
    default: return 0
    }
}

final class AXValueState: @unchecked Sendable {
    let type: UInt32
    let bytes: [UInt8]
    init(type: UInt32, bytes: [UInt8]) { (self.type, self.bytes) = (type, bytes) }
}

@ObjCClass("AXValue")
public final class AXValueObject: NSObject {
    static let states = StateTable<AXValueState>()

    @ObjCMethod("dealloc")
    func dealloc() {
        AXValueObject.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: AXValueObject.objCClass.pointer)
    }

    @ObjCMethod("_cfTypeID") func cfTypeID() -> UInt { axValueTypeID }

    @ObjCMethod("isEqual:")
    func isEqual(_ other: NSObject?) -> Bool {
        guard let these = AXValueObject.states[objcObject], let those = AXValueObject.states[other?.objcObject] else { return false }
        return these.type == those.type && these.bytes == those.bytes
    }

    @ObjCMethod("hash") func valueHash() -> UInt { bytesHash(AXValueObject.states[objcObject]?.bytes ?? []) }
}

@c(_AXValueGetTypeID) public func AXValueGetTypeID() -> UInt { axValueTypeID }

@c(_AXValueCreate)
public func AXValueCreate(_ type: UInt32, _ value: UnsafeRawPointer?) -> Ref? {
    let size = axValueSize(type)
    guard size > 0, let value else { return nil }
    let bytes = Array(UnsafeRawBufferPointer(start: value, count: size))
    return makeObject(AXValueObject.objCClass, AXValueObject.states, AXValueState(type: type, bytes: bytes))
}

@c(_AXValueGetType)
public func AXValueGetType(_ value: Ref?) -> UInt32 { AXValueObject.states[value]?.type ?? 0 }

/// Copies the value out when it is of the type asked for.
@c(_AXValueGetValue)
public func AXValueGetValue(_ value: Ref?, _ type: UInt32, _ out: UnsafeMutableRawPointer?) -> UInt8 {
    guard let state = AXValueObject.states[value], state.type == type, let out else { return 0 }
    state.bytes.withUnsafeBytes { out.copyMemory(from: $0.baseAddress!, byteCount: $0.count) }
    return 1
}

// MARK: Text markers

/// A hash of bytes, the same for equal ones (FNV-1a).
private func bytesHash(_ bytes: [UInt8]) -> UInt {
    var hash: UInt64 = 0xcbf2_9ce4_8422_2325
    for byte in bytes { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
    return UInt(truncatingIfNeeded: hash)
}

/// A marker's bytes, in storage of its own, whose address
/// AXTextMarkerGetBytePtr gives out for as long as the marker lives.
final class AXTextMarkerState: @unchecked Sendable {
    let storage: UnsafeMutableBufferPointer<UInt8>
    init(_ bytes: [UInt8]) {
        storage = .allocate(capacity: max(bytes.count, 1))
        _ = storage.initialize(from: bytes)
        count = bytes.count
    }
    let count: Int
    var bytes: [UInt8] { Array(storage.prefix(count)) }
    deinit { storage.deallocate() }
}

/// A position in an element's text, as its owner encodes it: bytes, which
/// are copied, and which make two markers equal.
@ObjCClass("AXTextMarker")
public final class AXTextMarkerObject: NSObject {
    static let states = StateTable<AXTextMarkerState>()

    @ObjCMethod("dealloc")
    func dealloc() {
        AXTextMarkerObject.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: AXTextMarkerObject.objCClass.pointer)
    }

    @ObjCMethod("_cfTypeID") func cfTypeID() -> UInt { axTextMarkerTypeID }

    @ObjCMethod("isEqual:")
    func isEqual(_ other: NSObject?) -> Bool {
        guard let these = AXTextMarkerObject.states[objcObject], let those = AXTextMarkerObject.states[other?.objcObject] else { return false }
        return these.bytes == those.bytes
    }

    @ObjCMethod("hash") func markerHash() -> UInt { bytesHash(AXTextMarkerObject.states[objcObject]?.bytes ?? []) }
}

private func makeMarker(_ bytes: [UInt8]) -> Ref {
    makeObject(AXTextMarkerObject.objCClass, AXTextMarkerObject.states, AXTextMarkerState(bytes))
}

@c(_AXTextMarkerGetTypeID) public func AXTextMarkerGetTypeID() -> UInt { axTextMarkerTypeID }

@c(_AXTextMarkerCreate)
public func AXTextMarkerCreate(_ allocator: Ref?, _ bytes: UnsafePointer<UInt8>?, _ length: Int) -> Ref? {
    guard length >= 0, bytes != nil || length == 0 else { return nil }
    return makeMarker(length == 0 ? [] : Array(UnsafeBufferPointer(start: bytes, count: length)))
}

/// The marker's own copy of its bytes, which lives as long as it.
@c(_AXTextMarkerGetBytePtr)
public func AXTextMarkerGetBytePtr(_ marker: Ref?) -> UnsafePointer<UInt8>? {
    guard let state = AXTextMarkerObject.states[marker] else { return nil }
    return UnsafePointer(state.storage.baseAddress)
}

@c(_AXTextMarkerGetLength)
public func AXTextMarkerGetLength(_ marker: Ref?) -> Int { AXTextMarkerObject.states[marker]?.count ?? 0 }

final class AXTextMarkerRangeState: @unchecked Sendable {
    let start: [UInt8], end: [UInt8]
    init(start: [UInt8], end: [UInt8]) { (self.start, self.end) = (start, end) }
}

@ObjCClass("AXTextMarkerRange")
public final class AXTextMarkerRangeObject: NSObject {
    static let states = StateTable<AXTextMarkerRangeState>()

    @ObjCMethod("dealloc")
    func dealloc() {
        AXTextMarkerRangeObject.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: AXTextMarkerRangeObject.objCClass.pointer)
    }

    @ObjCMethod("_cfTypeID") func cfTypeID() -> UInt { axTextMarkerRangeTypeID }

    @ObjCMethod("isEqual:")
    func isEqual(_ other: NSObject?) -> Bool {
        guard let these = AXTextMarkerRangeObject.states[objcObject],
              let those = AXTextMarkerRangeObject.states[other?.objcObject] else { return false }
        return these.start == those.start && these.end == those.end
    }

    @ObjCMethod("hash") func rangeHash() -> UInt {
        guard let state = AXTextMarkerRangeObject.states[objcObject] else { return 0 }
        return bytesHash(state.start) &* 31 &+ bytesHash(state.end)
    }
}

@c(_AXTextMarkerRangeGetTypeID) public func AXTextMarkerRangeGetTypeID() -> UInt { axTextMarkerRangeTypeID }

@c(_AXTextMarkerRangeCreate)
public func AXTextMarkerRangeCreate(_ allocator: Ref?, _ start: Ref?, _ end: Ref?) -> Ref? {
    guard let from = AXTextMarkerObject.states[start], let to = AXTextMarkerObject.states[end] else { return nil }
    return makeObject(AXTextMarkerRangeObject.objCClass, AXTextMarkerRangeObject.states,
                      AXTextMarkerRangeState(start: from.bytes, end: to.bytes))
}

/// New markers, equal to the ones the range was made with.
@c(_AXTextMarkerRangeCopyStartMarker)
public func AXTextMarkerRangeCopyStartMarker(_ range: Ref?) -> Ref? { AXTextMarkerRangeObject.states[range].map { makeMarker($0.start) } }

@c(_AXTextMarkerRangeCopyEndMarker)
public func AXTextMarkerRangeCopyEndMarker(_ range: Ref?) -> Ref? { AXTextMarkerRangeObject.states[range].map { makeMarker($0.end) } }
#endif
