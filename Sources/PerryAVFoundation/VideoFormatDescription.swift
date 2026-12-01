import CPerryGeometry
import PerryObjCInterop

// Video format descriptions, as Darwin makes them: of a codec and size
// with the program's extensions; of a pixel buffer, whose format and size
// they are, with the attachments of it that describe images, its row bytes
// and version 2; and of H.264 parameter sets, whose sequence parameter set
// gives the size, the fields, the chroma siting, the range and the colors,
// with the sets kept as an avcC atom. And the clean aperture, a rectangle
// of the clean aperture extension's size centered in the picture and moved
// by its offsets.

private let invalidParameter: Int32 = -12710
private let valueNotAvailable: Int32 = -12712
/// 'avc1'.
private let h264: UInt32 = 0x6176_6331

extension NSObject {
    @ObjCMethod("setObject:forKey:") func sendSetFormatValue(_ value: NSObject, forKey key: String)
    @ObjCMethod("setObject:forKey:") func sendSetFormatString(_ value: String, forKey key: String)
    @ObjCMethod("objectForKey:") func sendFormatValue(forKey key: String) -> NSObject?
    @ObjCMethod("numberWithInt:") func sendFormatNumber(int value: Int32) -> NSObject
    @ObjCMethod("numberWithBool:") func sendFormatNumber(bool value: Bool) -> NSObject
    @ObjCMethod("dataWithBytes:length:") func sendFormatData(bytes: UnsafeRawPointer?, length: UInt) -> NSObject
    @ObjCMethod("doubleValue") func sendFormatDouble() -> Double
    @ObjCMethod("copy") func sendFormatCopy() -> UnsafeMutableRawPointer?
}

/// Foundation's values, for the extensions made here.
enum FormatValues {
    static func dictionary() -> NSObject { NSObject(ObjCClass(named: "NSMutableDictionary").pointer).newInstance() }
    static func number(_ value: Int) -> NSObject { NSObject(ObjCClass(named: "NSNumber").pointer).sendFormatNumber(int: Int32(value)) }
    static func boolean(_ value: Bool) -> NSObject { NSObject(ObjCClass(named: "NSNumber").pointer).sendFormatNumber(bool: value) }
    static func data(_ bytes: [UInt8]) -> NSObject {
        bytes.withUnsafeBytes { NSObject(ObjCClass(named: "NSData").pointer).sendFormatData(bytes: $0.baseAddress, length: UInt($0.count)) }
    }
    /// An immutable copy of a dictionary the program gave.
    static func copy(_ dictionary: UnsafeMutableRawPointer?) -> NSObject? {
        guard let dictionary, let copy = NSObject(dictionary).sendFormatCopy() else { return nil }
        return NSObject(objCOwned: copy)
    }
}

private func makeVideoDescription(_ state: FormatDescriptionState) -> UnsafeMutableRawPointer? {
    let description = NSObject(FormatDescription.objCClass.pointer).newInstance()
    FormatDescription.states.set(description.objcObject, state)
    return description.objCOwnedReturnValue()
}

@c(_CMVideoFormatDescriptionCreate)
public func CMVideoFormatDescriptionCreate(_ allocator: UnsafeRawPointer?, _ codecType: UInt32, _ width: Int32, _ height: Int32,
                                           _ extensions: UnsafeMutableRawPointer?,
                                           _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let out else { return invalidParameter }
    let state = FormatDescriptionState()
    (state.subType, state.width, state.height) = (codecType, Int(width), Int(height))
    state.extensions = FormatValues.copy(extensions)
    out.pointee = makeVideoDescription(state)
    return 0
}

/// The attachments of a pixel buffer a description of it keeps.
private let imageDescriptionKeys = [
    "CVImageBufferColorPrimaries", "CVImageBufferTransferFunction", "CVImageBufferYCbCrMatrix", "CVImageBufferGammaLevel",
    "CVCleanAperture", "CVPixelAspectRatio", "CVFieldCount", "CVFieldDetail", "CVImageBufferChromaLocationTopField",
    "CVImageBufferChromaLocationBottomField", "CVImageBufferICCProfile", "ContentLightLevelInfo", "MasteringDisplayColorVolume",
    "AmbientViewingEnvironment",
]

