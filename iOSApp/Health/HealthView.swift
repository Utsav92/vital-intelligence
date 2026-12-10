import SwiftUI
import VitalCore
import VitalUI

struct HealthView: View {
    @Environment(AppModel.self) private var model
    var workout: SimulatedWorkoutController

    var body: some View {
        List {
            Section("Categories") {
                link("Heart", "heart.fill", .red) { HeartScreen() }
                link("HRV", "waveform.path.ecg", .red) { HRVScreen() }
                link("Respiratory", "lungs.fill", .blue) { RespiratoryScreen() }
                link("Sleep", "bed.double.fill", .indigo) { SleepScreen() }
                link("Activity", "figure.walk", .green) { ActivityScreen() }
                link("Workouts", "figure.run", .green) { WorkoutsView(workout: workout) }
                link("Cardio fitness", "lungs", .red) { MetricDetailView(.vo2Max) }
                link("Strain and mindfulness", "brain.head.profile", .purple) { ScoreScreen(.strain) }
                link("ECG research view", "waveform.path.ecg.rectangle", .red) { ECGScreen() }
            }
            Section("All measurements") {
                ForEach(HealthMetric.allCases) { m in
                    NavigationLink { MetricDetailView(m) } label: {
                        let r = model.reading(m)
                        LabeledContent {
                            Text(r.value.text).monospacedDigit()
                        } label: {
                            Label(m.title, systemImage: m.symbol)
                            if m.requiresExternalSource { Text("From other devices or manual entry").font(.caption2) }
                        }
                    }
                    .accessibilityIdentifier("row.\(m.rawValue)")
                }
            }
        }
        .navigationTitle("Health")
    }

    private func link<V: View>(_ title: String, _ symbol: String, _ color: Color, @ViewBuilder _ destination: @escaping () -> V) -> some View {
        NavigationLink(destination: destination) {
            Label { Text(title) } icon: { Image(systemName: symbol).foregroundStyle(color) }
        }
        .accessibilityIdentifier("category.\(title)")
    }
}

struct WorkoutsView: View {
    @Environment(AppModel.self) private var model
    var workout: SimulatedWorkoutController

    var body: some View {
        List {
            if model.isDemo {
                Section("Start a simulated workout") {
                    ForEach(WorkoutKind.allCases) { kind in
                        NavigationLink {
                            WorkoutSessionView(controller: workout, kind: kind)
                                .onAppear { workout.zones = model.settings.shared.zones }
                        } label: { Label(kind.title, systemImage: kind.symbol) }
                        .accessibilityIdentifier("workout.\(kind.rawValue)")
                    }
                }
            } else {
                Section { Note("Record workouts with the Watch app. They appear here from Apple Health.") }
            }
            Section("History") {
                if model.data.workouts.isEmpty { Text("No workouts recorded") }
                ForEach(model.data.workouts.prefix(30)) { w in
                    NavigationLink { WorkoutDetailView(w) } label: {
                        LabeledContent {
                            Text(MetricFormatter.duration(w.duration))
                        } label: {
                            Label(w.kind.title, systemImage: w.kind.symbol)
                            Text("\(w.start.formatted(date: .abbreviated, time: .shortened))\(w.isSimulated ? " · Demo" : "")").font(.caption2)
                        }
                    }
                }
            }
        }
        .navigationTitle("Workouts")
    }
}
