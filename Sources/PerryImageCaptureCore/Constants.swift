import PerryObjCInterop

// ImageCaptureCore's string constants, whose values are their names but for
// the error domain and the two thumbnail options, as a probe shows them.

@ObjCConstants
enum ICTransportConstants {
    static let ICTransportTypeUSB = "ICTransportTypeUSB"
    static let ICTransportTypeFireWire = "ICTransportTypeFireWire"
    static let ICTransportTypeBluetooth = "ICTransportTypeBluetooth"
    static let ICTransportTypeMassStorage = "ICTransportTypeMassStorage"
    static let ICTransportTypeTCPIP = "ICTransportTypeTCPIP"
    static let ICTransportTypeProximity = "ICTransportTypeProximity"
    static let ICDeviceLocationDescriptionUSB = "ICDeviceLocationDescriptionUSB"
    static let ICDeviceLocationDescriptionFireWire = "ICDeviceLocationDescriptionFireWire"
    static let ICDeviceLocationDescriptionBluetooth = "ICDeviceLocationDescriptionBluetooth"
    static let ICDeviceLocationDescriptionMassStorage = "ICDeviceLocationDescriptionMassStorage"
}

@ObjCConstants
enum ICDeviceConstants {
    static let ICStatusNotificationKey = "ICStatusNotificationKey"
    static let ICStatusCodeKey = "ICStatusCodeKey"
    static let ICLocalizedStatusNotificationKey = "ICLocalizedStatusNotificationKey"
    static let ICDeviceCanEjectOrDisconnect = "ICDeviceCanEjectOrDisconnect"
    static let ICEnumerationChronologicalOrder = "ICEnumerationChronologicalOrder"
    static let ICErrorDomain = "com.apple.ImageCaptureCore"
}

@ObjCConstants
enum ICCameraConstants {
    static let ICCameraDeviceCanTakePicture = "ICCameraDeviceCanTakePicture"
    static let ICCameraDeviceCanTakePictureUsingShutterReleaseOnCamera = "ICCameraDeviceCanTakePictureUsingShutterReleaseOnCamera"
    static let ICCameraDeviceCanDeleteOneFile = "ICCameraDeviceCanDeleteOneFile"
    static let ICCameraDeviceCanDeleteAllFiles = "ICCameraDeviceCanDeleteAllFiles"
    static let ICCameraDeviceCanSyncClock = "ICCameraDeviceCanSyncClock"
    static let ICCameraDeviceCanReceiveFile = "ICCameraDeviceCanReceiveFile"
    static let ICCameraDeviceCanAcceptPTPCommands = "ICCameraDeviceCanAcceptPTPCommands"
    static let ICCameraDeviceSupportsHEIF = "ICCameraDeviceSupportsHEIF"
    static let ICDeleteSuccessful = "ICDeleteSuccessful"
    static let ICDeleteCanceled = "ICDeleteCanceled"
    static let ICDeleteFailed = "ICDeleteFailed"
    static let ICDeleteErrorReadOnly = "ICDeleteErrorReadOnly"
    static let ICDeleteErrorFileMissing = "ICDeleteErrorFileMissing"
    static let ICDeleteErrorDeviceMissing = "ICDeleteErrorDeviceMissing"
    static let ICDeleteErrorCanceled = "ICDeleteErrorCanceled"
}

@ObjCConstants
enum ICItemConstants {
    static let ICImageSourceThumbnailMaxPixelSize = "kCGImageSourceThumbnailMaxPixelSize"
    static let ICImageSourceShouldCache = "kCGImageSourceShouldCache"
    static let ICDownloadsDirectoryURL = "ICDownloadsDirectoryURL"
    static let ICSaveAsFilename = "ICSaveAsFilename"
    static let ICSavedFilename = "ICSavedFilename"
    static let ICSavedAncillaryFiles = "ICSavedAncillaryFiles"
    static let ICOverwrite = "ICOverwrite"
    static let ICDeleteAfterSuccessfulDownload = "ICDeleteAfterSuccessfulDownload"
    static let ICDownloadSidecarFiles = "ICDownloadSidecarFiles"
    static let ICTruncateAfterSuccessfulDownload = "ICTruncateAfterSuccessfulDownload"
}
