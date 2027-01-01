import CPerryGeometry
import CPerryMetal
import Glibc
import PerryObjCInterop

// Command queues, command buffers and compute command encoders. A command
// buffer keeps the encoders' resources alive until it completes, as Metal's
// does with retained references.

@ObjCProtocol("MTLCommandQueue")
protocol MTLCommandQueueProtocol {}

@ObjCProtocol("MTLCommandBuffer")
protocol MTLCommandBufferProtocol {}

@ObjCProtocol("MTLCommandEncoder")
protocol MTLCommandEncoderProtocol {}

@ObjCProtocol("MTLComputeCommandEncoder")
protocol MTLComputeCommandEncoderProtocol: MTLCommandEncoderProtocol {}

/// The order a queue's command buffers run in: the order they were enqueued,
/// or committed when they weren't, whichever thread commits first. One that is
/// committed before those ahead of it is handed over once they are.
final class CommandBufferOrder {
    private struct Slot {
        let buffer: ObjectIdentifier
        /// Set once it's committed, which keeps it until it's handed over.
        var ready: MTLCommandBuffer?
    }

    private var slots: [Slot] = []
    private var submitting = false
    private let mutex = UnsafeMutablePointer<pthread_mutex_t>.allocate(capacity: 1)
    private let changed = UnsafeMutablePointer<pthread_cond_t>.allocate(capacity: 1)

    init() {
        pthread_mutex_init(mutex, nil)
        pthread_cond_init(changed, nil)
    }

    deinit {
        pthread_cond_destroy(changed)
        pthread_mutex_destroy(mutex)
        changed.deallocate()
        mutex.deallocate()
    }

    func enqueue(_ buffer: MTLCommandBuffer) {
        pthread_mutex_lock(mutex)
        defer { pthread_mutex_unlock(mutex) }
        guard !buffer.enqueued else { return }
        buffer.enqueued = true
        slots.append(Slot(buffer: ObjectIdentifier(buffer), ready: nil))
    }

    func commit(_ buffer: MTLCommandBuffer) {
        pthread_mutex_lock(mutex)
        if let index = slots.firstIndex(where: { $0.buffer == ObjectIdentifier(buffer) }) {
            slots[index].ready = buffer
        } else if !buffer.enqueued {
            buffer.enqueued = true
            slots.append(Slot(buffer: ObjectIdentifier(buffer), ready: buffer))
        }
        submitReady()
        pthread_mutex_unlock(mutex)
    }

    /// An enqueued command buffer that goes without a commit holds up nothing.
    func remove(_ buffer: ObjectIdentifier) {
        pthread_mutex_lock(mutex)
        slots.removeAll { $0.buffer == buffer && $0.ready == nil }
        submitReady()
        pthread_mutex_unlock(mutex)
    }

    func waitUntilSubmitted(_ buffer: MTLCommandBuffer) {
        pthread_mutex_lock(mutex)
        while buffer.committed && !buffer.submitted { pthread_cond_wait(changed, mutex) }
        pthread_mutex_unlock(mutex)
    }

    /// Hands over the committed buffers at the front, with the mutex held but
    /// for the handing over: it may call the app's handlers. One thread does
    /// at a time, so they stay in order.
    private func submitReady() {
        guard !submitting else { return }
        submitting = true
        while let buffer = slots.first?.ready {
            slots.removeFirst()
            pthread_mutex_unlock(mutex)
            buffer.submit()
            pthread_mutex_lock(mutex)
            buffer.submitted = true
            pthread_cond_broadcast(changed)
        }
        submitting = false
    }
}

@ObjCClass("_MTLCommandQueue")
open class MTLCommandQueue: NSObject, MTLCommandQueueProtocol {
    var handle: perry_m2v_handle?
    var owner: MTLDevice?
    var label: String?
    let order = CommandBufferOrder()

    init(handle: perry_m2v_handle, device: MTLDevice) {
        self.handle = handle
        owner = device
        super.init()
    }

    deinit {
        if let handle { M2V.api.command_queue_release(handle) }
    }

