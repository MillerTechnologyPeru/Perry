// Power Manager and Display Manager calls, which have no Mac hardware under them: each fails as unimplemented.

import CPerryCarbon

@c(_GetCPUSpeed) public func GetCPUSpeed() -> Int32 { 0 }
@c(_SleepQInstall) public func SleepQInstall() {}
@c(_SleepQRemove) public func SleepQRemove() {}
@c(_MaximumProcessorSpeed) public func MaximumProcessorSpeed() -> Int16 { 0 }
@c(_MinimumProcessorSpeed) public func MinimumProcessorSpeed() -> Int16 { 0 }
@c(_CurrentProcessorSpeed) public func CurrentProcessorSpeed() -> Int16 { 0 }
@c(_BatteryCount) public func BatteryCount() -> Int16 { 0 }
@c(_UpdateSystemActivity) public func UpdateSystemActivity() -> Int32 { -4 }
@c(_SetSpindownDisable) public func SetSpindownDisable() {}
@c(_PMSelectorCount) public func PMSelectorCount() -> Int16 { 0 }
@c(_PMFeatures) public func PMFeatures() -> UInt32 { 0 }
@c(_SetProcessorSpeed) public func SetProcessorSpeed() -> UInt8 { 0 }
@c(_FullProcessorSpeed) public func FullProcessorSpeed() -> UInt8 { 0 }
@c(_DisableWUTime) public func DisableWUTime() -> Int32 { -4 }
@c(_SetWUTime) public func SetWUTime() -> Int32 { -4 }
@c(_GetWUTime) public func GetWUTime() -> Int32 { -4 }
@c(_BatteryStatus) public func BatteryStatus() -> Int32 { -4 }
@c(_ModemStatus) public func ModemStatus() -> Int32 { -4 }
@c(_IdleUpdate) public func IdleUpdate() -> Int32 { 0 }
@c(_EnableIdle) public func EnableIdle() {}
@c(_DisableIdle) public func DisableIdle() {}
@c(_AOn) public func AOn() {}
@c(_AOnIgnoreModem) public func AOnIgnoreModem() {}
@c(_BOn) public func BOn() {}
@c(_AOff) public func AOff() {}
@c(_BOff) public func BOff() {}
@c(_GetSleepTimeout) public func GetSleepTimeout() -> UInt8 { 0 }
@c(_SetSleepTimeout) public func SetSleepTimeout() {}
@c(_GetHardDiskTimeout) public func GetHardDiskTimeout() -> UInt8 { 0 }
@c(_SetHardDiskTimeout) public func SetHardDiskTimeout() {}
@c(_HardDiskPowered) public func HardDiskPowered() -> UInt8 { 0 }
@c(_SpinDownHardDisk) public func SpinDownHardDisk() {}
@c(_IsSpindownDisabled) public func IsSpindownDisabled() -> UInt8 { 0 }
@c(_HardDiskQInstall) public func HardDiskQInstall() -> Int32 { -4 }
@c(_HardDiskQRemove) public func HardDiskQRemove() -> Int32 { -4 }
@c(_GetScaledBatteryInfo) public func GetScaledBatteryInfo() {}
@c(_GetIntModemInfo) public func GetIntModemInfo() -> UInt32 { 0 }
@c(_SetIntModemState) public func SetIntModemState() {}
@c(_GetSCSIDiskModeAddress) public func GetSCSIDiskModeAddress() -> Int16 { 0 }
@c(_SetSCSIDiskModeAddress) public func SetSCSIDiskModeAddress() {}
@c(_GetWakeupTimer) public func GetWakeupTimer() {}
@c(_SetWakeupTimer) public func SetWakeupTimer() {}
@c(_IsProcessorCyclingEnabled) public func IsProcessorCyclingEnabled() -> UInt8 { 0 }
@c(_EnableProcessorCycling) public func EnableProcessorCycling() {}
@c(_GetBatteryVoltage) public func GetBatteryVoltage() -> Int32 { 0 }
@c(_GetBatteryTimes) public func GetBatteryTimes() {}
@c(_GetDimmingTimeout) public func GetDimmingTimeout() -> UInt8 { 0 }
@c(_SetDimmingTimeout) public func SetDimmingTimeout() {}
@c(_DimmingControl) public func DimmingControl() {}
@c(_IsDimmingControlDisabled) public func IsDimmingControlDisabled() -> UInt8 { 0 }
@c(_IsAutoSlpControlDisabled) public func IsAutoSlpControlDisabled() -> UInt8 { 0 }
@c(_PMgrStateQInstall) public func PMgrStateQInstall() -> Int32 { -4 }
@c(_PMgrStateQRemove) public func PMgrStateQRemove() -> Int32 { -4 }
@c(_DelaySystemIdle) public func DelaySystemIdle() -> Int32 { -4 }
@c(_GetStartupTimer) public func GetStartupTimer() -> Int32 { -4 }
@c(_SetStartupTimer) public func SetStartupTimer() -> Int32 { -4 }
@c(_GetLastActivity) public func GetLastActivity() -> Int32 { -4 }
@c(_GetSoundMixerState) public func GetSoundMixerState() -> Int32 { -4 }
@c(_SetSoundMixerState) public func SetSoundMixerState() -> Int32 { -4 }
@c(_GetDimSuspendState) public func GetDimSuspendState() -> UInt8 { 0 }
@c(_SetDimSuspendState) public func SetDimSuspendState() {}
@c(_DMDrawDesktopRect) public func DMDrawDesktopRect() {}
@c(_DMDrawDesktopRegion) public func DMDrawDesktopRegion() {}
@c(_DMBeginConfigureDisplays) public func DMBeginConfigureDisplays() -> Int32 { -4 }
@c(_DMEndConfigureDisplays) public func DMEndConfigureDisplays() -> Int32 { -4 }
@c(_DMAddDisplay) public func DMAddDisplay() -> Int32 { -4 }
@c(_DMMoveDisplay) public func DMMoveDisplay() -> Int32 { -4 }
@c(_DMDisableDisplay) public func DMDisableDisplay() -> Int32 { -4 }
@c(_DMEnableDisplay) public func DMEnableDisplay() -> Int32 { -4 }
@c(_DMRemoveDisplay) public func DMRemoveDisplay() -> Int32 { -4 }
@c(_DMSetMainDisplay) public func DMSetMainDisplay() -> Int32 { -4 }
@c(_DMSetDisplayMode) public func DMSetDisplayMode() -> Int32 { -4 }
@c(_DMCheckDisplayMode) public func DMCheckDisplayMode() -> Int32 { -4 }
@c(_DMGetDeskRegion) public func DMGetDeskRegion() -> Int32 { -4 }
@c(_DMRegisterNotifyProc) public func DMRegisterNotifyProc() -> Int32 { -4 }
@c(_DMRemoveNotifyProc) public func DMRemoveNotifyProc() -> Int32 { -4 }
@c(_DMQDIsMirroringCapable) public func DMQDIsMirroringCapable() -> Int32 { -4 }
@c(_DMCanMirrorNow) public func DMCanMirrorNow() -> Int32 { -4 }
@c(_DMIsMirroringOn) public func DMIsMirroringOn() -> Int32 { -4 }
@c(_DMMirrorDevices) public func DMMirrorDevices() -> Int32 { -4 }
@c(_DMUnmirrorDevice) public func DMUnmirrorDevice() -> Int32 { -4 }
@c(_DMGetNextMirroredDevice) public func DMGetNextMirroredDevice() -> Int32 { -4 }
@c(_DMBlockMirroring) public func DMBlockMirroring() -> Int32 { -4 }
@c(_DMUnblockMirroring) public func DMUnblockMirroring() -> Int32 { -4 }
@c(_DMSetDisplayComponent) public func DMSetDisplayComponent() -> Int32 { -4 }
@c(_DMGetDisplayComponent) public func DMGetDisplayComponent() -> Int32 { -4 }
@c(_DMNewDisplay) public func DMNewDisplay() -> Int32 { -4 }
@c(_DMDisposeDisplay) public func DMDisposeDisplay() -> Int32 { -4 }
@c(_DMResolveDisplayComponents) public func DMResolveDisplayComponents() -> Int32 { -4 }
@c(_DMRegisterExtendedNotifyProc) public func DMRegisterExtendedNotifyProc() -> Int32 { -4 }
@c(_DMRemoveExtendedNotifyProc) public func DMRemoveExtendedNotifyProc() -> Int32 { -4 }
@c(_DMNewAVPanelList) public func DMNewAVPanelList() -> Int32 { -4 }
@c(_DMNewAVEngineList) public func DMNewAVEngineList() -> Int32 { -4 }
@c(_DMNewAVDeviceList) public func DMNewAVDeviceList() -> Int32 { -4 }
@c(_DMNewAVPortListByPortType) public func DMNewAVPortListByPortType() -> Int32 { -4 }
@c(_DMGetIndexedComponentFromList) public func DMGetIndexedComponentFromList() -> Int32 { -4 }
@c(_DMGetNameByAVID) public func DMGetNameByAVID() -> Int32 { -4 }
@c(_DMNewAVIDByPortComponent) public func DMNewAVIDByPortComponent() -> Int32 { -4 }
@c(_DMGetPortComponentByAVID) public func DMGetPortComponentByAVID() -> Int32 { -4 }
@c(_DMSendDependentNotification) public func DMSendDependentNotification() -> Int32 { -4 }
@c(_DMDisposeAVComponent) public func DMDisposeAVComponent() -> Int32 { -4 }
@c(_DMSaveScreenPrefs) public func DMSaveScreenPrefs() -> Int32 { -4 }
@c(_DMNewAVIDByDeviceComponent) public func DMNewAVIDByDeviceComponent() -> Int32 { -4 }
@c(_DMNewAVPortListByDeviceAVID) public func DMNewAVPortListByDeviceAVID() -> Int32 { -4 }
@c(_DMGetDeviceComponentByAVID) public func DMGetDeviceComponentByAVID() -> Int32 { -4 }
@c(_DMGetGraphicInfoByAVID) public func DMGetGraphicInfoByAVID() -> Int32 { -4 }
@c(_DMGetAVPowerState) public func DMGetAVPowerState() -> Int32 { -4 }
@c(_DMSetAVPowerState) public func DMSetAVPowerState() -> Int32 { -4 }
@c(_DMGetDeviceAVIDByPortAVID) public func DMGetDeviceAVIDByPortAVID() -> Int32 { -4 }
@c(_DMGetEnableByAVID) public func DMGetEnableByAVID() -> Int32 { -4 }
@c(_DMSetEnableByAVID) public func DMSetEnableByAVID() -> Int32 { -4 }
@c(_DMGetDisplayMode) public func DMGetDisplayMode() -> Int32 { -4 }
@c(_DMConfirmConfiguration) public func DMConfirmConfiguration() -> Int32 { -4 }
