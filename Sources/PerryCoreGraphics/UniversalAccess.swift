// HIServices' Universal Access, which ApplicationServices re-exports and the
// loader maps here on every Mac architecture: screen zoom is never on.

// Mac apps' alone: armv7 runs only iOS apps, so it has none of this.
#if !arch(arm)
/// Boolean UAZoomEnabled(void).
@c(_UAZoomEnabled)
public func UAZoomEnabled() -> UInt8 { 0 }

/// OSStatus UAZoomChangeFocus(const CGRect *, const CGRect *, UAZoomChangeFocusType):
/// where zoom should look; with zoom off there is nothing to move.
@c(_UAZoomChangeFocus)
public func UAZoomChangeFocus(_ focus: UnsafeRawPointer?, _ highlight: UnsafeRawPointer?, _ type: UInt32) -> Int32 { 0 }
#endif
