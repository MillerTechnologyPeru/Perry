import PerryNetworkManager
import PerryObjCInterop

// WiFiDeviceClientRef: a Wi-Fi device. It keeps only its name and reads the
// rest from NetworkManager when asked.

final class WiFiDeviceState {
    let interface: String
    let name: UnsafeMutableRawPointer?
    /// Not owned, as the manager owns the device.
    private(set) weak var manager: WiFiManagerState?
    private let lock = Lock()
    private var scans: [Scan] = []

    init(interface: String, manager: WiFiManagerState) {
        self.interface = interface
        self.manager = manager
        name = interface.objCOwnedReturnValue()
    }

    deinit { ObjCRuntime.release(name) }

    var device: NMDevice? {
        let interface = interface
        return Blocking.wait { await NetworkManager.shared.wifiDevice(named: interface) }
    }

    func began(_ scan: Scan) {
        lock.withLock {
            scans.removeAll { $0.isFinished }
            scans.append(scan)
        }
    }

    func cancelScans() {
        let scans = lock.withLock {
            defer { self.scans = [] }
            return self.scans
        }
        scans.forEach { $0.finish([], error: Scan.cancelled) }
    }
}

@ObjCClass("__WiFiDeviceClient")
open class WiFiDeviceClient: NSObject {
    static let states = StateTable<WiFiDeviceState>()

    @ObjCMethod("dealloc")
    func dealloc() {
        WiFiDeviceClient.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: WiFiDeviceClient.objCClass.pointer)
    }

    static func make(interface: String, manager: WiFiManagerState) -> NSObject {
        let object = NSObject(WiFiDeviceClient.objCClass.pointer).newInstance()
        states.set(object.objcObject, WiFiDeviceState(interface: interface, manager: manager))
        return object
    }
}

/// A scan, which calls back exactly once: an app may wait for that with no
/// limit, as AirPort Utility does.
final class Scan: @unchecked Sendable {
    /// void callback(WiFiDeviceClientRef, CFArrayRef networks, int error, void *context).
    typealias Callback = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, Int32, UnsafeMutableRawPointer?) -> Void

    /// Darwin's ECANCELED.
    static let cancelled: Int32 = 89
    /// NetworkManager's scan ends in 8 seconds whether or not the device
    /// finishes. This is for a NetworkManager that stops answering.
    static let limit: UInt64 = 20

    private let device: UnsafeMutableRawPointer
    private let manager: WiFiManagerState
    private let callback: Callback
    private let context: UnsafeMutableRawPointer?
    private let options: Options
    private let lock = Lock()
    private var finished = false

    init(device: UnsafeMutableRawPointer, manager: WiFiManagerState, options: Options, callback: @escaping Callback, context: UnsafeMutableRawPointer?) {
        self.device = ObjCRuntime.retain(device)!
        self.manager = manager
        self.options = options
        self.callback = callback
        self.context = context
    }

    var isFinished: Bool { lock.withLock { finished } }

    func start(on interface: String) {
        Task {
            if let device = await NetworkManager.shared.wifiDevice(named: interface) {
                finish(options.apply(to: await NetworkManager.shared.scan(deviceAt: device.path)), error: 0)
            } else {
                finish([], error: 0)
            }
        }
        Task {
            try? await Task.sleep(nanoseconds: Scan.limit * 1_000_000_000)
            finish([], error: 0)
        }
    }

    func finish(_ points: [NMAccessPoint], error: Int32) {
        let first = lock.withLock {
            defer { finished = true }
            return !finished
        }
        guard first else { return }
        manager.deliver { [self] in
            let networks = error == 0 ? NSMutableArray.of(points.map { WiFiNetwork.make(Record.of($0)) }) : nil
            callback(device, networks?.objcObject, error, context)
            ObjCRuntime.release(device)
        }
    }

    /// What a scan is asked for, by its dictionary.
    struct Options: Sendable {
        /// SSID_STR: only that network.
        var name: String?
        /// SCAN_MERGE: a network once, though several access points have it.
        var merges = false
        /// SCAN_PHY_MODE: the kinds of radio, of which 802.11a (2) is the
        /// only one that can't be 2.4 GHz. 0 and 1 are any.
        var modes = 0

        init(_ dictionary: UnsafeMutableRawPointer?) {
            guard let fields = dictionary.map({ NSMutableDictionary($0) }) else { return }
            name = fields.string("SSID_STR")
            merges = (fields.integer("SCAN_MERGE") ?? 0) != 0
            modes = fields.integer("SCAN_PHY_MODE") ?? 0
        }

        func apply(to points: [NMAccessPoint]) -> [NMAccessPoint] {
            var kept = points
            if let name { kept = kept.filter { WiFi.ssidString($0.ssid) == name } }
            if modes > 1, modes & 2 == 0 { kept = kept.filter { $0.frequency < 3000 } }
            guard merges else { return kept }
            var strongest: [[UInt8]: NMAccessPoint] = [:]
            for point in kept where point.strength > strongest[point.ssid]?.strength ?? -1 { strongest[point.ssid] = point }
            return kept.filter { strongest[$0.ssid] == $0 }
        }
    }
}

