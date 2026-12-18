// MusicKit: Apple Music's catalog and the user's library. Where the app is built with Apple's MusicKit for
// Android SDK (Scripts/build-android-musickit.sh), libPerryMusicKit.so is this framework's provider and
// answers for Apple Music: the user's sign-in and subscription. Anywhere else there is no Apple Music: the
// app's access to it is denied and stays so, and asking for it answers the same. The declarations are the
// framework's own (what apps bind to by Swift symbol), so library evolution is on and the types are
// resilient.
import Foundation

/// The provider's functions, by their symbols, in any image of the process (RTLD_DEFAULT): none when the
/// app has no MusicKit.
private enum Host {
    typealias Done = @convention(c) (Int32, UnsafeMutableRawPointer?) -> Void

    static func symbol<T>(_ name: String, as type: T.Type) -> T? {
        guard let address = dlsym(UnsafeMutableRawPointer(bitPattern: -2), name) else { return nil }
        return unsafeBitCast(address, to: T.self)
    }

    /// The provider's authorization status, as MusicAuthorization.Status's cases are numbered.
    static var authorization: Int32? {
        symbol("perry_musickit_authorization_status", as: (@convention(c) () -> Int32).self)?()
    }

    static var canPlayCatalog: Bool {
        symbol("perry_musickit_can_play_catalog", as: (@convention(c) () -> Bool).self)?() ?? false
    }

    final class Waiter {
        let continuation: CheckedContinuation<Int32, Never>
        init(_ continuation: CheckedContinuation<Int32, Never>) { self.continuation = continuation }
    }

    /// Signs the user in with Apple Music: the status once that ends. Denied with no provider.
    static func requestAuthorization() async -> Int32 {
        guard let request = symbol("perry_musickit_request_authorization", as: (@convention(c) (Done?, UnsafeMutableRawPointer?) -> Void).self) else { return 1 }
        return await withCheckedContinuation { continuation in
            let waiter = Unmanaged.passRetained(Waiter(continuation))
            request({ status, context in
                guard let context else { return }
                Unmanaged<Waiter>.fromOpaque(context).takeRetainedValue().continuation.resume(returning: status)
            }, waiter.toOpaque())
        }
    }
}

/// The app's access to Apple Music.
@available(iOS 15.0, *)
public struct MusicAuthorization {
    /// What the user has allowed: denied where there is no Apple Music to use.
    public static var currentStatus: MusicAuthorization.Status { Status(host: Host.authorization) }

    /// Asks for access: Apple Music's sign-in opens where there is one.
    public static func request() async -> MusicAuthorization.Status { Status(host: await Host.requestAuthorization()) }
}

@available(iOS 15.0, *)
extension MusicAuthorization {
    public enum Status: String, Sendable {
        case notDetermined
        case denied
        case restricted
        case authorized

        init(host: Int32?) {
            switch host {
            case 0: self = .notDetermined
            case 2: self = .restricted
            case 3: self = .authorized
            default: self = .denied
            }
        }
    }
}

@available(iOS 15.0, *)
extension MusicAuthorization.Status: CustomStringConvertible {
    public var description: String { rawValue }
}

/// What the signed-in user's Apple Music subscription allows.
@available(iOS 15.0, *)
public struct MusicSubscription: Equatable, Sendable {
    /// Whether the subscription plays Apple Music's catalog.
    public var canPlayCatalogContent: Bool
    /// Whether the user could subscribe: signed in, without a subscription that plays.
    public var canBecomeSubscriber: Bool
    /// Whether the user's library is in iCloud: it is not read here.
    public var hasCloudLibraryEnabled: Bool

    /// The subscription now.
    public static var current: MusicSubscription {
        get async throws {
            let signedIn = Host.authorization == 3
            let plays = signedIn && Host.canPlayCatalog
            return MusicSubscription(canPlayCatalogContent: plays, canBecomeSubscriber: signedIn && !plays, hasCloudLibraryEnabled: false)
        }
    }
}
