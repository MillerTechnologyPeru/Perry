import CPerryGeometry
import CPerryMedia
import Glibc
import PerryObjCInterop

// CoreMedia, for what AVFoundation's players and assets hand out: times
// and their arithmetic, and the descriptions of a track's format; and the
// sample buffers and audio format descriptions programs make for an asset
// writer. Asset readers, which would give sample buffers, are not made.

extension CMTime: ObjCScalar {
    public static var objCTypeEncoding: String { "{?=qiIq}" }

    static let valid: UInt32 = 1, positiveInfinity: UInt32 = 4, negativeInfinity: UInt32 = 8, indefinite: UInt32 = 16
    static let zero = CMTime(value: 0, timescale: 1, flags: valid, epoch: 0)
    static let invalid = CMTime(value: 0, timescale: 0, flags: 0, epoch: 0)
    /// The timescale times are given in here: every common frame rate
    /// divides it.
    static let scale: Int32 = 90000

    init(seconds: Double, timescale: Int32 = CMTime.scale) {
        #if PERRY_MEDIA
        self = PerryMediaTimeBridge.seconds(seconds, timescale: timescale)
        #else
        guard seconds.isFinite, timescale > 0 else {
            self = seconds == .infinity ? CMTime(value: 0, timescale: 0, flags: CMTime.valid | CMTime.positiveInfinity, epoch: 0)
                : seconds == -.infinity ? CMTime(value: 0, timescale: 0, flags: CMTime.valid | CMTime.negativeInfinity, epoch: 0)
                : .invalid
            return
        }
        self.init(value: Int64((seconds * Double(timescale)).rounded()), timescale: timescale, flags: CMTime.valid, epoch: 0)
        #endif
    }

    /// A time with a value: valid, and neither infinite nor indefinite.
    var isNumeric: Bool {
        flags & CMTime.valid != 0 && flags & (CMTime.positiveInfinity | CMTime.negativeInfinity | CMTime.indefinite) == 0 && timescale != 0
    }

    var seconds: Double {
        if isNumeric { return Double(value) / Double(timescale) }
        if flags & CMTime.valid != 0, flags & CMTime.positiveInfinity != 0 { return .infinity }
        if flags & CMTime.valid != 0, flags & CMTime.negativeInfinity != 0 { return -.infinity }
        return .nan
    }

    /// The same time counted in another timescale, rounded to the nearest.
    func converted(to scale: Int32) -> CMTime {
        guard isNumeric, scale > 0, scale != timescale else { return self }
        let (product, overflow) = value.multipliedReportingOverflow(by: Int64(scale))
        let converted = overflow ? Int64((Double(value) * Double(scale) / Double(timescale)).rounded())
            : (product + (product < 0 ? -1 : 1) * Int64(timescale) / 2) / Int64(timescale)
        return CMTime(value: converted, timescale: scale, flags: flags, epoch: epoch)
    }
}

extension CMTimeRange: ObjCScalar {
    public static var objCTypeEncoding: String { "{?={?=qiIq}{?=qiIq}}" }
}

extension CGSize: ObjCScalar {
    public static var objCTypeEncoding: String { "{CGSize=dd}" }
}

extension CGAffineTransform: ObjCScalar {
    public static var objCTypeEncoding: String { "{CGAffineTransform=dddddd}" }
}

// MARK: - Times

/// kCMTimeInvalid for a timescale that isn't positive, as on Darwin.
@c(_CMTimeMake) public func CMTimeMake(_ value: Int64, _ timescale: Int32) -> CMTime {
    timescale > 0 ? CMTime(value: value, timescale: timescale, flags: CMTime.valid, epoch: 0) : .invalid
}

@c(_CMTimeMakeWithEpoch) public func CMTimeMakeWithEpoch(_ value: Int64, _ timescale: Int32, _ epoch: Int64) -> CMTime {
    timescale > 0 ? CMTime(value: value, timescale: timescale, flags: CMTime.valid, epoch: epoch) : .invalid
}

@c(_CMTimeMakeWithSeconds) public func CMTimeMakeWithSeconds(_ seconds: Double, _ preferredTimescale: Int32) -> CMTime {
    CMTime(seconds: seconds, timescale: preferredTimescale)
}

@c(_CMTimeGetSeconds) public func CMTimeGetSeconds(_ time: CMTime) -> Double { time.seconds }

