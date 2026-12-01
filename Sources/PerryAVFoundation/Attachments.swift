import PerryObjCInterop

// A CVBuffer's attachments, as Darwin keeps them: a mutable dictionary for
// each mode, kCVAttachmentMode_ShouldNotPropagate's and ShouldPropagate's,
// which CVBufferGetAttachments hands out as they are, so a dictionary the
// program holds sees later changes. A key is in one of them: set in the
// other mode, it moves. A NULL value is not set. Propagating copies the
// source's propagated attachments into the destination's. And the keys and
// values the attachments of an image buffer are described with, with
// Darwin's values.
//
// Pixel buffers have attachments; other buffers, a texture cache's
// textures, have none.

/// kCVAttachmentMode_ShouldNotPropagate and ShouldPropagate.
private let attachmentModes = 0...1

final class BufferAttachments: @unchecked Sendable {
    private let lock = Lock()
    private var dictionaries: [NSObject?] = [nil, nil]

    /// The mode's dictionary, made when first asked for; nil for a mode
    /// that isn't one.
    func dictionary(_ mode: UInt32) -> NSObject? {
        guard attachmentModes.contains(Int(mode)) else { return nil }
        return lock.withLock {
            if let dictionary = dictionaries[Int(mode)] { return dictionary }
            let dictionary = NSObject(ObjCClass(named: "NSMutableDictionary").pointer).newInstance()
            dictionaries[Int(mode)] = dictionary
            return dictionary
        }
    }

    /// The value (+0) and the mode it is set in.
    func value(_ key: UnsafeMutableRawPointer) -> (value: UnsafeMutableRawPointer, mode: UInt32)? {
        lock.withLock {
            for mode in attachmentModes {
                if let value = dictionaries[mode]?.sendAttachment(forKey: key) { return (value, UInt32(mode)) }
            }
            return nil
        }
    }

    func set(_ key: UnsafeMutableRawPointer, _ value: UnsafeMutableRawPointer, mode: UInt32) {
        lock.withLock {
            guard let dictionary = dictionary(mode) else { return }
            for other in attachmentModes where other != Int(mode) {
                dictionaries[other]?.sendRemoveAttachment(forKey: key)
            }
            dictionary.sendSetAttachment(value, forKey: key)
        }
    }

    func remove(_ key: UnsafeMutableRawPointer) {
        lock.withLock {
            for dictionary in dictionaries { dictionary?.sendRemoveAttachment(forKey: key) }
        }
    }

    func removeAll() {
        lock.withLock {
            for dictionary in dictionaries { dictionary?.sendRemoveAllAttachments() }
        }
    }
}

extension NSObject {
    @ObjCMethod("objectForKey:") func sendAttachment(forKey key: UnsafeMutableRawPointer) -> UnsafeMutableRawPointer?
    @ObjCMethod("setObject:forKey:") func sendSetAttachment(_ value: UnsafeMutableRawPointer, forKey key: UnsafeMutableRawPointer)
    @ObjCMethod("removeObjectForKey:") func sendRemoveAttachment(forKey key: UnsafeMutableRawPointer)
    @ObjCMethod("removeAllObjects") func sendRemoveAllAttachments()
    @ObjCMethod("addEntriesFromDictionary:") func sendAddAttachments(from dictionary: UnsafeMutableRawPointer)
    @ObjCMethod("copy") func sendCopyAttachments() -> UnsafeMutableRawPointer?
}

private func attachments(_ buffer: UnsafeMutableRawPointer?) -> BufferAttachments? {
    PixelBuffer.states[buffer]?.attachments
}

/// The value (+0), and the mode it is set in; NULL, the mode untouched, when
/// there is none.
@c(_CVBufferGetAttachment)
public func CVBufferGetAttachment(_ buffer: UnsafeMutableRawPointer?, _ key: UnsafeMutableRawPointer?,
                                  _ mode: UnsafeMutablePointer<UInt32>?) -> UnsafeMutableRawPointer? {
    guard let key, let found = attachments(buffer)?.value(key) else { return nil }
    mode?.pointee = found.mode
    return found.value
}

