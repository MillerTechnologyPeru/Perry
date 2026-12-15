import Synchronization

// Quartz Composer's process-wide log sink. The callback is a guest
// function pointer, owned by the caller. Passing NULL clears the sink.
private let logCallback = Mutex<UInt>(0)

@c(_GFSetLogMessageCallback)
public func GFSetLogMessageCallback(_ callback: UnsafeRawPointer?) {
    logCallback.withLock { $0 = UInt(bitPattern: callback) }
}
