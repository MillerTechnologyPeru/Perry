import CoreAudioTypes
import Foundation
import PerryMediaAudioBridge
import Testing

private func pcm(bits: UInt32, flags: UInt32) -> AudioStreamBasicDescription {
    var format = AudioStreamBasicDescription()
    format.mSampleRate = 48_000
    format.mFormatID = kAudioFormatLinearPCM
    format.mFormatFlags = flags
    format.mBytesPerPacket = bits / 8
    format.mFramesPerPacket = 1
    format.mBytesPerFrame = bits / 8
    format.mChannelsPerFrame = 1
    format.mBitsPerChannel = bits
    return format
}

private func withConverter(_ body: (UnsafeMutableRawPointer) throws -> Void) throws {
    var input = pcm(bits: 16, flags: 4 | 8)
    var output = pcm(bits: 32, flags: 1 | 8)
    var handle: UnsafeMutableRawPointer?
    let status = withUnsafePointer(to: &input) { source in
        withUnsafePointer(to: &output) { destination in
            withUnsafeMutablePointer(to: &handle) { result in
                mediaAudioConverterNew(UnsafeRawPointer(source), UnsafeRawPointer(destination), UnsafeMutableRawPointer(result))
            }
        }
    }
    #expect(status == 0)
    let converter = try #require(handle)
    defer { #expect(mediaAudioConverterDispose(converter) == 0) }
    try body(converter)
}

private struct InputState {
    var data: UnsafeMutableRawPointer
    var remaining: UInt32
    var calls: UInt32 = 0
    var error: Int32 = 0
}

private func provideInput(
    _ converter: UnsafeMutableRawPointer?, _ packets: UnsafeMutablePointer<UInt32>?,
    _ list: UnsafeMutableRawPointer?, _ descriptions: UnsafeMutableRawPointer?, _ user: UnsafeMutableRawPointer?
) -> Int32 {
    guard converter != nil, let packets, let list, let user else { return -50 }
    let state = user.assumingMemoryBound(to: InputState.self)
    state.pointee.calls += 1
    if state.pointee.error != 0 { return state.pointee.error }
    let count = min(packets.pointee, state.pointee.remaining)
    packets.pointee = count
    if count > 0 {
        list.assumingMemoryBound(to: AudioBufferList.self).pointee.mBuffers =
            AudioBuffer(mNumberChannels: 1, mDataByteSize: count * 2, mData: state.pointee.data)
        state.pointee.data += Int(count * 2)
        state.pointee.remaining -= count
    }
    return 0
}

struct AudioConverterTests {
    @Test func convertsPCMAndResets() throws {
        try withConverter { converter in
            let input: [Int16] = [.min, -16384, 0, 16384]
            var output = [Float](repeating: 0, count: input.count)
            var size = UInt32(output.count * MemoryLayout<Float>.size)
            let status = input.withUnsafeBytes { source in
                output.withUnsafeMutableBytes { destination in
                    mediaAudioConverterConvertBuffer(converter, UInt32(source.count), source.baseAddress, &size, destination.baseAddress)
                }
            }
            #expect(status == 0)
            #expect(size == 16)
            #expect(output == [-1, -0.5, 0, 0.5])
            #expect(mediaAudioConverterReset(converter) == 0)
        }
    }

    @Test func fillsFromCallbackAndPropagatesErrors() throws {
        try withConverter { converter in
            var input: [Int16] = [.min, 0, 16384]
            var output = [Float](repeating: 0, count: input.count)
            let list = AudioBufferList.allocate(maximumBuffers: 1)
            defer { free(list.unsafeMutablePointer) }
            try input.withUnsafeMutableBytes { source in
                try output.withUnsafeMutableBytes { destination in
                    list[0] = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(destination.count), mData: destination.baseAddress)
                    var state = InputState(data: try #require(source.baseAddress), remaining: 3)
                    var packets: UInt32 = 3
                    let status = withUnsafeMutablePointer(to: &state) {
                        mediaAudioConverterFillComplexBuffer(converter, provideInput, UnsafeMutableRawPointer($0),
                                                             &packets, UnsafeMutableRawPointer(list.unsafeMutablePointer), nil)
                    }
                    #expect(status == 0)
                    #expect(packets == 3)
                    #expect(state.calls > 0)
                    state.error = -1234
                    packets = 3
                    let failure = withUnsafeMutablePointer(to: &state) {
                        mediaAudioConverterFillComplexBuffer(converter, provideInput, UnsafeMutableRawPointer($0),
                                                             &packets, UnsafeMutableRawPointer(list.unsafeMutablePointer), nil)
                    }
                    #expect(failure == -1234)
                    #expect(packets == 0)
                }
            }
            #expect(output == [-1, 0, 0.5])
        }
    }

    @Test func readsPropertiesAndRejectsInvalidHandles() throws {
        try withConverter { converter in
            var size: UInt32 = 0
            var writable: UInt8 = 99
            let inputDescription: UInt32 = 0x6163_6964
            #expect(mediaAudioConverterGetPropertyInfo(converter, inputDescription, &size, &writable) == 0)
            #expect(size == 40)
            #expect(writable == 0)
            var description = AudioStreamBasicDescription()
            let status = withUnsafeMutablePointer(to: &description) {
                mediaAudioConverterGetProperty(converter, inputDescription, &size, UnsafeMutableRawPointer($0))
            }
            #expect(status == 0)
            #expect(description.mBitsPerChannel == 16)
            var channel: Int32 = 0
            let set = withUnsafePointer(to: &channel) {
                mediaAudioConverterSetProperty(converter, 0x6368_6D70, 4, UnsafeRawPointer($0))
            }
            #expect(set == 0)
        }
        #expect(mediaAudioConverterDispose(nil) == -50)
        #expect(mediaAudioConverterReset(nil) == -50)
        #expect(mediaAudioConverterNew(nil, nil, nil) == -50)
    }
}
