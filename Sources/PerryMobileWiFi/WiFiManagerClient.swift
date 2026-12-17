import PerryNetworkManager
import PerryObjCInterop

// WiFiManagerClientRef: an app's connection to the Wi-Fi service, and the run
// loop its callbacks come on. What would change the computer's own network
// (its power, the networks it knows, joining one) is refused: these calls are
// made for the app's purposes, and the network they would drop is everyone's.

final class WiFiManagerState: @unchecked Sendable {
    private let lock = Lock()
    private var waiting: [() -> Void] = []
    private var source: UnsafeMutableRawPointer?
    private var loop: UnsafeMutableRawPointer?
    /// Its devices, by interface. They last as long as it does: AirPort
    /// Utility keeps one from WiFiManagerClientCopyDevices' array without
    /// retaining it.
    private var devices: [String: UnsafeMutableRawPointer] = [:]

    deinit {
        ObjCRuntime.release(source)
        devices.values.forEach { ObjCRuntime.release($0) }
    }

    func device(_ interface: String) -> NSObject {
        lock.withLock {
            if let device = devices[interface] { return NSObject(device) }
            let device = WiFiDeviceClient.make(interface: interface, manager: self)
            devices[interface] = device.objCOwnedReturnValue()
            return device
        }
    }

    func schedule(_ loop: UnsafeMutableRawPointer?, _ mode: UnsafeMutableRawPointer?) {
        guard let calls = RunLoopCalls.shared, let source = lock.withLock({ madeSource(calls) }) else { return }
        lock.withLock { self.loop = loop }
        calls.add(loop, source, mode)
        if lock.withLock({ !waiting.isEmpty }) { wake() }
    }

    func unschedule(_ loop: UnsafeMutableRawPointer?, _ mode: UnsafeMutableRawPointer?) {
        guard let calls = RunLoopCalls.shared, let source = lock.withLock({ self.source }) else { return }
        calls.remove(loop, source, mode)
        lock.withLock { self.loop = nil }
    }

    /// Runs a callback on the run loop, once there is one.
    func deliver(_ callback: @escaping () -> Void) {
        lock.withLock { waiting.append(callback) }
        wake()
    }

    private func wake() {
        let (source, loop) = lock.withLock { (self.source, self.loop) }
        guard let calls = RunLoopCalls.shared, let source, let loop else { return }
        calls.signal(source)
        calls.wakeUp(loop)
    }

    private func run() {
        let callbacks = lock.withLock {
            defer { waiting = [] }
            return waiting
        }
        callbacks.forEach { $0() }
    }

    /// A source of the first kind that runs the callbacks. It owns a
    /// reference to a box that doesn't own the manager's state, which owns it.
    private func madeSource(_ calls: RunLoopCalls) -> UnsafeMutableRawPointer? {
        if let source { return source }
        final class Box { weak var state: WiFiManagerState? }
        let box = Box()
        box.state = self
        let release: @convention(c) (UnsafeRawPointer?) -> Void = { info in
            if let info { Unmanaged<Box>.fromOpaque(info).release() }
        }
        let perform: @convention(c) (UnsafeMutableRawPointer?) -> Void = { info in
            if let info { Unmanaged<Box>.fromOpaque(info).takeUnretainedValue().state?.run() }
        }
        // CFRunLoopSourceContext: version, info, retain, release,
        // copyDescription, equal, hash, schedule, cancel, perform.
        var words = [UInt](repeating: 0, count: 10)
        words[1] = UInt(bitPattern: Unmanaged.passRetained(box).toOpaque())
        words[3] = UInt(bitPattern: unsafeBitCast(release, to: UnsafeRawPointer.self))
        words[9] = UInt(bitPattern: unsafeBitCast(perform, to: UnsafeRawPointer.self))
        source = words.withUnsafeBufferPointer { calls.create(nil, 0, UnsafeRawPointer($0.baseAddress)) }
        return source
    }
}

@ObjCClass("__WiFiManagerClient")
open class WiFiManagerClient: NSObject {
    static let states = StateTable<WiFiManagerState>()

