import CPerryGeometry
import GraphiteCore
import GraphiteEvents
import PerryObjCInterop

// Mac apps' alone: armv7 runs only iOS apps, so it has none of this.
#if !arch(arm)
// What Cocoa apps do with Carbon's EventRefs (the loader maps Carbon to
// AppKit), over Graphite's events: the event a program makes with
// CreateEvent is a Graphite CarbonEvent, and an NSEvent that ReceiveNextEvent
// hands out is read as one, with the class, kind and parameters Carbon
// gives such an event.

/// Graphite's event class and kind, apart from NSEvent's type.
typealias CarbonEventType = GraphiteEvents.EventType

// AppKit dispatches NSEvents from SDL and does not keep a native CGEvent
// queue. Polls from Carbon clients leave AppKit's pending input in place.
@c(__AcquireMatchingCGEvent)
public func AcquireMatchingCGEvent(_ after: UnsafeRawPointer?, _ remove: Bool, _ predicate: UnsafeRawPointer?) -> UnsafeMutableRawPointer? {
    nil
}

private let noErr: Int32 = 0
private let paramErr: Int32 = -50
/// errAECoercionFail.
private let coercionFail: Int32 = -1700
/// eventParameterNotFoundErr.
private let parameterNotFound: Int32 = -9870
/// eventNotHandledErr.
let eventNotHandled: Int32 = -9874

/// An EventRef a program made, or was given from a queue: the Graphite event
/// it stands for. It is its own Objective-C object, so that retaining and
/// releasing it are the program's.
@ObjCClass("__PerryCarbonEvent")
final class CarbonEventObject: NSObject {
    var event = CarbonEvent(type: CarbonEventType(eventClass: FourCharCode(rawValue: 0), kind: 0), time: 0)

    @ObjCMethod("init")
    public required override init() { super.init() }

    init(_ event: CarbonEvent) {
        super.init()
        self.event = event
    }

    /// The object as a reference the caller owns.
    var owned: UnsafeMutableRawPointer? { ObjCRuntime.retain(objcObject) }
}

/// The Carbon event an EventRef stands for: a made one's own, or an NSEvent
/// read as one.
func carbonEvent(_ reference: UnsafeMutableRawPointer?) -> CarbonEvent? {
    guard let reference else { return nil }
    let object = NSObject(reference)
    if let made = object.as(CarbonEventObject.self) { return made.event }
    if let event = object.as(NSEvent.self) { return CarbonEvent(event) }
    return nil
}

/// The modifier keys as Carbon's event modifiers (cmdKey, shiftKey, alphaLock,
/// optionKey, controlKey), from NSEvent's flags.
func carbonModifiers(_ flags: UInt) -> UInt32 {
    var modifiers: UInt32 = 0
    if flags & ModifierFlags.command != 0 { modifiers |= 0x100 }
    if flags & ModifierFlags.shift != 0 { modifiers |= 0x200 }
    if flags & ModifierFlags.capsLock != 0 { modifiers |= 0x400 }
    if flags & ModifierFlags.option != 0 { modifiers |= 0x800 }
    if flags & ModifierFlags.control != 0 { modifiers |= 0x1000 }
    return modifiers
}

private func bytes<Value>(of value: Value) -> [UInt8] { withUnsafeBytes(of: value) { Array($0) } }

