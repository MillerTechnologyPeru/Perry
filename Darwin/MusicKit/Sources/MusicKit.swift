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

// MARK: - Catalog items and playback

extension Host {
    static func call(_ name: String) { symbol(name, as: (@convention(c) () -> Void).self)?() }

    static func play(container type: Int32, _ identifier: String) -> Bool {
        guard let play = symbol("perry_musickit_play_container", as: (@convention(c) (Int32, UnsafePointer<CChar>) -> Bool).self) else { return false }
        return identifier.withCString { play(type, $0) }
    }

    /// 0 stopped, 1 playing, 2 paused.
    static var playbackState: Int32 { symbol("perry_musickit_playback_state", as: (@convention(c) () -> Int32).self)?() ?? 0 }

    /// The playback time in milliseconds.
    static var position: Int64 { symbol("perry_musickit_position", as: (@convention(c) () -> Int64).self)?() ?? 0 }
}

/// An item of Apple Music's catalog by its id there.
@available(iOS 15.0, *)
public struct MusicItemID: Hashable, Sendable, ExpressibleByStringLiteral, CustomStringConvertible {
    public let rawValue: String
    public init(_ rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { self.rawValue = value }
    public var description: String { rawValue }
}

/// What the player plays: a container of the catalog by its id.
@available(iOS 15.0, *)
public protocol PlayableMusicItem: Sendable {
    var id: MusicItemID { get }
    /// The container's kind in the provider: 1 album, 2 playlist, 3 station.
    var perryContainerType: Int32 { get }
}

@available(iOS 15.0, *)
public struct Album: PlayableMusicItem, Hashable, Sendable {
    public var id: MusicItemID
    public init(id: MusicItemID) { self.id = id }
    public var perryContainerType: Int32 { 1 }
}

@available(iOS 15.0, *)
public struct Playlist: PlayableMusicItem, Hashable, Sendable {
    public var id: MusicItemID
    public init(id: MusicItemID) { self.id = id }
    public var perryContainerType: Int32 { 2 }
}

@available(iOS 15.0, *)
public struct Station: PlayableMusicItem, Hashable, Sendable {
    public var id: MusicItemID
    public init(id: MusicItemID) { self.id = id }
    public var perryContainerType: Int32 { 3 }
}

/// Plays the Apple Music catalog: the app's own queue, in the SDK's player.
@available(iOS 15.0, *)
public final class ApplicationMusicPlayer: @unchecked Sendable {
    public static let shared = ApplicationMusicPlayer()

    public struct Queue: ExpressibleByArrayLiteral, Sendable {
        /// The containers to play, the first one now: the SDK's queue holds one.
        public var containers: [any PlayableMusicItem]
        public init(arrayLiteral elements: any PlayableMusicItem...) { containers = elements }
        public init(for items: [any PlayableMusicItem]) { containers = items }
    }

    public enum PlaybackStatus: Sendable {
        case stopped, playing, paused, interrupted, seekingForward, seekingBackward
    }

    public struct State: Sendable {
        public var playbackStatus: PlaybackStatus
    }

    public struct PlaybackError: Error, Sendable {}

    public var queue = Queue(for: [])

    public var state: State {
        switch Host.playbackState {
        case 1: return State(playbackStatus: .playing)
        case 2: return State(playbackStatus: .paused)
        default: return State(playbackStatus: .stopped)
        }
    }

    /// Where playback is, in seconds.
    public var playbackTime: TimeInterval { TimeInterval(Host.position) / 1000 }

    public var isPreparedToPlay: Bool { false }

    public func prepareToPlay() async throws {}

    /// Plays the queue's first container, or resumes where it was paused.
    public func play() async throws {
        if let first = queue.containers.first {
            guard Host.play(container: first.perryContainerType, first.id.rawValue) else { throw PlaybackError() }
            queue = Queue(for: Array(queue.containers.dropFirst()))
        } else {
            Host.call("perry_musickit_play")
        }
    }

    public func pause() { Host.call("perry_musickit_pause") }
    public func stop() { Host.call("perry_musickit_stop") }
    public func skipToNextEntry() async throws { Host.call("perry_musickit_skip_to_next") }
    public func skipToPreviousEntry() async throws { Host.call("perry_musickit_skip_to_previous") }
}
