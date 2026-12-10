import Charts
import SwiftUI
import VitalCore

public struct SeriesPoint: Identifiable, Hashable, Sendable {
    public var date: Date
    public var value: Double
    public var id: Date { date }
    public init(_ date: Date, _ value: Double) {
        self.date = date
        self.value = value
    }
}

public enum ChartStyle: Sendable { case line, area, bar }

/// Daily series with optional baseline band, 7-day average and touch selection.
public struct TrendChart: View {
    var points: [SeriesPoint]
    var color: Color
    var unit: String
    var style: ChartStyle
    var baseline: ClosedRange<Double>?
    var goal: Double?
    var showAverage: Bool
    var compact: Bool
    @State private var selected: Date?

    public init(_ points: [SeriesPoint], color: Color, unit: String = "", style: ChartStyle = .line,
                baseline: ClosedRange<Double>? = nil, goal: Double? = nil, showAverage: Bool = false, compact: Bool = false) {
        self.points = points
        self.color = color
        self.unit = unit
        self.style = style
        self.baseline = baseline
        self.goal = goal
        self.showAverage = showAverage
        self.compact = compact
    }

    private var average: [SeriesPoint] {
        let means = Stats.rollingMean(points.map { Optional($0.value) }, window: 7, minCount: 3)
        return zip(points, means).compactMap { p, m in m.map { SeriesPoint(p.date, $0) } }
    }

    private var selectedPoint: SeriesPoint? {
        guard let selected else { return nil }
        return points.min { abs($0.date.timeIntervalSince(selected)) < abs($1.date.timeIntervalSince(selected)) }
    }

    private var domain: ClosedRange<Double> {
        var all = points.map(\.value)
        if let baseline { all += [baseline.lowerBound, baseline.upperBound] }
        if let goal { all.append(goal) }
        let hi = all.max() ?? 1, lo = style == .bar ? 0 : (all.min() ?? 0)
        let pad = max((hi - lo) * 0.12, 1)
        return (style == .bar ? 0 : lo - pad)...(hi + pad)
    }

    public var body: some View {
        if points.isEmpty {
            Text("No data in this range").font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: compact ? 30 : 80)
        } else {
            VStack(alignment: .leading, spacing: 4) {
                if !compact {
                    Text((selectedPoint ?? points.last).map {
                        "\($0.date.formatted(.dateTime.month().day())): \($0.value.formatted(.number.precision(.fractionLength(0...1)))) \(unit)"
                    } ?? "")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("chartReadout")
                }
                chart
                if !compact && (baseline != nil || showAverage || goal != nil) {
                    HStack(spacing: 10) {
                        if baseline != nil { legend("Usual range", color.opacity(0.25)) }
                        if showAverage { legend("7-day average", .primary) }
                        if goal != nil { legend("Goal (dashed)", .secondary) }
                    }
                }
            }
        }
    }

    private func legend(_ text: String, _ c: Color) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 2).fill(c).frame(width: 10, height: 6)
            Text(text).font(.caption2).foregroundStyle(.secondary)
        }
    }

    private var chart: some View {
        Chart {
            if let baseline, let first = points.first, let last = points.last {
                RectangleMark(xStart: .value("Start", first.date), xEnd: .value("End", last.date),
                              yStart: .value("Low", baseline.lowerBound), yEnd: .value("High", baseline.upperBound))
                    .foregroundStyle(color.opacity(0.15))
                    .accessibilityHidden(true)
            }
            ForEach(points) { p in
                switch style {
                case .bar:
                    BarMark(x: .value("Day", p.date, unit: .day), y: .value(unit, p.value)).foregroundStyle(color.gradient)
                case .area:
                    AreaMark(x: .value("Day", p.date), yStart: .value("Floor", domain.lowerBound), yEnd: .value(unit, p.value))
                        .foregroundStyle(color.opacity(0.25).gradient)
                    LineMark(x: .value("Day", p.date), y: .value(unit, p.value)).foregroundStyle(color)
                case .line:
                    LineMark(x: .value("Day", p.date), y: .value(unit, p.value), series: .value("Series", "Daily")).foregroundStyle(color)
                    if points.count <= 31 && !compact {
                        PointMark(x: .value("Day", p.date), y: .value(unit, p.value)).foregroundStyle(color).symbolSize(18)
                    }
                }
            }
            if showAverage {
                ForEach(average) { p in
                    LineMark(x: .value("Day", p.date), y: .value("Average", p.value), series: .value("Series", "Average"))
                        .foregroundStyle(.primary.opacity(0.7))
                        .lineStyle(StrokeStyle(lineWidth: 1.5))
                }
            }
            if let goal {
                RuleMark(y: .value("Goal", goal)).foregroundStyle(.secondary).lineStyle(StrokeStyle(dash: [4, 3]))
            }
            if let s = selectedPoint, !compact {
                RuleMark(x: .value("Selected", s.date)).foregroundStyle(.primary.opacity(0.4))
            }
        }
        .chartYScale(domain: domain)
        .chartXAxis(compact ? .hidden : .automatic)
        .chartYAxis(compact ? .hidden : .automatic)
        .modifier(ChartSelection(selected: $selected, enabled: !compact))
        .frame(height: compact ? 34 : Platform.isWatch ? 90 : 170)
    }
}