extension CarbonEvent {
    /// An NSEvent as Carbon has it: kEventClassMouse's mouse events and
    /// kEventClassKeyboard's key events, with their usual parameters.
    init(_ event: NSEvent) {
        let type: CarbonEventType
        switch event.type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown: type = CarbonEventType(eventClass: "mous", kind: 1)
        case .leftMouseUp, .rightMouseUp, .otherMouseUp: type = CarbonEventType(eventClass: "mous", kind: 2)
        case .mouseMoved: type = CarbonEventType(eventClass: "mous", kind: 5)
        case .leftMouseDragged, .rightMouseDragged, .otherMouseDragged: type = CarbonEventType(eventClass: "mous", kind: 6)
        case .scrollWheel: type = CarbonEventType(eventClass: "mous", kind: 10)
        case .keyDown: type = CarbonEventType(eventClass: "keyb", kind: event.isARepeat ? 2 : 1)
        case .keyUp: type = CarbonEventType(eventClass: "keyb", kind: 3)
        case .flagsChanged: type = CarbonEventType(eventClass: "keyb", kind: 4)
        default: type = CarbonEventType(eventClass: "appl", kind: 0)
        }
        self.init(type: type, time: event.timestamp)
        setParameter("kmod", type: "magn", bytes: bytes(of: carbonModifiers(event.modifierFlags)))
        if event.type.isKey {
            setParameter("kcod", type: "magn", bytes: bytes(of: UInt32(event.keyCode)))
        } else if event.type.isMouse {
            setParameter("mloc", type: "QDpt", bytes: bytes(of: (Double(event.locationInWindow.x), Double(event.locationInWindow.y))))
            // kEventMouseButtonPrimary, Secondary, Tertiary.
            let button: UInt16 = event.buttonNumber == 0 ? 1 : event.buttonNumber == 1 ? 2 : 3
            setParameter("mbtn", type: "mbtn", bytes: bytes(of: button))
        }
    }
}

// MARK: - Making and reading events

/// OSStatus CreateEvent(CFAllocatorRef, UInt32 class, UInt32 kind, EventTime,
/// EventAttributes, EventRef *): the new event (+1). A time of 0 is now.
@c(_CreateEvent)
public func CreateEvent(_ allocator: UnsafeRawPointer?, _ eventClass: UInt32, _ kind: UInt32, _ time: Double, _ attributes: UInt32,
                        _ event: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let event else { return paramErr }
    let type = CarbonEventType(eventClass: FourCharCode(rawValue: eventClass), kind: kind)
    event.pointee = CarbonEventObject(CarbonEvent(type: type, time: time == 0 ? Clock.now : time, attributes: attributes)).owned
    return noErr
}

/// EventRef CopyEvent(EventRef): a copy of the event (+1) with a table of
/// parameters of its own.
@c(_CopyEvent)
public func CopyEvent(_ event: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    carbonEvent(event).flatMap { CarbonEventObject($0).owned }
}

@c(_GetEventClass) public func GetEventClass(_ event: UnsafeMutableRawPointer?) -> UInt32 { carbonEvent(event)?.type.eventClass.rawValue ?? 0 }
@c(_GetEventKind) public func GetEventKind(_ event: UnsafeMutableRawPointer?) -> UInt32 { carbonEvent(event)?.type.kind ?? 0 }
@c(_GetEventTime) public func GetEventTime(_ event: UnsafeMutableRawPointer?) -> Double { carbonEvent(event)?.time ?? 0 }

/// OSStatus SetEventTime(EventRef, EventTime): only for the events a program
/// made; an NSEvent's time is its own.
@c(_SetEventTime)
public func SetEventTime(_ event: UnsafeMutableRawPointer?, _ time: Double) -> Int32 {
    guard let event, let made = NSObject(event).as(CarbonEventObject.self) else { return paramErr }
    made.event.time = time
    return noErr
}

/// EventRef GetCurrentEvent(void): the event the application is handling, as
/// NSApp's currentEvent is, or NULL; not retained.
@c(_GetCurrentEvent)
public func GetCurrentEvent() -> UnsafeMutableRawPointer? { App.shared?.currentEvent?.objcObject }

/// Use the modifiers captured with the event, even if a key has since
/// been released. Outside an event, report the keyboard's current state.
@c(_GetCurrentEventKeyModifiers)
public func GetCurrentEventKeyModifiers() -> UInt32 {
    carbonModifiers(App.shared?.currentEvent?.modifierFlags ?? NSEvent.currentModifierFlags)
}

