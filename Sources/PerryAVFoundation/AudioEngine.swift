import PerryObjCInterop

// AVAudioEngine, its nodes, AVAudioFormat and AVAudioPCMBuffer: the graph
// an app wires to play sound it makes itself. There is nothing to play to
// here yet, so an engine keeps its nodes and connections, starts and stops
// as asked, and a player node takes the buffers it is given and plays
// nothing.

@ObjCClass("AVAudioFormat")
open class AVAudioFormat: NSObject {
    var rate = 44100.0
    var channels: UInt32 = 2
    var interleaved = false
    /// AVAudioCommonFormat: other 0, float32 1, float64 2, int16 3, int32 4.
    var common = 1

    @ObjCMethod("init") public required override init() { super.init() }

    @ObjCMethod("initWithCommonFormat:sampleRate:channels:interleaved:")
    public required init(commonFormat: Int, sampleRate: Double, channels: UInt32, interleaved: Bool) {
        super.init()
        (common, rate, self.channels, self.interleaved) = (commonFormat, sampleRate, channels, interleaved)
    }

    @ObjCMethod("initStandardFormatWithSampleRate:channels:")
    public required init(standardFormatWithSampleRate sampleRate: Double, channels: UInt32) {
        super.init()
        (rate, self.channels) = (sampleRate, channels)
    }

    /// An AudioStreamBasicDescription: its rate, its format flags at offset
    /// 12, bits per channel at 32 and channels at 28; linear PCM of a
    /// common sample type is that common format.
    @ObjCMethod("initWithStreamDescription:")
    public required init(streamDescription: UnsafeRawPointer?) {
        super.init()
        if let streamDescription {
            rate = streamDescription.load(as: Double.self)
            channels = streamDescription.load(fromByteOffset: 28, as: UInt32.self)
            let id = streamDescription.load(fromByteOffset: 8, as: UInt32.self)
            let flags = streamDescription.load(fromByteOffset: 12, as: UInt32.self)
            let bits = streamDescription.load(fromByteOffset: 32, as: UInt32.self)
            interleaved = flags & 32 == 0
            if id == 0x6C70_636D {   // 'lpcm'
                common = flags & 1 != 0 ? (bits == 32 ? 1 : bits == 64 ? 2 : 0)
                    : flags & 4 != 0 ? (bits == 16 ? 3 : bits == 32 ? 4 : 0) : 0
            } else {
                common = 0
            }
        }
    }

    deinit {
        stream?.deallocate()
        if let description { ObjCRuntime.release(description) }
    }

    /// The AudioStreamBasicDescription, made when first asked for: linear
    /// PCM of the common format, packed, one frame a packet.
    private var stream: UnsafeMutableRawPointer?
    @ObjCMethod("streamDescription")
    func streamDescription() -> UnsafeRawPointer? {
        if let stream { return UnsafeRawPointer(stream) }
        let made = UnsafeMutableRawPointer.allocate(byteCount: 40, alignment: 8)
        made.initializeMemory(as: UInt8.self, repeating: 0, count: 40)
        // Float 1, signed integer 4, packed 8, non-interleaved 32.
        let bytes: UInt32 = common == 2 ? 8 : common == 3 ? 2 : 4
        let flags: UInt32 = (common == 1 || common == 2 ? 1 : 4) | 8 | (interleaved ? 0 : 32)
        let frameBytes = interleaved ? bytes * channels : bytes
        made.storeBytes(of: rate, as: Double.self)
        made.storeBytes(of: 0x6C70_636D as UInt32, toByteOffset: 8, as: UInt32.self)
        made.storeBytes(of: flags, toByteOffset: 12, as: UInt32.self)
        made.storeBytes(of: frameBytes, toByteOffset: 16, as: UInt32.self)   // bytes per packet
        made.storeBytes(of: 1 as UInt32, toByteOffset: 20, as: UInt32.self)   // frames per packet
        made.storeBytes(of: frameBytes, toByteOffset: 24, as: UInt32.self)   // bytes per frame
        made.storeBytes(of: channels, toByteOffset: 28, as: UInt32.self)
        made.storeBytes(of: bytes * 8, toByteOffset: 32, as: UInt32.self)
        stream = made
        return UnsafeRawPointer(made)
    }

    /// A CMAudioFormatDescription of the stream description, made once.
    private var description: UnsafeMutableRawPointer?
    @ObjCMethod("formatDescription")
    func formatDescription() -> UnsafeMutableRawPointer? {
        if let description { return description }
        var made: UnsafeMutableRawPointer?
        _ = CMAudioFormatDescriptionCreate(nil, streamDescription(), 0, nil, 0, nil, nil, &made)
        description = made
        return made
    }

