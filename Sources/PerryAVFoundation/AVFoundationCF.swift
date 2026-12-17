import CPerryMedia
import PerryObjCInterop

// The CF playback entry points share the same objects and playback pipeline
// as the Objective-C AVFoundation API. Create and Copy return owned references.
private func object<T: AnyObjCObject>(_ pointer: UnsafeMutableRawPointer?, as type: T.Type) -> T? {
    pointer.flatMap { NSObject($0).as(type) }
}

@c(_AVCFURLAssetCreateWithURLAndOptions)
public func AVCFURLAssetCreateWithURLAndOptions(
    _ allocator: UnsafeRawPointer?, _ url: UnsafeMutableRawPointer?,
    _ options: UnsafeMutableRawPointer?, _ queue: UnsafeRawPointer?
) -> UnsafeMutableRawPointer? {
    guard let url = object(url, as: NSURL.self), queue != nil else { return nil }
    return AVURLAsset.make(AVURLAsset.objCClass, url: url, options: options.map { NSObject($0) }).objCOwnedReturnValue()
}

@c(_AVCFPlayerItemCreateWithAsset)
public func AVCFPlayerItemCreateWithAsset(_ allocator: UnsafeRawPointer?, _ asset: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let asset = object(asset, as: AVAsset.self) else { return nil }
    return AVPlayerItem.make(AVPlayerItem.objCClass, asset: asset).objCOwnedReturnValue()
}

@c(_AVCFPlayerCreateWithPlayerItemAndOptions)
public func AVCFPlayerCreateWithPlayerItemAndOptions(
    _ allocator: UnsafeRawPointer?, _ item: UnsafeMutableRawPointer?,
    _ options: UnsafeRawPointer?, _ queue: UnsafeRawPointer?
) -> UnsafeMutableRawPointer? {
    guard let item = object(item, as: AVPlayerItem.self) else { return nil }
    return AVPlayer.make(AVPlayer.objCClass, item: item).objCOwnedReturnValue()
}

@c(_AVCFQueuePlayerGetTypeID)
public func AVCFQueuePlayerGetTypeID() -> UInt { AVQueuePlayer.cfTypeID }

@c(_AVCFQueuePlayerCreateWithPlayerItemsAndOptions)
public func AVCFQueuePlayerCreateWithPlayerItemsAndOptions(
    _ allocator: UnsafeRawPointer?, _ items: UnsafeMutableRawPointer?,
    _ options: UnsafeRawPointer?, _ queue: UnsafeRawPointer?
) -> UnsafeMutableRawPointer? {
    AVQueuePlayer.make(AVQueuePlayer.objCClass, items: items.map { NSObject($0) }).objCOwnedReturnValue()
}

@c(_AVCFQueuePlayerCopyCurrentItems)
public func AVCFQueuePlayerCopyCurrentItems(_ player: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    object(player, as: AVQueuePlayer.self)?.items().objCOwnedReturnValue()
}

@c(_AVCFQueuePlayerAdvanceToNextItem)
public func AVCFQueuePlayerAdvanceToNextItem(_ player: UnsafeMutableRawPointer?) {
    object(player, as: AVQueuePlayer.self)?.advanceToNextItem()
}

@c(_AVCFQueuePlayerCanInsertItem)
public func AVCFQueuePlayerCanInsertItem(
    _ player: UnsafeMutableRawPointer?, _ item: UnsafeMutableRawPointer?, _ after: UnsafeMutableRawPointer?
) -> Bool {
    guard let player = object(player, as: AVQueuePlayer.self), let item = object(item, as: AVPlayerItem.self),
          after == nil || player.containsItem(after), !player.containsItem(item.objcObject) else { return false }
    return player.canInsert(item, after: object(after, as: AVPlayerItem.self))
}

