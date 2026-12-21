import Glibc

// AMDeviceSecureStartService and AMDServiceConnection: a service on the device
// (the ones lockdownd starts: com.apple.afc, com.apple.mobilebackup2, ...) and
// bytes to and from it. A connection is a CFData of a number and a tag, as
// the devices are.

final class ServiceConnection: @unchecked Sendable {
    let id: UInt32
    /// The reference the program holds (+1, ours).
    let object: CFRef
    private let lock = Lock()
    private var client: Handle?
    /// The program's end of a socket pair, and ours, which two threads join
    /// to the service: AFC is run over a descriptor.
    private var programSocket: Int32 = -1
    private var bridgeSocket: Int32 = -1
    private var bridging = false
    /// Keeps the device, and so its usbmuxd connection, open.
    private let device: Device

    /// The service's name, so it can be started again.
    nonisolated(unsafe) var name = ""

    private init(id: UInt32, object: CFRef, client: Handle, device: Device) {
        (self.id, self.object, self.client, self.device) = (id, object, client, device)
    }

    nonisolated(unsafe) private static var open: [UInt32: ServiceConnection] = [:]
    private static let tableLock = Lock()

    /// A connection over a libimobiledevice service client, which it owns.
    static func make(service: Handle, device: Device) -> ServiceConnection? {
        let id = Devices.newID()
        guard let object = CF.data(Devices.tag(.service, id)) else { return nil }
        let made = ServiceConnection(id: id, object: object, client: service, device: device)
        tableLock.withLock { open[id] = made }
        return made
    }

    /// The connection whose descriptor for the program is this one.
    static func find(socket: Int32) -> ServiceConnection? {
        tableLock.withLock { open.values.first { connection in connection.lock.withLock { connection.programSocket } == socket } }
    }

    /// Starts the same service again and gives its new descriptor, or nil.
    func restart() -> Int32? {
        guard !name.isEmpty else { return nil }
        if !device.hasSession { _ = device.startSession() }
        guard let fresh = device.startService(name).connection else { return nil }
        fresh.name = name
        let descriptor = fresh.socket()
        return descriptor >= 0 ? descriptor : nil
    }

    static func find(_ reference: CFRef?) -> ServiceConnection? {
        guard let id = Devices.number(.service, of: reference) else { return nil }
        return tableLock.withLock { open[id] }
    }

    /// Sends all of the bytes; how many, or -1.
    func send(_ bytes: UnsafeRawPointer, count: Int) -> Int {
        lock.withLock {
            guard let client, let send = IMD.serviceSend else { return -1 }
            var done = 0
            while done < count {
                var sent: UInt32 = 0
                let status = send(client, bytes + done, UInt32(min(count - done, 1 << 20)), &sent)
                guard status == 0, sent > 0 else {
                    mobileTrace("service_send: \(status)")
                    return done > 0 ? done : -1
                }
                done += Int(sent)
            }
            return done
        }
    }

    /// Waits for bytes: how many came, 0 on a timeout, or -1.
    func receive(into buffer: UnsafeMutableRawPointer, count: Int, timeout: UInt32) -> Int {
        guard let client = lock.withLock({ self.client }), let receive = IMD.serviceReceive else { return -1 }
        var received: UInt32 = 0
        let status = receive(client, buffer, UInt32(min(count, 1 << 20)), &received, timeout)
        // SERVICE_E_TIMEOUT.
        if status == -7 { return 0 }
        guard status == 0 else {
            mobileTrace("service_receive: \(status)")
            return -1
        }
        return Int(received)
    }

    /// A descriptor the program reads and writes the service's bytes on.
    func socket() -> Int32 {
        lock.withLock {
            if programSocket >= 0 { return programSocket }
            var pair: [Int32] = [-1, -1]
            guard client != nil, socketpair(AF_UNIX, Int32(SOCK_STREAM.rawValue), 0, &pair) == 0 else { return -1 }
            (programSocket, bridgeSocket, bridging) = (pair[0], pair[1], true)
            // Each thread holds a reference until it ends.
            for toDevice in [false, true] {
                let context = Unmanaged.passRetained(self).toOpaque()
                var thread = pthread_t()
                let started = pthread_create(&thread, nil, toDevice ? { argument in
                    let service = Unmanaged<ServiceConnection>.fromOpaque(argument!)
                    service.takeUnretainedValue().pump(toDevice: true)
                    service.release()
                    return nil
                } : { argument in
                    let service = Unmanaged<ServiceConnection>.fromOpaque(argument!)
                    service.takeUnretainedValue().pump(toDevice: false)
                    service.release()
                    return nil
                }, context)
                if started == 0 { pthread_detach(thread) } else { Unmanaged<ServiceConnection>.fromOpaque(context).release() }
            }
            return programSocket
        }
    }