/// What a time is, in CMTimeCompare's order: negative infinity first, then
/// numeric times, indefinite ones, positive infinity, and invalid times
/// last. A time without the valid flag, or with a timescale that is not
/// positive while numeric, is invalid; positive infinity's flag counts
/// before negative infinity's, and both before indefinite's.
private enum TimeKind: Int, Comparable {
    case negativeInfinity, numeric, indefinite, positiveInfinity, invalid

    init(_ time: CMTime) {
        if time.flags & CMTime.valid == 0 { self = .invalid }
        else if time.flags & CMTime.positiveInfinity != 0 { self = .positiveInfinity }
        else if time.flags & CMTime.negativeInfinity != 0 { self = .negativeInfinity }
        else if time.flags & CMTime.indefinite != 0 { self = .indefinite }
        else if time.timescale <= 0 { self = .invalid }
        else { self = .numeric }
    }

    static func < (a: TimeKind, b: TimeKind) -> Bool { a.rawValue < b.rawValue }
}

extension CMTime {
    static let hasBeenRounded: UInt32 = 2
    static let positiveInfinityTime = CMTime(value: 0, timescale: 0, flags: valid | positiveInfinity, epoch: 0)
    static let negativeInfinityTime = CMTime(value: 0, timescale: 0, flags: valid | negativeInfinity, epoch: 0)
    static let indefiniteTime = CMTime(value: 0, timescale: 0, flags: valid | indefinite, epoch: 0)
}

/// A numeric value counted in another timescale, rounded half away from
/// zero, and whether that was exact; nil if it doesn't fit in 64 bits.
private func rescale(_ value: Int64, from: Int32, to: Int32) -> (value: Int64, exact: Bool)? {
    if from == to { return (value, true) }
    let divisor = UInt64(from)
    let product = value.magnitude.multipliedFullWidth(by: UInt64(to))
    guard product.high < divisor else { return nil }
    var (quotient, remainder) = divisor.dividingFullWidth(product)
    if remainder != 0, remainder >= divisor - remainder {
        guard quotient < .max else { return nil }
        quotient += 1
    }
    if value < 0 {
        guard quotient <= UInt64(Int64.max) + 1 else { return nil }
        return (Int64(bitPattern: 0 &- quotient), remainder == 0)
    }
    guard quotient <= UInt64(Int64.max) else { return nil }
    return (Int64(quotient), remainder == 0)
}

private func greatestCommonDivisor(_ a: Int64, _ b: Int64) -> Int64 {
    var (a, b) = (a, b)
    while b != 0 { (a, b) = (b, a % b) }
    return a
}

/// a + b, or a - b: invalid if either is, or for infinities of opposite
/// signs; an infinity otherwise wins over everything, then indefinite.
/// Numeric times are added in the least common multiple of their
/// timescales, or in nanoseconds if that is beyond 32 bits; if the values
/// overflow there, in the larger timescale, then in seconds, and as an
/// infinity if even those overflow. Times in different nonzero epochs
/// can't be added; a time in epoch 0 takes the other's epoch, and two in
/// one epoch give epoch 0.
private func combine(_ a: CMTime, _ b: CMTime, subtracting: Bool) -> CMTime {
    let x = TimeKind(a)
    var y = TimeKind(b)
    if subtracting { y = y == .positiveInfinity ? .negativeInfinity : y == .negativeInfinity ? .positiveInfinity : y }
    if x == .invalid || y == .invalid { return .invalid }
    let xInfinite = x == .positiveInfinity || x == .negativeInfinity, yInfinite = y == .positiveInfinity || y == .negativeInfinity
    if xInfinite || yInfinite {
        if xInfinite, yInfinite, x != y { return .invalid }
        return (xInfinite ? x : y) == .positiveInfinity ? .positiveInfinityTime : .negativeInfinityTime
    }
    if x == .indefinite || y == .indefinite { return .indefiniteTime }
    let epoch: Int64
    if a.epoch == b.epoch { epoch = 0 }
    else if a.epoch == 0 { epoch = b.epoch }
    else if b.epoch == 0 { epoch = a.epoch }
    else { return .invalid }
    #if PERRY_MEDIA
    let result = PerryMediaTimeBridge.combine(a, b, subtracting: subtracting, epoch: epoch)
    // Retain the ABI provider's lower-timescale fallback if MediaCore overflows.
    if result.flags & (CMTime.positiveInfinity | CMTime.negativeInfinity) == 0 { return result }
    #endif
    let (s, t) = (Int64(a.timescale), Int64(b.timescale))
    let multiple = s / greatestCommonDivisor(s, t) * t
    let rounded = (a.flags | b.flags) & CMTime.hasBeenRounded
    for scale in [multiple <= Int64(Int32.max) ? Int32(multiple) : 1_000_000_000, max(a.timescale, b.timescale), 1] {
        guard let p = rescale(a.value, from: a.timescale, to: scale), let q = rescale(b.value, from: b.timescale, to: scale) else { continue }
        let (sum, overflow) = subtracting ? p.value.subtractingReportingOverflow(q.value) : p.value.addingReportingOverflow(q.value)
        if overflow { continue }
        let inexact = p.exact && q.exact ? 0 : CMTime.hasBeenRounded
        return CMTime(value: sum, timescale: scale, flags: CMTime.valid | rounded | inexact, epoch: epoch)
    }
    let seconds = Double(a.value) / Double(a.timescale) + (subtracting ? -1 : 1) * Double(b.value) / Double(b.timescale)
    return seconds < 0 ? .negativeInfinityTime : .positiveInfinityTime
}

