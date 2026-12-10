import SwiftUI
import VitalCore
import VitalUI

struct TodayView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        DataStateView { analysis in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Card(tint: .mint) {
                        SectionTitle("Daily wellness", origin: .estimated)
                        HStack {
                            NavigationLink { ScoreScreen(.wellness) } label: {
                                ScoreRing("Wellness", score: analysis.wellness?.score, color: .mint)
                            }.accessibilityIdentifier("wellnessLink")
                            Spacer()
                            NavigationLink { ScoreScreen(.recovery) } label: {
                                ScoreRing("Recovery", score: analysis.recovery?.score, color: .teal)
                            }.accessibilityIdentifier("recoveryLink")
                            Spacer()
                            NavigationLink { SleepScreen() } label: {
                                ScoreRing("Sleep", score: analysis.lastSleep == nil ? nil : analysis.sleepScores.last?.score, color: .indigo)
                            }.accessibilityIdentifier("sleepLink")
                        }
                        .buttonStyle(.plain)
                        Note("Experimental estimates · coverage \(Int(((analysis.wellness?.coverage ?? 0) * 100).rounded()))% · \(analysis.today.formatted(.dateTime.weekday().month().day()))")
                    }

                    if let status = model.companionWorkoutStatus {
                        Card(tint: .green) { Label("Watch workout · \(status)", systemImage: "applewatch") }
                    }

                    NavigationLink { ActivityScreen() } label: {
                        Card(tint: .green) {
                            SectionTitle("Activity")
                            HStack(spacing: 20) {
                                GoalRings(day: analysis.todaySummary, goals: model.settings.shared.goals, size: 110)
                                VStack(alignment: .leading, spacing: 6) {
                                    ForEach([HealthMetric.activeEnergy, .exerciseMinutes, .steps], id: \.self) { m in
                                        VStack(alignment: .leading) {
                                            Text(m.title).font(.caption).foregroundStyle(.secondary)
                                            Text(model.reading(m).value.text).font(.headline)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("activityCard")

                    SectionTitle("Cardiovascular")
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
                        ForEach([HealthMetric.heartRate, .restingHeartRate, .hrvSDNN, .vo2Max], id: \.self) { m in
                            NavigationLink { MetricDetailView(m) } label: { MetricCard(m) }.buttonStyle(.plain)
                        }
                    }

                    SectionTitle("Insights")
                    ForEach(analysis.insights) { InsightRow($0) }
                    Note("Updated \(model.data.loadedAt.formatted(date: .abbreviated, time: .shortened))")
                }
                .padding()
            }
            .refreshable { await model.refresh() }
        }
        .navigationTitle("Today")
    }
}
