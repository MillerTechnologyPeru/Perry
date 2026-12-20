// Measurement formatting uses the Swift number-format style and the Objective-C
// measurement formatter, including the locale's preferred weather units.

extension Measurement where UnitType: Dimension {
    public struct FormatStyle: Sendable {
        public struct UnitWidth: Codable, Hashable, Sendable {
            public static var wide: Self { .init(option: .wide) }
            public static var abbreviated: Self { .init(option: .abbreviated) }
            public static var narrow: Self { .init(option: .narrow) }

            enum Option: Int, Codable, Hashable, Sendable {
                case wide, abbreviated, narrow
            }

            var option: Option
        }

        public var width: UnitWidth
        public var locale: Locale
        public var numberFormatStyle: FloatingPointFormatStyle<Double>?
        public var usage: MeasurementFormatUnitUsage<UnitType>?
        private var hideScaleName: Bool

        public init(
            width: UnitWidth,
            locale: Locale = .autoupdatingCurrent,
            usage: MeasurementFormatUnitUsage<UnitType> = .general,
            numberFormatStyle: FloatingPointFormatStyle<Double>? = nil
        ) {
            self.init(width: width, locale: locale, usage: usage, hideScaleName: false, numberFormatStyle: numberFormatStyle)
        }

        private init(
            width: UnitWidth,
            locale: Locale,
            usage: MeasurementFormatUnitUsage<UnitType>,
            hideScaleName: Bool,
            numberFormatStyle: FloatingPointFormatStyle<Double>?
        ) {
            self.width = width
            self.locale = locale
            self.usage = usage
            self.hideScaleName = hideScaleName
            self.numberFormatStyle = numberFormatStyle
        }

        public func locale(_ locale: Locale) -> Self {
            var result = self
            result.locale = locale
            return result
        }

        public func format(_ measurement: Measurement<UnitType>) -> String {
            let preferred = preferredUnit(for: measurement.unit)
            let measurement = measurement.converted(to: preferred)
            let numberStyle = (numberFormatStyle ?? .number.precision(.fractionLength(0...3))).locale(locale)
            if hideScaleName, measurement.unit is UnitTemperature {
                return numberStyle.format(measurement.value) + "°"
            }

            let formatter = MeasurementFormatter()
            formatter.locale = locale
            formatter.unitOptions = .providedUnit
            switch width.option {
            case .wide: formatter.unitStyle = .long
            case .abbreviated: formatter.unitStyle = .medium
            case .narrow: formatter.unitStyle = .short
            }
            formatter.numberFormatter = MeasurementStyleNumberFormatter(style: numberStyle)
            return formatter.string(from: measurement)
        }

        private func preferredUnit(for unit: UnitType) -> UnitType {
            guard let usage, usage != .asProvided else { return unit }
            let preferred: Dimension?
            if let usage = usage as? MeasurementFormatUnitUsage<UnitTemperature> {
                preferred = UnitTemperature(forLocale: locale, usage: usage)
            } else if let usage = usage as? MeasurementFormatUnitUsage<UnitLength> {
                preferred = UnitLength(forLocale: locale, usage: usage)
            } else if let usage = usage as? MeasurementFormatUnitUsage<UnitSpeed> {
                preferred = UnitSpeed(forLocale: locale, usage: usage)
            } else if let usage = usage as? MeasurementFormatUnitUsage<UnitPressure> {
                preferred = UnitPressure(forLocale: locale, usage: usage)
            } else {
                preferred = nil
            }
            return preferred as? UnitType ?? unit
        }
    }

    public func formatted<S>(_ style: S) -> S.FormatOutput where S: Foundation.FormatStyle, S.FormatInput == Self {
        style.format(self)
    }

    public func formatted() -> String {
        FormatStyle(width: .abbreviated).format(self)
    }
}

extension Measurement.FormatStyle: Foundation.FormatStyle {}

extension Measurement.FormatStyle where UnitType == UnitTemperature {
    public var hidesScaleName: Bool {
        get { hideScaleName }
        set { hideScaleName = newValue }
    }

    public init(
        width: UnitWidth = .abbreviated,
        locale: Locale = .autoupdatingCurrent,
        usage: MeasurementFormatUnitUsage<UnitType> = .general,
        hidesScaleName: Bool = false,
        numberFormatStyle: FloatingPointFormatStyle<Double>? = nil
    ) {
        self.init(width: width, locale: locale, usage: usage, hideScaleName: hidesScaleName, numberFormatStyle: numberFormatStyle)
    }
}

extension FormatStyle {
    public static func measurement<UnitType: Dimension>(
        width: Measurement<UnitType>.FormatStyle.UnitWidth,
        usage: MeasurementFormatUnitUsage<UnitType> = .general,
        numberFormatStyle: FloatingPointFormatStyle<Double>? = nil
    ) -> Self where Self == Measurement<UnitType>.FormatStyle {
        Self(width: width, usage: usage, numberFormatStyle: numberFormatStyle)
    }

    public static func measurement(
        width: Measurement<UnitTemperature>.FormatStyle.UnitWidth = .abbreviated,
        usage: MeasurementFormatUnitUsage<UnitTemperature> = .general,
        hidesScaleName: Bool = false,
        numberFormatStyle: FloatingPointFormatStyle<Double>? = nil
    ) -> Self where Self == Measurement<UnitTemperature>.FormatStyle {
        Self(width: width, usage: usage, hidesScaleName: hidesScaleName, numberFormatStyle: numberFormatStyle)
    }
}

private final class MeasurementStyleNumberFormatter: NumberFormatter, @unchecked Sendable {
    let style: FloatingPointFormatStyle<Double>

    init(style: FloatingPointFormatStyle<Double>) {
        self.style = style
        super.init()
    }

    required init?(coder: NSCoder) { nil }

    override func string(from number: NSNumber) -> String? {
        style.format(number.doubleValue)
    }
}
