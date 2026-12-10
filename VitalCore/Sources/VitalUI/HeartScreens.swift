import SwiftUI
import VitalCore

public struct HeartScreen: View {
    @Environment(AppModel.self) private var model
    public init() {}
    public var body: some View {
        DataStateView { analysis in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    let today = analysis.todaySummary
                    MetricCard(.heartRate)
                    Card(tint: .red) {
                        SectionTitle("Today's range", origin: today?.heartRateMin == nil ? .unavailable : model.data.origin)
                        Text(today?.heartRateMin.map { "\(Int($0)) – \(Int(today?.heartRateMax ?? $0)) bpm" } ?? "No heart rate recorded today")
                            .font(.title3.bold())
                        if !model.data.todayHeartRate.isEmpty {
                            let start = analysis.today
                            HeartTimeline(model.data.todayHeartRate.map { ($0.start.timeIntervalSince(start) / 3600, $0.value) })
                            Note("Hours since midnight")
                        }
                    }
                    link(.restingHeartRate, days: 7, "7-day resting heart rate")
                    link(.restingHeartRate, days: 30, "30-day resting heart rate")
                    link(.hrvSDNN, days: 30, "30-day HRV")
                    link(.vo2Max, days: 90, "Cardio fitness, 90 days")
                    MetricCard(.walkingHeartRate)
                    MetricCard(.heartRateRecovery)
                    if let w = model.data.workouts.first, let avg = w.averageHeartRate {
                        Card(tint: .red) {
                            SectionTitle("Exercise heart rate")
                            Text("\(w.kind.title): average \(Int(avg)), peak \(w.maxHeartRate.map { "\(Int($0))" } ?? "—") bpm")
                        }
                    }
                    ForEach(analysis.insights.filter { $0.category == .heart }) { InsightRow($0) }
                    NavigationLink { HRVScreen() } label: { Label("HRV analysis", systemImage: "waveform.path.ecg") }
                    NavigationLink { ECGScreen() } label: { Label("ECG recordings", systemImage: "waveform.path.ecg.rectangle") }
                    Note("Differences from your baseline are descriptive. They are not a diagnosis or an emergency signal.")
                }
                .padding(.horizontal)
            }
        }
        .navigationTitle("Heart")
    }

    private func link(_ metric: HealthMetric, days: Int, _ title: String) -> some View {
        NavigationLink { MetricDetailView(metric) } label: {
            Card(tint: .red) {
                SectionTitle(title)
                let base = model.analysis?.baselines[metric]
                TrendChart(model.data.series(metric, last: days), color: .red, unit: metric.canonicalUnit,
                           baseline: base?.isReliable == true ? base?.band : nil, showAverage: days > 7)
            }
        }
        .buttonStyle(.plain)
    }
}