    @ObjCMethod("device") func device() -> MTLDevice? { owner }
    @ObjCMethod("label") func getLabel() -> String? { label }
    @ObjCMethod("setLabel:") func setLabel(_ label: String?) { self.label = label }

    @ObjCMethod("commandBuffer") func commandBuffer() -> MTLCommandBuffer? {
        let (buffer, message) = M2V.call { M2V.api.command_queue_command_buffer(handle, $0) }
        guard let buffer else {
            metalWarning("commandBuffer: \(message ?? "failed")")
            return nil
        }
        return MTLCommandBuffer(handle: buffer, queue: self)
    }

    @ObjCMethod("commandBufferWithUnretainedReferences")
    func commandBufferWithUnretainedReferences() -> MTLCommandBuffer? { commandBuffer() }

    @ObjCMethod("commandBufferWithDescriptor:")
    func commandBuffer(descriptor: NSObject?) -> MTLCommandBuffer? { commandBuffer() }

    @ObjCMethod("insertDebugCaptureBoundary") func insertDebugCaptureBoundary() {}
}

@ObjCClass("_MTLCommandBuffer")
open class MTLCommandBuffer: NSObject, MTLCommandBufferProtocol {
    var handle: perry_m2v_handle?
    var queue: MTLCommandQueue?
    var label: String?
    /// The encoders' pipelines and buffers, kept until it completes.
    var resources: [NSObject] = []
    var committed = false
    /// Whether it has its place in the queue, and whether it was handed over
    /// to run: the queue's order guards both.
    var enqueued = false
    var submitted = false
    /// What to call once it's scheduled and once it completes, in order.
    /// metal2vulkan takes handlers only while no encoder is open, and Metal
    /// at any time before the commit, so they are kept here until then.
    private var scheduledHandlers: [(MTLCommandBuffer) -> Void] = []
    private var completedHandlers: [(MTLCommandBuffer) -> Void] = []
    private var completed = false
    private let lock = Lock()

    init(handle: perry_m2v_handle, queue: MTLCommandQueue) {
        self.handle = handle
        self.queue = queue
        super.init()
    }

    deinit {
        if enqueued, !committed { queue?.order.remove(ObjectIdentifier(self)) }
        if let handle { M2V.api.command_buffer_release(handle) }
    }

    func keep(_ object: NSObject) {
        guard !committed else { return }
        lock.withLock { resources.append(object) }
    }

    @ObjCMethod("device") func device() -> MTLDevice? { queue?.owner }
    @ObjCMethod("commandQueue") func commandQueue() -> MTLCommandQueue? { queue }
    @ObjCMethod("label") func getLabel() -> String? { label }
    @ObjCMethod("setLabel:") func setLabel(_ label: String?) { self.label = label }
    @ObjCMethod("retainedReferences") func retainedReferences() -> Bool { true }

    @ObjCMethod("computeCommandEncoder") func computeCommandEncoder() -> MTLComputeCommandEncoder? {
        let (encoder, message) = M2V.call { M2V.api.command_buffer_compute_command_encoder(handle, $0) }
        guard let encoder else {
            metalWarning("computeCommandEncoder: \(message ?? "failed")")
            return nil
        }
        return MTLComputeCommandEncoder(handle: encoder, commandBuffer: self)
    }

    @ObjCMethod("computeCommandEncoderWithDispatchType:")
    func computeCommandEncoder(dispatchType: UInt) -> MTLComputeCommandEncoder? {
        Trace.log("computeCommandEncoder", "dispatch type \(dispatchType)")
        return computeCommandEncoder()
    }

