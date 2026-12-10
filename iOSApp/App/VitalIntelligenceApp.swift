import SwiftUI
import VitalCore
import VitalUI

@main
struct VitalIntelligenceApp: App {
    @State private var model = Launch.makeModel()
    @State private var workout = SimulatedWorkoutController()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView(workout: workout)
                .environment(model)
                .task {
                    await model.refresh()
                    // Re-registers HealthKit observers; iOS does not prompt again once answered.
                    if !model.isDemo && model.settings.hasSeenWelcome { await model.requestHealthAccess() }
                    await Launch.runSyncProbe(model)
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { Task { await model.refresh() } }
                }
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    var workout: SimulatedWorkoutController
    @State private var tab = Launch.screen.flatMap(Tab.init(rawValue:)) ?? .today
    @State private var showBreathing = false
    @Environment(\.scenePhase) private var scenePhase

    enum Tab: String { case today, health, trends, coach, settings }

    var body: some View {
        VStack(spacing: 0) {
            if model.isDemo { DemoBadge().padding(.vertical, 4) }
            TabView(selection: $tab) {
                NavigationStack { TodayView().navigationBarTitleDisplayMode(.inline) }.tabItem { Label("Today", systemImage: "sun.max.fill") }.tag(Tab.today)
                NavigationStack { HealthView(workout: workout).navigationBarTitleDisplayMode(.inline) }.tabItem { Label("Health", systemImage: "heart.text.square.fill") }.tag(Tab.health)
                NavigationStack { TrendsView().navigationBarTitleDisplayMode(.inline) }.tabItem { Label("Trends", systemImage: "chart.xyaxis.line") }.tag(Tab.trends)
                NavigationStack { CoachView().navigationBarTitleDisplayMode(.inline) }.tabItem { Label("Coach", systemImage: "figure.mind.and.body") }.tag(Tab.coach)
                NavigationStack { SettingsScreen(workout: workout).navigationBarTitleDisplayMode(.inline) }.tabItem { Label("Settings", systemImage: "gearshape.fill") }.tag(Tab.settings)
            }
        }
        // The Health prompt is cancelled by iOS if requested while another sheet is still closing,
        // so ask only once the welcome sheet has gone.
        .sheet(isPresented: Binding(get: { !model.settings.hasSeenWelcome }, set: { _ in }),
               onDismiss: { if !model.isDemo { Task { await model.requestHealthAccess() } } }) {
            WelcomeView().interactiveDismissDisabled()
        }
        .sheet(isPresented: $showBreathing) { NavigationStack { BreathingView() } }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active && UserDefaults.standard.bool(forKey: "openBreathing") {
                UserDefaults.standard.removeObject(forKey: "openBreathing")
                showBreathing = true
            }
        }
    }
}

struct WelcomeView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Image(systemName: "heart.text.square.fill").font(.system(size: 56)).foregroundStyle(.red.gradient)
                Text("Vital Intelligence").font(.largeTitle.bold()).accessibilityIdentifier("welcomeTitle")
                Text("Your trends, compared with your own history, calculated on your devices.")
                ForEach(PrivacyText.sections.prefix(3), id: \.title) { s in
                    VStack(alignment: .leading) {
                        Text(s.title).font(.headline)
                        Text(s.body).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                Note(PrivacyText.limitations)
                Button {
                    model.update { $0.shared.demoMode = false; $0.hasSeenWelcome = true }
                } label: { Text("Use my Health data").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("useHealth")
                Button {
                    model.update { $0.shared.demoMode = true; $0.hasSeenWelcome = true }
                } label: { Text("Explore with demo data").frame(maxWidth: .infinity) }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("useDemo")
            }
            .padding(24)
        }
    }
}
