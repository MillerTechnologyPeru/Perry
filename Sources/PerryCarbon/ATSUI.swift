#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif
import CPerryCarbon
import GraphiteText
import Synchronization

// ATSUI's objects: styles, text layouts and font fallbacks. What they are set
// to, and what they answer, is Graphite's (ATSUStyle, ATSUTextLayout), which
// follows Mac OS X 10.5.8. Here those are given C's shapes: an ATSUStyle and
// an ATSUTextLayout are the structures of PerryCarbon.h, which fonts.c lays
// out and draws from, and which are written again whenever what they are set
// to changes.

private struct Objects {
    var styles: [UInt: GraphiteText.ATSUStyle] = [:]
    var layouts: [UInt: GraphiteText.ATSUTextLayout<UInt>] = [:]
    var fallbacks: [UInt: ATSUFontFallbacks] = [:]
    /// ATSUSetFontFallbacks: every layout's, unless it has its own.
    var global = ATSUFontFallbacks()
}

private let objects = Mutex(Objects())
private let format = ATSUValueFormat.native
private let parameterError: Int32 = -50
private let clearAll: UInt = 0xFFFF_FFFF
private let fallbacksMark: UInt32 = 0x4154_5346      // 'ATSF'

private func key(_ pointer: UnsafeRawPointer?) -> UInt { UInt(bitPattern: pointer) }
private func key(_ pointer: UnsafeMutableRawPointer?) -> UInt { UInt(bitPattern: pointer) }

private func isFont(_ font: UInt32) -> Bool {
    var name = [CChar](repeating: 0, count: 256)
    return font != 0 && carbon_font_family(font, &name, name.count)
}

/// The font a style has until one is set: the system font's, Lucida
/// Grande, or whichever font stands in for it.
private func defaultFont() -> UInt32 {
    var font: UInt32 = 0
    for family in ["Lucida Grande".withCString { carbon_family_number($0) }, 0, 1] {
        if carbon_family_instance_font(family, 0, &font, nil), font != 0 { return font }
    }
    return carbon_family_font(0)
}

private func native<Value>(_ bytes: [UInt8]?, as type: Value.Type) -> Value? {
    guard let bytes, bytes.count == MemoryLayout<Value>.size else { return nil }
    return bytes.withUnsafeBytes { $0.loadUnaligned(as: Value.self) }
}

private func array<Value>(_ pointer: UnsafePointer<Value>?, _ count: UInt) -> [Value] {
    guard let pointer, count > 0 else { return [] }
    return Array(UnsafeBufferPointer(start: pointer, count: Int(count)))
}

// MARK: - What fonts.c reads

/// Writes a style's structure from what the style is set to.
private func resolveStyle(_ key: UInt) {
    guard let style = objects.withLock({ $0.styles[key] }), let structure = UnsafeMutablePointer<atsu_style>(bitPattern: key) else { return }
    let attributes = style.attributes
    structure.pointee.font = native(attributes[ATSUStyle.Tag.font], as: UInt32.self) ?? 0
    structure.pointee.size = native(attributes[ATSUStyle.Tag.size], as: Int32.self) ?? 13 << 16
    structure.pointee.bold = (native(attributes[ATSUStyle.Tag.boldface], as: UInt8.self) ?? 0) != 0
    structure.pointee.italic = (native(attributes[ATSUStyle.Tag.italic], as: UInt8.self) ?? 0) != 0
    let imposed = native(attributes[ATSUStyle.Tag.imposeWidth], as: Int32.self)
    structure.pointee.imposed_width = imposed ?? 0
    structure.pointee.has_imposed_width = imposed != nil
    let shift = native(attributes[ATSUStyle.Tag.afterWithStreamShift], as: Int32.self)
    structure.pointee.after_shift = shift ?? 0
    structure.pointee.has_after_shift = shift != nil
    var color: [Float] = [0, 0, 0, 1]
    if let alpha = attributes[ATSUStyle.Tag.rgbAlphaColor], alpha.count == 16 {
        color = alpha.withUnsafeBytes { bytes in (0 ..< 4).map { bytes.loadUnaligned(fromByteOffset: $0 * 4, as: Float.self) } }
    } else if let rgb = attributes[ATSUStyle.Tag.color], rgb.count == 6 {
        color = rgb.withUnsafeBytes { bytes in (0 ..< 3).map { Float(bytes.loadUnaligned(fromByteOffset: $0 * 2, as: UInt16.self)) / 65535 } } + [1]
    }
    structure.pointee.red = color[0]
    structure.pointee.green = color[1]
    structure.pointee.blue = color[2]
    structure.pointee.alpha = color[3]
}

/// Writes a layout's structure from what the layout is set to. fonts.c
/// draws a layout in one style: its first run's.
private func resolveLayout(_ key: UInt) {
    let found = objects.withLock { state -> (layout: GraphiteText.ATSUTextLayout<UInt>, style: UInt)? in
        guard let layout = state.layouts[key] else { return nil }
        let style = layout.runs.first?.style ?? 0
        return (layout, state.styles[style] == nil ? 0 : style)
    }
    guard let found, let structure = UnsafeMutablePointer<atsu_layout>(bitPattern: key) else { return }
    let layout = found.layout
    let text = layout.text
    let isHandle = text?.isHandle ?? false
    structure.pointee.text = isHandle ? nil : UnsafePointer(bitPattern: text?.address ?? 0)
    structure.pointee.text_handle = isHandle ? UnsafeMutablePointer(bitPattern: text?.address ?? 0) : nil
    structure.pointee.offset = UInt32(text?.offset ?? 0)
    structure.pointee.length = UInt32(text?.length ?? 0)
    structure.pointee.total = UInt32(text?.total ?? 0)
    structure.pointee.style = UnsafeMutablePointer(bitPattern: found.style)
    structure.pointee.width = native(layout.controls[ATSULayoutControl.lineWidth], as: Int32.self) ?? 0
    let line = layout.lineControls.sorted { $0.key < $1.key }.first { $0.value[ATSULayoutControl.lineWidth] != nil }
    structure.pointee.line_start = UInt32(line?.key ?? 0)
    structure.pointee.line_width = native(line?.value[ATSULayoutControl.lineWidth], as: Int32.self) ?? 0
    structure.pointee.context = UnsafeMutableRawPointer(bitPattern: native(layout.controls[ATSULayoutControl.cgContext], as: UInt.self) ?? 0)
    structure.pointee.transient_matching = (try? layout.transientFontMatching()) ?? false
    structure.pointee.adjusted = false
    free(structure.pointee.tabs)
    structure.pointee.tabs = nil
    structure.pointee.tab_count = layout.tabs.count
    if !layout.tabs.isEmpty {
        let made = malloc(layout.tabs.count * MemoryLayout<atsu_tab>.stride)!.bindMemory(to: atsu_tab.self, capacity: layout.tabs.count)
        for (index, tab) in layout.tabs.enumerated() { made[index] = atsu_tab(position: tab.position, type: UInt32(tab.type)) }
        structure.pointee.tabs = made
    }
}

