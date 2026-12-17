import Glibc
import PerryObjCInterop

// What the dynamic store holds: the host's network as macOS's configd lays it
// out. "State:" is what is so now, by interface, by service and for the whole
// machine, and "Setup:" what is configured. Each read looks at the host again:
// its interfaces and their addresses, the kernel's default routes and
// /etc/resolv.conf.
//
// A service is an Ethernet or Wi-Fi interface, or whichever other one the
// default route is through, and its ID the interface's name, as
// SCNetworkServiceGetServiceID says. Linux keeps no one record of how an
// interface gets its addresses, so services say DHCP and Automatic, as
// macOS's do unless set otherwise.

/// A value in the store, a property list.
enum StoreValue: Equatable {
    case string(String)
    case number(Int32)
    case boolean(Bool)
    case array([StoreValue])
    case dictionary([String: StoreValue])

    static func strings(_ values: [String]) -> StoreValue { .array(values.map { .string($0) }) }

    /// The object it is to programs (+1).
    func object() -> UnsafeMutableRawPointer? {
        let send = ObjCRuntime.msgSend
        switch self {
        case .string(let value):
            return ObjCRuntime.retain(value.objCArgument())
        case .number(let value):
            typealias Make = @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer?, Int32) -> UnsafeMutableRawPointer?
            return ObjCRuntime.retain(unsafeBitCast(send, to: Make.self)(
                ObjCRuntime.classObject("NSNumber"), ObjCRuntime.selector("numberWithInt:"), value))
        case .boolean(let value):
            typealias Make = @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer?, Bool) -> UnsafeMutableRawPointer?
            return ObjCRuntime.retain(unsafeBitCast(send, to: Make.self)(
                ObjCRuntime.classObject("NSNumber"), ObjCRuntime.selector("numberWithBool:"), value))
        case .array(let values):
            return makeInterfaceArray(consuming: values.map { $0.object() })
        case .dictionary(let values):
            typealias Make = @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer?, UnsafeMutableRawPointer?,
                                             UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?
            let entries = Array(values)
            let objects = makeInterfaceArray(consuming: entries.map { $0.value.object() })
            let keys = makeInterfaceArray(consuming: entries.map { StoreValue.string($0.key).object() })
            defer {
                ObjCRuntime.release(objects)
                ObjCRuntime.release(keys)
            }
            return ObjCRuntime.retain(unsafeBitCast(send, to: Make.self)(
                ObjCRuntime.classObject("NSDictionary"), ObjCRuntime.selector("dictionaryWithObjects:forKeys:"), objects, keys))
        }
    }
}

/// A host interface and its addresses.
private struct HostInterface {
    var isLoopback = false
    var isLink = false
    var ipv4: [(address: String, mask: String, broadcast: String?)] = []
    var ipv6: [(address: String, prefix: Int32)] = []

    /// The host's interfaces by name.
    static func all() -> [String: HostInterface] {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0 else { return [:] }
        defer { freeifaddrs(head) }
        var interfaces: [String: HostInterface] = [:]
        var next = head
        while let entry = next?.pointee {
            next = entry.ifa_next
            guard let name = entry.ifa_name.map({ String(cString: $0) }) else { continue }
            var interface = interfaces[name] ?? HostInterface()
            interface.isLoopback = entry.ifa_flags & UInt32(IFF_LOOPBACK) != 0
            switch entry.ifa_addr.map({ Int32($0.pointee.sa_family) }) {
            case AF_PACKET:
                interface.isLink = true
            case AF_INET:
                if let address = text(entry.ifa_addr), let mask = text(entry.ifa_netmask) {
                    let broadcasts = entry.ifa_flags & UInt32(IFF_BROADCAST) != 0
                    interface.ipv4.append((address, mask, broadcasts ? text(entry.ifa_ifu.ifu_broadaddr) : nil))
                }
            case AF_INET6:
                if let address = text(entry.ifa_addr), let mask = entry.ifa_netmask {
                    let prefix = mask.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { mask in
                        withUnsafeBytes(of: mask.pointee.sin6_addr) { $0.reduce(0) { $0 + $1.nonzeroBitCount } }
                    }
                    interface.ipv6.append((address, Int32(prefix)))
                }
            default: break
            }
            interfaces[name] = interface
        }
        return interfaces
    }

    /// An IPv4 or IPv6 address as text, without a scope.
    private static func text(_ address: UnsafeMutablePointer<sockaddr>?) -> String? {
        guard let address else { return nil }
        if Int32(address.pointee.sa_family) == AF_INET6 {
            return address.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) {
                withUnsafeBytes(of: $0.pointee.sin6_addr) { addressText(AF_INET6, $0) }
            }
        }
        return address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
            withUnsafeBytes(of: $0.pointee.sin_addr) { addressText(AF_INET, $0) }
        }
    }
}

