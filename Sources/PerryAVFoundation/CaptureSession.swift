import PerryObjCInterop

// Capture sessions on a machine without cameras or microphones
// (Capture.swift has no devices), as macOS has them: a session is
// configured with outputs and its preset, runs and stops, saying so with
// its notifications, and captures nothing, as it has no input to capture
// from. An input of no device isn't made (AVErrorDeviceNotConnected's
// "Cannot Record"), and adding none raises, as on macOS. Video data
// outputs take their settings and delegate; still image outputs take
// theirs, and capturing from a connection they don't have raises. Neither
// has connections: they are made by an input's ports.

@ObjCWrapper("NSException")
class NSException: NSObject {
    @ObjCClassMethod("exceptionWithName:reason:userInfo:") static func make(name: String, reason: String?, userInfo: NSObject?) -> NSException
    @ObjCMethod("raise") func raise()
}

enum CaptureExceptions {
    /// Raises NSInvalidArgumentException, as AVFoundation does.
    static func invalidArgument(_ reason: String) -> Never {
        NSException.make(name: "NSInvalidArgumentException", reason: reason, userInfo: nil).raise()
        fatalError(reason)
    }
}

private let presets: Set<String> = [
    "AVCaptureSessionPresetHigh", "AVCaptureSessionPresetMedium", "AVCaptureSessionPresetLow", "AVCaptureSessionPresetPhoto",
    "AVCaptureSessionPreset320x240", "AVCaptureSessionPreset352x288", "AVCaptureSessionPreset640x480", "AVCaptureSessionPreset960x540",
    "AVCaptureSessionPreset1280x720", "AVCaptureSessionPreset1920x1080", "AVCaptureSessionPreset3840x2160",
    "AVCaptureSessionPresetiFrame960x540", "AVCaptureSessionPresetiFrame1280x720", "AVCaptureSessionPresetInputPriority",
]

@ObjCClass("AVCaptureSession")
open class AVCaptureSession: NSObject {
    var preset = "AVCaptureSessionPresetHigh"
    var running = false
    var outputs: [NSObject] = []

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("sessionPreset") func sessionPreset() -> String { preset }
    @ObjCMethod("setSessionPreset:")
    func setSessionPreset(_ value: String?) {
        guard let value, presets.contains(value) else {
            CaptureExceptions.invalidArgument("*** -[AVCaptureSession setSessionPreset:] Unsupported preset \(value ?? "(null)")")
        }
        preset = value
    }
    @ObjCMethod("canSetSessionPreset:") func canSetSessionPreset(_ value: String?) -> Bool { value.map(presets.contains) ?? false }

    @ObjCMethod("inputs") func inputs() -> NSObject { Arrays.of([]) }
    @ObjCMethod("outputs") func sessionOutputs() -> NSObject { Arrays.of(outputs) }

    /// There is no device, so there is no input to add.
    @ObjCMethod("canAddInput:") func canAddInput(_ input: NSObject?) -> Bool { false }
    @ObjCMethod("addInput:")
    func addInput(_ input: NSObject?) {
        CaptureExceptions.invalidArgument("*** -[AVCaptureSession addInput:] Cannot add input to capture session")
    }
    @ObjCMethod("removeInput:") func removeInput(_ input: NSObject?) {}

    @ObjCMethod("canAddOutput:")
    func canAddOutput(_ output: NSObject?) -> Bool {
        guard let output else { return false }
        return !outputs.contains { $0.objcObject == output.objcObject }
    }
    @ObjCMethod("addOutput:")
    func addOutput(_ output: NSObject?) {
        guard let output, canAddOutput(output) else {
            CaptureExceptions.invalidArgument("*** -[AVCaptureSession addOutput:] Cannot add output to capture session")
        }
        outputs.append(output)
    }
    @ObjCMethod("removeOutput:")
    func removeOutput(_ output: NSObject?) { outputs.removeAll { $0.objcObject == output?.objcObject } }

    @ObjCMethod("connections") func connections() -> NSObject { Arrays.of([]) }
    @ObjCMethod("beginConfiguration") func beginConfiguration() {}
    @ObjCMethod("commitConfiguration") func commitConfiguration() {}

    @ObjCMethod("isRunning") func isRunning() -> Bool { running }
    @ObjCMethod("isInterrupted") func isInterrupted() -> Bool { false }