    @ObjCMethod("renderCommandEncoderWithDescriptor:")
    func renderCommandEncoder(descriptor: MTLRenderPassDescriptor?) -> MTLRenderCommandEncoder? {
        guard let descriptor else { return nil }
        var (pass, textures) = descriptor.value()
        if Trace.enabled {
            let color = descriptor.colors.slots.elements[0]
            let target = color?.texture.map { "\($0.descriptor.width)×\($0.descriptor.height) format \($0.descriptor.pixel_format)" } ?? "none"
            Trace.log("renderCommandEncoder", "colour \(target) level \(color?.value.level ?? 0) mips \(color?.texture?.descriptor.mipmap_level_count ?? 0), load \(color?.value.load_action ?? 0), clear \(color?.value.clear ?? (0, 0, 0, 0))")
        }
        if Trace.debugClear {
            // Drawables (BGRA8) clear to magenta, other targets to green.
            let drawable = descriptor.colors.slots.elements[0]?.texture?.descriptor.pixel_format == 80
            pass.color_attachments.0.clear = drawable ? (1, 0, 1, 1) : (0, 1, 0, 1)
        }
        if let texture = descriptor.colors.slots.elements[0]?.texture { dumpPass(texture) }
        for texture in textures { if let texture = texture as? MTLTexture { draws(texture) } else { keep(texture) } }
        // What the pass renders into a texture over an IOSurface goes to the
        // surface once the work is done.
        for case let texture? in descriptor.colors.slots.elements.values.map(\.texture) where texture.surface != nil {
            onCompletion { texture.storeToSurface() }
        }
        let (encoder, message) = M2V.call { M2V.api.command_buffer_render_command_encoder(handle, &pass, $0) }
        guard let encoder else {
            metalWarning("renderCommandEncoderWithDescriptor: \(message ?? "failed")")
            return nil
        }
        return MTLRenderCommandEncoder(handle: encoder, commandBuffer: self)
    }

    /// A pass descriptor's only addition is counter sampling, which no
    /// device here has.
    @ObjCMethod("blitCommandEncoderWithDescriptor:")
    func blitCommandEncoder(descriptor: MTLBlitPassDescriptor?) -> MTLBlitCommandEncoder? { blitCommandEncoder() }

    @ObjCMethod("computeCommandEncoderWithDescriptor:")
    func computeCommandEncoder(descriptor: MTLComputePassDescriptor?) -> MTLComputeCommandEncoder? {
        computeCommandEncoder(dispatchType: descriptor?.dispatchType ?? 0)
    }

    @ObjCMethod("blitCommandEncoder") func blitCommandEncoder() -> MTLBlitCommandEncoder? {
        let (encoder, message) = M2V.call { M2V.api.command_buffer_blit_command_encoder(handle, $0) }
        guard let encoder else {
            metalWarning("blitCommandEncoder: \(message ?? "failed")")
            return nil
        }
        return MTLBlitCommandEncoder(handle: encoder, commandBuffer: self)
    }

    @ObjCMethod("enqueue") func enqueue() { queue?.order.enqueue(self) }

    @ObjCMethod("commit") func commit() {
        guard !committed else { return }
        Trace.checkTrigger()
        Trace.log("commit", "allocated \(Allocations.bytes >> 20) MB")
        // The resources go once the work is done.
        lock.withLock { completedHandlers.append { $0.releaseResources() } }
        if !scheduledHandlers.isEmpty { register(scheduled: true) }
        register(scheduled: false)
        lock.withLock { committed = true }
        if let queue { queue.order.commit(self) } else { submit() }
    }

    func submit() {
        let (_, message) = M2V.call { M2V.api.command_buffer_commit(handle, $0) }
        if let message { metalWarning("commit: \(message)") }
    }

    @ObjCMethod("waitUntilScheduled") func waitUntilScheduled() {
        queue?.order.waitUntilSubmitted(self)
        let (_, message) = M2V.call { M2V.api.command_buffer_wait_until_scheduled(handle, $0) }
        if let message { metalWarning("waitUntilScheduled: \(message)") }
    }

    @ObjCMethod("waitUntilCompleted") func waitUntilCompleted() {
        queue?.order.waitUntilSubmitted(self)
        let (_, message) = M2V.call { M2V.api.command_buffer_wait_until_completed(handle, $0) }
        if let message { metalWarning("waitUntilCompleted: \(message)") }
    }

    /// MTLCommandBufferStatus.
    @ObjCMethod("status") func status() -> UInt {
        // Enqueued, or committed behind another that isn't.
        if enqueued, !submitted { return max(committed ? 2 : 1, UInt(M2V.api.command_buffer_status(handle))) }
        return UInt(M2V.api.command_buffer_status(handle))
    }

