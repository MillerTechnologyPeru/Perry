import Glibc
import PerryObjCInterop

// CGDataConsumer: where PDF and encoded image bytes go. A consumer of the
// program's callbacks hands them to its putBytes, until it says it took
// none, and calls its releaseConsumer when the consumer goes; one of a
// CFMutableData appends them to it; one of a URL writes them to the file.

final class DataConsumerState {
    /// Takes bytes, saying how many it took.
    let put: (UnsafeRawPointer, Int) -> Int
    let release: (() -> Void)?

    init(put: @escaping (UnsafeRawPointer, Int) -> Int, release: (() -> Void)? = nil) {
        (self.put, self.release) = (put, release)
    }

    deinit { release?() }

    /// Hands the bytes over, as many times as it takes, until the consumer
    /// takes none.
    @discardableResult
    func write(_ bytes: [UInt8]) -> Bool {
        bytes.withUnsafeBytes { buffer in
            guard var next = buffer.baseAddress else { return buffer.isEmpty }
            var left = buffer.count
            while left > 0 {
                let taken = put(next, left)
                guard taken > 0 else { return false }
                next += min(taken, left)
                left -= min(taken, left)
            }
            return true
        }
    }
}

@ObjCClass("CGDataConsumer")
public final class CGDataConsumerObject: NSObject {
    static let states = StateTable<DataConsumerState>()

    @ObjCMethod("dealloc")
    func dealloc() {
        CGDataConsumerObject.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: CGDataConsumerObject.objCClass.pointer)
    }

    @ObjCMethod("_cfTypeID") func cfTypeID() -> UInt { TypeIDs.dataConsumer }
}

enum DataConsumers {
    static func state(_ consumer: Ref?) -> DataConsumerState? { CGDataConsumerObject.states[consumer] }
    static func make(_ state: DataConsumerState) -> Ref { makeObject(CGDataConsumerObject.objCClass, CGDataConsumerObject.states, state) }
}

extension NSObject {
    @ObjCMethod("appendBytes:length:") func sendAppendConsumerBytes(_ bytes: UnsafeRawPointer, length: UInt)
    @ObjCMethod("path") func sendConsumerPath() -> String?
}

@c(_CGDataConsumerGetTypeID) public func CGDataConsumerGetTypeID() -> UInt { TypeIDs.dataConsumer }

/// CGDataConsumerCallbacks: size_t (*putBytes)(void *info, const void
/// *buffer, size_t count), then void (*releaseConsumer)(void *info).
@c(_CGDataConsumerCreate)
public func CGDataConsumerCreate(_ info: UnsafeMutableRawPointer?, _ callbacks: UnsafeRawPointer?) -> Ref? {
    typealias Put = @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer?, Int) -> Int
    typealias Release = @convention(c) (UnsafeMutableRawPointer?) -> Void
    guard let callbacks, let put = callbacks.load(as: UnsafeRawPointer?.self).map({ unsafeBitCast($0, to: Put.self) }) else { return nil }
    let release = callbacks.load(fromByteOffset: MemoryLayout<UnsafeRawPointer>.size, as: UnsafeRawPointer?.self)
        .map { unsafeBitCast($0, to: Release.self) }
    return DataConsumers.make(DataConsumerState(put: { put(info, $0, $1) }, release: release.map { release in { release(info) } }))
}

/// Appends to the CFMutableData, which it keeps.
@c(_CGDataConsumerCreateWithCFData)
public func CGDataConsumerCreateWithCFData(_ data: Ref?) -> Ref? {
    guard let data else { return nil }
    let kept = NSObject(data)
    return DataConsumers.make(DataConsumerState(put: { bytes, count in
        kept.sendAppendConsumerBytes(bytes, length: UInt(count))
        return count
    }))
}

/// Writes to the file the URL names, made anew; NULL when it can't be.
@c(_CGDataConsumerCreateWithURL)
public func CGDataConsumerCreateWithURL(_ url: Ref?) -> Ref? {
    guard let url, let path = NSObject(url).sendConsumerPath(), let file = fopen(path, "wb") else { return nil }
    return DataConsumers.make(DataConsumerState(put: { bytes, count in
        let written = fwrite(bytes, 1, count, file)
        return fflush(file) == 0 ? written : 0
    }, release: { fclose(file) }))
}

@c(_CGDataConsumerRetain) public func CGDataConsumerRetain(_ consumer: Ref?) -> Ref? { ObjCRuntime.retain(consumer) }
@c(_CGDataConsumerRelease) public func CGDataConsumerRelease(_ consumer: Ref?) { ObjCRuntime.release(consumer) }