/// Changes a style; what it changed before an error stays.
private func withStyle(_ pointer: UnsafeMutableRawPointer?, _ change: (inout GraphiteText.ATSUStyle) throws(ATSUError) -> Void) -> Int32 {
    guard let pointer else { return parameterError }
    let key = key(pointer)
    let status = objects.withLock { state -> Int32 in
        guard var style = state.styles[key] else { return ATSUError.invalidStyle.status }
        defer { state.styles[key] = style }
        do throws(ATSUError) { try change(&style) } catch { return error.status }
        return 0
    }
    resolveStyle(key)
    return status
}

private func style(_ pointer: UnsafeMutableRawPointer?) -> GraphiteText.ATSUStyle? {
    let key = key(pointer)
    return objects.withLock { $0.styles[key] }
}

private func withLayout(_ pointer: UnsafeMutableRawPointer?, _ change: (inout GraphiteText.ATSUTextLayout<UInt>) throws(ATSUError) -> Void) -> Int32 {
    guard let pointer else { return parameterError }
    let key = key(pointer)
    let status = objects.withLock { state -> Int32 in
        guard var layout = state.layouts[key] else { return ATSUError.invalidTextLayout.status }
        defer { state.layouts[key] = layout }
        do throws(ATSUError) { try change(&layout) } catch { return error.status }
        return 0
    }
    resolveLayout(key)
    return status
}

private func layout(_ pointer: UnsafeMutableRawPointer?) -> GraphiteText.ATSUTextLayout<UInt>? {
    let key = key(pointer)
    return objects.withLock { $0.layouts[key] }
}

/// Tags with their values' bytes, as ATSUSetAttributes is given them; a
/// value that is none is left as none.
private func pairs(_ count: UInt, _ tags: UnsafePointer<UInt32>?, _ sizes: UnsafePointer<UInt>?,
                   _ values: UnsafePointer<UnsafeRawPointer?>?) -> [(tag: UInt32, bytes: [UInt8]?)]? {
    guard count > 0, let tags, let sizes, let values else { return nil }
    return (0 ..< Int(count)).map { index in
        (tags[index], values[index].map { Array(UnsafeRawBufferPointer(start: $0, count: Int(sizes[index]))) })
    }
}

private func deliver(_ reading: ATSUReading, _ value: UnsafeMutableRawPointer?, _ actual: UnsafeMutablePointer<UInt>?) -> Int32 {
    if let size = reading.size { actual?.pointee = UInt(size) }
    if let bytes = reading.bytes, let value { value.copyMemory(from: bytes, byteCount: bytes.count) }
    return reading.status
}

/// ATSUAttributeInfo: a tag, and a ByteCount right after it. ATSUI's
/// structures are packed to two bytes on every architecture.
private func deliver(_ all: [(tag: UInt32, size: Int)], _ info: UnsafeMutableRawPointer?, _ capacity: UInt, _ count: UnsafeMutablePointer<UInt>?) {
    let stride = 4 + MemoryLayout<UInt>.size
    if let info {
        for (index, pair) in all.prefix(Int(capacity)).enumerated() {
            info.storeBytes(of: pair.tag, toByteOffset: index * stride, as: UInt32.self)
            info.storeBytes(of: UInt(pair.size), toByteOffset: index * stride + 4, as: UInt.self)
        }
    }
    count?.pointee = UInt(all.count)
}

// MARK: - Styles

@c(_ATSUCreateStyle)
public func ATSUCreateStyle(_ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let out else { return parameterError }
    guard let made = calloc(1, MemoryLayout<atsu_style>.size) else { return -108 }
    made.assumingMemoryBound(to: atsu_style.self).pointee.magic = UInt32(CARBON_ATSU_STYLE_MAGIC)
    let key = key(made)
    objects.withLock { $0.styles[key] = GraphiteText.ATSUStyle() }
    resolveStyle(key)
    out.pointee = made
    return 0
}

/// OSStatus ATSUCreateAndCopyStyle(ATSUStyle, ATSUStyle *): all but the
/// reference constant.
@c(_ATSUCreateAndCopyStyle)
public func ATSUCreateAndCopyStyle(_ source: UnsafeMutableRawPointer?, _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard source != nil, let out else { return parameterError }
    guard let original = style(source) else { return ATSUError.invalidStyle.status }
    var made: UnsafeMutableRawPointer?
    let status = ATSUCreateStyle(&made)
    guard status == 0 else { return status }
    let key = key(made)
    objects.withLock { $0.styles[key] = original.copy() }
    resolveStyle(key)
    out.pointee = made
    return 0
}

@c(_ATSUDisposeStyle)
public func ATSUDisposeStyle(_ pointer: UnsafeMutableRawPointer?) -> Int32 {
    guard let pointer else { return parameterError }
    let key = key(pointer)
    let users = objects.withLock { state -> [UInt]? in
        guard state.styles.removeValue(forKey: key) != nil else { return nil }
        return state.layouts.filter { $0.value.runs.first?.style == key }.map(\.key)
    }
    guard let users else { return ATSUError.invalidStyle.status }
    users.forEach(resolveLayout)
    pointer.assumingMemoryBound(to: atsu_style.self).pointee.magic = 0
    free(pointer)
    return 0
}

@c(_ATSUSetStyleRefCon)
public func ATSUSetStyleRefCon(_ pointer: UnsafeMutableRawPointer?, _ refCon: UInt) -> Int32 {
    withStyle(pointer) { $0.refCon = refCon }
}

@c(_ATSUGetStyleRefCon)
public func ATSUGetStyleRefCon(_ pointer: UnsafeMutableRawPointer?, _ refCon: UnsafeMutablePointer<UInt>?) -> Int32 {
    guard pointer != nil, let refCon else { return parameterError }
    guard let style = style(pointer) else { return ATSUError.invalidStyle.status }
    refCon.pointee = style.refCon
    return 0
}

