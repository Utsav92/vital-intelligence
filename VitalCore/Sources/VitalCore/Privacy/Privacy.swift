import Foundation

public enum PrivacyText {
    public static let sections: [(title: String, body: String)] = [
        ("What is accessed", "With your permission: heart, activity, sleep, respiratory, temperature, ECG and body measurements from Apple Health, plus the check-ins, journal and goals you enter here."),
        ("Why", "To show your trends, compare them with your own history and produce wellness estimates."),
        ("How it is processed", "Entirely on your devices. No accounts, no advertising or analytics trackers, and no network requests."),
        ("Where it is stored", "Health records stay in Apple Health. Your entries are kept in local files excluded from backup. Demo data is stored separately from personal data. Widgets receive only a small summary."),
        ("Your control", "Change Health permissions in the Health app (Sharing ▸ Apps) or Settings ▸ Privacy & Security ▸ Health. Export or delete app data from Settings here. Deleting app data does not delete Apple Health records."),
    ]
    public static let limitations = "Vital Intelligence is a wellness and research app, not a medical device. Scores are experimental and not clinically validated. It does not diagnose conditions, detect emergencies or monitor you continuously. If you feel unwell, contact a medical professional or your local emergency number."
}

public struct DataExport: Codable {
    public var exportedAt: Date
    public var isDemoData: Bool
    public var days: [DailyHealthSummary]
    public var workouts: [WorkoutSummary]
    public var checkIns: [CheckIn]
    public var journal: [String]

    public init(exportedAt: Date, isDemoData: Bool, days: [DailyHealthSummary], workouts: [WorkoutSummary], checkIns: [CheckIn], journal: [String]) {
        self.exportedAt = exportedAt
        self.isDemoData = isDemoData
        self.days = days
        self.workouts = workouts
        self.checkIns = checkIns
        self.journal = journal
    }

    public func json() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }
}

/// The small summary widgets and complications read. Values are withheld unless allowed.
public struct WidgetSnapshot: Codable, Sendable, Equatable {
    public var updated: Date
    public var isDemo: Bool
    public var valuesHidden: Bool
    public var wellness: Double?
    public var recovery: Double?
    public var heartRate: Double?
    public var heartRateDate: Date?
    public var steps: Double?
    public var stepGoal: Double
    public var sleepSeconds: Double?
    public var activityProgress: Double?
    public var weekSleepHours: [Double]
    public var weekWellness: [Double]
    public var nextReminder: String?

    public static let key = "widget.snapshot.v1"

    public init(updated: Date = .now, isDemo: Bool, valuesHidden: Bool = false, wellness: Double? = nil, recovery: Double? = nil,
                heartRate: Double? = nil, heartRateDate: Date? = nil, steps: Double? = nil, stepGoal: Double = 8000,
                sleepSeconds: Double? = nil, activityProgress: Double? = nil, weekSleepHours: [Double] = [],
                weekWellness: [Double] = [], nextReminder: String? = nil) {
        self.updated = updated
        self.isDemo = isDemo
        self.valuesHidden = valuesHidden
        self.wellness = wellness
        self.recovery = recovery
        self.heartRate = heartRate
        self.heartRateDate = heartRateDate
        self.steps = steps
        self.stepGoal = stepGoal
        self.sleepSeconds = sleepSeconds
        self.activityProgress = activityProgress
        self.weekSleepHours = weekSleepHours
        self.weekWellness = weekWellness
        self.nextReminder = nextReminder
    }

    /// Strips every health value, for real data the user has not chosen to show.
    public func redacted() -> WidgetSnapshot {
        WidgetSnapshot(updated: updated, isDemo: isDemo, valuesHidden: true, stepGoal: stepGoal, nextReminder: nextReminder)
    }

    public func write(to defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.key) }
    }
    public static func read(from defaults: UserDefaults) -> WidgetSnapshot? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(WidgetSnapshot.self, from: $0) }
    }
}