@c(_CMVideoFormatDescriptionCreateForImageBuffer)
public func CMVideoFormatDescriptionCreateForImageBuffer(_ allocator: UnsafeRawPointer?, _ imageBuffer: UnsafeMutableRawPointer?,
                                                         _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let out, let buffer = PixelBuffer.states[imageBuffer] else { return invalidParameter }
    let state = FormatDescriptionState()
    (state.subType, state.width, state.height) = (buffer.format, buffer.width, buffer.height)
    let extensions = FormatValues.dictionary()
    for key in imageDescriptionKeys {
        let found = CVBufferGetAttachment(imageBuffer, key.objCArgument(), nil)
        if let found { extensions.sendSetFormatValue(NSObject(found), forKey: key) }
    }
    extensions.sendSetFormatValue(FormatValues.number(buffer.rowBytes), forKey: "CVBytesPerRow")
    extensions.sendSetFormatValue(FormatValues.number(2), forKey: "Version")
    state.extensions = extensions
    out.pointee = makeVideoDescription(state)
    return 0
}

/// Whether the description is of the buffer's format and size.
@c(_CMVideoFormatDescriptionMatchesImageBuffer)
public func CMVideoFormatDescriptionMatchesImageBuffer(_ description: UnsafeMutableRawPointer?, _ imageBuffer: UnsafeMutableRawPointer?) -> UInt8 {
    guard let state = FormatDescription.states[description], let buffer = PixelBuffer.states[imageBuffer] else { return 0 }
    return state.subType == buffer.format && state.width == buffer.width && state.height == buffer.height ? 1 : 0
}

// MARK: - H.264

@c(_CMVideoFormatDescriptionCreateFromH264ParameterSets)
public func CMVideoFormatDescriptionCreateFromH264ParameterSets(_ allocator: UnsafeRawPointer?, _ count: Int,
                                                                _ pointers: UnsafePointer<UnsafePointer<UInt8>?>?,
                                                                _ sizes: UnsafePointer<Int>?, _ nalUnitHeaderLength: Int32,
                                                                _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let out, let pointers, let sizes, count > 0 else { return invalidParameter }
    var sets: [[UInt8]] = []
    for index in 0..<count {
        guard let pointer = pointers[index], sizes[index] > 0 else { return invalidParameter }
        sets.append(Array(UnsafeBufferPointer(start: pointer, count: sizes[index])))
    }
    // The sequence parameter sets first, then the picture ones.
    guard sets[0][0] & 0x1F == 7 else { return invalidParameter }
    let sequenceSets = sets.prefix { $0[0] & 0x1F == 7 }
    let pictureSets = sets.dropFirst(sequenceSets.count)
    guard !pictureSets.isEmpty, pictureSets.allSatisfy({ $0[0] & 0x1F == 8 }) else { return valueNotAvailable }
    guard [1, 2, 4].contains(nalUnitHeaderLength) else { return valueNotAvailable }
    guard let sps = SequenceParameterSet(sets[0]) else { return invalidParameter }

    let state = FormatDescriptionState()
    (state.subType, state.width, state.height) = (h264, sps.width, sps.height)
    state.parameterSets = sets.map { set in
        let copy = UnsafeMutableRawBufferPointer.allocate(byteCount: set.count, alignment: 1)
        copy.copyBytes(from: set)
        return copy
    }
    state.nalUnitHeaderLength = Int(nalUnitHeaderLength)

    // avcC, as ISO/IEC 14496-15 lays it out.
    var avcC: [UInt8] = [1, sps.profile, sps.compatibility, sps.level, 0xFC | UInt8(nalUnitHeaderLength - 1), 0xE0 | UInt8(sequenceSets.count)]
    for set in sequenceSets { avcC += [UInt8(set.count >> 8), UInt8(set.count & 0xFF)] + set }
    avcC.append(UInt8(pictureSets.count))
    for set in pictureSets { avcC += [UInt8(set.count >> 8), UInt8(set.count & 0xFF)] + set }
    if [100, 110, 122, 144].contains(sps.profile) {
        avcC += [0xFC | UInt8(sps.chromaFormat & 3), 0xF8 | UInt8((sps.bitDepthLuma - 8) & 7), 0xF8 | UInt8((sps.bitDepthChroma - 8) & 7), 0]
    }

    let extensions = FormatValues.dictionary()
    let atoms = FormatValues.dictionary()
    atoms.sendSetFormatValue(FormatValues.data(avcC), forKey: "avcC")
    extensions.sendSetFormatValue(atoms, forKey: "SampleDescriptionExtensionAtoms")
    extensions.sendSetFormatValue(FormatValues.number(sps.frameMBsOnly ? 1 : 2), forKey: "CVFieldCount")
    extensions.sendSetFormatString(sps.chromaLocationTop, forKey: "CVImageBufferChromaLocationTopField")
    extensions.sendSetFormatString(sps.chromaLocationBottom, forKey: "CVImageBufferChromaLocationBottomField")
    extensions.sendSetFormatValue(FormatValues.boolean(sps.fullRange), forKey: "FullRangeVideo")
    if let (horizontal, vertical) = sps.pixelAspectRatio {
        let ratio = FormatValues.dictionary()
        ratio.sendSetFormatValue(FormatValues.number(horizontal), forKey: "HorizontalSpacing")
        ratio.sendSetFormatValue(FormatValues.number(vertical), forKey: "VerticalSpacing")
        extensions.sendSetFormatValue(ratio, forKey: "CVPixelAspectRatio")
    }
    if let primaries = sps.colorPrimaries { extensions.sendSetFormatString(primaries, forKey: "CVImageBufferColorPrimaries") }
    if let transfer = sps.transferFunction { extensions.sendSetFormatString(transfer, forKey: "CVImageBufferTransferFunction") }
    if let matrix = sps.matrix { extensions.sendSetFormatString(matrix, forKey: "CVImageBufferYCbCrMatrix") }
    state.extensions = extensions
    out.pointee = makeVideoDescription(state)
    return 0
}

