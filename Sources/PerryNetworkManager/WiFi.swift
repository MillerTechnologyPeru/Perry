import Glibc

// What CoreWLAN and MobileWiFi both make of NetworkManager's answers, and how
// their synchronous calls ask for them.

package enum WiFi {
    /// The channel number of a frequency in MHz, as CWChannel reports it.
    package static func channel(frequency: Int) -> Int {
        switch frequency {
        case 2412...2472: (frequency - 2407) / 5   // 2.4 GHz: channels 1–13
        case 2484: 14
        case 5000...5895: (frequency - 5000) / 5   // 5 GHz
        case 5955...7115: (frequency - 5950) / 5   // 6 GHz
        default: 0
        }
    }

    /// A received-signal level in dBm from NetworkManager's 0–100 strength.
    /// CoreWLAN reports rssiValue in dBm; NetworkManager gives a percentage,
    /// so this is the common linear inverse, −100 dBm (0) to −50 dBm (100).
    package static func rssi(strength: Int) -> Int { strength / 2 - 100 }

    /// An SSID's text, as CWNetwork's -ssid gives it. Non-UTF-8 SSIDs, which
    /// the API also allows, come back as their bytes' Latin-1 reading.
    package static func ssidString(_ bytes: [UInt8]) -> String {
        if let text = String(bytes: bytes, encoding: .utf8) { return text }
        return String(bytes.map { Character(UnicodeScalar($0)) })
    }
}

/// With PERRY_WIFI_TRACE set, what the interfaces ask of NetworkManager and
/// hear back, on stderr.
nonisolated(unsafe) private let tracing = getenv("PERRY_WIFI_TRACE") != nil

package func wlanTrace(_ message: @autoclosure () -> String) {
    guard tracing else { return }
    let line = "perry: Wi-Fi: \(message())\n"
    line.withCString { _ = write(2, $0, strlen($0)) }
}

/// A value carried across concurrency domains that the provider keeps
/// consistent itself.
package struct Unchecked<Value>: @unchecked Sendable {
    package let value: Value
    package init(_ value: Value) { self.value = value }
}

/// Runs an async body to completion on the calling thread. The frameworks'
/// accessors are synchronous, as on Darwin, where NetworkManager is asked on
/// its actor.
package enum Blocking {
    private final class Box<T>: @unchecked Sendable { var value: T? }

    package static func wait<T: Sendable>(_ body: @escaping @Sendable () async -> T) -> T {
        let box = Box<T>()
        let semaphore = UnsafeMutablePointer<sem_t>.allocate(capacity: 1)
        sem_init(semaphore, 0, 0)
        let signal = Unchecked(semaphore)
        Task {
            box.value = await body()
            sem_post(signal.value)
        }
        while sem_wait(semaphore) != 0 {}
        sem_destroy(semaphore)
        semaphore.deallocate()
        return box.value!
    }
}
