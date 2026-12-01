import DBus
import PerryObjCInterop

// IOBluetoothDevice: a remote device by its address, one object per
// address, which BlueZ's device of that address under the adapter
// describes: its name, class of device, pairing, connection and signal
// strength; connecting and disconnecting are BlueZ's. A device BlueZ
// doesn't know has only its address, as an unseen device on macOS. Its
// services are a service record for each service class UUID BlueZ lists;
// BlueZ gives no SDP attributes beyond them, so a record's RFCOMM channel
// and L2CAP PSM are not found. Channels aren't opened (Channels.swift).

@ObjCClass("IOBluetoothDevice")
open class IOBluetoothDevice: IOBluetoothObject {
    nonisolated(unsafe) private static var known: [String: IOBluetoothDevice] = [:]
    private static let lock = Lock()

    var address: [UInt8] = []
    /// The address's bytes at an address that lasts, for -getAddress.
    private var stableAddress: UnsafeMutablePointer<UInt8>?

    @ObjCMethod("init")
    public required init() { super.init() }

    deinit { stableAddress?.deallocate() }

    /// The device of the address, made once.
    static func device(_ address: [UInt8]) -> IOBluetoothDevice {
        lock.withLock {
            let key = Address.iobluetooth(address)
            if let device = known[key] { return device }
            let device = IOBluetoothDevice()
            device.address = address
            known[key] = device
            return device
        }
    }

    /// BlueZ's device of the address now: its path and properties.
    private var bluez: (path: String, properties: [String: DBusValue])? {
        let address = Address.bluez(self.address)
        return Blocking.wait { await Bus.shared.device(address: address) }
    }

    private var properties: [String: DBusValue] { bluez?.properties ?? [:] }

    // MARK: Finding devices

    @ObjCClassMethod("pairedDevices")
    static func pairedDevices(_ cls: ObjCClass) -> NSObject {
        let devices = Blocking.wait { await Bus.shared.devices() }
        let paired = devices.compactMap { entry -> NSObject? in
            guard entry.properties["Paired"]?.boolValue == true, let address = entry.properties["Address"]?.stringValue.flatMap(Address.bytes)
            else { return nil }
            return device(address)
        }
        return NSMutableArray.of(paired)
    }

    @ObjCClassMethod("deviceWithAddressString:")
    static func device(_ cls: ObjCClass, addressString: String?) -> IOBluetoothDevice? {
        addressString.flatMap(Address.bytes).map(device)
    }

    @ObjCClassMethod("deviceWithAddress:")
    static func device(_ cls: ObjCClass, address: UnsafePointer<UInt8>?) -> IOBluetoothDevice? {
        address.map { device(Array(UnsafeBufferPointer(start: $0, count: 6))) }
    }

    @ObjCClassMethod("withAddress:")
    static func withAddress(_ cls: ObjCClass, address: UnsafePointer<UInt8>?) -> IOBluetoothDevice? { device(cls, address: address) }

    // MARK: What it is

    @ObjCMethod("addressString") func addressString() -> String { Address.iobluetooth(address) }

    /// (const BluetoothDeviceAddress *): the six bytes, for as long as the device lasts.
    @ObjCMethod("getAddress")
    func getAddress() -> UnsafePointer<UInt8>? {
        if stableAddress == nil {
            let bytes = UnsafeMutablePointer<UInt8>.allocate(capacity: 6)
            bytes.initialize(from: address, count: 6)
            stableAddress = bytes
        }
        return stableAddress.map { UnsafePointer($0) }
    }

    @ObjCMethod("name") func name() -> String? { properties["Name"]?.stringValue ?? properties["Alias"]?.stringValue }
    @ObjCMethod("nameOrAddress") func nameOrAddress() -> String { name() ?? addressString() }

    @ObjCMethod("classOfDevice") func classOfDevice() -> UInt32 { UInt32(properties["Class"]?.intValue ?? 0) }
    @ObjCMethod("serviceClassMajor") func serviceClassMajor() -> UInt32 { classOfDevice() >> 13 }
    @ObjCMethod("deviceClassMajor") func deviceClassMajor() -> UInt32 { (classOfDevice() >> 8) & 0x1F }
    @ObjCMethod("deviceClassMinor") func deviceClassMinor() -> UInt32 { (classOfDevice() >> 2) & 0x3F }

