// AppKit's private reader of the theme's pictures, which Xcode 2.5 sets on
// its segmented controls. The pictures are Aqua's, in a resource file Perry
// does not have, so there is none to give: the control goes without.

/// id _NSReadThemeImageFromRsrc(int resourceID, int index).
@c(__NSReadThemeImageFromRsrc)
public func NSReadThemeImageFromRsrc(_ resource: Int32, _ index: Int32) -> UnsafeMutableRawPointer? {
    nil
}