    @ObjCMethod("sampleRate") func formatSampleRate() -> Double { rate }
    @ObjCMethod("channelCount") func formatChannelCount() -> UInt32 { channels }
    @ObjCMethod("isInterleaved") func isFormatInterleaved() -> Bool { interleaved }
    @ObjCMethod("commonFormat") func formatCommonFormat() -> Int { common }
    @ObjCMethod("isStandard") func isStandard() -> Bool { common == 1 && !interleaved }
    @ObjCMethod("copyWithZone:") func copy(zone: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? { ObjCRuntime.retain(objcObject) }
}

extension NSObject {
    // An AVAudioFormat's, asked of whatever the buffer was given.
    @ObjCMethod("channelCount") func audioChannelCount() -> UInt32
    @ObjCMethod("commonFormat") func audioCommonFormat() -> Int
    @ObjCMethod("isInterleaved") func audioIsInterleaved() -> Bool
}

@ObjCClass("AVAudioPCMBuffer")
open class AVAudioPCMBuffer: NSObject {
    var bufferFormat: NSObject?
    var capacity: UInt32 = 0
    var length: UInt32 = 0
    /// The samples: one block per channel, or one block of all of them
    /// when the format interleaves them, and the pointers to them that the
    /// channel data accessors give; zeroed when made.
    var samples: UnsafeMutableRawPointer?
    var channelPointers: UnsafeMutablePointer<UnsafeMutableRawPointer?>?
    var common = 1
    var channels: UInt32 = 0
    var interleaved = false

    @ObjCMethod("init") public required override init() { super.init() }

    deinit {
        if let bufferFormat { ObjCRuntime.release(bufferFormat.objcObject) }
        samples?.deallocate()
        channelPointers?.deallocate()
    }

    @ObjCMethod("initWithPCMFormat:frameCapacity:")
    public required init(pcmFormat: NSObject?, frameCapacity: UInt32) {
        super.init()
        bufferFormat = ObjCRuntime.retain(pcmFormat?.objcObject).map { NSObject($0) }
        capacity = frameCapacity
        guard let pcmFormat else { return }
        (common, channels, interleaved) = (pcmFormat.audioCommonFormat(), pcmFormat.audioChannelCount(), pcmFormat.audioIsInterleaved())
        let sampleSize = [1: 4, 2: 8, 3: 2, 4: 4][common] ?? 4
        let channelBytes = Int(frameCapacity) * sampleSize
        let total = max(channelBytes * Int(channels), 1)
        let block = UnsafeMutableRawPointer.allocate(byteCount: total, alignment: 16)
        block.initializeMemory(as: UInt8.self, repeating: 0, count: total)
        samples = block
        let count = interleaved ? 1 : Int(channels)
        let pointers = UnsafeMutablePointer<UnsafeMutableRawPointer?>.allocate(capacity: max(count, 1))
        for channel in 0..<count { pointers[channel] = block + channel * channelBytes }
        channelPointers = pointers
    }

    @ObjCMethod("format") func pcmFormat() -> NSObject? { bufferFormat }
    @ObjCMethod("frameCapacity") func frameCapacity() -> UInt32 { capacity }
    @ObjCMethod("frameLength") func frameLength() -> UInt32 { length }
    @ObjCMethod("setFrameLength:") func setFrameLength(_ length: UInt32) { self.length = min(length, capacity) }
    @ObjCMethod("stride") func stride() -> UInt { interleaved ? UInt(channels) : 1 }
    /// Each channel's samples, for the format's kind of sample alone, as on Darwin.
    @ObjCMethod("floatChannelData") func floatChannelData() -> UnsafeMutableRawPointer? { common == 1 ? channelPointers.map { UnsafeMutableRawPointer($0) } : nil }
    @ObjCMethod("int16ChannelData") func int16ChannelData() -> UnsafeMutableRawPointer? { common == 3 ? channelPointers.map { UnsafeMutableRawPointer($0) } : nil }
    @ObjCMethod("int32ChannelData") func int32ChannelData() -> UnsafeMutableRawPointer? { common == 4 ? channelPointers.map { UnsafeMutableRawPointer($0) } : nil }
}

/// A sound file to read. Files are not decoded here: opening one fails, as
/// it does on Darwin for a file it can't read, and an app does without it.
@ObjCClass("AVAudioFile")
open class AVAudioFile: NSObject {
    @ObjCMethod("init") public required override init() { super.init() }

    @ObjCMethod("initForReading:error:")
    public init?(forReading url: NSObject?, error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) {
        return nil
    }

    @ObjCMethod("initForReading:commonFormat:interleaved:error:")
    public init?(forReading url: NSObject?, commonFormat: Int, interleaved: Bool, error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) {
        return nil
    }

    @ObjCMethod("length") func fileLength() -> Int64 { 0 }
    @ObjCMethod("processingFormat") func processingFormat() -> NSObject? { nil }
    @ObjCMethod("fileFormat") func fileFormat() -> NSObject? { nil }
    @ObjCMethod("readIntoBuffer:error:")
    func read(into buffer: NSObject?, error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Bool { false }
}

@ObjCClass("AVAudioNode")
open class AVAudioNode: NSObject {
    var volume: Float = 1
    @ObjCMethod("init") public required override init() { super.init() }

