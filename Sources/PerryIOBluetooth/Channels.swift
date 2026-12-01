import PerryObjCInterop

// L2CAP and RFCOMM channels: their classes, and a device's calls to open
// them, which fail (kIOReturnUnsupported) and give no channel. BlueZ keeps
// classic channels in the kernel's Bluetooth sockets, which this provider
// doesn't open, so no channel is ever made, and none is announced to the
// channel-open notifications asked for. A device's calls to open one are in
// Device.swift.

@ObjCClass("IOBluetoothL2CAPChannel")
open class IOBluetoothL2CAPChannel: IOBluetoothObject {
    @ObjCMethod("init")
    public required init() { super.init() }

    @ObjCClassMethod("registerForChannelOpenNotifications:selector:")
    static func register(_ cls: ObjCClass, object: NSObject?, selector: ObjCSelector?) -> NSObject? { nil }

    @ObjCClassMethod("registerForChannelOpenNotifications:selector:withPSM:direction:")
    static func register(_ cls: ObjCClass, object: NSObject?, selector: ObjCSelector?, psm: UInt16, direction: UInt32) -> NSObject? { nil }

    @ObjCMethod("getDevice") func device() -> NSObject? { nil }
    @ObjCMethod("getPSM") func psm() -> UInt16 { 0 }
    @ObjCMethod("getOutgoingMTU") func outgoingMTU() -> UInt16 { 0 }
    @ObjCMethod("getIncomingMTU") func incomingMTU() -> UInt16 { 0 }
    @ObjCMethod("isIncoming") func isIncoming() -> Bool { false }
    @ObjCMethod("setDelegate:") func setDelegate(_ value: NSObject?) -> Int32 { IOReturn.unsupported }
    @ObjCMethod("writeSync:length:") func writeSync(_ data: UnsafeRawPointer?, length: UInt16) -> Int32 { IOReturn.unsupported }
    @ObjCMethod("closeChannel") func closeChannel() -> Int32 { IOReturn.unsupported }
}

@ObjCClass("IOBluetoothRFCOMMChannel")
open class IOBluetoothRFCOMMChannel: IOBluetoothObject {
    @ObjCMethod("init")
    public required init() { super.init() }

    @ObjCClassMethod("registerForChannelOpenNotifications:selector:")
    static func register(_ cls: ObjCClass, object: NSObject?, selector: ObjCSelector?) -> NSObject? { nil }

    @ObjCClassMethod("registerForChannelOpenNotifications:selector:withChannelID:direction:")
    static func register(_ cls: ObjCClass, object: NSObject?, selector: ObjCSelector?, channelID: UInt8, direction: UInt32) -> NSObject? { nil }

    @ObjCMethod("getDevice") func device() -> NSObject? { nil }
    @ObjCMethod("getChannelID") func channelID() -> UInt8 { 0 }
    @ObjCMethod("getMTU") func mtu() -> UInt16 { 0 }
    @ObjCMethod("isOpen") func isOpen() -> Bool { false }
    @ObjCMethod("isIncoming") func isIncoming() -> Bool { false }
    @ObjCMethod("setDelegate:") func setDelegate(_ value: NSObject?) -> Int32 { IOReturn.unsupported }
    @ObjCMethod("writeSync:length:") func writeSync(_ data: UnsafeRawPointer?, length: UInt16) -> Int32 { IOReturn.unsupported }
    @ObjCMethod("closeChannel") func closeChannel() -> Int32 { IOReturn.unsupported }
}
