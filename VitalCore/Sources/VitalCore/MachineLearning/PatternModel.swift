import Foundation
import CoreML

public struct PatternFeatures: Sendable, Equatable {
    public var restingHRDeviation: Double
    public var hrvDeviation: Double
    public var sleepHours: Double
    public var bedtimeVariability: Double
    public var activityRatio: Double
    public var workoutMinutes: Double
    public var energy: Double

    public init(restingHRDeviation: Double, hrvDeviation: Double, sleepHours: Double, bedtimeVariability: Double,
                activityRatio: Double, workoutMinutes: Double, energy: Double) {
        self.restingHRDeviation = restingHRDeviation
        self.hrvDeviation = hrvDeviation
        self.sleepHours = sleepHours
        self.bedtimeVariability = bedtimeVariability
        self.activityRatio = activityRatio
        self.workoutMinutes = workoutMinutes
        self.energy = energy
    }

    public static let names = ["restingHRDeviation", "hrvDeviation", "sleepHours", "bedtimeVariability", "activityRatio", "workoutMinutes", "energy"]
    public static let titles = ["Resting HR vs baseline", "HRV vs baseline", "Sleep duration", "Bedtime regularity", "Recent activity", "Workout time", "Energy"]
    public var values: [Double] { [restingHRDeviation, hrvDeviation, sleepHours, bedtimeVariability, activityRatio, workoutMinutes, energy] }
    static let neutral = [0.0, 0.0, 7.6, 30, 1.0, 25, 3]

    /// Nil when the inputs the model depends on most are missing.
    public static func build(_ c: ScoringContext, day: Date) -> PatternFeatures? {
        guard let session = c.session(day),
              let rhr = c.summary(day)?[.restingHeartRate], let hrv = c.summary(day)?[.hrvSDNN],
              let rb = PersonalBaseline.estimate(.restingHeartRate, from: c.days, before: day, calendar: c.calendar), rb.isReliable,
              let hb = PersonalBaseline.estimate(.hrvSDNN, from: c.days, before: day, calendar: c.calendar), hb.isReliable
        else { return nil }
        let recent = c.days.filter { $0.day >= c.daysAgo(3, from: day) && $0.day < day }
        let steps = Stats.mean(recent.compactMap { $0[.steps] })
        return PatternFeatures(
            restingHRDeviation: rb.zScore(rhr), hrvDeviation: hb.zScore(hrv), sleepHours: session.totalSleep / 3600,
            bedtimeVariability: c.bedtimeVariability(endingOn: day) ?? 30,
            activityRatio: steps.map { $0 / max(c.goals.steps, 1) } ?? 1,
            workoutMinutes: Stats.mean(recent.compactMap { $0[.exerciseMinutes] }) ?? 0,
            energy: Double(c.checkIns[day]?.energy ?? 3))
    }
}

public struct PatternResult: Sendable, Equatable {
    public var label: String
    /// True for the Core ML model, false for the rule-based fallback.
    public var usedModel: Bool
    public var contributions: [String]
    public var note: String
    public var inferenceMilliseconds: Double?
}

/// Model A. The bundled classifier was trained on synthetic data, so it runs only on demo data;
/// real data always uses the transparent rules.
public enum PatternRecognizer {
    public static let labels = ["Balanced", "Under-recovered", "Short on sleep", "High training load", "Low activity"]

    public static var modelURL: URL? {
        Bundle.module.url(forResource: "WellnessPattern", withExtension: "mlmodelc")
    }
    public static var isModelBundled: Bool { modelURL != nil }

    public static func rules(_ f: PatternFeatures) -> String {
        if f.sleepHours < 6 { return "Short on sleep" }
        if f.restingHRDeviation > 1.2 && f.hrvDeviation < -0.8 { return "Under-recovered" }
        if f.workoutMinutes > 60 { return "High training load" }
        if f.activityRatio < 0.5 && f.workoutMinutes < 15 { return "Low activity" }
        return "Balanced"
    }

    private static func probabilities(_ model: MLModel, _ values: [Double]) -> (String, [String: Double])? {
        let dict = Dictionary(uniqueKeysWithValues: zip(PatternFeatures.names, values.map { MLFeatureValue(double: $0) }))
        guard let input = try? MLDictionaryFeatureProvider(dictionary: dict),
              let out = try? model.prediction(from: input),
              let label = out.featureValue(for: "pattern")?.stringValue else { return nil }
        let probs = out.featureValue(for: "patternProbability")?.dictionaryValue as? [String: NSNumber] ?? [:]
        return (label, probs.mapValues(\.doubleValue))
    }

    public static func recognize(_ f: PatternFeatures, demoData: Bool) -> PatternResult {
        let fallback = { (why: String) -> PatternResult in
            let label = rules(f)
            return PatternResult(label: label, usedModel: false, contributions: contributingRules(f), note: why, inferenceMilliseconds: nil)
        }
        guard demoData else { return fallback("Rule-based. The bundled model is trained on synthetic data and is not used on your records.") }
        let config = MLModelConfiguration()
        config.computeUnits = .cpuOnly
        guard let url = modelURL, let model = try? MLModel(contentsOf: url, configuration: config) else {
            return fallback("Core ML model unavailable. Using rules.")
        }
        let clock = ContinuousClock()
        let start = clock.now
        guard let (label, base) = probabilities(model, f.values) else { return fallback("Model prediction failed. Using rules.") }
        let elapsed = start.duration(to: clock.now).components
        let ms = Double(elapsed.seconds) * 1000 + Double(elapsed.attoseconds) / 1e15

        // Contribution: how much the label's probability drops when one input is set to a neutral value.
        let p = base[label] ?? 0
        let effects = f.values.indices.compactMap { i -> (String, Double)? in
            var v = f.values
            v[i] = PatternFeatures.neutral[i]
            guard let (_, probs) = probabilities(model, v) else { return nil }
            return (PatternFeatures.titles[i], p - (probs[label] ?? 0))
        }.filter { $0.1 > 0.03 }.sorted { $0.1 > $1.1 }.prefix(3).map(\.0)
        return PatternResult(label: label, usedModel: true, contributions: Array(effects),
                             note: "Core ML demonstration model trained on synthetic data. No confidence is shown because it is not calibrated on real people.",
                             inferenceMilliseconds: ms)
    }

    static func contributingRules(_ f: PatternFeatures) -> [String] {
        var out: [String] = []
        if f.sleepHours < 6.5 { out.append("Sleep duration") }
        if f.restingHRDeviation > 1 { out.append("Resting HR vs baseline") }
        if f.hrvDeviation < -0.8 { out.append("HRV vs baseline") }
        if f.workoutMinutes > 60 { out.append("Workout time") }
        if f.activityRatio < 0.6 { out.append("Recent activity") }
        return out
    }
}