/// The parameter set at the index, of those the description was made
/// from, which it keeps; and how many there are, and the NAL units' length
/// field size.
@c(_CMVideoFormatDescriptionGetH264ParameterSetAtIndex)
public func CMVideoFormatDescriptionGetH264ParameterSetAtIndex(_ description: UnsafeMutableRawPointer?, _ index: Int,
                                                               _ pointer: UnsafeMutablePointer<UnsafeRawPointer?>?,
                                                               _ size: UnsafeMutablePointer<Int>?, _ count: UnsafeMutablePointer<Int>?,
                                                               _ nalUnitHeaderLength: UnsafeMutablePointer<Int32>?) -> Int32 {
    guard let state = FormatDescription.states[description], state.subType == h264, !state.parameterSets.isEmpty else { return invalidParameter }
    count?.pointee = state.parameterSets.count
    nalUnitHeaderLength?.pointee = Int32(state.nalUnitHeaderLength)
    guard pointer != nil || size != nil else { return 0 }
    guard state.parameterSets.indices.contains(index) else { return valueNotAvailable }
    pointer?.pointee = UnsafeRawPointer(state.parameterSets[index].baseAddress)
    size?.pointee = state.parameterSets[index].count
    return 0
}

/// A sequence parameter set, as far as a description needs it (ITU-T H.264 7.3.2.1).
struct SequenceParameterSet {
    var profile: UInt8 = 0, compatibility: UInt8 = 0, level: UInt8 = 0
    var chromaFormat = 1, bitDepthLuma = 8, bitDepthChroma = 8
    var frameMBsOnly = true
    var width = 0, height = 0
    var pixelAspectRatio: (Int, Int)?
    var fullRange = false
    var colorPrimaries: String?, transferFunction: String?, matrix: String?
    var chromaLocationTop = "Left", chromaLocationBottom = "Left"

