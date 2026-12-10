import Foundation

public struct ScoreComponent: Codable, Sendable, Hashable, Identifiable {
    public var name: String
    public var weight: Double
    public var score: Double?
    public var detail: String
    public var id: String { name }
}

/// A weighted, explainable 0–100 estimate. `score` is nil when there is not enough information.
public struct CompositeScore: Codable, Sendable, Hashable, Identifiable {
    public var day: Date
    public var score: Double?
    public var components: [ScoreComponent]
    /// Share of the total weight that had data.
    public var coverage: Double
    public var id: Date { day }

    static func combine(day: Date, _ components: [ScoreComponent], essential: Set<String>, minimumCoverage: Double = 0.5) -> CompositeScore {
        let total = components.reduce(0) { $0 + $1.weight }
        let available = components.filter { $0.score != nil && $0.weight > 0 }
        let weight = available.reduce(0) { $0 + $1.weight }
        let coverage = total > 0 ? weight / total : 0
        let hasEssential = available.contains { essential.contains($0.name) }
        let score = hasEssential && coverage >= minimumCoverage - 1e-9
            ? available.reduce(0) { $0 + $1.score! * $1.weight } / weight : nil
        return CompositeScore(day: day, score: score, components: components, coverage: coverage)
    }
}

public typealias WellnessScore = CompositeScore
public typealias RecoveryEstimate = CompositeScore

public struct ScoreWeights: Codable, Sendable, Hashable {
    public var sleep = 0.30
    public var recovery = 0.25
    public var activity = 0.20
    public var cardio = 0.15
    public var subjective = 0.10
    public init() {}
}

public struct ScoringContext: Sendable {
    public var days: [DailyHealthSummary]
    public var sleep: [SleepSession]
    public var workouts: [WorkoutSummary]
    public var checkIns: [Date: CheckIn]
    public var goals: UserGoals
    public var weights: ScoreWeights
    public var calendar: Calendar

    public init(days: [DailyHealthSummary], sleep: [SleepSession], workouts: [WorkoutSummary] = [],
                checkIns: [Date: CheckIn] = [:], goals: UserGoals = UserGoals(),
                weights: ScoreWeights = ScoreWeights(), calendar: Calendar = .current) {
        self.days = days
        self.sleep = sleep
        self.workouts = workouts
        self.checkIns = checkIns
        self.goals = goals
        self.weights = weights
        self.calendar = calendar
    }

    func summary(_ day: Date) -> DailyHealthSummary? { days.first { $0.day == day } }
    func session(_ night: Date) -> SleepSession? { sleep.first { $0.night == night } }
    func daysAgo(_ n: Int, from day: Date) -> Date { calendar.date(byAdding: .day, value: -n, to: day) ?? day }

    /// Standard deviation of bedtimes, in minutes, over the seven nights ending on `day`.
    public func bedtimeVariability(endingOn day: Date) -> Double? {
        let from = daysAgo(6, from: day)
        let offsets = sleep.filter { $0.night >= from && $0.night <= day }
            .map { SleepAnalytics.minutesFromMidnight($0.sleepStart, night: $0.night) }
        return offsets.count >= 3 ? Stats.standardDeviation(offsets) : nil
    }

    /// Exercise minutes over the last 3 days divided by the typical 3-day amount from the prior 4 weeks.
    public func trainingLoadRatio(before day: Date) -> Double? {
        let recent = days.filter { $0.day >= daysAgo(3, from: day) && $0.day < day }.compactMap { $0[.exerciseMinutes] }
        let chronic = days.filter { $0.day >= daysAgo(31, from: day) && $0.day < daysAgo(3, from: day) }.compactMap { $0[.exerciseMinutes] }
        guard recent.count >= 2, chronic.count >= 14, let r = Stats.mean(recent), let c = Stats.mean(chronic) else { return nil }
        return r / max(c, 10)
    }

    /// Distance from baseline in robust units. `direction` is +1 when higher is better.
    func baselineScore(_ metric: HealthMetric, on day: Date, direction: Double) -> (Double, String)? {
        guard let v = summary(day)?[metric],
              let b = PersonalBaseline.estimate(metric, from: days, before: day, calendar: calendar), b.isReliable else { return nil }
        let z = b.zScore(v) * direction
        let score = Stats.clamp(80 + (z > 0 ? 8 * min(z, 2.5) : 18 * z))
        let delta = v - b.median
        let word = abs(b.zScore(v)) < 1 ? "near" : delta > 0 ? "above" : "below"
        return (score, "\(metric.title) \(Int(v.rounded())) \(metric.canonicalUnit), \(word) your baseline of \(Int(b.median.rounded()))")
    }
}