    @ObjCMethod("error") func error() -> NSObject? {
        guard let message = M2V.api.command_buffer_error(handle) else { return nil }
        defer { M2V.api.string_free(message) }
        // MTLCommandBufferErrorInternal.
        return Errors.make(MetalConstants.MTLCommandBufferErrorDomain, 1, String(cString: message))
    }

    /// The event is at the value once the commands before this are done:
    /// here, once the whole command buffer is.
    @ObjCMethod("encodeSignalEvent:value:") func encodeSignal(event: MTLSharedEvent?, value: UInt64) {
        guard let event else { return }
        onCompletion { event.signal(value) }
    }

    /// The commands after this are not held back for the event.
    @ObjCMethod("encodeWaitForEvent:value:") func encodeWait(event: MTLSharedEvent?, value: UInt64) {}

    @ObjCMethod("addScheduledHandler:") func addScheduledHandler(_ block: ObjCBlock?) {
        guard let block else { return }
        addHandler(block, scheduled: true)
    }

    @ObjCMethod("addCompletedHandler:") func addCompletedHandler(_ block: ObjCBlock?) {
        guard let block else { return }
        addHandler(block, scheduled: false)
    }

    private func addHandler(_ block: ObjCBlock, scheduled: Bool) {
        let handler: (MTLCommandBuffer) -> Void = { buffer in
            typealias Invoke = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer?) -> Void
            ObjCRuntime.autoreleasepool { block.function(as: Invoke.self)(block.object, buffer.objcObject) }
        }
        let added = lock.withLock {
            guard !committed else { return false }
            if scheduled { scheduledHandlers.append(handler) } else { completedHandlers.append(handler) }
            return true
        }
        if !added { metalWarning("\(scheduled ? "addScheduledHandler" : "addCompletedHandler"): the command buffer is committed") }
    }

    /// Has metal2vulkan call the handlers, which keeps the command buffer
    /// until it does.
    private func register(scheduled: Bool) {
        let context = Unmanaged.passRetained(self).toOpaque()
        let (added, message) = scheduled
            ? M2V.call { M2V.api.command_buffer_add_scheduled_handler(handle, Self.runScheduled, context, $0) }
            : M2V.call { M2V.api.command_buffer_add_completed_handler(handle, Self.runCompleted, context, $0) }
        if !added {
            Unmanaged<MTLCommandBuffer>.fromOpaque(context).release()
            metalWarning("commit: \(scheduled ? "scheduled" : "completed") handlers: \(message ?? "failed")")
        }
    }

    private static let runScheduled: perry_m2v_handler = { context in
        guard let context else { return }
        let buffer = Unmanaged<MTLCommandBuffer>.fromOpaque(context).takeRetainedValue()
        let handlers = buffer.lock.withLock {
            defer { buffer.scheduledHandlers = [] }
            return buffer.scheduledHandlers
        }
        for handler in handlers { handler(buffer) }
    }

    private static let runCompleted: perry_m2v_handler = { context in
        guard let context else { return }
        let buffer = Unmanaged<MTLCommandBuffer>.fromOpaque(context).takeRetainedValue()
        let handlers = buffer.lock.withLock {
            defer { buffer.completedHandlers = [] }
            buffer.completed = true
            return buffer.completedHandlers
        }
        for handler in handlers { handler(buffer) }
    }

    /// The command buffer writes the texture, which is kept.
    func draws(_ texture: MTLTexture) {
        keep(texture)
        texture.drawnBy = self
    }

    /// Runs `body` once the committed work is done; false, without running
    /// it, when it is already or isn't committed.
    func whenCompleted(_ body: @escaping () -> Void) -> Bool {
        lock.withLock {
            guard committed, !completed else { return false }
            completedHandlers.append { _ in body() }
            return true
        }
    }

    /// PERRY_METAL_DUMP_PASSES=<directory>: the colour targets of render
    /// passes PERRY_METAL_DUMP_PASS (1000 by default) to 20 after it, as
    /// PPMs, once their command buffer completes.
    nonisolated(unsafe) static var passes = 0
    nonisolated(unsafe) static let dumpDirectory = getenv("PERRY_METAL_DUMP_PASSES").map { String(cString: $0) }
    nonisolated(unsafe) static let dumpFrom = getenv("PERRY_METAL_DUMP_PASS").flatMap { Int(String(cString: $0)) } ?? 1000

    private func dumpPass(_ texture: MTLTexture) {
        guard let directory = Self.dumpDirectory else { return }
        Self.passes += 1
        let pass = Self.passes
        guard pass >= Self.dumpFrom, pass < Self.dumpFrom + 20 else { return }
        onCompletion {
            let width = Int(texture.descriptor.width), height = Int(texture.descriptor.height)
            var pixels = [UInt8](repeating: 0, count: width * height * 4)
            let read = pixels.withUnsafeMutableBytes { texture.readRGBA($0.baseAddress, width: UInt(width), height: UInt(height)) }
            guard read, let file = fopen("\(directory)/pass-\(pass)-\(width)x\(height)-f\(texture.descriptor.pixel_format).ppm", "wb") else {
                metalWarning("pass \(pass): not read")
                return
            }
            defer { fclose(file) }
            let header = "P6\n\(width) \(height)\n255\n"
            _ = header.withCString { fwrite($0, 1, strlen($0), file) }
            var row = [UInt8](repeating: 0, count: width * 3)
            for y in (0..<height).reversed() {
                for x in 0..<width {
                    let i = (y * width + x) * 4
                    (row[x * 3], row[x * 3 + 1], row[x * 3 + 2]) = (pixels[i], pixels[i + 1], pixels[i + 2])
                }
                _ = row.withUnsafeBytes { fwrite($0.baseAddress, 1, $0.count, file) }
            }
        }
    }

    /// A texture's pixels once the work completes, as a PPM of its colour
    /// beside one of its alpha, rows as stored.
    func dumpOnCompletion(_ texture: MTLTexture, to path: String) {
        onCompletion {
            let width = Int(texture.descriptor.width), height = Int(texture.descriptor.height)
            var pixels = [UInt8](repeating: 0, count: width * height * 4)
            let region = MTLRegion(origin: MTLOrigin(x: 0, y: 0, z: 0), size: MTLSize(width: UInt(width), height: UInt(height), depth: 1))
            let (read, message) = M2V.call { out in
                pixels.withUnsafeMutableBytes {
                    M2V.api.texture_get_bytes(texture.handle, $0.baseAddress, $0.count, UInt64(width * 4), 0, region, 0, 0, out)
                }
            }
            guard read, let file = fopen(path, "wb") else {
                metalWarning("dump \(path): \(message ?? "not read")")
                return
            }
            defer { fclose(file) }
            let header = "P6\n\(width * 2) \(height)\n255\n"
            _ = header.withCString { fwrite($0, 1, strlen($0), file) }
            var row = [UInt8](repeating: 0, count: width * 6)
            for y in 0..<height {
                for x in 0..<width {
                    let i = (y * width + x) * 4
                    (row[x * 3], row[x * 3 + 1], row[x * 3 + 2]) = (pixels[i], pixels[i + 1], pixels[i + 2])
                    let a = (width + x) * 3
                    (row[a], row[a + 1], row[a + 2]) = (pixels[i + 3], pixels[i + 3], pixels[i + 3])
                }
                _ = row.withUnsafeBytes { fwrite($0.baseAddress, 1, $0.count, file) }
            }
        }
    }

    private func releaseResources() {
        lock.withLock { resources.removeAll() }
    }

    /// A Swift closure run when the command buffer completes.
    private func onCompletion(_ body: @escaping () -> Void) {
        lock.withLock { completedHandlers.append { _ in body() } }
    }

    /// The drawable is shown once the work that drew it completes: -present,
    /// which CAMetalLayer's drawables read their texture back for.
    @ObjCMethod("presentDrawable:") func presentDrawable(_ drawable: NSObject?) {
        Trace.log("presentDrawable", drawable == nil ? "nil" : "")
        guard let drawable else { return }
        onCompletion { Self.present(drawable) }
    }

    static func present(_ drawable: NSObject) {
        typealias Send = @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer?) -> Void
        unsafeBitCast(ObjCRuntime.msgSend, to: Send.self)(drawable.objcObject, ObjCRuntime.selector("present"))
    }

    @ObjCMethod("presentDrawable:atTime:") func presentDrawable(_ drawable: NSObject?, atTime time: Double) {
        presentDrawable(drawable)
    }

    @ObjCMethod("presentDrawable:afterMinimumDuration:") func presentDrawable(_ drawable: NSObject?, afterMinimumDuration: Double) {
        presentDrawable(drawable)
    }

    @ObjCMethod("pushDebugGroup:") func pushDebugGroup(_ name: String?) {}
    @ObjCMethod("popDebugGroup") func popDebugGroup() {}
    @ObjCMethod("GPUStartTime") func gpuStartTime() -> Double { 0 }
    @ObjCMethod("GPUEndTime") func gpuEndTime() -> Double { 0 }
}

