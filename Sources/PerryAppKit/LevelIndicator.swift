import PerryObjCInterop

/// The range, thresholds, and style used by a level indicator's cell.
@ObjCClass("NSLevelIndicatorCell")
open class NSLevelIndicatorCell: NSActionCell {
    private var style: UInt = 0
    private var minimum = 0.0
    private var maximum = 100.0
    private var warning = 0.0
    private var critical = 0.0

    @ObjCMethod("initWithLevelIndicatorStyle:")
    public required init(style: UInt) {
        self.style = style
        maximum = style == 2 || style == 3 ? 5 : 100
        super.init()
        objectValue = NSNumber.make(double: 0)
    }

    @ObjCMethod("init")
    public required init() { super.init() }

    public required init(textCell text: String?) { super.init(textCell: text) }
    public required init(imageCell image: NSImage?) { super.init(imageCell: image) }
    public required init(coder: NSObject?) { super.init(coder: coder) }

    @ObjCMethod("minValue") func minValue() -> Double { minimum }
    @ObjCMethod("setMinValue:") func setMinValue(_ value: Double) { minimum = value; changed() }
    @ObjCMethod("maxValue") func maxValue() -> Double { maximum }
    @ObjCMethod("setMaxValue:") func setMaxValue(_ value: Double) { maximum = value; changed() }
    @ObjCMethod("warningValue") func warningValue() -> Double { warning }
    @ObjCMethod("setWarningValue:") func setWarningValue(_ value: Double) { warning = value; changed() }
    @ObjCMethod("criticalValue") func criticalValue() -> Double { critical }
    @ObjCMethod("setCriticalValue:") func setCriticalValue(_ value: Double) { critical = value; changed() }
    @ObjCMethod("levelIndicatorStyle") func levelIndicatorStyle() -> UInt { style }
    @ObjCMethod("setLevelIndicatorStyle:") func setLevelIndicatorStyle(_ value: UInt) { style = value; changed() }
}

@ObjCClass("NSLevelIndicator")
open class NSLevelIndicator: NSControl {
    private var indicatorCell: NSLevelIndicatorCell? { cellObject?.as(NSLevelIndicatorCell.self) }

    @ObjCClassMethod("cellClass") static func indicatorCellClass() -> ObjCClass? { NSLevelIndicatorCell.objCClass }

    @ObjCMethod("minValue") func minValue() -> Double { indicatorCell?.minValue() ?? 0 }
    @ObjCMethod("setMinValue:") func setMinValue(_ value: Double) { indicatorCell?.setMinValue(value) }
    @ObjCMethod("maxValue") func maxValue() -> Double { indicatorCell?.maxValue() ?? 100 }
    @ObjCMethod("setMaxValue:") func setMaxValue(_ value: Double) { indicatorCell?.setMaxValue(value) }
    @ObjCMethod("warningValue") func warningValue() -> Double { indicatorCell?.warningValue() ?? 0 }
    @ObjCMethod("setWarningValue:") func setWarningValue(_ value: Double) { indicatorCell?.setWarningValue(value) }
    @ObjCMethod("criticalValue") func criticalValue() -> Double { indicatorCell?.criticalValue() ?? 0 }
    @ObjCMethod("setCriticalValue:") func setCriticalValue(_ value: Double) { indicatorCell?.setCriticalValue(value) }
}