    @ObjCMethod("startRunning")
    func startRunning() {
        guard !running else { return }
        running = true
        NSNotificationCenter.defaultCenter().post(name: CaptureConstants.AVCaptureSessionDidStartRunningNotification, object: self, userInfo: nil)
    }

    @ObjCMethod("stopRunning")
    func stopRunning() {
        guard running else { return }
        running = false
        NSNotificationCenter.defaultCenter().post(name: CaptureConstants.AVCaptureSessionDidStopRunningNotification, object: self, userInfo: nil)
    }
}

@ObjCClass("AVCaptureInput")
open class AVCaptureInput: NSObject {
    @ObjCMethod("ports") func ports() -> NSObject { Arrays.of([]) }
}

@ObjCClass("AVCaptureDeviceInput")
open class AVCaptureDeviceInput: AVCaptureInput {
    /// AVErrorDeviceNotConnected's "Cannot Record", +0.
    static func cannotRecord() -> NSObject? {
        let info = FormatValues.dictionary()
        info.sendSetFormatString("Cannot Record", forKey: "NSLocalizedDescription")
        info.sendSetFormatString("Try recording again.", forKey: "NSLocalizedRecoverySuggestion")
        return NSObject(ObjCClass(named: "NSError").pointer).sendError(domain: "AVFoundationErrorDomain", code: -11814, userInfo: info)
    }

