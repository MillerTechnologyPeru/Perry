import Testing
import Foundation
@testable import AppKitPrivate

@Test func hueConversions() {
    #expect(rgb(hue: 0.0, saturation: 1, brightness: 1) == [1, 0, 0])
    #expect(rgb(hue: 0.5, saturation: 0, brightness: 0.3) == [0.3, 0.3, 0.3])
    let red = hsb(red: 1.0, green: 0, blue: 0)
    #expect(red.0 == 1)
    #expect(red.1 == 1)
    #expect(red.2 == 1)
}

@Test func extendedColorConversions() {
    #expect(rgb(hue: 1.0, saturation: 1, brightness: 1) == [1, 0, 0])
    #expect(rgb(hue: 1.2, saturation: 0, brightness: 0.4) == [0, 0, 0])
    let components = rgb(hue: 0.2, saturation: -1, brightness: 1)
    #expect(abs(components[0] - 1.2) < 1e-10)
    #expect(components[1] == 1 && components[2] == 2)
    #expect(rgb(hue: -0.1, saturation: 1, brightness: 1)[1] < 0)
    #expect(rgb(hue: Double.nan, saturation: 1, brightness: 1)[1].isNaN)
}

@Test func standardColorSpaceDescriptors() {
    #expect(StandardColorSpace.sRGB.model == 1)
    #expect(StandardColorSpace.sRGB.components == 3)
    #expect(StandardColorSpace.extendedSRGB.name == StandardColorSpace.sRGB.name)
    #expect(StandardColorSpace.genericCMYK.components == 4)
    #expect(StandardColorSpace.deviceGray.components == 1)
    #expect(StandardColorSpace.allCases.count == 12)
}

@Test func appearanceMatching() {
    let dark = AppearanceDescriptor(requestedName: AppearanceDescriptor.darkAqua)
    let vibrant = AppearanceDescriptor(requestedName: AppearanceDescriptor.vibrantDark)
    #expect(dark.bestMatch(in: [AppearanceDescriptor.aqua]) == nil)
    #expect(vibrant.allowsVibrancy)
    #expect(vibrant.bestMatch(in: [AppearanceDescriptor.aqua, AppearanceDescriptor.darkAqua]) == AppearanceDescriptor.darkAqua)
    #expect(vibrant.bestMatch(in: [AppearanceDescriptor.darkAqua, AppearanceDescriptor.vibrantDark]) == AppearanceDescriptor.vibrantDark)
    let highContrast = "NSAppearanceNameAccessibilityVibrantDark"
    #expect(AppearanceDescriptor(requestedName: highContrast).name == AppearanceDescriptor.vibrantDark)
    #expect(AppearanceDescriptor(name: highContrast).bestMatch(in: [AppearanceDescriptor.vibrantDark]) == nil)
    #expect(AppearanceDescriptor(requestedName: "NSAppearanceNameLightContent").name == AppearanceDescriptor.aqua)
}

@Test func systemColorAppearancePalette() throws {
    let light = try #require(SystemColorPalette.color(named: "labelColor", appearanceName: AppearanceDescriptor.aqua))
    let dark = try #require(SystemColorPalette.color(named: "labelColor", appearanceName: AppearanceDescriptor.darkAqua))
    let vibrant = try #require(SystemColorPalette.color(named: "labelColor", appearanceName: AppearanceDescriptor.vibrantDark))
    #expect(light.red == 0 && light.alpha == 216.0 / 255)
    #expect(dark.red == 1 && dark.alpha == light.alpha)
    #expect(vibrant.red == 1 && vibrant.alpha == 229.0 / 255)
    #expect(SystemColorPalette.color(named: "systemBlueColor", appearanceName: AppearanceDescriptor.aqua)?.green == 136.0 / 255)
    #expect(SystemColorPalette.color(named: "systemBlueColor", appearanceName: AppearanceDescriptor.darkAqua)?.green == 145.0 / 255)
    #expect(SystemColorPalette.color(named: "labelColor", appearanceName: "NSAppearanceNameAccessibilityDarkAqua") == dark)
    #expect(!SystemColorPalette.contains("missingColor"))
    #expect(SystemColorPalette.color(named: "missingColor", appearanceName: AppearanceDescriptor.aqua) == nil)
}

