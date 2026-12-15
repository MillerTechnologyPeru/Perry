import AudioToolbox
import CoreAudioTypes
import Dispatch
import Foundation
import PerryMediaAudioBridge
import Testing

private final class QueueProbe: @unchecked Sendable {
    let played = DispatchSemaphore(value: 0)
    let released = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var expected: UnsafeMutableRawPointer?
    private var matched = false

    func expect(_ buffer: UnsafeMutableRawPointer) { lock.withLock { expected = buffer } }
    func record(_ context: UnsafeMutableRawPointer?, _ buffer: UnsafeMutableRawPointer?) {
        lock.withLock { matched = context == UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque()) && buffer == expected }
        played.signal()
    }
    var didMatch: Bool { lock.withLock { matched } }
}

private let queueOutput: MediaQueueOutputProc = { user, context, buffer in
    guard let user else { return }
    Unmanaged<QueueProbe>.fromOpaque(user).takeUnretainedValue().record(context, buffer)
}
private let queueRelease: MediaQueueReleaseProc = { context in
    guard let context else { return }
    Unmanaged<QueueProbe>.fromOpaque(context).takeUnretainedValue().released.signal()
}

struct AudioQueueTests {
    @Test func rendersOfflineAndReleasesCallbackContext() throws {
        var format = AudioStreamBasicDescription()
        format.mSampleRate = 48_000
        format.mFormatID = kAudioFormatLinearPCM
        format.mFormatFlags = kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked
        format.mBytesPerPacket = 4
        format.mFramesPerPacket = 1
        format.mBytesPerFrame = 4
        format.mChannelsPerFrame = 1
        format.mBitsPerChannel = 32
        let probe = QueueProbe()
        let context = Unmanaged.passUnretained(probe).toOpaque()
        var queue: UnsafeMutableRawPointer?
        let status = withUnsafePointer(to: &format) { description in
            withUnsafeMutablePointer(to: &queue) { result in
                mediaQueueNew(UnsafeRawPointer(description), queueOutput, context, context, queueRelease, UnsafeMutableRawPointer(result))
            }
        }
        #expect(status == 0)
        let handle = try #require(queue)
        #expect(withUnsafePointer(to: &format) { mediaQueueOfflineFormat(handle, UnsafeRawPointer($0), nil) } == 0)
        var input: UnsafeMutableRawPointer?
        #expect(withUnsafeMutablePointer(to: &input) { mediaQueueAllocate(handle, 16, 0, UnsafeMutableRawPointer($0)) } == 0)
        let inputBuffer = try #require(input)
        let buffer = inputBuffer.assumingMemoryBound(to: AudioQueueBuffer.self)
        let samples: [Float] = [0.25, -0.5, 0.75, 0]
        samples.withUnsafeBytes { buffer.pointee.mAudioData.copyMemory(from: $0.baseAddress!, byteCount: $0.count) }
        buffer.pointee.mAudioDataByteSize = 16
        probe.expect(inputBuffer)
        #expect(mediaQueueEnqueue(handle, inputBuffer, 0, nil) == 0)
        var output: UnsafeMutableRawPointer?
        #expect(withUnsafeMutablePointer(to: &output) { mediaQueueAllocate(handle, 16, 0, UnsafeMutableRawPointer($0)) } == 0)
        let outputBuffer = try #require(output)
        #expect(mediaQueueStart(handle, nil) == 0)
        var time = AudioTimeStamp()
        #expect(withUnsafePointer(to: &time) { mediaQueueOfflineRender(handle, UnsafeRawPointer($0), outputBuffer, 4) } == 0)
        let rendered = outputBuffer.assumingMemoryBound(to: AudioQueueBuffer.self).pointee
        #expect(rendered.mAudioDataByteSize == 16)
        let actual = Array(UnsafeBufferPointer(start: rendered.mAudioData.assumingMemoryBound(to: Float.self), count: 4))
        #expect(actual == samples)
        #expect(probe.played.wait(timeout: .now() + 3) == .success)
        #expect(probe.didMatch)
        #expect(mediaQueueDispose(handle, 1) == 0)
        #expect(probe.released.wait(timeout: .now() + 3) == .success)
    }
}
