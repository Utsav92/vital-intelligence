import SwiftUI
import VitalCore
import VitalUI

@main
struct VitalWatchApp: App {
    @State private var model = Launch.makeModel()
    @State private var workouts = WorkoutHost()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            WatchRootView(workouts: workouts)
                .environment(model)
                .preferredColorScheme(.dark)
                .task {
                    await model.refresh()
                    if !model.isDemo { await model.requestHealthAccess() }
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { Task { await model.refresh() } }
                }
        }
    }
}

enum WatchScreen: String, CaseIterable, Hashable {
    case wellness, heart, hrv, recovery, sleep, activity, workout, breathe, strain, respiratory, journal, settings

    var title: String {
        switch self {
        case .wellness: "Wellness"
        case .heart: "Heart"
        case .hrv: "HRV"
        case .recovery: "Recovery"
        case .sleep: "Sleep"
        case .activity: "Activity"
        case .workout: "Workout"
        case .breathe: "Breathe"
        case .strain: "Strain"
        case .respiratory: "Respiratory"
        case .journal: "Journal"
        case .settings: "Settings"
        }
    }
    var symbol: String {
        switch self {
        case .wellness: "sparkles"
        case .heart: "heart.fill"
        case .hrv: "waveform.path.ecg"
        case .recovery: "arrow.clockwise.heart"
        case .sleep: "bed.double.fill"
        case .activity: "figure.walk"
        case .workout: "figure.run"
        case .breathe: "wind"
        case .strain: "brain.head.profile"
        case .respiratory: "lungs.fill"
        case .journal: "book"
        case .settings: "gearshape.fill"
        }
    }
    var color: Color {
        switch self {
        case .heart, .hrv: .red
        case .activity, .workout: .green
        case .sleep: .indigo
        case .wellness, .recovery: .teal
        case .breathe, .strain, .journal: .purple
        case .respiratory: .blue
        case .settings: .gray
        }
    }
}

struct WatchRootView: View {
    @Environment(AppModel.self) private var model
    var workouts: WorkoutHost
    @State private var path: [WatchScreen] = Launch.screen.flatMap(WatchScreen.init(rawValue:)).map { [$0] } ?? []

    var body: some View {
        NavigationStack(path: $path) {
            WatchDashboard()
                .navigationDestination(for: WatchScreen.self) { screen in
                    switch screen {
                    case .wellness: ScoreScreen(.wellness)
                    case .heart: HeartScreen()
                    case .hrv: HRVScreen()
                    case .recovery: ScoreScreen(.recovery)
                    case .sleep: SleepScreen()
                    case .activity: ActivityScreen()
                    case .workout: WorkoutPicker(host: workouts)
                    case .breathe: BreathingView()
                    case .strain: ScoreScreen(.strain)
                    case .respiratory: RespiratoryScreen()
                    case .journal: JournalView()
                    case .settings: SettingsScreen(workout: workouts.simulated)
                    }
                }
        }
        // Top centre sits between the back button and the clock, so it never covers content.
        .overlay(alignment: .top) {
            if model.isDemo { DemoBadge().scaleEffect(0.8).allowsHitTesting(false).padding(.top, 6).ignoresSafeArea() }
        }
    }
}
