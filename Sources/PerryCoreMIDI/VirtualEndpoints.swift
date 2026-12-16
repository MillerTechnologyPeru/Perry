@_spi(MIDIHost) import CoreMIDI
@_spi(Transport) import MIDI
import Foundation
import PerryObjCInterop

func virtualName(_ name: UnsafeMutableRawPointer?) -> NSString {
    (name.map { String(objCArgument: $0) } ?? "") as NSString
}

@c(_MIDISourceCreate)
public func MIDISourceCreate(_ client: UInt32, _ name: UnsafeMutableRawPointer?,
                             _ result: UnsafeMutablePointer<UInt32>?) -> Int32 {
    guard let result else { return MIDIStatus.paramErr }
    return CoreMIDI.MIDISourceCreate(client, virtualName(name), result)
}

@c(_MIDIDestinationCreate)
public func MIDIDestinationCreate(_ client: UInt32, _ name: UnsafeMutableRawPointer?, _ proc: ReadProc?,
                                  _ context: UnsafeMutableRawPointer?, _ result: UnsafeMutablePointer<UInt32>?) -> Int32 {
    guard let result, let proc else { return MIDIStatus.paramErr }
    let callback = Unchecked(proc)
    return CoreMIDI.MIDIDestinationCreate(client, virtualName(name), { packets, user, connection in
        callback.value(UnsafeRawPointer(packets), user, connection)
    }, context, result)
}

@c(_MIDIEndpointDispose)
public func MIDIEndpointDispose(_ endpoint: UInt32) -> Int32 {
    let status = CoreMIDI.MIDIEndpointDispose(endpoint)
    if status == 0 { MIDIServices.lock.withLock { MIDIProperties.remove(endpoint) } }
    return status
}

@c(_MIDIReceived)
public func MIDIReceived(_ source: UInt32, _ packets: UnsafeRawPointer?) -> Int32 {
    guard let packets else { return MIDIStatus.paramErr }
    return CoreMIDI.MIDIReceived(source, packets.assumingMemoryBound(to: MIDIPacketList.self))
}

func virtualEndpointType(_ endpoint: UInt32) -> Int32? {
    guard endpoint != 0 else { return nil }
    if (0..<CoreMIDI.MIDIGetNumberOfSources()).contains(where: { CoreMIDI.MIDIGetSource($0) == endpoint }) { return 2 }
    if (0..<CoreMIDI.MIDIGetNumberOfDestinations()).contains(where: { CoreMIDI.MIDIGetDestination($0) == endpoint }) { return 3 }
    return nil
}

func isVirtualEndpoint(_ endpoint: UInt32) -> Bool { virtualEndpointType(endpoint) != nil }

// AudioToolbox and CoreMIDI are separate shared libraries. Route through
// the provider that owns the guest's endpoints, including ALSA devices.
@c(_perry_MIDISendBytes)
public func sendSequencerBytes(_ endpoint: UInt32, _ bytes: UnsafePointer<UInt8>?, _ count: UInt32) -> Int32 {
    guard let bytes, count > 0, count <= UInt16.max else { return MIDIStatus.paramErr }
    let data = Array(UnsafeBufferPointer(start: bytes, count: Int(count)))
    if CoreMIDI.MIDIObjectName(endpoint) != nil {
        let list = PacketList.make([(0, data)])
        defer { list.deallocate() }
        return CoreMIDI.MIDISendToEndpoint(endpoint, list.assumingMemoryBound(to: MIDIPacketList.self))
    }
    guard let sequencer = MIDIServices.sequencer else { return MIDIStatus.objectNotFound }
    let address = MIDIServices.lock.withLock { () -> ALSAMIDIAddress? in
        guard let object = MIDIServices.endpoints[endpoint], object.online, !object.port.isSource else { return nil }
        return object.port.address
    }
    guard let address else { return MIDIStatus.objectNotFound }
    return sequencer.send([(0, data)], to: address, delayNanoseconds: hostDelay) ? 0 : MIDIStatus.noConnection
}
