import CoreAudioTypes
import Foundation
import PerryMediaAudioBridge
import Testing

struct ExtAudioFileTests {
    @Test func writesReadsAndSeeksBorrowedFiles() throws {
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
        var extended: UnsafeMutableRawPointer?
        let wrapped = withUnsafeMutablePointer(to: &extended) {
            mediaExtAudioFileWrap(writer, 1, UnsafeMutableRawPointer($0))
        }
        #expect(wrapped == 0)
        let output = try #require(extended)
        func setFormat(_ handle: UnsafeMutableRawPointer) -> Int32 {
            withUnsafePointer(to: &format) {
                mediaExtAudioFileSetProperty(handle, 0x6366_6D74, UInt32(MemoryLayout<AudioStreamBasicDescription>.size), UnsafeRawPointer($0))
            }
        }
        #expect(setFormat(output) == 0)
        let list = AudioBufferList.allocate(maximumBuffers: 1)
        defer { free(list.unsafeMutablePointer) }
        var samples: [Int16] = [-32768, -8192, 0, 16384]
        samples.withUnsafeMutableBytes { bytes in
            list[0] = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(bytes.count), mData: bytes.baseAddress)
            #expect(mediaExtAudioFileWrite(output, 4, UnsafeRawPointer(list.unsafeMutablePointer), 0) == 0)
        }
        #expect(mediaExtAudioFileDispose(output) == 0)
        #expect(mediaAudioFileClose(writer) == 0)

        file = nil
        let opened = url.path.withCString { path in
            withUnsafeMutablePointer(to: &file) { mediaAudioFileOpen(path, 1, 0, UnsafeMutableRawPointer($0)) }
        }
        #expect(opened == 0)
        let reader = try #require(file)
        defer { #expect(mediaAudioFileClose(reader) == 0) }
        extended = nil
        let readWrapped = withUnsafeMutablePointer(to: &extended) {
            mediaExtAudioFileWrap(reader, 0, UnsafeMutableRawPointer($0))
        }
        #expect(readWrapped == 0)
        let input = try #require(extended)
        defer { #expect(mediaExtAudioFileDispose(input) == 0) }
        #expect(setFormat(input) == 0)
        var borrowed: UnsafeMutableRawPointer?
        var size = UInt32(MemoryLayout<UnsafeMutableRawPointer>.size)
        let property = withUnsafeMutablePointer(to: &borrowed) {
            mediaExtAudioFileGetProperty(input, 0x6166_696C, &size, UnsafeMutableRawPointer($0))
        }
        #expect(property == 0)
        var actual = AudioStreamBasicDescription()
        size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        #expect(withUnsafeMutablePointer(to: &actual) {
            mediaExtAudioFileGetProperty(input, 0x6666_6D74, &size, UnsafeMutableRawPointer($0))
        } == 0)
        #expect(actual.mSampleRate == 48_000)
        #expect(mediaExtAudioFileSeek(input, 1) == 0)
        var position: Int64 = -1
        #expect(mediaExtAudioFileTell(input, &position) == 0)
        #expect(position == 1)
        var result = [Int16](repeating: 0, count: 3)
        result.withUnsafeMutableBytes { bytes in
            list[0] = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(bytes.count), mData: bytes.baseAddress)
            var frames: UInt32 = 3
            #expect(mediaExtAudioFileRead(input, &frames, UnsafeMutableRawPointer(list.unsafeMutablePointer)) == 0)
            #expect(frames == 3)
        }
        #expect(result == [-8192, 0, 16384])
    }
}
