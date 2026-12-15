import CoreAudioTypes
import Foundation
import PerryMediaAudioBridge
import Testing

struct AudioFileTests {
    @Test func createsWritesAndReadsWave() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        defer { try? FileManager.default.removeItem(at: url) }
        var format = AudioStreamBasicDescription()
        format.mSampleRate = 48_000
        format.mFormatID = kAudioFormatLinearPCM
        format.mFormatFlags = kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked
        format.mBytesPerPacket = 2
        format.mFramesPerPacket = 1
        format.mBytesPerFrame = 2
        format.mChannelsPerFrame = 1
        format.mBitsPerChannel = 16
        var file: UnsafeMutableRawPointer?
        let created = url.path.withCString { path in
            withUnsafePointer(to: &format) { description in
                withUnsafeMutablePointer(to: &file) { result in
                    mediaAudioFileCreate(path, 0x5741_5645, UnsafeRawPointer(description), 1, UnsafeMutableRawPointer(result))
                }
            }
        }
        #expect(created == 0)
        let writer = try #require(file)
        let samples: [Int16] = [-32768, -16384, 0, 16384]
        let written = samples.withUnsafeBytes { bytes in
            var packets: UInt32 = 4
            let status = mediaAudioFileWritePackets(writer, 0, UInt32(bytes.count), nil, 0, &packets, bytes.baseAddress)
            #expect(packets == 4)
            return status
        }
        #expect(written == 0)
        var replacement: Int16 = -8192
        let overwritten = withUnsafePointer(to: &replacement) {
            var bytes: UInt32 = 2
            return mediaAudioFileWriteBytes(writer, 0, 2, &bytes, UnsafeRawPointer($0))
        }
        #expect(overwritten == 0)
        #expect(mediaAudioFileClose(writer) == 0)

        file = nil
        let opened = url.path.withCString { path in
            withUnsafeMutablePointer(to: &file) { result in
                mediaAudioFileOpen(path, 1, 0, UnsafeMutableRawPointer(result))
            }
        }
        #expect(opened == 0)
        let reader = try #require(file)
        defer { #expect(mediaAudioFileClose(reader) == 0) }

        var size: UInt32 = 0
        var writable: UInt32 = 99
        #expect(mediaAudioFileGetPropertyInfo(reader, 0x6466_6D74, &size, &writable) == 0)
        #expect(size == 40)
        var actual = AudioStreamBasicDescription()
        let property = withUnsafeMutablePointer(to: &actual) {
            mediaAudioFileGetProperty(reader, 0x6466_6D74, &size, UnsafeMutableRawPointer($0))
        }
        #expect(property == 0)
        #expect(actual.mSampleRate == 48_000)
        #expect(actual.mChannelsPerFrame == 1)

        var output = [Int16](repeating: 0, count: 4)
        let read = output.withUnsafeMutableBytes { bytes in
            var capacity = UInt32(bytes.count)
            var packets: UInt32 = 4
            let status = mediaAudioFileReadPackets(reader, 0, &capacity, nil, 0, &packets, bytes.baseAddress, 1)
            #expect(capacity == 8)
            #expect(packets == 4)
            return status
        }
        #expect(read == 0)
        #expect(output == [-32768, -8192, 0, 16384])
        var first: Int16 = 0
        let readBytes = withUnsafeMutablePointer(to: &first) {
            var bytes: UInt32 = 2
            return mediaAudioFileReadBytes(reader, 0, 0, &bytes, UnsafeMutableRawPointer($0))
        }
        #expect(readBytes == 0)
        #expect(first == -32768)
        let withoutCapacity = output.withUnsafeMutableBytes { bytes in
            var count: UInt32 = 0
            var packets: UInt32 = 2
            let status = mediaAudioFileReadPackets(reader, 0, &count, nil, 0, &packets, bytes.baseAddress, 0)
            #expect(count == 4)
            #expect(packets == 2)
            return status
        }
        #expect(withoutCapacity == 0)
        output.withUnsafeMutableBytes { bytes in
            var capacity: UInt32 = UInt32(bytes.count)
            var packets: UInt32 = 1
            #expect(mediaAudioFileReadPackets(reader, 0, &capacity, nil, 4, &packets, bytes.baseAddress, 1) == -39)
            #expect(capacity == 0)
            #expect(packets == 0)
            capacity = 17
            packets = 1
            #expect(mediaAudioFileReadPackets(reader, 0, &capacity, nil, -1, &packets, bytes.baseAddress, 0) != 0)
            #expect(capacity == 17)
        }
    }

    @Test func rejectsMissingArguments() {
        #expect(mediaAudioFileOpen(nil, 1, 0, nil) == -50)
        #expect(mediaAudioFileCreate(nil, 0, nil, 0, nil) == -50)
        #expect(mediaAudioFileClose(nil) != 0)
        #expect(mediaAudioFileGetProperty(nil, 0, nil, nil) != 0)
    }
}
