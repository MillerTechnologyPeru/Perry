import AppKit
import Foundation
import CoreGraphics

private func near(_ a: CGFloat, _ b: CGFloat, _ tolerance: CGFloat = 0.0001) -> Bool { abs(a - b) < tolerance }

private func bytes(_ color: NSColor) -> [Int] {
    guard var c = color.usingType(.componentBased) else { return [] }
    if c.colorSpace.colorSpaceModel != .rgb, let rgb = c.usingColorSpace(.sRGB) { c = rgb }
    return [c.redComponent, c.greenComponent, c.blueComponent, c.alphaComponent].map { Int(($0 * 255).rounded()) }
}

func runColorTests() {
    let standard = NSColorSpace.sRGB
    check(standard.numberOfColorComponents == 3 && standard.colorSpaceModel == .rgb, "standard color-space model and components")
    check(standard.cgColorSpace != nil && standard.iccProfileData != nil, "standard profile")
    check(NSColorSpace.sRGB === standard && NSColorSpace.deviceGray.numberOfColorComponents == 1, "shared spaces")
    check(NSColorSpace.genericCMYK.numberOfColorComponents == 4, "CMYK components")
    check(NSColorSpace.availableColorSpaces(with: .gray).allSatisfy { $0.colorSpaceModel == .gray }, "filter color spaces by model")
    if let data = standard.iccProfileData {
        let decoded = NSColorSpace(iccProfileData: data)
        check(decoded?.colorSpaceModel == .rgb, "ICC profile can construct RGB space")
    }
    let p3 = [CGFloat(0.2), 0.3, 0.4, 0.5].withUnsafeBufferPointer {
        NSColor(colorSpace: .displayP3, components: $0.baseAddress!, count: $0.count)
    }
    check(p3.colorSpace === NSColorSpace.displayP3 && near(p3.alphaComponent, 0.5), "an explicit color preserves its original space")
    check(p3.cgColor.colorSpace == NSColorSpace.displayP3.cgColorSpace, "the CGColor uses the original color space")
    let converted = p3.usingColorSpace(.sRGB)
    check(converted?.colorSpace === NSColorSpace.sRGB && near(converted?.alphaComponent ?? 0, 0.5), "color conversion preserves alpha and destination space")
    check(p3.usingColorSpace(.displayP3) === p3, "conversion to the same space preserves identity")
    let bridged = NSColor(cgColor: p3.cgColor)
    check(bridged?.colorSpace.cgColorSpace == p3.colorSpace.cgColorSpace, "CGColor bridges back with its space")
    check(NSColor(red: 2, green: -1, blue: 0, alpha: 1).colorSpace === NSColorSpace.extendedSRGB, "RGB outside unit range uses extended sRGB")
    check(NSColor(white: 2, alpha: 1).colorSpace === NSColorSpace.extendedGenericGamma22Gray, "white outside unit range uses extended gray")
    let outside = NSColor(hue: 1.2, saturation: 0, brightness: 0.4, alpha: 1)
    check(outside.redComponent == 0 && outside.greenComponent == 0 && outside.blueComponent == 0, "invalid hue gives black")
    let extended = NSColor(hue: 0.2, saturation: -1, brightness: 1, alpha: 1)
    check(near(extended.redComponent, 1.2) && near(extended.greenComponent, 1) && near(extended.blueComponent, 2), "extended saturation")

    // Spaces and kinds.
    let rgb = NSColor(red: 0.1, green: 0.2, blue: 0.3, alpha: 0.4)
    check(rgb.type == .componentBased && rgb.colorSpaceName.rawValue == "NSCustomColorSpace" && rgb.numberOfComponents == 4, "red:green:blue:alpha: is sRGB with four components")
    check(near(rgb.redComponent, 0.1) && near(rgb.greenComponent, 0.2) && near(rgb.blueComponent, 0.3) && near(rgb.alphaComponent, 0.4), "its components are kept")
    check(NSColor(red: 2, green: -1, blue: 0, alpha: 1).redComponent == 2 && NSColor(red: 2, green: -1, blue: 0, alpha: 1).greenComponent == -1, "components are not clamped")
    check(NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1).isEqual(NSColor(red: 1, green: 0, blue: 0, alpha: 1)), "srgbRed and red are the same space")
    check(NSColor(calibratedRed: 0.1, green: 0.2, blue: 0.3, alpha: 0.4).colorSpaceName.rawValue == "NSCalibratedRGBColorSpace", "calibrated RGB has its own name")
    check(NSColor(deviceRed: 0.1, green: 0.2, blue: 0.3, alpha: 0.4).colorSpaceName.rawValue == "NSDeviceRGBColorSpace", "device RGB has its own name")
    check(NSColor(displayP3Red: 0.1, green: 0.2, blue: 0.3, alpha: 0.4).colorSpaceName.rawValue == "NSCustomColorSpace", "Display P3 is a custom space")
    let gray = NSColor(white: 0.25, alpha: 0.5)
    check(gray.numberOfComponents == 2 && gray.colorSpaceName.rawValue == "NSCustomColorSpace" && near(gray.whiteComponent, 0.25) && near(gray.alphaComponent, 0.5), "white:alpha: is a generic gray")
    check(NSColor(genericGamma22White: 0.25, alpha: 0.5).isEqual(gray), "genericGamma22White is the same as white")
    check(NSColor(calibratedWhite: 0.5, alpha: 1).colorSpaceName.rawValue == "NSCalibratedWhiteColorSpace" && NSColor(deviceWhite: 0.5, alpha: 1).colorSpaceName.rawValue == "NSDeviceWhiteColorSpace", "calibrated and device gray")
    let cmyk = NSColor(deviceCyan: 0.1, magenta: 0.2, yellow: 0.3, black: 0.4, alpha: 0.5)
    check(cmyk.numberOfComponents == 5 && cmyk.colorSpaceName.rawValue == "NSDeviceCMYKColorSpace" && near(cmyk.cyanComponent, 0.1) && near(cmyk.blackComponent, 0.4) && near(cmyk.alphaComponent, 0.5), "device CMYK has five components")
    var components = [CGFloat](repeating: 0, count: 5)
    cmyk.getComponents(&components)
    check(components == [0.1, 0.2, 0.3, 0.4, 0.5], "getComponents copies them out, alpha last")
    var w: CGFloat = 0, a: CGFloat = 0
    gray.getWhite(&w, alpha: &a)
    check(w == 0.25 && a == 0.5, "getWhite reads the gray")

    // Standard colors.
    check(NSColor.black.whiteComponent == 0 && NSColor.white.whiteComponent == 1 && NSColor.gray.whiteComponent == 0.5, "black, white and gray")
    check(near(NSColor.lightGray.whiteComponent, 2.0 / 3.0) && near(NSColor.darkGray.whiteComponent, 1.0 / 3.0), "light and dark gray")
    check(NSColor.clear.alphaComponent == 0 && NSColor.black.alphaComponent == 1, "clear has no alpha")
    func rgbOf(_ c: NSColor) -> [CGFloat] { [c.redComponent, c.greenComponent, c.blueComponent, c.alphaComponent] }
    check(rgbOf(.red) == [1, 0, 0, 1] && rgbOf(.green) == [0, 1, 0, 1] && rgbOf(.blue) == [0, 0, 1, 1], "red, green and blue")
    check(rgbOf(.cyan) == [0, 1, 1, 1] && rgbOf(.yellow) == [1, 1, 0, 1] && rgbOf(.magenta) == [1, 0, 1, 1], "cyan, yellow and magenta")
    check(rgbOf(.orange) == [1, 0.5, 0, 1] && rgbOf(.purple) == [0.5, 0, 0.5, 1] && rgbOf(.brown) == [0.6, 0.4, 0.2, 1], "orange, purple and brown")
    check([NSColor.black, .white, .gray, .lightGray, .darkGray, .red, .clear].allSatisfy { $0.type == .componentBased }, "the standard colors have components")
    check(NSColor.red === NSColor.red && NSColor.systemBlue === NSColor.systemBlue, "standard and system colors are shared")
    check(NSColor.red == NSColor(red: 1, green: 0, blue: 0, alpha: 1), "red equals an sRGB 1, 0, 0")
    check(NSColor.black.hash == NSColor(genericGamma22White: 0, alpha: 1).hash && NSColor.black == NSColor(genericGamma22White: 0, alpha: 1), "equal colors hash alike")

    // Equality.
    // QUIRK: calibrated and device RGB colors with the same numbers are not equal; a catalog color is not equal to a component color of the same value (observed with isEqual: on 27.0.1).
    check(NSColor(calibratedRed: 1, green: 0, blue: 0, alpha: 1) != NSColor(deviceRed: 1, green: 0, blue: 0, alpha: 1), "calibrated and device colors differ")
    check(NSColor.systemBlue != NSColor.systemBlue.usingType(.componentBased)!, "a catalog color is not a component color")
    check(NSColor.red.copy() as AnyObject === NSColor.red && (NSColor.systemRed.copy() as AnyObject) === NSColor.systemRed, "copying a color gives the color")
    check(NSColor.red != NSColor.green && NSColor.red != NSColor.red.withAlphaComponent(0.5), "different colors differ")

    // HSB.
    let hsb = NSColor(hue: 0.25, saturation: 0.5, brightness: 0.5, alpha: 1)
    check(near(hsb.redComponent, 0.375) && near(hsb.greenComponent, 0.5) && near(hsb.blueComponent, 0.25), "hue, saturation and brightness make RGB")
    let calibratedHSB = NSColor(calibratedHue: 0.25, saturation: 0.5, brightness: 0.5, alpha: 1)
    check(calibratedHSB.colorSpaceName.rawValue == "NSCalibratedRGBColorSpace" && near(calibratedHSB.redComponent, 0.375), "calibrated hue")
    check(NSColor(deviceHue: 0.25, saturation: 0.5, brightness: 0.5, alpha: 1).colorSpaceName.rawValue == "NSDeviceRGBColorSpace", "device hue")
    // QUIRK: a pure red has hue 1, not 0 (observed with hueComponent on 27.0.1).
    check(NSColor.red.hueComponent == 1, "pure red has hue 1")
    check(near(NSColor(red: 1, green: 0.5, blue: 0, alpha: 1).hueComponent, 1.0 / 12.0), "orange has hue 1/12")
    check(near(NSColor(red: 1, green: 0, blue: 0.5, alpha: 1).hueComponent, 11.0 / 12.0), "a pink has hue 11/12")
    check(near(NSColor.blue.hueComponent, 2.0 / 3.0) && near(NSColor.yellow.hueComponent, 1.0 / 6.0), "blue and yellow hues")
    let grayHSB = NSColor(red: 0.5, green: 0.5, blue: 0.5, alpha: 1)
    check(grayHSB.hueComponent == 0 && grayHSB.saturationComponent == 0 && grayHSB.brightnessComponent == 0.5, "a gray has no hue or saturation")
    let blackHSB = NSColor(red: 0, green: 0, blue: 0, alpha: 1)
    check(blackHSB.hueComponent == 0 && blackHSB.saturationComponent == 0 && blackHSB.brightnessComponent == 0, "black has none either")
    var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, alpha: CGFloat = 0
    NSColor(red: 0.2, green: 0.4, blue: 0.6, alpha: 0.8).getHue(&h, saturation: &s, brightness: &b, alpha: &alpha)
    check(near(h, 0.58333) && near(s, 0.66667) && near(b, 0.6) && near(alpha, 0.8), "getHue reads hue, saturation, brightness and alpha")
    var r: CGFloat = 0, g: CGFloat = 0, bl: CGFloat = 0
    rgb.getRed(&r, green: &g, blue: &bl, alpha: &alpha)
    check(r == 0.1 && g == 0.2 && bl == 0.3 && alpha == 0.4, "getRed reads the components")

    // Catalog colors.
    let blue = NSColor.systemBlue
    check(blue.type == .catalog && blue.catalogNameComponent == "System" && blue.colorNameComponent == "systemBlueColor" && blue.colorSpaceName.rawValue == "NSNamedColorSpace", "a system color is a catalog color")
    check(NSColor.systemBlue.usingType(.componentBased) != nil && NSColor.red.usingType(.pattern) == nil && NSColor.red.usingType(.catalog) == nil, "conversion between kinds")
    let resolved = NSColor.systemBlue.usingType(.componentBased)!
    check(resolved.type == .componentBased && near(resolved.greenComponent, 136.0 / 255.0), "a catalog color resolves to sRGB")
    check(NSColor.black.usingType(.componentBased)!.numberOfComponents == 2, "a gray stays a gray")
    check(NSColor.systemBlue.withAlphaComponent(0.5).type == .componentBased && near(NSColor.systemBlue.withAlphaComponent(0.5).alphaComponent, 0.5), "a catalog color with alpha is component based")
    check(NSColor(catalogName: "System", colorName: "systemBlueColor") == NSColor.systemBlue && NSColor(catalogName: "System", colorName: "nope") == nil && NSColor(catalogName: "Other", colorName: "systemBlueColor") == nil, "a color by catalog name")

    // The light-appearance values, as sRGB bytes. Measured on 27.0.1 with the default accent.
    let expected: [(NSColor, [Int])] = [
        (.windowBackgroundColor, [255, 255, 255, 255]), (.underPageBackgroundColor, [246, 246, 246, 255]),
        (.controlBackgroundColor, [255, 255, 255, 255]), (.controlColor, [255, 255, 255, 255]),
        (.controlTextColor, [0, 0, 0, 216]), (.disabledControlTextColor, [0, 0, 0, 63]),
        (.labelColor, [0, 0, 0, 216]), (.secondaryLabelColor, [0, 0, 0, 127]), (.tertiaryLabelColor, [0, 0, 0, 66]),
        (.quaternaryLabelColor, [0, 0, 0, 25]), (.quinaryLabelColor, [0, 0, 0, 12]),
        (.textColor, [0, 0, 0, 255]), (.textBackgroundColor, [255, 255, 255, 255]), (.placeholderTextColor, [0, 0, 0, 127]),
        (.selectedTextColor, [0, 0, 0, 255]), (.selectedTextBackgroundColor, [179, 215, 255, 255]),
        (.selectedControlColor, [179, 215, 255, 255]), (.selectedControlTextColor, [0, 0, 0, 216]),
        (.selectedContentBackgroundColor, [0, 100, 225, 255]), (.unemphasizedSelectedContentBackgroundColor, [220, 220, 220, 255]),
        (.unemphasizedSelectedTextColor, [0, 0, 0, 255]), (.unemphasizedSelectedTextBackgroundColor, [220, 220, 220, 255]),
        (.alternateSelectedControlTextColor, [255, 255, 255, 255]), (.selectedMenuItemTextColor, [255, 255, 255, 255]),
        (.headerColor, [170, 170, 170, 255]), (.headerTextColor, [0, 0, 0, 216]), (.gridColor, [230, 230, 230, 255]),
        (.separatorColor, [0, 0, 0, 25]), (.linkColor, [0, 104, 218, 255]), (.shadowColor, [0, 0, 0, 255]), (.highlightColor, [255, 255, 255, 255]),
        (.keyboardFocusIndicatorColor, [0, 103, 244, 127]), (.windowFrameColor, [170, 170, 170, 255]), (.windowFrameTextColor, [0, 0, 0, 216]),
        (.scrollBarColor, [170, 170, 170, 255]), (.knobColor, [153, 153, 187, 255]), (.selectedKnobColor, [102, 102, 153, 255]),
        (.controlShadowColor, [0, 0, 0, 68]), (.controlDarkShadowColor, [0, 0, 0, 255]),
        (.controlHighlightColor, [255, 255, 255, 255]), (.controlLightHighlightColor, [255, 255, 255, 255]),
        (.findHighlightColor, [255, 255, 0, 255]), (.controlAccentColor, [0, 122, 255, 255]), (.textInsertionPointColor, [0, 122, 255, 255]),
        (.secondarySelectedControlColor, [220, 220, 220, 255]), (.alternateSelectedControlColor, [0, 100, 225, 255]), (.selectedMenuItemColor, [66, 119, 244, 255]),
        (.systemBlue, [0, 136, 255, 255]), (.systemBrown, [172, 127, 94, 255]), (.systemGray, [142, 142, 147, 255]),
        (.systemGreen, [52, 199, 89, 255]), (.systemIndigo, [97, 85, 245, 255]), (.systemOrange, [255, 141, 40, 255]),
        (.systemPink, [255, 45, 85, 255]), (.systemPurple, [203, 48, 224, 255]), (.systemRed, [255, 56, 60, 255]),
        (.systemTeal, [0, 195, 208, 255]), (.systemYellow, [255, 204, 0, 255]), (.systemMint, [0, 200, 179, 255]), (.systemCyan, [0, 192, 232, 255]),
        (.systemFill, [0, 0, 0, 25]), (.secondarySystemFill, [0, 0, 0, 20]), (.tertiarySystemFill, [0, 0, 0, 12]),
        (.quaternarySystemFill, [0, 0, 0, 7]), (.quinarySystemFill, [0, 0, 0, 2]),
    ]
    for (color, want) in expected {
        check(color.type == .catalog && bytes(color) == want, "\(color.colorNameComponent ?? "?") is \(want), not \(bytes(color))")
    }
    check(expected.count == 65, "every system color is covered")
    let rows = NSColor.alternatingContentBackgroundColors
    check(rows.count == 2 && rows[0] == NSColor.controlBackgroundColor && rows[1].colorNameComponent == "alternatingContentBackgroundColor" && bytes(rows[1]) == [244, 245, 245, 255], "alternating row colors")
    check(NSColor.controlAlternatingRowBackgroundColors.count == 2 && bytes(NSColor.controlAlternatingRowBackgroundColors[1]) == [244, 245, 245, 255], "the older name gives the same")

    // Descriptions.
    check(NSColor.systemBlue.description == "Catalog color: System systemBlueColor", "catalog description")
    check(NSColor(calibratedRed: 0.1, green: 0.2, blue: 0.3, alpha: 0.4).description == "NSCalibratedRGBColorSpace 0.1 0.2 0.3 0.4", "calibrated description")
    check(NSColor(deviceWhite: 0.25, alpha: 0.5).description == "NSDeviceWhiteColorSpace 0.25 0.5", "device white description")
    check(cmyk.description == "NSDeviceCMYKColorSpace 0.1 0.2 0.3 0.4 0.5", "CMYK description")
    check(NSColor(displayP3Red: 0.1, green: 0.2, blue: 0.3, alpha: 0.4).description == "Display P3 colorspace hdrm(1) 0.1 0.2 0.3 0.4", "P3 description")
    check(NSColor.white.description == "Generic Gray Gamma 2.2 Profile colorspace 1 1", "gray description")
    check(NSColor(red: 0.1234567, green: 0.2, blue: 0.3, alpha: 0.4).description == "sRGB IEC61966-2.1 colorspace hdrm(1) 0.123457 0.2 0.3 0.4", "numbers have six significant digits")

    runGraphicsContextTests()
}

