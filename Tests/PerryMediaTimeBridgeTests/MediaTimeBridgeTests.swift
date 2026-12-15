import CPerryMedia
import Testing
@testable import PerryAVFoundation

struct MediaTimeBridgeTests {
    private func time(_ value: Int64, _ scale: Int32, flags: UInt32 = 1, epoch: Int64 = 0) -> CMTime {
        CMTime(value: value, timescale: scale, flags: flags, epoch: epoch)
    }

    @Test func arithmeticPreservesEpoch() {
        let sum = PerryMediaTimeBridge.combine(time(1, 3), time(1, 6), subtracting: false, epoch: 7)
        #expect(sum.value == 3)
        #expect(sum.timescale == 6)
        #expect(sum.epoch == 7)
        #expect(sum.flags == 1)

        let difference = PerryMediaTimeBridge.combine(time(1, 3), time(1, 6), subtracting: true, epoch: 0)
        #expect(difference.value == 1)
        #expect(difference.timescale == 6)
    }

    @Test func conversionPreservesRoundingAndEpoch() {
        let result = PerryMediaTimeBridge.convert(time(-1, 3, epoch: 4), to: 2, method: 6)
        #expect(result.value == -1)
        #expect(result.timescale == 2)
        #expect(result.flags == 3)
        #expect(result.epoch == 4)

        let quickTime = PerryMediaTimeBridge.convert(time(1, 100), to: 1, method: 4)
        #expect(quickTime.value == 1)
        #expect(quickTime.flags == 3)
    }

    @Test func specialTimesAndMultiplication() {
        #expect(PerryMediaTimeBridge.seconds(.nan, timescale: 1).flags == 0)
        #expect(PerryMediaTimeBridge.seconds(.infinity, timescale: 1).flags == 5)
        #expect(PerryMediaTimeBridge.convert(time(1, 3), to: 1, method: 99).flags == 0)
        let result = PerryMediaTimeBridge.multiply(time(3, 4, epoch: 8), by: 2)
        #expect(result.value == 6)
        #expect(result.timescale == 4)
        #expect(result.epoch == 8)
    }
}
