import Foundation

public struct PersonalBaseline: Codable, Sendable, Hashable {
    public var metric: HealthMetric
    public var median: Double
    public var mad: Double
    public var observedDays: Int
    public var windowDays: Int

    public static let minimumDays = 14
    public var isReliable: Bool { observedDays >= Self.minimumDays }

    /// Robust spread with a floor so a very steady history does not turn noise into huge z-scores.
    public var scale: Double { max(1.4826 * mad, abs(median) * 0.03, 0.5) }
    public func zScore(_ value: Double) -> Double { (value - median) / scale }
    public var band: ClosedRange<Double> { (median - scale)...(median + scale) }

    /// Uses only days strictly before `day`, so a value is never compared against itself.
    public static func estimate(_ metric: HealthMetric, from days: [DailyHealthSummary], before day: Date,
                                window: Int = 28, calendar: Calendar = .current) -> PersonalBaseline? {
        guard let start = calendar.date(byAdding: .day, value: -window, to: day) else { return nil }
        let values = days.filter { $0.day >= start && $0.day < day }.compactMap { $0[metric] }
        guard values.count >= 3, let m = Stats.median(values), let mad = Stats.medianAbsoluteDeviation(values) else { return nil }
        return PersonalBaseline(metric: metric, median: m, mad: mad, observedDays: values.count, windowDays: window)
    }
}

/// Model B: persistent deviations from the personal baseline.
public struct MetricDeviation: Codable, Sendable, Hashable, Identifiable {
    public var metric: HealthMetric
    public var value: Double
    public var baseline: Double
    public var zScore: Double
    public var coverage: Double
    public var persistentDays: Int
    public var id: String { metric.rawValue }

    public var explanation: String {
        "\(metric.title) has been \(zScore > 0 ? "above" : "below") your recent baseline on \(persistentDays) of the last 3 days."
    }
}

public enum AnomalyDetector {
    public static let threshold = 2.0
    public static let watched: [HealthMetric] = [.restingHeartRate, .hrvSDNN, .respiratoryRate, .wristTemperature, .oxygenSaturation]

    /// Flags a metric only when the latest day and at least one of the two before it deviate the same way.
    public static func detect(_ days: [DailyHealthSummary], calendar: Calendar = .current) -> [MetricDeviation] {
        guard days.count >= 3 else { return [] }
        let recent = Array(days.suffix(3))
        return watched.compactMap { metric in
            // Baseline excludes the days being tested.
            guard let base = PersonalBaseline.estimate(metric, from: days, before: recent[0].day, calendar: calendar),
                  base.isReliable, let value = recent[2][metric] else { return nil }
            // Temperature varies little, so the generic floor would hide real changes.
            let scale = metric == .wristTemperature ? max(1.4826 * base.mad, 0.15) : base.scale
            let z = (value - base.median) / scale
            guard abs(z) >= threshold else { return nil }
            let persistent = recent.filter {
                guard let v = $0[metric] else { return false }
                let dz = (v - base.median) / scale
                return abs(dz) >= threshold && (dz > 0) == (z > 0)
            }.count
            guard persistent >= 2 else { return nil }
            return MetricDeviation(metric: metric, value: value, baseline: base.median, zScore: z,
                                   coverage: Double(base.observedDays) / Double(base.windowDays), persistentDays: persistent)
        }
    }
}
