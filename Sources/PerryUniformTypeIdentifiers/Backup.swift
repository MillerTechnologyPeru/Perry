// CarbonCore's private Time Machine calls: there's no backup daemon here, so
// there are no settings, no proxies to it, no session and no status, and
// Time Machine reads as idle.

// Mac apps' alone: armv7 runs only iOS apps, so it has none of this.
#if !arch(arm)

/// _CSBackupSettingsCreate(allocator): the backup settings, none.
@c(__CSBackupSettingsCreate)
public func _CSBackupSettingsCreate(_ allocator: UnsafeRawPointer?) -> UnsafeMutableRawPointer? { nil }

/// The backup daemon's server: none.
@c(__CSBackupGetSharedServerProxy)
public func _CSBackupGetSharedServerProxy() -> UnsafeMutableRawPointer? { nil }

/// The backup daemon's status: none.
@c(__CSBackupGetSharedStatusProxy)
public func _CSBackupGetSharedStatusProxy() -> UnsafeMutableRawPointer? { nil }

/// The session backups run in: none.
@c(__CSBackupGetDefaultBackupSession)
public func _CSBackupGetDefaultBackupSession() -> UnsafeMutableRawPointer? { nil }

/// A session's status: none, as there's no session.
@c(__CSBackupCopySessionStatus)
public func _CSBackupCopySessionStatus(_ session: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? { nil }
#endif
