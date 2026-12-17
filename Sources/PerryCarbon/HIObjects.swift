import CPerryCarbon
import Glibc
import GraphiteCore
import GraphiteViews

// HIObject.h: classes a program registers, over HIView or over nothing, the
// objects it makes of them, and objects that are sent another's events. The
// classes are GraphiteViews'; making an object sends its events here.

private let paramErr: Int32 = -50
private let notHandled: Int32 = -9874

/// What a class's handler is called with.
struct ClassHandler {
    let procedure: UnsafeMutableRawPointer
    /// Pairs of a class and a kind, as EventTypeSpecs.
    let types: [UInt32]
    /// What it is constructed with. An object's own data comes after that.
    let userData: UnsafeMutableRawPointer?

    func takes(_ type: UInt32, _ kind: UInt32) -> Bool {
        stride(from: 0, to: types.count - 1, by: 2).contains { types[$0] == type && types[$0 + 1] == kind }
    }
}

typealias HIClass = ObjectClass<ClassHandler>

enum HIClasses {
    static let view = "com.apple.hiview"
    static let window = "com.apple.hitoolbox.window.viewadapter"

    private static let views = [
        "HIBevelButton", "HIChasingArrows", "HICheckBox", "HICheckBoxGroup", "HIClock", "HICocoaView", "HIComboBox", "HIDataBrowser",
        "HIDisclosureButton", "HIDisclosureTriangle", "HIGroupBox", "HIIconView", "HIImageView", "HIImageWell", "HILittleArrows", "HIMenuView",
        "HIPictureView", "HIPlacardView", "HIPopupButton", "HIProgressBar", "HIPushButton", "HIRadioButton", "HIRadioGroup", "HIRelevanceBar",
        "HIRoundButton", "HIScrollBar", "HIScrollView", "HISearchField", "HISegmentedView", "HISlider", "HIStandardMenuView", "HIStaticTextView",
        "HITabbedView", "HITextField", "HITextView", "HIUserPane", "HIVisualSeparator", "HIWindowHeaderView", "higrowboxview", "hipopuparrow",
    ]
    private static let others = [window, "com.apple.HIApplication", "com.apple.hitoolbaritem", "com.apple.appobjects.HITextLengthFilter"]

    nonisolated(unsafe) static var all: ObjectClasses<ClassHandler> = {
        var classes = ObjectClasses<ClassHandler>()
        func add(_ name: String, _ base: String?) { _ = try? classes.register(name, base: base, handler: nil, constructs: false) }
        add(view, nil)
        for name in views { add("com.apple." + name, view) }
        for name in others { add(name, nil) }
        return classes
    }()

    /// HIObjectClassRefs, which are the classes.
    nonisolated(unsafe) static var references: [UnsafeMutableRawPointer: HIClass] = [:]

    static func reference(to type: HIClass) -> UnsafeMutableRawPointer {
        let pointer = Unmanaged.passUnretained(type).toOpaque()
        references[pointer] = type
        return pointer
    }
}

/// What HIObject keeps for an object, whichever of Carbon's it is.
final class ObjectInfo {

    /// For one made by HIObjectCreate.
    var type: HIClass?
    /// What the classes that made it keep for it, by their names.
    var data: [String: UnsafeMutableRawPointer] = [:]
    var delegates = ObjectDelegates<UnsafeMutableRawPointer>()
    var isArchivingIgnored = true
    var customData: UnsafeMutableRawPointer?
    /// The features a control's class gave it that a view has none like.
    var controlFeatures: UInt32 = 0

    nonisolated(unsafe) private static var all: [UnsafeMutableRawPointer: ObjectInfo] = [:]

    static func existing(_ object: UnsafeMutableRawPointer) -> ObjectInfo? { all[object] }

    static func of(_ object: UnsafeMutableRawPointer) -> ObjectInfo {
        if let found = all[object] { return found }
        let new = ObjectInfo()
        all[object] = new
        return new
    }

    /// It goes away, and is nobody's delegate any more.
    static func forget(_ object: UnsafeMutableRawPointer) {
        if let info = all.removeValue(forKey: object) { releaseObject(info.customData) }
        guard carbon_has_delegates else { return }
        for info in all.values {
            for position in DelegatePosition.allCases {
                while (try? info.delegates.remove(object, at: position)) != nil {}
            }
        }
    }

