import SwiftUI
import VitalCore
import VitalUI

struct CoachView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        List {
            Section("For you") {
                if let analysis = model.analysis {
                    ForEach(analysis.insights.prefix(4)) { i in
                        VStack(alignment: .leading) {
                            Text(i.title).font(.subheadline.bold())
                            Text(i.detail).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    if let p = analysis.pattern {
                        LabeledContent {
                            Text(p.label)
                        } label: {
                            Text("Today's pattern")
                            Text(p.usedModel ? "Experimental ML · demo model" : "Rule-based").font(.caption2)
                        }
                    }
                } else { ProgressView() }
            }
            Section("Outlook (statistical estimates)") {
                if model.analysis?.forecasts.isEmpty != false { Text("Needs about 7 weeks of history.").font(.caption) }
                ForEach(model.analysis?.forecasts ?? []) { ForecastRow($0) }
            }
            Section("Practice") {
                NavigationLink { BreathingView() } label: { Label("Breathing exercise", systemImage: "wind") }
                    .accessibilityIdentifier("breathingLink")
                NavigationLink { CheckInView() } label: { Label("Daily check-in", systemImage: "face.smiling") }
                    .accessibilityIdentifier("checkInLink")
                NavigationLink { JournalView() } label: { Label("Wellness journal", systemImage: "book") }
                    .accessibilityIdentifier("journalLink")
                NavigationLink { MindfulnessHistoryView() } label: { Label("Mindfulness history", systemImage: "clock.arrow.circlepath") }
            }
            Section("Goals") { GoalSteppers() }
            Section("Reminders") {
                NavigationLink { NotificationSettingsView() } label: { Label("Bedtime, activity and breathing reminders", systemImage: "bell") }
            }
        }
        .navigationTitle("Coach")
    }
}