public enum WellnessScorer {
    public static func sleepDurationScore(_ seconds: TimeInterval, goalHours: Double) -> Double {
        let ratio = seconds / 3600 / max(goalHours, 1)
        return ratio >= 1 ? Stats.clamp(100 - max(0, ratio - 1.25) * 100) : Stats.clamp(100 - (1 - ratio) * 160)
    }

    public static func score(on day: Date, _ c: ScoringContext) -> WellnessScore {
        let session = c.session(day)
        var sleepScore: Double?
        var sleepDetail = "No sleep recorded for last night"
        if let session {
            var s = sleepDurationScore(session.totalSleep, goalHours: c.goals.sleepHours)
            sleepDetail = "\(MetricFormatter.duration(session.totalSleep)) against a goal of \(Int(c.goals.sleepHours.rounded()))h"
            if let v = c.bedtimeVariability(endingOn: day) {
                s = 0.75 * s + 0.25 * Stats.clamp(100 - max(0, v - 20) * 1.1)
                sleepDetail += ", bedtime varies ±\(Int(v.rounded())) min"
            }
            sleepScore = s
        }

        let recovery = RecoveryEstimator.estimate(on: day, c)

        // Activity balance uses the three completed days before `day`, so mornings are not penalised.
        let recent = c.days.filter { $0.day >= c.daysAgo(3, from: day) && $0.day < day }
        let ratios = recent.compactMap { d -> Double? in
            let parts = [d[.steps].map { $0 / max(c.goals.steps, 1) },
                         d[.exerciseMinutes].map { $0 / max(c.goals.exerciseMinutes, 1) }].compactMap { $0 }
            return Stats.mean(parts.map { min($0, 1.5) })
        }
        let activityScore = Stats.mean(ratios).map { r -> Double in
            r <= 1 ? Stats.clamp(30 + 70 * r) : Stats.clamp(100 - max(0, r - 1.2) * 60)
        }

        let cardioParts = [c.baselineScore(.restingHeartRate, on: day, direction: -1),
                           c.baselineScore(.hrvSDNN, on: day, direction: 1)].compactMap { $0 }
        let cardio = Stats.mean(cardioParts.map(\.0))

        let subjective = c.checkIns[day].map { Double($0.energy - 1) * 25 }

        let components = [
            ScoreComponent(name: "Sleep", weight: c.weights.sleep, score: sleepScore, detail: sleepDetail),
            ScoreComponent(name: "Recovery", weight: c.weights.recovery, score: recovery.score,
                           detail: recovery.score == nil ? "Not enough recovery data" : "From the recovery estimate"),
            ScoreComponent(name: "Activity balance", weight: c.weights.activity, score: activityScore,
                           detail: activityScore == nil ? "No recent activity data" : "Last 3 days against your goals"),
            ScoreComponent(name: "Cardio consistency", weight: c.weights.cardio, score: cardio,
                           detail: cardioParts.first?.1 ?? "Needs 14 days of resting heart rate or HRV"),
            ScoreComponent(name: "How you feel", weight: c.weights.subjective, score: subjective,
                           detail: c.checkIns[day].map { "Energy \($0.energy) of 5" } ?? "No check-in today"),
        ]
        return CompositeScore.combine(day: day, components, essential: ["Sleep", "Recovery"])
    }
}