@ObjCClass("_MTLComputeCommandEncoder")
open class MTLComputeCommandEncoder: NSObject, MTLComputeCommandEncoderProtocol {
    var bound: [UInt: MTLTexture?] = [:]
    var handle: perry_m2v_handle?
    var commandBuffer: MTLCommandBuffer?
    var label: String?

    init(handle: perry_m2v_handle, commandBuffer: MTLCommandBuffer) {
        self.handle = handle
        self.commandBuffer = commandBuffer
        super.init()
    }

    deinit {
        if let handle { M2V.api.compute_encoder_release(handle) }
    }

    /// Runs an encoder call, warning with its selector when it fails.
    private func encode(_ selector: String, _ body: (perry_m2v_handle, perry_m2v_error) -> Bool) {
        guard let handle else {
            metalWarning("-[MTLComputeCommandEncoder \(selector)] after endEncoding")
            return
        }
        let (_, message) = M2V.call { body(handle, $0) }
        if let message { metalWarning("-[MTLComputeCommandEncoder \(selector)]: \(message)") }
    }

    @ObjCMethod("device") func device() -> MTLDevice? { commandBuffer?.device() }
    @ObjCMethod("label") func getLabel() -> String? { label }
    @ObjCMethod("setLabel:") func setLabel(_ label: String?) { self.label = label }
    /// MTLDispatchTypeSerial.
    @ObjCMethod("dispatchType") func dispatchType() -> UInt { 0 }

