public struct MeasurementFormatUnitUsage<UnitType: Dimension>: Codable, Hashable, Sendable {
    private enum Option: String, Codable, Sendable {
        case general, asProvided, weather, person, road, personHeight, food, workout, personWeight
        case focalLength, rainfall, snowfall, liquid, wind, visibility, barometric
    }

    private let option: Option

    private init(_ option: Option) { self.option = option }

    public static var general: Self { Self(.general) }
    public static var asProvided: Self { Self(.asProvided) }
}

extension MeasurementFormatUnitUsage where UnitType == UnitTemperature {
    public static var weather: Self { Self(.weather) }
    public static var person: Self { Self(.person) }
}

extension MeasurementFormatUnitUsage where UnitType == UnitLength {
    public static var person: Self { Self(.person) }
    public static var road: Self { Self(.road) }
    public static var personHeight: Self { Self(.personHeight) }
    public static var focalLength: Self { Self(.focalLength) }
    public static var rainfall: Self { Self(.rainfall) }
    public static var snowfall: Self { Self(.snowfall) }
    public static var visibility: Self { Self(.visibility) }
}

extension MeasurementFormatUnitUsage where UnitType == UnitEnergy {
    public static var food: Self { Self(.food) }
    public static var workout: Self { Self(.workout) }
}

extension MeasurementFormatUnitUsage where UnitType == UnitMass {
    public static var personWeight: Self { Self(.personWeight) }
}

extension MeasurementFormatUnitUsage where UnitType == UnitSpeed {
    public static var wind: Self { Self(.wind) }
}

extension MeasurementFormatUnitUsage where UnitType == UnitPressure {
    public static var barometric: Self { Self(.barometric) }
}

extension MeasurementFormatUnitUsage where UnitType == UnitVolume {
    public static var liquid: Self { Self(.liquid) }
}

extension UnitTemperature {
    @_disfavoredOverload
    public convenience init(forLocale locale: Locale, usage: MeasurementFormatUnitUsage<UnitTemperature> = .general) {
        let unit: UnitTemperature = locale.measurementSystem == .us ? .fahrenheit : .celsius
        self.init(symbol: unit.symbol, converter: unit.converter)
    }
}

extension UnitLength {
    @_disfavoredOverload
    public convenience init(forLocale locale: Locale, usage: MeasurementFormatUnitUsage<UnitLength> = .general) {
        let system = locale.measurementSystem
        let unit: UnitLength
        switch usage {
        case .visibility, .road:
            unit = system == .us || system == .uk ? .miles : .kilometers
        case .rainfall:
            unit = system == .us ? .inches : .millimeters
        case .snowfall, .person, .personHeight:
            unit = system == .us ? .inches : .centimeters
        case .focalLength:
            unit = .millimeters
        default:
            unit = system == .us ? .feet : .meters
        }
        self.init(symbol: unit.symbol, converter: unit.converter)
    }
}

extension UnitSpeed {
    @_disfavoredOverload
    public convenience init(forLocale locale: Locale, usage: MeasurementFormatUnitUsage<UnitSpeed> = .general) {
        let system = locale.measurementSystem
        let unit: UnitSpeed = system == .us || system == .uk ? .milesPerHour : .kilometersPerHour
        self.init(symbol: unit.symbol, converter: unit.converter)
    }
}

extension UnitPressure {
    @_disfavoredOverload
    public convenience init(forLocale locale: Locale, usage: MeasurementFormatUnitUsage<UnitPressure> = .general) {
        let unit: UnitPressure = locale.measurementSystem == .us ? .inchesOfMercury : .hectopascals
        self.init(symbol: unit.symbol, converter: unit.converter)
    }
}