/// -1, 0 or 1: negative infinity first, then numeric times (by epoch, then
/// exactly by value), indefinite times, positive infinity, and invalid
/// times last, equal to each other.
@c(_CMTimeCompare) public func CMTimeCompare(_ a: CMTime, _ b: CMTime) -> Int32 {
    let (x, y) = (TimeKind(a), TimeKind(b))
    guard x == .numeric, y == .numeric else { return x < y ? -1 : x == y ? 0 : 1 }
    if a.epoch != b.epoch { return a.epoch < b.epoch ? -1 : 1 }
    let left = a.value.multipliedFullWidth(by: Int64(b.timescale)), right = b.value.multipliedFullWidth(by: Int64(a.timescale))
    if left.high != right.high { return left.high < right.high ? -1 : 1 }
    return left.low < right.low ? -1 : left.low == right.low ? 0 : 1
}

@c(_CMTimeAdd) public func CMTimeAdd(_ a: CMTime, _ b: CMTime) -> CMTime { combine(a, b, subtracting: false) }

@c(_CMTimeSubtract) public func CMTimeSubtract(_ a: CMTime, _ b: CMTime) -> CMTime { combine(a, b, subtracting: true) }

@c(_CMTimeMultiply) public func CMTimeMultiply(_ time: CMTime, _ multiplier: Int32) -> CMTime {
    guard time.isNumeric else { return time }
    #if PERRY_MEDIA
    return PerryMediaTimeBridge.multiply(time, by: Int64(multiplier))
    #else
    return CMTime(value: time.value &* Int64(multiplier), timescale: time.timescale, flags: time.flags, epoch: time.epoch)
    #endif
}

@c(_CMTimeMultiplyByFloat64) public func CMTimeMultiplyByFloat64(_ time: CMTime, _ multiplier: Double) -> CMTime {
    guard time.isNumeric else { return time }
    return CMTime(value: Int64((Double(time.value) * multiplier).rounded()), timescale: time.timescale, flags: time.flags, epoch: time.epoch)
}

@c(_CMTimeMultiplyByRatio) public func CMTimeMultiplyByRatio(_ time: CMTime, _ multiplier: Int32, _ divisor: Int32) -> CMTime {
    guard time.isNumeric, divisor != 0 else { return divisor == 0 ? .invalid : time }
    return CMTime(value: time.value &* Int64(multiplier) / Int64(divisor), timescale: time.timescale, flags: time.flags, epoch: time.epoch)
}

/// Convert to another timescale using the requested rounding method.
@c(_CMTimeConvertScale) public func CMTimeConvertScale(_ time: CMTime, _ timescale: Int32, _ method: UInt32) -> CMTime {
    #if PERRY_MEDIA
    return PerryMediaTimeBridge.convert(time, to: timescale, method: method)
    #else
    return time.converted(to: timescale)
    #endif
}

@c(_CMTimeAbsoluteValue) public func CMTimeAbsoluteValue(_ time: CMTime) -> CMTime {
    guard time.isNumeric else { return time.seconds == -.infinity ? CMTime(seconds: .infinity) : time }
    return CMTime(value: abs(time.value), timescale: time.timescale, flags: time.flags, epoch: time.epoch)
}

@c(_CMTimeMaximum) public func CMTimeMaximum(_ a: CMTime, _ b: CMTime) -> CMTime { CMTimeCompare(a, b) >= 0 ? a : b }
@c(_CMTimeMinimum) public func CMTimeMinimum(_ a: CMTime, _ b: CMTime) -> CMTime { CMTimeCompare(a, b) <= 0 ? a : b }