public struct HRVScreen: View {
    @Environment(AppModel.self) private var model
    public init() {}
    public var body: some View {
        DataStateView { analysis in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    MetricCard(.hrvSDNN)
                    let values = model.data.days.map { $0[.hrvSDNN] }
                    let dates = model.data.days.map(\.day)
                    ForEach([7, 30], id: \.self) { window in
                        Card(tint: .red) {
                            SectionTitle("\(window)-day rolling average")
                            let rolled = Stats.rollingMean(values, window: window, minCount: max(3, window / 3))
                            TrendChart(zip(dates, rolled).suffix(60).compactMap { d, v in v.map { SeriesPoint(d, $0) } }, color: .red, unit: "ms")
                        }
                    }
                    Card(tint: .red) {
                        SectionTitle("Baseline")
                        if let b = analysis.baselines[.hrvSDNN], b.isReliable {
                            Text("Usual: \(Int(b.median)) ms (about \(Int(b.band.lowerBound))–\(Int(b.band.upperBound)))")
                            if let latest = analysis.todaySummary?[.hrvSDNN] {
                                Text("Today: \(Int(latest)) ms, \(Int(((latest / b.median - 1) * 100).rounded()))% from baseline")
                            } else { Text("No HRV recorded today") }
                        } else {
                            Text("There is not enough information to establish a reliable baseline.")
                        }
                    }
                    Card(tint: .red) {
                        SectionTitle("Sampling, last 30 days")
                        let month = model.data.days.suffix(30)
                        let withData = month.filter { $0[.hrvSDNN] != nil }
                        Text("\(withData.count) of \(month.count) days have samples")
                        if model.isDemo {
                            Text("\(month.reduce(0) { $0 + ($1.sampleCounts[.hrvSDNN] ?? 0) }) samples in total")
                        }
                        Note("SDNN is sampled occasionally and at varying times, so day-to-day values are noisy. RMSSD is not shown because beat-to-beat intervals are not read.")
                    }
                    Card(tint: .red) {
                        SectionTitle("Distribution, 90 days")
                        Histogram(values.compactMap { $0 }, color: .red, unit: "ms")
                    }
                    Card(tint: .red) {
                        SectionTitle("Related patterns")
                        correlation("Previous night's sleep", model.data.days.map { d in
                            (d[.hrvSDNN], model.data.sleep.first { $0.night == d.day }.map { $0.totalSleep })
                        })
                        correlation("Previous day's exercise", model.data.days.indices.dropFirst().map {
                            (model.data.days[$0][.hrvSDNN], model.data.days[$0 - 1][.exerciseMinutes])
                        })
                        Note("Correlation in your own history. It does not show cause.")
                    }
                    Note(MetricDetailView.explanation(.hrvSDNN) ?? "")
                }
                .padding(.horizontal)
            }
        }
        .navigationTitle("HRV")
    }

    private func correlation(_ title: String, _ pairs: [(Double?, Double?)]) -> some View {
        let both = pairs.compactMap { a, b in a.flatMap { x in b.map { (x, $0) } } }
        let r = Stats.pearson(both.map(\.0), both.map(\.1))
        let word = r.map { abs($0) < 0.2 ? "little relationship" : abs($0) < 0.5 ? ($0 > 0 ? "modest positive" : "modest negative") : ($0 > 0 ? "clear positive" : "clear negative") }
        return Text("\(title): \(word ?? "not enough data")\(r.map { String(format: " (r = %.2f)", $0) } ?? "")").font(.subheadline)
    }
}

public struct ECGScreen: View {
    @Environment(AppModel.self) private var model
    public init() {}
    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if model.data.ecg.isEmpty {
                    ContentUnavailableView("No ECG recordings", systemImage: "waveform.path.ecg",
                                           description: Text("Recordings made with the ECG app appear here if you allow access."))
                }
                ForEach(model.data.ecg) { ecg in
                    Card(tint: .red) {
                        SectionTitle(ecg.date.formatted(date: .abbreviated, time: .shortened), origin: ecg.isSynthetic ? .simulated : .historical)
                        if ecg.isSynthetic { Text("Synthetic waveform for demonstration. Not a recording of anyone.").font(.caption.bold()).foregroundStyle(.yellow) }
                        ECGChart(ecg)
                        LabeledContent("Duration", value: MetricFormatter.clock(ecg.duration))
                        LabeledContent("Average HR", value: ecg.averageHeartRate.map { "\(Int($0)) bpm" } ?? "—")
                        LabeledContent("Sampling", value: "\(Int(ecg.samplingFrequency)) Hz")
                        LabeledContent("Source", value: ecg.source)
                        LabeledContent("Source classification", value: ecg.sourceClassification)
                    }
                    .font(.caption)
                }
                Note("Educational display only. This app does not interpret ECGs or detect arrhythmia or heart attack. Classifications shown are the source's, unchanged. Talk to a clinician about concerns.")
            }
            .padding(.horizontal)
        }
        .navigationTitle("ECG")
    }
}

public struct RespiratoryScreen: View {
    @Environment(AppModel.self) private var model
    public init() {}
    public var body: some View {
        DataStateView { _ in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach([HealthMetric.respiratoryRate, .oxygenSaturation], id: \.self) { m in
                        MetricCard(m)
                        ForEach([7, 30], id: \.self) { days in
                            Card(tint: .blue) {
                                SectionTitle("\(m.title), \(days) days")
                                TrendChart(model.data.series(m, last: days), color: .blue, unit: m.canonicalUnit, showAverage: days > 7)
                                let list = model.data.days.suffix(days)
                                Note("Data on \(list.filter { $0[m] != nil }.count) of \(days) days.")
                            }
                        }
                    }
                    Note("Respiratory rate is the night-time value recorded during sleep. Oxygen readings are occasional, depend on device and region, and are never estimated from other sensors. Not for diagnosing respiratory conditions.")
                    if !model.data.sourceNames.isEmpty { Note("Sources: \(model.data.sourceNames.joined(separator: ", "))") }
                }
                .padding(.horizontal)
            }
        }
        .navigationTitle("Respiratory")
    }
}
