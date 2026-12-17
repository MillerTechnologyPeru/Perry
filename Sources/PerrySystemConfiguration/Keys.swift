import Glibc
import PerryObjCInterop

// The dynamic store's keys, as SCDynamicStoreKey makes them: a domain
// ("State:", "Setup:"), then the network's global, interface or service
// path and the entity ("State:/Network/Global/IPv4"). The domains', entities'
// and properties' names, as macOS has them. And SCErrorString: the
// framework's statuses (1001 and on) as macOS words them, else the Darwin
// errno's, as libSystem's strerror words it.

/// A key of its parts, joined by "/" (+1).
private func key(_ parts: [UnsafeMutableRawPointer?]) -> UnsafeMutableRawPointer? {
    let strings = parts.map { $0.map { String(objCArgument: $0) } }
    guard strings.allSatisfy({ $0 != nil }) else { return nil }
    return ObjCRuntime.retain(strings.map { $0! }.joined(separator: "/").objCArgument())
}

private func text(_ value: String) -> UnsafeMutableRawPointer? { value.objCArgument() }

@c(_SCDynamicStoreKeyCreateNetworkGlobalEntity)
public func SCDynamicStoreKeyCreateNetworkGlobalEntity(_ allocator: UnsafeRawPointer?, _ domain: UnsafeMutableRawPointer?,
                                                       _ entity: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    key([domain, text("Network/Global"), entity])
}

@c(_SCDynamicStoreKeyCreateNetworkInterface)
public func SCDynamicStoreKeyCreateNetworkInterface(_ allocator: UnsafeRawPointer?, _ domain: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    key([domain, text("Network/Interface")])
}

@c(_SCDynamicStoreKeyCreateNetworkInterfaceEntity)
public func SCDynamicStoreKeyCreateNetworkInterfaceEntity(_ allocator: UnsafeRawPointer?, _ domain: UnsafeMutableRawPointer?,
                                                          _ interface: UnsafeMutableRawPointer?,
                                                          _ entity: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    entity == nil ? key([domain, text("Network/Interface"), interface]) : key([domain, text("Network/Interface"), interface, entity])
}

@c(_SCDynamicStoreKeyCreateNetworkServiceEntity)
public func SCDynamicStoreKeyCreateNetworkServiceEntity(_ allocator: UnsafeRawPointer?, _ domain: UnsafeMutableRawPointer?,
                                                        _ service: UnsafeMutableRawPointer?,
                                                        _ entity: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    entity == nil ? key([domain, text("Network/Service"), service]) : key([domain, text("Network/Service"), service, entity])
}

@c(_SCDynamicStoreKeyCreateProxies)
public func SCDynamicStoreKeyCreateProxies(_ allocator: UnsafeRawPointer?) -> UnsafeMutableRawPointer? {
    ObjCRuntime.retain(text("State:/Network/Global/Proxies"))
}

@c(_SCDynamicStoreKeyCreateComputerName)
public func SCDynamicStoreKeyCreateComputerName(_ allocator: UnsafeRawPointer?) -> UnsafeMutableRawPointer? {
    ObjCRuntime.retain(text("Setup:/System"))
}

@c(_SCDynamicStoreKeyCreateHostNames)
public func SCDynamicStoreKeyCreateHostNames(_ allocator: UnsafeRawPointer?) -> UnsafeMutableRawPointer? {
    ObjCRuntime.retain(text("Setup:/Network/HostNames"))
}

/// CFStringRef SCDynamicStoreKeyCreate(CFAllocatorRef, CFStringRef format, ...):
/// a key of a format and its arguments (+1), as CFStringCreateWithFormat
/// makes it. variadic.S passes the arguments as a Darwin va_list.
@c
public func perry_sc_dynamic_store_key_create(_ allocator: UnsafeRawPointer?, _ format: UnsafeMutableRawPointer?,
                                              _ arguments: UnsafeRawPointer?) -> UnsafeMutableRawPointer? {
    typealias Create = @convention(c) (UnsafeRawPointer?, UnsafeRawPointer?, UnsafeMutableRawPointer?,
                                       UnsafeRawPointer?) -> UnsafeMutableRawPointer?
    guard let format else { return nil }
    guard let create = DynamicStoreSources.lookup?(DynamicStoreSources.coreFoundation, "_CFStringCreateWithFormatAndArguments") else {
        return ObjCRuntime.retain(format)
    }
    return unsafeBitCast(create, to: Create.self)(allocator, nil, format, arguments)
}

// MARK: - Errors

enum Errors {
    /// libSystem's strerror, of Darwin's errno values.
    nonisolated(unsafe) static var strerror: (@convention(c) (Int32) -> UnsafeMutablePointer<CChar>?)?

    static let messages: [Int32: String] = [
        0: "Success!", 1001: "Failed!", 1002: "Invalid argument", 1003: "Permission denied", 1004: "No such key",
        1005: "Key already defined", 1006: "Lock already held", 1007: "Lock required for this operation",
        2001: "Configuration daemon session not active", 2002: "Configuration daemon not (no longer) available",
        2003: "Notifier is currently active", 3001: "Preference session not active", 3002: "Preferences update currently in progress",
        3003: "Configuration file not found", 4001: "Network reachability cannot be determined",
    ]

    /// Each message's C string, made once and kept.
    nonisolated(unsafe) private static var strings: [Int32: UnsafeMutablePointer<CChar>] = [:]
    private static let lock = Lock()

    static func string(_ status: Int32) -> UnsafePointer<CChar>? {
        if let message = messages[status] {
            return lock.withLock {
                if let made = strings[status] { return UnsafePointer(made) }
                let made = strdup(message)!
                strings[status] = made
                return UnsafePointer(made)
            }
        }
        if status < 1000, let strerror, let message = strerror(status) { return UnsafePointer(message) }
        return unknown
    }