@c(_CMTimeRangeMake) public func CMTimeRangeMake(_ start: CMTime, _ duration: CMTime) -> CMTimeRange {
    CMTimeRange(start: start, duration: duration)
}

@c(_CMTimeRangeGetEnd) public func CMTimeRangeGetEnd(_ range: CMTimeRange) -> CMTime { CMTimeAdd(range.start, range.duration) }

@c(_CMTimeRangeFromTimeToTime) public func CMTimeRangeFromTimeToTime(_ start: CMTime, _ end: CMTime) -> CMTimeRange {
    CMTimeRange(start: start, duration: CMTimeSubtract(end, start))
}

@c(_CMTimeRangeContainsTime) public func CMTimeRangeContainsTime(_ range: CMTimeRange, _ time: CMTime) -> UInt8 {
    CMTimeCompare(time, range.start) >= 0 && CMTimeCompare(time, CMTimeRangeGetEnd(range)) < 0 ? 1 : 0
}

@c(_CMTimeRangeEqual) public func CMTimeRangeEqual(_ a: CMTimeRange, _ b: CMTimeRange) -> UInt8 {
    CMTimeCompare(a.start, b.start) == 0 && CMTimeCompare(a.duration, b.duration) == 0 ? 1 : 0
}

/// Whether `other` starts in `range` (as CMTimeRangeContainsTime has it,
/// at or after its start and before its end) and ends within it, its end
/// at its start or end included. An empty range is in a range only before
/// that range's end; nothing is in an empty range.
@c(_CMTimeRangeContainsTimeRange) public func CMTimeRangeContainsTimeRange(_ range: CMTimeRange, _ other: CMTimeRange) -> UInt8 {
    let end = CMTimeRangeGetEnd(range), otherEnd = CMTimeRangeGetEnd(other)
    return CMTimeRangeContainsTime(range, other.start) != 0 && CMTimeCompare(otherEnd, range.start) >= 0
        && CMTimeCompare(otherEnd, end) <= 0 ? 1 : 0
}

/// From the earlier start to the later end. An invalid time is later than
/// any other, so a range with one has an invalid end, and so duration.
@c(_CMTimeRangeGetUnion) public func CMTimeRangeGetUnion(_ a: CMTimeRange, _ b: CMTimeRange) -> CMTimeRange {
    CMTimeRangeFromTimeToTime(CMTimeMinimum(a.start, b.start), CMTimeMaximum(CMTimeRangeGetEnd(a), CMTimeRangeGetEnd(b)))
}

/// From the later start to the earlier end, or kCMTimeRangeZero if that
/// end isn't after that start: ranges that only touch, or don't meet.
@c(_CMTimeRangeGetIntersection) public func CMTimeRangeGetIntersection(_ a: CMTimeRange, _ b: CMTimeRange) -> CMTimeRange {
    let start = CMTimeMaximum(a.start, b.start), end = CMTimeMinimum(CMTimeRangeGetEnd(a), CMTimeRangeGetEnd(b))
    guard CMTimeCompare(end, start) > 0 else { return CMTimeRange(start: .zero, duration: .zero) }
    return CMTimeRangeFromTimeToTime(start, end)
}

// MARK: - Format descriptions

final class FormatDescriptionState {
    /// 'vide' or 'soun', and the codec ('avc1' for any video: the stream
    /// is decoded by GStreamer, which doesn't say).
    var mediaType: UInt32 = 0x7669_6465
    var subType: UInt32 = 0x6176_6331
    var width = 0
    var height = 0
    /// An audio description's AudioStreamBasicDescription and channel
    /// layout, as the program gave them, kept for as long as it is.
    var streamDescription: UnsafeMutableRawPointer?
    var channelLayout: UnsafeMutableRawPointer?
    var channelLayoutSize = 0
    /// The extensions, an immutable dictionary; nil when there are none.
    var extensions: NSObject?
    /// An H.264 description's parameter sets, copies of those it was made from.
    var parameterSets: [UnsafeMutableRawBufferPointer] = []
    var nalUnitHeaderLength = 0

    deinit {
        streamDescription?.deallocate()
        channelLayout?.deallocate()
        for set in parameterSets { set.deallocate() }
    }
}

/// A CMFormatDescription: an object, as it is retained and released as
/// any CoreFoundation one.
@ObjCClass("__PerryCMFormatDescription")
open class FormatDescription: NSObject {
    static let states = StateTable<FormatDescriptionState>()