/// OSStatus ATSUSetAttributes(ATSUStyle, ItemCount, const ATSUAttributeTag
/// [], const ByteCount [], const ATSUAttributeValuePtr []).
@c(_ATSUSetAttributes)
public func ATSUSetAttributes(_ pointer: UnsafeMutableRawPointer?, _ count: UInt, _ tags: UnsafePointer<UInt32>?,
                              _ sizes: UnsafePointer<UInt>?, _ values: UnsafePointer<UnsafeRawPointer?>?) -> Int32 {
    guard pointer != nil, let pairs = pairs(count, tags, sizes, values) else { return parameterError }
    return withStyle(pointer) { style throws(ATSUError) in
        for pair in pairs {
            guard let bytes = pair.bytes else { throw .invalidAttributeValue }
            try style.set(pair.tag, to: bytes, format: format)
        }
    }
}

/// OSStatus ATSUGetAttribute(ATSUStyle, ATSUAttributeTag, ByteCount,
/// ATSUAttributeValuePtr, ByteCount *): kATSUNotSetErr, with the default,
/// for a tag not set.
@c(_ATSUGetAttribute)
public func ATSUGetAttribute(_ pointer: UnsafeMutableRawPointer?, _ tag: UInt32, _ expected: UInt, _ value: UnsafeMutableRawPointer?,
                             _ actual: UnsafeMutablePointer<UInt>?) -> Int32 {
    guard pointer != nil else { return parameterError }
    guard let style = style(pointer) else { return ATSUError.invalidStyle.status }
    let reading = style.read(tag, capacity: value == nil ? nil : Int(expected), format: format, font: defaultFont())
    return deliver(reading, value, actual)
}

@c(_ATSUGetAllAttributes)
public func ATSUGetAllAttributes(_ pointer: UnsafeMutableRawPointer?, _ info: UnsafeMutableRawPointer?, _ capacity: UInt,
                                 _ count: UnsafeMutablePointer<UInt>?) -> Int32 {
    guard pointer != nil else { return parameterError }
    guard let style = style(pointer) else { return ATSUError.invalidStyle.status }
    deliver(style.attributes.all, info, capacity, count)
    return 0
}

@c(_ATSUClearAttributes)
public func ATSUClearAttributes(_ pointer: UnsafeMutableRawPointer?, _ count: UInt, _ tags: UnsafePointer<UInt32>?) -> Int32 {
    let tags = count == clearAll ? nil : array(tags, count)
    return withStyle(pointer) { style throws(ATSUError) in
        guard let tags else { return style.attributes.clearAll() }
        try style.attributes.clear(tags, kinds: GraphiteText.ATSUStyle.kinds)
    }
}

@c(_ATSUClearStyle)
public func ATSUClearStyle(_ pointer: UnsafeMutableRawPointer?) -> Int32 {
    withStyle(pointer) { $0.clear() }
}

@c(_ATSUStyleIsEmpty)
public func ATSUStyleIsEmpty(_ pointer: UnsafeMutableRawPointer?, _ empty: UnsafeMutablePointer<UInt8>?) -> Int32 {
    guard pointer != nil, let empty else { return parameterError }
    guard let style = style(pointer) else { return ATSUError.invalidStyle.status }
    empty.pointee = style.isEmpty ? 1 : 0
    return 0
}

@c(_ATSUCompareStyles)
public func ATSUCompareStyles(_ first: UnsafeMutableRawPointer?, _ second: UnsafeMutableRawPointer?, _ comparison: UnsafeMutablePointer<UInt16>?) -> Int32 {
    guard first != nil, second != nil, let comparison else { return parameterError }
    guard let first = style(first), let second = style(second) else { return ATSUError.invalidStyle.status }
    comparison.pointee = first.compare(to: second).rawValue
    return 0
}

private func combine(_ source: UnsafeMutableRawPointer?, _ destination: UnsafeMutableRawPointer?,
                     _ change: (inout GraphiteText.ATSUStyle, GraphiteText.ATSUStyle) -> Void) -> Int32 {
    guard source != nil, destination != nil else { return parameterError }
    guard let from = style(source) else { return ATSUError.invalidStyle.status }
    return withStyle(destination) { change(&$0, from) }
}

@c(_ATSUCopyAttributes)
public func ATSUCopyAttributes(_ source: UnsafeMutableRawPointer?, _ destination: UnsafeMutableRawPointer?) -> Int32 {
    combine(source, destination) { $0.copyAttributes(from: $1) }
}

@c(_ATSUOverwriteAttributes)
public func ATSUOverwriteAttributes(_ source: UnsafeMutableRawPointer?, _ destination: UnsafeMutableRawPointer?) -> Int32 {
    combine(source, destination) { $0.attributes.overwrite(with: $1.attributes) }
}

@c(_ATSUUnderwriteAttributes)
public func ATSUUnderwriteAttributes(_ source: UnsafeMutableRawPointer?, _ destination: UnsafeMutableRawPointer?) -> Int32 {
    combine(source, destination) { $0.attributes.underwrite(with: $1.attributes) }
}

/// OSStatus ATSUCalculateBaselineDeltas(ATSUStyle, BslnBaselineClass,
/// BslnBaselineRecord): every baseline is the Roman one here.
@c(_ATSUCalculateBaselineDeltas)
public func ATSUCalculateBaselineDeltas(_ pointer: UnsafeMutableRawPointer?, _ baseline: UInt32, _ deltas: UnsafeMutablePointer<Int32>?) -> Int32 {
    guard pointer != nil, let deltas else { return parameterError }
    guard style(pointer) != nil else { return ATSUError.invalidStyle.status }
    for index in 0 ..< 32 { deltas[index] = 0 }
    return 0
}

// MARK: Features and variations

private func features(_ count: UInt, _ types: UnsafePointer<UInt16>?, _ selectors: UnsafePointer<UInt16>?) -> [GraphiteText.ATSUStyle.Feature] {
    zip(array(types, count), array(selectors, count)).map { .init(type: $0, selector: $1) }
}

/// OSStatus ATSUSetFontFeatures(ATSUStyle, ItemCount, const
/// ATSUFontFeatureType [], const ATSUFontFeatureSelector []): kept, and given
/// back; the layout here makes no substitutions for them.
@c(_ATSUSetFontFeatures)
public func ATSUSetFontFeatures(_ pointer: UnsafeMutableRawPointer?, _ count: UInt, _ types: UnsafePointer<UInt16>?,
                                _ selectors: UnsafePointer<UInt16>?) -> Int32 {
    let settings = features(count, types, selectors)
    return withStyle(pointer) { $0.setFeatures(settings) }
}

