import CPerryGeometry
import PerryObjCInterop

// What apps describe for assistive technologies beyond an element's label:
// a custom rotor's search results, custom content (Accessibility's
// AXCustomContent) and chart descriptions (AXChartDescriptor). There is no
// assistive technology here to read them, so they keep what apps give them
// and answer it back, as on a device with VoiceOver off.

/// An attributed string with no attributes, made from plain text.
func plainAttributedString(_ text: String) -> NSObject {
    ObjCClass(named: "NSAttributedString").object.allocated().sendInitWithString(text)
}

extension NSObject {
    @ObjCMethod("initWithString:") func sendInitWithString(_ text: String) -> NSObject
}

@ObjCClass("UIAccessibilityCustomRotorItemResult")
open class UIAccessibilityCustomRotorItemResult: NSObject {
    /// Not retained, as Darwin's is weak.
    let element = WeakObject()
    var range: NSObject?
    var textMarkerRange: NSObject?
    /// NSNotFound until set.
    var nsRange = PerryRange(location: UInt(Int.max), length: 0)
    var uuid: NSObject?

    @ObjCMethod("init") public required override init() { super.init() }

    @ObjCMethod("initWithTargetElement:targetRange:")
    public required init(targetElement: NSObject?, targetRange: NSObject?) {
        super.init()
        element.object = targetElement?.objcObject
        range = targetRange
    }

    @ObjCMethod("initWithTargetElement:targetRange:targetTextMarkerRange:")
    public required init(targetElement: NSObject?, targetRange: NSObject?, targetTextMarkerRange: NSObject?) {
        super.init()
        element.object = targetElement?.objcObject
        (range, textMarkerRange) = (targetRange, targetTextMarkerRange)
    }

    @ObjCMethod("targetElement") func targetElement() -> NSObject? { element.object.map { NSObject($0) } }
    @ObjCMethod("setTargetElement:") func setTargetElement(_ value: NSObject?) { element.object = value?.objcObject }
    @ObjCMethod("targetRange") func targetRange() -> NSObject? { range }
    @ObjCMethod("setTargetRange:") func setTargetRange(_ value: NSObject?) { range = value }
    @ObjCMethod("targetTextMarkerRange") func targetTextMarkerRange() -> NSObject? { textMarkerRange }
    @ObjCMethod("setTargetTextMarkerRange:") func setTargetTextMarkerRange(_ value: NSObject?) { textMarkerRange = value }
    @ObjCMethod("targetNSRange") func targetNSRange() -> PerryRange { nsRange }
    @ObjCMethod("setTargetNSRange:") func setTargetNSRange(_ value: PerryRange) { nsRange = value }
    @ObjCMethod("uuid") func getUUID() -> NSObject? { uuid }
    @ObjCMethod("setUuid:") func setUUID(_ value: NSObject?) { uuid = value }
}

/// AXCustomContentImportance: default 0, high 1.
@ObjCClass("AXCustomContent")
open class AXCustomContent: NSObject {
    var label: NSObject?
    var value: NSObject?
    var importance: UInt = 0

    @ObjCMethod("init") public required override init() { super.init() }

    @ObjCClassMethod("supportsSecureCoding") static func supportsSecureCoding() -> Bool { true }

    @ObjCClassMethod("customContentWithLabel:value:")
    static func content(label: String, value: String) -> AXCustomContent {
        let content = AXCustomContent()
        (content.label, content.value) = (plainAttributedString(label), plainAttributedString(value))
        return content
    }

    @ObjCClassMethod("customContentWithAttributedLabel:attributedValue:")
    static func content(attributedLabel: NSObject?, attributedValue: NSObject?) -> AXCustomContent {
        let content = AXCustomContent()
        (content.label, content.value) = (attributedLabel, attributedValue)
        return content
    }

    @ObjCMethod("label") func getLabel() -> String { label?.as(NSAttributedString.self)?.string() ?? "" }
    @ObjCMethod("setLabel:") func setLabel(_ text: String?) { label = plainAttributedString(text ?? "") }
    @ObjCMethod("attributedLabel") func attributedLabel() -> NSObject { label ?? plainAttributedString("") }
    @ObjCMethod("setAttributedLabel:") func setAttributedLabel(_ text: NSObject?) { label = text }
    @ObjCMethod("value") func getValue() -> String { value?.as(NSAttributedString.self)?.string() ?? "" }
    @ObjCMethod("setValue:") func setValue(_ text: String?) { value = plainAttributedString(text ?? "") }
    @ObjCMethod("attributedValue") func attributedValue() -> NSObject { value ?? plainAttributedString("") }
    @ObjCMethod("setAttributedValue:") func setAttributedValue(_ text: NSObject?) { value = text }
    @ObjCMethod("importance") func getImportance() -> UInt { importance }
    @ObjCMethod("setImportance:") func setImportance(_ value: UInt) { importance = value }

    @ObjCMethod("copyWithZone:")
    func copy(zone: UnsafeMutableRawPointer?) -> AXCustomContent {
        let copy = AXCustomContent()
        (copy.label, copy.value, copy.importance) = (label, value, importance)
        return copy
    }

    @ObjCMethod("isEqual:")
    func isEqual(_ other: NSObject?) -> Bool {
        guard let other = other?.as(AXCustomContent.self) else { return false }
        return other.getLabel() == getLabel() && other.getValue() == getValue() && other.importance == importance
    }