/// The value (+1), as CVBufferGetAttachment finds it.
@c(_CVBufferCopyAttachment)
public func CVBufferCopyAttachment(_ buffer: UnsafeMutableRawPointer?, _ key: UnsafeMutableRawPointer?,
                                   _ mode: UnsafeMutablePointer<UInt32>?) -> UnsafeMutableRawPointer? {
    CVBufferGetAttachment(buffer, key, mode).flatMap { ObjCRuntime.retain($0) }
}

@c(_CVBufferHasAttachment)
public func CVBufferHasAttachment(_ buffer: UnsafeMutableRawPointer?, _ key: UnsafeMutableRawPointer?) -> UInt8 {
    guard let key else { return 0 }
    return attachments(buffer)?.value(key) == nil ? 0 : 1
}

@c(_CVBufferSetAttachment)
public func CVBufferSetAttachment(_ buffer: UnsafeMutableRawPointer?, _ key: UnsafeMutableRawPointer?,
                                  _ value: UnsafeMutableRawPointer?, _ mode: UInt32) {
    guard let key, let value else { return }
    attachments(buffer)?.set(key, value, mode: mode)
}

@c(_CVBufferRemoveAttachment)
public func CVBufferRemoveAttachment(_ buffer: UnsafeMutableRawPointer?, _ key: UnsafeMutableRawPointer?) {
    guard let key else { return }
    attachments(buffer)?.remove(key)
}

@c(_CVBufferRemoveAllAttachments)
public func CVBufferRemoveAllAttachments(_ buffer: UnsafeMutableRawPointer?) {
    attachments(buffer)?.removeAll()
}

/// The mode's attachments (+0): the buffer's own dictionary, empty when
/// none are set.
@c(_CVBufferGetAttachments)
public func CVBufferGetAttachments(_ buffer: UnsafeMutableRawPointer?, _ mode: UInt32) -> UnsafeMutableRawPointer? {
    attachments(buffer)?.dictionary(mode)?.objcObject
}

/// A copy (+1) of the mode's attachments.
@c(_CVBufferCopyAttachments)
public func CVBufferCopyAttachments(_ buffer: UnsafeMutableRawPointer?, _ mode: UInt32) -> UnsafeMutableRawPointer? {
    attachments(buffer)?.dictionary(mode)?.sendCopyAttachments()
}

/// Each attachment of the dictionary, set in the mode.
@c(_CVBufferSetAttachments)
public func CVBufferSetAttachments(_ buffer: UnsafeMutableRawPointer?, _ dictionary: UnsafeMutableRawPointer?, _ mode: UInt32) {
    guard let dictionary, let attachments = attachments(buffer) else { return }
    let entries = NSObject(dictionary)
    let keys = entries.sendAttachmentKeys()
    for index in 0..<keys.sendAttachmentCount() {
        guard let key = keys.sendAttachmentKey(at: index), let value = entries.sendAttachment(forKey: key) else { continue }
        attachments.set(key, value, mode: mode)
    }
}

extension NSObject {
    @ObjCMethod("allKeys") func sendAttachmentKeys() -> NSObject
    @ObjCMethod("count") func sendAttachmentCount() -> UInt
    @ObjCMethod("objectAtIndex:") func sendAttachmentKey(at index: UInt) -> UnsafeMutableRawPointer?
}

/// The source's propagated attachments, set on the destination too.
@c(_CVBufferPropagateAttachments)
public func CVBufferPropagateAttachments(_ source: UnsafeMutableRawPointer?, _ destination: UnsafeMutableRawPointer?) {
    guard let destination, source != destination, attachments(destination) != nil,
          let propagated = attachments(source)?.dictionary(1)?.sendCopyAttachments() else { return }
    CVBufferSetAttachments(destination, propagated, 1)
    ObjCRuntime.release(propagated)
}

@ObjCConstants
enum ImageBufferAttachments {
    static let kCVBufferPropagatedAttachmentsKey = "PropagatedAttachments"
    static let kCVBufferNonPropagatedAttachmentsKey = "NonPropagatedAttachments"