    static func video(width: Int, height: Int) -> FormatDescription {
        let description = NSObject(objCClass.pointer).newInstance().unsafeCast(to: FormatDescription.self)
        let state = FormatDescriptionState()
        (state.width, state.height) = (width, height)
        states.set(description.objcObject, state)
        return description
    }

    @ObjCMethod("dealloc")
    func dealloc() {
        FormatDescription.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: FormatDescription.objCClass.pointer)
    }
}

@c(_CMFormatDescriptionGetMediaType) public func CMFormatDescriptionGetMediaType(_ description: UnsafeMutableRawPointer?) -> UInt32 {
    FormatDescription.states[description]?.mediaType ?? 0
}

@c(_CMFormatDescriptionGetMediaSubType) public func CMFormatDescriptionGetMediaSubType(_ description: UnsafeMutableRawPointer?) -> UInt32 {
    FormatDescription.states[description]?.subType ?? 0
}

@c(_CMVideoFormatDescriptionGetDimensions)
public func CMVideoFormatDescriptionGetDimensions(_ description: UnsafeMutableRawPointer?) -> CMVideoDimensions {
    let state = FormatDescription.states[description]
    return CMVideoDimensions(width: Int32(state?.width ?? 0), height: Int32(state?.height ?? 0))
}

/// The size, of the clean aperture if asked and there is one, its width
/// scaled by the pixel aspect ratio if asked and there is one.
@c(_CMVideoFormatDescriptionGetPresentationDimensions)
public func CMVideoFormatDescriptionGetPresentationDimensions(_ description: UnsafeMutableRawPointer?, _ usePixelAspectRatio: UInt8,
                                                              _ useCleanAperture: UInt8) -> CGSize {
    guard let state = FormatDescription.states[description] else { return CGSize(width: 0, height: 0) }
    var (width, height) = (Double(state.width), Double(state.height))
    if useCleanAperture != 0, let aperture = cleanAperture(state) { (width, height) = (aperture.width, aperture.height) }
    if usePixelAspectRatio != 0, let ratio = pixelAspectRatio(state) { width = width * ratio.horizontal / ratio.vertical }
    return CGSize(width: .init(width), height: .init(height))
}

/// The extension's value (+0), of those the description was made with.
@c(_CMFormatDescriptionGetExtension)
public func CMFormatDescriptionGetExtension(_ description: UnsafeMutableRawPointer?, _ key: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let key else { return nil }
    return FormatDescription.states[description]?.extensions?.sendAttachment(forKey: key)
}

/// Audio tracks are not described: a player's sound goes to the system's
/// output as GStreamer plays it.
@c(_CMAudioFormatDescriptionGetRichestDecodableFormat)
public func CMAudioFormatDescriptionGetRichestDecodableFormat(_ description: UnsafeMutableRawPointer?) -> UnsafeRawPointer? { nil }

/// An audio description made with CMAudioFormatDescriptionCreate gives
/// back its stream description; a track's audio is not described.
@c(_CMAudioFormatDescriptionGetStreamBasicDescription)
public func CMAudioFormatDescriptionGetStreamBasicDescription(_ description: UnsafeMutableRawPointer?) -> UnsafeRawPointer? {
    FormatDescription.states[description]?.streamDescription.map { UnsafeRawPointer($0) }
}

@c(_CMAudioFormatDescriptionGetChannelLayout)
public func CMAudioFormatDescriptionGetChannelLayout(_ description: UnsafeMutableRawPointer?,
                                                     _ size: UnsafeMutablePointer<Int>?) -> UnsafeRawPointer? {
    let state = FormatDescription.states[description]
    size?.pointee = state?.channelLayout == nil ? 0 : state?.channelLayoutSize ?? 0
    return state?.channelLayout.map { UnsafeRawPointer($0) }
}