    @ObjCMethod("isPaired") func isPaired() -> Bool { properties["Paired"]?.boolValue ?? false }
    @ObjCMethod("isConnected") func isConnected() -> Bool { properties["Connected"]?.boolValue ?? false }
    @ObjCMethod("isFavorite") func isFavorite() -> Bool { properties["Trusted"]?.boolValue ?? false }

    /// The signal strength, in dBm; 127, as IOBluetooth has it, when not known.
    @ObjCMethod("RSSI") func rssi() -> Int8 { Int8(clamping: properties["RSSI"]?.intValue ?? 127) }
    @ObjCMethod("rawRSSI") func rawRSSI() -> Int8 { rssi() }

    @ObjCMethod("recentAccessDate") func recentAccessDate() -> NSObject? { nil }
    @ObjCMethod("getLastInquiryUpdate") func lastInquiryUpdate() -> NSObject? { nil }
    @ObjCMethod("getLastNameUpdate") func lastNameUpdate() -> NSObject? { nil }

    @ObjCMethod("isEqual:")
    func isEqual(_ other: NSObject?) -> Bool { other?.as(IOBluetoothDevice.self)?.address == address }
    @ObjCMethod("hash") func deviceHash() -> UInt { UInt(bitPattern: address.hashValue) }
    @ObjCMethod("description") func description() -> String { "<IOBluetoothDevice \(addressString())>" }

    // MARK: Services

    /// A service record for each service class UUID BlueZ lists.
    @ObjCMethod("services")
    func services() -> NSObject? {
        let uuids = properties["UUIDs"]?.stringArray ?? []
        guard !uuids.isEmpty else { return nil }
        return NSMutableArray.of(uuids.compactMap { IOBluetoothSDPServiceRecord.make(device: self, uuid: $0) })
    }

    @ObjCMethod("getServiceRecordForUUID:")
    func serviceRecord(for uuid: NSObject?) -> NSObject? {
        guard let wanted = uuid?.as(IOBluetoothSDPUUID.self)?.full else { return nil }
        return services()?.as(NSArray.self)?.elements.first { $0.as(IOBluetoothSDPServiceRecord.self)?.uuid == wanted }
    }

    /// BlueZ resolves services as it connects: the query is answered at once.
    @ObjCMethod("performSDPQuery:")
    func performSDPQuery(_ target: NSObject?) -> Int32 {
        Dispatch.onMain { Delegates.send(target, "sdpQueryComplete:status:", self, status: IOReturn.success) }
        return IOReturn.success
    }

    @ObjCMethod("performSDPQuery:uuids:")
    func performSDPQuery(_ target: NSObject?, uuids: NSObject?) -> Int32 { performSDPQuery(target) }

    // MARK: Connections

    /// BlueZ's Connect, waited for.
    @ObjCMethod("openConnection")
    func openConnection() -> Int32 {
        let address = Address.bluez(self.address)
        return Blocking.wait {
            guard let device = await Bus.shared.device(address: address), let client = await Bus.shared.deviceClient(device.path) else {
                return IOReturn.noDevice
            }
            bluetoothTrace("connect \(device.path)")
            do {
                try await client.connect()
                return IOReturn.success
            } catch {
                return IOReturn.error
            }
        }
    }

    /// Connects, then tells the target (connectionComplete:status:).
    @ObjCMethod("openConnection:")
    func openConnection(_ target: NSObject?) -> Int32 {
        let status = openConnection()
        Dispatch.onMain { Delegates.send(target, "connectionComplete:status:", self, status: status) }
        return IOReturn.success
    }

    @ObjCMethod("closeConnection")
    func closeConnection() -> Int32 {
        let address = Address.bluez(self.address)
        return Blocking.wait {
            guard let device = await Bus.shared.device(address: address), let client = await Bus.shared.deviceClient(device.path) else {
                return IOReturn.noDevice
            }
            bluetoothTrace("disconnect \(device.path)")
            return (try? await client.disconnect()) == nil ? IOReturn.error : IOReturn.success
        }
    }

    /// The name, which BlueZ already has from the device.
    @ObjCMethod("remoteNameRequest:")
    func remoteNameRequest(_ target: NSObject?) -> Int32 {
        let status = bluez == nil ? IOReturn.noDevice : IOReturn.success
        Dispatch.onMain { Delegates.send(target, "remoteNameRequestComplete:status:", self, status: status) }
        return IOReturn.success
    }

