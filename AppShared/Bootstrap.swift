import AppIntents
import SwiftUI
import VitalCore

enum Launch {
    static var arguments: [String] { ProcessInfo.processInfo.arguments }
    static var isUITesting: Bool { arguments.contains("-uiTesting") }
    /// `-screen <name>` opens a screen directly; used for demonstrations and screenshots.
    static var screen: String? { UserDefaults.standard.string(forKey: "screen") }

    /// Debug only: `-syncProbe <steps>` changes the step goal after launch so delivery to the
    /// paired device can be verified from outside the app.
    @MainActor static func runSyncProbe(_ model: AppModel) async {
        #if DEBUG
        let steps = UserDefaults.standard.double(forKey: "syncProbe")
        guard steps > 0 else { return }
        try? await Task.sleep(for: .seconds(4))
        model.update { $0.shared.goals.steps = steps }
        #endif
    }

    @MainActor static func makeModel() -> AppModel {
        if isUITesting {
            let suite = "uitesting"
            let defaults = UserDefaults(suiteName: suite)!
            defaults.removePersistentDomain(forName: suite)
            return AppModel(settingsStore: SettingsStore(defaults: defaults), inMemory: true) {
                $0.shared.demoMode = true
                $0.hasSeenWelcome = !arguments.contains("-firstLaunch")
            }
        }
        return AppModel(transport: WatchSessionTransport()) {
            if arguments.contains("-demo") { $0.shared.demoMode = true; $0.hasSeenWelcome = true }
            if let raw = UserDefaults.standard.string(forKey: "profile"), let profile = SimulationProfile(rawValue: raw) {
                $0.shared.simulation.profile = profile
            }
        }
    }
}

/// Reads the last summary the app calculated; intents never query Health themselves.
struct WellnessSummaryIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Wellness Summary"
    static let description = IntentDescription("Reads your latest wellness and recovery estimates.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let s = WidgetSnapshot.read(from: SettingsStore().defaults) else {
            return .result(dialog: "Open Vital Intelligence once to calculate your summary.")
        }
        if s.valuesHidden {
            return .result(dialog: "Your values are hidden outside the app. You can change this in Settings.")
        }
        let wellness = s.wellness.map { "\(Int($0.rounded()))" } ?? "unavailable"
        let recovery = s.recovery.map { "\(Int($0.rounded()))" } ?? "unavailable"
        return .result(dialog: "\(s.isDemo ? "Demo data. " : "")Wellness estimate \(wellness), recovery estimate \(recovery).")
    }
}

struct OpenBreathingIntent: AppIntent {
    static let title: LocalizedStringResource = "Start a Breathing Session"
    static let openAppWhenRun = true
    @MainActor func perform() async throws -> some IntentResult {
        UserDefaults.standard.set(true, forKey: "openBreathing")
        return .result()
    }
}

struct VitalShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: WellnessSummaryIntent(), phrases: ["Get my \(.applicationName) summary"],
                    shortTitle: "Wellness Summary", systemImageName: "heart.text.square")
        AppShortcut(intent: OpenBreathingIntent(), phrases: ["Breathe with \(.applicationName)"],
                    shortTitle: "Breathe", systemImageName: "wind")
    }
}