/// CFStringRef WiFiDeviceClientGetInterfaceName(WiFiDeviceClientRef): "wlan0".
@c(_WiFiDeviceClientGetInterfaceName)
public func WiFiDeviceClientGetInterfaceName(_ device: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? { WiFiDeviceClient.states[device]?.name }

/// Boolean WiFiDeviceClientGetPower(WiFiDeviceClientRef): whether it is on.
@c(_WiFiDeviceClientGetPower)
public func WiFiDeviceClientGetPower(_ device: UnsafeMutableRawPointer?) -> Bool {
    WiFiDeviceClient.states[device] != nil && Blocking.wait { await NetworkManager.shared.wirelessEnabled }
}

/// WiFiNetworkRef WiFiDeviceClientCopyCurrentNetwork(WiFiDeviceClientRef): the
/// one it is joined to (+1), or NULL.
@c(_WiFiDeviceClientCopyCurrentNetwork)
public func WiFiDeviceClientCopyCurrentNetwork(_ device: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let path = WiFiDeviceClient.states[device]?.device?.path,
          let point = Blocking.wait({ await NetworkManager.shared.activeAccessPoint(ofDevice: path) }) else { return nil }
    return WiFiNetwork.make(Record.of(point)).objCOwnedReturnValue()
}

/// int WiFiDeviceClientScanAsync(WiFiDeviceClientRef, CFDictionaryRef options,
/// callback, void *context): 0, and then the callback with the networks.
@c(_WiFiDeviceClientScanAsync)
public func WiFiDeviceClientScanAsync(_ device: UnsafeMutableRawPointer?, _ options: UnsafeMutableRawPointer?, _ callback: UnsafeRawPointer?,
                                      _ context: UnsafeMutableRawPointer?) -> Int32 {
    guard let device, let state = WiFiDeviceClient.states[device], let manager = state.manager, let callback else { return 22 }   // Darwin's EINVAL
    let scan = Scan(device: device, manager: manager, options: Scan.Options(options),
                    callback: unsafeBitCast(callback, to: Scan.Callback.self), context: context)
    state.began(scan)
    scan.start(on: state.interface)
    return 0
}

/// void WiFiDeviceClientScanCancel(WiFiDeviceClientRef): the scans under way
/// call back with an error.
@c(_WiFiDeviceClientScanCancel)
public func WiFiDeviceClientScanCancel(_ device: UnsafeMutableRawPointer?) { WiFiDeviceClient.states[device]?.cancelScans() }

/// int WiFiDeviceClientAssociateAsync(WiFiDeviceClientRef, WiFiNetworkRef,
/// callback, void *context): refused with Darwin's ENOTSUP, so the callback is
/// not called.
@c(_WiFiDeviceClientAssociateAsync)
public func WiFiDeviceClientAssociateAsync(_ device: UnsafeMutableRawPointer?, _ network: UnsafeMutableRawPointer?, _ callback: UnsafeRawPointer?,
                                           _ context: UnsafeMutableRawPointer?) -> Int32 { 45 }

/// void WiFiDeviceClientAssociateCancel(WiFiDeviceClientRef).
@c(_WiFiDeviceClientAssociateCancel)
public func WiFiDeviceClientAssociateCancel(_ device: UnsafeMutableRawPointer?) {}

/// int WiFiDeviceClientDisassociate(WiFiDeviceClientRef): refused too.
@c(_WiFiDeviceClientDisassociate)
public func WiFiDeviceClientDisassociate(_ device: UnsafeMutableRawPointer?) -> Int32 { 45 }
