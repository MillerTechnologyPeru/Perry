import CoreAudioTypes
import PerryMediaAudioBridge
import Testing

struct AudioFormatTests {
    private let formatInfo: UInt32 = 0x666D_7469
    private let formatIsVBR: UInt32 = 0x6676_6272
    private let decodeFormatIDs: UInt32 = 0x6163_6966

    @Test func formatInfoCompletesPCM() {
        var format = AudioStreamBasicDescription()
        format.mSampleRate = 48_000
        format.mFormatID = kAudioFormatLinearPCM
        format.mChannelsPerFrame = 2
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)

        #expect(size == 40)
        #expect(mediaAudioFormatGetPropertyInfo(formatInfo, 0, nil, &size) == 0)
        #expect(size == 40)
        let status = withUnsafeMutablePointer(to: &format) {
            mediaAudioFormatGetProperty(formatInfo, 0, nil, &size, UnsafeMutableRawPointer($0))
        }
        #expect(status == 0)
        #expect(format.mFramesPerPacket == 1)
    }

    @Test func variablePacketSizeUsesSpecifier() {
        var format = AudioStreamBasicDescription()
        format.mFormatID = kAudioFormatMPEG4AAC
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        let status = withUnsafePointer(to: &format) { specifier in
            withUnsafeMutablePointer(to: &value) { output in
                mediaAudioFormatGetProperty(formatIsVBR, UInt32(MemoryLayout<AudioStreamBasicDescription>.size),
                                            UnsafeRawPointer(specifier), &size, UnsafeMutableRawPointer(output))
            }
        }
        #expect(status == 0)
        #expect(value == 1)
        #expect(size == 4)
    }

    @Test func queriesAndErrors() {
        var size: UInt32 = 0
        #expect(mediaAudioFormatGetProperty(decodeFormatIDs, 0, nil, &size, nil) == 0)
        #expect(size > 0)
        #expect(mediaAudioFormatGetPropertyInfo(decodeFormatIDs, 0, nil, nil) == 0)
        #expect(mediaAudioFormatGetPropertyInfo(0, 0, nil, &size) != 0)
        #expect(mediaAudioFormatGetProperty(formatInfo, 0, nil, nil, nil) != 0)

        var value: UInt8 = 0
        size = 1
        let status = withUnsafeMutablePointer(to: &value) {
            mediaAudioFormatGetProperty(formatInfo, 0, nil, &size, UnsafeMutableRawPointer($0))
        }
        #expect(status != 0)
        #expect(value == 0)
    }
}