public struct Hypnogram: View {
    var session: SleepSession
    public init(_ session: SleepSession) { self.session = session }
    private var rows: [SleepStage] { session.hasStages ? [.awake, .rem, .core, .deep] : [.awake, .asleep] }

    public var body: some View {
        Chart(session.segments.filter { rows.contains($0.stage) }, id: \.self) { s in
            BarMark(xStart: .value("Start", s.start), xEnd: .value("End", s.end), y: .value("Stage", s.stage.title), height: .ratio(0.7))
                .foregroundStyle(s.stage.color)
                .cornerRadius(3)
        }
        .chartYScale(domain: rows.map(\.title))
        .chartXAxis {
            AxisMarks(values: .stride(by: .hour, count: Platform.isWatch ? 3 : 2)) {
                AxisGridLine()
                AxisValueLabel(format: .dateTime.hour())
            }
        }
        .frame(height: Platform.isWatch ? 100 : 180)
        .accessibilityLabel("Sleep stage timeline")
        .accessibilityIdentifier("hypnogram")
    }
}

public struct StageBreakdown: View {
    var session: SleepSession
    public init(_ session: SleepSession) { self.session = session }
    public var body: some View {
        VStack(spacing: 6) {
            ForEach([SleepStage.awake, .rem, .core, .deep, .asleep], id: \.self) { stage in
                let d = session.duration(of: stage)
                if d > 0 {
                    HStack {
                        Circle().fill(stage.color).frame(width: 8, height: 8)
                        Text(stage.title)
                        Spacer()
                        Text(MetricFormatter.duration(d)).monospacedDigit()
                    }
                    .font(.subheadline)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

/// Bedtime or wake time per night, as minutes from midnight.
public struct ScheduleChart: View {
    var sessions: [SleepSession]
    var wake: Bool
    public init(_ sessions: [SleepSession], wake: Bool) {
        self.sessions = sessions
        self.wake = wake
    }
    public var body: some View {
        Chart(sessions) { s in
            PointMark(x: .value("Night", s.night, unit: .day),
                      y: .value("Time", SleepAnalytics.minutesFromMidnight(wake ? s.sleepEnd : s.sleepStart, night: s.night)))
                .foregroundStyle(wake ? Color.orange : .indigo)
        }
        .chartYScale(domain: .automatic(includesZero: false))
        .chartYAxis {
            AxisMarks { value in
                AxisGridLine()
                AxisValueLabel {
                    if let m = value.as(Double.self) {
                        let total = (Int(m) % 1440 + 1440) % 1440
                        Text(String(format: "%02d:%02d", total / 60, total % 60))
                    }
                }
            }
        }
        .frame(height: Platform.isWatch ? 80 : 130)
        .accessibilityLabel(wake ? "Wake time consistency" : "Bedtime consistency")
    }
}

public struct HeartTimeline: View {
    var values: [(Double, Double)]
    var zones: HeartRateZones?
    /// `values` are (seconds or fraction of day, bpm) pairs.
    public init(_ values: [(Double, Double)], zones: HeartRateZones? = nil) {
        self.values = values
        self.zones = zones
    }
    public var body: some View {
        Chart {
            ForEach(Array(values.enumerated()), id: \.offset) { _, v in
                LineMark(x: .value("Time", v.0), y: .value("bpm", v.1)).foregroundStyle(.red)
            }
            if let zones {
                ForEach(Array(zones.lowerBounds.enumerated()), id: \.offset) { i, bound in
                    if bound <= (values.map(\.1).max() ?? 0) {
                        RuleMark(y: .value("Zone", bound))
                            .foregroundStyle(.secondary.opacity(0.4))
                            .annotation(position: .overlay, alignment: .leading) { Text("Z\(i + 1)").font(.system(size: 8)).foregroundStyle(.secondary) }
                    }
                }
            }
        }
        .chartYScale(domain: .automatic(includesZero: false))
        .frame(height: Platform.isWatch ? 70 : 150)
    }
}

public struct ZoneBars: View {
    var seconds: [Double]
    public init(_ seconds: [Double]) { self.seconds = seconds }
    public var body: some View {
        let total = max(seconds.reduce(0, +), 1)
        VStack(spacing: 3) {
            ForEach(Array(seconds.enumerated()), id: \.offset) { i, s in
                HStack(spacing: 6) {
                    Text("Z\(i + 1)").font(.caption2.monospaced()).frame(width: 20, alignment: .leading)
                    ProgressView(value: s / total).tint([Color.blue, .green, .yellow, .orange, .red][min(i, 4)])
                    Text(MetricFormatter.clock(s)).font(.caption2.monospacedDigit())
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Zone \(i + 1), \(HeartRateZones.names[min(i, 4)]): \(MetricFormatter.duration(s))")
            }
        }
    }
}

public struct Histogram: View {
    var values: [Double]
    var color: Color
    var unit: String
    public init(_ values: [Double], color: Color, unit: String) {
        self.values = values
        self.color = color
        self.unit = unit
    }
    public var body: some View {
        let lo = values.min() ?? 0, hi = values.max() ?? 1
        let width = max((hi - lo) / 10, 1)
        let bins = Dictionary(grouping: values) { Int(($0 - lo) / width) }.map { (lo + Double($0.key) * width, $0.value.count) }.sorted { $0.0 < $1.0 }
        Chart(bins, id: \.0) { bin in
            BarMark(xStart: .value(unit, bin.0), xEnd: .value(unit, bin.0 + width * 0.9), y: .value("Days", bin.1)).foregroundStyle(color)
        }
        .chartXScale(domain: lo...(hi + width))
        .chartXAxisLabel(unit)
        .chartYAxisLabel("Days")
        .frame(height: Platform.isWatch ? 70 : 130)
    }
}

public struct ECGChart: View {
    var recording: ECGRecording
    var seconds: Double
    public init(_ recording: ECGRecording, seconds: Double = 6) {
        self.recording = recording
        self.seconds = seconds
    }
    public var body: some View {
        let count = min(recording.millivolts.count, Int(seconds * recording.samplingFrequency))
        let step = max(1, count / 900)
        Chart(Array(stride(from: 0, to: count, by: step)), id: \.self) { i in
            LineMark(x: .value("Seconds", Double(i) / recording.samplingFrequency), y: .value("mV", recording.millivolts[i]))
                .foregroundStyle(.red)
                .lineStyle(StrokeStyle(lineWidth: 1.2))
        }
        .chartXAxisLabel("seconds")
        .chartYAxisLabel("mV")
        .frame(height: Platform.isWatch ? 90 : 200)
        .accessibilityLabel(recording.isSynthetic ? "Synthetic ECG waveform" : "ECG waveform")
    }
}

/// Touch selection on full-size iPhone charts only; sparklines must let taps reach their card.
private struct ChartSelection: ViewModifier {
    @Binding var selected: Date?
    var enabled: Bool
    func body(content: Content) -> some View {
        #if os(iOS)
        if enabled { content.chartXSelection(value: $selected) } else { content.allowsHitTesting(false) }
        #else
        content
        #endif
    }
}
