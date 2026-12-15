#if PERRY_MEDIA
import CPerryMedia
import MediaCore

/// Converts between the Darwin C layout and MediaCore's Swift time model.
/// Epochs remain at the ABI boundary because MediaTime has no epoch field.
enum PerryMediaTimeBridge {
    static func native(_ time: CMTime) -> MediaTime {
        guard time.flags & 1 != 0 else { return .invalid }
        var result: MediaTime
        if time.flags & 4 != 0 { result = .positiveInfinity }
        else if time.flags & 8 != 0 { result = .negativeInfinity }
        else if time.flags & 16 != 0 { result = .indefinite }
        else { result = MediaTime(value: time.value, timescale: time.timescale) }
        result.hasBeenRounded = time.flags & 2 != 0
        return result
    }

    static func darwin(_ time: MediaTime, epoch: Int64 = 0) -> CMTime {
        let flags: UInt32
        switch time.kind {
        case .numeric: flags = 1
        case .positiveInfinity: flags = 1 | 4
        case .negativeInfinity: flags = 1 | 8
        case .indefinite: flags = 1 | 16
        case .invalid: return CMTime(value: 0, timescale: 0, flags: 0, epoch: 0)
        }
        return CMTime(value: time.value, timescale: time.timescale,
                      flags: flags | (time.hasBeenRounded ? 2 : 0), epoch: epoch)
    }

    static func seconds(_ seconds: Double, timescale: Int32) -> CMTime {
        darwin(MediaTime(seconds: seconds, timescale: timescale))
    }

    static func combine(_ a: CMTime, _ b: CMTime, subtracting: Bool, epoch: Int64) -> CMTime {
        let lhs = native(a), rhs = native(b)
        return darwin(subtracting ? lhs - rhs : lhs + rhs, epoch: epoch)
    }

    static func multiply(_ time: CMTime, by multiplier: Int64) -> CMTime {
        darwin(native(time) * multiplier, epoch: time.epoch)
    }

    static func convert(_ time: CMTime, to scale: Int32, method: UInt32) -> CMTime {
        let rounding: MediaTime.Rounding
        switch method {
        case 1: rounding = .halfAwayFromZero
        case 2, 4: rounding = .towardZero
        case 3: rounding = .awayFromZero
        case 5: rounding = .towardPositiveInfinity
        case 6: rounding = .towardNegativeInfinity
        default: return CMTime(value: 0, timescale: 0, flags: 0, epoch: 0)
        }
        let input = native(time)
        var output = input.converted(to: scale, rounding: rounding)
        // QuickTime rounds toward zero except when that would turn a nonzero time into zero.
        if method == 4, input.isNumeric, input.value != 0, output.isNumeric, output.value == 0 {
            output = input.converted(to: scale, rounding: .awayFromZero)
        }
        return darwin(output, epoch: time.epoch)
    }
}
#endif
