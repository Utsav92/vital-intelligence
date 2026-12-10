import SwiftUI
import VitalCore

public extension HealthDataset {
    func series(_ metric: HealthMetric, last: Int = 90, units: UnitSystem = .metric) -> [SeriesPoint] {
        days.suffix(last).compactMap { d in d[metric].map { SeriesPoint(d.day, MetricFormatter.convert($0, metric, units).0) } }
    }
}

public struct MetricReading {
    public var value: DisplayValue
    public var date: Date?
    public var origin: DataOrigin
}

public extension AppModel {
    /// Headline value for a metric: today's total for sums, otherwise the latest sample.
    func reading(_ metric: HealthMetric) -> MetricReading {
        var raw: Double?
        var date: Date?
        if metric.aggregation == .sum {
            raw = data.days.last?[metric]
            if raw != nil { date = data.loadedAt }
        } else if let s = data.latest[metric] {
            raw = s.value
            date = s.start
        }
        let origin: DataOrigin = raw == nil ? .unavailable : isDemo ? .simulated
            : (date.map { Date.now.timeIntervalSince($0) < 600 } ?? false) ? .live : .historical
        return MetricReading(value: MetricFormatter.format(raw, metric, units), date: date, origin: origin)
    }
}

public func relativeStamp(_ date: Date?, now: Date) -> String {
    guard let date else { return "No recent sample" }
    let calendar = Calendar.current
    let time = date.formatted(date: .omitted, time: .shortened)
    if calendar.isDate(date, inSameDayAs: now) { return "Today \(time)" }
    return date.formatted(.dateTime.month(.abbreviated).day()) + " " + time
}

public struct MetricCard: View {
    @Environment(AppModel.self) private var model
    var metric: HealthMetric
    public init(_ metric: HealthMetric) { self.metric = metric }

    public var body: some View {
        let reading = model.reading(metric)
        Card(tint: metric.category.color) {
            HStack(spacing: 4) {
                Image(systemName: metric.symbol).foregroundStyle(metric.category.color)
                Text(metric.title).font(.caption.weight(.semibold)).lineLimit(1)
                Spacer(minLength: 2)
                OriginTag(reading.origin)
            }
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(reading.value.number).font(.system(.title2, design: .rounded, weight: .bold)).lineLimit(1).minimumScaleFactor(0.6)
                Text(reading.value.unit).font(.caption2).foregroundStyle(.secondary)
            }
            TrendChart(model.data.series(metric, last: 14, units: model.units), color: metric.category.color, compact: true)
            Text(relativeStamp(reading.date, now: model.data.loadedAt)).font(.caption2).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("metric.\(metric.rawValue)")
    }
}

public struct MetricDetailView: View {
    @Environment(AppModel.self) private var model
    var metric: HealthMetric
    @State private var range = 30
    public init(_ metric: HealthMetric) { self.metric = metric }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                let reading = model.reading(metric)
                HStack(alignment: .firstTextBaseline) {
                    Text(reading.value.number).font(.system(Platform.isWatch ? .title : .largeTitle, design: .rounded, weight: .bold))
                    Text(reading.value.unit).foregroundStyle(.secondary)
                    Spacer()
                    OriginTag(reading.origin)
                }
                Text(relativeStamp(reading.date, now: model.data.loadedAt)).font(.caption).foregroundStyle(.secondary)

                Picker("Range", selection: $range) {
                    Text("7D").tag(7)
                    Text("30D").tag(30)
                    Text("90D").tag(90)
                }
                .modifier(SegmentedOnPhone())
                .accessibilityIdentifier("rangePicker")

                let points = model.data.series(metric, last: range, units: model.units)
                let base = model.analysis?.baselines[metric]
                let band: ClosedRange<Double>? = base.flatMap { b in
                    guard b.isReliable, metric.aggregation != .sum else { return nil }
                    let lo = MetricFormatter.convert(b.band.lowerBound, metric, model.units).0
                    let hi = MetricFormatter.convert(b.band.upperBound, metric, model.units).0
                    return lo...hi
                }
                TrendChart(points, color: metric.category.color, unit: MetricFormatter.convert(0, metric, model.units).1,
                           style: metric.aggregation == .sum ? .bar : .line, baseline: band, showAverage: range > 7)

                let values = points.map(\.value)
                Card(tint: metric.category.color) {
                    row("Average", Stats.mean(values))
                    row("Median", Stats.median(values))
                    row("Lowest", values.min())
                    row("Highest", values.max())
                    if let base {
                        row(base.isReliable ? "Personal baseline" : "Early baseline", MetricFormatter.convert(base.median, metric, model.units).0)
                        if !base.isReliable { Note("Not enough information for a reliable baseline yet (\(base.observedDays) of \(PersonalBaseline.minimumDays) days).") }
                    }
                    Text("\(values.count) of \(range) days have data").font(.caption2).foregroundStyle(.secondary)
                }
                if !model.data.sourceNames.isEmpty { Note("Sources: \(model.data.sourceNames.joined(separator: ", "))") }
                if let text = Self.explanation(metric) { Note(text) }
            }
            .padding(.horizontal)
        }
        .navigationTitle(metric.title)
    }

    private func row(_ label: String, _ v: Double?) -> some View {
        HStack {
            Text(label)
            Spacer()
            Text(v.map { $0.formatted(.number.precision(.fractionLength(0...1))) } ?? "—").monospacedDigit()
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }

    public static func explanation(_ metric: HealthMetric) -> String? {
        switch metric {
        case .hrvSDNN:
            "HRV (SDNN) describes variation in the time between heartbeats over a short window. Sleep, exercise, alcohol, illness, stress, age, breathing and measurement conditions all affect it. Apple Watch samples it only occasionally, so single readings are not definitive and this is not a measure of psychological stress."
        case .restingHeartRate: "Resting heart rate is estimated by Apple Watch from periods of inactivity. Compare it with your own history rather than with other people."
        case .oxygenSaturation: "Blood oxygen is measured only occasionally and only on supported watches and regions. It is not continuous monitoring and is not for medical use."
        case .systolicPressure, .diastolicPressure: "Apple Watch does not measure blood pressure. These values appear only if a cuff or you recorded them."
        case .bloodGlucose: "Apple Watch does not measure blood glucose. These values appear only if another device or you recorded them."
        case .wristTemperature: "Sleeping wrist temperature is best read as a change from your usual value, not as body temperature."
        case .vo2Max: "Cardio fitness is an estimate of VO₂ max made during outdoor walks, runs and hikes."
        case .respiratoryRate: "Breaths per minute, recorded during sleep."
        default: nil
        }
    }
}

struct SegmentedOnPhone: ViewModifier {
    func body(content: Content) -> some View {
        #if os(watchOS)
        content.frame(height: 50)
        #else
        content.pickerStyle(.segmented)
        #endif
    }
}