    // MARK: Channels (Channels.swift)

    /// (channel out, PSM, delegate): no channel.
    @ObjCMethod("openL2CAPChannelSync:withPSM:delegate:")
    func openL2CAPChannelSync(_ channel: UnsafeMutablePointer<UnsafeMutableRawPointer?>?, psm: UInt16, delegate: NSObject?) -> Int32 {
        channel?.pointee = nil
        return IOReturn.unsupported
    }

    @ObjCMethod("openL2CAPChannelAsync:withPSM:delegate:")
    func openL2CAPChannelAsync(_ channel: UnsafeMutablePointer<UnsafeMutableRawPointer?>?, psm: UInt16, delegate: NSObject?) -> Int32 {
        openL2CAPChannelSync(channel, psm: psm, delegate: delegate)
    }

    @ObjCMethod("openRFCOMMChannelSync:withChannelID:delegate:")
    func openRFCOMMChannelSync(_ channel: UnsafeMutablePointer<UnsafeMutableRawPointer?>?, channelID: UInt8, delegate: NSObject?) -> Int32 {
        channel?.pointee = nil
        return IOReturn.unsupported
    }

    @ObjCMethod("openRFCOMMChannelAsync:withChannelID:delegate:")
    func openRFCOMMChannelAsync(_ channel: UnsafeMutablePointer<UnsafeMutableRawPointer?>?, channelID: UInt8, delegate: NSObject?) -> Int32 {
        openRFCOMMChannelSync(channel, channelID: channelID, delegate: delegate)
    }
}

/// A service of a device: its service class UUID, as BlueZ lists it.
@ObjCClass("IOBluetoothSDPServiceRecord")
open class IOBluetoothSDPServiceRecord: NSObject {
    var device: IOBluetoothDevice?
    /// The 128-bit UUID's bytes.
    var uuid: [UInt8] = []

    @ObjCMethod("init")
    public required override init() { super.init() }

    static func make(device: IOBluetoothDevice, uuid text: String) -> IOBluetoothSDPServiceRecord? {
        let hex = text.filter { $0 != "-" }
        guard hex.count == 32 else { return nil }
        var bytes: [UInt8] = []
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            guard let byte = UInt8(hex[index..<next], radix: 16) else { return nil }
            bytes.append(byte)
            index = next
        }
        let record = IOBluetoothSDPServiceRecord()
        (record.device, record.uuid) = (device, bytes)
        return record
    }

    @ObjCMethod("device") func recordDevice() -> IOBluetoothDevice? { device }
    @ObjCMethod("getServiceName") func serviceName() -> String? { nil }

    /// BlueZ doesn't give the record's protocol descriptors.
    @ObjCMethod("getRFCOMMChannelID:")
    func getRFCOMMChannelID(_ channel: UnsafeMutablePointer<UInt8>?) -> Int32 { IOReturn.notFound }
    @ObjCMethod("getL2CAPPSM:")
    func getL2CAPPSM(_ psm: UnsafeMutablePointer<UInt16>?) -> Int32 { IOReturn.notFound }
    @ObjCMethod("getServiceRecordHandle:")
    func getServiceRecordHandle(_ handle: UnsafeMutablePointer<UInt32>?) -> Int32 { IOReturn.notFound }
    @ObjCMethod("getAttributeDataElement:") func attribute(_ identifier: UInt16) -> NSObject? { nil }

    @ObjCMethod("matchesUUID16:")
    func matches(uuid16: UInt16) -> Bool { uuid == SDPUUIDs.full([UInt8(uuid16 >> 8), UInt8(uuid16 & 0xFF)]) }

    /// Whether the record has every UUID of the array: it has its one.
    @ObjCMethod("matchesUUIDArray:")
    func matches(uuidArray: NSObject?) -> Bool {
        let uuids = uuidArray?.as(NSArray.self)?.elements.compactMap { $0.as(IOBluetoothSDPUUID.self)?.full } ?? []
        return !uuids.isEmpty && uuids.allSatisfy { $0 == uuid }
    }

    /// Whether the record has any of the array's UUIDs.
    @ObjCMethod("hasServiceFromArray:")
    func hasService(from array: NSObject?) -> Bool {
        (array?.as(NSArray.self)?.elements ?? []).contains { $0.as(IOBluetoothSDPUUID.self)?.full == uuid }
    }
}
