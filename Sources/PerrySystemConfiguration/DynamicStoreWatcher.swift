import Glibc
import PerryObjCInterop

/// Tells sessions when keys they watch change. The kernel says over netlink
/// when a link, an address or a route does; the store is then read again and
/// compared with what it was. Resolver settings live in a file that is written
/// a moment after, so the store is read once a second for a while longer.
final class DynamicStoreWatcher: @unchecked Sendable {
    static let shared = DynamicStoreWatcher()

    /// How long after an event the store is still read, in seconds.
    private static let settling = 10

    private final class Watched {
        weak var state: DynamicStoreState?
        init(_ state: DynamicStoreState) { self.state = state }
    }

    private let lock = Lock()
    private var sessions: [Watched] = []
    private var contents: [String: StoreValue] = [:]
    private var running = false

    func watch(_ state: DynamicStoreState) {
        lock.withLock {
            sessions.removeAll { $0.state == nil }
            if !sessions.contains(where: { $0.state === state }) { sessions.append(Watched(state)) }
            guard !running else { return }
            let socket = Self.openSocket()
            guard socket >= 0 else { return }
            contents = NetworkStore.contents()
            running = true
            let argument = UnsafeMutableRawPointer(bitPattern: Int(socket) + 1)
            var thread = pthread_t()
            let started = pthread_create(&thread, nil, { argument in
                DynamicStoreWatcher.shared.run(Int32(Int(bitPattern: argument)) - 1)
                return nil
            }, argument)
            if started == 0 {
                pthread_detach(thread)
            } else {
                close(socket)
                running = false
            }
        }
    }

    /// A routing socket in the groups for links, addresses and routes.
    private static func openSocket() -> Int32 {
        let socket = Glibc.socket(AF_NETLINK, Int32(SOCK_RAW.rawValue | SOCK_CLOEXEC.rawValue), 0)   // NETLINK_ROUTE
        guard socket >= 0 else { return -1 }
        // sockaddr_nl: family, padding, port and groups. The groups are
        // RTMGRP_LINK, IPV4_IFADDR, IPV4_ROUTE, IPV6_IFADDR and IPV6_ROUTE.
        var address: [UInt32] = [0, 0, 0x1 | 0x10 | 0x40 | 0x100 | 0x400]
        address.withUnsafeMutableBytes { $0.storeBytes(of: UInt16(AF_NETLINK), as: UInt16.self) }
        let bound = address.withUnsafeBytes {
            bind(socket, $0.baseAddress!.assumingMemoryBound(to: sockaddr.self), socklen_t($0.count))
        }
        guard bound == 0 else {
            close(socket)
            return -1
        }
        return socket
    }

    private func run(_ socket: Int32) {
        var left = 0
        while true {
            var waiting = pollfd(fd: socket, events: Int16(POLLIN), revents: 0)
            let ready = poll(&waiting, 1, left > 0 ? 1000 : -1)
            if ready < 0 { continue }
            if ready > 0 {
                // One change comes as many messages: wait for a pause.
                repeat {
                    Self.drain(socket)
                    waiting.revents = 0
                } while poll(&waiting, 1, 100) > 0
                left = Self.settling
            } else {
                left -= 1
            }
            ObjCRuntime.autoreleasepool { compare() }
        }
    }

    private static func drain(_ socket: Int32) {
        var buffer = [UInt8](repeating: 0, count: 16384)
        while recv(socket, &buffer, buffer.count, Int32(MSG_DONTWAIT)) > 0 {}
    }

    private func compare() {
        let now = NetworkStore.contents()
        let (changed, states) = lock.withLock {
            let changed = Set(contents.keys).union(now.keys).filter { contents[$0] != now[$0] }
            contents = now
            return (changed, sessions.compactMap(\.state))
        }
        guard !changed.isEmpty else { return }
        states.forEach { $0.changed(changed) }
    }
}