/// (allocator, AudioStreamBasicDescription, layout size, layout, cookie
/// size, cookie, extensions, out): the cookie and extensions are not kept.
@c(_CMAudioFormatDescriptionCreate)
public func CMAudioFormatDescriptionCreate(_ allocator: UnsafeRawPointer?, _ stream: UnsafeRawPointer?, _ layoutSize: Int,
                                           _ layout: UnsafeRawPointer?, _ cookieSize: Int, _ cookie: UnsafeRawPointer?,
                                           _ extensions: UnsafeRawPointer?, _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let stream, let out else { return -12710 }   // kCMFormatDescriptionError_InvalidParameter
    let description = NSObject(FormatDescription.objCClass.pointer).newInstance().unsafeCast(to: FormatDescription.self)
    let state = FormatDescriptionState()
    state.mediaType = 0x736F_756E   // 'soun'
    // AudioStreamBasicDescription: a Float64, then the format ID and the
    // rest, 40 bytes.
    state.subType = stream.load(fromByteOffset: 8, as: UInt32.self)
    let copied = UnsafeMutableRawPointer.allocate(byteCount: 40, alignment: 8)
    copied.copyMemory(from: stream, byteCount: 40)
    state.streamDescription = copied
    if let layout, layoutSize > 0 {
        let layoutCopy = UnsafeMutableRawPointer.allocate(byteCount: layoutSize, alignment: 8)
        layoutCopy.copyMemory(from: layout, byteCount: layoutSize)
        (state.channelLayout, state.channelLayoutSize) = (layoutCopy, layoutSize)
    }
    FormatDescription.states.set(description.objcObject, state)
    out.pointee = description.objCOwnedReturnValue()
    return 0
}

/// A time as CoreMedia describes it: "{value/timescale = seconds}", or
/// what it is when it isn't a number.
private func describe(_ time: CMTime) -> String {
    if time.flags & CMTime.valid == 0 { return "{INVALID}" }
    if time.flags & CMTime.indefinite != 0 { return "{INDEFINITE}" }
    if time.flags & CMTime.positiveInfinity != 0 { return "{+INFINITY}" }
    if time.flags & CMTime.negativeInfinity != 0 { return "{-INFINITY}" }
    return "{\(time.value)/\(time.timescale) = \(time.seconds)}"
}

#if arch(arm)
/// (allocator, time): 32-bit Darwin passes the time after the allocator in
/// r1 to r3 and then the stack, where Linux would start a structure of
/// 64-bit members at r2: its six words are taken one by one.
@c(_CMTimeCopyDescription)
public func CMTimeCopyDescription(_ allocator: UnsafeRawPointer?, _ valueLow: UInt32, _ valueHigh: UInt32, _ timescale: Int32,
                                  _ flags: UInt32, _ epochLow: UInt32, _ epochHigh: UInt32) -> UnsafeMutableRawPointer? {
    let time = CMTime(value: Int64(bitPattern: UInt64(valueHigh) << 32 | UInt64(valueLow)), timescale: timescale, flags: flags,
                      epoch: Int64(bitPattern: UInt64(epochHigh) << 32 | UInt64(epochLow)))
    return ObjCRuntime.retain(describe(time).objCArgument())
}
#else
@c(_CMTimeCopyDescription)
public func CMTimeCopyDescription(_ allocator: UnsafeRawPointer?, _ time: CMTime) -> UnsafeMutableRawPointer? {
    ObjCRuntime.retain(describe(time).objCArgument())
}
#endif

// MARK: - Sample buffers

final class SampleBufferState {
    /// The format description, image buffer and data buffer, retained.
    var format: UnsafeMutableRawPointer?
    var image: UnsafeMutableRawPointer?
    var dataBuffer: UnsafeMutableRawPointer?
    var count = 0
    var timings: [CMSampleTimingInfo] = []
    /// The samples' sizes: one stands for every sample.
    var sizes: [Int] = []
    let attachments = BufferAttachments()
    /// A mutable dictionary for each sample's attachments, made when the
    /// program first asks for them.
    var sampleAttachments: NSObject?
    /// The audio set from an AudioBufferList, its buffers one after another.
    var data: [UInt8] = []
    var ready = false

    deinit {
        if let format { ObjCRuntime.release(format) }
        if let image { ObjCRuntime.release(image) }
        if let dataBuffer { ObjCRuntime.release(dataBuffer) }
    }
}

/// A CMSampleBuffer: an object, retained and released as any CoreFoundation
/// one. It keeps its format, timing, sizes, image or data buffer and
/// audio.
@ObjCClass("__PerryCMSampleBuffer")
open class SampleBuffer: NSObject {
    static let states = StateTable<SampleBufferState>()

    static func make(format: UnsafeMutableRawPointer?, image: UnsafeMutableRawPointer?, count: Int,
                     timings: [CMSampleTimingInfo]) -> UnsafeMutableRawPointer? {
        let buffer = NSObject(objCClass.pointer).newInstance().unsafeCast(to: SampleBuffer.self)
        let state = SampleBufferState()
        state.format = format.flatMap { ObjCRuntime.retain($0) }
        state.image = image.flatMap { ObjCRuntime.retain($0) }
        (state.count, state.timings) = (count, timings)
        states.set(buffer.objcObject, state)
        return buffer.objCOwnedReturnValue()
    }

