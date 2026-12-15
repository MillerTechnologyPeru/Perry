import Glibc
import PerryObjCInterop
import Synchronization

/// An in-process image queue for clients that supply CPU RGB buffers. The
/// compositor presents the latest submitted image and the producer can reclaim
/// a buffer once its pixels have been copied.
@ObjCClass("__PerryCAImageQueue")
final class LegacyImageQueue: NSObject {
    static let typeID: UInt = 0x4341_0001
    private static let states = Mutex([UInt: ImageQueueState]())

    static func state(_ queue: UnsafeMutableRawPointer?) -> ImageQueueState? {
        guard let queue else { return nil }
        return states.withLock { $0[UInt(bitPattern: queue)] }
    }

    static func create(capacity: UInt32) -> UnsafeMutableRawPointer? {
        let queue = NSObject(objCClass.pointer).newInstance()
        states.withLock { $0[UInt(bitPattern: queue.objcObject)] = ImageQueueState(capacity: capacity) }
        return queue.objCOwnedReturnValue()
    }

    @ObjCMethod("_cfTypeID") func cfTypeID() -> UInt { Self.typeID }

    @ObjCMethod("dealloc") func dealloc() {
        let state = Self.states.withLock { $0.removeValue(forKey: UInt(bitPattern: objcObject)) }
        _ = state?.collect()
        ObjCRuntime.superDealloc(objcObject, definedOn: Self.objCClass.pointer)
    }
}

public typealias ImageQueueRelease = @convention(c) (UInt32, UInt64, UnsafeMutableRawPointer?) -> Void

private struct ImageQueueSubmission {
    let type: UInt32
    let id: UInt64
    let release: ImageQueueRelease?
    let context: UnsafeMutableRawPointer?

    func collect() { release?(type, id, context) }
}

final class ImageQueueFrame: @unchecked Sendable {
    private let bytes: UnsafeMutableRawPointer
    let width, height: Int

    init?(source: UnsafeRawPointer, stride: Int, width: Int, height: Int, argb: Bool) {
        guard let bytes = malloc(width * height * 4) else { return nil }
        (self.bytes, self.width, self.height) = (bytes, width, height)
        let rowBytes = width * 4
        for row in 0..<height {
            let input = source + row * stride
            let output = bytes + row * rowBytes
            if argb {
                // The registered format is A, R, G, B. The renderer uses
                // B, G, R, A bytes, with the same premultiplied alpha.
                for column in 0..<width {
                    let pixel = input.loadUnaligned(fromByteOffset: column * 4, as: UInt32.self)
                    output.storeBytes(of: pixel.byteSwapped, toByteOffset: column * 4, as: UInt32.self)
                }
            } else {
                memcpy(output, input, rowBytes)
            }
        }
    }

    deinit { free(bytes) }

    var pixels: UnsafeRawBufferPointer { UnsafeRawBufferPointer(start: bytes, count: width * height * 4) }

    func copyImage() -> CGRef? {
        let space = CG.colorSpaceCreateDeviceRGB()
        defer { CG.release(space) }
        guard let bitmap = CG.bitmapContextCreate(bytes, width, height, 8, width * 4, space, 0x2002) else { return nil }
        defer { CG.release(bitmap) }
        return CG.bitmapContextCreateImage(bitmap)
    }
}

private struct ImageQueueBuffer {
    let bytes: UnsafeRawPointer
    let stride, width, height: Int
    let argb: Bool

    func capture() -> ImageQueueFrame? {
        ImageQueueFrame(source: bytes, stride: stride, width: width, height: height, argb: argb)
    }
}

final class ImageQueueState: Sendable {
    private struct Contents: @unchecked Sendable {
        var nextID: UInt64 = 0
        var buffers: [UInt64: ImageQueueBuffer] = [:]
        var latest: ImageQueueFrame?
        var generation: UInt32 = 0
        var pending: [ImageQueueSubmission] = []
    }
    private let contents = Mutex(Contents())
    private let capacity: Int

    init(capacity: UInt32) { self.capacity = capacity == 0 ? 3 : Int(clamping: capacity) }

    var seed: UInt32 { contents.withLock { $0.generation } }

    func currentFrame() -> (ImageQueueFrame, UInt32)? {
        contents.withLock { contents in contents.latest.map { ($0, contents.generation) } }
    }

    func copyImage() -> CGRef? { currentFrame()?.0.copyImage() }

