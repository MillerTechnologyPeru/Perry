import PerryObjCInterop
#if PERRY_MEDIA_CORE_MIDI
import CoreMIDI
#endif

// MIDIPacketList, as arm64 lays it out: the packet count (UInt32), then
// packets, each a MIDITimeStamp (UInt64), a length (UInt16) and its bytes,
// the next packet at the next 4-byte boundary. Structures are packed to 4,
// so the first packet's timestamp is at 4.

enum PacketList {
    static let header = 4, packetHeader = 10

    /// Where the packet after the one at offset starts.
    static func next(_ list: UnsafeRawPointer, _ offset: Int) -> Int {
        let length = Int(list.loadUnaligned(fromByteOffset: offset + 8, as: UInt16.self))
        #if arch(arm) || arch(arm64)
        return (offset + packetHeader + length + 3) & ~3
        #else
        return offset + packetHeader + length
        #endif
    }

    /// The list's packets: their timestamps and bytes.
    static func packets(_ list: UnsafeRawPointer) -> [(time: UInt64, bytes: [UInt8])] {
        let count = Int(list.loadUnaligned(as: UInt32.self))
        var packets: [(time: UInt64, bytes: [UInt8])] = []
        packets.reserveCapacity(count)
        var offset = header
        for _ in 0..<count {
            let time = list.loadUnaligned(fromByteOffset: offset, as: UInt64.self)
            let length = Int(list.loadUnaligned(fromByteOffset: offset + 8, as: UInt16.self))
            packets.append((time, Array(UnsafeRawBufferPointer(start: list + offset + packetHeader, count: length))))
            offset = next(list, offset)
        }
        return packets
    }

    /// A new list of these packets, to be deallocated by the caller.
    static func make(_ packets: [(time: UInt64, bytes: [UInt8])]) -> UnsafeMutableRawPointer {
        let size = packets.reduce(header) { ($0 + packetHeader + $1.bytes.count + 3) & ~3 }
        let list = UnsafeMutableRawPointer.allocate(byteCount: max(size, header + packetHeader), alignment: 8)
        list.storeBytes(of: UInt32(packets.count), as: UInt32.self)
        var offset = header
        for packet in packets {
            list.storeBytes(of: packet.time, toByteOffset: offset, as: UInt64.self)
            list.storeBytes(of: UInt16(packet.bytes.count), toByteOffset: offset + 8, as: UInt16.self)
            packet.bytes.withUnsafeBytes { (list + offset + packetHeader).copyMemory(from: $0.baseAddress!, byteCount: $0.count) }
            offset = next(list, offset)
        }
        return list
    }
}

/// An empty list; its first packet, where MIDIPacketListAdd adds.
@c(_MIDIPacketListInit)
public func MIDIPacketListInit(_ list: UnsafeMutableRawPointer) -> UnsafeMutableRawPointer {
    list.storeBytes(of: 0, as: UInt32.self)
    return list + PacketList.header
}

/// Adds an event's bytes at the current packet: into it, when it has the
/// same timestamp and neither it nor the event is a system exclusive;
/// otherwise as a new packet after it. The packet added to; NULL when the
/// list (of listSize bytes) has no room, or the time is before the current
/// packet's. No bytes add nothing, and the current packet is answered.
@c(_MIDIPacketListAdd)
public func MIDIPacketListAdd(_ list: UnsafeMutableRawPointer, _ listSize: UInt, _ current: UnsafeMutableRawPointer,
                              _ time: UInt64, _ count: UInt, _ data: UnsafePointer<UInt8>) -> UnsafeMutableRawPointer? {
    #if PERRY_MEDIA_CORE_MIDI
    guard let capacity = Int(exactly: listSize), let size = Int(exactly: count) else { return nil }
    return CoreMIDI.MIDIPacketListAdd(list.assumingMemoryBound(to: MIDIPacketList.self), capacity,
        current.assumingMemoryBound(to: MIDIPacket.self), time, size, data).map(UnsafeMutableRawPointer.init)
    #else
    guard count > 0 else { return current }
    let packets = Int(list.loadUnaligned(as: UInt32.self))
    let offset = current - list
    var target = offset
    if packets > 0 {
        let currentTime = list.loadUnaligned(fromByteOffset: offset, as: UInt64.self)
        guard time >= currentTime else { return nil }
        let length = Int(list.loadUnaligned(fromByteOffset: offset + 8, as: UInt16.self))
        let systemExclusive = data[0] == 0xF0 || (length > 0 && list.load(fromByteOffset: offset + PacketList.packetHeader, as: UInt8.self) == 0xF0)
        if time == currentTime, !systemExclusive {
            guard offset + PacketList.packetHeader + length + Int(count) <= Int(listSize) else { return nil }
            (list + offset + PacketList.packetHeader + length).copyMemory(from: data, byteCount: Int(count))
            list.storeBytes(of: UInt16(truncatingIfNeeded: length + Int(count)), toByteOffset: offset + 8, as: UInt16.self)
            return current
        }
        target = PacketList.next(list, offset)
    }
    guard target + PacketList.packetHeader + Int(count) <= Int(listSize) else { return nil }
    list.storeBytes(of: time, toByteOffset: target, as: UInt64.self)
    list.storeBytes(of: UInt16(truncatingIfNeeded: count), toByteOffset: target + 8, as: UInt16.self)
    (list + target + PacketList.packetHeader).copyMemory(from: data, byteCount: Int(count))
    list.storeBytes(of: UInt32(packets + 1), as: UInt32.self)
    return list + target
    #endif
}

#if PERRY_MEDIA_CORE_MIDI
@c(_MIDIEventListInit)
public func MIDIEventListInit(_ list: UnsafeMutableRawPointer, _ protocolID: Int32) -> UnsafeMutableRawPointer? {
    guard let kind = MIDIProtocolID(rawValue: protocolID) else { return nil }
    return UnsafeMutableRawPointer(CoreMIDI.MIDIEventListInit(list.assumingMemoryBound(to: MIDIEventList.self), kind))
}

@c(_MIDIEventListAdd)
public func MIDIEventListAdd(_ list: UnsafeMutableRawPointer, _ listSize: UInt, _ current: UnsafeMutableRawPointer,
                             _ time: UInt64, _ count: UInt, _ words: UnsafePointer<UInt32>) -> UnsafeMutableRawPointer? {
    guard let capacity = Int(exactly: listSize), let size = Int(exactly: count) else { return nil }
    return CoreMIDI.MIDIEventListAdd(list.assumingMemoryBound(to: MIDIEventList.self), capacity,
        current.assumingMemoryBound(to: MIDIEventPacket.self), time, size, words).map(UnsafeMutableRawPointer.init)
}
#endif
