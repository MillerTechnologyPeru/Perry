import Foundation
import Testing

/// MobileWiFi over NetworkManager: the Foghorn fixture, which uses it as
/// AirPort Utility does, against a fake NetworkManager on a bus of the test's
/// own (Tests/Fixtures/networkmanager/fake-networkmanager.py).
@Suite(.enabled(if: MobileWiFi.available, "needs the Foghorn fixture, dbus-daemon and python3-dbus"))
struct MobileWiFiTests {

    private static let networks = [
        "made Quay password 1",
        "password at first none",
        "then made up",
        "removed 1",
        "joined 0 1 0",
        "made Pier password 0",
    ]

    @Test("An app lists devices and networks through NetworkManager, and can change nothing")
    func foghorn() throws {
        let bus = try Bluetooth.Bus(MobileWiFi.fake)
        defer { bus.stop() }
        let result = try runPerry([DarwinFixtures.app("Foghorn").path], environment: ["DBUS_SYSTEM_BUS_ADDRESS": bus.address])
        #expect(result.status == 0, "\(result.stderr)")
        let near = "  Harbour 02:00:00:00:01:a1 channel 6 RSSI -60 mode 2 password 1, RSN group 4 pair 4 keys 2, WPA none"
        let far = "  Harbour 02:00:00:00:01:a2 channel 36 RSSI -70 mode 2 password 1, RSN group 4 pair 4 keys 2, WPA none"
        let open = "  Café 02:00:00:00:01:a3 channel 1 RSSI -80 mode 2 password 0, RSN none, WPA none"
        let office = "  Office 02:00:00:00:01:a4 channel 149 RSSI -90 mode 2 password 1, RSN group 2 pair 4,2 keys 1, WPA group 2 pair 2 keys 1"
        #expect(result.stdout.lines == ["devices 1"] + Self.networks + [
            "wlan0 power 1", near,
            "scanned wlan0 on the main thread 1, error 0, networks 4", near, far, open, office, "callbacks 1",
            "scanned wlan0 on the main thread 1, error 0, networks 3", near, open, office, "callbacks 1",
            "scanned wlan0 on the main thread 1, error 0, networks 2", near, open, "callbacks 1",
            "scanned wlan0 on the main thread 1, error 0, networks 1", office, "callbacks 1",
            "scanned wlan0 on the main thread 1, error 89, networks -1", "callbacks 1",
            "joining refused 1",
            "power changed 0, then 1",
            "saved networks 0",
        ])
    }

    @Test("Without NetworkManager there are no devices")
    func unavailable() throws {
        let socket = TestEnvironment.fixtureBuild.appending(path: "no-such-bus").path
        let result = try runPerry([DarwinFixtures.app("Foghorn").path], environment: ["DBUS_SYSTEM_BUS_ADDRESS": "unix:path=\(socket)"])
        #expect(result.status == 0, "\(result.stderr)")
        #expect(result.stdout.lines == ["devices 0"] + Self.networks)
    }
}

enum MobileWiFi {
    static let fake = TestEnvironment.packageRoot.appending(path: "Tests/Fixtures/networkmanager/fake-networkmanager.py")
    static var available: Bool { Bluetooth.available && DarwinFixtures.built("Foghorn") }
}
