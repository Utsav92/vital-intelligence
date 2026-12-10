import SwiftUI
import VitalCore

/// Active workout and summary, shared by the simulated and HealthKit controllers.
public struct WorkoutSessionView<Controller: WorkoutControlling>: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var controller: Controller
    var kind: WorkoutKind

    public init(controller: Controller, kind: WorkoutKind) {
        self.controller = controller
        self.kind = kind
    }

    public var body: some View {
        ScrollView {
            VStack(spacing: Platform.isWatch ? 6 : 16) {
                if controller.isSimulated {
                    Label("Simulated workout", systemImage: "testtube.2").font(.caption.bold()).foregroundStyle(.yellow)
                        .accessibilityIdentifier("simulatedWorkoutLabel")
                }
                if let error = controller.errorMessage { Text(error).font(.caption).foregroundStyle(.red) }
                switch controller.phase {
                case .idle: idle
                case .running, .paused: active
                case .ended: summary
                case .saved, .discarded: done
                }
            }
            .padding(.horizontal)
        }
        .navigationTitle(controller.phase == .idle ? kind.title : controller.kind.title)
        .navigationBarBackButtonHidden(controller.phase == .running || controller.phase == .paused || controller.phase == .ended)
        .sensoryFeedback(.start, trigger: controller.phase == .running)
        .onChange(of: controller.phase) { _, phase in model.sendWorkoutStatus("\(controller.kind.title): \(phase.rawValue)") }
        .onDisappear {
            if controller.phase == .saved || controller.phase == .discarded { controller.reset() }
        }
    }

    private var idle: some View {
        VStack(spacing: 12) {
            Image(systemName: kind.symbol).font(.system(size: Platform.isWatch ? 40 : 80)).foregroundStyle(.green)
            Button("Start") { Task { await controller.start(kind) } }
                .buttonStyle(.borderedProminent).tint(.green).accessibilityIdentifier("workoutStart")
            Note(controller.zones.sourceDescription)
        }
    }

    private var active: some View {
        let m = controller.metrics
        let zone = m.heartRate.map { controller.zones.zone(for: $0) } ?? 0
        return VStack(spacing: Platform.isWatch ? 4 : 14) {
            Text(MetricFormatter.clock(m.elapsed))
                .font(.system(size: Platform.isWatch ? 34 : 68, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(.yellow)
                .accessibilityIdentifier("workoutElapsed")
            if controller.phase == .paused { Text("Paused").font(.headline).accessibilityIdentifier("workoutPaused") }
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                stat("Heart", m.heartRate.map { "\(Int($0))" } ?? "—", "bpm")
                stat("Average", m.averageHeartRate.map { "\(Int($0))" } ?? "—", "bpm")
                stat("Energy", "\(Int(m.activeEnergy))", "kcal")
                if kind.tracksDistance {
                    let d = MetricFormatter.format(m.distance, .distance, model.units)
                    stat("Distance", d.number, d.unit)
                    let perUnit = model.units == .metric ? 1.0 : 1.609344
                    stat("Pace", m.pace.map { MetricFormatter.clock($0 * perUnit) } ?? "—", model.units == .metric ? "/km" : "/mi")
                }
                stat("Intensity", zone > 0 ? "Zone \(zone)" : "Easy", zone > 0 ? HeartRateZones.names[zone - 1] : "")
            }
            ProgressView(value: min(m.elapsed / (model.settings.shared.goals.exerciseMinutes * 60), 1)) {
                Text("Toward \(Int(model.settings.shared.goals.exerciseMinutes))-min exercise goal").font(.caption2)
            }
            .tint(.green)
            HStack {
                if controller.phase == .running {
                    Button("Pause") { controller.pause() }.tint(.yellow).accessibilityIdentifier("workoutPause")
                } else {
                    Button("Resume") { controller.resume() }.tint(.green).accessibilityIdentifier("workoutResume")
                }
                Button("End", role: .destructive) { Task { await controller.end() } }.accessibilityIdentifier("workoutEnd")
            }
            .buttonStyle(.borderedProminent)
            if !Platform.isWatch {
                HeartTimeline(m.timeline.suffix(300).enumerated().map { (Double($0.offset), $0.element) }, zones: controller.zones)
                ZoneBars(m.zoneSeconds)
            }
        }
    }

    private var summary: some View {
        let m = controller.metrics
        return VStack(spacing: 10) {
            Text("Summary").font(.headline).accessibilityIdentifier("workoutSummary")
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                stat("Time", MetricFormatter.clock(m.elapsed), "")
                stat("Energy", "\(Int(m.activeEnergy))", "kcal")
                stat("Avg HR", m.averageHeartRate.map { "\(Int($0))" } ?? "—", "bpm")
                stat("Max HR", m.maxHeartRate.map { "\(Int($0))" } ?? "—", "bpm")
            }
            ZoneBars(m.zoneSeconds)
            Note(controller.isSimulated ? "Saved only to the demo store, never to Health." : "Saving writes this workout to Apple Health.")
            Button("Save") {
                Task {
                    if let s = await controller.save() { model.record(s) }
                }
            }
            .buttonStyle(.borderedProminent).tint(.green).accessibilityIdentifier("workoutSave")
            Button("Discard", role: .destructive) { Task { await controller.discard() } }.accessibilityIdentifier("workoutDiscard")
        }
    }

    private var done: some View {
        VStack(spacing: 12) {
            Image(systemName: controller.phase == .saved ? "checkmark.circle.fill" : "trash.circle").font(.largeTitle)
            Text(controller.phase == .saved ? (controller.isSimulated ? "Saved to demo history" : "Saved to Health") : "Discarded")
                .accessibilityIdentifier("workoutResult")
            Button("Done") {
                controller.reset()
                dismiss()
            }
            .buttonStyle(.borderedProminent).accessibilityIdentifier("workoutDone")
        }
    }

    private func stat(_ title: String, _ value: String, _ unit: String) -> some View {
        VStack(spacing: 0) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.system(Platform.isWatch ? .headline : .title2, design: .rounded, weight: .bold)).monospacedDigit()
            Text(unit).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}
