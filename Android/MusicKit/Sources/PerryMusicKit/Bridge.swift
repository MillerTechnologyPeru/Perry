import AndroidContent
import AppleMusicSDK
import SwiftJava
import SwiftJavaJNICore

// The functions' names are the Mach-O ones (a leading underscore), as a provider's are. What Perry's MusicKit (Darwin/Frameworks/MusicKit, running as a Mach-O library) reaches by symbol: C functions over
// Apple's MusicKit for Android SDK. The sign-in, the tokens and the activity are in PerryMusicKit.java; the
// SDK's player is driven here through its Swift bindings (AppleMusicSDK, made by wrap-java).
// SwiftJava exports JNI_OnLoad, which gives it the Java VM when Java loads this library.

/// The Java side, which the app's activity attached to.
private func shim() -> (JNIEnvironment, JavaClass<PerryMusicKitShim>)? {
    guard let env = try? JavaVirtualMachine.shared().environment(),
          let shim = try? JavaClass<PerryMusicKitShim>(environment: env) else { return nil }
    return (env, shim)
}

/// The SDK's player, once there is a signed-in user.
private func player() -> (JNIEnvironment, MediaPlayerController)? {
    guard let (env, shim) = shim(), let player = shim.player() else { return nil }
    return (env, player)
}

public typealias PerryMusicKitDone = @convention(c) (Int32, UnsafeMutableRawPointer?) -> Void

/// MusicAuthorization.Status: 0 notDetermined, 1 denied, 2 restricted, 3 authorized.
@_cdecl("_musickit_provider_authorization_status")
public func perry_musickit_authorization_status() -> Int32 {
    shim()?.1.status() ?? 1
}

/// Whether the signed-in user's subscription plays the catalog (MusicSubscription.canPlayCatalogContent).
@_cdecl("_musickit_provider_can_play_catalog")
public func perry_musickit_can_play_catalog() -> Bool {
    shim()?.1.canPlayCatalog() ?? false
}

/// Asks for access: Apple Music's sign-in opens, and done(status, context) is called when it ends.
@_cdecl("_musickit_provider_request_authorization")
public func perry_musickit_request_authorization(_ done: PerryMusicKitDone?, _ context: UnsafeMutableRawPointer?) {
    guard let done, let (_, shim) = shim() else { done?(1, context); return }
    shim.requestAuthorization(Int64(Int(bitPattern: unsafeBitCast(done, to: UnsafeRawPointer.self))), Int64(Int(bitPattern: context)))
}

/// PerryMusicKit.authorizationDone, native: Java reports the sign-in's end.
@_cdecl("Java_dev_perry_app_PerryMusicKit_authorizationDone")
public func perry_musickit_authorization_done(_ env: UnsafeMutableRawPointer?, _ type: UnsafeMutableRawPointer?, _ callback: Int64, _ context: Int64, _ status: Int32) {
    guard let function = UnsafeRawPointer(bitPattern: Int(callback)) else { return }
    unsafeBitCast(function, to: PerryMusicKitDone.self)(status, UnsafeMutableRawPointer(bitPattern: Int(context)))
}

/// Prepares a catalog container (1 album, 2 playlist, 3 station) by its Apple Music id, and plays it.
@_cdecl("_musickit_provider_play_container")
public func perry_musickit_play_container(_ type: Int32, _ identifier: UnsafePointer<CChar>) -> Bool {
    guard let (env, player) = player() else { return false }
    let builder = CatalogPlaybackQueueItemProvider.Builder(environment: env)
    _ = builder.containers(type, [String(cString: identifier)])
    guard let provider = builder.build() else { return false }
    player.prepare(provider, true)
    return true
}

@_cdecl("_musickit_provider_play")
public func perry_musickit_play() { player()?.1.play() }

@_cdecl("_musickit_provider_pause")
public func perry_musickit_pause() { player()?.1.pause() }

@_cdecl("_musickit_provider_stop")
public func perry_musickit_stop() { player()?.1.stop() }

@_cdecl("_musickit_provider_skip_to_next")
public func perry_musickit_skip_to_next() { player()?.1.skipToNextItem() }

@_cdecl("_musickit_provider_skip_to_previous")
public func perry_musickit_skip_to_previous() { player()?.1.skipToPreviousItem() }

/// The SDK's PlaybackState: 0 stopped, 1 playing, 2 paused.
@_cdecl("_musickit_provider_playback_state")
public func perry_musickit_playback_state() -> Int32 { player()?.1.getPlaybackState() ?? 0 }

/// The playback time in milliseconds.
@_cdecl("_musickit_provider_position")
public func perry_musickit_position() -> Int64 { player()?.1.getCurrentPosition() ?? 0 }

/// The current item's title, artist and album, each copied (and ended with a zero) into a buffer of its size.
@_cdecl("_musickit_provider_current_item")
public func perry_musickit_current_item(_ title: UnsafeMutablePointer<CChar>?, _ titleSize: Int,
                                        _ artist: UnsafeMutablePointer<CChar>?, _ artistSize: Int,
                                        _ album: UnsafeMutablePointer<CChar>?, _ albumSize: Int) -> Bool {
    func copy(_ string: String?, _ buffer: UnsafeMutablePointer<CChar>?, _ size: Int) {
        guard let buffer, size > 0 else { return }
        let bytes = Array((string ?? "").utf8.prefix(size - 1))
        for (index, byte) in bytes.enumerated() { buffer[index] = CChar(bitPattern: byte) }
        buffer[bytes.count] = 0
    }
    guard let (_, player) = player(), let item = player.getCurrentItem()?.getItem() else { return false }
    copy(item.getTitle(), title, titleSize)
    copy(item.getArtistName(), artist, artistSize)
    copy(item.getAlbumTitle(), album, albumSize)
    return true
}