/// A graphics context over a small bitmap.
private func bitmapContext(flipped: Bool) -> NSGraphicsContext {
    let bitmap = CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                           bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    return NSGraphicsContext(cgContext: bitmap, flipped: flipped)
}

private func runGraphicsContextTests() {
    check(NSGraphicsContext.current == nil && !NSGraphicsContext.currentContextDrawingToScreen(), "there is no current context to begin with")
    let first = bitmapContext(flipped: false)
    let second = bitmapContext(flipped: true)
    check(!first.isFlipped && second.isFlipped && !first.isDrawingToScreen, "a context knows its orientation")
    check(first.shouldAntialias && first.imageInterpolation == .default && first.compositingOperation == .sourceOver && first.patternPhase == NSPoint(), "default settings")
    check(NSGraphicsContext.compositingOperationValuesCheck(), "compositing operation values")
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 10, height: 10), styleMask: [], backing: .buffered, defer: true)
    let forWindow = NSGraphicsContext(window: window)
    check(forWindow.isDrawingToScreen && NSGraphicsContext(window: window) !== forWindow, "a window context draws to the screen and is not cached")

    NSGraphicsContext.current = first
    check(NSGraphicsContext.current === first, "the current context is settable")
    first.imageInterpolation = .high
    first.shouldAntialias = false
    first.compositingOperation = .multiply
    first.patternPhase = NSPoint(x: 3, y: 4)
    NSGraphicsContext.saveGraphicsState()
    first.imageInterpolation = .none
    first.shouldAntialias = true
    first.compositingOperation = .copy
    first.patternPhase = NSPoint(x: 9, y: 9)
    NSGraphicsContext.current = second
    NSGraphicsContext.restoreGraphicsState()
    check(NSGraphicsContext.current === first && first.imageInterpolation == .high && !first.shouldAntialias && first.compositingOperation == .multiply && first.patternPhase == NSPoint(x: 3, y: 4), "restoring brings back the context and its settings")
    check(second.imageInterpolation == .default, "a context set in between is untouched")


    first.flushGraphics()
}

extension NSGraphicsContext {
    static func compositingOperationValuesCheck() -> Bool {
        NSCompositingOperation.clear.rawValue == 0 && NSCompositingOperation.sourceOver.rawValue == 2 && NSCompositingOperation.xor.rawValue == 10 && NSCompositingOperation.plusLighter.rawValue == 13 && NSCompositingOperation.luminosity.rawValue == 28
            && NSImageInterpolation.default.rawValue == 0 && NSImageInterpolation.none.rawValue == 1 && NSImageInterpolation.low.rawValue == 2 && NSImageInterpolation.high.rawValue == 3 && NSImageInterpolation.medium.rawValue == 4
    }
}