/// UInt32 GetCurrentKeyModifiers(void): the modifier keys down now.
@c(_GetCurrentKeyModifiers)
public func GetCurrentKeyModifiers() -> UInt32 { carbonModifiers(NSEvent.currentModifierFlags) }

/// The pressed mouse buttons, with the primary button in bit zero.
@c(_GetCurrentEventButtonState)
public func GetCurrentEventButtonState() -> UInt32 { UInt32(truncatingIfNeeded: MouseButtons.pressed) }

// MARK: - Parameters

/// OSStatus SetEventParameter(EventRef, EventParamName, EventParamType,
/// ByteCount, const void *): a made event's parameter, replacing one of the
/// name; paramErr for another's event or no data.
@c(_SetEventParameter)
public func SetEventParameter(_ event: UnsafeMutableRawPointer?, _ name: UInt32, _ type: UInt32, _ size: Int, _ data: UnsafeRawPointer?) -> Int32 {
    guard let event, let made = NSObject(event).as(CarbonEventObject.self), size >= 0, data != nil || size == 0 else { return paramErr }
    let value = data.map { Array(UnsafeRawBufferPointer(start: $0, count: size)) } ?? []
    made.event.setParameter(FourCharCode(rawValue: name), type: FourCharCode(rawValue: type), bytes: value)
    return noErr
}

/// The whole number a parameter holds, if it is one: a SInt16 ('shor'), SInt32
/// ('long') or UInt32 ('magn').
private func integerValue(_ parameter: EventParameter) -> Int64? {
    parameter.bytes.withUnsafeBytes { bytes in
        switch (parameter.type.rawValue, bytes.count) {
        case (0x7368_6f72, 2): return Int64(bytes.loadUnaligned(as: Int16.self))
        case (0x6c6f_6e67, 4): return Int64(bytes.loadUnaligned(as: Int32.self))
        case (0x6d61_676e, 4): return Int64(bytes.loadUnaligned(as: UInt32.self))
        default: return nil
        }
    }
}

/// A whole number as the type asked for, nil if it doesn't fit (errAECoercionFail)
/// or isn't one of the whole-number types; 'TEXT' is its digits.
private func coerced(_ number: Int64, to type: UInt32) -> [UInt8]? {
    switch type {
    case 0x7368_6f72: return Int16(exactly: number).map { bytes(of: $0) }
    case 0x6c6f_6e67: return Int32(exactly: number).map { bytes(of: $0) }
    case 0x6d61_676e: return UInt32(exactly: number).map { bytes(of: $0) }
    case 0x5445_5854: return Array(String(number).utf8)
    default: return nil
    }
}

/// OSStatus GetEventParameter(EventRef, EventParamName, EventParamType desired,
/// EventParamType *actual, ByteCount size, ByteCount *actualSize, void *data):
/// the parameter, as the type asked for or one it can be coerced to (a whole
/// number to another that holds it, or to text); eventParameterNotFoundErr if there is none, and
/// errAECoercionFail if it can't be that type. With no data to fill, the
/// parameter's own type and size, as macOS answers. A wildcard type is paramErr.
@c(_GetEventParameter)
public func GetEventParameter(_ event: UnsafeMutableRawPointer?, _ name: UInt32, _ desired: UInt32, _ actual: UnsafeMutablePointer<UInt32>?,
                              _ size: Int, _ actualSize: UnsafeMutablePointer<Int>?, _ data: UnsafeMutableRawPointer?) -> Int32 {
    guard let event = carbonEvent(event) else { return paramErr }
    guard desired != 0x2a2a_2a2a else { return paramErr }                    // '****'
    guard let parameter = event.parameter(FourCharCode(rawValue: name)) else { return parameterNotFound }
    var type = parameter.type.rawValue, value = parameter.bytes
    if data != nil, type != desired {
        guard let number = integerValue(parameter), let converted = coerced(number, to: desired) else { return coercionFail }
        type = desired
        value = converted
    }
    actual?.pointee = type
    actualSize?.pointee = value.count
    if let data, size > 0 { value.withUnsafeBytes { data.copyMemory(from: $0.baseAddress!, byteCount: min(size, value.count)) } }
    return noErr
}

