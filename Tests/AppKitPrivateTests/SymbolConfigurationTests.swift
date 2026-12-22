#if canImport(CoreGraphics)
import Testing
@testable import AppKitPrivate

// What a symbol configuration sets, and laying one over another. The
// framework tests pin the same cases against the system's AppKit.

@Test func symbolConfigurationEquality() {
    var sized = SymbolConfigurationValues<String>()
    sized.pointSize = 12
    (sized.weight, sized.weightIsSet) = (0.4, true)
    var same = SymbolConfigurationValues<String>()
    same.pointSize = 12
    (same.weight, same.weightIsSet) = (0.4, true)
    #expect(sized == same && sized.hashValue == same.hashValue)
    var regular = SymbolConfigurationValues<String>()
    regular.weightIsSet = true
    #expect(regular != SymbolConfigurationValues<String>())
    var palette = SymbolConfigurationValues<String>()
    palette.colors = ["red", "blue"]
    var reversed = palette
    reversed.colors = ["blue", "red"]
    #expect(palette != reversed)
}

@Test func symbolConfigurationApplying() {
    var base = SymbolConfigurationValues<String>()
    base.pointSize = 12
    (base.weight, base.weightIsSet) = (0.4, true)
    base.renderingMode = .monochrome
    var over = SymbolConfigurationValues<String>()
    over.scale = 1
    over.renderingMode = .hierarchical
    over.colors = ["red"]
    let merged = base.applying(over)
    #expect(merged.pointSize == 12 && merged.weightIsSet && merged.weight == 0.4)
    #expect(merged.scale == 1 && merged.renderingMode == .hierarchical && merged.colors == ["red"])
    #expect(base.applying(SymbolConfigurationValues<String>()) == base)
    #expect(SymbolConfigurationValues<String>().applying(base) == base)
}

@Test func symbolConfigurationSizesReplaceEachOther() {
    var sized = SymbolConfigurationValues<String>()
    (sized.pointSize, sized.weight, sized.weightIsSet, sized.scale) = (20, 0.2, true, 3)
    var styled = SymbolConfigurationValues<String>()
    styled.textStyle = "body"
    let restyled = sized.applying(styled)
    #expect(restyled.textStyle == "body" && restyled.pointSize == 0 && !restyled.weightIsSet && restyled.scale == 3)
    let resized = styled.applying(sized)
    #expect(resized.textStyle == nil && resized.pointSize == 20 && resized.weightIsSet)
}

@Test func symbolConfigurationMulticolorAdds() {
    var hierarchical = SymbolConfigurationValues<String>()
    (hierarchical.renderingMode, hierarchical.colors) = (.hierarchical, ["red"])
    var multicolor = SymbolConfigurationValues<String>()
    multicolor.prefersMulticolor = true
    #expect(hierarchical.applying(multicolor) == multicolor.applying(hierarchical))
    #expect(multicolor.applying(hierarchical) != hierarchical)
    var preferring = SymbolConfigurationValues<String>()
    preferring.renderingMode = .hierarchical
    #expect(hierarchical.applying(preferring) == hierarchical)
}
#endif
