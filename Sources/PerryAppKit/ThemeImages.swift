// AppKit's private readers of the theme's pictures, which Xcode 2.5 draws
// its segmented controls, splitters and status view with. The pictures are
// Aqua's, in resource files Perry does not have, so there are none to give:
// they go without.

/// id _NSReadThemeImageFromRsrc(int resourceID, int index).
@c(__NSReadThemeImageFromRsrc)
public func NSReadThemeImageFromRsrc(_ resource: Int32, _ index: Int32) -> UnsafeMutableRawPointer? {
    nil
}

/// id _NSGetThemePartImages(int part, int state, int flags).
@c(__NSGetThemePartImages)
public func NSGetThemePartImages(_ part: Int32, _ state: Int32, _ flags: Int32) -> UnsafeMutableRawPointer? {
    nil
}
