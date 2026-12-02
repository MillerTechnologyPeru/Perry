import PerryObjCInterop

// ForceFeedback's functions, for HID devices none of which has force
// feedback: a Mac's answers for a device whose driver has no force-feedback
// plug-in. The gamepads here (Gamepads.swift) are not services, so a program
// that asks of a service one has, or of a device or effect it never made,
// is told each is no force-feedback device, and takes its fallback.
//
// The results are HRESULTs, which CFPlugIn gives as 0x8000_0000 and a code:
// E_INVALIDARG for a service that is none, a null or unknown reference or
// asking of a device that has no force feedback, E_NOINTERFACE for creating a
// device from a service with no plug-in to load. Checked on macOS with HID
// devices that have none.

/// An HRESULT as the Int32 a C function returns it in.
private func result(_ code: UInt32) -> Int32 { Int32(bitPattern: code) }

/// E_INVALIDARG.
private let invalidArgument = result(0x8000_0003)
/// E_NOINTERFACE.
private let noInterface = result(0x8000_0004)

/// HRESULT FFIsForceFeedback(io_service_t): no service is.
@c(_FFIsForceFeedback)
public func FFIsForceFeedback(_ service: UInt32) -> Int32 { invalidArgument }

/// HRESULT FFCreateDevice(io_service_t, FFDeviceObjectReference *): no service
/// has a plug-in to make a device with; the reference is left as it was.
@c(_FFCreateDevice)
public func FFCreateDevice(_ service: UInt32, _ device: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard service != 0, device != nil else { return invalidArgument }
    return noInterface
}

/// No device or effect is ever made, so a reference is always one that isn't.
@c(_FFReleaseDevice) public func FFReleaseDevice(_ device: UnsafeMutableRawPointer?) -> Int32 { invalidArgument }

@c(_FFDeviceCreateEffect)
public func FFDeviceCreateEffect(_ device: UnsafeMutableRawPointer?, _ type: UnsafeRawPointer?, _ definition: UnsafeMutableRawPointer?,
                                 _ effect: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 { invalidArgument }

@c(_FFDeviceReleaseEffect)
public func FFDeviceReleaseEffect(_ device: UnsafeMutableRawPointer?, _ effect: UnsafeMutableRawPointer?) -> Int32 { invalidArgument }

@c(_FFDeviceEscape) public func FFDeviceEscape(_ device: UnsafeMutableRawPointer?, _ escape: UnsafeMutableRawPointer?) -> Int32 { invalidArgument }

@c(_FFDeviceGetForceFeedbackState)
public func FFDeviceGetForceFeedbackState(_ device: UnsafeMutableRawPointer?, _ state: UnsafeMutableRawPointer?) -> Int32 { invalidArgument }

@c(_FFDeviceSendForceFeedbackCommand)
public func FFDeviceSendForceFeedbackCommand(_ device: UnsafeMutableRawPointer?, _ command: UInt32) -> Int32 { invalidArgument }

@c(_FFDeviceSetForceFeedbackProperty)
public func FFDeviceSetForceFeedbackProperty(_ device: UnsafeMutableRawPointer?, _ property: UInt32, _ value: UnsafeMutableRawPointer?) -> Int32 {
    invalidArgument
}

@c(_FFDeviceGetForceFeedbackProperty)
public func FFDeviceGetForceFeedbackProperty(_ device: UnsafeMutableRawPointer?, _ property: UInt32, _ value: UnsafeMutableRawPointer?,
                                             _ size: Int) -> Int32 { invalidArgument }

@c(_FFDeviceSetCooperativeLevel)
public func FFDeviceSetCooperativeLevel(_ device: UnsafeMutableRawPointer?, _ task: UnsafeMutableRawPointer?, _ flags: UInt32) -> Int32 {
    invalidArgument
}

@c(_FFDeviceGetForceFeedbackCapabilities)
public func FFDeviceGetForceFeedbackCapabilities(_ device: UnsafeMutableRawPointer?, _ capabilities: UnsafeMutableRawPointer?) -> Int32 {
    invalidArgument
}

@c(_FFEffectDownload) public func FFEffectDownload(_ effect: UnsafeMutableRawPointer?) -> Int32 { invalidArgument }

@c(_FFEffectEscape) public func FFEffectEscape(_ effect: UnsafeMutableRawPointer?, _ escape: UnsafeMutableRawPointer?) -> Int32 { invalidArgument }

@c(_FFEffectGetEffectStatus)
public func FFEffectGetEffectStatus(_ effect: UnsafeMutableRawPointer?, _ flags: UnsafeMutablePointer<UInt32>?) -> Int32 { invalidArgument }

@c(_FFEffectGetParameters)
public func FFEffectGetParameters(_ effect: UnsafeMutableRawPointer?, _ parameters: UnsafeMutableRawPointer?, _ flags: UInt32) -> Int32 { invalidArgument }

@c(_FFEffectSetParameters)
public func FFEffectSetParameters(_ effect: UnsafeMutableRawPointer?, _ parameters: UnsafeMutableRawPointer?, _ flags: UInt32) -> Int32 { invalidArgument }

@c(_FFEffectStart) public func FFEffectStart(_ effect: UnsafeMutableRawPointer?, _ iterations: UInt32, _ flags: UInt32) -> Int32 { invalidArgument }

@c(_FFEffectStop) public func FFEffectStop(_ effect: UnsafeMutableRawPointer?) -> Int32 { invalidArgument }

@c(_FFEffectUnload) public func FFEffectUnload(_ effect: UnsafeMutableRawPointer?) -> Int32 { invalidArgument }
