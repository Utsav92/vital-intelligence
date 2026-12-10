import SwiftUI
import VitalCore
import VitalUI

struct WatchDashboard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        DataStateView { analysis in
            // A List gives native Digital Crown scrolling.
            List {
                NavigationLink(value: WatchScreen.wellness) {
                    HStack {
                        ScoreRing("Wellness", score: analysis.wellness?.score, color: .mint, size: 62)
                        Spacer()
                        ScoreRing("Recovery", score: analysis.recovery?.score, color: .teal, size: 62)
                    }
                }
                .accessibilityIdentifier("nav.wellness")

                NavigationLink(value: WatchScreen.activity) {
                    HStack {
                        GoalRings(day: analysis.todaySummary, goals: model.settings.shared.goals, size: 58)
                        VStack(alignment: .leading) {
                            Text("Activity").font(.caption.bold())
                            Text(model.reading(.steps).value.text).font(.headline)
                            Text(model.reading(.activeEnergy).value.text).font(.caption2)
                            Text("\(model.reading(.exerciseMinutes).value.text) exercise").font(.caption2)
                        }
                    }
                }

                ForEach([HealthMetric.heartRate, .restingHeartRate, .hrvSDNN], id: \.self) { m in
                    NavigationLink { MetricDetailView(m) } label: { row(m) }
                        .accessibilityIdentifier("metric.\(m.rawValue)")
                }

                NavigationLink(value: WatchScreen.sleep) {
                    VStack(alignment: .leading) {
                        Label("Sleep", systemImage: "bed.double.fill").font(.caption).foregroundStyle(.indigo)
                        Text(analysis.lastSleep.map { MetricFormatter.duration($0.totalSleep) } ?? "No data").font(.title3.bold())
                    }
                }
                .accessibilityIdentifier("nav.sleepRow")

                if let insight = analysis.insights.first {
                    VStack(alignment: .leading) {
                        Text("Summary").font(.caption).foregroundStyle(.mint)
                        Text(insight.title).font(.caption2)
                    }
                }

                Section("Explore") {
                    ForEach(WatchScreen.allCases.filter { $0 != .wellness }, id: \.self) { s in
                        NavigationLink(value: s) {
                            Label { Text(s.title) } icon: { Image(systemName: s.symbol).foregroundStyle(s.color) }
                        }
                        .accessibilityIdentifier("nav.\(s.rawValue)")
                    }
                }
            }
        }
        .navigationTitle("Vital")
    }

    private func row(_ m: HealthMetric) -> some View {
        let r = model.reading(m)
        return VStack(alignment: .leading, spacing: 2) {
            Label(m.title, systemImage: m.symbol).font(.caption).foregroundStyle(m.category.color)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(r.value.number).font(.title3.bold())
                Text(r.value.unit).font(.caption2).foregroundStyle(.secondary)
                Spacer()
                TrendChart(model.data.series(m, last: 14), color: m.category.color, compact: true).frame(width: 55)
            }
            Text("\(r.origin.label) · \(relativeStamp(r.date, now: model.data.loadedAt))").font(.system(size: 11)).foregroundStyle(.secondary)
        }
    }
}
