@_spi(Transport) import MIDI
import Dispatch

/// Converts a guest host timestamp to a delay on the ALSA output queue.
func hostDelay(_ time: UInt64) -> UInt64 {
    guard time != 0 else { return 0 }
    let now = LibSystem.now()
    return time > now ? LibSystem.nanoseconds(time - now) : 0
}

private func physicalDestination(_ endpoint: MIDIObjectRef) -> ALSAMIDIAddress? {
    MIDIHardware.query {
        guard let value = MIDIServices.endpoints[endpoint], value.online, !value.port.isSource else { return nil }
        return value.port.address
    }
}

@c(_MIDIFlushOutput)
public func MIDIFlushOutput(_ endpoint: MIDIObjectRef) -> Int32 {
    if endpoint == 0 { return MIDIServices.sequencer?.flush() == false ? MIDIStatus.noConnection : 0 }
    #if PERRY_MEDIA_CORE_MIDI
    if virtualEndpointType(endpoint) == 3 { return 0 }
    #endif
    guard let address = physicalDestination(endpoint), let sequencer = MIDIServices.transport else {
        return MIDIStatus.objectNotFound
    }
    return sequencer.flush(address) ? 0 : MIDIStatus.noConnection
}

@c(_MIDIRestart)
public func MIDIRestart() -> Int32 {
    _ = MIDIServices.sequencer
    let status = MIDIFlushOutput(0)
    MIDIServices.lock.withLock { MIDIServices.update(notifying: true) }
    return status
}

private let sysexQueue = DispatchQueue(label: "com.perry.coremidi.sysex")
private typealias SysexCompletion = @convention(c) (UnsafeMutableRawPointer) -> Void

@c(_MIDISendSysex)
public func MIDISendSysex(_ request: UnsafeMutableRawPointer?) -> Int32 {
    guard let request else { return MIDIStatus.paramErr }
    // The request uses natural C alignment. Its byte count and Boolean
    // follow the data pointer, with the completion pointer aligned again.
    let pointerSize = MemoryLayout<UnsafeRawPointer>.size
    let countOffset = pointerSize * 2
    let completeOffset = countOffset + 4
    let completionOffset = countOffset + 8
    let destination = request.load(as: MIDIObjectRef.self)
    let address = physicalDestination(destination)
    #if PERRY_MEDIA_CORE_MIDI
    guard address != nil || virtualEndpointType(destination) == 3 else { return MIDIStatus.objectNotFound }
    #else
    guard address != nil else { return MIDIStatus.objectNotFound }
    #endif
    let count = Int(request.load(fromByteOffset: countOffset, as: UInt32.self))
    guard request.load(fromByteOffset: completeOffset, as: UInt8.self) == 0, count > 0,
          let data = request.load(fromByteOffset: pointerSize, as: UnsafePointer<UInt8>?.self) else {
        return MIDIStatus.paramErr
    }
    let context = Unchecked((request, data))
    sysexQueue.async {
        let (request, data) = context.value
        func cancelled() -> Bool { request.load(fromByteOffset: completeOffset, as: UInt8.self) != 0 }
        func advance(_ sent: Int) {
            request.storeBytes(of: data + sent, toByteOffset: pointerSize, as: UnsafePointer<UInt8>.self)
            request.storeBytes(of: UInt32(count - sent), toByteOffset: countOffset, as: UInt32.self)
        }
        if !cancelled(), let address, physicalDestination(destination) == address,
           let sequencer = MIDIServices.transport,
           sequencer.send([(0, Array(UnsafeBufferPointer(start: data, count: count)))],
                          to: address, delayNanoseconds: hostDelay) {
            advance(count)
        }
        #if PERRY_MEDIA_CORE_MIDI
        if address == nil {
            var offset = 0
            while offset < count && !cancelled() {
                let length = min(count - offset, Int(UInt16.max))
                guard sendSequencerBytes(destination, data + offset, UInt32(length)) == 0 else { break }
                offset += length
                advance(offset)
            }
        }
        #endif
        request.storeBytes(of: UInt8(1), toByteOffset: completeOffset, as: UInt8.self)
        let completion = request.load(fromByteOffset: completionOffset, as: SysexCompletion?.self)
        completion?(request)
    }
    return 0
}
