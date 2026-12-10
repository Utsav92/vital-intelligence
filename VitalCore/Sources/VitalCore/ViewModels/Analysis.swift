import Foundation

/// Everything the screens show, derived from one dataset by pure functions.
public struct HealthAnalysis: Sendable {
    public var today: Date
    public var wellnessHistory: [WellnessScore]
    public var recoveryHistory: [RecoveryEstimate]
    public var strainHistory: [CompositeScore]
    public var sleepScores: [CompositeScore]
    public var baselines: [HealthMetric: PersonalBaseline]
    public var deviations: [MetricDeviation]
    public var insights: [WellnessInsight]
    public var forecasts: [ModelPrediction]
    public var pattern: PatternResult?
    public var context: ScoringContext

    public var wellness: WellnessScore? { wellnessHistory.last }
    public var recovery: RecoveryEstimate? { recoveryHistory.last }
    public var strain: CompositeScore? { strainHistory.last }
    public var todaySummary: DailyHealthSummary? { context.days.last }
    public var lastSleep: SleepSession? { context.sleep.last { $0.night == today } }

    public static func analyze(_ data: HealthDataset, settings: SharedSettings, checkIns: [Date: CheckIn],
                               calendar: Calendar = .current, includeForecasts: Bool = true) -> HealthAnalysis {
        let today = calendar.startOfDay(for: data.loadedAt)
        let context = ScoringContext(days: data.days, sleep: data.sleep, workouts: data.workouts, checkIns: checkIns,
                                     goals: settings.goals, weights: settings.weights, calendar: calendar)
        let history = data.days.suffix(30).map(\.day)
        let recovery = history.map { RecoveryEstimator.estimate(on: $0, context) }
        let deviations = AnomalyDetector.detect(data.days, calendar: calendar)
        var baselines: [HealthMetric: PersonalBaseline] = [:]
        for m in HealthMetric.allCases { baselines[m] = PersonalBaseline.estimate(m, from: data.days, before: today, calendar: calendar) }

        var forecasts: [ModelPrediction] = []
        if includeForecasts {
            // Only completed days are used, so the activity forecasts are for today.
            let done = data.days.filter { $0.day < today }
            let dates = done.map(\.day)
            for (name, unit, metric) in [("Expected steps today", "steps", HealthMetric.steps), ("Expected exercise today", "min", .exerciseMinutes)] {
                if let p = Forecaster.forecast(name: name, unit: unit, series: done.map { $0[metric] }, dates: dates, next: today, calendar: calendar) {
                    forecasts.append(p)
                }
            }
            let nights = data.sleep.filter { $0.night <= today }
            if let p = Forecaster.forecast(name: "Next bedtime", unit: "min from midnight",
                                           series: nights.map { SleepAnalytics.minutesFromMidnight($0.sleepStart, night: $0.night) },
                                           dates: nights.map(\.night),
                                           next: calendar.date(byAdding: .day, value: 1, to: today) ?? today, calendar: calendar) {
                forecasts.append(p)
            }
            let past = data.days.map { RecoveryEstimator.estimate(on: $0.day, context) }
            if let p = Forecaster.forecast(name: "Next recovery estimate", unit: "of 100", series: past.map(\.score),
                                           dates: past.map(\.day), next: calendar.date(byAdding: .day, value: 1, to: today) ?? today, calendar: calendar) {
                forecasts.append(p)
            }
        }

        return HealthAnalysis(
            today: today,
            wellnessHistory: history.map { WellnessScorer.score(on: $0, context) },
            recoveryHistory: recovery,
            strainHistory: history.map { StrainEstimator.estimate(on: $0, context) },
            sleepScores: data.sleep.suffix(30).map {
                SleepAnalytics.score($0, goalHours: settings.goals.sleepHours, bedtimeVariability: context.bedtimeVariability(endingOn: $0.night))
            },
            baselines: baselines,
            deviations: deviations,
            insights: InsightEngine.insights(context, today: today, recovery: recovery.last ?? RecoveryEstimator.estimate(on: today, context), deviations: deviations),
            forecasts: forecasts,
            pattern: PatternFeatures.build(context, day: today).map { PatternRecognizer.recognize($0, demoData: data.origin == .simulated) },
            context: context)
    }

    public func widgetSnapshot(_ data: HealthDataset, settings: AppSettings) -> WidgetSnapshot {
        let goals = settings.shared.goals
        let t = todaySummary
        let progress = Stats.mean([t?[.steps].map { $0 / goals.steps }, t?[.activeEnergy].map { $0 / goals.activeEnergy },
                                   t?[.exerciseMinutes].map { $0 / goals.exerciseMinutes }].compactMap { $0 }.map { min($0, 1) })
        let next = ReminderPlanner.plan(settings.reminders, quiet: settings.quietHours)
            .sorted { ($0.hour, $0.minute) < ($1.hour, $1.minute) }
        let hour = Calendar.current.component(.hour, from: .now)
        let upcoming = next.first { $0.hour > hour } ?? next.first
        let snapshot = WidgetSnapshot(
            updated: .now, isDemo: data.origin == .simulated, wellness: wellness?.score, recovery: recovery?.score,
            heartRate: data.latest[.heartRate]?.value, heartRateDate: data.latest[.heartRate]?.start,
            steps: t?[.steps], stepGoal: goals.steps, sleepSeconds: lastSleep?.totalSleep, activityProgress: progress,
            weekSleepHours: context.sleep.suffix(7).map { $0.totalSleep / 3600 },
            weekWellness: wellnessHistory.suffix(7).compactMap(\.score),
            nextReminder: upcoming.map { "\($0.category.title) \($0.hour):\(String(format: "%02d", $0.minute))" })
        return snapshot.isDemo || settings.showRealValuesOnWidgets ? snapshot : snapshot.redacted()
    }
}