    @ObjCMethod("setComputePipelineState:") func setComputePipelineState(_ state: MTLComputePipelineState?) {
        guard let state, let stateHandle = state.handle else { return }
        commandBuffer?.keep(state)
        encode("setComputePipelineState:") { M2V.api.compute_encoder_set_compute_pipeline_state($0, stateHandle, $1) }
    }

    @ObjCMethod("setBuffer:offset:atIndex:") func setBuffer(_ buffer: MTLBuffer?, offset: UInt, index: UInt) {
        Trace.log("computeSetBuffer", "\(buffer.map { "\($0.objcObject) len \(M2V.api.buffer_length($0.handle))" } ?? "nil") +\(offset) at \(index): \((0..<8).map { i in "\(buffer.flatMap { M2V.api.buffer_contents($0.handle) }?.loadUnaligned(fromByteOffset: Int(offset) + i * 4, as: Int32.self) ?? 0)" }.joined(separator: " "))")
        if let buffer { commandBuffer?.keep(buffer) }
        encode("setBuffer:offset:atIndex:") {
            M2V.api.compute_encoder_set_buffer($0, buffer?.handle, UInt64(offset), UInt32(index), $1)
        }
    }

    @ObjCMethod("setBufferOffset:atIndex:") func setBufferOffset(_ offset: UInt, index: UInt) {
        Trace.log("computeSetBufferOffset", "+\(offset) at \(index)")
        encode("setBufferOffset:atIndex:") { M2V.api.compute_encoder_set_buffer_offset($0, UInt64(offset), UInt32(index), $1) }
    }