    /// No input: there is no device to make one of.
    @ObjCClassMethod("deviceInputWithDevice:error:")
    static func deviceInput(device: NSObject?, error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> NSObject? {
        error?.pointee = cannotRecord()?.objcObject
        return nil
    }

    @ObjCMethod("initWithDevice:error:")
    func initialize(device: NSObject?, error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> NSObject? {
        error?.pointee = AVCaptureDeviceInput.cannotRecord()?.objcObject
        return nil
    }

    @ObjCMethod("device") func device() -> NSObject? { nil }
}

@ObjCClass("AVCaptureOutput")
open class AVCaptureOutput: NSObject {
    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("connections") func connections() -> NSObject { Arrays.of([]) }
    @ObjCMethod("connectionWithMediaType:") func connection(mediaType: NSObject?) -> NSObject? { nil }
}

/// kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, 2vuy, yuvs, 420f, 32ARGB and 32BGRA, as macOS lists them.
private let videoFormats: [Int32] = [846_624_121, 2_037_741_171, 875_704_438, 875_704_422, 32, 1_111_970_369]

@ObjCClass("AVCaptureVideoDataOutput")
open class AVCaptureVideoDataOutput: AVCaptureOutput {
    var settings: NSObject?
    var discardsLate = true
    var delegate: NSObject?
    var queue: UnsafeMutableRawPointer?

    @ObjCMethod("init")
    public required init() { super.init() }

    @ObjCMethod("videoSettings") func videoSettings() -> NSObject? { settings }
    @ObjCMethod("setVideoSettings:") func setVideoSettings(_ value: NSObject?) { settings = value }
    @ObjCMethod("alwaysDiscardsLateVideoFrames") func alwaysDiscardsLateVideoFrames() -> Bool { discardsLate }
    @ObjCMethod("setAlwaysDiscardsLateVideoFrames:") func setAlwaysDiscardsLateVideoFrames(_ value: Bool) { discardsLate = value }
    @ObjCMethod("availableVideoCVPixelFormatTypes")
    func availableVideoCVPixelFormatTypes() -> NSObject { Arrays.of(videoFormats.map { FormatValues.number(Int($0)) }) }
    @ObjCMethod("availableVideoCodecTypes") func availableVideoCodecTypes() -> NSObject { Arrays.of([]) }

    /// The delegate is kept, as macOS keeps it, weakly in effect: it is
    /// never called, as no frames come.
    @ObjCMethod("setSampleBufferDelegate:queue:")
    func setSampleBufferDelegate(_ value: NSObject?, queue: UnsafeMutableRawPointer?) {
        (delegate, self.queue) = (value, queue)
    }
    @ObjCMethod("sampleBufferDelegate") func sampleBufferDelegate() -> NSObject? { delegate }
    @ObjCMethod("sampleBufferCallbackQueue") func sampleBufferCallbackQueue() -> UnsafeMutableRawPointer? { queue }
}

/// kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, 2vuy, 32ARGB and 32BGRA.
private let stillFormats: [Int32] = [846_624_121, 2_037_741_171, 32, 1_111_970_369]

@ObjCClass("AVCaptureStillImageOutput")
open class AVCaptureStillImageOutput: AVCaptureOutput {
    var settings: NSObject?

    @ObjCMethod("init")
    public required init() { super.init() }

    /// JPEG unless set.
    @ObjCMethod("outputSettings")
    func outputSettings() -> NSObject? {
        if let settings { return settings }
        let jpeg = FormatValues.dictionary()
        jpeg.sendSetFormatString("jpeg", forKey: "AVVideoCodecKey")
        return jpeg
    }
    @ObjCMethod("setOutputSettings:") func setOutputSettings(_ value: NSObject?) { settings = value }
    @ObjCMethod("availableImageDataCVPixelFormatTypes")
    func availableImageDataCVPixelFormatTypes() -> NSObject { Arrays.of(stillFormats.map { FormatValues.number(Int($0)) }) }
    @ObjCMethod("availableImageDataCodecTypes")
    func availableImageDataCodecTypes() -> NSObject { Arrays.of([NSObject(objCReturnValue: "jpeg".objCReturnValue())]) }
    @ObjCMethod("isCapturingStillImage") func isCapturingStillImage() -> Bool { false }

    /// There is no connection to capture from.
    @ObjCMethod("captureStillImageAsynchronouslyFromConnection:completionHandler:")
    func captureStillImage(from connection: NSObject?, completionHandler: ObjCBlock?) {
        CaptureExceptions.invalidArgument(
            "*** -[AVCaptureStillImageOutput captureStillImageAsynchronouslyFromConnection:completionHandler:] Inactive/invalid connection passed")
    }

    /// There is never a sample buffer of a still image to give.
    @ObjCClassMethod("jpegStillImageNSDataRepresentation:")
    static func jpegStillImageNSDataRepresentation(_ buffer: UnsafeMutableRawPointer?) -> NSObject? {
        CaptureExceptions.invalidArgument("*** +[AVCaptureStillImageOutput jpegStillImageNSDataRepresentation:] NULL sample buffer")
    }
}

@ObjCConstants
enum CaptureConstants {
    static let AVCaptureSessionErrorKey = "AVCaptureSessionErrorKey"
    static let AVCaptureSessionRuntimeErrorNotification = "AVCaptureSessionRuntimeErrorNotification"
    static let AVCaptureSessionDidStartRunningNotification = "AVCaptureSessionDidStartRunningNotification"
    static let AVCaptureSessionDidStopRunningNotification = "AVCaptureSessionDidStopRunningNotification"
    static let AVCaptureSessionWasInterruptedNotification = "AVCaptureSessionWasInterruptedNotification"
    static let AVCaptureSessionInterruptionEndedNotification = "AVCaptureSessionInterruptionEndedNotification"
    static let AVCaptureSessionPresetHigh = "AVCaptureSessionPresetHigh"
    static let AVCaptureSessionPresetMedium = "AVCaptureSessionPresetMedium"
    static let AVCaptureSessionPresetLow = "AVCaptureSessionPresetLow"
    static let AVCaptureSessionPresetPhoto = "AVCaptureSessionPresetPhoto"
    static let AVCaptureSessionPreset320x240 = "AVCaptureSessionPreset320x240"
    static let AVCaptureSessionPreset352x288 = "AVCaptureSessionPreset352x288"
    static let AVCaptureSessionPreset640x480 = "AVCaptureSessionPreset640x480"
    static let AVCaptureSessionPreset960x540 = "AVCaptureSessionPreset960x540"
    static let AVCaptureSessionPreset1280x720 = "AVCaptureSessionPreset1280x720"
    static let AVCaptureSessionPreset1920x1080 = "AVCaptureSessionPreset1920x1080"
    static let AVCaptureSessionPreset3840x2160 = "AVCaptureSessionPreset3840x2160"
    static let AVVideoScalingModeFit = "AVVideoScalingModeFit"
    static let AVVideoScalingModeResize = "AVVideoScalingModeResize"
    static let AVVideoScalingModeResizeAspect = "AVVideoScalingModeResizeAspect"
    static let AVVideoScalingModeResizeAspectFill = "AVVideoScalingModeResizeAspectFill"
}