/// OSStatus RemoveEventParameter(EventRef, EventParamName): a made event's
/// parameter off it; none there is not an error, as macOS answers.
@c(_RemoveEventParameter)
public func RemoveEventParameter(_ event: UnsafeMutableRawPointer?, _ name: UInt32) -> Int32 {
    guard let event, let made = NSObject(event).as(CarbonEventObject.self) else { return paramErr }
    made.event.removeParameter(FourCharCode(rawValue: name))
    return noErr
}

// MARK: - Secure event input

private let secureInput = SecureEventInput()

/// OSStatus EnableSecureEventInput(void): calls nest.
@c(_EnableSecureEventInput)
public func EnableSecureEventInput() -> Int32 {
    secureInput.enable()
    return noErr
}

/// OSStatus DisableSecureEventInput(void): paramErr if it was not enabled.
@c(_DisableSecureEventInput)
public func DisableSecureEventInput() -> Int32 { secureInput.disable() ? noErr : paramErr }

@c(_IsSecureEventInputEnabled) public func IsSecureEventInputEnabled() -> Bool { secureInput.isEnabled }

// MARK: - Text Services Manager documents' properties

/// The application's own properties, which a null document stands for.
private let applicationDocument = TextServices().newDocument(interfaces: [], refCon: 0)

/// OSStatus TSMSetDocumentProperty(TSMDocumentID, TSMDocumentPropertyTag,
/// ByteCount, const void *): for the application (a null document). Documents
/// are Carbon's own, which 64-bit programs get from Carbon itself and have
/// none here: any other is paramErr.
@c(_TSMSetDocumentProperty)
public func TSMSetDocumentProperty(_ document: UnsafeRawPointer?, _ tag: UInt32, _ size: Int, _ data: UnsafeRawPointer?) -> Int32 {
    guard document == nil, size >= 0, data != nil || size == 0 else { return paramErr }
    applicationDocument.setProperty(FourCharCode(rawValue: tag), bytes: data.map { Array(UnsafeRawBufferPointer(start: $0, count: size)) } ?? [])
    return noErr
}

/// Boolean TSMShouldTextInputMenuBeDisplayed(void): whether the menu bar
/// shows the input menu, Mac OS X's own. The
/// desktop shows its own input method's.
@c(_TSMShouldTextInputMenuBeDisplayed)
public func TSMShouldTextInputMenuBeDisplayed() -> Bool { false }

/// OSStatus TSMRemoveDocumentProperty(TSMDocumentID, TSMDocumentPropertyTag):
/// removing one never set is not an error.
@c(_TSMRemoveDocumentProperty)
public func TSMRemoveDocumentProperty(_ document: UnsafeRawPointer?, _ tag: UInt32) -> Int32 {
    guard document == nil else { return paramErr }
    applicationDocument.removeProperty(FourCharCode(rawValue: tag))
    return noErr
}

// MARK: - Apple events as Carbon events

/// OSStatus AEProcessEvent(EventRef): for an Apple event (class 'eppc', kind
/// 1) with its event record ('hle '), which goes to the application's handlers
/// and is taken off the event; eventParameterNotFoundErr without one, and
/// paramErr for any other event, as macOS answers. No Apple event comes to a
/// 64-bit program as a Carbon event, whose Apple events are Cocoa's.
@c(_AEProcessEvent)
public func AEProcessEvent(_ event: UnsafeMutableRawPointer?) -> Int32 {
    guard let event, let made = NSObject(event).as(CarbonEventObject.self) else { return paramErr }
    guard made.event.type == CarbonEventType(eventClass: "eppc", kind: 1) else { return paramErr }
    guard made.event.parameter("hle ") != nil else { return parameterNotFound }
    made.event.removeParameter("hle ")
    return noErr
}
#endif
