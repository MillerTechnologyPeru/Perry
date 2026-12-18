import PerryObjCInterop

// CoreWLAN's passwords of Wi-Fi networks. NetworkManager keeps those of the
// host's networks and gives them to nobody without asking its user, so none
// is found here, as for a network macOS has no password for, and none is
// saved.

private let badParameter: Int32 = -50       // errSecParam
private let notAvailable: Int32 = -25291    // errSecNotAvailable
private let itemNotFound: Int32 = -25300    // errSecItemNotFound

/// CWKeychainDomain's user (1) and system (2) keychains, with a network.
private func isValid(_ domain: Int, _ ssid: UnsafeMutableRawPointer?) -> Bool { (1...2).contains(domain) && ssid != nil }

/// OSStatus CWKeychainFindWiFiPassword(CWKeychainDomain, NSData *ssid,
/// NSString **password)
@c(_CWKeychainFindWiFiPassword)
public func CWKeychainFindWiFiPassword(_ domain: Int, _ ssid: UnsafeMutableRawPointer?, _ password: UnsafeMutableRawPointer?) -> Int32 {
    isValid(domain, ssid) ? itemNotFound : badParameter
}

/// OSStatus CWKeychainSetWiFiPassword(CWKeychainDomain, NSData *ssid,
/// NSString *password)
@c(_CWKeychainSetWiFiPassword)
public func CWKeychainSetWiFiPassword(_ domain: Int, _ ssid: UnsafeMutableRawPointer?, _ password: UnsafeMutableRawPointer?) -> Int32 {
    isValid(domain, ssid) && password != nil ? notAvailable : badParameter
}

/// OSStatus CWKeychainDeleteWiFiPassword(CWKeychainDomain, NSData *ssid):
/// nothing to delete is no error.
@c(_CWKeychainDeleteWiFiPassword)
public func CWKeychainDeleteWiFiPassword(_ domain: Int, _ ssid: UnsafeMutableRawPointer?) -> Int32 {
    isValid(domain, ssid) ? 0 : badParameter
}