    @ObjCMethod("dealloc")
    func dealloc() {
        WiFiManagerClient.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: WiFiManagerClient.objCClass.pointer)
    }
}

/// WiFiManagerClientRef WiFiManagerClientCreate(CFAllocatorRef, int type): +1.
@c(_WiFiManagerClientCreate)
public func WiFiManagerClientCreate(_ allocator: UnsafeRawPointer?, _ type: Int32) -> UnsafeMutableRawPointer? {
    let object = NSObject(WiFiManagerClient.objCClass.pointer).newInstance()
    WiFiManagerClient.states.set(object.objcObject, WiFiManagerState())
    return object.objCOwnedReturnValue()
}

/// void WiFiManagerClientSetType(WiFiManagerClientRef, int type): how much the
/// client may wake the phone for, which nothing here asks.
@c(_WiFiManagerClientSetType)
public func WiFiManagerClientSetType(_ manager: UnsafeMutableRawPointer?, _ type: Int32) {}

/// void WiFiManagerClientScheduleWithRunLoop(WiFiManagerClientRef, CFRunLoopRef, CFStringRef mode).
@c(_WiFiManagerClientScheduleWithRunLoop)
public func WiFiManagerClientScheduleWithRunLoop(_ manager: UnsafeMutableRawPointer?, _ loop: UnsafeMutableRawPointer?, _ mode: UnsafeMutableRawPointer?) {
    WiFiManagerClient.states[manager]?.schedule(loop, mode)
}

/// void WiFiManagerClientUnscheduleFromRunLoop(WiFiManagerClientRef, CFRunLoopRef, CFStringRef mode).
@c(_WiFiManagerClientUnscheduleFromRunLoop)
public func WiFiManagerClientUnscheduleFromRunLoop(_ manager: UnsafeMutableRawPointer?, _ loop: UnsafeMutableRawPointer?, _ mode: UnsafeMutableRawPointer?) {
    WiFiManagerClient.states[manager]?.unschedule(loop, mode)
}

/// CFArrayRef WiFiManagerClientCopyDevices(WiFiManagerClientRef): the Wi-Fi
/// devices (+1), empty without one.
@c(_WiFiManagerClientCopyDevices)
public func WiFiManagerClientCopyDevices(_ manager: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let state = WiFiManagerClient.states[manager] else { return nil }
    let devices = Blocking.wait { await NetworkManager.shared.wifiDevices() }
    return NSMutableArray.of(devices.map { state.device($0.interface) }).objCOwnedReturnValue()
}

/// CFArrayRef WiFiManagerClientCopyNetworks(WiFiManagerClientRef): the
/// networks the app's calls have saved (+1), which are none, as
/// WiFiManagerClientAddNetwork refuses. NetworkManager's are not listed.
@c(_WiFiManagerClientCopyNetworks)
public func WiFiManagerClientCopyNetworks(_ manager: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    WiFiManagerClient.states[manager] == nil ? nil : NSMutableArray.empty().objCOwnedReturnValue()
}

/// Boolean WiFiManagerClientAddNetwork(WiFiManagerClientRef, WiFiNetworkRef): refused.
@c(_WiFiManagerClientAddNetwork)
public func WiFiManagerClientAddNetwork(_ manager: UnsafeMutableRawPointer?, _ network: UnsafeMutableRawPointer?) -> Bool { false }

/// Boolean WiFiManagerClientSetPower(WiFiManagerClientRef, Boolean): refused.
/// AirPort Utility turns Wi-Fi off and on again to forget an old scan.
@c(_WiFiManagerClientSetPower)
public func WiFiManagerClientSetPower(_ manager: UnsafeMutableRawPointer?, _ on: Bool) -> Bool { false }

/// void WiFiManagerClientEnable(WiFiManagerClientRef) and its opposite:
/// whether the system may join networks by itself. It always may.
@c(_WiFiManagerClientEnable)
public func WiFiManagerClientEnable(_ manager: UnsafeMutableRawPointer?) {}

@c(_WiFiManagerClientDisable)
public func WiFiManagerClientDisable(_ manager: UnsafeMutableRawPointer?) {}