/// OSStatus ATSUGetFontFeature(ATSUStyle, ItemCount index,
/// ATSUFontFeatureType *, ATSUFontFeatureSelector *).
@c(_ATSUGetFontFeature)
public func ATSUGetFontFeature(_ pointer: UnsafeMutableRawPointer?, _ index: UInt, _ type: UnsafeMutablePointer<UInt16>?,
                               _ selector: UnsafeMutablePointer<UInt16>?) -> Int32 {
    guard pointer != nil else { return parameterError }
    guard let style = style(pointer) else { return ATSUError.invalidStyle.status }
    guard let feature = try? style.feature(at: Int(clamping: index)) else { return parameterError }
    type?.pointee = feature.type
    selector?.pointee = feature.selector
    return 0
}

@c(_ATSUGetAllFontFeatures)
public func ATSUGetAllFontFeatures(_ pointer: UnsafeMutableRawPointer?, _ capacity: UInt, _ types: UnsafeMutablePointer<UInt16>?,
                                   _ selectors: UnsafeMutablePointer<UInt16>?, _ count: UnsafeMutablePointer<UInt>?) -> Int32 {
    guard pointer != nil else { return parameterError }
    guard let style = style(pointer) else { return ATSUError.invalidStyle.status }
    for (index, feature) in style.features.prefix(Int(capacity)).enumerated() {
        types?[index] = feature.type
        selectors?[index] = feature.selector
    }
    count?.pointee = UInt(style.features.count)
    return 0
}

@c(_ATSUClearFontFeatures)
public func ATSUClearFontFeatures(_ pointer: UnsafeMutableRawPointer?, _ count: UInt, _ types: UnsafePointer<UInt16>?,
                                  _ selectors: UnsafePointer<UInt16>?) -> Int32 {
    let settings = count == clearAll ? nil : features(count, types, selectors)
    return withStyle(pointer) { style in
        if let settings { style.clearFeatures(settings) } else { style.clearAllFeatures() }
    }
}

@c(_ATSUSetVariations)
public func ATSUSetVariations(_ pointer: UnsafeMutableRawPointer?, _ count: UInt, _ axes: UnsafePointer<UInt32>?,
                              _ values: UnsafePointer<Int32>?) -> Int32 {
    let settings = Array(zip(array(axes, count), array(values, count)))
    return withStyle(pointer) { style in
        for (axis, value) in settings { style.setVariation(axis: axis, to: value) }
    }
}

@c(_ATSUGetFontVariationValue)
public func ATSUGetFontVariationValue(_ pointer: UnsafeMutableRawPointer?, _ axis: UInt32, _ value: UnsafeMutablePointer<Int32>?) -> Int32 {
    guard pointer != nil else { return parameterError }
    guard let style = style(pointer) else { return ATSUError.invalidStyle.status }
    guard let found = try? style.variation(axis: axis) else { return ATSUError.notSet.status }
    value?.pointee = found
    return 0
}

@c(_ATSUGetAllFontVariations)
public func ATSUGetAllFontVariations(_ pointer: UnsafeMutableRawPointer?, _ capacity: UInt, _ axes: UnsafeMutablePointer<UInt32>?,
                                     _ values: UnsafeMutablePointer<Int32>?, _ count: UnsafeMutablePointer<UInt>?) -> Int32 {
    guard pointer != nil else { return parameterError }
    guard let style = style(pointer) else { return ATSUError.invalidStyle.status }
    let all = style.allVariations
    for (index, variation) in all.prefix(Int(capacity)).enumerated() {
        axes?[index] = variation.axis
        values?[index] = variation.value
    }
    count?.pointee = UInt(all.count)
    return 0
}

@c(_ATSUClearFontVariations)
public func ATSUClearFontVariations(_ pointer: UnsafeMutableRawPointer?, _ count: UInt, _ axes: UnsafePointer<UInt32>?) -> Int32 {
    let axes = count == clearAll ? nil : array(axes, count)
    return withStyle(pointer) { style in
        if let axes { style.clearVariations(axes) } else { style.clearAllVariations() }
    }
}

// MARK: - Layouts

@c(_ATSUCreateTextLayout)
public func ATSUCreateTextLayout(_ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let out else { return parameterError }
    guard let made = calloc(1, MemoryLayout<atsu_layout>.size) else { return -108 }
    made.assumingMemoryBound(to: atsu_layout.self).pointee.magic = UInt32(CARBON_ATSU_LAYOUT_MAGIC)
    let key = key(made)
    objects.withLock { $0.layouts[key] = GraphiteText.ATSUTextLayout<UInt>() }
    out.pointee = made
    return 0
}

@c(_ATSUDisposeTextLayout)
public func ATSUDisposeTextLayout(_ pointer: UnsafeMutableRawPointer?) -> Int32 {
    guard let pointer else { return parameterError }
    let key = key(pointer)
    guard objects.withLock({ $0.layouts.removeValue(forKey: key) }) != nil else { return ATSUError.invalidTextLayout.status }
    let structure = pointer.assumingMemoryBound(to: atsu_layout.self)
    structure.pointee.magic = 0
    free(structure.pointee.records)
    free(structure.pointee.tabs)
    free(pointer)
    return 0
}

/// OSStatus ATSUCreateAndCopyTextLayout(ATSUTextLayout, ATSUTextLayout *):
/// the same text, runs, controls and tabs.
@c(_ATSUCreateAndCopyTextLayout)
public func ATSUCreateAndCopyTextLayout(_ source: UnsafeMutableRawPointer?, _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard source != nil, let out else { return parameterError }
    guard let original = layout(source) else { return ATSUError.invalidTextLayout.status }
    var made: UnsafeMutableRawPointer?
    let status = ATSUCreateTextLayout(&made)
    guard status == 0 else { return status }
    let key = key(made)
    objects.withLock { $0.layouts[key] = original.copy() }
    resolveLayout(key)
    out.pointee = made
    return 0
}

/// The text is the program's: a layout made over new text lays out anew.
private func forgetBreak(_ pointer: UnsafeMutableRawPointer?) {
    guard let structure = pointer?.assumingMemoryBound(to: atsu_layout.self) else { return }
    structure.pointee.soft_break_start = 0
    structure.pointee.soft_break_end = 0
}

