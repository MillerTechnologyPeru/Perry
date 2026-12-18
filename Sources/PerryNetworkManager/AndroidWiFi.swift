#if os(Android)
import AndroidApp
import AndroidContent
import AndroidContext
import AndroidJava
import AndroidNet
import Glibc
import JavaLangUtil
import SwiftJava
import SwiftJavaJNICore

// Android's Wi-Fi, through android.net.wifi.WifiManager and AndroidKit's
// bindings to it, in NetworkManager's place: CoreWLAN's interfaces and
// MobileWiFi's devices read the same NMDevice and NMAccessPoint from it.
//
// What Android allows is less than a Mac or a Linux desktop does:
//
// - Reading the connected network's SSID and BSSID, and the scan results, needs
//   ACCESS_FINE_LOCATION (and NEARBY_WIFI_DEVICES from Android 13), granted at
//   run time, and the device's location setting on. Without them Android hides
//   the SSID ("<unknown ssid>") and the BSSID (02:00:00:00:00:00), and the scan
//   list is empty. The first query asks for the permissions, once, through SDL's
//   Activity.
// - Scans are throttled: four in two minutes for a foreground app, one in
//   thirty minutes in the background, then startScan() returns false and the
//   last results stand. They are what scan(deviceAt:) returns then.
// - From Android 10 an app cannot turn Wi-Fi on or off: setWifiEnabled() does
//   nothing, so setWirelessEnabled(_:) is false.
// - The MAC address is hidden (02:00:00:00:00:00) from Android 6.
// - An app cannot join an arbitrary network or disassociate: only through a
//   WifiNetworkSuggestion or WifiNetworkSpecifier, which the user approves, and
//   which need Java callbacks this port does not have. Neither is offered.
//
// swift-java calls belong to the thread whose JNIEnv made them, so one thread
// of this file's own makes all of them, and the actor only queues work to it.

/// A thread that runs JNI work in order, attached to the JVM once.
private final class JNIThread: @unchecked Sendable {
    static let shared = JNIThread()

    private var mutex = pthread_mutex_t()
    private var condition = pthread_cond_t()
    private var queue: [() -> Void] = []

    private init() {
        pthread_mutex_init(&mutex, nil)
        pthread_cond_init(&condition, nil)
        var thread = pthread_t()
        let context = Unmanaged.passRetained(self).toOpaque()
        pthread_create(&thread, nil, { context in
            Unmanaged<JNIThread>.fromOpaque(context!).takeUnretainedValue().run()
            return nil
        }, context)
        pthread_detach(thread)
    }

    private func run() {
        while true {
            pthread_mutex_lock(&mutex)
            while queue.isEmpty { pthread_cond_wait(&condition, &mutex) }
            let work = queue.removeFirst()
            pthread_mutex_unlock(&mutex)
            work()
        }
    }

    func perform<T: Sendable>(_ body: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            pthread_mutex_lock(&mutex)
            queue.append { continuation.resume(returning: body()) }
            pthread_cond_signal(&condition)
            pthread_mutex_unlock(&mutex)
        }
    }
}

/// android.net.wifi.WifiManager's list of scan results, which AndroidKit's
/// bindings leave out.
extension WifiManager {
    @JavaMethod
    func getScanResults() -> List<ScanResult>!
}

private enum Permission {
    static let fineLocation = "android.permission.ACCESS_FINE_LOCATION"
    static let nearbyDevices = "android.permission.NEARBY_WIFI_DEVICES"
    static let granted: Int32 = 0   // PackageManager.PERMISSION_GRANTED

    /// What reading the network's identity needs on this Android.
    static func required(sdk: Int32) -> [String] { sdk >= 33 ? [fineLocation, nearbyDevices] : [fineLocation] }

    nonisolated(unsafe) private static var asked = false
    nonisolated(unsafe) private static var answered = sem_t()

