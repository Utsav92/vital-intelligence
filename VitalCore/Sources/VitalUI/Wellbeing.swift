import SwiftUI
import VitalCore

public struct CheckInView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var draft: CheckIn?
    public init() {}

    public var body: some View {
        Form {
            if draft != nil {
                rating("Energy", \.energy)
                rating("Mood", \.mood)
                rating("Stress", \.stress)
                rating("Soreness", \.soreness)
                rating("Fatigue", \.fatigue)
                Button("Save Check-in") {
                    if let draft { model.save(draft) }
                    dismiss()
                }
                .accessibilityIdentifier("saveCheckIn")
                Note("1 is very low, 5 is very high.")
            }
        }
        .navigationTitle("Check-in")
        .onAppear { if draft == nil { draft = model.todayCheckIn } }
    }

    private func rating(_ title: String, _ key: WritableKeyPath<CheckIn, Int>) -> some View {
        Stepper(value: Binding(get: { draft?[keyPath: key] ?? 3 }, set: { draft?[keyPath: key] = $0 }), in: 1...5) {
            StepperLabel(title, "\(draft?[keyPath: key] ?? 3)")
        }
        .accessibilityIdentifier("rating.\(title)")
    }
}

public struct JournalView: View {
    @Environment(AppModel.self) private var model
    @State private var text = ""
    @State private var mood = 3
    public init() {}

    public var body: some View {
        let _ = model.storeRevision
        List {
            Section("New entry") {
                TextField("How was today?", text: $text).accessibilityIdentifier("journalField")
                Stepper(value: $mood, in: 1...5) { StepperLabel("Mood", "\(mood)") }
                Button("Add") {
                    model.addJournal(text, mood: mood)
                    text = ""
                }
                .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
                .accessibilityIdentifier("journalAdd")
            }
            Section("Entries") {
                let entries = model.store.journal()
                if entries.isEmpty { Text("No entries yet").foregroundStyle(.secondary) }
                ForEach(entries) { entry in
                    VStack(alignment: .leading) {
                        Text(entry.text)
                        Text("\(entry.date.formatted(date: .abbreviated, time: .shortened)) · mood \(entry.mood)")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
                .onDelete { offsets in offsets.map { entries[$0].id }.forEach(model.deleteJournal) }
            }
        }
        .navigationTitle("Journal")
    }
}

public struct PrivacyView: View {
    public init() {}
    public var body: some View {
        List {
            ForEach(PrivacyText.sections, id: \.title) { s in
                Section(s.title) { Text(s.body).font(.footnote) }
            }
            Section("Limitations") { Text(PrivacyText.limitations).font(.footnote) }
        }
        .navigationTitle("Privacy")
    }
}

/// Developer panel for the synthetic data engine. Only meaningful in demo mode.
public struct DemoControlsView: View {
    @Environment(AppModel.self) private var model
    var workout: SimulatedWorkoutController?
    public init(workout: SimulatedWorkoutController? = nil) { self.workout = workout }

    private var sim: SimulationConfig { model.settings.shared.simulation }
    private func bind<T>(_ key: WritableKeyPath<SimulationConfig, T>) -> Binding<T> {
        Binding(get: { sim[keyPath: key] }, set: { v in model.update { $0.shared.simulation[keyPath: key] = v } })
    }

    public var body: some View {
        Form {
            Section("Profile") {
                Picker("Profile", selection: bind(\.profile)) {
                    ForEach(SimulationProfile.allCases) { Text($0.title).tag($0) }
                }
                .accessibilityIdentifier("profilePicker")
            }
            Section("Today") {
                Stepper("Heart rate \(sim.heartRateOffset >= 0 ? "+" : "")\(Int(sim.heartRateOffset)) bpm", value: bind(\.heartRateOffset), in: -20...40, step: 5)
                Stepper("Activity \(Int((sim.activityScale * 100).rounded()))%", value: bind(\.activityScale), in: 0...3, step: 0.25)
                Toggle("Missing sensor data", isOn: bind(\.simulateMissingData))
                Button("Generate 8 h sleep record") { model.update { $0.shared.simulation.sleepOverrides[0] = 8 } }
                Button("Generate 4 h sleep record") { model.update { $0.shared.simulation.sleepOverrides[0] = 4 } }
            }
            if let workout {
                Section("Simulated workout") {
                    if workout.phase == .idle {
                        Button("Start simulated run") { Task { await workout.start(.outdoorRun) } }
                    } else {
                        Text("\(workout.phase.rawValue.capitalized) · \(MetricFormatter.clock(workout.metrics.elapsed))")
                        Button("Stop") {
                            Task {
                                await workout.end()
                                if let s = await workout.save() { model.record(s) }
                                workout.reset()
                            }
                        }
                    }
                    Stepper("Target HR \(Int(workout.targetHeartRate))", value: Binding(get: { workout.targetHeartRate }, set: { workout.targetHeartRate = $0 }), in: 90...185, step: 5)
                }
            }
            Section("Demo clock") {
                Text("Day +\(sim.dayOffset)").accessibilityIdentifier("demoDay")
                Button("Advance one day") { model.update { $0.shared.simulation.dayOffset += 1; $0.shared.simulation.sleepOverrides = [:] } }
                    .accessibilityIdentifier("advanceDay")
                Button("Reset synthetic data", role: .destructive) { model.update { $0.shared.simulation = SimulationConfig() } }
                    .accessibilityIdentifier("resetDemo")
            }
        }
        .navigationTitle("Simulator")
    }
}
