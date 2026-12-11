import CPerryDispatch
import Glibc
import PerryObjCInterop

// Sources. A source's handlers are set through the _f variants, which pass
// the Linux source's context: that context is the source's Swift state,
// which holds the handlers, Darwin blocks or functions, and the context and
// finalizer the program set. The state lives until Linux finalizes the
// source, as the source may fire after the program's last release.

final class SourceState {
    enum Handler {
        case block(UnsafeMutableRawPointer)
        case function(Function)
    }

    enum Kind: Int {
        case event, cancel, registration
    }

    private let lock = Lock()
    private var handlers: [Kind: Handler] = [:]
    var context: UnsafeMutableRawPointer?
    var finalizer: Function?
    /// The handle Darwin gave: a signal source's signal number, which
    /// Linux's differs from, and an inert source's file descriptor or pid.
    var signal: UInt?

    deinit {
        for case .block(let block) in handlers.values { Runtime.blockRelease(block) }
    }

    func set(_ kind: Kind, _ handler: Handler?) {
        let old = lock.withLock {
            let old = handlers[kind]
            handlers[kind] = handler
            return old
        }
        if case .block(let block) = old { Runtime.blockRelease(block) }
    }

    /// Runs a handler, holding its block while it runs.
    func fire(_ kind: Kind) {
        let handler: Handler? = lock.withLock {
            guard let handler = handlers[kind] else { return nil }
            if case .block(let block) = handler { return .block(Blocks.copy(block)) }
            return handler
        }
        switch handler {
        case .block(let block):
            ObjCRuntime.autoreleasepool { Blocks.invoke(block) }
            Runtime.blockRelease(block)
        case .function(let function):
            ObjCRuntime.autoreleasepool { darwinCallable(function)(context) }
        case nil:
            break
        }
    }

    static func from(_ context: UnsafeMutableRawPointer?) -> SourceState? {
        context.map { Unmanaged<SourceState>.fromOpaque($0).takeUnretainedValue() }
    }

    static let event: Function = { context in keepingLinuxRegisters { SourceState.from(context)?.fire(.event) } }
    static let cancel: Function = { context in keepingLinuxRegisters { SourceState.from(context)?.fire(.cancel) } }
    static let registration: Function = { context in
        keepingLinuxRegisters { SourceState.from(context)?.fire(.registration) }
    }

    /// The Linux source's finalizer: the program's, then the state's
    /// reference goes.
    static let finalize: Function = { context in
        guard let context else { return }
        let state = Unmanaged<SourceState>.fromOpaque(context)
        let source = state.takeUnretainedValue()
        if let finalizer = source.finalizer { keepingLinuxRegisters { darwinCallable(finalizer)(source.context) } }
        state.release()
    }
}

/// Darwin's signal numbers on Linux, for DISPATCH_SOURCE_TYPE_SIGNAL.
/// SIGEMT and SIGINFO have no Linux counterpart.
private func linuxSignal(_ darwin: UInt) -> UInt? {
    switch darwin {
    case 1...6, 8, 9, 11, 13, 14, 15, 21, 22, 24...28: return darwin
    case 10: return 7      // SIGBUS
    case 12: return 31     // SIGSYS
    case 16: return 23     // SIGURG
    case 17: return 19     // SIGSTOP
    case 18: return 20     // SIGTSTP
    case 19: return 18     // SIGCONT
    case 20: return 17     // SIGCHLD
    case 23: return 29     // SIGIO
    case 30: return 10     // SIGUSR1
    case 31: return 12     // SIGUSR2
    default: return nil
    }
}

/// A source of messages on a Mach port (DISPATCH_SOURCE_TYPE_MACH_RECV): a
/// Linux data source that a thread of its own merges data into while the
/// port has messages, until the source is cancelled or the port goes. The
/// handler takes the message with mach_msg, as it does on Darwin.
enum MachWatch {
    typealias Wait = @convention(c) (UInt32, UInt32) -> Int32
    typealias Takes = @convention(c) () -> UInt64
    typealias WaitTaken = @convention(c) (UInt64, UInt32) -> Int32
    nonisolated(unsafe) static var wait: Wait?
    nonisolated(unsafe) static var takes: Takes?
    nonisolated(unsafe) static var waitTaken: WaitTaken?

    private final class Watch {
        let source: UnsafeMutableRawPointer
        let port: UInt32
        init(source: UnsafeMutableRawPointer, port: UInt32) { (self.source, self.port) = (source, port) }
    }

    /// Starts watching `port` for `source`, which stays retained until it is cancelled.
    static func start(_ source: UnsafeMutableRawPointer, port: UInt32) {
        guard wait != nil, takes != nil, waitTaken != nil else { return }
        linux_dispatch_retain(source)
        let watch = Unmanaged.passRetained(Watch(source: source, port: port)).toOpaque()
        var thread = pthread_t()
        let started = pthread_create(&thread, nil, { argument in
            let watch = Unmanaged<Watch>.fromOpaque(argument!).takeRetainedValue()
            MachWatch.run(watch.source, port: watch.port)
            return nil
        }, watch)
        if started == 0 {
            pthread_detach(thread)
        } else {
            Unmanaged<Watch>.fromOpaque(watch).release()
            linux_dispatch_release(source)
        }
    }

    private static func run(_ source: UnsafeMutableRawPointer, port: UInt32) {
        guard let wait, let takes, let waitTaken else { return }
        while linux_dispatch_source_testcancel(source) == 0 {
            let pending = wait(port, 100)
            if pending < 0 { break }
            if pending == 0 { continue }
            let seen = takes()
            linux_dispatch_source_merge_data(source, 1)
            // Until the handler has taken a message, or a moment passes.
            _ = waitTaken(seen, 200)
        }
        linux_dispatch_release(source)
    }
}

