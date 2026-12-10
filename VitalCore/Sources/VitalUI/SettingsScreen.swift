import SwiftUI
import VitalCore

public struct SettingsScreen: View {
    @Environment(AppModel.self) private var model
    var workout: SimulatedWorkoutController?
    @State private var confirmDelete = false
    @State private var exportURL: URL?
    @State private var message: String?
    public init(workout: SimulatedWorkoutController? = nil) { self.workout = workout }

    private func shared<T>(_ key: WritableKeyPath<SharedSettings, T>) -> Binding<T> {
        Binding(get: { model.settings.shared[keyPath: key] }, set: { v in model.update { $0.shared[keyPath: key] = v } })
    }

    public var body: some View {
        Form {
            Section("Data") {
                Toggle("Demo mode", isOn: shared(\.demoMode)).accessibilityIdentifier("demoToggle")
                if model.isDemo {
                    NavigationLink("Simulator controls") { DemoControlsView(workout: workout) }.accessibilityIdentifier("simulatorControls")
                    Note(SharedSettings.isSimulatorBuild ? "Turn demo mode off to test HealthKit in the Simulator." : "Showing synthetic records. Your Health data is not read or changed.")
                } else {
                    Button("Allow Health Access") { Task { await model.requestHealthAccess() } }
                    Note("Manage access in the Health app under Sharing ▸ Apps.")
                    if !model.data.failures.isEmpty { Note("Could not read: \(model.data.failures.joined(separator: ", "))") }
                }
            }
            Section("Units and body") {
                Picker("Units", selection: shared(\.units)) {
                    Text("Metric").tag(UnitSystem.metric)
                    Text("Imperial").tag(UnitSystem.imperial)
                }
                Stepper("Age \(model.settings.shared.age)", value: shared(\.age), in: 13...100)
                Toggle("Custom max HR", isOn: Binding(
                    get: { model.settings.shared.userMaxHeartRate != nil },
                    set: { on in model.update { $0.shared.userMaxHeartRate = on ? $0.shared.zones.maximum.rounded() : nil } }))
                if let max = model.settings.shared.userMaxHeartRate {
                    Stepper("Max \(Int(max)) bpm", value: Binding(get: { max }, set: { v in model.update { $0.shared.userMaxHeartRate = v } }), in: 120...220)
                }
                Note(model.settings.shared.zones.sourceDescription)
            }
            Section("Preferences") {
                NavigationLink("Goals") { Form { GoalSteppers() }.navigationTitle("Goals") }.accessibilityIdentifier("goalsLink")
                NavigationLink("Score weights") { WeightsView() }
                NavigationLink("Notifications") { NotificationSettingsView() }.accessibilityIdentifier("notificationsLink")
            }
            Section("Privacy") {
                NavigationLink("Privacy information") { PrivacyView() }
                Toggle("Show my values on widgets", isOn: Binding(
                    get: { model.settings.showRealValuesOnWidgets }, set: { v in model.update { $0.showRealValuesOnWidgets = v } }))
                Note("Off hides real health values on widgets and complications, which others may see.")
                #if os(iOS)
                Button("Prepare data export") {
                    do { exportURL = try model.exportFile() } catch { message = "Export failed: \(error.localizedDescription)" }
                }
                if let exportURL { ShareLink("Share export (JSON)", item: exportURL) }
                #endif
                Button("Delete app data", role: .destructive) { confirmDelete = true }.accessibilityIdentifier("deleteData")
                if let message { Text(message).font(.footnote).accessibilityIdentifier("settingsMessage") }
            }
            Section("About") {
                NavigationLink("Models") { ModelInfoView() }.accessibilityIdentifier("modelsLink")
                NavigationLink("Data sources") {
                    List {
                        LabeledContent("Mode", value: model.isDemo ? "Synthetic demo" : "Apple Health")
                        if model.data.sourceNames.isEmpty { Text("No sources reported") }
                        ForEach(model.data.sourceNames, id: \.self) { Text($0) }
                    }
                    .navigationTitle("Sources")
                }
                LabeledContent("Companion sync") { Text(model.syncStatus).font(.caption) }
            }
        }
        .navigationTitle("Settings")
        .confirmationDialog("Delete all app data on this device?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                Task {
                    await model.deleteAllLocalData()
                    exportURL = nil
                    message = "App data deleted."
                }
            }
            .accessibilityIdentifier("confirmDelete")
        } message: {
            Text("Check-ins, journal, demo records and preferences are erased. Apple Health is not changed.")
        }
    }
}

struct WeightsView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        Form {
            stepper("Sleep", \.sleep)
            stepper("Recovery", \.recovery)
            stepper("Activity", \.activity)
            stepper("Cardio", \.cardio)
            stepper("How you feel", \.subjective)
            Button("Restore defaults") { model.update { $0.shared.weights = ScoreWeights() } }
            Note("Weights are relative; they are normalised over the parts that have data.")
        }
        .navigationTitle("Weights")
    }
    private func stepper(_ title: String, _ key: WritableKeyPath<ScoreWeights, Double>) -> some View {
        let v = model.settings.shared.weights[keyPath: key]
        return Stepper("\(title) \(Int((v * 100).rounded()))", value: Binding(
            get: { v }, set: { n in model.update { $0.shared.weights[keyPath: key] = n } }), in: 0...0.6, step: 0.05)
    }
}