private func addressText(_ family: Int32, _ bytes: UnsafeRawBufferPointer) -> String? {
    var buffer = [CChar](repeating: 0, count: 64)
    guard inet_ntop(family, bytes.baseAddress, &buffer, socklen_t(buffer.count)) != nil else { return nil }
    return String(cString: buffer)
}

/// A file's lines, each as its words.
private func words(ofFile path: String) -> [[Substring]] {
    guard let file = fopen(path, "re") else { return [] }
    defer { fclose(file) }
    var contents: [UInt8] = []
    var buffer = [UInt8](repeating: 0, count: 4096)
    while case let count = fread(&buffer, 1, buffer.count, file), count > 0 { contents += buffer[..<count] }
    return String(decoding: contents, as: UTF8.self).split(separator: "\n").map { line in
        line.split { $0 == " " || $0 == "\t" || $0 == "\r" }
    }
}

/// The default route the kernel prefers: its interface, and its gateway if it
/// has one.
private struct DefaultRoute {
    var interface: String
    var gateway: String?

    static func ipv4() -> DefaultRoute? {
        // Iface Destination Gateway Flags RefCnt Use Metric Mask ..., the
        // addresses as the hexadecimal of their words in memory.
        let routes: [(metric: Int, route: DefaultRoute)] = words(ofFile: "/proc/net/route").compactMap { fields in
            guard fields.count >= 8, UInt32(fields[1], radix: 16) == 0, UInt32(fields[7], radix: 16) == 0,
                  let gateway = UInt32(fields[2], radix: 16), let flags = Int32(fields[3], radix: 16), flags & 1 != 0,
                  let metric = Int(fields[6]) else { return nil }
            let text = gateway == 0 ? nil : withUnsafeBytes(of: gateway) { addressText(AF_INET, $0) }
            return (metric, DefaultRoute(interface: String(fields[0]), gateway: text))
        }
        return routes.min { $0.metric < $1.metric }?.route
    }

    static func ipv6() -> DefaultRoute? {
        // destination length source length gateway metric refcnt use flags
        // interface. The loopback interface's refuses what has no other.
        let routes: [(metric: UInt32, route: DefaultRoute)] = words(ofFile: "/proc/net/ipv6_route").compactMap { fields in
            guard fields.count >= 10, fields[0].allSatisfy({ $0 == "0" }), fields[1] == "00", fields[9] != "lo",
                  let metric = UInt32(fields[5], radix: 16), let flags = UInt32(fields[8], radix: 16),
                  flags & 1 != 0, flags & 0x200 == 0, fields[4].utf8.count == 32 else { return nil }
            let digits = Array(fields[4])
            let bytes = stride(from: 0, to: 32, by: 2).compactMap { UInt8(String(digits[$0...$0 + 1]), radix: 16) }
            guard bytes.count == 16 else { return nil }
            let text = bytes.allSatisfy { $0 == 0 } ? nil : bytes.withUnsafeBytes { addressText(AF_INET6, $0) }
            return (metric, DefaultRoute(interface: String(fields[9]), gateway: text))
        }
        return routes.min { $0.metric < $1.metric }?.route
    }
}