    @ObjCMethod("encodeWithCoder:")
    func encode(with coder: NSObject) {
        coder.sendEncodeObject(attributedLabel(), forKey: "label")
        coder.sendEncodeObject(attributedValue(), forKey: "value")
        coder.sendEncodeInteger(Int(bitPattern: importance), forKey: "importance")
    }

    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject) {
        super.init()
        let decoded = Coder(coder: coder)
        (label, value) = (decoded.object("label"), decoded.object("value"))
        importance = UInt(bitPattern: decoded.integer("importance"))
    }
}

/// A chart for audio graphs: its title, summary, axes, series, direction
/// (AXChartDescriptorContentDirection: left to right 0 …) and frame.
@ObjCClass("AXChartDescriptor")
open class AXChartDescriptor: NSObject {
    var title: NSObject?
    var summary: String?
    var direction = 0
    var frame = CGRect(x: 0, y: 0, width: 0, height: 0)
    var series: NSObject?
    var xAxis: NSObject?
    var yAxis: NSObject?
    var additionalAxes: NSObject?

    @ObjCMethod("init") public required override init() { super.init() }

    @ObjCMethod("initWithTitle:summary:xAxisDescriptor:yAxisDescriptor:series:")
    public required init(title: String?, summary: String?, xAxis: NSObject?, yAxis: NSObject?, series: NSObject?) {
        super.init()
        (self.title, self.summary) = (title.map(plainAttributedString), summary)
        (self.xAxis, self.yAxis, self.series) = (xAxis, yAxis, series)
    }

    @ObjCMethod("initWithAttributedTitle:summary:xAxisDescriptor:yAxisDescriptor:series:")
    public required init(attributedTitle: NSObject?, summary: String?, xAxis: NSObject?, yAxis: NSObject?, series: NSObject?) {
        super.init()
        (self.title, self.summary) = (attributedTitle, summary)
        (self.xAxis, self.yAxis, self.series) = (xAxis, yAxis, series)
    }

    @ObjCMethod("initWithTitle:summary:xAxisDescriptor:yAxisDescriptor:additionalAxes:series:")
    public required init(title: String?, summary: String?, xAxis: NSObject?, yAxis: NSObject?, additionalAxes: NSObject?,
                         series: NSObject?) {
        super.init()
        (self.title, self.summary) = (title.map(plainAttributedString), summary)
        (self.xAxis, self.yAxis, self.additionalAxes, self.series) = (xAxis, yAxis, additionalAxes, series)
    }

    @ObjCMethod("initWithAttributedTitle:summary:xAxisDescriptor:yAxisDescriptor:additionalAxes:series:")
    public required init(attributedTitle: NSObject?, summary: String?, xAxis: NSObject?, yAxis: NSObject?,
                         additionalAxes: NSObject?, series: NSObject?) {
        super.init()
        (self.title, self.summary) = (attributedTitle, summary)
        (self.xAxis, self.yAxis, self.additionalAxes, self.series) = (xAxis, yAxis, additionalAxes, series)
    }

    @ObjCMethod("title") func getTitle() -> String? { title?.as(NSAttributedString.self)?.string() }
    @ObjCMethod("setTitle:") func setTitle(_ text: String?) { title = text.map(plainAttributedString) }
    @ObjCMethod("attributedTitle") func attributedTitle() -> NSObject? { title }
    @ObjCMethod("setAttributedTitle:") func setAttributedTitle(_ text: NSObject?) { title = text }
    @ObjCMethod("summary") func getSummary() -> String? { summary }
    @ObjCMethod("setSummary:") func setSummary(_ text: String?) { summary = text }
    @ObjCMethod("contentDirection") func contentDirection() -> Int { direction }
    @ObjCMethod("setContentDirection:") func setContentDirection(_ value: Int) { direction = value }
    @ObjCMethod("contentFrame") func contentFrame() -> CGRect { frame }
    @ObjCMethod("setContentFrame:") func setContentFrame(_ value: CGRect) { frame = value }
    @ObjCMethod("series") func getSeries() -> NSObject { series ?? NSMutableArray.of([]) }
    @ObjCMethod("setSeries:") func setSeries(_ value: NSObject?) { series = value }
    @ObjCMethod("xAxis") func getXAxis() -> NSObject? { xAxis }
    @ObjCMethod("setXAxis:") func setXAxis(_ value: NSObject?) { xAxis = value }
    @ObjCMethod("yAxis") func getYAxis() -> NSObject? { yAxis }
    @ObjCMethod("setYAxis:") func setYAxis(_ value: NSObject?) { yAxis = value }
    @ObjCMethod("additionalAxes") func getAdditionalAxes() -> NSObject? { additionalAxes }
    @ObjCMethod("setAdditionalAxes:") func setAdditionalAxes(_ value: NSObject?) { additionalAxes = value }

    @ObjCMethod("copyWithZone:")
    func copy(zone: UnsafeMutableRawPointer?) -> AXChartDescriptor {
        let copy = AXChartDescriptor()
        (copy.title, copy.summary, copy.direction, copy.frame) = (title, summary, direction, frame)
        (copy.series, copy.xAxis, copy.yAxis, copy.additionalAxes) = (series, xAxis, yAxis, additionalAxes)
        return copy
    }
}
