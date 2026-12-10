import Foundation

public struct WellnessInsight: Codable, Sendable, Hashable, Identifiable {
    public var category: MetricCategory
    public var title: String
    public var detail: String
    public var id: String { title }
}

public enum InsightEngine {
    /// Plain descriptions of recorded patterns. No diagnosis and no urgency.
    public static func insights(_ c: ScoringContext, today: Date, recovery: RecoveryEstimate,
                                deviations: [MetricDeviation]) -> [WellnessInsight] {
        var out: [WellnessInsight] = []
        func add(_ cat: MetricCategory, _ title: String, _ detail: String) {
            out.append(WellnessInsight(category: cat, title: title, detail: detail))
        }
        let week = c.days.filter { $0.day > c.daysAgo(7, from: today) && $0.day <= today }

        if let base = PersonalBaseline.estimate(.restingHeartRate, from: c.days, before: c.daysAgo(6, from: today), calendar: c.calendar),
           base.isReliable, week.compactMap({ $0[.restingHeartRate] }).count >= 4,
           let avg = Stats.mean(week.compactMap { $0[.restingHeartRate] }) {
            if let latest = week.last?[.restingHeartRate], base.zScore(latest) >= 1.5 {
                add(.heart, "Resting heart rate is higher than your recent average",
                    "Latest \(Int(latest.rounded())) bpm against a usual \(Int(base.median.rounded())). Sleep, heat, alcohol, illness and training can all move it.")
            } else if abs(base.zScore(avg)) < 1 {
                add(.heart, "Your resting heart rate has stayed consistent this week",
                    "Weekly average \(Int(avg.rounded())) bpm, close to your baseline.")
            }
        } else {
            add(.heart, "Not enough information for a reliable baseline",
                "About \(PersonalBaseline.minimumDays) days of resting heart rate are needed.")
        }

        if let base = PersonalBaseline.estimate(.hrvSDNN, from: c.days, before: today, calendar: c.calendar), base.isReliable,
           let v = week.last?[.hrvSDNN], base.zScore(v) <= -1 {
            add(.recovery, "HRV is below your recent personal baseline",
                "\(Int(v.rounded())) ms against \(Int(base.median.rounded())) ms. A single day often reflects ordinary variation.")
        }

        if let load = c.trainingLoadRatio(before: today), load > 1.3 {
            add(.activity, "Recent activity is higher than your usual pattern",
                "Exercise over the last 3 days is \(Int((load * 100).rounded()))% of typical.")
        }
        if let r = recovery.score, r < 55 {
            add(.recovery, "Consider a lighter activity day", "Your recovery estimate is lower than usual. How you feel matters more than this number.")
        }

        let thisWeek = c.sleep.filter { $0.night > c.daysAgo(7, from: today) && $0.night <= today }
        let lastWeek = c.sleep.filter { $0.night > c.daysAgo(14, from: today) && $0.night <= c.daysAgo(7, from: today) }
        func bedtimes(_ s: [SleepSession]) -> [Double] { s.map { SleepAnalytics.minutesFromMidnight($0.sleepStart, night: $0.night) } }
        if thisWeek.count >= 4, lastWeek.count >= 4, let a = Stats.mean(bedtimes(thisWeek)), let b = Stats.mean(bedtimes(lastWeek)) {
            if a - b > 25 {
                add(.sleep, "Your average bedtime shifted later this week", "About \(Int((a - b).rounded())) minutes later than the week before. Consider prioritizing your regular sleep schedule.")
            }
            if let sa = Stats.standardDeviation(bedtimes(thisWeek)), let sb = Stats.standardDeviation(bedtimes(lastWeek)), sb - sa > 10 {
                add(.sleep, "Your sleep schedule was more consistent than last week", "Bedtimes varied less from night to night.")
            }
        }
        if let night = c.session(today), night.totalSleep < (c.goals.sleepHours - 0.5) * 3600 {
            add(.sleep, "Recorded sleep was shorter than your goal",
                "\(MetricFormatter.duration(night.totalSleep)) against \(Int(c.goals.sleepHours.rounded())) hours.")
        }

        let steps = week.dropLast().compactMap { $0[.steps] }
        if steps.count >= 4, let avg = Stats.mean(steps) {
            let met = steps.filter { $0 >= c.goals.steps }.count
            add(.activity, "Step goal met on \(met) of the last \(steps.count) days", "Daily average \(Int(avg.rounded())) steps.")
        }

        for d in deviations {
            add(d.metric.category, "\(d.metric.title) differs from your usual pattern", d.explanation)
        }
        return out
    }
}
