import Glibc
import PerryObjCInterop

// What IOKit's user clients and raw HID reports ask of drivers Linux has no
// counterpart for. A program that opens a service's user client, or reads
// and writes a HID device's reports, is told what the machine can't do, so
// it takes its fallback; nothing here pretends to have worked.
//
// HID devices a manager finds are gamepads and the keyboard (Gamepads.swift,
// Keyboard.swift), not hidraw nodes, so they have no reports to read or
// write and no service to open.

extension IOReturn {
    /// kIOReturnNotOpen.
    static let notOpen = Int32(bitPattern: 0xe000_02cd)
}

/// Opening the legacy event status driver requires an IOHIDSystem user
/// client. Return MACH_PORT_NULL so callers can keep the host's mouse
/// acceleration unchanged. There is no connection to release on close.
@c(_NXOpenEventStatus)
public func NXOpenEventStatus() -> UInt32 { 0 }

@c(_NXCloseEventStatus)
public func NXCloseEventStatus(_ handle: UInt32) {}

/// User-space IOByteCount is 32 bits on Intel Macs.
@c(_IOHIDGetParameter)
public func IOHIDGetParameter(_ handle: UInt32, _ key: UnsafeRawPointer?, _ maxSize: UInt32,
                              _ bytes: UnsafeMutableRawPointer?, _ actualSize: UnsafeMutablePointer<UInt32>?) -> Int32 {
    actualSize?.pointee = 0
    return IOReturn.notOpen
}

@c(_IOHIDSetParameter)
public func IOHIDSetParameter(_ handle: UInt32, _ key: UnsafeRawPointer?, _ bytes: UnsafeRawPointer?,
                              _ size: UInt32) -> Int32 { IOReturn.notOpen }

/// kern_return_t IOServiceOpen(io_service_t, task_port_t, uint32_t type,
/// io_connect_t *): no service has a user client.
@c(_IOServiceOpen)
public func IOServiceOpen(_ service: UInt32, _ task: UInt32, _ type: UInt32, _ connect: UnsafeMutablePointer<UInt32>?) -> Int32 {
    connect?.pointee = 0
    return IOReturn.unsupported
}

/// kern_return_t IOServiceAuthorize(io_service_t, uint32_t options): asks
/// the user to let this process open the service's user client, which no
/// service has here.
@c(_IOServiceAuthorize)
public func IOServiceAuthorize(_ service: UInt32, _ options: UInt32) -> Int32 { IOReturn.unsupported }

/// No connection is ever open, so no call can be made on one.
@c(_IOConnectCallMethod)
public func IOConnectCallMethod(_ connection: UInt32, _ selector: UInt32,
                                _ input: UnsafePointer<UInt64>?, _ inputCount: UInt32,
                                _ inputStruct: UnsafeRawPointer?, _ inputStructCount: Int,
                                _ output: UnsafeMutablePointer<UInt64>?, _ outputCount: UnsafeMutablePointer<UInt32>?,
                                _ outputStruct: UnsafeMutableRawPointer?, _ outputStructCount: UnsafeMutablePointer<Int>?) -> Int32 {
    outputCount?.pointee = 0
    outputStructCount?.pointee = 0
    return IOReturn.notOpen
}

@c(_IOConnectCallStructMethod)
public func IOConnectCallStructMethod(_ connection: UInt32, _ selector: UInt32,
                                      _ inputStruct: UnsafeRawPointer?, _ inputStructCount: Int,
                                      _ outputStruct: UnsafeMutableRawPointer?, _ outputStructCount: UnsafeMutablePointer<Int>?) -> Int32 {
    outputStructCount?.pointee = 0
    return IOReturn.notOpen
}

/// IOHIDDeviceRef IOHIDDeviceCreate(CFAllocatorRef, io_service_t): devices
/// come from a manager; a service has none to make one from.
@c(_IOHIDDeviceCreate)
public func IOHIDDeviceCreate(_ allocator: UnsafeRawPointer?, _ service: UInt32) -> UnsafeMutableRawPointer? { nil }

/// io_service_t IOHIDDeviceGetService(IOHIDDeviceRef): none, MACH_PORT_NULL.
@c(_IOHIDDeviceGetService)
public func IOHIDDeviceGetService(_ device: UnsafeRawPointer?) -> UInt32 { 0 }

/// IOReturn IOHIDDeviceGetReport(device, IOHIDReportType, CFIndex reportID,
/// uint8_t *, CFIndex *length): no report is read.
@c(_IOHIDDeviceGetReport)
public func IOHIDDeviceGetReport(_ device: UnsafeRawPointer?, _ type: UInt32, _ reportID: Int,
                                 _ report: UnsafeMutablePointer<UInt8>?, _ length: UnsafeMutablePointer<Int>?) -> Int32 {
    length?.pointee = 0
    return IOReturn.unsupported
}

@c(_IOHIDDeviceSetReport)
public func IOHIDDeviceSetReport(_ device: UnsafeRawPointer?, _ type: UInt32, _ reportID: Int,
                                 _ report: UnsafePointer<UInt8>?, _ length: Int) -> Int32 {
    IOReturn.unsupported
}

/// Input reports are never delivered: the devices are gamepads and a
/// keyboard, whose input arrives as values.
@c(_IOHIDDeviceRegisterInputReportCallback)
public func IOHIDDeviceRegisterInputReportCallback(_ device: UnsafeRawPointer?, _ report: UnsafeMutablePointer<UInt8>?, _ length: Int,
                                                   _ callback: UnsafeRawPointer?, _ context: UnsafeMutableRawPointer?) {}

/// Elements have no report: ID 0.
@c(_IOHIDElementGetReportID) public func IOHIDElementGetReportID(_ element: UnsafeRawPointer?) -> UInt32 { 0 }

/// CFTypeID IOHIDManagerGetTypeID().
@c(_IOHIDManagerGetTypeID) public func IOHIDManagerGetTypeID() -> UInt { 0x10D4 }

/// IOReturn IOPMCopyCPUPowerStatus(CFDictionaryRef *): a machine with no
/// power-limited CPU has no status, which is kIOReturnNotFound.
@c(_IOPMCopyCPUPowerStatus)
public func IOPMCopyCPUPowerStatus(_ status: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    status?.pointee = nil
    return IOReturn.notFound
}
