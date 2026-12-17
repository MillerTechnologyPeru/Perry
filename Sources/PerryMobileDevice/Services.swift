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
    /// Keeps the device, and so its usbmuxd connection, open.
    private let device: Device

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

    func invalidate() {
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
    guard let made = started.connection else { return started.error }
    connection.pointee = made.object
    return AMDError.success
}

/// ssize_t AMDServiceConnectionSend(AMDServiceConnectionRef, const void *, size_t).
@c(_AMDServiceConnectionSend)
public func AMDServiceConnectionSend(_ connection: CFRef?, _ bytes: UnsafeRawPointer?, _ count: Int) -> Int {
    guard let service = ServiceConnection.find(connection), let bytes else { return -1 }
    return service.send(bytes, count: count)
}

/// ssize_t AMDServiceConnectionReceive(AMDServiceConnectionRef, void *, size_t).
@c(_AMDServiceConnectionReceive)
public func AMDServiceConnectionReceive(_ connection: CFRef?, _ buffer: UnsafeMutableRawPointer?, _ count: Int) -> Int {
    guard let service = ServiceConnection.find(connection), let buffer else { return -1 }
    return service.receive(into: buffer, count: count, timeout: 30_000)
}

@c(_AMDServiceConnectionInvalidate)
public func AMDServiceConnectionInvalidate(_ connection: CFRef?) {
    ServiceConnection.find(connection)?.invalidate()
}

/// int AMDServiceConnectionGetSocket(AMDServiceConnectionRef): -1, until the
/// connection's descriptor is reachable.
@c(_AMDServiceConnectionGetSocket)
public func AMDServiceConnectionGetSocket(_ connection: CFRef?) -> Int32 { -1 }

@c(_AMDServiceConnectionGetSecureIOContext)
public func AMDServiceConnectionGetSecureIOContext(_ connection: CFRef?) -> CFRef? { nil }