    init?(_ nal: [UInt8]) {
        // The payload, without the header and emulation prevention bytes.
        var payload: [UInt8] = []
        var zeros = 0
        for byte in nal.dropFirst() {
            if zeros >= 2, byte == 3 { zeros = 0; continue }
            zeros = byte == 0 ? zeros + 1 : 0
            payload.append(byte)
        }
        var bits = BitReader(payload)
        guard let profile = bits.bits(8), let compatibility = bits.bits(8), let level = bits.bits(8), bits.ue() != nil else { return nil }
        (self.profile, self.compatibility, self.level) = (UInt8(profile), UInt8(compatibility), UInt8(level))
        if [100, 110, 122, 244, 44, 83, 86, 118, 128, 138, 139, 134, 135].contains(profile) {
            guard let chroma = bits.ue() else { return nil }
            chromaFormat = chroma
            if chroma == 3 { _ = bits.bits(1) }
            guard let luma = bits.ue(), let chromaDepth = bits.ue() else { return nil }
            (bitDepthLuma, bitDepthChroma) = (luma + 8, chromaDepth + 8)
            _ = bits.bits(1)
            if bits.bits(1) == 1 {
                for list in 0..<(chroma == 3 ? 12 : 8) where bits.bits(1) == 1 {
                    var last = 8, next = 8
                    for _ in 0..<(list < 6 ? 16 : 64) where next != 0 {
                        guard let delta = bits.se() else { return nil }
                        next = (last + delta + 256) % 256
                        last = next == 0 ? last : next
                    }
                }
            }
        }
        guard bits.ue() != nil, let orderType = bits.ue() else { return nil }
        if orderType == 0 {
            _ = bits.ue()
        } else if orderType == 1 {
            _ = bits.bits(1); _ = bits.se(); _ = bits.se()
            for _ in 0..<(bits.ue() ?? 0) { _ = bits.se() }
        }
        _ = bits.ue(); _ = bits.bits(1)
        guard let widthMBs = bits.ue(), let heightUnits = bits.ue(), let frameMBsOnly = bits.bits(1) else { return nil }
        self.frameMBsOnly = frameMBsOnly == 1
        if !self.frameMBsOnly { _ = bits.bits(1) }
        _ = bits.bits(1)
        var crop = (left: 0, right: 0, top: 0, bottom: 0)
        if bits.bits(1) == 1 {
            guard let left = bits.ue(), let right = bits.ue(), let top = bits.ue(), let bottom = bits.ue() else { return nil }
            crop = (left, right, top, bottom)
        }
        let fieldFactor = self.frameMBsOnly ? 1 : 2
        let (cropX, cropY): (Int, Int) = switch chromaFormat {
        case 0: (1, fieldFactor)
        case 1: (2, 2 * fieldFactor)
        case 2: (2, fieldFactor)
        default: (1, fieldFactor)
        }
        width = (widthMBs + 1) * 16 - cropX * (crop.left + crop.right)
        height = (2 - (self.frameMBsOnly ? 1 : 0)) * (heightUnits + 1) * 16 - cropY * (crop.top + crop.bottom)
        if bits.bits(1) == 1 { readVUI(&bits) }
    }

    private static let aspectRatios = [(1, 1), (12, 11), (10, 11), (16, 11), (40, 33), (24, 11), (20, 11), (32, 11), (80, 33), (18, 11),
                                       (15, 11), (64, 33), (160, 99), (4, 3), (3, 2), (2, 1)]
    private static let chromaLocations = ["Left", "Center", "TopLeft", "Top", "BottomLeft", "Bottom"]