private func setText(_ pointer: UnsafeMutableRawPointer?, _ text: UInt, isHandle: Bool, _ offset: UInt, _ length: UInt, _ total: UInt) -> Int32 {
    let status = withLayout(pointer) { layout throws(ATSUError) in
        try layout.setText(address: text, isHandle: isHandle, offset: UInt32(truncatingIfNeeded: offset),
                           length: UInt32(truncatingIfNeeded: length), total: Int(total))
    }
    if status == 0 { forgetBreak(pointer) }
    return status
}

/// OSStatus ATSUSetTextPointerLocation(ATSUTextLayout, ConstUniCharArrayPtr,
/// UniCharArrayOffset, UniCharCount, UniCharCount): the program's text,
/// which it keeps.
@c(_ATSUSetTextPointerLocation)
public func ATSUSetTextPointerLocation(_ pointer: UnsafeMutableRawPointer?, _ text: UnsafeRawPointer?, _ offset: UInt, _ length: UInt, _ total: UInt) -> Int32 {
    setText(pointer, key(text), isHandle: false, offset, length, total)
}

@c(_ATSUSetTextHandleLocation)
public func ATSUSetTextHandleLocation(_ pointer: UnsafeMutableRawPointer?, _ text: UnsafeRawPointer?, _ offset: UInt, _ length: UInt, _ total: UInt) -> Int32 {
    setText(pointer, key(text), isHandle: true, offset, length, total)
}

private func create(_ text: UInt, isHandle: Bool, _ offset: UInt, _ length: UInt, _ total: UInt, _ runCount: UInt,
                    _ runLengths: UnsafePointer<UInt>?, _ styles: UnsafePointer<UnsafeMutableRawPointer?>?,
                    _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let out else { return parameterError }
    out.pointee = nil
    var made: UnsafeMutableRawPointer?
    var status = ATSUCreateTextLayout(&made)
    guard status == 0 else { return status }
    status = setText(made, text, isHandle: isHandle, offset, length, total)
    guard status == 0 else {
        _ = ATSUDisposeTextLayout(made)
        return status
    }
    let lengths = array(runLengths, runCount).map { UInt32(truncatingIfNeeded: $0) }
    let runStyles = array(styles, runCount).map { key($0) }
    let known = objects.withLock { state in runStyles.allSatisfy { state.styles[$0] != nil } }
    guard known, lengths.count == runStyles.count else {
        _ = ATSUDisposeTextLayout(made)
        return ATSUError.invalidStyle.status
    }
    // Run lengths past the text are an error, and still a layout.
    status = withLayout(made) { layout throws(ATSUError) in try layout.setRuns(lengths, styles: runStyles) }
    out.pointee = made
    return status
}

/// OSStatus ATSUCreateTextLayoutWithTextPtr(ConstUniCharArrayPtr,
/// UniCharArrayOffset, UniCharCount, UniCharCount, ItemCount, const
/// UniCharCount [], ATSUStyle [], ATSUTextLayout *).
@c(_ATSUCreateTextLayoutWithTextPtr)
public func ATSUCreateTextLayoutWithTextPtr(_ text: UnsafeRawPointer?, _ offset: UInt, _ length: UInt, _ total: UInt, _ runCount: UInt,
                                            _ runLengths: UnsafePointer<UInt>?, _ styles: UnsafePointer<UnsafeMutableRawPointer?>?,
                                            _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    create(key(text), isHandle: false, offset, length, total, runCount, runLengths, styles, out)
}

@c(_ATSUCreateTextLayoutWithTextHandle)
public func ATSUCreateTextLayoutWithTextHandle(_ text: UnsafeRawPointer?, _ offset: UInt, _ length: UInt, _ total: UInt, _ runCount: UInt,
                                               _ runLengths: UnsafePointer<UInt>?, _ styles: UnsafePointer<UnsafeMutableRawPointer?>?,
                                               _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    create(key(text), isHandle: true, offset, length, total, runCount, runLengths, styles, out)
}

/// OSStatus ATSUGetTextLocation(ATSUTextLayout, void **, Boolean *,
/// UniCharArrayOffset *, UniCharCount *, UniCharCount *).
@c(_ATSUGetTextLocation)
public func ATSUGetTextLocation(_ pointer: UnsafeMutableRawPointer?, _ text: UnsafeMutablePointer<UnsafeMutableRawPointer?>?,
                                _ isHandle: UnsafeMutablePointer<UInt8>?, _ offset: UnsafeMutablePointer<UInt>?,
                                _ length: UnsafeMutablePointer<UInt>?, _ total: UnsafeMutablePointer<UInt>?) -> Int32 {
    guard pointer != nil else { return parameterError }
    guard let found = layout(pointer)?.text else { return ATSUError.invalidTextLayout.status }
    text?.pointee = UnsafeMutableRawPointer(bitPattern: found.address)
    isHandle?.pointee = found.isHandle ? 1 : 0
    offset?.pointee = UInt(found.offset)
    length?.pointee = UInt(found.length)
    total?.pointee = UInt(found.total)
    return 0
}

@c(_ATSUTextMoved)
public func ATSUTextMoved(_ pointer: UnsafeMutableRawPointer?, _ text: UnsafeRawPointer?) -> Int32 {
    let address = key(text)
    return withLayout(pointer) { layout throws(ATSUError) in try layout.moveText(to: address) }
}

@c(_ATSUTextInserted)
public func ATSUTextInserted(_ pointer: UnsafeMutableRawPointer?, _ location: UInt, _ count: UInt) -> Int32 {
    let status = withLayout(pointer) { layout throws(ATSUError) in try layout.insertText(at: Int(clamping: location), count: Int(clamping: count)) }
    if status == 0 { forgetBreak(pointer) }
    return status
}

@c(_ATSUTextDeleted)
public func ATSUTextDeleted(_ pointer: UnsafeMutableRawPointer?, _ location: UInt, _ count: UInt) -> Int32 {
    let status = withLayout(pointer) { layout throws(ATSUError) in
        try layout.deleteText(at: Int(clamping: location), count: Int(clamping: UInt32(truncatingIfNeeded: count)))
    }
    if status == 0 { forgetBreak(pointer) }
    return status
}

@c(_ATSUSetTextLayoutRefCon)
public func ATSUSetTextLayoutRefCon(_ pointer: UnsafeMutableRawPointer?, _ refCon: UInt) -> Int32 {
    withLayout(pointer) { $0.refCon = refCon }
}