    @ObjCMethod("setBuffers:offsets:withRange:")
    func setBuffers(_ buffers: UnsafePointer<UnsafeMutableRawPointer?>?, offsets: UnsafePointer<UInt>?, range: PerryRange) {
        for i in 0..<Int(range.length) {
            let buffer = buffers?[i].map { MTLBuffer.objCInstance($0, ownership: .retain) }
            setBuffer(buffer, offset: offsets?[i] ?? 0, index: range.location + UInt(i))
        }
    }

    @ObjCMethod("setBytes:length:atIndex:") func setBytes(_ bytes: UnsafeRawPointer?, length: UInt, index: UInt) {
        Trace.log("computeSetBytes", "\(length) at \(index): \((0..<min(Int(length) / 4, 8)).map { "\(bytes?.loadUnaligned(fromByteOffset: $0 * 4, as: Int32.self) ?? 0)" }.joined(separator: " "))")
        encode("setBytes:length:atIndex:") { M2V.api.compute_encoder_set_bytes($0, bytes, Int(length), UInt32(index), $1) }
    }

    @ObjCMethod("setTexture:atIndex:") func setTexture(_ texture: MTLTexture?, index: UInt) {
        bound[index] = texture
        Trace.log("computeSetTexture", "\(texture.map { "\($0.objcObject) \($0.descriptor.width)×\($0.descriptor.height) mips \($0.descriptor.mipmap_level_count) parent \($0.parent.map { "\($0.objcObject)" } ?? "none")" } ?? "nil") at \(index)")
        if let texture { commandBuffer?.draws(texture) }
        encode("setTexture:atIndex:") { M2V.api.compute_encoder_set_texture($0, texture?.handle, UInt32(index), $1) }
    }

    @ObjCMethod("setTextures:withRange:") func setTextures(_ textures: UnsafePointer<UnsafeMutableRawPointer?>?, range: PerryRange) {
        for i in 0..<Int(range.length) {
            setTexture(textures?[i].map { MTLTexture.objCInstance($0, ownership: .retain) }, index: range.location + UInt(i))
        }
    }

    @ObjCMethod("setSamplerState:atIndex:") func setSamplerState(_ sampler: MTLSamplerState?, index: UInt) {
        if let sampler { commandBuffer?.keep(sampler) }
        encode("setSamplerState:atIndex:") {
            M2V.api.compute_encoder_set_sampler_state($0, sampler?.handle, UInt32(index), $1)
        }
    }

    @ObjCMethod("setSamplerStates:withRange:")
    func setSamplerStates(_ samplers: UnsafePointer<UnsafeMutableRawPointer?>?, range: PerryRange) {
        for i in 0..<Int(range.length) {
            setSamplerState(samplers?[i].map { MTLSamplerState.objCInstance($0, ownership: .retain) },
                            index: range.location + UInt(i))
        }
    }

    @ObjCMethod("setThreadgroupMemoryLength:atIndex:") func setThreadgroupMemoryLength(_ length: UInt, index: UInt) {
        encode("setThreadgroupMemoryLength:atIndex:") {
            M2V.api.compute_encoder_set_threadgroup_memory_length($0, UInt32(length), UInt32(index), $1)
        }
    }

    @ObjCMethod("dispatchThreads:threadsPerThreadgroup:") func dispatchThreads(_ threads: MTLSize, perThreadgroup: MTLSize) {
        Trace.log("dispatch", "threads \(threads.width)×\(threads.height) by \(perThreadgroup.width)×\(perThreadgroup.height)")
        debugBarrier()
        encode("dispatchThreads:threadsPerThreadgroup:") {
            M2V.api.compute_encoder_dispatch_threads($0, threads, perThreadgroup, $1)
        }
    }

    @ObjCMethod("dispatchThreadgroups:threadsPerThreadgroup:")
    func dispatchThreadgroups(_ groups: MTLSize, perThreadgroup: MTLSize) {
        Trace.log("dispatch", "groups \(groups.width)×\(groups.height) by \(perThreadgroup.width)×\(perThreadgroup.height)")
        debugBarrier()
        encode("dispatchThreadgroups:threadsPerThreadgroup:") {
            M2V.api.compute_encoder_dispatch_threadgroups($0, groups, perThreadgroup, $1)
        }
    }

