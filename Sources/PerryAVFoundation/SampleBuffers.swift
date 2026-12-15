import CPerryMedia
import PerryObjCInterop

// Sample buffers made ready, of a block buffer or of an image buffer the
// format description matches; their samples' sizes; the array of their
// samples' attachments, a mutable dictionary each, made when the program
// first asks for it; and CMAttachmentBearer, whose attachments are a pixel
// buffer's own or a sample buffer's, kept as a pixel buffer keeps them. A
// sample buffer's dictionary of attachments of a mode is NULL when it has
// none; a pixel buffer's is empty.

private let requiredParameterMissing: Int32 = -12730
private let invalidMediaFormat: Int32 = -12743

/// (allocator, data buffer, format description, samples, timing entries,
/// timings, size entries, sizes, out): a buffer whose data is ready.
@c(_CMSampleBufferCreateReady)
public func CMSampleBufferCreateReady(_ allocator: UnsafeRawPointer?, _ dataBuffer: UnsafeRawPointer?, _ format: UnsafeMutableRawPointer?,
                                      _ samples: Int, _ timingCount: Int, _ timingArray: UnsafePointer<CMSampleTimingInfo>?,
                                      _ sizeCount: Int, _ sizes: UnsafePointer<Int>?,
                                      _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    CMSampleBufferCreate(allocator, dataBuffer, 1, nil, nil, format, samples, timingCount, timingArray, sizeCount, sizes, out)
}

/// (allocator, image buffer, data ready, make-data-ready callback, its
/// refcon, format description, timing, out): one sample, the image, which
/// the description must describe.
@c(_CMSampleBufferCreateForImageBuffer)
public func CMSampleBufferCreateForImageBuffer(_ allocator: UnsafeRawPointer?, _ imageBuffer: UnsafeMutableRawPointer?, _ dataReady: UInt8,
                                               _ makeDataReady: UnsafeRawPointer?, _ refcon: UnsafeRawPointer?,
                                               _ format: UnsafeMutableRawPointer?, _ timing: UnsafePointer<CMSampleTimingInfo>?,
                                               _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let out, let imageBuffer, let format, let timing else { return requiredParameterMissing }
    guard CMVideoFormatDescriptionMatchesImageBuffer(format, imageBuffer) != 0 else { return invalidMediaFormat }
    out.pointee = SampleBuffer.make(format: format, image: imageBuffer, count: 1, timings: [timing.pointee])
    SampleBuffer.states[out.pointee]?.ready = dataReady != 0
    return 0
}

@c(_CMSampleBufferCreateReadyWithImageBuffer)
public func CMSampleBufferCreateReadyWithImageBuffer(_ allocator: UnsafeRawPointer?, _ imageBuffer: UnsafeMutableRawPointer?,
                                                     _ format: UnsafeMutableRawPointer?, _ timing: UnsafePointer<CMSampleTimingInfo>?,
                                                     _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    CMSampleBufferCreateForImageBuffer(allocator, imageBuffer, 1, nil, nil, format, timing, out)
}

/// (allocator, data buffer, data ready, make-data-ready callback, its
/// refcon, format description, samples, presentation time, packet
/// descriptions, out): audio, each sample a frame lasting one period of
/// the description's sample rate (or, for a format with packets of several
/// frames, one packet). The packet descriptions aren't kept.
@c(_CMAudioSampleBufferCreateWithPacketDescriptions)
public func CMAudioSampleBufferCreateWithPacketDescriptions(_ allocator: UnsafeRawPointer?, _ dataBuffer: UnsafeRawPointer?, _ dataReady: UInt8,
                                                            _ makeDataReady: UnsafeRawPointer?, _ refcon: UnsafeRawPointer?,
                                                            _ format: UnsafeMutableRawPointer?, _ samples: Int, _ time: CMTime,
                                                            _ packets: UnsafeRawPointer?,
                                                            _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let out, let format, samples > 0 else { return requiredParameterMissing }
    guard let stream = CMAudioFormatDescriptionGetStreamBasicDescription(format) else { return invalidMediaFormat }
    // AudioStreamBasicDescription: the rate, then the format ID and flags,
    // bytes per packet and frames per packet.
    let rate = stream.load(as: Double.self)
    let framesPerPacket = max(1, Int(stream.load(fromByteOffset: 20, as: UInt32.self)))
    guard rate > 0 else { return invalidMediaFormat }
    let timescale = Int32(rate.rounded())
    let duration = CMTime(value: Int64(framesPerPacket), timescale: timescale, flags: CMTime.valid, epoch: 0)
    var timing = CMSampleTimingInfo(duration: duration, presentationTimeStamp: time, decodeTimeStamp: .invalid)
    return CMSampleBufferCreate(allocator, dataBuffer, dataReady, makeDataReady, refcon, format, samples, 1, &timing, 0, nil, out)
}