@c(_ATSUGetTextLayoutRefCon)
public func ATSUGetTextLayoutRefCon(_ pointer: UnsafeMutableRawPointer?, _ refCon: UnsafeMutablePointer<UInt>?) -> Int32 {
    guard pointer != nil, let refCon else { return parameterError }
    guard let layout = layout(pointer) else { return ATSUError.invalidTextLayout.status }
    refCon.pointee = layout.refCon
    return 0
}

/// OSStatus ATSUClearLayoutCache(ATSUTextLayout, UniCharArrayOffset):
/// nothing is kept between calls here but the last records read.
@c(_ATSUClearLayoutCache)
public func ATSUClearLayoutCache(_ pointer: UnsafeMutableRawPointer?, _ lineStart: UInt) -> Int32 {
    guard pointer != nil else { return parameterError }
    return layout(pointer) == nil ? ATSUError.invalidTextLayout.status : 0
}

@c(_ATSUIdle)
public func ATSUIdle(_ pointer: UnsafeMutableRawPointer?) -> Int32 {
    guard pointer != nil else { return parameterError }
    return layout(pointer) == nil ? ATSUError.invalidTextLayout.status : 0
}

// MARK: Runs

/// OSStatus ATSUSetRunStyle(ATSUTextLayout, ATSUStyle, UniCharArrayOffset,
/// UniCharCount).
@c(_ATSUSetRunStyle)
public func ATSUSetRunStyle(_ pointer: UnsafeMutableRawPointer?, _ style: UnsafeMutableRawPointer?, _ offset: UInt, _ length: UInt) -> Int32 {
    guard pointer != nil else { return parameterError }
    let styleKey = key(style)
    return withLayout(pointer) { layout throws(ATSUError) in
        // The text comes first: a layout with none is the error.
        guard layout.text != nil else { throw .invalidTextLayout }
        guard styleKey != 0 else { throw .invalidStyle }
        try layout.setRunStyle(styleKey, offset: UInt32(truncatingIfNeeded: offset), length: UInt32(truncatingIfNeeded: length))
    }
}

@c(_ATSUGetRunStyle)
public func ATSUGetRunStyle(_ pointer: UnsafeMutableRawPointer?, _ offset: UInt, _ style: UnsafeMutablePointer<UnsafeMutableRawPointer?>?,
                            _ start: UnsafeMutablePointer<UInt>?, _ length: UnsafeMutablePointer<UInt>?) -> Int32 {
    guard pointer != nil else { return parameterError }
    guard let layout = layout(pointer) else { return ATSUError.invalidTextLayout.status }
    do throws(ATSUError) {
        let run = try layout.run(at: UInt32(truncatingIfNeeded: offset))
        style?.pointee = UnsafeMutableRawPointer(bitPattern: run.style ?? 0)
        start?.pointee = UInt(run.start)
        length?.pointee = UInt(run.length)
        return 0
    } catch {
        return error.status
    }
}

/// OSStatus ATSUGetContinuousAttributes(ATSUTextLayout, UniCharArrayOffset,
/// UniCharCount, ATSUStyle): the style becomes what the range's styles have
/// set the same.
@c(_ATSUGetContinuousAttributes)
public func ATSUGetContinuousAttributes(_ pointer: UnsafeMutableRawPointer?, _ offset: UInt, _ length: UInt, _ style: UnsafeMutableRawPointer?) -> Int32 {
    guard pointer != nil, style != nil else { return parameterError }
    let layoutKey = key(pointer)
    let found = objects.withLock { state -> Result<GraphiteText.ATSUStyle, ATSUError> in
        guard let layout = state.layouts[layoutKey] else { return .failure(.invalidTextLayout) }
        do throws(ATSUError) {
            return .success(try layout.continuousStyle(offset: UInt32(truncatingIfNeeded: offset), length: UInt32(truncatingIfNeeded: length)) { state.styles[$0] })
        } catch {
            return .failure(error)
        }
    }
    switch found {
    case .failure(let error): return error.status
    case .success(let common):
        return withStyle(style) { style in
            let refCon = style.refCon
            style = common
            style.refCon = refCon
        }
    }
}

// MARK: Controls

private typealias OperationOverride = @convention(c) (UInt32, UnsafeMutableRawPointer?, UInt32, UnsafeMutableRawPointer?,
                                                     UnsafeMutablePointer<UInt32>?) -> Int32

/// Calls the function a program set to adjust a layout after it's made
/// (kATSULayoutOperationOverrideTag), once until the layout changes. The
/// line reference it gets is the layout, whose glyph records it reads with
/// ATSUDirectGetLayoutDataArrayPtrFromLineRef: Gecko takes its text's
/// glyphs only from there.
func adjustLayout(_ pointer: UnsafeMutableRawPointer?) {
    let overrideTag: UInt32 = 15, postLayoutAdjustment: UInt32 = 0x20
    guard let pointer, let layout = layout(pointer), let bytes = layout.controls[overrideTag],
          bytes.count == 4 + MemoryLayout<UInt>.size else { return }
    let (selector, address) = bytes.withUnsafeBytes {
        ($0.loadUnaligned(as: UInt32.self), $0.loadUnaligned(fromByteOffset: 4, as: UInt.self))
    }
    let structure = pointer.assumingMemoryBound(to: atsu_layout.self)
    guard selector == postLayoutAdjustment, !structure.pointee.adjusted,
          let function = UnsafeMutableRawPointer(bitPattern: address) else { return }
    structure.pointee.adjusted = true
    var status: UInt32 = 0
    _ = unsafeBitCast(function, to: OperationOverride.self)(selector, pointer, UInt32(truncatingIfNeeded: layout.refCon), nil, &status)
}

/// OSStatus ATSUSetLayoutControls(ATSUTextLayout, ItemCount, const
/// ATSUAttributeTag [], const ByteCount [], const ATSUAttributeValuePtr []).
@c(_ATSUSetLayoutControls)
public func ATSUSetLayoutControls(_ pointer: UnsafeMutableRawPointer?, _ count: UInt, _ tags: UnsafePointer<UInt32>?,
                                  _ sizes: UnsafePointer<UInt>?, _ values: UnsafePointer<UnsafeRawPointer?>?) -> Int32 {
    guard pointer != nil, let pairs = pairs(count, tags, sizes, values) else { return parameterError }
    return withLayout(pointer) { layout throws(ATSUError) in
        for pair in pairs {
            guard let bytes = pair.bytes else { throw .invalidAttributeValue }
            try layout.setControl(pair.tag, to: bytes, format: format)
        }
    }
}