    @ObjCMethod("reset") func reset() {}
    @ObjCMethod("numberOfInputs") func numberOfInputs() -> UInt { 1 }
    @ObjCMethod("numberOfOutputs") func numberOfOutputs() -> UInt { 1 }
    @ObjCMethod("engine") func engine() -> NSObject? { nil }
    @ObjCMethod("outputFormatForBus:") func outputFormat(forBus bus: UInt) -> NSObject? { nil }
    @ObjCMethod("inputFormatForBus:") func inputFormat(forBus bus: UInt) -> NSObject? { nil }
    @ObjCMethod("installTapOnBus:bufferSize:format:block:")
    func installTap(onBus bus: UInt, bufferSize: UInt32, format: NSObject?, block: NSObject?) {}
    @ObjCMethod("removeTapOnBus:") func removeTap(onBus bus: UInt) {}
}

@ObjCClass("AVAudioMixerNode")
open class AVAudioMixerNode: AVAudioNode {
    @ObjCMethod("outputVolume") func outputVolume() -> Float { volume }
    @ObjCMethod("setOutputVolume:") func setOutputVolume(_ volume: Float) { self.volume = volume }
}

@ObjCClass("AVAudioOutputNode")
open class AVAudioOutputNode: AVAudioNode {}

@ObjCClass("AVAudioInputNode")
open class AVAudioInputNode: AVAudioNode {}

@ObjCClass("AVAudioPlayerNode")
open class AVAudioPlayerNode: AVAudioNode {
    var playing = false

    @ObjCMethod("play") func play() { playing = true }
    @ObjCMethod("pause") func pause() { playing = false }
    @ObjCMethod("stop") func stop() { playing = false }
    @ObjCMethod("isPlaying") func isPlaying() -> Bool { playing }
    @ObjCMethod("volume") func playerVolume() -> Float { volume }
    @ObjCMethod("setVolume:") func setPlayerVolume(_ volume: Float) { self.volume = volume }
    @ObjCMethod("scheduleBuffer:completionHandler:") func scheduleBuffer(_ buffer: NSObject?, completionHandler: NSObject?) {}
    @ObjCMethod("scheduleBuffer:atTime:options:completionHandler:")
    func scheduleBuffer(_ buffer: NSObject?, at time: NSObject?, options: UInt, completionHandler: NSObject?) {}
    @ObjCMethod("scheduleFile:atTime:completionHandler:")
    func scheduleFile(_ file: NSObject?, at time: NSObject?, completionHandler: NSObject?) {}
}

@ObjCClass("AVAudioEngine")
open class AVAudioEngine: NSObject {
    var running = false
    var attached: [NSObject] = []
    var mixer: NSObject?
    var output: NSObject?
    var input: NSObject?

    @ObjCMethod("init") public required override init() { super.init() }

    deinit {
        for node in attached { ObjCRuntime.release(node.objcObject) }
    }

    /// A new node of the class, which the engine keeps by the wrapper it
    /// is given in.
    private func node(_ cls: ObjCClass) -> NSObject { NSObject(cls.pointer).newInstance() }

    @ObjCMethod("mainMixerNode")
    func mainMixerNode() -> NSObject {
        if mixer == nil { mixer = node(AVAudioMixerNode.objCClass) }
        return mixer!
    }

    @ObjCMethod("outputNode")
    func outputNode() -> NSObject {
        if output == nil { output = node(AVAudioOutputNode.objCClass) }
        return output!
    }

    @ObjCMethod("inputNode")
    func inputNode() -> NSObject {
        if input == nil { input = node(AVAudioInputNode.objCClass) }
        return input!
    }

    @ObjCMethod("attachNode:")
    func attach(_ node: NSObject?) {
        guard let node, !attached.contains(where: { $0.objcObject == node.objcObject }),
              let retained = ObjCRuntime.retain(node.objcObject) else { return }
        attached.append(NSObject(retained))
    }

    @ObjCMethod("detachNode:")
    func detach(_ node: NSObject?) {
        guard let node, let index = attached.firstIndex(where: { $0.objcObject == node.objcObject }) else { return }
        ObjCRuntime.release(attached.remove(at: index).objcObject)
    }

    @ObjCMethod("connect:to:format:") func connect(_ source: NSObject?, to destination: NSObject?, format: NSObject?) {}
    @ObjCMethod("connect:to:fromBus:toBus:format:")
    func connect(_ source: NSObject?, to destination: NSObject?, fromBus: UInt, toBus: UInt, format: NSObject?) {}
    @ObjCMethod("disconnectNodeOutput:") func disconnectNodeOutput(_ node: NSObject?) {}
    @ObjCMethod("disconnectNodeInput:") func disconnectNodeInput(_ node: NSObject?) {}
    @ObjCMethod("prepare") func prepare() {}
    @ObjCMethod("pause") func pause() { running = false }
    @ObjCMethod("stop") func stop() { running = false }
    @ObjCMethod("reset") func reset() {}
    @ObjCMethod("isRunning") func isRunning() -> Bool { running }

    @ObjCMethod("startAndReturnError:")
    func start(error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Bool {
        running = true
        return true
    }
}