@Test func colorEffects() {
    let exposed = ColorEffects.exposedComponent(0.8, multiplier: 4)
    #expect(abs(exposed - 1.468437) < 0.000001)
    #expect(abs(ColorEffects.exposedComponent(exposed, multiplier: 0.25) - 0.8) < 0.000001)
    #expect(ColorEffects.exposedComponent(-0.8, multiplier: 4) == -exposed)
    #expect(ColorEffects.linearExposure(2) == 4)
    #expect(ColorEffects.blend([0.0, 1.0], [1.0, 0.0], fraction: 0.25) == [0.25, 0.75])
    let color = [0.2, 0.4, 0.8, 0.6]
    #expect(ColorEffects.systemEffect(3, color: color, appearanceName: AppearanceDescriptor.aqua) == [0.2, 0.4, 0.8, 0.21])
    #expect(ColorEffects.systemEffect(3, color: color, appearanceName: AppearanceDescriptor.darkAqua) == [0.2, 0.4, 0.8, 0.3])
    #expect(ColorEffects.tintName(6) == "graphiteControlTintColor")
}

private func units(_ s: String) -> [UInt16] { Array(s.utf16) }

@Test func fontTraitsFromNames() {
    #expect(FontTraits.symbolic(fromName: "Helvetica-BoldOblique") == FontTraits.bold | FontTraits.italic)
    #expect(FontTraits.symbolic(fromName: "Menlo-Regular") == FontTraits.monoSpace)
    #expect(FontTraits.symbolic(fromName: "Times-Roman") == 0)
    #expect(FontTraits.faceName(for: FontTraits.bold | FontTraits.italic) == "Bold Italic")
    #expect(FontTraits.faceName(for: 0) == "Regular")
}

@Test func characterAndWordMovement() {
    let text = units("one  two, three")
    #expect(TextNavigation.nextWordEnd(in: text, from: 0) == 3)
    #expect(TextNavigation.nextWordEnd(in: text, from: 3) == 8)
    #expect(TextNavigation.previousWordStart(in: text, from: 15) == 10)
    #expect(TextNavigation.previousWordStart(in: text, from: 5) == 0)
    let w = TextNavigation.wordRange(in: text, at: 5)
    #expect(w.location == 5 && w.length == 3)
    let s = TextNavigation.wordRange(in: text, at: 3)
    #expect(s.location == 3 && s.length == 2)
    let pair = units("a\u{1F600}b")
    #expect(TextNavigation.nextCharacter(in: pair, from: 1) == 3)
    #expect(TextNavigation.previousCharacter(in: pair, from: 3) == 1)
    let crlf = units("a\r\nb")
    #expect(TextNavigation.nextCharacter(in: crlf, from: 1) == 3)
    #expect(TextNavigation.previousCharacter(in: crlf, from: 3) == 1)
    let accent = units("e\u{301}x")
    #expect(TextNavigation.nextCharacter(in: accent, from: 0) == 2)
    #expect(TextNavigation.previousCharacter(in: accent, from: 2) == 0)
}

@Test func paragraphsAndEdits() {
    let text = units("ab\ncde\n\nf")
    let p = TextNavigation.paragraphRange(in: text, at: 4)
    #expect(p.full.location == 3 && p.full.length == 4 && p.content.length == 3)
    let empty = TextNavigation.paragraphRange(in: text, at: 7)
    #expect(empty.full.location == 7 && empty.full.length == 1 && empty.content.length == 0)
    #expect(TextNavigation.position(5, afterReplacing: (1, 2), withLength: 5) == 8)
    #expect(TextNavigation.position(2, afterReplacing: (1, 2), withLength: 5) == 1)
    #expect(TextNavigation.position(0, afterReplacing: (1, 2), withLength: 5) == 0)
}