@c(_ATSUGetLayoutControl)
public func ATSUGetLayoutControl(_ pointer: UnsafeMutableRawPointer?, _ tag: UInt32, _ expected: UInt, _ value: UnsafeMutableRawPointer?,
                                 _ actual: UnsafeMutablePointer<UInt>?) -> Int32 {
    guard pointer != nil else { return parameterError }
    guard let layout = layout(pointer) else { return ATSUError.invalidTextLayout.status }
    return deliver(layout.readControl(tag, capacity: value == nil ? nil : Int(expected), format: format), value, actual)
}

@c(_ATSUGetAllLayoutControls)
public func ATSUGetAllLayoutControls(_ pointer: UnsafeMutableRawPointer?, _ info: UnsafeMutableRawPointer?, _ capacity: UInt,
                                     _ count: UnsafeMutablePointer<UInt>?) -> Int32 {
    guard pointer != nil else { return parameterError }
    guard let layout = layout(pointer) else { return ATSUError.invalidTextLayout.status }
    deliver(layout.controls.all, info, capacity, count)
    return 0
}

@c(_ATSUClearLayoutControls)
public func ATSUClearLayoutControls(_ pointer: UnsafeMutableRawPointer?, _ count: UInt, _ tags: UnsafePointer<UInt32>?) -> Int32 {
    let tags = count == clearAll ? nil : array(tags, count)
    return withLayout(pointer) { layout throws(ATSUError) in try layout.clearControls(tags) }
}

@c(_ATSUCopyLayoutControls)
public func ATSUCopyLayoutControls(_ source: UnsafeMutableRawPointer?, _ destination: UnsafeMutableRawPointer?) -> Int32 {
    guard source != nil, destination != nil else { return parameterError }
    guard let from = layout(source) else { return ATSUError.invalidTextLayout.status }
    return withLayout(destination) { $0.copyControls(from: from) }
}

/// OSStatus ATSUSetLineControls(ATSUTextLayout, UniCharArrayOffset,
/// ItemCount, const ATSUAttributeTag [], const ByteCount [], const
/// ATSUAttributeValuePtr []): for the line an offset is in.
@c(_ATSUSetLineControls)
public func ATSUSetLineControls(_ pointer: UnsafeMutableRawPointer?, _ line: UInt, _ count: UInt, _ tags: UnsafePointer<UInt32>?,
                                _ sizes: UnsafePointer<UInt>?, _ values: UnsafePointer<UnsafeRawPointer?>?) -> Int32 {
    guard pointer != nil, let pairs = pairs(count, tags, sizes, values) else { return parameterError }
    return withLayout(pointer) { layout throws(ATSUError) in
        for pair in pairs {
            guard let bytes = pair.bytes else { throw .invalidAttributeValue }
            try layout.setLineControl(pair.tag, to: bytes, line: UInt32(truncatingIfNeeded: line), format: format)
        }
    }
}

/// kATSUNotSetErr, with the layout's value, for a tag the line hasn't.
@c(_ATSUGetLineControl)
public func ATSUGetLineControl(_ pointer: UnsafeMutableRawPointer?, _ line: UInt, _ tag: UInt32, _ expected: UInt,
                               _ value: UnsafeMutableRawPointer?, _ actual: UnsafeMutablePointer<UInt>?) -> Int32 {
    guard pointer != nil else { return parameterError }
    guard let layout = layout(pointer) else { return ATSUError.invalidTextLayout.status }
    do throws(ATSUError) {
        let reading = try layout.readLineControl(tag, line: UInt32(truncatingIfNeeded: line), capacity: value == nil ? nil : Int(expected), format: format)
        return deliver(reading, value, actual)
    } catch {
        return error.status
    }
}

@c(_ATSUGetAllLineControls)
public func ATSUGetAllLineControls(_ pointer: UnsafeMutableRawPointer?, _ line: UInt, _ info: UnsafeMutableRawPointer?, _ capacity: UInt,
                                   _ count: UnsafeMutablePointer<UInt>?) -> Int32 {
    guard pointer != nil else { return parameterError }
    guard let layout = layout(pointer) else { return ATSUError.invalidTextLayout.status }
    do throws(ATSUError) {
        deliver(try layout.allLineControls(line: UInt32(truncatingIfNeeded: line)), info, capacity, count)
        return 0
    } catch {
        return error.status
    }
}

@c(_ATSUClearLineControls)
public func ATSUClearLineControls(_ pointer: UnsafeMutableRawPointer?, _ line: UInt, _ count: UInt, _ tags: UnsafePointer<UInt32>?) -> Int32 {
    let tags = count == clearAll ? nil : array(tags, count)
    return withLayout(pointer) { layout throws(ATSUError) in try layout.clearLineControls(tags, line: UInt32(truncatingIfNeeded: line)) }
}

@c(_ATSUCopyLineControls)
public func ATSUCopyLineControls(_ source: UnsafeMutableRawPointer?, _ sourceLine: UInt, _ destination: UnsafeMutableRawPointer?,
                                 _ destinationLine: UInt) -> Int32 {
    guard source != nil, destination != nil else { return parameterError }
    guard let from = layout(source) else { return ATSUError.invalidTextLayout.status }
    return withLayout(destination) { layout throws(ATSUError) in
        try layout.copyLineControls(from: from, line: UInt32(truncatingIfNeeded: sourceLine), to: UInt32(truncatingIfNeeded: destinationLine))
    }
}

// MARK: Tabs and font matching

/// An ATSUTab is a Fixed position and a 16-bit type, packed to 6 bytes.
private let tabStride = 6

@c(_ATSUSetTabArray)
public func ATSUSetTabArray(_ pointer: UnsafeMutableRawPointer?, _ tabs: UnsafeRawPointer?, _ count: UInt) -> Int32 {
    guard pointer != nil, count == 0 || tabs != nil else { return parameterError }
    let all = (0 ..< Int(count)).map { index in
        GraphiteText.ATSUTextLayout<UInt>.Tab(position: tabs!.loadUnaligned(fromByteOffset: index * tabStride, as: Int32.self),
                                              type: tabs!.loadUnaligned(fromByteOffset: index * tabStride + 4, as: UInt16.self))
    }
    return withLayout(pointer) { $0.setTabs(all) }
}