public struct NotificationSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var denied = false
    public init() {}

    public var body: some View {
        Form {
            if denied { Text("Notifications are turned off for this app in system Settings.").font(.footnote) }
            ForEach(model.settings.reminders) { reminder in
                Section {
                    Toggle(reminder.category.title, isOn: Binding(
                        get: { reminder.enabled },
                        set: { on in
                            change(reminder) { $0.enabled = on }
                            if on && !ProcessInfo.processInfo.arguments.contains("-uiTesting") {
                                Task { denied = !(await NotificationScheduler.requestPermission()) }
                            }
                        }))
                    .accessibilityIdentifier("reminder.\(reminder.category.rawValue)")
                    if reminder.enabled {
                        Stepper("Hour \(String(format: "%02d:%02d", reminder.hour, reminder.minute))", value: Binding(
                            get: { reminder.hour }, set: { h in change(reminder) { $0.hour = h } }), in: 0...23)
                        Picker("Repeat", selection: Binding(get: { reminder.frequency }, set: { f in change(reminder) { $0.frequency = f } })) {
                            ForEach(ReminderFrequency.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                        }
                    }
                }
            }
            Section("Quiet hours") {
                Toggle("Enabled", isOn: Binding(get: { model.settings.quietHours.enabled }, set: { v in model.update { $0.quietHours.enabled = v } }))
                Stepper("From \(model.settings.quietHours.startHour):00", value: Binding(
                    get: { model.settings.quietHours.startHour }, set: { v in model.update { $0.quietHours.startHour = v } }), in: 0...23)
                Stepper("Until \(model.settings.quietHours.endHour):00", value: Binding(
                    get: { model.settings.quietHours.endHour }, set: { v in model.update { $0.quietHours.endHour = v } }), in: 0...23)
                Note("Reminders inside quiet hours are not scheduled, except bedtime. These are optional reminders, not health monitoring or emergency alerts.")
            }
        }
        .navigationTitle("Notifications")
    }

    private func change(_ r: Reminder, _ edit: (inout Reminder) -> Void) {
        model.update { s in
            if let i = s.reminders.firstIndex(where: { $0.category == r.category }) { edit(&s.reminders[i]) }
        }
    }
}

public struct ModelInfoView: View {
    @Environment(AppModel.self) private var model
    public init() {}
    public var body: some View {
        List {
            Section("A · Wellness pattern") {
                LabeledContent("Core ML model", value: PatternRecognizer.isModelBundled ? "Bundled v1.0.0" : "Unavailable")
                if let p = model.analysis?.pattern {
                    LabeledContent("Today", value: p.label)
                    LabeledContent("Method", value: p.usedModel ? "Core ML" : "Rules")
                    if let ms = p.inferenceMilliseconds { LabeledContent("Inference", value: String(format: "%.2f ms", ms)) }
                    if !p.contributions.isEmpty { LabeledContent("Main inputs", value: p.contributions.joined(separator: ", ")) }
                    Text(p.note).font(.caption)
                } else {
                    Text("Needs last night's sleep, today's resting HR and HRV, and a 14-day baseline.").font(.caption)
                }
            }
            Section("B · Deviation detection") {
                Text("Statistical: median and median absolute deviation over 28 days, flagged only when 2 of the last 3 days agree. No trained model.").font(.caption)
                if model.analysis?.deviations.isEmpty != false { Text("Nothing persistent right now.") }
                ForEach(model.analysis?.deviations ?? []) { d in
                    VStack(alignment: .leading) {
                        Text(d.metric.title).font(.subheadline.bold())
                        Text("\(d.value.formatted(.number.precision(.fractionLength(1)))) vs \(d.baseline.formatted(.number.precision(.fractionLength(1)))) \(d.metric.canonicalUnit) · z \(d.zScore.formatted(.number.precision(.fractionLength(1)))) · coverage \(Int(d.coverage * 100))%")
                            .font(.caption)
                        Text(d.explanation).font(.caption2)
                    }
                }
            }
            Section("C · Forecasts") {
                if model.analysis?.forecasts.isEmpty != false { Text("Needs about 7 weeks of history.") }
                ForEach(model.analysis?.forecasts ?? []) { f in
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(f.name): \(ForecastRow.value(f))").font(.subheadline.bold())
                        ForEach(f.evaluations, id: \.method) { e in
                            Text("\(e.method == f.method ? "▶︎ " : "")\(e.method.rawValue): MAE \(e.mae.formatted(.number.precision(.fractionLength(0...1)))), RMSE \(e.rmse.formatted(.number.precision(.fractionLength(0...1))))")
                                .font(.caption2)
                        }
                        Text("Errors are from the latest \(Forecaster.testDays) days; ▶︎ was chosen on earlier days.").font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle("Models")
    }
}

public struct ForecastRow: View {
    var forecast: ModelPrediction
    public init(_ f: ModelPrediction) { forecast = f }
    public static func value(_ f: ModelPrediction) -> String {
        if f.unit == "min from midnight" {
            let m = (Int(f.value.rounded()) % 1440 + 1440) % 1440
            return String(format: "%02d:%02d", m / 60, m % 60)
        }
        return "\(Int(f.value.rounded())) \(f.unit)"
    }
    public var body: some View {
        LabeledContent {
            Text(Self.value(forecast)).monospacedDigit()
        } label: {
            Text(forecast.name)
            Text("\(forecast.method.rawValue)\(forecast.typicalError.map { " · typical error \(Int($0.rounded()))" } ?? "")").font(.caption2)
        }
    }
}
