import Foundation

public enum UnitSystem: String, Codable, Sendable, CaseIterable { case metric, imperial }

public enum UnitConversion {
    public static func fahrenheit(celsius c: Double) -> Double { c * 9 / 5 + 32 }
    public static func celsius(fahrenheit f: Double) -> Double { (f - 32) * 5 / 9 }
    public static func miles(meters: Double) -> Double { meters / 1609.344 }
    public static func kilometers(meters: Double) -> Double { meters / 1000 }
    public static func pounds(kilograms: Double) -> Double { kilograms * 2.2046226218 }
    public static func millimolesPerLiter(milligramsPerDeciliter v: Double) -> Double { v / 18.0182 }
    /// HealthKit stores saturation as a fraction; tolerate sources that already report percent.
    public static func percent(fromSaturation v: Double) -> Double { v <= 1.0 ? v * 100 : v }
}

public struct DisplayValue: Sendable, Hashable {
    public var number: String
    public var unit: String
    public var text: String { unit.isEmpty ? number : "\(number) \(unit)" }
}

public enum MetricFormatter {
    /// Converts a canonical value into the user's units.
    public static func convert(_ value: Double, _ metric: HealthMetric, _ units: UnitSystem) -> (Double, String) {
        switch (metric, units) {
        case (.distance, .metric): (UnitConversion.kilometers(meters: value), "km")
        case (.distance, .imperial): (UnitConversion.miles(meters: value), "mi")
        case (.bodyMass, .imperial): (UnitConversion.pounds(kilograms: value), "lb")
        case (.bodyTemperature, .imperial), (.wristTemperature, .imperial): (UnitConversion.fahrenheit(celsius: value), "°F")
        case (.walkingSpeed, .metric): (value * 3.6, "km/h")
        case (.walkingSpeed, .imperial): (value * 2.236936, "mph")
        default: (value, metric.canonicalUnit)
        }
    }

    public static func format(_ value: Double?, _ metric: HealthMetric, _ units: UnitSystem = .metric) -> DisplayValue {
        guard let value, value.isFinite else { return DisplayValue(number: "—", unit: "") }
        let (v, unit) = convert(value, metric, units)
        let digits: Int
        switch metric {
        case .distance: digits = 2
        case .vo2Max, .walkingSpeed, .respiratoryRate, .wristTemperature, .bodyTemperature, .bodyMass: digits = 1
        default: digits = 0
        }
        return DisplayValue(number: v.formatted(.number.precision(.fractionLength(digits))), unit: unit)
    }

    public static func duration(_ seconds: TimeInterval?) -> String {
        guard let seconds, seconds.isFinite, seconds >= 0 else { return "—" }
        let minutes = Int((seconds / 60).rounded())
        return minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m"
    }

    public static func clock(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
                         : String(format: "%02d:%02d", s / 60, s % 60)
    }
}