    private mutating func readVUI(_ bits: inout BitReader) {
        if bits.bits(1) == 1, let index = bits.bits(8) {
            if index == 255, let horizontal = bits.bits(16), let vertical = bits.bits(16) {
                pixelAspectRatio = (horizontal, vertical)
            } else if index > 0, index <= Self.aspectRatios.count {
                pixelAspectRatio = Self.aspectRatios[index - 1]
            }
        }
        if bits.bits(1) == 1 { _ = bits.bits(1) }
        if bits.bits(1) == 1 {
            _ = bits.bits(3)
            fullRange = bits.bits(1) == 1
            if bits.bits(1) == 1, let primaries = bits.bits(8), let transfer = bits.bits(8), let matrix = bits.bits(8) {
                colorPrimaries = [1: "ITU_R_709_2", 5: "EBU_3213", 6: "SMPTE_C", 9: "ITU_R_2020", 11: "DCI_P3", 12: "P3_D65", 22: "P22"][primaries]
                transferFunction = [1: "ITU_R_709_2", 6: "ITU_R_709_2", 7: "SMPTE_240M_1995", 8: "Linear", 13: "IEC_sRGB", 14: "ITU_R_2020",
                                    15: "ITU_R_2020", 16: "SMPTE_ST_2084_PQ", 17: "SMPTE_ST_428_1", 18: "ITU_R_2100_HLG"][transfer]
                self.matrix = [1: "ITU_R_709_2", 5: "ITU_R_601_4", 6: "ITU_R_601_4", 7: "SMPTE_240M_1995", 9: "ITU_R_2020"][matrix]
            }
        }
        if bits.bits(1) == 1, let top = bits.ue(), let bottom = bits.ue() {
            if top < Self.chromaLocations.count { chromaLocationTop = Self.chromaLocations[top] }
            if bottom < Self.chromaLocations.count { chromaLocationBottom = Self.chromaLocations[bottom] }
        }
    }
}

/// Bits, most significant first, and Exp-Golomb codes.
struct BitReader {
    private let bytes: [UInt8]
    private var position = 0

    init(_ bytes: [UInt8]) { self.bytes = bytes }

    mutating func bits(_ count: Int) -> Int? {
        var value = 0
        for _ in 0..<count {
            guard position / 8 < bytes.count else { return nil }
            value = value << 1 | Int(bytes[position / 8] >> (7 - UInt8(position % 8)) & 1)
            position += 1
        }
        return value
    }

    mutating func ue() -> Int? {
        var zeros = 0
        while true {
            guard let bit = bits(1) else { return nil }
            if bit == 1 { break }
            zeros += 1
            if zeros > 31 { return nil }
        }
        guard let rest = bits(zeros) else { return nil }
        return (1 << zeros) - 1 + rest
    }

    mutating func se() -> Int? {
        guard let code = ue() else { return nil }
        return code % 2 == 1 ? (code + 1) / 2 : -(code / 2)
    }
}

// MARK: - Clean aperture

/// The clean aperture extension's width, height and offsets; nil without one.
func cleanAperture(_ state: FormatDescriptionState) -> (width: Double, height: Double, horizontal: Double, vertical: Double)? {
    guard let aperture = state.extensions?.sendFormatValue(forKey: "CVCleanAperture"),
          let width = aperture.sendFormatValue(forKey: "Width")?.sendFormatDouble(),
          let height = aperture.sendFormatValue(forKey: "Height")?.sendFormatDouble() else { return nil }
    return (width, height, aperture.sendFormatValue(forKey: "HorizontalOffset")?.sendFormatDouble() ?? 0,
            aperture.sendFormatValue(forKey: "VerticalOffset")?.sendFormatDouble() ?? 0)
}

/// The pixel aspect ratio extension's spacings; nil without one.
func pixelAspectRatio(_ state: FormatDescriptionState) -> (horizontal: Double, vertical: Double)? {
    guard let ratio = state.extensions?.sendFormatValue(forKey: "CVPixelAspectRatio"),
          let horizontal = ratio.sendFormatValue(forKey: "HorizontalSpacing")?.sendFormatDouble(),
          let vertical = ratio.sendFormatValue(forKey: "VerticalSpacing")?.sendFormatDouble(), horizontal > 0, vertical > 0 else { return nil }
    return (horizontal, vertical)
}

