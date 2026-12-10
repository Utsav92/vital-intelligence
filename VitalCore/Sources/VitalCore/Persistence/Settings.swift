import Foundation

/// Preferences that travel between iPhone and Watch.
public struct SharedSettings: Codable, Sendable, Equatable {
    public var demoMode: Bool
    public var goals = UserGoals()
    public var units = UnitSystem.metric
    public var simulation = SimulationConfig()
    public var weights = ScoreWeights()
    public var age = 35
    public var userMaxHeartRate: Double?

    public init(demoMode: Bool = SharedSettings.isSimulatorBuild) { self.demoMode = demoMode }

    public static var isSimulatorBuild: Bool {
        #if targetEnvironment(simulator)
        true
        #else
        false
        #endif
    }
    public var zones: HeartRateZones { HeartRateZones(age: age, userMaximum: userMaxHeartRate) }
}

/// Device-local preferences.
public struct AppSettings: Codable, Sendable, Equatable {
    public var shared = SharedSettings()
    public var reminders = Reminder.defaults
    public var quietHours = QuietHours()
    /// Off by default: widgets and complications can be seen by others.
    public var showRealValuesOnWidgets = false
    public var breathing = BreathingPattern()
    public var hasSeenWelcome = false
    public init() {}
}

public struct BreathingPattern: Codable, Sendable, Equatable {
    public var inhale = 4.0
    public var hold = 0.0
    public var exhale = 6.0
    public var minutes = 2.0
    public init() {}

    public enum Phase: String, Sendable { case inhale = "Breathe in", hold = "Hold", exhale = "Breathe out" }
    public var cycle: Double { inhale + hold + exhale }
    /// Phase, progress within it (0–1) and seconds left in it at `elapsed` seconds.
    public func position(at elapsed: Double) -> (phase: Phase, progress: Double, remaining: Double) {
        var t = elapsed.truncatingRemainder(dividingBy: max(cycle, 1))
        for (phase, length) in [(Phase.inhale, inhale), (.hold, hold), (.exhale, exhale)] where length > 0 {
            if t < length { return (phase, t / length, length - t) }
            t -= length
        }
        return (.exhale, 1, 0)
    }
}

public struct SettingsStore: @unchecked Sendable {
    public static let appGroup = "group.com.vitalintelligence.app"
    public let defaults: UserDefaults
    private let key = "settings.v1"

    public init(defaults: UserDefaults? = nil) {
        self.defaults = defaults ?? UserDefaults(suiteName: Self.appGroup) ?? .standard
    }
    public func load() -> AppSettings {
        guard let data = defaults.data(forKey: key), let s = try? JSONDecoder().decode(AppSettings.self, from: data) else { return AppSettings() }
        return s
    }
    public func save(_ s: AppSettings) {
        if let data = try? JSONEncoder().encode(s) { defaults.set(data, forKey: key) }
    }
    public func erase() { defaults.removeObject(forKey: key) }
}