    nonisolated(unsafe) static let unknown: UnsafePointer<CChar> = UnsafePointer(strdup("unknown error code")!)
}

/// A static C string: the status's message.
@c(_SCErrorString)
public func SCErrorString(_ status: Int32) -> UnsafePointer<CChar>? { Errors.string(status) }

/// The status of the last call on this thread that failed, 0 if it succeeded.
@c(_SCError) public func SCError() -> Int32 { LastStatus.value }

@ObjCConstants
enum DynamicStoreKeys {
    static let kSCDynamicStoreDomainState = "State:"
    static let kSCDynamicStoreDomainSetup = "Setup:"
    static let kSCDynamicStoreDomainFile = "File:"
    static let kSCDynamicStoreDomainPlugin = "Plugin:"
    static let kSCDynamicStoreDomainPrefs = "Prefs:"
    static let kSCDynamicStoreUseSessionKeys = "UseSessionKeys"

    static let kSCCompNetwork = "Network"
    static let kSCCompService = "Service"
    static let kSCCompGlobal = "Global"
    static let kSCCompInterface = "Interface"
    static let kSCCompSystem = "System"
    static let kSCCompAnyRegex = "[^/]+"

    static let kSCEntNetIPv4 = "IPv4"
    static let kSCEntNetIPv6 = "IPv6"
    static let kSCEntNetInterface = "Interface"
    static let kSCEntNetDNS = "DNS"
    static let kSCEntNetProxies = "Proxies"
    static let kSCEntNetEthernet = "Ethernet"
    static let kSCEntNetAirPort = "AirPort"
    static let kSCEntNetLink = "Link"
    static let kSCEntNetDHCP = "DHCP"
    static let kSCEntNetPPP = "PPP"

    static let kSCPropNetIPv4Addresses = "Addresses"
    static let kSCPropNetIPv4BroadcastAddresses = "BroadcastAddresses"
    static let kSCPropNetIPv4ConfigMethod = "ConfigMethod"
    static let kSCPropNetIPv4Router = "Router"
    static let kSCPropNetIPv4SubnetMasks = "SubnetMasks"
    static let kSCPropNetIPv6Addresses = "Addresses"
    static let kSCPropNetIPv6ConfigMethod = "ConfigMethod"
    static let kSCPropNetIPv6Flags = "Flags"
    static let kSCPropNetIPv6PrefixLength = "PrefixLength"
    static let kSCPropNetIPv6Router = "Router"
    static let kSCPropNetDNSDomainName = "DomainName"
    static let kSCPropNetDNSSearchDomains = "SearchDomains"
    static let kSCPropNetDNSServerAddresses = "ServerAddresses"
    static let kSCPropNetLinkActive = "Active"
    static let kSCPropInterfaceName = "InterfaceName"
    static let kSCPropUserDefinedName = "UserDefinedName"
    static let kSCPropNetInterfaceDeviceName = "DeviceName"
    static let kSCPropNetInterfaceHardware = "Hardware"
    static let kSCPropNetInterfaceType = "Type"
    static let kSCValNetInterfaceTypeEthernet = "Ethernet"
    static let kSCValNetIPv4ConfigMethodDHCP = "DHCP"
    static let kSCValNetIPv6ConfigMethodAutomatic = "Automatic"
    static let kSCDynamicStorePropNetPrimaryInterface = "PrimaryInterface"
    static let kSCDynamicStorePropNetPrimaryService = "PrimaryService"
    static let kSCDynamicStorePropNetInterfaces = "Interfaces"

    static let kSCPropNetProxiesExceptionsList = "ExceptionsList"
    static let kSCPropNetProxiesExcludeSimpleHostnames = "ExcludeSimpleHostnames"
    static let kSCPropNetProxiesFTPEnable = "FTPEnable"
    static let kSCPropNetProxiesFTPPort = "FTPPort"
    static let kSCPropNetProxiesFTPProxy = "FTPProxy"
    static let kSCPropNetProxiesFTPPassive = "FTPPassive"
    static let kSCPropNetProxiesGopherEnable = "GopherEnable"
    static let kSCPropNetProxiesGopherPort = "GopherPort"
    static let kSCPropNetProxiesGopherProxy = "GopherProxy"
    static let kSCPropNetProxiesHTTPEnable = "HTTPEnable"
    static let kSCPropNetProxiesHTTPPort = "HTTPPort"
    static let kSCPropNetProxiesHTTPProxy = "HTTPProxy"
    static let kSCPropNetProxiesHTTPSEnable = "HTTPSEnable"
    static let kSCPropNetProxiesHTTPSPort = "HTTPSPort"
    static let kSCPropNetProxiesHTTPSProxy = "HTTPSProxy"
    static let kSCPropNetProxiesRTSPEnable = "RTSPEnable"
    static let kSCPropNetProxiesRTSPPort = "RTSPPort"
    static let kSCPropNetProxiesRTSPProxy = "RTSPProxy"
    static let kSCPropNetProxiesSOCKSEnable = "SOCKSEnable"
    static let kSCPropNetProxiesSOCKSPort = "SOCKSPort"
    static let kSCPropNetProxiesSOCKSProxy = "SOCKSProxy"
    static let kSCPropNetProxiesProxyAutoConfigEnable = "ProxyAutoConfigEnable"
    static let kSCPropNetProxiesProxyAutoConfigJavaScript = "ProxyAutoConfigJavaScript"
    static let kSCPropNetProxiesProxyAutoConfigURLString = "ProxyAutoConfigURLString"
    static let kSCPropNetProxiesProxyAutoDiscoveryEnable = "ProxyAutoDiscoveryEnable"
}