    /// Moves bytes between the socket and the service until either closes.
    private func pump(toDevice: Bool) {
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        while lock.withLock({ bridging }) {
            if toDevice {
                var poll = pollfd(fd: bridgeSocket, events: Int16(POLLIN), revents: 0)
                guard Glibc.poll(&poll, 1, 500) >= 0 else { break }
                guard poll.revents & Int16(POLLIN) != 0 else {
                    if poll.revents & Int16(POLLHUP | POLLERR) != 0 { break }
                    continue
                }
                let count = read(bridgeSocket, &buffer, buffer.count)
                guard count > 0, send(buffer, count: count) == count else { break }
            } else {
                let count = receive(into: &buffer, count: buffer.count, timeout: 500)
                if count < 0 { break }
                if count == 0 { continue }
                var done = 0
                while done < count {
                    let written = write(bridgeSocket, Array(buffer[done..<count]), count - done)
                    if written <= 0 { return endBridge() }
                    done += written
                }
            }
        }
        endBridge()
    }

    private func endBridge() {
        lock.withLock {
            guard bridging else { return }
            bridging = false
            if bridgeSocket >= 0 { close(bridgeSocket) }
            bridgeSocket = -1
        }
    }

    func invalidate() {
        endBridge()
        lock.withLock {
            if let client { _ = IMD.serviceFree?(client) }
            client = nil
        }
        Self.tableLock.withLock { _ = Self.open.removeValue(forKey: id) }
    }
}

/// int AMDeviceSecureStartService(AMDeviceRef, CFStringRef service, CFDictionaryRef
/// options, AMDServiceConnectionRef *): a connection to the service (+1) for
/// the program to send and receive on, which needs a session.
@c(_AMDeviceSecureStartService)
public func AMDeviceSecureStartService(_ device: CFRef?, _ service: CFRef?, _ options: CFRef?, _ connection: UnsafeMutablePointer<CFRef?>?) -> Int32 {
    guard let device = Devices.device(device), let name = CF.text(of: service), let connection else { return AMDError.invalidArgument }
    mobileTrace("AMDeviceSecureStartService \(name)")
    let started = device.startService(name)
    mobileTrace("AMDeviceSecureStartService \(name) -> \(started.error)")
    guard let made = started.connection else { return started.error }
    made.name = name
    connection.pointee = made.object
    return AMDError.success
}

/// ssize_t AMDServiceConnectionSend(AMDServiceConnectionRef, const void *, size_t).
@c(_AMDServiceConnectionSend)
public func AMDServiceConnectionSend(_ connection: CFRef?, _ bytes: UnsafeRawPointer?, _ count: Int) -> Int {
    guard let service = ServiceConnection.find(connection), let bytes else { return -1 }
    let sent = service.send(bytes, count: count)
    mobileTrace("AMDServiceConnectionSend \(count) -> \(sent) \(preview(bytes, count))")
    return sent
}

/// ssize_t AMDServiceConnectionReceive(AMDServiceConnectionRef, void *, size_t).
@c(_AMDServiceConnectionReceive)
public func AMDServiceConnectionReceive(_ connection: CFRef?, _ buffer: UnsafeMutableRawPointer?, _ count: Int) -> Int {
    guard let service = ServiceConnection.find(connection), let buffer else { return -1 }
    let got = service.receive(into: buffer, count: count, timeout: 30_000)
    mobileTrace("AMDServiceConnectionReceive \(count) -> \(got) \(got > 0 ? preview(buffer, got) : "")")
    return got
}

/// The printable start of some bytes, for the trace.
private func preview(_ bytes: UnsafeRawPointer, _ count: Int) -> String {
    let shown = UnsafeRawBufferPointer(start: bytes, count: min(count, 160))
    return String(shown.map { $0 >= 32 && $0 < 127 ? Character(UnicodeScalar($0)) : "." })
}

@c(_AMDServiceConnectionInvalidate)
public func AMDServiceConnectionInvalidate(_ connection: CFRef?) {
    ServiceConnection.find(connection)?.invalidate()
}

/// int AMDServiceConnectionGetSocket(AMDServiceConnectionRef): a descriptor
/// for the connection, which a thread of ours joins to the service.
@c(_AMDServiceConnectionGetSocket)
public func AMDServiceConnectionGetSocket(_ connection: CFRef?) -> Int32 { ServiceConnection.find(connection)?.socket() ?? -1 }

@c(_AMDServiceConnectionGetSecureIOContext)
public func AMDServiceConnectionGetSecureIOContext(_ connection: CFRef?) -> CFRef? { nil }