    @ObjCMethod("dealloc")
    func dealloc() {
        SampleBuffer.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: SampleBuffer.objCClass.pointer)
    }
}

private func timings(_ count: Int, _ array: UnsafePointer<CMSampleTimingInfo>?) -> [CMSampleTimingInfo] {
    guard let array, count > 0 else { return [] }
    return Array(UnsafeBufferPointer(start: array, count: count))
}

/// (allocator, data buffer, data ready, make-data-ready callback, its
/// refcon, format description, samples, timing entries, timings, size
/// entries, sizes, out).
@c(_CMSampleBufferCreate)
public func CMSampleBufferCreate(_ allocator: UnsafeRawPointer?, _ dataBuffer: UnsafeRawPointer?, _ dataReady: UInt8,
                                 _ makeDataReady: UnsafeRawPointer?, _ refcon: UnsafeRawPointer?, _ format: UnsafeMutableRawPointer?,
                                 _ samples: Int, _ timingCount: Int, _ timingArray: UnsafePointer<CMSampleTimingInfo>?,
                                 _ sizeCount: Int, _ sizes: UnsafePointer<Int>?,
                                 _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let out else { return -12730 }   // kCMSampleBufferError_RequiredParameterMissing
    out.pointee = SampleBuffer.make(format: format, image: nil, count: samples, timings: timings(timingCount, timingArray))
    if let state = SampleBuffer.states[out.pointee] {
        state.ready = dataReady != 0
        state.dataBuffer = dataBuffer.flatMap { ObjCRuntime.retain(UnsafeMutableRawPointer(mutating: $0)) }
        if let sizes, sizeCount > 0 { state.sizes = Array(UnsafeBufferPointer(start: sizes, count: sizeCount)) }
    }
    return 0
}

/// A copy with other timing, sharing the original's format, image and audio.
@c(_CMSampleBufferCreateCopyWithNewTiming)
public func CMSampleBufferCreateCopyWithNewTiming(_ allocator: UnsafeRawPointer?, _ original: UnsafeMutableRawPointer?,
                                                  _ timingCount: Int, _ timingArray: UnsafePointer<CMSampleTimingInfo>?,
                                                  _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let out, let state = SampleBuffer.states[original] else { return -12730 }
    out.pointee = SampleBuffer.make(format: state.format, image: state.image, count: state.count,
                                    timings: timings(timingCount, timingArray))
    if let copy = SampleBuffer.states[out.pointee] {
        (copy.data, copy.ready, copy.sizes) = (state.data, state.ready, state.sizes)
        copy.dataBuffer = state.dataBuffer.flatMap { ObjCRuntime.retain($0) }
    }
    return 0
}

@c(_CMSampleBufferGetFormatDescription)
public func CMSampleBufferGetFormatDescription(_ buffer: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    SampleBuffer.states[buffer]?.format
}

@c(_CMSampleBufferGetImageBuffer) public func CMSampleBufferGetImageBuffer(_ buffer: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    SampleBuffer.states[buffer]?.image
}

@c(_CMSampleBufferGetNumSamples) public func CMSampleBufferGetNumSamples(_ buffer: UnsafeMutableRawPointer?) -> Int {
    SampleBuffer.states[buffer]?.count ?? 0
}

@c(_CMSampleBufferGetPresentationTimeStamp) public func CMSampleBufferGetPresentationTimeStamp(_ buffer: UnsafeMutableRawPointer?) -> CMTime {
    #if PERRY_MEDIA
    guard let timings = SampleBuffer.states[buffer]?.timings, let first = timings.first else { return .invalid }
    return timings.dropFirst().reduce(first.presentationTimeStamp) {
        CMTimeMinimum($0, $1.presentationTimeStamp)
    }
    #else
    return SampleBuffer.states[buffer]?.timings.first?.presentationTimeStamp ?? .invalid
    #endif
}

@c(_CMSampleBufferGetDuration) public func CMSampleBufferGetDuration(_ buffer: UnsafeMutableRawPointer?) -> CMTime {
    #if PERRY_MEDIA
    guard let state = SampleBuffer.states[buffer], state.count > 0, let first = state.timings.first else { return .invalid }
    if state.timings.count == 1 {
        return PerryMediaTimeBridge.multiply(first.duration, by: Int64(state.count))
    }
    guard state.timings.count == state.count else { return .invalid }
    return state.timings.dropFirst().reduce(first.duration) { CMTimeAdd($0, $1.duration) }
    #else
    return SampleBuffer.states[buffer]?.timings.first?.duration ?? .invalid
    #endif
}