/// The same, its data ready.
@c(_CMAudioSampleBufferCreateReadyWithPacketDescriptions)
public func CMAudioSampleBufferCreateReadyWithPacketDescriptions(_ allocator: UnsafeRawPointer?, _ dataBuffer: UnsafeRawPointer?,
                                                                 _ format: UnsafeMutableRawPointer?, _ samples: Int, _ time: CMTime,
                                                                 _ packets: UnsafeRawPointer?,
                                                                 _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    CMAudioSampleBufferCreateWithPacketDescriptions(allocator, dataBuffer, 1, nil, nil, format, samples, time, packets, out)
}

/// How long the samples last as they are shown, as nothing here trims or
/// retimes samples: every sample's duration, one timing entry standing for
/// each sample.
@c(_CMSampleBufferGetOutputDuration)
public func CMSampleBufferGetOutputDuration(_ buffer: UnsafeMutableRawPointer?) -> CMTime {
    guard let state = SampleBuffer.states[buffer], state.count > 0, let first = state.timings.first else { return .invalid }
    if state.timings.count == 1 {
        return CMTime(value: first.duration.value * Int64(state.count), timescale: first.duration.timescale, flags: first.duration.flags, epoch: 0)
    }
    return state.timings.dropFirst().reduce(first.duration) { CMTimeAdd($0, $1.duration) }
}

/// The sample's size: one size entry stands for every sample.
@c(_CMSampleBufferGetSampleSize)
public func CMSampleBufferGetSampleSize(_ buffer: UnsafeMutableRawPointer?, _ index: Int) -> Int {
    guard let state = SampleBuffer.states[buffer], index >= 0 else { return 0 }
    if state.sizes.count == 1 { return index < max(state.count, 1) ? state.sizes[0] : 0 }
    return state.sizes.indices.contains(index) ? state.sizes[index] : 0
}

@c(_CMSampleBufferGetTotalSampleSize)
public func CMSampleBufferGetTotalSampleSize(_ buffer: UnsafeMutableRawPointer?) -> Int {
    guard let state = SampleBuffer.states[buffer] else { return 0 }
    return state.sizes.count == 1 ? state.sizes[0] * state.count : state.sizes.reduce(0, +)
}

extension NSObject {
    @ObjCMethod("addObject:") func sendAddSampleAttachments(_ object: NSObject)
}

/// The samples' attachments (+0): an array of a mutable dictionary for
/// each sample, made if asked to; else NULL until it is.
@c(_CMSampleBufferGetSampleAttachmentsArray)
public func CMSampleBufferGetSampleAttachmentsArray(_ buffer: UnsafeMutableRawPointer?, _ createIfNecessary: UInt8) -> UnsafeMutableRawPointer? {
    guard let state = SampleBuffer.states[buffer] else { return nil }
    if state.sampleAttachments == nil, createIfNecessary != 0 {
        let array = NSObject(ObjCClass(named: "NSMutableArray").pointer).newInstance()
        for _ in 0..<state.count { array.sendAddSampleAttachments(FormatValues.dictionary()) }
        state.sampleAttachments = array
    }
    return state.sampleAttachments?.objcObject
}

// MARK: - CMAttachmentBearer

private func bearer(_ target: UnsafeMutableRawPointer?) -> (attachments: BufferAttachments, isSampleBuffer: Bool)? {
    if let pixelBuffer = PixelBuffer.states[target] { return (pixelBuffer.attachments, false) }
    if let sampleBuffer = SampleBuffer.states[target] { return (sampleBuffer.attachments, true) }
    return nil
}

@c(_CMSetAttachment)
public func CMSetAttachment(_ target: UnsafeMutableRawPointer?, _ key: UnsafeMutableRawPointer?, _ value: UnsafeMutableRawPointer?,
                            _ mode: UInt32) {
    guard let key, let value else { return }
    bearer(target)?.attachments.set(key, value, mode: mode)
}