    /// Asks the user for permissions through SDL's Activity, once per process,
    /// and waits for the answer, up to half a minute.
    static func request(_ names: [String]) {
        guard !asked else { return }
        asked = true
        guard let sdl = dlopen("libSDL3.so", RTLD_NOW | RTLD_NOLOAD),
              let symbol = dlsym(sdl, "SDL_RequestAndroidPermission") else {
            wlanTrace("SDL_RequestAndroidPermission not found; permissions stay as granted in Settings")
            return
        }
        typealias Callback = @convention(c) (UnsafeMutableRawPointer?, UnsafePointer<CChar>?, Bool) -> Void
        typealias Request = @convention(c) (UnsafePointer<CChar>?, Callback?, UnsafeMutableRawPointer?) -> Bool
        let request = unsafeBitCast(symbol, to: Request.self)
        sem_init(&answered, 0, 0)
        for name in names {
            let started = request(name, { _, permission, granted in
                wlanTrace("\(permission.map { String(cString: $0) } ?? "?") \(granted ? "granted" : "denied")")
                sem_post(&Permission.answered)
            }, nil)
            if started {
                var deadline = timespec()
                clock_gettime(CLOCK_REALTIME, &deadline)
                deadline.tv_sec += 30
                while sem_timedwait(&answered, &deadline) != 0, errno == EINTR {}
            }
        }
    }
}

