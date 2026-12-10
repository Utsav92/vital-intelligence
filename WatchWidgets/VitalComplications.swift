import AppIntents
import SwiftUI
import VitalCore
import WidgetKit

enum ComplicationMetric: String, AppEnum {
    case wellness, recovery, heartRate, steps, sleep, activity, reminder
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Metric"
    static let caseDisplayRepresentations: [ComplicationMetric: DisplayRepresentation] = [
        .wellness: "Wellness score", .recovery: "Recovery", .heartRate: "Heart rate", .steps: "Steps",
        .sleep: "Sleep", .activity: "Activity progress", .reminder: "Next reminder",
    ]
    var title: String {
        switch self {
        case .wellness: "Wellness"
        case .recovery: "Recovery"
        case .heartRate: "Heart"
        case .steps: "Steps"
        case .sleep: "Sleep"
        case .activity: "Activity"
        case .reminder: "Reminder"
        }
    }
    var symbol: String {
        switch self {
        case .wellness: "sparkles"
        case .recovery: "arrow.clockwise.heart"
        case .heartRate: "heart.fill"
        case .steps: "shoeprints.fill"
        case .sleep: "bed.double.fill"
        case .activity: "figure.walk"
        case .reminder: "bell"
        }
    }

    /// Text and gauge fraction; "—" when missing or hidden.
    func value(_ s: WidgetSnapshot?) -> (String, Double?) {
        guard let s else { return ("—", nil) }
        if self == .reminder { return (s.nextReminder ?? "None", nil) }
        if s.valuesHidden { return ("•••", nil) }
        switch self {
        case .wellness: return (s.wellness.map { "\(Int($0))" } ?? "—", s.wellness.map { $0 / 100 })
        case .recovery: return (s.recovery.map { "\(Int($0))" } ?? "—", s.recovery.map { $0 / 100 })
        case .heartRate: return (s.heartRate.map { "\(Int($0))" } ?? "—", nil)
        case .steps: return (s.steps.map { $0 >= 1000 ? String(format: "%.1fk", $0 / 1000) : "\(Int($0))" } ?? "—", s.steps.map { min($0 / s.stepGoal, 1) })
        case .sleep: return (s.sleepSeconds.map { String(format: "%.1fh", $0 / 3600) } ?? "—", s.sleepSeconds.map { min($0 / 28800, 1) })
        case .activity: return (s.activityProgress.map { "\(Int($0 * 100))%" } ?? "—", s.activityProgress)
        case .reminder: return ("—", nil)
        }
    }
}

struct ComplicationIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Vital Complication"
    @Parameter(title: "Metric", default: .wellness) var metric: ComplicationMetric
    init() {}
    init(_ metric: ComplicationMetric) { self.metric = metric }
}

struct ComplicationEntry: TimelineEntry {
    let date: Date
    let metric: ComplicationMetric
    let snapshot: WidgetSnapshot?
}

struct ComplicationProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> ComplicationEntry {
        ComplicationEntry(date: .now, metric: .wellness, snapshot: WidgetSnapshot(isDemo: true, wellness: 72))
    }
    func snapshot(for configuration: ComplicationIntent, in context: Context) async -> ComplicationEntry { entry(configuration.metric) }
    func timeline(for configuration: ComplicationIntent, in context: Context) async -> Timeline<ComplicationEntry> {
        Timeline(entries: [entry(configuration.metric)], policy: .after(.now.addingTimeInterval(3600)))
    }
    func recommendations() -> [AppIntentRecommendation<ComplicationIntent>] {
        ComplicationMetric.allCases.map { AppIntentRecommendation(intent: ComplicationIntent($0), description: $0.title) }
    }
    private func entry(_ metric: ComplicationMetric) -> ComplicationEntry {
        ComplicationEntry(date: .now, metric: metric, snapshot: WidgetSnapshot.read(from: SettingsStore().defaults))
    }
}

extension ComplicationMetric: CaseIterable {}

struct ComplicationView: View {
    @Environment(\.widgetFamily) private var family
    var entry: ComplicationEntry

    var body: some View {
        let (text, fraction) = entry.metric.value(entry.snapshot)
        let demo = entry.snapshot?.isDemo == true ? "Demo " : ""
        Group {
            switch family {
            case .accessoryCircular:
                if let fraction {
                    Gauge(value: fraction) { Image(systemName: entry.metric.symbol) } currentValueLabel: { Text(text) }
                        .gaugeStyle(.accessoryCircular)
                } else {
                    VStack {
                        Image(systemName: entry.metric.symbol)
                        Text(text).font(.headline).minimumScaleFactor(0.5)
                    }
                }
            case .accessoryRectangular:
                VStack(alignment: .leading) {
                    Label("\(demo)\(entry.metric.title)", systemImage: entry.metric.symbol).font(.caption)
                    Text(text).font(.title3.bold()).minimumScaleFactor(0.6)
                    if let updated = entry.snapshot?.updated { Text("As of \(updated, style: .time)").font(.caption2) }
                }
            case .accessoryInline:
                Label("\(demo)\(entry.metric.title) \(text)", systemImage: entry.metric.symbol)
            default:
                Text(text).font(.title3.bold()).widgetLabel("\(demo)\(entry.metric.title)")
            }
        }
        .privacySensitive(entry.metric != .reminder)
        .containerBackground(.clear, for: .widget)
    }
}

@main
struct VitalComplication: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "complication", intent: ComplicationIntent.self, provider: ComplicationProvider()) {
            ComplicationView(entry: $0)
        }
        .configurationDisplayName("Vital Intelligence")
        .description("A wellness value from your last app refresh.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner])
    }
}
