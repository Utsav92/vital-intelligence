import SwiftUI
import VitalCore

public struct SleepScreen: View {
    @Environment(AppModel.self) private var model
    public init() {}
    public var body: some View {
        DataStateView { analysis in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let night = model.data.sleep.last {
                        let score = analysis.sleepScores.last
                        let isToday = night.night == analysis.today
                        Card(tint: .indigo) {
                            SectionTitle(isToday ? "Last night" : "Latest: \(night.night.formatted(.dateTime.month().day()))", origin: model.data.origin)
                            Text(MetricFormatter.duration(night.totalSleep)).font(.system(.largeTitle, design: .rounded, weight: .bold))
                            Text("\(night.sleepStart.formatted(date: .omitted, time: .shortened)) – \(night.sleepEnd.formatted(date: .omitted, time: .shortened))")
                            Text("Goal \(Int(model.settings.shared.goals.sleepHours.rounded()))h · in bed \(night.hasWakeData ? MetricFormatter.duration(night.timeInBed) : "not recorded")")
                                .font(.caption)
                            if let e = night.efficiency { Text("Efficiency \(Int((e * 100).rounded()))% · \(night.awakenings ?? 0) wake periods").font(.caption) }
                        }
                        Card(tint: .indigo) {
                            SectionTitle("Hypnogram")
                            Hypnogram(night)
                            if !night.hasStages { Note("No stage data recorded; showing duration only.") }
                            StageBreakdown(night)
                        }
                        if let score {
                            Card(tint: .indigo) {
                                SectionTitle("Sleep score", origin: .estimated)
                                Text(score.score.map { "\(Int($0.rounded())) of 100" } ?? "Unavailable").font(.title2.bold())
                                ScoreBreakdown(score, color: .indigo)
                            }
                        }
                    } else {
                        ContentUnavailableView("No sleep recorded", systemImage: "bed.double")
                    }
                    ForEach([7, 30], id: \.self) { days in
                        Card(tint: .indigo) {
                            SectionTitle("\(days)-night duration")
                            TrendChart(model.data.sleep.suffix(days).map { SeriesPoint($0.night, $0.totalSleep / 3600) }, color: .indigo,
                                       unit: "h", style: .bar, goal: model.settings.shared.goals.sleepHours)
                        }
                    }
                    Card(tint: .indigo) {
                        SectionTitle("Bedtime consistency")
                        ScheduleChart(Array(model.data.sleep.suffix(14)), wake: false)
                        SectionTitle("Wake-time consistency")
                        ScheduleChart(Array(model.data.sleep.suffix(14)), wake: true)
                    }
                    ForEach(analysis.insights.filter { $0.category == .sleep }) { InsightRow($0) }
                    Note("Stage estimates come from the recording device. This app does not diagnose sleep apnea, insomnia or other sleep disorders.")
                }
                .padding(.horizontal)
            }
        }
        .navigationTitle("Sleep")
    }
}

public struct ActivityScreen: View {
    @Environment(AppModel.self) private var model
    private static let metrics: [HealthMetric] = [.steps, .activeEnergy, .exerciseMinutes, .distance, .flights]
    public init() {}
    public var body: some View {
        DataStateView { analysis in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    let goals = model.settings.shared.goals
                    HStack {
                        Spacer()
                        GoalRings(day: analysis.todaySummary, goals: goals, size: Platform.isWatch ? 100 : 180)
                        Spacer()
                    }
                    Note("Outer to inner: active energy, exercise, steps. These are this app's goals; Apple's Activity rings are unchanged.")
                    ForEach(Self.metrics, id: \.self) { m in
                        NavigationLink { MetricDetailView(m) } label: { MetricCard(m) }.buttonStyle(.plain)
                    }
                    if let apple = model.appleActivity {
                        Card(tint: .green) {
                            SectionTitle("Apple Activity today", origin: .historical)
                            Text(apple).font(.subheadline)
                        }
                    }
                    Card(tint: .green) {
                        SectionTitle("This week")
                        let week = model.data.days.suffix(7)
                        ForEach(Self.metrics, id: \.self) { m in
                            let total = week.compactMap { $0[m] }
                            LabeledContent(m.title, value: total.isEmpty ? "—" : MetricFormatter.format(total.reduce(0, +), m, model.units).text)
                        }
                        TrendChart(model.data.series(.steps, last: 7), color: .green, unit: "steps", style: .bar, goal: goals.steps)
                    }
                    Card(tint: .green) {
                        SectionTitle("Monthly trend")
                        TrendChart(model.data.series(.exerciseMinutes, last: 30), color: .green, unit: "min", style: .bar, goal: goals.exerciseMinutes)
                    }
                    Card(tint: .green) {
                        SectionTitle("Goals")
                        GoalSteppers()
                    }
                    ForEach(analysis.insights.filter { $0.category == .activity }) { InsightRow($0) }
                }
                .padding(.horizontal)
            }
        }
        .navigationTitle("Activity")
    }
}

public struct GoalSteppers: View {
    @Environment(AppModel.self) private var model
    public init() {}
    public var body: some View {
        stepper("Steps", \.steps, 1000...30000, 500, "")
        stepper("Active energy", \.activeEnergy, 100...2000, 50, "kcal")
        stepper("Exercise", \.exerciseMinutes, 10...180, 5, "min")
        stepper("Sleep", \.sleepHours, 5...11, 0.5, "h")
    }
    private func stepper(_ title: String, _ key: WritableKeyPath<UserGoals, Double>, _ range: ClosedRange<Double>, _ step: Double, _ unit: String) -> some View {
        let value = model.settings.shared.goals[keyPath: key]
        return Stepper(value: Binding(get: { value }, set: { v in model.update { $0.shared.goals[keyPath: key] = v } }), in: range, step: step) {
            StepperLabel(title, "\(value.formatted()) \(unit)")
        }
        .accessibilityIdentifier("goal.\(title)")
    }
}

public struct WorkoutDetailView: View {
    @Environment(AppModel.self) private var model
    var workout: WorkoutSummary
    public init(_ workout: WorkoutSummary) { self.workout = workout }
    public var body: some View {
        List {
            if workout.isSimulated { Label("Simulated workout", systemImage: "testtube.2").foregroundStyle(.yellow) }
            LabeledContent("Date", value: workout.start.formatted(date: .abbreviated, time: .shortened))
            LabeledContent("Duration", value: MetricFormatter.clock(workout.duration))
            LabeledContent("Active energy", value: workout.activeEnergy.map { "\(Int($0)) kcal" } ?? "—")
            LabeledContent("Distance", value: MetricFormatter.format(workout.distance, .distance, model.units).text)
            LabeledContent("Average HR", value: workout.averageHeartRate.map { "\(Int($0)) bpm" } ?? "—")
            LabeledContent("Max HR", value: workout.maxHeartRate.map { "\(Int($0)) bpm" } ?? "—")
            if !workout.heartRateTimeline.isEmpty {
                Section("Intensity timeline") {
                    HeartTimeline(workout.heartRateTimeline.enumerated().map { (Double($0.offset), $0.element) }, zones: model.settings.shared.zones)
                }
            }
            if workout.zoneSeconds.reduce(0, +) > 0 {
                Section("Heart rate zones") {
                    ZoneBars(workout.zoneSeconds)
                    Note(model.settings.shared.zones.sourceDescription)
                }
            }
        }
        .navigationTitle(workout.kind.title)
    }
}