    static let kCVImageBufferCGColorSpaceKey = "CGColorSpace"
    static let kCVImageBufferICCProfileKey = "CVImageBufferICCProfile"
    static let kCVImageBufferPixelAspectRatioKey = "CVPixelAspectRatio"
    static let kCVImageBufferCleanApertureKey = "CVCleanAperture"
    static let kCVImageBufferPreferredCleanApertureKey = "CVPreferredCleanAperture"
    static let kCVImageBufferCleanApertureWidthKey = "Width"
    static let kCVImageBufferCleanApertureHeightKey = "Height"
    static let kCVImageBufferCleanApertureHorizontalOffsetKey = "HorizontalOffset"
    static let kCVImageBufferCleanApertureVerticalOffsetKey = "VerticalOffset"
    static let kCVImageBufferPixelAspectRatioHorizontalSpacingKey = "HorizontalSpacing"
    static let kCVImageBufferPixelAspectRatioVerticalSpacingKey = "VerticalSpacing"
    static let kCVImageBufferDisplayDimensionsKey = "CVDisplayDimensions"
    static let kCVImageBufferFieldCountKey = "CVFieldCount"
    static let kCVImageBufferFieldDetailKey = "CVFieldDetail"
    static let kCVImageBufferFieldDetailTemporalTopFirst = "TemporalTopFirst"
    static let kCVImageBufferFieldDetailTemporalBottomFirst = "TemporalBottomFirst"
    static let kCVImageBufferFieldDetailSpatialFirstLineEarly = "SpatialFirstLineEarly"
    static let kCVImageBufferFieldDetailSpatialFirstLineLate = "SpatialFirstLineLate"
    static let kCVImageBufferChromaSubsamplingKey = "CVImageBufferChromaSubsampling"
    static let kCVImageBufferChromaSubsampling_420 = "4:2:0"
    static let kCVImageBufferChromaSubsampling_422 = "4:2:2"
    static let kCVImageBufferChromaSubsampling_411 = "4:1:1"
    static let kCVImageBufferAlphaChannelIsOpaque = "AlphaChannelIsOpaque"
    static let kCVImageBufferGammaLevelKey = "CVImageBufferGammaLevel"
    static let kCVImageBufferContentLightLevelInfoKey = "ContentLightLevelInfo"
    static let kCVImageBufferMasteringDisplayColorVolumeKey = "MasteringDisplayColorVolume"
    static let kCVImageBufferAmbientViewingEnvironmentKey = "AmbientViewingEnvironment"

    static let kCVImageBufferColorPrimariesKey = "CVImageBufferColorPrimaries"
    static let kCVImageBufferColorPrimaries_ITU_R_709_2 = "ITU_R_709_2"
    static let kCVImageBufferColorPrimaries_EBU_3213 = "EBU_3213"
    static let kCVImageBufferColorPrimaries_SMPTE_C = "SMPTE_C"
    static let kCVImageBufferColorPrimaries_P22 = "P22"
    static let kCVImageBufferColorPrimaries_DCI_P3 = "DCI_P3"
    static let kCVImageBufferColorPrimaries_P3_D65 = "P3_D65"
    static let kCVImageBufferColorPrimaries_ITU_R_2020 = "ITU_R_2020"

    static let kCVImageBufferTransferFunctionKey = "CVImageBufferTransferFunction"
    static let kCVImageBufferTransferFunction_ITU_R_709_2 = "ITU_R_709_2"
    static let kCVImageBufferTransferFunction_SMPTE_240M_1995 = "SMPTE_240M_1995"
    static let kCVImageBufferTransferFunction_UseGamma = "UseGamma"
    static let kCVImageBufferTransferFunction_ITU_R_2020 = "ITU_R_2020"
    static let kCVImageBufferTransferFunction_SMPTE_ST_428_1 = "SMPTE_ST_428_1"
    static let kCVImageBufferTransferFunction_SMPTE_ST_2084_PQ = "SMPTE_ST_2084_PQ"
    static let kCVImageBufferTransferFunction_ITU_R_2100_HLG = "ITU_R_2100_HLG"
    static let kCVImageBufferTransferFunction_Linear = "Linear"
    static let kCVImageBufferTransferFunction_sRGB = "IEC_sRGB"

    static let kCVImageBufferYCbCrMatrixKey = "CVImageBufferYCbCrMatrix"
    static let kCVImageBufferYCbCrMatrix_ITU_R_709_2 = "ITU_R_709_2"
    static let kCVImageBufferYCbCrMatrix_ITU_R_601_4 = "ITU_R_601_4"
    static let kCVImageBufferYCbCrMatrix_SMPTE_240M_1995 = "SMPTE_240M_1995"
    static let kCVImageBufferYCbCrMatrix_ITU_R_2020 = "ITU_R_2020"
}
