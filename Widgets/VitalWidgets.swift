import SwiftUI
import VitalCore
import VitalUI
import WidgetKit

struct SnapshotEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
}

struct SnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry {
        SnapshotEntry(date: .now, snapshot: WidgetSnapshot(isDemo: true, wellness: 72, recovery: 68, steps: 6400, sleepSeconds: 27000,
                                                          activityProgress: 0.7, weekSleepHours: [7, 6.5, 8, 7.2, 6, 7.8, 7.5],
                                                          weekWellness: [70, 66, 74, 71, 65, 78, 72]))
    }
    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : current())
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        // The app reloads timelines after it recalculates. This is only a fallback; WidgetKit controls the real cadence.
        completion(Timeline(entries: [current()], policy: .after(.now.addingTimeInterval(3600))))
    }
    private func current() -> SnapshotEntry {
        SnapshotEntry(date: .now, snapshot: WidgetSnapshot.read(from: SettingsStore().defaults))
    }
}

struct WidgetFrame<Content: View>: View {
    var title: String
    var entry: SnapshotEntry
    @ViewBuilder var content: (WidgetSnapshot) -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.caption.bold())
                Spacer()
                if entry.snapshot?.isDemo == true {
                    Text("DEMO").font(.system(size: 8, weight: .bold)).padding(.horizontal, 4).background(.yellow, in: Capsule()).foregroundStyle(.black)
                }
            }
            if let s = entry.snapshot {
                if s.valuesHidden {
                    Label("Values hidden", systemImage: "lock.fill").font(.caption).foregroundStyle(.secondary)
                    Note("Enable in app Settings")
                } else {
                    content(s).privacySensitive()
                    Spacer(minLength: 0)
                    Text("Updated \(s.updated, style: .time)").font(.system(size: 9)).foregroundStyle(.secondary)
                }
            } else {
                Text("Open the app to set up").font(.caption)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .containerBackground(.fill.tertiary, for: .widget)
    }
}

func number(_ v: Double?) -> String { v.map { "\(Int($0.rounded()))" } ?? "—" }

struct SummaryWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "summary", provider: SnapshotProvider()) { entry in
            WidgetFrame(title: "Today", entry: entry) { s in
                HStack {
                    ScoreRing("Wellness", score: s.wellness, color: .mint, size: 56)
                    ScoreRing("Recovery", score: s.recovery, color: .teal, size: 56)
                }
            }
        }
        .configurationDisplayName("Daily Summary")
        .description("Wellness and recovery estimates.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct ActivityWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "activity", provider: SnapshotProvider()) { entry in
            WidgetFrame(title: "Activity", entry: entry) { s in
                HStack {
                    Ring(progress: s.activityProgress ?? 0, color: .green, lineWidth: 8).frame(width: 52, height: 52)
                    VStack(alignment: .leading) {
                        Text(number(s.steps)).font(.title2.bold())
                        Text("of \(number(s.stepGoal)) steps").font(.caption2)
                    }
                }
            }
        }
        .configurationDisplayName("Activity Progress")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct Bars: View {
    var values: [Double]
    var maximum: Double
    var color: Color
    var body: some View {
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(Array(values.enumerated()), id: \.offset) { _, v in
                RoundedRectangle(cornerRadius: 2).fill(color).frame(height: max(3, 54 * min(v / maximum, 1)))
            }
        }
        .frame(height: 54, alignment: .bottom)
    }
}

struct SleepWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "sleep", provider: SnapshotProvider()) { entry in
            WidgetFrame(title: "Sleep", entry: entry) { s in
                Text(MetricFormatter.duration(s.sleepSeconds)).font(.title3.bold())
                Bars(values: s.weekSleepHours, maximum: 10, color: .indigo)
            }
        }
        .configurationDisplayName("Sleep Trend")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct RecoveryWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "recovery", provider: SnapshotProvider()) { entry in
            WidgetFrame(title: "Recovery", entry: entry) { s in
                ScoreRing("Estimate", score: s.recovery, color: .teal, size: 70).frame(maxWidth: .infinity)
            }
        }
        .configurationDisplayName("Recovery Overview")
        .supportedFamilies([.systemSmall])
    }
}

struct WeeklyWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "weekly", provider: SnapshotProvider()) { entry in
            WidgetFrame(title: "This week", entry: entry) { s in
                Text("Average wellness \(number(Stats.mean(s.weekWellness)))").font(.subheadline.bold())
                Bars(values: s.weekWellness, maximum: 100, color: .mint)
            }
        }
        .configurationDisplayName("Weekly Wellness")
        .supportedFamilies([.systemMedium])
    }
}

@main
struct VitalWidgetBundle: WidgetBundle {
    var body: some Widget {
        SummaryWidget()
        ActivityWidget()
        SleepWidget()
        RecoveryWidget()
        WeeklyWidget()
    }
}
