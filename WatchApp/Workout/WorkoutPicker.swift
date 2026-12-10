import SwiftUI
import VitalCore
import VitalUI

/// Owns the controllers so a workout survives navigation.
@MainActor @Observable
final class WorkoutHost {
    let simulated = SimulatedWorkoutController()
    let real = HealthKitWorkoutController()
}

struct WorkoutPicker: View {
    @Environment(AppModel.self) private var model
    var host: WorkoutHost

    /// Simulator builds never record real workouts.
    private var useSimulated: Bool { model.isDemo || SharedSettings.isSimulatorBuild }

    var body: some View {
        List {
            ForEach(WorkoutKind.allCases) { kind in
                NavigationLink {
                    Group {
                        if useSimulated { WorkoutSessionView(controller: host.simulated, kind: kind) }
                        else { WorkoutSessionView(controller: host.real, kind: kind) }
                    }
                    .onAppear {
                        host.simulated.zones = model.settings.shared.zones
                        host.real.zones = model.settings.shared.zones
                    }
                } label: {
                    Label { Text(kind.title) } icon: { Image(systemName: kind.symbol).foregroundStyle(.green) }
                }
                .accessibilityIdentifier("workout.\(kind.rawValue)")
            }
            if let last = model.data.workouts.first {
                Section("Last workout") {
                    NavigationLink { WorkoutDetailView(last) } label: {
                        Text("\(last.kind.title) · \(MetricFormatter.duration(last.duration))")
                    }
                }
            }
        }
        .navigationTitle("Workout")
    }
}
