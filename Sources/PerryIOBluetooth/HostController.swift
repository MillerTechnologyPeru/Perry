import DBus
import PerryObjCInterop

// IOBluetoothHostController: BlueZ's first adapter, as the Mac's one
// controller. A machine without one, or without BlueZ, has no default
// controller, as a Mac without Bluetooth has none. Its power state is the
// adapter's Powered, which the preference functions read and set.

/// BluetoothHCIPowerState: kBluetoothHCIPowerStateOFF and ON.
private let powerOff: Int32 = 0, powerOn: Int32 = 1

@ObjCClass("IOBluetoothObject")
open class IOBluetoothObject: NSObject {
    @ObjCMethod("init")
    public required override init() { super.init() }
}

@ObjCClass("IOBluetoothHostController")
open class IOBluetoothHostController: IOBluetoothObject {
    nonisolated(unsafe) private static var shared: [String: IOBluetoothHostController] = [:]
    private static let lock = Lock()

    var path = ""
    var delegate: NSObject?

    @ObjCMethod("init")
    public required init() { super.init() }

    /// The adapter's properties now; nil when it is gone.
    private var properties: [String: DBusValue]? {
        let path = self.path
        return Blocking.wait { await Bus.shared.adapter() }.flatMap { $0.path == path ? $0.properties : nil }
    }

    /// The controller of BlueZ's first adapter; nil without one.
    @ObjCClassMethod("defaultController")
    static func defaultController(_ cls: ObjCClass) -> IOBluetoothHostController? {
        guard let adapter = Blocking.wait({ await Bus.shared.adapter() }) else { return nil }
        return lock.withLock {
            if let controller = shared[adapter.path] { return controller }
            let controller = IOBluetoothHostController()
            controller.path = adapter.path
            shared[adapter.path] = controller
            return controller
        }
    }

    @ObjCMethod("powerState") func powerState() -> Int32 { properties?["Powered"]?.boolValue == true ? powerOn : powerOff }

    @ObjCMethod("addressAsString")
    func addressAsString() -> String? {
        properties?["Address"]?.stringValue.flatMap(Address.bytes).map(Address.iobluetooth)
    }

    /// (BluetoothDeviceAddress *): the six bytes.
    @ObjCMethod("getAddress:")
    func getAddress(_ address: UnsafeMutablePointer<UInt8>?) -> Int32 {
        guard let address else { return IOReturn.badArgument }
        guard let bytes = properties?["Address"]?.stringValue.flatMap(Address.bytes) else { return IOReturn.noDevice }
        for (index, byte) in bytes.enumerated() { address[index] = byte }
        return IOReturn.success
    }

    @ObjCMethod("nameAsString")
    func nameAsString() -> String? { properties.flatMap { $0["Alias"]?.stringValue ?? $0["Name"]?.stringValue } }

    @ObjCMethod("classOfDevice") func classOfDevice() -> UInt32 { UInt32(properties?["Class"]?.intValue ?? 0) }

    @ObjCMethod("delegate") func controllerDelegate() -> NSObject? { delegate }
    @ObjCMethod("setDelegate:") func setDelegate(_ value: NSObject?) { delegate = value }
}

/// The default controller's power, 1 on and 0 off (or without one).
@c(_IOBluetoothPreferenceGetControllerPowerState)
public func IOBluetoothPreferenceGetControllerPowerState() -> Int32 {
    Blocking.wait { await Bus.shared.adapter() }?.properties["Powered"]?.boolValue == true ? powerOn : powerOff
}

/// Powers the default controller on (nonzero) or off, as BlueZ's Powered.
@c(_IOBluetoothPreferenceSetControllerPowerState)
public func IOBluetoothPreferenceSetControllerPowerState(_ state: Int32) {
    let on = state != 0
    Blocking.wait {
        guard let adapter = await Bus.shared.adapter(), let client = await Bus.shared.adapterClient(adapter.path) else { return }
        bluetoothTrace("power \(on ? "on" : "off") \(adapter.path)")
        try? await client.setPowered(on)
    }
}

/// Whether there is a controller whose preferences can be changed.
@c(_IOBluetoothPreferencesAvailable)
public func IOBluetoothPreferencesAvailable() -> Bool { Blocking.wait { await Bus.shared.adapter() } != nil }

/// Delegate messages, sent only when the delegate answers them.
enum Delegates {
    static func responds(_ delegate: NSObject, _ selector: String) -> Bool {
        typealias Responds = @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer, UnsafeRawPointer) -> Bool
        return unsafeBitCast(ObjCRuntime.msgSend, to: Responds.self)(delegate.objcObject, ObjCRuntime.selector("respondsToSelector:"),
                                                                       ObjCRuntime.selector(selector))
    }

    static func send(_ delegate: NSObject?, _ selector: String, _ first: NSObject) {
        guard let delegate, responds(delegate, selector) else { return }
        typealias Send = @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer, UnsafeMutableRawPointer?) -> Void
        unsafeBitCast(ObjCRuntime.msgSend, to: Send.self)(delegate.objcObject, ObjCRuntime.selector(selector), first.objcObject)
    }

    static func send(_ delegate: NSObject?, _ selector: String, _ first: NSObject, _ second: NSObject) {
        guard let delegate, responds(delegate, selector) else { return }
        typealias Send = @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void
        unsafeBitCast(ObjCRuntime.msgSend, to: Send.self)(delegate.objcObject, ObjCRuntime.selector(selector), first.objcObject, second.objcObject)
    }

    /// (object, IOReturn, BOOL), as an inquiry's completion is sent.
    static func send(_ delegate: NSObject?, _ selector: String, _ first: NSObject, status: Int32, flag: Bool) {
        guard let delegate, responds(delegate, selector) else { return }
        typealias Send = @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer, UnsafeMutableRawPointer?, Int32, Bool) -> Void
        unsafeBitCast(ObjCRuntime.msgSend, to: Send.self)(delegate.objcObject, ObjCRuntime.selector(selector), first.objcObject, status, flag)
    }

    /// (object, IOReturn), as a connection's or a query's completion is sent.
    static func send(_ delegate: NSObject?, _ selector: String, _ first: NSObject, status: Int32) {
        guard let delegate, responds(delegate, selector) else { return }
        typealias Send = @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer, UnsafeMutableRawPointer?, Int32) -> Void
        unsafeBitCast(ObjCRuntime.msgSend, to: Send.self)(delegate.objcObject, ObjCRuntime.selector(selector), first.objcObject, status)
    }
}