@Test func lineHeights() {
    #expect(LineMetrics.lineHeight(ascent: 12.568359375, descent: 2.7421875, size: 13) == 16)
    #expect(LineMetrics.lineHeight(ascent: 9.240234375, descent: 2.759765625, size: 12) == 14)
    #expect(LineMetrics.lineHeight(ascent: 10.21044921875, descent: 2.59423828125, size: 11) == 13)
    #expect(LineMetrics.lineHeight(ascent: 23.203125, descent: 5.0625, size: 24) == 28)
    #expect(LineMetrics.lineHeight(ascent: 12, descent: 4, size: 16) == 19)
    #expect(LineMetrics.baselineOffset(lineHeight: 14, descent: 2.76) == 11)
    #expect(LineMetrics.baselineOffset(lineHeight: 28, descent: 5.06) == 23)
}

@Test func lineFragments() {
    let whole = LineFragmentGeometry.fragment(proposed: CGRect(x: 0, y: 0, width: 100, height: 10), container: CGSize(width: 50, height: 60), exclusions: [])
    #expect(whole.fragment == CGRect(x: 0, y: 0, width: 50, height: 10) && whole.remaining == .zero)
    let below = LineFragmentGeometry.fragment(proposed: CGRect(x: 0, y: 55, width: 100, height: 10), container: CGSize(width: 50, height: 60), exclusions: [])
    #expect(below.fragment == .zero)
    let split = LineFragmentGeometry.fragment(proposed: CGRect(x: 0, y: 0, width: 50, height: 10), container: CGSize(width: 50, height: 60),
                                              exclusions: [CGRect(x: 20, y: 0, width: 10, height: 100)])
    #expect(split.fragment == CGRect(x: 0, y: 0, width: 20, height: 10) && split.remaining == CGRect(x: 30, y: 0, width: 20, height: 10))
    let reversed = LineFragmentGeometry.fragment(proposed: CGRect(x: 0, y: 0, width: 50, height: 10), container: CGSize(width: 50, height: 60),
                                                 exclusions: [CGRect(x: 20, y: 0, width: 10, height: 100)], rightToLeft: true)
    #expect(reversed.fragment == CGRect(x: 30, y: 0, width: 20, height: 10) && reversed.remaining == CGRect(x: 0, y: 0, width: 20, height: 10))
    let clear = LineFragmentGeometry.fragment(proposed: CGRect(x: 0, y: 20, width: 50, height: 10), container: CGSize(width: 50, height: 60),
                                              exclusions: [CGRect(x: 20, y: 0, width: 10, height: 10)])
    #expect(clear.fragment == CGRect(x: 0, y: 20, width: 50, height: 10))
}

@Test func selectionMovement() {
    let text = units("one two\nthree")
    var s = TextSelection(location: 4, length: 0)
    #expect(s.movingEnd == 4)
    #expect(s.collapsedMove(left: false, in: text) == 5)
    #expect(s.word(forward: true, in: text) == 7)
    s.move(to: 7, extending: true, textLength: text.count)
    #expect(s.location == 4 && s.length == 3 && s.anchor == 4 && s.movingEnd == 7)
    #expect(s.collapsedMove(left: true, in: text) == 4 && s.collapsedMove(left: false, in: text) == 7)
    s.move(to: 1, extending: true, textLength: text.count)
    #expect(s.location == 1 && s.length == 3 && s.movingEnd == 1)
    s.move(to: 99, extending: false, textLength: text.count)
    #expect(s.location == text.count && s.length == 0)
    #expect(s.deletionRange(to: 3) == (3, text.count - 3))
    var t = TextSelection(location: 2, length: 4)
    t.clamp(toLength: 3)
    #expect(t.location == 2 && t.length == 1)
    t.select(location: 1, length: 100, textLength: 3)
    #expect(t.length == 2 && t.anchor == 1)
}