@c(_AVCFQueuePlayerInsertItem)
public func AVCFQueuePlayerInsertItem(
    _ player: UnsafeMutableRawPointer?, _ item: UnsafeMutableRawPointer?, _ after: UnsafeMutableRawPointer?
) -> Int32 {
    guard AVCFQueuePlayerCanInsertItem(player, item, after) else { return -50 }
    object(player, as: AVQueuePlayer.self)?.insert(object(item, as: AVPlayerItem.self), after: object(after, as: AVPlayerItem.self))
    return 0
}

@c(_AVCFQueuePlayerRemoveItem)
public func AVCFQueuePlayerRemoveItem(_ player: UnsafeMutableRawPointer?, _ item: UnsafeMutableRawPointer?) -> Int32 {
    guard let player = object(player, as: AVQueuePlayer.self), player.containsItem(item) else { return -50 }
    player.remove(object(item, as: AVPlayerItem.self))
    return 0
}

@c(_AVCFQueuePlayerRemoveAllItems)
public func AVCFQueuePlayerRemoveAllItems(_ player: UnsafeMutableRawPointer?) {
    object(player, as: AVQueuePlayer.self)?.removeAllItems()
}

@c(_AVCFPlayerCopyCurrentItem)
public func AVCFPlayerCopyCurrentItem(_ player: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    object(player, as: AVPlayer.self)?.currentItem()?.objCOwnedReturnValue()
}

@c(_AVCFPlayerGetStatus)
public func AVCFPlayerGetStatus(_ player: UnsafeMutableRawPointer?) -> Int { object(player, as: AVPlayer.self)?.status() ?? 0 }

@c(_AVCFPlayerGetRate)
public func AVCFPlayerGetRate(_ player: UnsafeMutableRawPointer?) -> Float { object(player, as: AVPlayer.self)?.rate() ?? 0 }
@c(_AVCFPlayerSetRate)
public func AVCFPlayerSetRate(_ player: UnsafeMutableRawPointer?, _ rate: Float) { object(player, as: AVPlayer.self)?.setRate(rate) }

@c(_AVCFPlayerGetVolume)
public func AVCFPlayerGetVolume(_ player: UnsafeMutableRawPointer?) -> Float { object(player, as: AVPlayer.self)?.volume() ?? 0 }
@c(_AVCFPlayerSetVolume)
public func AVCFPlayerSetVolume(_ player: UnsafeMutableRawPointer?, _ volume: Float) { object(player, as: AVPlayer.self)?.setVolume(volume) }

@c(_AVCFPlayerIsMuted)
public func AVCFPlayerIsMuted(_ player: UnsafeMutableRawPointer?) -> Bool { object(player, as: AVPlayer.self)?.isMuted() ?? false }
@c(_AVCFPlayerSetMuted)
public func AVCFPlayerSetMuted(_ player: UnsafeMutableRawPointer?, _ muted: Bool) { object(player, as: AVPlayer.self)?.setMuted(muted) }

@c(_AVCFPlayerItemGetCurrentTime)
public func AVCFPlayerItemGetCurrentTime(_ item: UnsafeMutableRawPointer?) -> CMTime {
    object(item, as: AVPlayerItem.self)?.currentTime() ?? .invalid
}

@c(_AVCFPlayerItemGetDuration)
public func AVCFPlayerItemGetDuration(_ item: UnsafeMutableRawPointer?) -> CMTime {
    object(item, as: AVPlayerItem.self)?.duration() ?? .invalid
}

// A provider without a protected-content backend cannot create a session.
// Nil is also how AVFoundationCF reports an unavailable provider.
@c(__AVCFInitializeRetainedProtectedContentPlaybackSupportSessionAsynchronouslyForProviderWithOptions)
public func AVCFInitializeRetainedProtectedContentPlaybackSupportSessionAsynchronouslyForProviderWithOptions(
    _ provider: UnsafeRawPointer?, _ options: UnsafeRawPointer?
) -> UnsafeMutableRawPointer? { nil }