    /// kEventHIObjectDestruct to the handlers installed on it, where a program
    /// lets go of what it keeps for it, and then to each class it has data of,
    /// the last first.
    static func destroy(_ object: UnsafeMutableRawPointer) {
        let event = ViewEvent(ViewEvent.object, 3)
        _ = carbon_event_send(event.pointer, eventTarget(of: object))
        if let info = all[object], let type = info.type {
            for each in type.lineage.reversed() {
                guard let handler = each.handler, let data = info.data[each.identifier], handler.takes(ViewEvent.object, 3) else { continue }
                let event = ViewEvent(ViewEvent.object, 3)
                _ = carbon_event_call(event.pointer, handler.procedure, data, eventTarget(of: object))
            }
            type.removeInstance()
        }
        forget(object)
    }
}

/// A CoreFoundation object's reference.
func releaseObject(_ object: UnsafeMutableRawPointer?) {
    guard let object else { return }
    Foundation.release?(object)
}

func retainObject(_ object: UnsafeMutableRawPointer?) {
    guard let object else { return }
    _ = Foundation.retain?(object)
}

private enum Foundation {
    typealias Make = @convention(c) (UnsafeRawPointer?, UnsafePointer<UnsafeMutableRawPointer?>?, Int, UnsafeRawPointer?) -> UnsafeMutableRawPointer?
    typealias MakeDictionary = @convention(c) (UnsafeRawPointer?, UnsafePointer<UnsafeMutableRawPointer?>?, UnsafePointer<UnsafeMutableRawPointer?>?,
                                               Int, UnsafeRawPointer?, UnsafeRawPointer?) -> UnsafeMutableRawPointer?

    static func symbol(_ name: String) -> UnsafeMutableRawPointer? {
        name.withCString { carbon_function("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation", $0) }
    }

