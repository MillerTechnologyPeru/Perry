import Glibc

// What iTunes asks of a device before a long job such as a sync: a power
// assertion that keeps it awake, the Wi-Fi wake flags, and a wake-up token.
// The assertion is only held here, as an object the program releases; it does
// not reach the device's assertion service, so a device may still sleep on its
// own. The device is not woken over Wi-Fi, so no token is made.

/// int AMDevicePowerAssertionCreate(AMDeviceRef, CFStringRef type, CFStringRef name,
/// double timeout, CFStringRef details, AMDevicePowerAssertionRef *out).
@c(_AMDevicePowerAssertionCreate)
public func AMDevicePowerAssertionCreate(_ device: CFRef?, _ type: CFRef?, _ name: CFRef?, _ timeout: Double, _ details: CFRef?, _ out: UnsafeMutablePointer<CFRef?>?) -> Int32 {
    guard device != nil, type != nil, name != nil, let out else { return AMDError.invalidArgument }
    mobileTrace("AMDevicePowerAssertionCreate \(CF.text(of: name) ?? "") timeout \(timeout)")
    guard let held = CF.data(Devices.tag(.device, Devices.newID())) else { return AMDError.undefined }
    out.pointee = held
    return 0
}

/// int AMDeviceGetWirelessBuddyFlags(AMDeviceRef, uint32_t *flags): none are set.
@c(_AMDeviceGetWirelessBuddyFlags)
public func AMDeviceGetWirelessBuddyFlags(_ device: CFRef?, _ flags: UnsafeMutablePointer<UInt32>?) -> Int32 {
    guard device != nil, let flags else { return AMDError.invalidArgument }
    mobileTrace("AMDeviceGetWirelessBuddyFlags -> 0")
    flags.pointee = 0
    return 0
}

/// int AMDeviceCreateWakeupToken(AMDeviceRef, CFDictionaryRef options, CFDataRef *token).
@c(_AMDeviceCreateWakeupToken)
public func AMDeviceCreateWakeupToken(_ device: CFRef?, _ options: CFRef?, _ token: UnsafeMutablePointer<CFRef?>?) -> Int32 {
    mobileTrace("AMDeviceCreateWakeupToken -> not supported")
    token?.pointee = nil
    return AMDError.undefined
}
