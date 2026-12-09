import CPerryCarbon
import Synchronization

// The low-memory globals QuickDraw keeps, as variables of the program's own
// with the values a Mac starts with. The main device and the current one are
// the Device Manager's.

private let values = Mutex<[String: UInt]>([:])

private func get(_ name: String, _ initial: UInt) -> UInt { values.withLock { $0[name] ?? initial } }
private func set(_ name: String, _ value: UInt) { values.withLock { $0[name] = value } }

@c(_LMGetScrVRes)
public func LMGetScrVRes() -> Int16 { Int16(truncatingIfNeeded: Int(get("ScrVRes", UInt(bitPattern: Int(72))))) }

@c(_LMSetScrVRes)
public func LMSetScrVRes(_ value: Int16) { set("ScrVRes", UInt(bitPattern: Int(value))) }

@c(_LMGetScrHRes)
public func LMGetScrHRes() -> Int16 { Int16(truncatingIfNeeded: Int(get("ScrHRes", UInt(bitPattern: Int(72))))) }

@c(_LMSetScrHRes)
public func LMSetScrHRes(_ value: Int16) { set("ScrHRes", UInt(bitPattern: Int(value))) }

@c(_LMGetQDColors)
public func LMGetQDColors() -> UnsafeMutableRawPointer? { UnsafeMutableRawPointer(bitPattern: get("QDColors", 0)) }

@c(_LMSetQDColors)
public func LMSetQDColors(_ value: UnsafeMutableRawPointer?) { set("QDColors", UInt(bitPattern: value)) }

@c(_LMGetWidthListHand)
public func LMGetWidthListHand() -> UnsafeMutableRawPointer? { UnsafeMutableRawPointer(bitPattern: get("WidthListHand", 0)) }

@c(_LMSetWidthListHand)
public func LMSetWidthListHand(_ value: UnsafeMutableRawPointer?) { set("WidthListHand", UInt(bitPattern: value)) }

@c(_LMGetHiliteMode)
public func LMGetHiliteMode() -> UInt8 { UInt8(truncatingIfNeeded: Int(get("HiliteMode", UInt(bitPattern: Int(0xFF))))) }

@c(_LMSetHiliteMode)
public func LMSetHiliteMode(_ value: UInt8) { set("HiliteMode", UInt(bitPattern: Int(value))) }

@c(_LMGetWidthPtr)
public func LMGetWidthPtr() -> UnsafeMutableRawPointer? { UnsafeMutableRawPointer(bitPattern: get("WidthPtr", 0)) }

@c(_LMSetWidthPtr)
public func LMSetWidthPtr(_ value: UnsafeMutableRawPointer?) { set("WidthPtr", UInt(bitPattern: value)) }

@c(_LMGetWidthTabHandle)
public func LMGetWidthTabHandle() -> UnsafeMutableRawPointer? { UnsafeMutableRawPointer(bitPattern: get("WidthTabHandle", 0)) }

@c(_LMSetWidthTabHandle)
public func LMSetWidthTabHandle(_ value: UnsafeMutableRawPointer?) { set("WidthTabHandle", UInt(bitPattern: value)) }

@c(_LMGetLastSPExtra)
public func LMGetLastSPExtra() -> Int32 { Int32(truncatingIfNeeded: Int(get("LastSPExtra", UInt(bitPattern: Int(-1))))) }

@c(_LMSetLastSPExtra)
public func LMSetLastSPExtra(_ value: Int32) { set("LastSPExtra", UInt(bitPattern: Int(value))) }

@c(_LMGetLastFOND)
public func LMGetLastFOND() -> UnsafeMutableRawPointer? { UnsafeMutableRawPointer(bitPattern: get("LastFOND", 0)) }

@c(_LMSetLastFOND)
public func LMSetLastFOND(_ value: UnsafeMutableRawPointer?) { set("LastFOND", UInt(bitPattern: value)) }

@c(_LMGetFractEnable)
public func LMGetFractEnable() -> UInt8 { UInt8(truncatingIfNeeded: Int(get("FractEnable", UInt(bitPattern: Int(0))))) }

@c(_LMSetFractEnable)
public func LMSetFractEnable(_ value: UInt8) { set("FractEnable", UInt(bitPattern: Int(value))) }

@c(_LMGetCursorNew)
public func LMGetCursorNew() -> UInt8 { UInt8(truncatingIfNeeded: Int(get("CursorNew", UInt(bitPattern: Int(0))))) }

@c(_LMSetCursorNew)
public func LMSetCursorNew(_ value: UInt8) { set("CursorNew", UInt(bitPattern: Int(value))) }

@c(_LMGetMainDevice)
public func LMGetMainDevice() -> GDHandle? { GDHandle(bitPattern: get("MainDevice", UInt(bitPattern: carbon_main_device()))) }

@c(_LMSetMainDevice)
public func LMSetMainDevice(_ value: GDHandle?) { set("MainDevice", UInt(bitPattern: value)) }

@c(_LMGetDeviceList)
public func LMGetDeviceList() -> GDHandle? { GDHandle(bitPattern: get("DeviceList", UInt(bitPattern: carbon_main_device()))) }

@c(_LMSetDeviceList)
public func LMSetDeviceList(_ value: GDHandle?) { set("DeviceList", UInt(bitPattern: value)) }

@c(_LMGetTheGDevice)
public func LMGetTheGDevice() -> GDHandle? { GDHandle(bitPattern: get("TheGDevice", UInt(bitPattern: carbon_main_device()))) }

@c(_LMSetTheGDevice)
public func LMSetTheGDevice(_ value: GDHandle?) { set("TheGDevice", UInt(bitPattern: value)) }

@c(_LMGetHiliteRGB)
public func LMGetHiliteRGB(_ color: UnsafeMutablePointer<CPerryCarbon.RGBColor>?) {
    color?.pointee = CPerryCarbon.RGBColor(red: UInt16(truncatingIfNeeded: get("HiliteRed", 0xFFFF)),
                                           green: UInt16(truncatingIfNeeded: get("HiliteGreen", 0xFFFF)),
                                           blue: UInt16(truncatingIfNeeded: get("HiliteBlue", 0xFFFF)))
}

@c(_LMSetHiliteRGB)
public func LMSetHiliteRGB(_ color: UnsafePointer<CPerryCarbon.RGBColor>?) {
    guard let color else { return }
    set("HiliteRed", UInt(color.pointee.red))
    set("HiliteGreen", UInt(color.pointee.green))
    set("HiliteBlue", UInt(color.pointee.blue))
}