/// One timing entry stands for every sample.
@c(_CMSampleBufferGetSampleTimingInfo)
public func CMSampleBufferGetSampleTimingInfo(_ buffer: UnsafeMutableRawPointer?, _ index: Int,
                                              _ out: UnsafeMutablePointer<CMSampleTimingInfo>?) -> Int32 {
    guard let state = SampleBuffer.states[buffer], let out else { return -12730 }
    guard !state.timings.isEmpty, index >= 0, index < max(state.count, state.timings.count) else { return -12736 }   // kCMSampleBufferError_BufferHasNoSampleTimingInfo
    #if PERRY_MEDIA
    guard index < state.count, state.timings.count == 1 || index < state.timings.count else { return -12736 }
    if state.timings.count == 1 {
        var timing = state.timings[0]
        if index > 0 {
            let offset = PerryMediaTimeBridge.multiply(timing.duration, by: Int64(index))
            timing.presentationTimeStamp = CMTimeAdd(timing.presentationTimeStamp, offset)
            timing.decodeTimeStamp = CMTimeAdd(timing.decodeTimeStamp, offset)
        }
        out.pointee = timing
    } else {
        out.pointee = state.timings[index]
    }
    #else
    out.pointee = state.timings[state.timings.count == 1 ? 0 : index]
    #endif
    return 0
}

/// (buffer, structure allocator, memory allocator, flags, AudioBufferList):
/// the buffers' bytes are copied, and the buffer is ready.
@c(_CMSampleBufferSetDataBufferFromAudioBufferList)
public func CMSampleBufferSetDataBufferFromAudioBufferList(_ buffer: UnsafeMutableRawPointer?, _ structureAllocator: UnsafeRawPointer?,
                                                           _ memoryAllocator: UnsafeRawPointer?, _ flags: UInt32,
                                                           _ list: UnsafeRawPointer?) -> Int32 {
    guard let state = SampleBuffer.states[buffer], let list else { return -12730 }
    // AudioBufferList: a UInt32 count, then AudioBuffers of two UInt32s
    // (channels, size) and a pointer, aligned to the pointer's size.
    let word = MemoryLayout<UnsafeRawPointer>.size
    let count = Int(list.load(as: UInt32.self))
    let stride = 8 + word
    var data: [UInt8] = []
    for index in 0..<count {
        let entry = list + word + index * stride
        let size = Int(entry.load(fromByteOffset: 4, as: UInt32.self))
        if let bytes = entry.load(fromByteOffset: 8, as: UnsafeRawPointer?.self), size > 0 {
            data.append(contentsOf: UnsafeRawBufferPointer(start: bytes, count: size))
        }
    }
    (state.data, state.ready) = (data, true)
    return 0
}

@c(_CMSampleBufferSetDataReady) public func CMSampleBufferSetDataReady(_ buffer: UnsafeMutableRawPointer?) -> Int32 {
    guard let state = SampleBuffer.states[buffer] else { return -12730 }
    state.ready = true
    return 0
}

@c(_CMSampleBufferDataIsReady) public func CMSampleBufferDataIsReady(_ buffer: UnsafeMutableRawPointer?) -> UInt8 {
    SampleBuffer.states[buffer]?.ready == true ? 1 : 0
}

@c(_CMSampleBufferIsValid) public func CMSampleBufferIsValid(_ buffer: UnsafeMutableRawPointer?) -> UInt8 {
    SampleBuffer.states[buffer] == nil ? 0 : 1
}

/// The largest rectangle of the aspect ratio that fits in the bounding
/// one, centered in it.
@c(_AVMakeRectWithAspectRatioInsideRect)
public func AVMakeRectWithAspectRatioInsideRect(_ aspectRatio: CGSize, _ bounding: CGRect) -> CGRect {
    guard aspectRatio.width > 0, aspectRatio.height > 0, bounding.size.width > 0, bounding.size.height > 0 else { return bounding }
    let scale = min(bounding.size.width / aspectRatio.width, bounding.size.height / aspectRatio.height)
    let size = CGSize(width: aspectRatio.width * scale, height: aspectRatio.height * scale)
    return CGRect(origin: CGPoint(x: bounding.origin.x + (bounding.size.width - size.width) / 2,
                                  y: bounding.origin.y + (bounding.size.height - size.height) / 2), size: size)
}

@ObjCConstants
enum CoreMediaConstants {
    static let kCMFormatDescriptionExtension_Depth = "Depth"
}