public enum RecoveryEstimator {
    public static func estimate(on day: Date, _ c: ScoringContext) -> RecoveryEstimate {
        let hrv = c.baselineScore(.hrvSDNN, on: day, direction: 1)
        let rhr = c.baselineScore(.restingHeartRate, on: day, direction: -1)
        let sleep = c.session(day).map { WellnessScorer.sleepDurationScore($0.totalSleep, goalHours: c.goals.sleepHours) }
        let load = c.trainingLoadRatio(before: day)
        let loadScore = load.map { Stats.clamp(90 - max(0, $0 - 1) * 55) }
        let checkIn = c.checkIns[day]
        let feel = checkIn.map { 100 - Double(($0.soreness - 1) + ($0.fatigue - 1)) * 12.5 }

        let components = [
            ScoreComponent(name: "HRV", weight: 0.28, score: hrv?.0, detail: hrv?.1 ?? "Needs HRV today and a 14-day baseline"),
            ScoreComponent(name: "Resting heart rate", weight: 0.22, score: rhr?.0, detail: rhr?.1 ?? "Needs resting HR today and a 14-day baseline"),
            ScoreComponent(name: "Last night", weight: 0.28, score: sleep,
                           detail: c.session(day).map { "Slept \(MetricFormatter.duration($0.totalSleep))" } ?? "No sleep recorded"),
            ScoreComponent(name: "Recent load", weight: 0.14, score: loadScore,
                           detail: load.map { "3-day exercise is \(Int(($0 * 100).rounded()))% of usual" } ?? "Needs more activity history"),
            ScoreComponent(name: "Soreness and fatigue", weight: 0.08, score: feel,
                           detail: checkIn.map { "Soreness \($0.soreness), fatigue \($0.fatigue) of 5" } ?? "No check-in today"),
        ]
        return CompositeScore.combine(day: day, components, essential: ["HRV", "Resting heart rate", "Last night"])
    }
}

/// Physiological strain: how far body signals sit from usual. Not a measure of psychological stress.
public enum StrainEstimator {
    public static func estimate(on day: Date, _ c: ScoringContext) -> CompositeScore {
        let invert = { (s: (Double, String)?) in s.map { (Stats.clamp(100 - $0.0), $0.1) } }
        let hrv = invert(c.baselineScore(.hrvSDNN, on: day, direction: 1))
        let rhr = invert(c.baselineScore(.restingHeartRate, on: day, direction: -1))
        let sleep = c.session(day).map { Stats.clamp(100 - WellnessScorer.sleepDurationScore($0.totalSleep, goalHours: c.goals.sleepHours)) }
        let load = c.trainingLoadRatio(before: day).map { Stats.clamp(($0 - 0.7) * 70) }
        let stress = c.checkIns[day].map { Double($0.stress - 1) * 25 }
        return CompositeScore.combine(day: day, [
            ScoreComponent(name: "HRV", weight: 0.3, score: hrv?.0, detail: hrv?.1 ?? "No baseline"),
            ScoreComponent(name: "Resting heart rate", weight: 0.25, score: rhr?.0, detail: rhr?.1 ?? "No baseline"),
            ScoreComponent(name: "Sleep shortfall", weight: 0.2, score: sleep, detail: "Against your sleep goal"),
            ScoreComponent(name: "Recent load", weight: 0.1, score: load, detail: "Recent exercise against usual"),
            ScoreComponent(name: "Reported stress", weight: 0.15, score: stress, detail: "From your check-in"),
        ], essential: ["HRV", "Resting heart rate", "Reported stress"], minimumCoverage: 0.4)
    }
}

public enum SleepAnalytics {
    /// Minutes between bedtime and the midnight that starts `night` (negative means before midnight).
    public static func minutesFromMidnight(_ date: Date, night: Date) -> Double { date.timeIntervalSince(night) / 60 }

    public static func score(_ s: SleepSession, goalHours: Double, bedtimeVariability: Double?) -> CompositeScore {
        let duration = WellnessScorer.sleepDurationScore(s.totalSleep, goalHours: goalHours)
        let consistency = bedtimeVariability.map { Stats.clamp(100 - max(0, $0 - 20) * 1.1) }
        let efficiency = s.efficiency.map { Stats.clamp(($0 - 0.65) / 0.27 * 100) }
        let continuity = s.awakenings.map { Stats.clamp(100 - Double(max(0, $0 - 1)) * 15) }
        // Without stages only duration is scored.
        let all = s.hasStages
        return CompositeScore.combine(day: s.night, [
            ScoreComponent(name: "Duration", weight: 0.5, score: duration, detail: MetricFormatter.duration(s.totalSleep)),
            ScoreComponent(name: "Consistency", weight: all ? 0.25 : 0, score: all ? consistency : nil,
                           detail: bedtimeVariability.map { "±\(Int($0.rounded())) min bedtime" } ?? "Needs 3 nights"),
            ScoreComponent(name: "Efficiency", weight: all ? 0.15 : 0, score: all ? efficiency : nil,
                           detail: s.efficiency.map { "\(Int(($0 * 100).rounded()))% of time in bed asleep" } ?? "Not recorded"),
            ScoreComponent(name: "Continuity", weight: all ? 0.1 : 0, score: all ? continuity : nil,
                           detail: s.awakenings.map { "\($0) wake periods" } ?? "Not recorded"),
        ], essential: ["Duration"])
    }
}
