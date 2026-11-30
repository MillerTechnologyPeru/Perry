import GraphiteCore
import GraphiteEvents

// The Keyboard Layout API and KeyTranslate over Graphite's U.S. layout, the
// one key events are typed with. Its 'uchr' data is the marker
// UCKeyTranslate reads as that layout, and its 'KCHR' data the same, which
// KeyTranslate does not read.

/// The layout's KeyboardLayoutRef, and its data.
/// Static, never written: safe to share.
nonisolated(unsafe) private let usLayout = UnsafeRawPointer(("PerryUS" as StaticString).utf8Start)

/// OSStatus KLGetCurrentKeyboardLayout(KeyboardLayoutRef *).
@c(_KLGetCurrentKeyboardLayout)
public func KLGetCurrentKeyboardLayout(_ layout: UnsafeMutablePointer<UnsafeRawPointer?>?) -> Int32 {
    guard let layout else { return MacError.parameter.status }
    layout.pointee = usLayout
    return 0
}

/// OSStatus KLGetKeyboardLayoutProperty(KeyboardLayoutRef, KLPropertyTag,
/// const void **). Numbers come back as the pointer's value, as Carbon's do.
@c(_KLGetKeyboardLayoutProperty)
public func KLGetKeyboardLayoutProperty(_ layout: UnsafeRawPointer?, _ tag: UInt32,
                                        _ value: UnsafeMutablePointer<UnsafeRawPointer?>?) -> Int32 {
    guard layout == usLayout, let value else { return MacError.parameter.status }
    let us = KeyboardLayout.us
    switch KeyboardLayout.Property(rawValue: tag) {
    case .kchrData, .uchrData: value.pointee = usLayout
    case .identifier: value.pointee = UnsafeRawPointer(bitPattern: Int(us.identifier))
    case .groupIdentifier: value.pointee = UnsafeRawPointer(bitPattern: Int(us.groupIdentifier))
    case .kind: value.pointee = UnsafeRawPointer(bitPattern: Int(us.kind.rawValue))
    case .languageCode: value.pointee = UnsafeRawPointer(bitPattern: Int(us.languageCode))
    default: return MacError.parameter.status
    }
    return 0
}

/// UInt32 KeyTranslate(const void *transData, UInt16 keycode, UInt32 *state):
/// the character a key types, in MacRoman, in the U.S. layout, whatever
/// 'KCHR' resource it is given. There are no dead keys to keep in `state`.
@c(_KeyTranslate)
public func KeyTranslate(_ table: UnsafeRawPointer?, _ keyCode: UInt16, _ state: UnsafeMutablePointer<UInt32>?) -> UInt32 {
    KeyboardLayout.us.keyTranslate(keyCode)
}
