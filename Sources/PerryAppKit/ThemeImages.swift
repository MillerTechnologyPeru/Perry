import CPerryGeometry
import PerryObjCInterop

// AppKit's private theme readers. Draw known resources with the same
// primitives as the corresponding controls.

/// id _NSReadThemeImageFromRsrc(int resourceID, int index).
@c(__NSReadThemeImageFromRsrc)
public func NSReadThemeImageFromRsrc(_ resource: Int32, _ index: Int32) -> UnsafeMutableRawPointer? {
    // Twelve frames of the small indeterminate progress indicator.
    guard resource == 390, (0..<12).contains(index) else { return nil }
    let image = NSImage(size: CGSize(width: 16, height: 16))
    image.drawing = { rect in
        guard let context = NSGraphicsContext.currentCG else { return }
        NSProgressIndicator.drawSpinner(in: rect, phase: Int(index), context: context)
    }
    return image.objCReturnValue()
}

/// id _NSGetThemePartImages(int part, int state, int flags).
@c(__NSGetThemePartImages)
public func NSGetThemePartImages(_ part: Int32, _ state: Int32, _ flags: Int32) -> UnsafeMutableRawPointer? {
    nil
}
