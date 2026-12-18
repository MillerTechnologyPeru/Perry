// What the Wi-Fi backends report: NetworkManager's on Linux, WifiManager's on Android.

package struct NMError: Error, Sendable {
    package let name: String
    package let message: String
}

/// A Wi-Fi device, as CWInterface and WiFiDeviceClient reflect it.
package struct NMDevice: Sendable {
    package let path: String
    package let interface: String        // "wlan0"
    package let hardwareAddress: String  // "aa:bb:cc:dd:ee:ff"
    package let state: Int
    package let activeAccessPoint: String?
}

/// An access point, as CWNetwork and WiFiNetwork reflect it.
package struct NMAccessPoint: Sendable, Hashable {
    package let path: String
    package let ssid: [UInt8]
    package let bssid: String
    package let frequency: Int           // MHz
    package let strength: Int            // 0–100
    package let flags: Int
    package let wpaFlags: Int
    package let rsnFlags: Int
    package let mode: Int

    package init(path: String, ssid: [UInt8], bssid: String, frequency: Int, strength: Int, flags: Int, wpaFlags: Int, rsnFlags: Int, mode: Int) {
        self.path = path
        self.ssid = ssid
        self.bssid = bssid
        self.frequency = frequency
        self.strength = strength
        self.flags = flags
        self.wpaFlags = wpaFlags
        self.rsnFlags = rsnFlags
        self.mode = mode
    }
}