/// The clean aperture in the picture: its origin from the top left, or
/// from the bottom left.
@c(_CMVideoFormatDescriptionGetCleanAperture)
public func CMVideoFormatDescriptionGetCleanAperture(_ description: UnsafeMutableRawPointer?, _ originIsAtTopLeft: UInt8) -> CGRect {
    guard let state = FormatDescription.states[description] else { return CGRect(origin: CGPoint(x: 0, y: 0), size: CGSize(width: 0, height: 0)) }
    let (width, height) = (Double(state.width), Double(state.height))
    guard let aperture = cleanAperture(state) else {
        return CGRect(origin: CGPoint(x: 0, y: 0), size: CGSize(width: .init(width), height: .init(height)))
    }
    let x = (width - aperture.width) / 2 + aperture.horizontal
    let y = (height - aperture.height) / 2 + (originIsAtTopLeft != 0 ? aperture.vertical : -aperture.vertical)
    return CGRect(origin: CGPoint(x: .init(x), y: .init(y)), size: CGSize(width: .init(aperture.width), height: .init(aperture.height)))
}

@ObjCConstants
enum FormatDescriptionConstants {
    static let kCMFormatDescriptionExtension_FormatName = "FormatName"
    static let kCMFormatDescriptionExtension_FullRangeVideo = "FullRangeVideo"
    static let kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms = "SampleDescriptionExtensionAtoms"
    static let kCMFormatDescriptionExtension_ContentLightLevelInfo = "ContentLightLevelInfo"
    static let kCMFormatDescriptionExtension_MasteringDisplayColorVolume = "MasteringDisplayColorVolume"
    static let kCMFormatDescriptionExtension_AmbientViewingEnvironment = "AmbientViewingEnvironment"
    static let kCMFormatDescriptionExtension_Version = "Version"
    static let kCMFormatDescriptionExtension_BytesPerRow = "CVBytesPerRow"
    static let kCMFormatDescriptionExtension_ICCProfile = "CVImageBufferICCProfile"
    static let kCMFormatDescriptionExtension_RevisionLevel = "RevisionLevel"
    static let kCMFormatDescriptionExtension_Vendor = "Vendor"
    static let kCMFormatDescriptionExtension_TemporalQuality = "TemporalQuality"
    static let kCMFormatDescriptionExtension_SpatialQuality = "SpatialQuality"
    static let kCMFormatDescriptionExtension_VerbatimSampleDescription = "VerbatimSampleDescription"
    static let kCMFormatDescriptionExtension_OriginalCompressionSettings = "com.apple.fig.format_description.original_compression_settings"
    static let kCMFormatDescriptionExtension_AlphaChannelMode = "AlphaChannelMode"
    static let kCMFormatDescriptionExtensionKey_MetadataKeyTable = "MetadataKeyTable"
    static let kCMFormatDescriptionKey_CleanApertureWidthRational = "WidthAsRational"
    static let kCMFormatDescriptionKey_CleanApertureHeightRational = "HeightAsRational"
    static let kCMFormatDescriptionKey_CleanApertureHorizontalOffsetRational = "HorizontalOffsetAsRational"
    static let kCMFormatDescriptionKey_CleanApertureVerticalOffsetRational = "VerticalOffsetAsRational"

    static let kCMFormatDescriptionColorPrimaries_DCI_P3 = "DCI_P3"
    static let kCMFormatDescriptionColorPrimaries_P3_D65 = "P3_D65"
    static let kCMFormatDescriptionColorPrimaries_ITU_R_2020 = "ITU_R_2020"
    static let kCMFormatDescriptionColorPrimaries_P22 = "P22"
    static let kCMFormatDescriptionTransferFunction_ITU_R_2020 = "ITU_R_2020"
    static let kCMFormatDescriptionTransferFunction_SMPTE_ST_428_1 = "SMPTE_ST_428_1"
    static let kCMFormatDescriptionTransferFunction_SMPTE_ST_2084_PQ = "SMPTE_ST_2084_PQ"
    static let kCMFormatDescriptionTransferFunction_ITU_R_2100_HLG = "ITU_R_2100_HLG"
    static let kCMFormatDescriptionTransferFunction_Linear = "Linear"
    static let kCMFormatDescriptionTransferFunction_sRGB = "IEC_sRGB"
    static let kCMFormatDescriptionYCbCrMatrix_ITU_R_2020 = "ITU_R_2020"
}