    fileprivate func register(_ buffer: ImageQueueBuffer) -> UInt64 {
        contents.withLock { contents in
            contents.nextID &+= 1
            contents.buffers[contents.nextID] = buffer
            return contents.nextID
        }
    }

    func delete(_ id: UInt64) { contents.withLock { $0.buffers[id] = nil } }

    fileprivate func insert(_ submission: ImageQueueSubmission) -> Bool {
        let inserted = contents.withLock { contents in
            guard contents.pending.count < capacity,
                  let image = contents.buffers[submission.id]?.capture() else { return false }
            contents.latest = image
            contents.generation &+= 1
            contents.pending.append(submission)
            return true
        }
        if inserted { Dispatch.onMain { Compositing.changed() } }
        return inserted
    }

    func collect() -> UInt32 {
        let submissions = contents.withLock { contents in
            let submissions = contents.pending
            contents.pending.removeAll()
            return submissions
        }
        for submission in submissions { submission.collect() }
        return UInt32(clamping: submissions.count)
    }

    func flush() {
        contents.withLock { contents in
            contents.latest = nil
            contents.generation &+= 1
        }
        _ = collect()
        Dispatch.onMain { Compositing.changed() }
    }
}

@c(_CAImageQueueCreate)
public func CAImageQueueCreate(_ width: UInt32, _ height: UInt32, _ capacity: UInt32) -> UnsafeMutableRawPointer? {
    LegacyImageQueue.create(capacity: capacity)
}

@c(_CAImageQueueGetTypeID)
public func CAImageQueueGetTypeID() -> UInt { LegacyImageQueue.typeID }

@c(_CAImageQueueRegisterBuffer)
public func CAImageQueueRegisterBuffer(_ queue: UnsafeMutableRawPointer?, _ bytes: UnsafeMutableRawPointer?,
                                       _ stride: Int, _ width: Int, _ height: Int, _ format: UInt32) -> UInt64 {
    guard let state = LegacyImageQueue.state(queue), let bytes, width > 0, height > 0,
          width <= Int.max / 4, stride >= width * 4, height <= Int.max / stride else { return 0 }
    guard format == 0 || format == 1 else { return 0 } // ARGB and BGRA
    return state.register(ImageQueueBuffer(bytes: bytes, stride: stride, width: width, height: height, argb: format == 0))
}

@c(_CAImageQueueDeleteBuffer)
public func CAImageQueueDeleteBuffer(_ queue: UnsafeMutableRawPointer?, _ id: UInt64) {
    LegacyImageQueue.state(queue)?.delete(id)
}

@c(_CAImageQueueInsertImage)
public func CAImageQueueInsertImage(_ queue: UnsafeMutableRawPointer?, _ time: Double, _ type: UInt32, _ id: UInt64,
                                    _ flags: UInt32, _ release: ImageQueueRelease?, _ context: UnsafeMutableRawPointer?) -> Bool {
    // Type 3 refers to bytes previously registered with this queue.
    guard type == 3, let state = LegacyImageQueue.state(queue) else { return false }
    return state.insert(ImageQueueSubmission(type: type, id: id, release: release, context: context))
}

@c(_CAImageQueueCollect)
public func CAImageQueueCollect(_ queue: UnsafeMutableRawPointer?) -> UInt32 { LegacyImageQueue.state(queue)?.collect() ?? 0 }

@c(_CAImageQueueFlush)
public func CAImageQueueFlush(_ queue: UnsafeMutableRawPointer?) { LegacyImageQueue.state(queue)?.flush() }

// A local CPU queue has no display, shared-memory owner or fixed surface.
@c(_CAImageQueueGetDisplayMask)
public func CAImageQueueGetDisplayMask(_ queue: UnsafeMutableRawPointer?) -> UInt32 { 0 }

@c(_CAImageQueueSetFlags)
public func CAImageQueueSetFlags(_ queue: UnsafeMutableRawPointer?, _ mask: UInt32, _ flags: UInt32) {}

@c(_CAImageQueueSetOwner)
public func CAImageQueueSetOwner(_ queue: UnsafeMutableRawPointer?, _ owner: UnsafeMutableRawPointer?) {}

@c(_CAImageQueueSetSize)
public func CAImageQueueSetSize(_ queue: UnsafeMutableRawPointer?, _ width: UInt32, _ height: UInt32) {}
