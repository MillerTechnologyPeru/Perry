import AudioToolbox
import CoreAudioTypes
import Foundation
import PerryMediaAudioBridge
import Testing

private final class AudioProbe: @unchecked Sendable {
    private let lock = NSLock()
    private var properties: [UInt32] = []
    private var packets = Data()
    private var notifications: [UInt32] = []
    private var identity = true
    var handle: UnsafeMutableRawPointer?

    func property(_ id: UInt32, _ stream: UnsafeMutableRawPointer?) {
        lock.withLock { properties.append(id); identity = identity && stream == handle }
    }
    func packet(_ bytes: UnsafeRawPointer?, _ size: UInt32) {
        if let bytes { lock.withLock { packets.append(bytes.assumingMemoryBound(to: UInt8.self), count: Int(size)) } }
    }
    func notify(_ flags: UInt32) { lock.withLock { notifications.append(flags) } }
    var snapshot: ([UInt32], Data, [UInt32], Bool) {
        lock.withLock { (properties, packets, notifications, identity) }
    }
}

private let streamProperty: StreamPropertyProc = { user, stream, id, _ in
    if let user { Unmanaged<AudioProbe>.fromOpaque(user).takeUnretainedValue().property(id, stream) }
}
private let streamPackets: StreamPacketsProc = { user, size, _, data, _ in
    if let user { Unmanaged<AudioProbe>.fromOpaque(user).takeUnretainedValue().packet(data, size) }
}
private let unitRender: UnitRenderProc = { user, _, _, _, frames, data in
    guard let data else { return -1 }
    let list = UnsafeMutableAudioBufferListPointer(data.assumingMemoryBound(to: AudioBufferList.self))
    for buffer in list {
        if let samples = buffer.mData?.assumingMemoryBound(to: Float.self) {
            for i in 0..<Int(frames) { samples[i] = 0.5 }
        }
    }
    return 0
}
private let unitNotify: UnitRenderProc = { user, flags, _, _, _, _ in
    if let user { Unmanaged<AudioProbe>.fromOpaque(user).takeUnretainedValue().notify(flags?.pointee ?? 0) }
    return 0
}

struct AudioUnitAndStreamTests {
    @Test func parsesIncrementalWave() throws {
        func little<T: FixedWidthInteger>(_ value: T) -> Data {
            var value = value.littleEndian
            return withUnsafeBytes(of: &value) { Data($0) }
        }
        let samples = (0..<128).reduce(into: Data()) { $0.append(little(Int16($1 * 100))) }
        var wave = Data("RIFF".utf8)
        wave.append(little(UInt32(36 + samples.count)))
        wave.append(Data("WAVEfmt ".utf8))
        wave.append(little(UInt32(16)))
        wave.append(little(UInt16(1)))
        wave.append(little(UInt16(1)))
        wave.append(little(UInt32(48_000)))
        wave.append(little(UInt32(96_000)))
        wave.append(little(UInt16(2)))
        wave.append(little(UInt16(16)))
        wave.append(Data("data".utf8))
        wave.append(little(UInt32(samples.count)))
        wave.append(samples)
        let probe = AudioProbe()
        let user = Unmanaged.passUnretained(probe).toOpaque()
        var stream: UnsafeMutableRawPointer?
        #expect(mediaStreamOpen(user, streamProperty, streamPackets, 0, &stream) == 0)
        let handle = try #require(stream)
        defer { #expect(mediaStreamClose(handle) == 0) }
        probe.handle = handle
        for start in stride(from: 0, to: wave.count, by: 32) {
            let end = min(start + 32, wave.count)
            #expect(wave.withUnsafeBytes { mediaStreamParse(handle, UInt32(end - start), $0.baseAddress! + start, 0) } == 0)
        }
        let (properties, bytes, _, identity) = probe.snapshot
        #expect(properties.contains(0x7265_6479))
        #expect(bytes == samples)
        #expect(identity)
        var size: UInt32 = 0
        var writable: UInt8 = 1
        #expect(mediaStreamInfo(handle, 0x6466_6D74, &size, &writable) == 0)
        #expect(size == MemoryLayout<AudioStreamBasicDescription>.size)
        #expect(writable == 0)
        var format = AudioStreamBasicDescription()
        #expect(withUnsafeMutablePointer(to: &format) { mediaStreamGet(handle, 0x6466_6D74, &size, $0) } == 0)
        #expect(format.mSampleRate == 48_000)

        let closing = AudioProbe()
        let closeOnProperty: StreamPropertyProc = { user, stream, id, _ in
            guard let user else { return }
            let probe = Unmanaged<AudioProbe>.fromOpaque(user).takeUnretainedValue()
            probe.property(id, stream)
            if probe.snapshot.0.count == 1 {
                #expect(mediaStreamClose(stream) == 0)
            }
        }
        let context = Unmanaged.passUnretained(closing).toOpaque()
        var second: UnsafeMutableRawPointer?
        #expect(mediaStreamOpen(context, closeOnProperty, streamPackets, 0, &second) == 0)
        closing.handle = try #require(second)
        _ = wave.withUnsafeBytes { mediaStreamParse(second, UInt32(wave.count), $0.baseAddress, 0) }
        #expect(closing.snapshot.0.count == 1)
        #expect(closing.snapshot.1.isEmpty)
        #expect(closing.snapshot.3)
    }

    @Test func rendersThroughUnitAndRemovesNotify() throws {
        var description = AudioComponentDescription()
        description.componentType = 0x6175_6F75
        description.componentSubType = 0x6765_6E72
        let probe = AudioProbe()
        let user = Unmanaged.passUnretained(probe).toOpaque()
        var unit: UnsafeMutableRawPointer?
        #expect(withUnsafePointer(to: &description) { mediaUnitNew($0, user, &unit) } == 0)
        let handle = try #require(unit)
        defer { #expect(mediaUnitDispose(handle) == 0) }
        #expect(mediaUnitCallback(handle, 0, unitRender, user) == 0)
        let notify = unsafeBitCast(unitNotify, to: UnsafeMutableRawPointer.self)
        #expect(mediaUnitHook(handle, 1, 0, notify, user, 1) == 0)
        #expect(mediaUnitCall(handle, 0, 0, 0, 0, nil, nil) == 0)
        let buffers = AudioBufferList.allocate(maximumBuffers: 2)
        defer { free(buffers.unsafeMutablePointer) }
        buffers[0] = AudioBuffer(mNumberChannels: 1, mDataByteSize: 0, mData: nil)
        buffers[1] = AudioBuffer(mNumberChannels: 1, mDataByteSize: 0, mData: nil)
        var time = AudioTimeStamp()
        var flags: UInt32 = 0
        #expect(withUnsafePointer(to: &time) {
            mediaUnitRender(handle, &flags, $0, 0, 8, buffers.unsafeMutablePointer)
        } == 0)
        #expect(probe.snapshot.2.count == 2)
        for buffer in buffers {
            let samples = try #require(buffer.mData).assumingMemoryBound(to: Float.self)
            #expect(samples[0] == 0.5)
        }
        #expect(mediaUnitHook(handle, 1, 0, notify, user, 0) == 0)
        #expect(mediaUnitCall(handle, 1, 0, 0, 0, nil, nil) == 0)
    }
}