    static let release = symbol("_CFRelease").map { unsafeBitCast($0, to: (@convention(c) (UnsafeMutableRawPointer?) -> Void).self) }
    static let retain = symbol("_CFRetain").map { unsafeBitCast($0, to: (@convention(c) (UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?).self) }
    static let makeArray = symbol("_CFArrayCreate").map { unsafeBitCast($0, to: Make.self) }
    static let makeDictionary = symbol("_CFDictionaryCreate").map { unsafeBitCast($0, to: MakeDictionary.self) }
}

// MARK: - Objects

/// The object a pointer is, or nil: a view, a window, or one that is neither.
func hiObject(_ pointer: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let pointer else { return nil }
    if carbon_control_from(pointer) != nil { return pointer }
    if pointer.load(as: UInt32.self) == 0x4849_4F42 { return pointer }
    return carbon_window_from(pointer.assumingMemoryBound(to: carbon_window.self)) != nil ? pointer : nil
}

private func eventTarget(of object: UnsafeMutableRawPointer) -> OpaquePointer? {
    if let control = carbon_control_from(object) { return control.pointee.target }
    if object.load(as: UInt32.self) == 0x4849_4F42 { return object.load(as: carbon_object.self).target }
    return carbon_window_from(object.assumingMemoryBound(to: carbon_window.self))?.pointee.target
}

private func classOf(_ object: UnsafeMutableRawPointer) -> HIClass? {
    if let type = ObjectInfo.existing(object)?.type { return type }
    if object == carbon_target_owner(carbon_application_target()) { return HIClasses.all["com.apple.HIApplication"] }
    guard let control = carbon_control_from(object) else { return HIClasses.all[HIClasses.window] }
    return HIClasses.all[ControlClass.of(control).name]
}

@c(_HIObjectGetEventTarget)
public func HIObjectGetEventTarget(_ object: UnsafeMutableRawPointer?) -> OpaquePointer? { hiObject(object).flatMap(eventTarget) }

@c(_HIObjectFromEventTarget)
public func HIObjectFromEventTarget(_ target: OpaquePointer?) -> UnsafeMutableRawPointer? { hiObject(carbon_target_owner(target)) }

/// HIObjectRef HIObjectGetEventHandlerObject(EventHandlerCallRef): the object
/// whose handler is running.
@c(_HIObjectGetEventHandlerObject)
public func HIObjectGetEventHandlerObject(_ call: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    hiObject(carbon_target_owner(carbon_call_target(call)))
}

@c(_HIObjectCopyClassID)
public func HIObjectCopyClassID(_ object: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    hiObject(object).flatMap(classOf).flatMap { makeCFString($0.identifier) }
}

@c(_HIObjectIsOfClass)
public func HIObjectIsOfClass(_ object: UnsafeMutableRawPointer?, _ identifier: UnsafeRawPointer?) -> UInt8 {
    guard let object = hiObject(object), let name = characters(of: identifier) else { return 0 }
    return classOf(object)?.isKind(of: name) == true ? 1 : 0
}

/// void *HIObjectDynamicCast(HIObjectRef, CFStringRef): what the class keeps
/// for the object, if it is one of its.
@c(_HIObjectDynamicCast)
public func HIObjectDynamicCast(_ object: UnsafeMutableRawPointer?, _ identifier: UnsafeRawPointer?) -> UnsafeMutableRawPointer? {
    guard let object = hiObject(object), let name = characters(of: identifier), classOf(object)?.isKind(of: name) == true else { return nil }
    // The Toolbox keeps to itself what its own classes have.
    return ObjectInfo.existing(object)?.data[name]
}

@c(_HIObjectPrintDebugInfo)
public func HIObjectPrintDebugInfo(_ object: UnsafeMutableRawPointer?) {
    guard let object = hiObject(object) else { return }
    let event = ViewEvent(ViewEvent.object, 5)
    _ = carbon_event_send(event.pointer, eventTarget(of: object))
    let line = "HIObject \(object): \(classOf(object)?.identifier ?? "no class"), retain count \(carbon_control_retain_count(object))\n"
    _ = line.withCString { write(2, $0, strlen($0)) }
}

// MARK: - Classes

/// OSStatus HIObjectRegisterSubclass(CFStringRef, CFStringRef base,
/// OptionBits, EventHandlerUPP, ItemCount, const EventTypeSpec *, void *,
/// HIObjectClassRef *).
@c(_HIObjectRegisterSubclass)
public func HIObjectRegisterSubclass(_ identifier: UnsafeRawPointer?, _ base: UnsafeRawPointer?, _ options: UInt32,
                                     _ procedure: UnsafeMutableRawPointer?, _ count: UInt, _ types: UnsafePointer<UInt32>?,
                                     _ userData: UnsafeMutableRawPointer?, _ type: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let name = characters(of: identifier) else { return paramErr }
    let list = types.map { Array(UnsafeBufferPointer(start: $0, count: Int(count) * 2)) } ?? []
    let handler = procedure.map { ClassHandler(procedure: $0, types: list, userData: userData) }
    return viewStatus { () throws(ViewError) in
        let parent = characters(of: base)
        let new = try HIClasses.all.register(name, base: parent, handler: handler, constructs: handler?.takes(ViewEvent.object, 1) ?? false)
        type?.pointee = HIClasses.reference(to: new)
    }
}

@c(_HIObjectUnregisterClass)
public func HIObjectUnregisterClass(_ reference: UnsafeMutableRawPointer?) -> Int32 {
    guard let reference, let type = HIClasses.references[reference] else { return paramErr }
    let result = viewStatus { () throws(ViewError) in try HIClasses.all.unregister(type) }
    if result == 0 { HIClasses.references[reference] = nil }
    return result
}

/// OSStatus HIObjectCreate(CFStringRef, EventRef, HIObjectRef *): each class
/// constructs its part of the object, the first first, then each is told to
/// initialize it.
@c(_HIObjectCreate)
public func HIObjectCreate(_ identifier: UnsafeRawPointer?, _ parameters: UnsafeMutableRawPointer?,
                           _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let out, let name = characters(of: identifier), let type = HIClasses.all[name] else { return paramErr }
    out.pointee = nil
    guard let object = makeObject(type) else { return -108 }
    let info = ObjectInfo.of(object)
    info.type = type
    type.addInstance()
    let result = construct(object, info, type, parameters)
    guard result == 0 else {
        _ = carbon_release_control(object)
        return result
    }
    out.pointee = object
    return 0
}

private func makeObject(_ type: HIClass) -> UnsafeMutableRawPointer? {
    if type.isKind(of: HIClasses.view) {
        // The Toolbox's own class it comes from says which control it is.
        let name = type.lineage.last { $0.handler == nil && $0.identifier.hasPrefix("com.apple.") }?.identifier ?? HIClasses.view
        return name.withCString { UnsafeMutableRawPointer(carbon_control_for_class($0)) }
    }
    guard let memory = malloc(MemoryLayout<carbon_object>.size) else { return nil }
    memory.initializeMemory(as: carbon_object.self, to: carbon_object(magic: 0x4849_4F42, retains: 1, target: carbon_target_new(memory)))
    return memory
}

private func construct(_ object: UnsafeMutableRawPointer, _ info: ObjectInfo, _ type: HIClass, _ parameters: UnsafeMutableRawPointer?) -> Int32 {
    let instance = code("hioi"), target = eventTarget(of: object)
    let classes = type.lineage.compactMap { type in type.handler.map { (type.identifier, $0) } }
    for (name, handler) in classes {
        let event = ViewEvent(ViewEvent.object, 1)
        event.put(instance, ViewEvent.object, object)
        let result = carbon_event_call(event.pointer, handler.procedure, handler.userData, target)
        guard result == 0 else { return result }
        let data = event.take(instance, code("void"), UnsafeMutableRawPointer?.none) ?? nil
        info.data[name] = data ?? object
        handler.types.withUnsafeBufferPointer { _ = carbon_target_install(target, handler.procedure, handler.types.count / 2, $0.baseAddress, data) }
    }
    if let control = carbon_control_from(object), let view = ControlView.of(control)?.view {
        let name = code("cftr"), number = code("magn")
        let event = ViewEvent(1000, to: control)
        event.put(name, number, carbon_view_features(control))
        for (name, handler) in classes where handler.takes(ViewEvent.control, 1000) {
            let result = carbon_event_call(event.pointer, handler.procedure, info.data[name], target)
            guard result == 0 || result == notHandled else { return result }
        }
        if let features = event.take(name, number, UInt32(0)) {
            info.controlFeatures = features & ~ControlClass.shared
            try? view.changeFeatures(set: ViewFeatures(rawValue: features & ControlClass.shared), clear: [])
        }
    }
    let made = ViewEvent(ViewEvent.object, 2)
    for (name, handler) in classes where handler.takes(ViewEvent.object, 2) {
        let result = carbon_event_call(parameters ?? made.pointer, handler.procedure, info.data[name], target)
        guard result == 0 || result == notHandled else { return result }
    }
    return 0
}

@c @implementation
public func carbon_object_destroy(_ object: UnsafeMutablePointer<carbon_object>?) {
    guard let object else { return }
    object.pointee.retains = 1 << 30
    ObjectInfo.destroy(UnsafeMutableRawPointer(object))
    carbon_target_free(object.pointee.target)
    object.pointee.magic = 0
    free(object)
}

/// OSStatus HIObjectCreateFromBundle(CFBundleRef, HIObjectRef *): a bundle
/// names the object archived in it, which nothing here reads.
@c(_HIObjectCreateFromBundle)
public func HIObjectCreateFromBundle(_ bundle: UnsafeMutableRawPointer?, _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    out?.pointee = nil
    return paramErr
}

// MARK: - Archives and accessibility

@c(_HIObjectIsArchivingIgnored)
public func HIObjectIsArchivingIgnored(_ object: UnsafeMutableRawPointer?) -> UInt8 {
    hiObject(object).map { ObjectInfo.existing($0)?.isArchivingIgnored ?? true } == true ? 1 : 0
}

@c(_HIObjectSetArchivingIgnored)
public func HIObjectSetArchivingIgnored(_ object: UnsafeMutableRawPointer?, _ ignored: UInt8) -> Int32 {
    guard let object = hiObject(object) else { return paramErr }
    ObjectInfo.of(object).isArchivingIgnored = ignored != 0
    return 0
}

@c(_HIObjectCopyCustomArchiveData)
public func HIObjectCopyCustomArchiveData(_ object: UnsafeMutableRawPointer?, _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let object = hiObject(object), let out else { return paramErr }
    out.pointee = ObjectInfo.existing(object)?.customData
    retainObject(out.pointee)
    return 0
}

@c(_HIObjectSetCustomArchiveData)
public func HIObjectSetCustomArchiveData(_ object: UnsafeMutableRawPointer?, _ data: UnsafeMutableRawPointer?) -> Int32 {
    guard let object = hiObject(object) else { return paramErr }
    let info = ObjectInfo.of(object)
    retainObject(data)
    releaseObject(info.customData)
    info.customData = data
    return 0
}

private func accessibilityIgnored(_ object: UnsafeMutableRawPointer?) -> UnsafeMutablePointer<Bool>? {
    guard let object = hiObject(object) else { return nil }
    let isControl = carbon_control_from(object) != nil
    guard isControl || object.load(as: UInt32.self) != 0x4849_4F42 else { return nil }
    let offset = isControl ? MemoryLayout<carbon_control>.offset(of: \.accessibilityIgnored) : MemoryLayout<carbon_window>.offset(of: \.accessibilityIgnored)
    return offset.map { (object + $0).assumingMemoryBound(to: Bool.self) }
}

@c(_HIObjectSetAccessibilityIgnored)
public func HIObjectSetAccessibilityIgnored(_ object: UnsafeMutableRawPointer?, _ ignored: UInt8) -> Int32 {
    guard let flag = accessibilityIgnored(object) else { return paramErr }
    flag.pointee = ignored != 0
    return 0
}

@c(_HIObjectIsAccessibilityIgnored)
public func HIObjectIsAccessibilityIgnored(_ object: UnsafeMutableRawPointer?) -> UInt8 { accessibilityIgnored(object)?.pointee == true ? 1 : 0 }

// MARK: - Delegates

/// OSStatus HIObjectAddDelegate(HIObjectRef, HIObjectRef, HIDelegatePosition):
/// the delegate is sent the object's events, before its own handlers or after.
@c(_HIObjectAddDelegate)
public func HIObjectAddDelegate(_ object: UnsafeMutableRawPointer?, _ delegate: UnsafeMutableRawPointer?, _ position: UInt32) -> Int32 {
    guard let object = hiObject(object), let delegate = hiObject(delegate), let position = DelegatePosition(rawValue: position) else { return paramErr }
    ObjectInfo.of(object).delegates.add(delegate, at: position)
    carbon_has_delegates = true
    return 0
}

@c(_HIObjectRemoveDelegate)
public func HIObjectRemoveDelegate(_ object: UnsafeMutableRawPointer?, _ delegate: UnsafeMutableRawPointer?, _ position: UInt32) -> Int32 {
    guard let object = hiObject(object), let delegate, let position = DelegatePosition(rawValue: position) else { return paramErr }
    return viewStatus { () throws(ViewError) in try ObjectInfo.of(object).delegates.remove(delegate, at: position) }
}

/// OSStatus HIObjectCopyDelegates(HIObjectRef, CFDictionaryRef *): an array of
/// those at each position.
@c(_HIObjectCopyDelegates)
public func HIObjectCopyDelegates(_ object: UnsafeMutableRawPointer?, _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let object = hiObject(object), let out, let makeArray = Foundation.makeArray, let makeDictionary = Foundation.makeDictionary else { return paramErr }
    let delegates = ObjectInfo.existing(object)?.delegates ?? ObjectDelegates()
    // Arrays of Carbon's own objects, which nothing retains.
    let keys = ["HIDelegateBefore", "HIDelegateAfter"].map(makeCFString)
    let arrays = DelegatePosition.allCases.map { position in
        let list = delegates[position].map { Optional($0) }
        return list.withUnsafeBufferPointer { makeArray(nil, $0.baseAddress, $0.count, nil) }
    }
    out.pointee = makeDictionary(nil, keys, arrays, 2, Foundation.symbol("_kCFTypeDictionaryKeyCallBacks"),
                                 Foundation.symbol("_kCFTypeDictionaryValueCallBacks"))
    for each in keys + arrays { releaseObject(each) }
    return out.pointee == nil ? -108 : 0
}

@c @implementation
public func carbon_object_delegates(_ object: UnsafeMutableRawPointer?, _ position: UInt32, _ targets: UnsafeMutablePointer<OpaquePointer?>?,
                                    _ limit: Int32) -> Int32 {
    guard let object, let targets, let position = DelegatePosition(rawValue: position), let info = ObjectInfo.existing(object) else { return 0 }
    var count = 0
    for delegate in info.delegates[position] where count < Int(limit) {
        guard let target = eventTarget(of: delegate) else { continue }
        targets[count] = target
        count += 1
    }
    return Int32(count)
}
