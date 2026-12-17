// Internet Config, the old store of the user's Internet preferences: an
// instance opens, and it holds no preference.

private let noErr: Int32 = 0
private let paramErr: Int32 = -50
private let preferenceNotFound: Int32 = -666  // icPrefNotFoundErr

/// OSStatus ICStart(ICInstance *, OSType creator).
@c(_ICStart)
public func ICStart(_ instance: UnsafeMutablePointer<UnsafeMutableRawPointer?>?, _ creator: UInt32) -> Int32 {
    guard let instance else { return paramErr }
    instance.pointee = UnsafeMutableRawPointer(bitPattern: 1)
    return noErr
}

/// OSStatus ICStop(ICInstance).
@c(_ICStop)
public func ICStop(_ instance: UnsafeMutableRawPointer?) -> Int32 { instance == nil ? paramErr : noErr }

/// OSStatus ICGetPref(ICInstance, ConstStr255Param key, ICAttr *, void *,
/// long *size).
@c(_ICGetPref)
public func ICGetPref(_ instance: UnsafeMutableRawPointer?, _ key: UnsafePointer<UInt8>?, _ attributes: UnsafeMutablePointer<UInt32>?,
                      _ buffer: UnsafeMutableRawPointer?, _ size: UnsafeMutablePointer<Int>?) -> Int32 {
    guard instance != nil, key != nil else { return paramErr }
    size?.pointee = 0
    return preferenceNotFound
}
