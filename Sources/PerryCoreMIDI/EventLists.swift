@_spi(MIDIHost) import CoreMIDI

enum MIDIBlockRuntime {
    typealias Copy = @convention(c) (UnsafeRawPointer) -> UnsafeRawPointer?
    typealias Release = @convention(c) (UnsafeRawPointer) -> Void
    nonisolated(unsafe) static var copy: Copy?
    nonisolated(unsafe) static var release: Release?

    static func load(_ lookup: (String) -> UnsafeMutableRawPointer?) {
        guard let copy = lookup("__Block_copy"), let release = lookup("__Block_release") else { return }
        self.copy = unsafeBitCast(copy, to: Copy.self)
        self.release = unsafeBitCast(release, to: Release.self)
    }
}

private final class ReceiveBlock: @unchecked Sendable {
    typealias Invoke = @convention(c) (UnsafeRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer?) -> Void
    private let block: UnsafeRawPointer
    private let release: MIDIBlockRuntime.Release

    init?(_ block: UnsafeRawPointer?) {
        guard let block, let release = MIDIBlockRuntime.release,
              let retained = MIDIBlockRuntime.copy?(block) else { return nil }
        self.block = retained
        self.release = release
    }

    deinit { release(block) }

    func call(_ list: UnsafePointer<MIDIEventList>, _ context: UnsafeMutableRawPointer?) {
        // Block ABI prefix: isa, flags, reserved, then the invoke pointer.
        let invoke = block.load(fromByteOffset: MemoryLayout<UnsafeRawPointer>.size + 8, as: Invoke.self)
        invoke(block, UnsafeRawPointer(list), context)
    }
}

@c(_MIDIInputPortCreateWithProtocol)
public func MIDIInputPortCreateWithProtocol(_ client: MIDIObjectRef, _ name: UnsafeMutableRawPointer?,
                                            _ protocolID: Int32, _ result: UnsafeMutablePointer<MIDIObjectRef>?,
                                            _ block: UnsafeRawPointer?) -> Int32 {
    guard let result, let version = MIDIProtocolID(rawValue: protocolID),
          let read = ReceiveBlock(block) else { return MIDIStatus.paramErr }
    return CoreMIDI.MIDIInputPortCreateWithProtocol(client, virtualName(name), version, result) { read.call($0, $1) }
}

@c(_MIDISourceCreateWithProtocol)
public func MIDISourceCreateWithProtocol(_ client: MIDIObjectRef, _ name: UnsafeMutableRawPointer?,
                                         _ protocolID: Int32, _ result: UnsafeMutablePointer<MIDIObjectRef>?) -> Int32 {
    guard let result, let version = MIDIProtocolID(rawValue: protocolID) else { return MIDIStatus.paramErr }
    return CoreMIDI.MIDISourceCreateWithProtocol(client, virtualName(name), version, result)
}

@c(_MIDIDestinationCreateWithProtocol)
public func MIDIDestinationCreateWithProtocol(_ client: MIDIObjectRef, _ name: UnsafeMutableRawPointer?,
                                              _ protocolID: Int32, _ result: UnsafeMutablePointer<MIDIObjectRef>?,
                                              _ block: UnsafeRawPointer?) -> Int32 {
    guard let result, let version = MIDIProtocolID(rawValue: protocolID),
          let read = ReceiveBlock(block) else { return MIDIStatus.paramErr }
    return CoreMIDI.MIDIDestinationCreateWithProtocol(client, virtualName(name), version, result) { read.call($0, $1) }
}

@c(_MIDISendEventList)
public func MIDISendEventList(_ port: MIDIObjectRef, _ destination: MIDIObjectRef, _ list: UnsafeRawPointer?) -> Int32 {
    guard let list else { return MIDIStatus.paramErr }
    return CoreMIDI.MIDISendEventList(port, destination, list.assumingMemoryBound(to: MIDIEventList.self))
}

@c(_MIDIReceivedEventList)
public func MIDIReceivedEventList(_ source: MIDIObjectRef, _ list: UnsafeRawPointer?) -> Int32 {
    guard let list else { return MIDIStatus.paramErr }
    return CoreMIDI.MIDIReceivedEventList(source, list.assumingMemoryBound(to: MIDIEventList.self))
}