/// The value (+0) and the mode it is set in.
@c(_CMGetAttachment)
public func CMGetAttachment(_ target: UnsafeMutableRawPointer?, _ key: UnsafeMutableRawPointer?,
                            _ mode: UnsafeMutablePointer<UInt32>?) -> UnsafeMutableRawPointer? {
    guard let key, let found = bearer(target)?.attachments.value(key) else { return nil }
    mode?.pointee = found.mode
    return found.value
}

@c(_CMRemoveAttachment)
public func CMRemoveAttachment(_ target: UnsafeMutableRawPointer?, _ key: UnsafeMutableRawPointer?) {
    guard let key else { return }
    bearer(target)?.attachments.remove(key)
}

@c(_CMRemoveAllAttachments)
public func CMRemoveAllAttachments(_ target: UnsafeMutableRawPointer?) {
    bearer(target)?.attachments.removeAll()
}

/// A copy (+1) of the mode's attachments: NULL for a sample buffer with none.
@c(_CMCopyDictionaryOfAttachments)
public func CMCopyDictionaryOfAttachments(_ allocator: UnsafeRawPointer?, _ target: UnsafeMutableRawPointer?,
                                          _ mode: UInt32) -> UnsafeMutableRawPointer? {
    guard let (attachments, isSampleBuffer) = bearer(target), let dictionary = attachments.dictionary(mode) else { return nil }
    if isSampleBuffer, dictionary.sendAttachmentCount() == 0 { return nil }
    return dictionary.sendCopyAttachments()
}

@c(_CMSetAttachments)
public func CMSetAttachments(_ target: UnsafeMutableRawPointer?, _ dictionary: UnsafeMutableRawPointer?, _ mode: UInt32) {
    guard let dictionary, let (attachments, _) = bearer(target) else { return }
    let entries = NSObject(dictionary)
    let keys = entries.sendAttachmentKeys()
    for index in 0..<keys.sendAttachmentCount() {
        guard let key = keys.sendAttachmentKey(at: index), let value = entries.sendAttachment(forKey: key) else { continue }
        attachments.set(key, value, mode: mode)
    }
}

@c(_CMPropagateAttachments)
public func CMPropagateAttachments(_ source: UnsafeMutableRawPointer?, _ destination: UnsafeMutableRawPointer?) {
    guard let destination, source != destination, bearer(destination) != nil,
          let propagated = bearer(source)?.attachments.dictionary(1)?.sendCopyAttachments() else { return }
    CMSetAttachments(destination, propagated, 1)
    ObjCRuntime.release(propagated)
}

@ObjCConstants
enum SampleAttachmentConstants {
    static let kCMSampleAttachmentKey_NotSync = "NotSync"
    static let kCMSampleAttachmentKey_PartialSync = "PartialSync"
    static let kCMSampleAttachmentKey_HasRedundantCoding = "HasRedundantCoding"
    static let kCMSampleAttachmentKey_IsDependedOnByOthers = "IsDependedOnByOthers"
    static let kCMSampleAttachmentKey_DependsOnOthers = "DependsOnOthers"
    static let kCMSampleAttachmentKey_EarlierDisplayTimesAllowed = "EarlierDisplayTimesAllowed"
    static let kCMSampleAttachmentKey_DisplayImmediately = "DisplayImmediately"
    static let kCMSampleAttachmentKey_DoNotDisplay = "DoNotDisplay"
    static let kCMSampleAttachmentKey_HEVCTemporalLevelInfo = "HEVCTemporalLevelInfo"
    static let kCMSampleBufferAttachmentKey_ResetDecoderBeforeDecoding = "ResetDecoderBeforeDecoding"
    static let kCMSampleBufferAttachmentKey_DrainAfterDecoding = "DrainAfterDecoding"
    static let kCMSampleBufferAttachmentKey_EndsPreviousSampleDuration = "EndsPreviousSampleDuration"
    static let kCMSampleBufferAttachmentKey_ForceKeyFrame = "ForceKeyFrame"
    static let kCMSampleBufferAttachmentKey_DroppedFrameReason = "DroppedFrameReason"
    static let kCMSampleBufferAttachmentKey_TrimDurationAtStart = "TrimDurationAtStart"
    static let kCMSampleBufferAttachmentKey_FillDiscontinuitiesWithSilence = "FillDiscontinuitiesWithSilence"
}