enum NetworkStore {
    /// Everything in the store, by key.
    static func contents() -> [String: StoreValue] {
        let interfaces = HostInterface.all()
        let routes = ["IPv4": DefaultRoute.ipv4(), "IPv6": DefaultRoute.ipv6()].compactMapValues { $0 }
        let primary = (routes["IPv4"] ?? routes["IPv6"])?.interface
        let names = interfaces.keys.sorted()
        let services = names.filter { name in
            let interface = interfaces[name]!
            return interface.isLink && !interface.isLoopback && (isEthernet(name) || name == primary)
        }
        var store: [String: StoreValue] = [
            "State:/Network/Interface": .dictionary(["Interfaces": .strings(names)]),
            "State:/Network/Global/Proxies": proxies,
            "Setup:/Network/HostNames": .dictionary(["LocalHostName": .string(hostName())]),
            "Setup:/System": .dictionary(["ComputerName": .string(hostName()), "ComputerNameEncoding": .number(0x0800_0100)]),
            "Setup:/Network/Global/IPv4": .dictionary([
                "ServiceOrder": .strings(services.filter { $0 == primary } + services.filter { $0 != primary }),
            ]),
        ]

        for name in names {
            let interface = interfaces[name]!
            let state = "State:/Network/Interface/\(name)"
            if !interface.isLoopback {
                store[state + "/Link"] = .dictionary(["Active": .boolean(words(ofFile: "/sys/class/net/\(name)/carrier").first?.first == "1")])
            }
            if !interface.ipv4.isEmpty {
                var addresses = ipv4(interface)
                let broadcasts = interface.ipv4.compactMap(\.broadcast)
                if !broadcasts.isEmpty { addresses["BroadcastAddresses"] = .strings(broadcasts) }
                store[state + "/IPv4"] = .dictionary(addresses)
            }
            if !interface.ipv6.isEmpty {
                var addresses = ipv6(interface)
                addresses["Flags"] = .array(interface.ipv6.map { _ in .number(0) })
                store[state + "/IPv6"] = .dictionary(addresses)
            }
        }

        for name in services {
            let interface = interfaces[name]!
            let wireless = isWireless(name)
            let title = StoreValue.string(wireless ? "Wi-Fi" : name)
            let setup = "Setup:/Network/Service/\(name)"
            store[setup] = .dictionary(["UserDefinedName": title])
            store[setup + "/Interface"] = .dictionary([
                "DeviceName": .string(name), "Hardware": .string(wireless ? "AirPort" : "Ethernet"),
                "Type": .string("Ethernet"), "UserDefinedName": title,
            ])
            store[setup + "/IPv4"] = .dictionary(["ConfigMethod": .string("DHCP")])
            store[setup + "/IPv6"] = .dictionary(["ConfigMethod": .string("Automatic")])
            store[setup + "/Proxies"] = proxies

            for (entity, addresses) in [("IPv4", interface.ipv4.isEmpty ? nil : ipv4(interface)),
                                        ("IPv6", interface.ipv6.isEmpty ? nil : ipv6(interface))] {
                guard var addresses else { continue }
                addresses["InterfaceName"] = .string(name)
                if let route = routes[entity], route.interface == name, let gateway = route.gateway {
                    addresses["Router"] = .string(gateway)
                }
                store["State:/Network/Service/\(name)/\(entity)"] = .dictionary(addresses)
            }
        }

        for (entity, route) in routes {
            var global: [String: StoreValue] = ["PrimaryInterface": .string(route.interface), "PrimaryService": .string(route.interface)]
            if let gateway = route.gateway { global["Router"] = .string(gateway) }
            store["State:/Network/Global/\(entity)"] = .dictionary(global)
        }
        // The resolver's settings are the machine's, so its primary service's.
        if let resolver = resolver() {
            store["State:/Network/Global/DNS"] = resolver
            if let primary, services.contains(primary) { store["State:/Network/Service/\(primary)/DNS"] = resolver }
        }
        return store
    }

    /// The keys a pattern matches whole, sorted, or nil if it is no regular
    /// expression.
    static func keys(of contents: [String: StoreValue], matching pattern: String) -> [String]? {
        keys(Array(contents.keys), matching: pattern)
    }

    static func keys(_ keys: [String], matching pattern: String) -> [String]? {
        var expression = regex_t()
        let whole = (pattern.hasPrefix("^") ? "" : "^") + pattern + (pattern.hasSuffix("$") ? "" : "$")
        guard regcomp(&expression, whole, REG_EXTENDED) == 0 else { return nil }
        defer { regfree(&expression) }
        return keys.filter { regexec(&expression, $0, 0, nil, 0) == 0 }.sorted()
    }

    /// Whether an interface is an Ethernet one, as Wi-Fi's are, and not a
    /// tunnel or a modem's.
    private static func isEthernet(_ name: String) -> Bool {
        words(ofFile: "/sys/class/net/\(name)/type").first?.first == "1"
    }

    /// No proxy, and passive FTP, as macOS has it at first.
    private static let proxies = StoreValue.dictionary([
        "ExceptionsList": .strings(["*.local", "169.254/16"]), "FTPPassive": .number(1),
    ])

    private static func ipv4(_ interface: HostInterface) -> [String: StoreValue] {
        ["Addresses": .strings(interface.ipv4.map(\.address)), "SubnetMasks": .strings(interface.ipv4.map(\.mask))]
    }

    private static func ipv6(_ interface: HostInterface) -> [String: StoreValue] {
        ["Addresses": .strings(interface.ipv6.map(\.address)), "PrefixLength": .array(interface.ipv6.map { .number($0.prefix) })]
    }

    private static func resolver() -> StoreValue? {
        var servers: [String] = []
        var search: [String] = []
        var domain: String?
        for fields in words(ofFile: "/etc/resolv.conf") where fields.count > 1 {
            switch fields[0] {
            case "nameserver": servers.append(String(fields[1]))
            case "search": search = fields[1...].map(String.init)
            case "domain": domain = String(fields[1])
            default: break
            }
        }
        guard !servers.isEmpty else { return nil }
        var settings: [String: StoreValue] = ["ServerAddresses": .strings(servers)]
        if !search.isEmpty { settings["SearchDomains"] = .strings(search) }
        if let domain { settings["DomainName"] = .string(domain) }
        return .dictionary(settings)
    }
}