/// The types Linux lacks (memory pressure, processes and vnodes) give a
/// source that never fires, over a Linux data source: apps create them
/// unchecked, as Darwin's always can be, and resume, activate and cancel
/// them. Mach ports' sources are watched by a thread.
@c(_dispatch_source_create)
public func dispatch_source_create(_ type: UnsafeRawPointer?, _ handle: UInt, _ mask: UInt, _ queue: Object?) -> Object? {
    let kind = perry_dispatch_source_kind(type)
    guard kind >= 0 else { return nil }
    let inert = perry_linux_source_type(kind) == nil
    guard let linuxType = perry_linux_source_type(inert ? Int32(PERRY_SOURCE_DATA_OR.rawValue) : kind) else { return nil }
    let darwinHandle = handle
    var handle = handle
    var mask = mask
    if inert { (handle, mask) = (0, 0) }
    if kind == Int32(PERRY_SOURCE_SIGNAL.rawValue) {
        guard let signal = linuxSignal(handle) else { return nil }
        handle = signal
    }
    guard let linux = linux_dispatch_source_create(linuxType, handle, mask, Objects.linux(queue)) else { return nil }
    let state = SourceState()
    if kind == Int32(PERRY_SOURCE_SIGNAL.rawValue) || inert { state.signal = darwinHandle }
    linux_dispatch_set_context(linux, Unmanaged.passRetained(state).toOpaque())
    linux_dispatch_set_finalizer_f(linux, SourceState.finalize)
    if kind == Int32(PERRY_SOURCE_MACH_RECV.rawValue) { MachWatch.start(linux, port: UInt32(truncatingIfNeeded: darwinHandle)) }
    return Objects.make(Classes.source, linux: linux, state: state)
}

private func setHandler(_ source: Object?, _ kind: SourceState.Kind, _ handler: SourceState.Handler?,
                        _ install: (UnsafeMutableRawPointer?, Function?) -> Void, _ function: Function) {
    guard let state = Objects.state(source, as: SourceState.self) else { return }
    state.set(kind, handler)
    install(Objects.linux(source), handler == nil ? nil : function)
}

@c(_dispatch_source_set_event_handler)
public func dispatch_source_set_event_handler(_ source: Object?, _ block: UnsafeMutableRawPointer?) {
    setHandler(source, .event, block.map { .block(Blocks.copy($0)) }, linux_dispatch_source_set_event_handler_f,
               SourceState.event)
}

@c(_dispatch_source_set_event_handler_f)
public func dispatch_source_set_event_handler_f(_ source: Object?, _ handler: Function?) {
    setHandler(source, .event, handler.map { .function($0) }, linux_dispatch_source_set_event_handler_f,
               SourceState.event)
}

@c(_dispatch_source_set_cancel_handler)
public func dispatch_source_set_cancel_handler(_ source: Object?, _ block: UnsafeMutableRawPointer?) {
    setHandler(source, .cancel, block.map { .block(Blocks.copy($0)) }, linux_dispatch_source_set_cancel_handler_f,
               SourceState.cancel)
}

@c(_dispatch_source_set_cancel_handler_f)
public func dispatch_source_set_cancel_handler_f(_ source: Object?, _ handler: Function?) {
    setHandler(source, .cancel, handler.map { .function($0) }, linux_dispatch_source_set_cancel_handler_f,
               SourceState.cancel)
}

@c(_dispatch_source_set_registration_handler)
public func dispatch_source_set_registration_handler(_ source: Object?, _ block: UnsafeMutableRawPointer?) {
    setHandler(source, .registration, block.map { .block(Blocks.copy($0)) },
               linux_dispatch_source_set_registration_handler_f, SourceState.registration)
}

@c(_dispatch_source_set_registration_handler_f)
public func dispatch_source_set_registration_handler_f(_ source: Object?, _ handler: Function?) {
    setHandler(source, .registration, handler.map { .function($0) },
               linux_dispatch_source_set_registration_handler_f, SourceState.registration)
}

@c(_dispatch_source_cancel)
public func dispatch_source_cancel(_ source: Object?) {
    linux_dispatch_source_cancel(Objects.linux(source))
}

@c(_dispatch_source_testcancel)
public func dispatch_source_testcancel(_ source: Object?) -> Int {
    linux_dispatch_source_testcancel(Objects.linux(source))
}

@c(_dispatch_source_get_data)
public func dispatch_source_get_data(_ source: Object?) -> UInt {
    linux_dispatch_source_get_data(Objects.linux(source))
}

@c(_dispatch_source_get_handle)
public func dispatch_source_get_handle(_ source: Object?) -> UInt {
    Objects.state(source, as: SourceState.self)?.signal ?? linux_dispatch_source_get_handle(Objects.linux(source))
}

@c(_dispatch_source_get_mask)
public func dispatch_source_get_mask(_ source: Object?) -> UInt {
    linux_dispatch_source_get_mask(Objects.linux(source))
}

@c(_dispatch_source_merge_data)
public func dispatch_source_merge_data(_ source: Object?, _ value: UInt) {
    linux_dispatch_source_merge_data(Objects.linux(source), value)
}

@DarwinC("_dispatch_source_set_timer")
public func dispatch_source_set_timer(_ source: Object?, _ start: UInt64, _ interval: UInt64,
                                      _ leeway: UInt64) {
    // The interval and leeway are nanoseconds on both.
    linux_dispatch_source_set_timer(Objects.linux(source), DarwinTime.linux(start),
                                    interval, leeway)
}