@c(_ATSUGetTabArray)
public func ATSUGetTabArray(_ pointer: UnsafeMutableRawPointer?, _ capacity: UInt, _ tabs: UnsafeMutableRawPointer?,
                            _ count: UnsafeMutablePointer<UInt>?) -> Int32 {
    guard pointer != nil else { return parameterError }
    guard let layout = layout(pointer) else { return ATSUError.invalidTextLayout.status }
    if let tabs {
        for (index, tab) in layout.tabs.prefix(Int(capacity)).enumerated() {
            tabs.storeBytes(of: tab.position, toByteOffset: index * tabStride, as: Int32.self)
            tabs.storeBytes(of: tab.type, toByteOffset: index * tabStride + 4, as: UInt16.self)
        }
    }
    count?.pointee = UInt(layout.tabs.count)
    return 0
}

@c(_ATSUSetTransientFontMatching)
public func ATSUSetTransientFontMatching(_ pointer: UnsafeMutableRawPointer?, _ matching: UInt8) -> Int32 {
    withLayout(pointer) { layout throws(ATSUError) in try layout.setTransientFontMatching(matching != 0) }
}

@c(_ATSUGetTransientFontMatching)
public func ATSUGetTransientFontMatching(_ pointer: UnsafeMutableRawPointer?, _ matching: UnsafeMutablePointer<UInt8>?) -> Int32 {
    guard pointer != nil else { return parameterError }
    guard let layout = layout(pointer) else { return ATSUError.invalidTextLayout.status }
    guard let found = try? layout.transientFontMatching() else { return ATSUError.invalidTextLayout.status }
    matching?.pointee = found ? 1 : 0
    return 0
}

// MARK: - Font fallbacks

@c(_ATSUCreateFontFallbacks)
public func ATSUCreateFontFallbacks(_ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let out else { return parameterError }
    guard let made = calloc(1, 8) else { return -108 }
    made.storeBytes(of: fallbacksMark, as: UInt32.self)
    let key = key(made)
    objects.withLock { $0.fallbacks[key] = ATSUFontFallbacks() }
    out.pointee = made
    return 0
}

@c(_ATSUDisposeFontFallbacks)
public func ATSUDisposeFontFallbacks(_ pointer: UnsafeMutableRawPointer?) -> Int32 {
    guard let pointer else { return parameterError }
    let key = key(pointer)
    guard objects.withLock({ $0.fallbacks.removeValue(forKey: key) }) != nil else { return parameterError }
    pointer.storeBytes(of: 0, as: UInt32.self)
    free(pointer)
    return 0
}

/// OSStatus ATSUSetObjFontFallbacks(ATSUFontFallbacks, ItemCount, const
/// ATSUFontID [], ATSUFontFallbackMethod): kATSUInvalidFontErr for a font
/// that is none.
@c(_ATSUSetObjFontFallbacks)
public func ATSUSetObjFontFallbacks(_ pointer: UnsafeMutableRawPointer?, _ count: UInt, _ fonts: UnsafePointer<UInt32>?, _ method: UInt16) -> Int32 {
    guard pointer != nil else { return parameterError }
    let key = key(pointer), fonts = array(fonts, count)
    guard fonts.allSatisfy(isFont) else { return ATSUError.invalidFont.status }
    return objects.withLock { state -> Int32 in
        guard var fallbacks = state.fallbacks[key] else { return parameterError }
        try? fallbacks.set(fonts: fonts, method: method) { _ in true }
        state.fallbacks[key] = fallbacks
        return 0
    }
}

private func deliver(_ fallbacks: ATSUFontFallbacks, _ capacity: UInt, _ fonts: UnsafeMutablePointer<UInt32>?,
                     _ method: UnsafeMutablePointer<UInt16>?, _ count: UnsafeMutablePointer<UInt>?) {
    for (index, font) in fallbacks.fonts.prefix(Int(capacity)).enumerated() { fonts?[index] = font }
    method?.pointee = fallbacks.method
    count?.pointee = UInt(fallbacks.fonts.count)
}

@c(_ATSUGetObjFontFallbacks)
public func ATSUGetObjFontFallbacks(_ pointer: UnsafeMutableRawPointer?, _ capacity: UInt, _ fonts: UnsafeMutablePointer<UInt32>?,
                                    _ method: UnsafeMutablePointer<UInt16>?, _ count: UnsafeMutablePointer<UInt>?) -> Int32 {
    let key = key(pointer)
    guard pointer != nil, let fallbacks = objects.withLock({ $0.fallbacks[key] }) else { return parameterError }
    deliver(fallbacks, capacity, fonts, method, count)
    return 0
}

/// OSStatus ATSUSetFontFallbacks(ItemCount, const ATSUFontID [],
/// ATSUFontFallbackMethod): every layout's. Fonts that are none set
/// nothing, and are no error.
@c(_ATSUSetFontFallbacks)
public func ATSUSetFontFallbacks(_ count: UInt, _ fonts: UnsafePointer<UInt32>?, _ method: UInt16) -> Int32 {
    let fonts = array(fonts, count)
    guard fonts.allSatisfy(isFont) else { return 0 }
    objects.withLock { state in
        try? state.global.set(fonts: fonts, method: method) { _ in true }
    }
    return 0
}

@c(_ATSUGetFontFallbacks)
public func ATSUGetFontFallbacks(_ capacity: UInt, _ fonts: UnsafeMutablePointer<UInt32>?, _ method: UnsafeMutablePointer<UInt16>?,
                                 _ count: UnsafeMutablePointer<UInt>?) -> Int32 {
    deliver(objects.withLock { $0.global }, capacity, fonts, method, count)
    return 0
}

// MARK: - For ATSUIMeasuring.swift

let atsuFormat = format

func atsuStyle(_ pointer: UnsafeMutableRawPointer?) -> GraphiteText.ATSUStyle? { style(pointer) }

func atsuStyle(key: UInt) -> GraphiteText.ATSUStyle? { objects.withLock { $0.styles[key] } }

/// Makes a style what another is, its reference constant aside.
func atsuReplaceStyle(_ pointer: UnsafeMutableRawPointer?, with other: GraphiteText.ATSUStyle) -> Int32 {
    withStyle(pointer) { style in
        let refCon = style.refCon
        style = other
        style.refCon = refCon
    }
}

func atsuLayout(_ pointer: UnsafeMutableRawPointer?) -> GraphiteText.ATSUTextLayout<UInt>? { layout(pointer) }

func atsuWithLayout(_ pointer: UnsafeMutableRawPointer?, _ change: (inout GraphiteText.ATSUTextLayout<UInt>) throws(ATSUError) -> Void) -> Int32 {
    withLayout(pointer, change)
}

func atsuIsFont(_ font: UInt32) -> Bool { isFont(font) }

func atsuDefaultFont() -> UInt32 { defaultFont() }
