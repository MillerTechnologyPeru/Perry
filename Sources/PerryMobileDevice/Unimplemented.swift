import Glibc

// The rest of the MobileDevice calls iTunes looks up by name. iTunes checks
// that they are there before it will use a device, so each exists; each
// records that it was called and answers with an error (or NULL, for the ones
// that give back an object), until it is implemented.

private func refuse(_ name: String, _ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int, error: Int) -> Int {
    mobileTrace("\(name) unimplemented(\(String(a, radix: 16)), \(String(b, radix: 16)), \(String(c, radix: 16)), \(String(d, radix: 16)))")
    return error
}

@c(_AMDCopyArrayOfDevicesMatchingQuery)
public func AMDCopyArrayOfDevicesMatchingQuery(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMDCopyArrayOfDevicesMatchingQuery", a, b, c, d, e, f, error: 0) }

@c(_AMDFUModeDeviceCopyAuthInstallPreflightOptions)
public func AMDFUModeDeviceCopyAuthInstallPreflightOptions(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMDFUModeDeviceCopyAuthInstallPreflightOptions", a, b, c, d, e, f, error: 0) }

@c(_AMDFUModeDeviceGetECID)
public func AMDFUModeDeviceGetECID(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMDFUModeDeviceGetECID", a, b, c, d, e, f, error: 0) }

@c(_AMDFUModeDeviceGetLocationID)
public func AMDFUModeDeviceGetLocationID(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMDFUModeDeviceGetLocationID", a, b, c, d, e, f, error: 0) }

@c(_AMDFUModeDeviceGetProductType)
public func AMDFUModeDeviceGetProductType(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMDFUModeDeviceGetProductType", a, b, c, d, e, f, error: 0) }

@c(_AMDFUModeDeviceGetSecurityEpoch)
public func AMDFUModeDeviceGetSecurityEpoch(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMDFUModeDeviceGetSecurityEpoch", a, b, c, d, e, f, error: 0) }

@c(_AMDFUModeDeviceRequestAbbreviatedSendSync)
public func AMDFUModeDeviceRequestAbbreviatedSendSync(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMDFUModeDeviceRequestAbbreviatedSendSync", a, b, c, d, e, f, error: Int(AMDError.undefined)) }

@c(_AMDSecureListenForNotifications)
public func AMDSecureListenForNotifications(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMDSecureListenForNotifications", a, b, c, d, e, f, error: Int(AMDError.undefined)) }

@c(_AMDSecureObserveNotification)
public func AMDSecureObserveNotification(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMDSecureObserveNotification", a, b, c, d, e, f, error: Int(AMDError.undefined)) }

@c(_AMDSecurePostNotification)
public func AMDSecurePostNotification(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMDSecurePostNotification", a, b, c, d, e, f, error: Int(AMDError.undefined)) }

@c(_AMDSecureShutdownNotificationProxy)
public func AMDSecureShutdownNotificationProxy(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMDSecureShutdownNotificationProxy", a, b, c, d, e, f, error: Int(AMDError.undefined)) }

@c(_AMDeviceActivate)
public func AMDeviceActivate(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMDeviceActivate", a, b, c, d, e, f, error: Int(AMDError.undefined)) }

@c(_AMDeviceActivateWithOptions)
public func AMDeviceActivateWithOptions(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMDeviceActivateWithOptions", a, b, c, d, e, f, error: Int(AMDError.undefined)) }

@c(_AMDeviceCopyAuthInstallPreflightOptions)
public func AMDeviceCopyAuthInstallPreflightOptions(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMDeviceCopyAuthInstallPreflightOptions", a, b, c, d, e, f, error: 0) }

@c(_AMDeviceCreateActivationInfoWithOptions)
public func AMDeviceCreateActivationInfoWithOptions(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMDeviceCreateActivationInfoWithOptions", a, b, c, d, e, f, error: 0) }

@c(_AMDeviceCreateActivationSessionInfo)
public func AMDeviceCreateActivationSessionInfo(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMDeviceCreateActivationSessionInfo", a, b, c, d, e, f, error: 0) }

@c(_AMDeviceCreateHouseArrestService)
public func AMDeviceCreateHouseArrestService(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMDeviceCreateHouseArrestService", a, b, c, d, e, f, error: 0) }

@c(_AMDeviceCreateWakeupToken)
public func AMDeviceCreateWakeupToken(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMDeviceCreateWakeupToken", a, b, c, d, e, f, error: 0) }

@c(_AMDeviceEnterRecovery)
public func AMDeviceEnterRecovery(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMDeviceEnterRecovery", a, b, c, d, e, f, error: Int(AMDError.undefined)) }

@c(_AMDeviceGetWirelessBuddyFlags)
public func AMDeviceGetWirelessBuddyFlags(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMDeviceGetWirelessBuddyFlags", a, b, c, d, e, f, error: 0) }

@c(_AMDeviceInstallProvisioningProfile)
public func AMDeviceInstallProvisioningProfile(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMDeviceInstallProvisioningProfile", a, b, c, d, e, f, error: Int(AMDError.undefined)) }

@c(_AMDeviceLookupApplicationArchives)
public func AMDeviceLookupApplicationArchives(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMDeviceLookupApplicationArchives", a, b, c, d, e, f, error: Int(AMDError.undefined)) }

@c(_AMDeviceLookupApplications)
public func AMDeviceLookupApplications(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMDeviceLookupApplications", a, b, c, d, e, f, error: Int(AMDError.undefined)) }

@c(_AMDevicePowerAssertionCreate)
public func AMDevicePowerAssertionCreate(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMDevicePowerAssertionCreate", a, b, c, d, e, f, error: 0) }

@c(_AMDeviceRequestAbbreviatedSendSync)
public func AMDeviceRequestAbbreviatedSendSync(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMDeviceRequestAbbreviatedSendSync", a, b, c, d, e, f, error: Int(AMDError.undefined)) }

@c(_AMDeviceSecureArchiveApplication)
public func AMDeviceSecureArchiveApplication(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMDeviceSecureArchiveApplication", a, b, c, d, e, f, error: Int(AMDError.undefined)) }

@c(_AMDeviceSecureCheckCapabilitiesMatch)
public func AMDeviceSecureCheckCapabilitiesMatch(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int {
    // The fifth argument receives what does not match; nothing, as every
    // capability is taken to be there. Left unset, it holds garbage.
    if e != 0 { UnsafeMutablePointer<Int>(bitPattern: e)?.pointee = 0 }
    return refuse("AMDeviceSecureCheckCapabilitiesMatch", a, b, c, d, e, f, error: 0)
}

@c(_AMDeviceSecureInstallApplication)
public func AMDeviceSecureInstallApplication(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMDeviceSecureInstallApplication", a, b, c, d, e, f, error: Int(AMDError.undefined)) }

@c(_AMDeviceSecureRemoveApplicationArchive)
public func AMDeviceSecureRemoveApplicationArchive(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMDeviceSecureRemoveApplicationArchive", a, b, c, d, e, f, error: Int(AMDError.undefined)) }

@c(_AMDeviceSecureRestoreApplication)
public func AMDeviceSecureRestoreApplication(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMDeviceSecureRestoreApplication", a, b, c, d, e, f, error: Int(AMDError.undefined)) }

@c(_AMDeviceSecureTransferPath)
public func AMDeviceSecureTransferPath(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMDeviceSecureTransferPath", a, b, c, d, e, f, error: Int(AMDError.undefined)) }

@c(_AMDeviceSecureUninstallApplication)
public func AMDeviceSecureUninstallApplication(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMDeviceSecureUninstallApplication", a, b, c, d, e, f, error: Int(AMDError.undefined)) }

@c(_AMDeviceSecureUpgradeApplication)
public func AMDeviceSecureUpgradeApplication(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMDeviceSecureUpgradeApplication", a, b, c, d, e, f, error: Int(AMDError.undefined)) }

@c(_AMDeviceSetWirelessBuddyFlags)
public func AMDeviceSetWirelessBuddyFlags(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMDeviceSetWirelessBuddyFlags", a, b, c, d, e, f, error: Int(AMDError.undefined)) }

@c(_AMDeviceWakeupOperationCreateWithToken)
public func AMDeviceWakeupOperationCreateWithToken(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMDeviceWakeupOperationCreateWithToken", a, b, c, d, e, f, error: 0) }

@c(_AMDeviceWakeupOperationInvalidate)
public func AMDeviceWakeupOperationInvalidate(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMDeviceWakeupOperationInvalidate", a, b, c, d, e, f, error: Int(AMDError.undefined)) }

@c(_AMDeviceWakeupOperationSchedule)
public func AMDeviceWakeupOperationSchedule(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMDeviceWakeupOperationSchedule", a, b, c, d, e, f, error: Int(AMDError.undefined)) }

@c(_AMRAuthInstallCopyLocalizedStringForServerError)
public func AMRAuthInstallCopyLocalizedStringForServerError(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMRAuthInstallCopyLocalizedStringForServerError", a, b, c, d, e, f, error: 0) }

@c(_AMRAuthInstallFinalize)
public func AMRAuthInstallFinalize(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMRAuthInstallFinalize", a, b, c, d, e, f, error: 0) }

@c(_AMRLogv)
public func AMRLogv(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMRLogv", a, b, c, d, e, f, error: 0) }

@c(_AMRecoveryModeDeviceCopyAuthInstallPreflightOptions)
public func AMRecoveryModeDeviceCopyAuthInstallPreflightOptions(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMRecoveryModeDeviceCopyAuthInstallPreflightOptions", a, b, c, d, e, f, error: 0) }

@c(_AMRecoveryModeDeviceCopyIMEI)
public func AMRecoveryModeDeviceCopyIMEI(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMRecoveryModeDeviceCopyIMEI", a, b, c, d, e, f, error: 0) }

@c(_AMRecoveryModeDeviceCopySerialNumber)
public func AMRecoveryModeDeviceCopySerialNumber(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMRecoveryModeDeviceCopySerialNumber", a, b, c, d, e, f, error: 0) }

@c(_AMRecoveryModeDeviceGetECID)
public func AMRecoveryModeDeviceGetECID(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMRecoveryModeDeviceGetECID", a, b, c, d, e, f, error: 0) }

@c(_AMRecoveryModeDeviceGetLocationID)
public func AMRecoveryModeDeviceGetLocationID(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMRecoveryModeDeviceGetLocationID", a, b, c, d, e, f, error: 0) }

@c(_AMRecoveryModeDeviceGetProductType)
public func AMRecoveryModeDeviceGetProductType(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMRecoveryModeDeviceGetProductType", a, b, c, d, e, f, error: 0) }

@c(_AMRecoveryModeDeviceGetSecurityEpoch)
public func AMRecoveryModeDeviceGetSecurityEpoch(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMRecoveryModeDeviceGetSecurityEpoch", a, b, c, d, e, f, error: 0) }

@c(_AMRecoveryModeDeviceReboot)
public func AMRecoveryModeDeviceReboot(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMRecoveryModeDeviceReboot", a, b, c, d, e, f, error: 0) }

@c(_AMRecoveryModeDeviceRequestAbbreviatedSendSync)
public func AMRecoveryModeDeviceRequestAbbreviatedSendSync(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMRecoveryModeDeviceRequestAbbreviatedSendSync", a, b, c, d, e, f, error: 0) }

@c(_AMRecoveryModeDeviceSetAutoBoot)
public func AMRecoveryModeDeviceSetAutoBoot(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMRecoveryModeDeviceSetAutoBoot", a, b, c, d, e, f, error: 0) }

@c(_AMRestorableCommitStashBagWithManifest)
public func AMRestorableCommitStashBagWithManifest(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMRestorableCommitStashBagWithManifest", a, b, c, d, e, f, error: 0) }

@c(_AMRestorableDeviceCopyAMDevice)
public func AMRestorableDeviceCopyAMDevice(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMRestorableDeviceCopyAMDevice", a, b, c, d, e, f, error: 0) }

@c(_AMRestorableDeviceCopyDFUModeDevice)
public func AMRestorableDeviceCopyDFUModeDevice(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMRestorableDeviceCopyDFUModeDevice", a, b, c, d, e, f, error: 0) }

@c(_AMRestorableDeviceCopyDefaultRestoreOptions)
public func AMRestorableDeviceCopyDefaultRestoreOptions(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMRestorableDeviceCopyDefaultRestoreOptions", a, b, c, d, e, f, error: 0) }

@c(_AMRestorableDeviceCopyRecoveryModeDevice)
public func AMRestorableDeviceCopyRecoveryModeDevice(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMRestorableDeviceCopyRecoveryModeDevice", a, b, c, d, e, f, error: 0) }

@c(_AMRestorableDeviceCopyRestoreModeDevice)
public func AMRestorableDeviceCopyRestoreModeDevice(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMRestorableDeviceCopyRestoreModeDevice", a, b, c, d, e, f, error: 0) }

@c(_AMRestorableDeviceCopySerialNumber)
public func AMRestorableDeviceCopySerialNumber(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMRestorableDeviceCopySerialNumber", a, b, c, d, e, f, error: 0) }

@c(_AMRestorableDeviceEnableExtraDFUDevices)
public func AMRestorableDeviceEnableExtraDFUDevices(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMRestorableDeviceEnableExtraDFUDevices", a, b, c, d, e, f, error: 0) }

@c(_AMRestorableDeviceGetECID)
public func AMRestorableDeviceGetECID(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMRestorableDeviceGetECID", a, b, c, d, e, f, error: 0) }

@c(_AMRestorableDeviceGetProductType)
public func AMRestorableDeviceGetProductType(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMRestorableDeviceGetProductType", a, b, c, d, e, f, error: 0) }

@c(_AMRestorableDeviceGetState)
public func AMRestorableDeviceGetState(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMRestorableDeviceGetState", a, b, c, d, e, f, error: 0) }

@c(_AMRestorableDeviceRegisterForNotifications)
public func AMRestorableDeviceRegisterForNotifications(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMRestorableDeviceRegisterForNotifications", a, b, c, d, e, f, error: 0) }

@c(_AMRestorableDeviceRestore)
public func AMRestorableDeviceRestore(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMRestorableDeviceRestore", a, b, c, d, e, f, error: 0) }

@c(_AMRestorableDeviceSetLogFileURL)
public func AMRestorableDeviceSetLogFileURL(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMRestorableDeviceSetLogFileURL", a, b, c, d, e, f, error: 0) }

@c(_AMRestorableDeviceUnregisterForNotifications)
public func AMRestorableDeviceUnregisterForNotifications(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMRestorableDeviceUnregisterForNotifications", a, b, c, d, e, f, error: 0) }

@c(_AMRestorableGetIdentifyingErrorCode)
public func AMRestorableGetIdentifyingErrorCode(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMRestorableGetIdentifyingErrorCode", a, b, c, d, e, f, error: 0) }

@c(_AMRestorableSetLogLevel)
public func AMRestorableSetLogLevel(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMRestorableSetLogLevel", a, b, c, d, e, f, error: 0) }

@c(_AMRestoreCreateDefaultOptions)
public func AMRestoreCreateDefaultOptions(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMRestoreCreateDefaultOptions", a, b, c, d, e, f, error: 0) }

@c(_AMRestoreDisableFileLogging)
public func AMRestoreDisableFileLogging(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMRestoreDisableFileLogging", a, b, c, d, e, f, error: 0) }

@c(_AMRestoreEnableExtraDFUDevices)
public func AMRestoreEnableExtraDFUDevices(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMRestoreEnableExtraDFUDevices", a, b, c, d, e, f, error: 0) }

@c(_AMRestoreEnableFileLogging)
public func AMRestoreEnableFileLogging(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMRestoreEnableFileLogging", a, b, c, d, e, f, error: 0) }

@c(_AMRestoreModeDeviceCopyEcid)
public func AMRestoreModeDeviceCopyEcid(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMRestoreModeDeviceCopyEcid", a, b, c, d, e, f, error: 0) }

@c(_AMRestoreModeDeviceCreate)
public func AMRestoreModeDeviceCreate(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMRestoreModeDeviceCreate", a, b, c, d, e, f, error: 0) }

@c(_AMRestoreModeGetLastFailureLog)
public func AMRestoreModeGetLastFailureLog(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMRestoreModeGetLastFailureLog", a, b, c, d, e, f, error: 0) }

@c(_AMRestorePerformDFURestore)
public func AMRestorePerformDFURestore(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMRestorePerformDFURestore", a, b, c, d, e, f, error: 0) }

@c(_AMRestorePerformRecoveryModeRestore)
public func AMRestorePerformRecoveryModeRestore(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMRestorePerformRecoveryModeRestore", a, b, c, d, e, f, error: 0) }

@c(_AMRestorePerformRestoreModeRestore)
public func AMRestorePerformRestoreModeRestore(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMRestorePerformRestoreModeRestore", a, b, c, d, e, f, error: 0) }

@c(_AMRestoreRegisterForDeviceNotifications)
public func AMRestoreRegisterForDeviceNotifications(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMRestoreRegisterForDeviceNotifications", a, b, c, d, e, f, error: 0) }

@c(_AMRestoreSetLogLevel)
public func AMRestoreSetLogLevel(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMRestoreSetLogLevel", a, b, c, d, e, f, error: 0) }

@c(_AMSArchiveBackup)
public func AMSArchiveBackup(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMSArchiveBackup", a, b, c, d, e, f, error: 0) }

@c(_AMSBackupWithOptions)
public func AMSBackupWithOptions(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMSBackupWithOptions", a, b, c, d, e, f, error: 0) }

@c(_AMSBeginSync)
public func AMSBeginSync(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMSBeginSync", a, b, c, d, e, f, error: 0) }

@c(_AMSCancelBackupRestore)
public func AMSCancelBackupRestore(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMSCancelBackupRestore", a, b, c, d, e, f, error: 0) }

@c(_AMSCancelCrashReportCopy)
public func AMSCancelCrashReportCopy(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMSCancelCrashReportCopy", a, b, c, d, e, f, error: 0) }

@c(_AMSCancelSync)
public func AMSCancelSync(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMSCancelSync", a, b, c, d, e, f, error: 0) }

@c(_AMSChangeBackupPassword)
public func AMSChangeBackupPassword(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMSChangeBackupPassword", a, b, c, d, e, f, error: 0) }

@c(_AMSCleanup)
public func AMSCleanup(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMSCleanup", a, b, c, d, e, f, error: 0) }

@c(_AMSClearDataClasses)
public func AMSClearDataClasses(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMSClearDataClasses", a, b, c, d, e, f, error: 0) }

@c(_AMSConnectToCrashReportCopyTarget)
public func AMSConnectToCrashReportCopyTarget(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMSConnectToCrashReportCopyTarget", a, b, c, d, e, f, error: 0) }

@c(_AMSCopyCrashReportPath)
public func AMSCopyCrashReportPath(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMSCopyCrashReportPath", a, b, c, d, e, f, error: 0) }

@c(_AMSCopyCrashReportsFromTarget)
public func AMSCopyCrashReportsFromTarget(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMSCopyCrashReportsFromTarget", a, b, c, d, e, f, error: 0) }

@c(_AMSCopySourcesForRestoreCompatibleWith)
public func AMSCopySourcesForRestoreCompatibleWith(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMSCopySourcesForRestoreCompatibleWith", a, b, c, d, e, f, error: 0) }

@c(_AMSDisconnectFromCrashReportCopyTarget)
public func AMSDisconnectFromCrashReportCopyTarget(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMSDisconnectFromCrashReportCopyTarget", a, b, c, d, e, f, error: 0) }

@c(_AMSEnableCloudBackup)
public func AMSEnableCloudBackup(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMSEnableCloudBackup", a, b, c, d, e, f, error: 0) }

@c(_AMSEnableSyncServices)
public func AMSEnableSyncServices(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMSEnableSyncServices", a, b, c, d, e, f, error: 0) }

@c(_AMSGetBackupInfo)
public func AMSGetBackupInfo(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMSGetBackupInfo", a, b, c, d, e, f, error: 0) }

@c(_AMSGetBackupPasswordFromKeychainForTarget)
public func AMSGetBackupPasswordFromKeychainForTarget(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMSGetBackupPasswordFromKeychainForTarget", a, b, c, d, e, f, error: 0) }

@c(_AMSGetCalendarDayLimit)
public func AMSGetCalendarDayLimit(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMSGetCalendarDayLimit", a, b, c, d, e, f, error: 0) }

@c(_AMSGetClientIdentifierAndDisplayNameForTarget)
public func AMSGetClientIdentifierAndDisplayNameForTarget(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMSGetClientIdentifierAndDisplayNameForTarget", a, b, c, d, e, f, error: 0) }

@c(_AMSGetCollectionsForDataClassName)
public func AMSGetCollectionsForDataClassName(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMSGetCollectionsForDataClassName", a, b, c, d, e, f, error: 0) }

@c(_AMSGetCrashReportCopyPreferencesForTarget)
public func AMSGetCrashReportCopyPreferencesForTarget(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMSGetCrashReportCopyPreferencesForTarget", a, b, c, d, e, f, error: 0) }

@c(_AMSGetDataClassInfoForTarget)
public func AMSGetDataClassInfoForTarget(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMSGetDataClassInfoForTarget", a, b, c, d, e, f, error: 0) }

@c(_AMSGetNewRecordCalendarName)
public func AMSGetNewRecordCalendarName(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMSGetNewRecordCalendarName", a, b, c, d, e, f, error: 0) }

@c(_AMSGetNewRecordGroupName)
public func AMSGetNewRecordGroupName(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMSGetNewRecordGroupName", a, b, c, d, e, f, error: 0) }

@c(_AMSGetNumberOfCrashReportsToCopy)
public func AMSGetNumberOfCrashReportsToCopy(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMSGetNumberOfCrashReportsToCopy", a, b, c, d, e, f, error: 0) }

@c(_AMSGetNumberOfCrashReportsToSubmit)
public func AMSGetNumberOfCrashReportsToSubmit(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMSGetNumberOfCrashReportsToSubmit", a, b, c, d, e, f, error: 0) }

@c(_AMSGetSourcesForRestore)
public func AMSGetSourcesForRestore(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMSGetSourcesForRestore", a, b, c, d, e, f, error: 0) }

@c(_AMSInitialize)
public func AMSInitialize(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMSInitialize", a, b, c, d, e, f, error: 0) }

@c(_AMSIsSyncServicesEnabled)
public func AMSIsSyncServicesEnabled(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMSIsSyncServicesEnabled", a, b, c, d, e, f, error: 1) }

@c(_AMSRegisterClientWithTargetIdentifierAndDisplayName)
public func AMSRegisterClientWithTargetIdentifierAndDisplayName(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMSRegisterClientWithTargetIdentifierAndDisplayName", a, b, c, d, e, f, error: 0) }

@c(_AMSRestoreWithApplications)
public func AMSRestoreWithApplications(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMSRestoreWithApplications", a, b, c, d, e, f, error: 0) }

@c(_AMSSetBackupPasswordInKeychain)
public func AMSSetBackupPasswordInKeychain(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMSSetBackupPasswordInKeychain", a, b, c, d, e, f, error: 0) }

@c(_AMSSetCalendarDayLimit)
public func AMSSetCalendarDayLimit(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMSSetCalendarDayLimit", a, b, c, d, e, f, error: 0) }

@c(_AMSSetCrashReportCopyPreferencesForTarget)
public func AMSSetCrashReportCopyPreferencesForTarget(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMSSetCrashReportCopyPreferencesForTarget", a, b, c, d, e, f, error: 0) }

@c(_AMSSetDataClassInfoForTarget)
public func AMSSetDataClassInfoForTarget(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMSSetDataClassInfoForTarget", a, b, c, d, e, f, error: 0) }

@c(_AMSSetFilteredCollectionNamesForDataClassName)
public func AMSSetFilteredCollectionNamesForDataClassName(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMSSetFilteredCollectionNamesForDataClassName", a, b, c, d, e, f, error: 0) }

@c(_AMSSetNewRecordCalendarName)
public func AMSSetNewRecordCalendarName(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMSSetNewRecordCalendarName", a, b, c, d, e, f, error: 0) }

@c(_AMSSetNewRecordGroupName)
public func AMSSetNewRecordGroupName(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMSSetNewRecordGroupName", a, b, c, d, e, f, error: 0) }

@c(_AMSSubmitCrashReportsFromTarget)
public func AMSSubmitCrashReportsFromTarget(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMSSubmitCrashReportsFromTarget", a, b, c, d, e, f, error: 0) }

@c(_AMSSubmitRestoreLogFromPath)
public func AMSSubmitRestoreLogFromPath(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMSSubmitRestoreLogFromPath", a, b, c, d, e, f, error: 0) }

@c(_AMSUnregisterTarget)
public func AMSUnregisterTarget(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int { refuse("AMSUnregisterTarget", a, b, c, d, e, f, error: 0) }