package actor NetworkManager {
    package static let shared = NetworkManager()

    private static let interface = "wlan0"
    private static let hiddenAddress = "02:00:00:00:00:00"
    private static let unknownSSID = "<unknown ssid>"

    // MARK: JNI

    /// What the JNI thread keeps: the manager, the context and the SDK level.
    private struct Services: @unchecked Sendable {
        let context: Context
        let wifi: WifiManager
        let sdk: Int32
    }

    nonisolated(unsafe) private static var services: Services?
    nonisolated(unsafe) private static var attempted = false

    /// Called on the JNI thread.
    private static func connect() -> Services? {
        if let services { return services }
        guard !attempted else { return nil }
        attempted = true
        do {
            let jvm = try JavaVirtualMachine.shared()
            let environment = try jvm.environment()
            let application = try AndroidContext.application
            let context = Context(javaHolder: JavaObjectHolder(object: application.pointer, environment: environment))
            guard let service = context.getSystemService(context.javaClass.WIFI_SERVICE) else {
                wlanTrace("no WifiManager")
                return nil
            }
            let wifi = WifiManager(javaHolder: service.javaHolder)
            var property = [CChar](repeating: 0, count: 92)
            _ = __system_property_get("ro.build.version.sdk", &property)
            let sdk = Int32(String(cString: property)) ?? 28
            services = Services(context: context, wifi: wifi, sdk: sdk)
            wlanTrace("WifiManager on Android API \(sdk)")
            return services
        } catch {
            wlanTrace("no JVM: \(error)")
            return nil
        }
    }

    /// Whether the permissions that unredact the network's identity are held;
    /// asks for them on the first call when not. Called on the JNI thread.
    private static func hasPermissions(_ services: Services) -> Bool {
        let needed = Permission.required(sdk: services.sdk)
        func missing() -> [String] { needed.filter { services.context.checkSelfPermission($0) != Permission.granted } }
        guard !missing().isEmpty else { return true }
        Permission.request(missing())
        let still = missing()
        if !still.isEmpty { wlanTrace("permissions missing: \(still)") }
        return still.isEmpty
    }

    // MARK: Wi-Fi

    package func wifiDevices() async -> [NMDevice] {
        await JNIThread.shared.perform {
            guard let services = Self.connect() else { return [] }
            let enabled = services.wifi.isWifiEnabled()
            let info = enabled ? services.wifi.getConnectionInfo() : nil
            let connected = info.map { $0.getNetworkId() != -1 } ?? false
            var address = info?.getMacAddress() ?? ""
            if address.isEmpty || address == Self.hiddenAddress { address = Self.sysfsAddress() ?? Self.hiddenAddress }
            return [NMDevice(path: Self.interface, interface: Self.interface, hardwareAddress: address,
                             // NM_DEVICE_STATE_ACTIVATED, _DISCONNECTED, _UNAVAILABLE.
                             state: connected ? 100 : enabled ? 30 : 20,
                             activeAccessPoint: connected ? Self.interface : nil)]
        }
    }

    package func wifiDevice(named name: String?) async -> NMDevice? {
        let devices = await wifiDevices()
        guard let name else { return devices.first }
        return devices.first { $0.interface == name }
    }

    package var wirelessEnabled: Bool {
        get async { await JNIThread.shared.perform { Self.connect()?.wifi.isWifiEnabled() ?? false } }
    }

    /// An app cannot toggle Wi-Fi from Android 10; below it, WifiManager can.
    package func setWirelessEnabled(_ enabled: Bool) async -> Bool {
        await JNIThread.shared.perform { Self.connect()?.wifi.setWifiEnabled(enabled) ?? false }
    }

    package func activeAccessPoint(ofDevice path: String) async -> NMAccessPoint? {
        await JNIThread.shared.perform {
            guard let services = Self.connect(), services.wifi.isWifiEnabled(),
                  let info = services.wifi.getConnectionInfo(), info.getNetworkId() != -1 else { return nil }
            let located = Self.hasPermissions(services)
            var ssid = Array(info.getSSID().utf8)
            var bssid = info.getBSSID()
            // Quoted text is the SSID; bare hex is one that is not UTF-8.
            if ssid.count >= 2, ssid.first == UInt8(ascii: "\""), ssid.last == UInt8(ascii: "\"") {
                ssid = Array(ssid.dropFirst().dropLast())
            } else if let bytes = Self.hexBytes(String(decoding: ssid, as: UTF8.self)) {
                ssid = bytes
            }
            if !located || String(decoding: ssid, as: UTF8.self) == Self.unknownSSID { ssid = [] }
            if !located || bssid == Self.hiddenAddress { bssid = "" }
            wlanTrace("connection: ssid=\(ssid.count) bytes bssid=\(bssid) rssi=\(info.getRssi()) frequency=\(info.getFrequency())")
            return NMAccessPoint(path: bssid.isEmpty ? Self.interface : bssid, ssid: ssid, bssid: bssid,
                                 frequency: Int(info.getFrequency()), strength: Self.strength(dBm: Int(info.getRssi())),
                                 flags: 0, wpaFlags: 0, rsnFlags: 0, mode: 2)
        }
    }

    package func accessPoints(ofDevice path: String) async -> [NMAccessPoint] {
        await JNIThread.shared.perform {
            guard let services = Self.connect() else { return [] }
            return Self.results(services)
        }
    }

    /// Asks for a scan and waits, bounded, for fresher results than the ones
    /// there are. When Android throttles the scan, or location is not allowed,
    /// what the last scan found is returned.
    package func scan(deviceAt path: String, timeout: Double = 8) async -> [NMAccessPoint] {
        let started: Bool = await JNIThread.shared.perform {
            guard let services = Self.connect(), Self.hasPermissions(services) else { return false }
            let before = Self.newest(services)
            let accepted = services.wifi.startScan()
            wlanTrace("startScan() -> \(accepted); newest result \(before)")
            return accepted
        }
        if started {
            var waited = 0.0
            let before: Int64 = await JNIThread.shared.perform { Self.connect().map(Self.newest) ?? 0 }
            while waited < timeout {
                try? await Task.sleep(nanoseconds: 400_000_000)
                waited += 0.4
                let now: Int64 = await JNIThread.shared.perform { Self.connect().map(Self.newest) ?? 0 }
                if now != before { break }
            }
        }
        let points = await accessPoints(ofDevice: path)
        wlanTrace("scan -> \(points.count) access points")
        return points
    }

    // MARK: Results (on the JNI thread)

    private static func scanResults(_ services: Services) -> [ScanResult] {
        guard hasPermissions(services), let list = services.wifi.getScanResults() else { return [] }
        var results: [ScanResult] = []
        for index in 0..<list.size() {
            if let result = list.get(index) { results.append(result) }
        }
        return results
    }

    /// The newest result's timestamp, microseconds since boot.
    private static func newest(_ services: Services) -> Int64 {
        scanResults(services).map(\.timestamp).max() ?? 0
    }

    private static func results(_ services: Services) -> [NMAccessPoint] {
        scanResults(services).map { result in
            let security = Self.security(result.capabilities)
            return NMAccessPoint(path: result.BSSID, ssid: Array(result.SSID.utf8), bssid: result.BSSID,
                                 frequency: Int(result.frequency), strength: strength(dBm: Int(result.level)),
                                 flags: security.flags, wpaFlags: security.wpa, rsnFlags: security.rsn,
                                 mode: result.capabilities.contains("[IBSS]") ? 1 : 2)
        }
    }

    // MARK: Conversions

    /// NetworkManager's 0–100 strength for an RSSI, the inverse of WiFi.rssi:
    /// −100 dBm is 0 and −50 dBm or more is 100.
    static func strength(dBm: Int) -> Int { min(100, max(0, (dBm + 100) * 2)) }

    /// ScanResult.capabilities, "[WPA2-PSK-CCMP][RSN-SAE-CCMP][ESS]", as NetworkManager's
    /// 802.11 security flags: flags, WPA flags and RSN flags.
    static func security(_ capabilities: String) -> (flags: Int, wpa: Int, rsn: Int) {
        func flags(_ text: String) -> Int {
            var value = 0
            if text.contains("CCMP") || text.contains("GCMP") { value |= 0x8 | 0x80 }
            if text.contains("TKIP") { value |= 0x4 | 0x40 }
            if text.contains("PSK") { value |= 0x100 }
            if text.contains("EAP") || text.contains("802.1X") { value |= 0x200 }
            if text.contains("SAE") { value |= 0x400 }
            if text.contains("OWE") { value |= 0x800 }
            return value == 0 ? 0x8 | 0x80 : value
        }
        var wpa = 0, rsn = 0, privacy = capabilities.contains("WEP") ? 1 : 0
        for group in capabilities.split(separator: "]") {
            let text = String(group.drop { $0 == "[" })
            if text.hasPrefix("WPA2") || text.hasPrefix("WPA3") || text.hasPrefix("RSN") { rsn |= flags(text) }
            else if text.hasPrefix("WPA") { wpa |= flags(text) }
        }
        if wpa != 0 || rsn != 0 { privacy = 1 }
        return (privacy, wpa, rsn)
    }

    private static func hexBytes(_ text: String) -> [UInt8]? {
        let digits = Array(text.utf8)
        guard digits.count >= 2, digits.count % 2 == 0 else { return nil }
        var bytes: [UInt8] = []
        for index in stride(from: 0, to: digits.count, by: 2) {
            guard let high = hexValue(digits[index]), let low = hexValue(digits[index + 1]) else { return nil }
            bytes.append(high << 4 | low)
        }
        return bytes
    }

    private static func hexValue(_ digit: UInt8) -> UInt8? {
        switch digit {
        case UInt8(ascii: "0")...UInt8(ascii: "9"): digit - UInt8(ascii: "0")
        case UInt8(ascii: "a")...UInt8(ascii: "f"): digit - UInt8(ascii: "a") + 10
        case UInt8(ascii: "A")...UInt8(ascii: "F"): digit - UInt8(ascii: "A") + 10
        default: nil
        }
    }

    /// The interface's address, when SELinux lets the app read it.
    private static func sysfsAddress() -> String? {
        guard let file = fopen("/sys/class/net/\(interface)/address", "r") else { return nil }
        defer { fclose(file) }
        var buffer = [CChar](repeating: 0, count: 32)
        guard fgets(&buffer, Int32(buffer.count), file) != nil else { return nil }
        let text = String(cString: buffer).trimmingCharacters()
        return text.isEmpty ? nil : text
    }
}

private extension String {
    func trimmingCharacters() -> String {
        var scalars = Substring(self)
        while let last = scalars.last, last == "\n" || last == " " { scalars = scalars.dropLast() }
        return String(scalars)
    }
}
#endif
