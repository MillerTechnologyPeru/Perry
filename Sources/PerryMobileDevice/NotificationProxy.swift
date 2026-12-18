import Glibc

// The device's notification proxy (com.apple.mobile.notification_proxy), as
// iTunes uses it to tell the device it is about to sync and to hear back: each
// message is a property list behind a four byte big-endian length. A program
// sends ObserveNotification and PostNotification with a name, and listens for
// the RelayNotification messages the device sends when a name it observes is
// posted on the device.

/// void callback(CFStringRef name, void *context), called on a thread of ours.
public typealias RelayCallback = @convention(c) (CFRef?, UnsafeMutableRawPointer?) -> Void

private func sendCommand(_ connection: ServiceConnection, _ command: String, name: String?) -> Int32 {
    let pairs = [("Command", command)] + (name.map { [("Name", $0)] } ?? [])
    guard let dictionary = CF.dictionary(pairs) else { return AMDError.undefined }
    defer { CF.release(dictionary) }
    guard let body = CF.xml(of: dictionary) else { return AMDError.undefined }
    let length = UInt32(body.count)
    let framed = [UInt8(length >> 24 & 0xFF), UInt8(length >> 16 & 0xFF), UInt8(length >> 8 & 0xFF), UInt8(length & 0xFF)] + body
    return connection.send(framed, count: framed.count) == framed.count ? 0 : AMDError.undefined
}

private final class Listener: @unchecked Sendable {
    let connection: ServiceConnection
    let callback: RelayCallback
    let context: UnsafeMutableRawPointer?

    init(connection: ServiceConnection, callback: RelayCallback, context: UnsafeMutableRawPointer?) {
        (self.connection, self.callback, self.context) = (connection, callback, context)
    }

    /// Exactly `count` bytes, or nil once the connection ends.
    private func read(_ count: Int) -> [UInt8]? {
        var bytes = [UInt8](repeating: 0, count: count)
        var have = 0
        while have < count {
            let got = bytes.withUnsafeMutableBytes { buffer in
                connection.receive(into: buffer.baseAddress! + have, count: count - have, timeout: 500)
            }
            if got < 0 { return nil }
            have += got
        }
        return bytes
    }

    func run() {
        while let header = read(4) {
            let length = Int(header[0]) << 24 | Int(header[1]) << 16 | Int(header[2]) << 8 | Int(header[3])
            guard length > 0, length < 16 << 20, let body = read(length) else { return }
            guard let message = CF.propertyList(xml: body) else {
                mobileTrace("notification proxy: unreadable message of \(length) bytes")
                continue
            }
            defer { CF.release(message) }
            let command = CF.text(of: CF.value(in: message, forKey: "Command"))
            let name = CF.value(in: message, forKey: "Name")
            mobileTrace("notification proxy: \(command ?? "?") \(CF.text(of: name) ?? "")")
            if command == "RelayNotification", let name {
                callback(name, context)
            } else if command == "ProxyDeath" {
                return
            }
        }
    }
}

/// int AMDSecureListenForNotifications(AMDServiceConnectionRef, callback, void *context, ...):
/// starts reading the connection for notifications the device relays.
@c(_AMDSecureListenForNotifications)
public func AMDSecureListenForNotifications(_ connection: CFRef?, _ callback: RelayCallback?, _ context: UnsafeMutableRawPointer?, _ extra: Int) -> Int32 {
    guard let service = ServiceConnection.find(connection), let callback else { return AMDError.invalidArgument }
    mobileTrace("AMDSecureListenForNotifications")
    let listener = Unmanaged.passRetained(Listener(connection: service, callback: callback, context: context)).toOpaque()
    var thread = pthread_t()
    let started = pthread_create(&thread, nil, { argument in
        let listener = Unmanaged<Listener>.fromOpaque(argument!)
        listener.takeUnretainedValue().run()
        listener.release()
        return nil
    }, listener)
    guard started == 0 else {
        Unmanaged<Listener>.fromOpaque(listener).release()
        return AMDError.undefined
    }
    pthread_detach(thread)
    return 0
}

/// int AMDSecureObserveNotification(AMDServiceConnectionRef, CFStringRef name).
@c(_AMDSecureObserveNotification)
public func AMDSecureObserveNotification(_ connection: CFRef?, _ name: CFRef?) -> Int32 {
    guard let service = ServiceConnection.find(connection), let text = CF.text(of: name) else { return AMDError.invalidArgument }
    mobileTrace("AMDSecureObserveNotification \(text)")
    return sendCommand(service, "ObserveNotification", name: text)
}

/// int AMDSecurePostNotification(AMDServiceConnectionRef, CFStringRef name, ...).
@c(_AMDSecurePostNotification)
public func AMDSecurePostNotification(_ connection: CFRef?, _ name: CFRef?, _ extra: Int) -> Int32 {
    guard let service = ServiceConnection.find(connection), let text = CF.text(of: name) else { return AMDError.invalidArgument }
    mobileTrace("AMDSecurePostNotification \(text)")
    return sendCommand(service, "PostNotification", name: text)
}
