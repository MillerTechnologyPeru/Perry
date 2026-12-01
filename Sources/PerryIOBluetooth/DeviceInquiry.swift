import DBus
import PerryObjCInterop

// IOBluetoothDeviceInquiry: BlueZ's discovery on the default controller,
// for the inquiry's length (10 seconds unless set). The delegate hears it
// start, each device it finds once (a device BlueZ has seen since the
// inquiry began, with a signal strength, of the classes searched for), and
// it complete, or be stopped (aborted), on the main queue. Without a
// controller an inquiry doesn't start (kIOReturnNoDevice); with one that is
// off, neither (kIOReturnNotReady).

/// kBluetoothServiceClassMajorAny, kBluetoothDeviceClassMajorAny and MinorAny: '****'.
private let any: UInt32 = 0x2A2A_2A2A

@ObjCClass("IOBluetoothDeviceInquiry")
open class IOBluetoothDeviceInquiry: NSObject {
    var delegate: NSObject?
    var length: UInt8 = 10
    var updatesNames = true
    var found: [IOBluetoothDevice] = []
    var running = false
    var generation = 0
    var criteria: (service: UInt32, major: UInt32, minor: UInt32) = (any, any, any)
    private let lock = Lock()

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCClassMethod("inquiryWithDelegate:")
    static func inquiry(_ cls: ObjCClass, delegate: NSObject?) -> IOBluetoothDeviceInquiry {
        let inquiry = IOBluetoothDeviceInquiry()
        inquiry.delegate = delegate
        return inquiry
    }

    @ObjCMethod("initWithDelegate:")
    func initialize(delegate: NSObject?) -> Self {
        self.delegate = delegate
        return self
    }

    @ObjCMethod("delegate") func inquiryDelegate() -> NSObject? { delegate }
    @ObjCMethod("setDelegate:") func setDelegate(_ value: NSObject?) { delegate = value }

    @ObjCMethod("inquiryLength") func inquiryLength() -> UInt8 { length }
    @ObjCMethod("setInquiryLength:")
    func setInquiryLength(_ seconds: UInt8) -> UInt8 {
        length = seconds
        return length
    }

    @ObjCMethod("updateNewDeviceNames") func updateNewDeviceNames() -> Bool { updatesNames }
    @ObjCMethod("setUpdateNewDeviceNames:") func setUpdateNewDeviceNames(_ value: Bool) { updatesNames = value }

    @ObjCMethod("setSearchCriteria:majorDeviceClass:minorDeviceClass:")
    func setSearchCriteria(_ service: UInt32, majorDeviceClass major: UInt32, minorDeviceClass minor: UInt32) {
        criteria = (service, major, minor)
    }

    /// Classic inquiries only (kIOBluetoothDeviceSearchClassic); the type is kept.
    @ObjCMethod("setSearchType:") func setSearchType(_ type: UInt32) {}

    @ObjCMethod("foundDevices") func foundDevices() -> NSObject { NSMutableArray.of(lock.withLock { found }) }
    @ObjCMethod("clearFoundDevices") func clearFoundDevices() { lock.withLock { found = [] } }

    /// Whether a device of this class of device is searched for.
    private func wanted(_ classOfDevice: UInt32) -> Bool {
        (criteria.service == any || classOfDevice >> 13 & criteria.service != 0)
            && (criteria.major == any || (classOfDevice >> 8) & 0x1F == criteria.major)
            && (criteria.minor == any || (classOfDevice >> 2) & 0x3F == criteria.minor)
    }

    @ObjCMethod("start")
    func start() -> Int32 {
        if lock.withLock({ running }) { return IOReturn.success }
        guard let adapter = Blocking.wait({ await Bus.shared.adapter() }) else { return IOReturn.noDevice }
        guard adapter.properties["Powered"]?.boolValue == true else { return IOReturn.notReady }
        let path = adapter.path
        let started = Blocking.wait { () -> Bool in
            guard let client = await Bus.shared.adapterClient(path) else { return false }
            bluetoothTrace("discovery \(path)")
            do {
                try await client.startDiscovery()
                return true
            } catch {
                return false
            }
        }
        guard started else { return IOReturn.error }
        let generation = lock.withLock { () -> Int in
            running = true
            self.generation += 1
            return self.generation
        }
        Dispatch.onMain { Delegates.send(self.delegate, "deviceInquiryStarted:", self) }
        let owner = Unchecked(self), seconds = Int(length == 0 ? 10 : length)
        Task.detached {
            for _ in 0..<seconds {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard owner.value.current(generation) else { return }
                let devices = await Bus.shared.devices()
                Dispatch.onMain { owner.value.report(devices.map { (Unchecked($0.properties)) }, generation) }
            }
            if let client = await Bus.shared.adapterClient(path) { try? await client.stopDiscovery() }
            Dispatch.onMain { owner.value.finish(generation, aborted: false) }
        }
        return IOReturn.success
    }

    @ObjCMethod("stop")
    func stop() -> Int32 {
        guard let generation = lock.withLock({ running ? self.generation : nil }) else { return IOReturn.success }
        Blocking.wait {
            guard let adapter = await Bus.shared.adapter(), let client = await Bus.shared.adapterClient(adapter.path) else { return }
            try? await client.stopDiscovery()
        }
        finish(generation, aborted: true)
        return IOReturn.success
    }

    func current(_ generation: Int) -> Bool { lock.withLock { running && self.generation == generation } }

    /// Tells the delegate of each device seen in this inquiry, once.
    func report(_ devices: [Unchecked<[String: DBusValue]>], _ generation: Int) {
        guard current(generation) else { return }
        for entry in devices {
            let properties = entry.value
            guard properties["RSSI"] != nil, let address = properties["Address"]?.stringValue.flatMap(Address.bytes),
                  wanted(UInt32(properties["Class"]?.intValue ?? 0)) else { continue }
            let device = IOBluetoothDevice.device(address)
            let isNew = lock.withLock { () -> Bool in
                guard !found.contains(where: { $0 === device }) else { return false }
                found.append(device)
                return true
            }
            if isNew { Delegates.send(delegate, "deviceInquiryDeviceFound:device:", self, device) }
        }
    }

    func finish(_ generation: Int, aborted: Bool) {
        let finished = lock.withLock { () -> Bool in
            guard running, self.generation == generation else { return false }
            running = false
            return true
        }
        if finished { Delegates.send(delegate, "deviceInquiryComplete:error:aborted:", self, status: IOReturn.success, flag: aborted) }
    }
}