    @ObjCMethod("dispatchThreadgroupsWithIndirectBuffer:indirectBufferOffset:threadsPerThreadgroup:")
    func dispatchThreadgroups(indirectBuffer: MTLBuffer?, indirectBufferOffset: UInt, perThreadgroup: MTLSize) {
        guard let indirectBuffer else { return }
        commandBuffer?.keep(indirectBuffer)
        debugBarrier()
        encode("dispatchThreadgroupsWithIndirectBuffer:indirectBufferOffset:threadsPerThreadgroup:") {
            M2V.api.compute_encoder_dispatch_threadgroups_indirect($0, indirectBuffer.handle, UInt64(indirectBufferOffset),
                                                                   perThreadgroup, $1)
        }
    }

    /// What a function reaches through an argument buffer is made resident.
    @ObjCMethod("useResource:usage:") func useResource(_ resource: NSObject?, usage: UInt) {
        guard let resource, let use = M2V.api.compute_encoder_use_resource else { return }
        let buffer = resource.is(MTLBuffer.self) ? resource.unsafeCast(to: MTLBuffer.self).handle : nil
        let texture = resource.is(MTLTexture.self) ? resource.unsafeCast(to: MTLTexture.self).handle : nil
        guard buffer != nil || texture != nil else { return }
        commandBuffer?.keep(resource)
        encode("useResource:usage:") { use($0, buffer, texture, UInt32(usage), $1) }
    }

    @ObjCMethod("useResources:count:usage:")
    func useResources(_ resources: UnsafePointer<UnsafeMutableRawPointer?>?, count: UInt, usage: UInt) {
        for i in 0..<Int(count) { useResource(resources?[i].map { NSObject($0) }, usage: usage) }
    }
    @ObjCMethod("memoryBarrierWithScope:") func memoryBarrier(scope: UInt) {
        encode("memoryBarrierWithScope:") { M2V.api.compute_encoder_memory_barrier($0, UInt64(scope), $1) }
    }

    /// PERRY_METAL_DEBUG_BARRIERS: a barrier on buffers and textures before
    /// every dispatch.
    /// PERRY_METAL_DUMP_DISPATCH=<n>: the textures bound for dispatch n,
    /// into PERRY_METAL_DUMP_PASSES (or /tmp).
    nonisolated(unsafe) static var dispatches = 0
    nonisolated(unsafe) static let dumpDispatches = Set((getenv("PERRY_METAL_DUMP_DISPATCH").map { String(cString: $0) } ?? "").split(separator: ",").compactMap { Int($0) })

    private func dumpDispatch() {
        Self.dispatches += 1
        guard Self.dumpDispatches.contains(Self.dispatches), let commandBuffer else { return }
        let directory = MTLCommandBuffer.dumpDirectory ?? "/tmp"
        for (index, texture) in bound {
            guard let texture else { continue }
            commandBuffer.dumpOnCompletion(texture, to: "\(directory)/dispatch-\(Self.dispatches)-t\(index)-\(texture.descriptor.width)x\(texture.descriptor.height).ppm")
        }
    }

    private func debugBarrier() {
        dumpDispatch()
        guard Trace.debugBarriers else { return }
        encode("memoryBarrierWithScope:") { M2V.api.compute_encoder_memory_barrier($0, 3, $1) }
    }
    @ObjCMethod("pushDebugGroup:") func pushDebugGroup(_ name: String?) {}
    // Fences order nothing here (Fences.swift).
    @ObjCMethod("updateFence:") func updateFence(_ fence: NSObject?) {}
    @ObjCMethod("waitForFence:") func waitForFence(_ fence: NSObject?) {}
    @ObjCMethod("popDebugGroup") func popDebugGroup() {}
    @ObjCMethod("insertDebugSignpost:") func insertDebugSignpost(_ name: String?) {}

    @ObjCMethod("endEncoding") func endEncoding() {
        guard let ended = handle else { return }
        handle = nil
        let (_, message) = M2V.call { M2V.api.compute_encoder_end(ended, $0) }
        if let message { metalWarning("-[MTLComputeCommandEncoder endEncoding]: \(message)") }
    }
}
