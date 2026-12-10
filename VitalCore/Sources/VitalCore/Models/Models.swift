import Foundation

/// How a displayed value came to be. Shown in the UI so users never confuse the kinds.
public enum DataOrigin: String, Codable, Sendable {
    case live, historical, estimated, unavailable, simulated

    public var label: String {
        switch self {
        case .live: "Live"
        case .historical: "Recorded"
        case .estimated: "Estimate"
        case .unavailable: "No data"
        case .simulated: "Demo"
        }
    }
}

public struct HealthSample: Codable, Sendable, Identifiable, Hashable {
    public var id: UUID
    public var metric: HealthMetric
    public var value: Double
    public var start: Date
    public var end: Date
    public var source: String

    public init(id: UUID = UUID(), metric: HealthMetric, value: Double, start: Date, end: Date? = nil, source: String) {
        self.id = id
        self.metric = metric
        self.value = value
        self.start = start
        self.end = end ?? start
        self.source = source
    }
}

public enum SleepStage: String, Codable, Sendable, CaseIterable {
    case inBed, awake, rem, core, deep, asleep

    public var title: String {
        switch self {
        case .inBed: "In Bed"
        case .awake: "Awake"
        case .rem: "REM"
        case .core: "Core"
        case .deep: "Deep"
        case .asleep: "Asleep"
        }
    }
    public var isAsleep: Bool { self == .rem || self == .core || self == .deep || self == .asleep }
}

public struct SleepStageRecord: Codable, Sendable, Hashable {
    public var stage: SleepStage
    public var start: Date
    public var end: Date
    public var source: String

    public init(stage: SleepStage, start: Date, end: Date, source: String) {
        self.stage = stage
        self.start = start
        self.end = end
        self.source = source
    }
    public var duration: TimeInterval { max(0, end.timeIntervalSince(start)) }
}

/// One night, after overlapping records have been resolved: `segments` never overlap.
public struct SleepSession: Codable, Sendable, Identifiable, Hashable {
    public var night: Date
    public var segments: [SleepStageRecord]
    public var bedStart: Date
    public var bedEnd: Date
    public var timeInBed: TimeInterval
    /// True only when a source explicitly recorded in-bed or awake intervals.
    public var hasWakeData: Bool

    public init(night: Date, segments: [SleepStageRecord], bedStart: Date, bedEnd: Date, timeInBed: TimeInterval, hasWakeData: Bool) {
        self.night = night
        self.segments = segments
        self.bedStart = bedStart
        self.bedEnd = bedEnd
        self.timeInBed = timeInBed
        self.hasWakeData = hasWakeData
    }

    public var id: Date { night }
    public var totalSleep: TimeInterval { segments.filter { $0.stage.isAsleep }.reduce(0) { $0 + $1.duration } }
    public var hasStages: Bool { segments.contains { $0.stage == .core || $0.stage == .deep || $0.stage == .rem } }
    public func duration(of stage: SleepStage) -> TimeInterval {
        segments.filter { $0.stage == stage }.reduce(0) { $0 + $1.duration }
    }
    public var efficiency: Double? {
        guard hasWakeData, timeInBed > 0 else { return nil }
        return min(1, totalSleep / timeInBed)
    }
    /// Wake periods of at least two minutes between first and last sleep.
    public var awakenings: Int? {
        guard hasWakeData else { return nil }
        let asleep = segments.filter { $0.stage.isAsleep }
        guard let first = asleep.first?.start, let last = asleep.last?.end else { return nil }
        return segments.filter { $0.stage == .awake && $0.start >= first && $0.end <= last && $0.duration >= 120 }.count
    }
    public var sleepStart: Date { segments.first { $0.stage.isAsleep }?.start ?? bedStart }
    public var sleepEnd: Date { segments.last { $0.stage.isAsleep }?.end ?? bedEnd }
}

public enum WorkoutKind: String, Codable, Sendable, CaseIterable, Identifiable {
    case outdoorWalk, indoorWalk, outdoorRun, indoorRun, cycling, strength, yoga, hiking, functional, hiit, other
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .outdoorWalk: "Outdoor Walk"
        case .indoorWalk: "Indoor Walk"
        case .outdoorRun: "Outdoor Run"
        case .indoorRun: "Indoor Run"
        case .cycling: "Cycling"
        case .strength: "Strength"
        case .yoga: "Yoga"
        case .hiking: "Hiking"
        case .functional: "Functional"
        case .hiit: "HIIT"
        case .other: "Other"
        }
    }
    public var symbol: String {
        switch self {
        case .outdoorWalk, .indoorWalk: "figure.walk"
        case .outdoorRun, .indoorRun: "figure.run"
        case .cycling: "figure.outdoor.cycle"
        case .strength: "dumbbell.fill"
        case .yoga: "figure.yoga"
        case .hiking: "figure.hiking"
        case .functional: "figure.strengthtraining.functional"
        case .hiit: "figure.highintensity.intervaltraining"
        case .other: "figure.mixed.cardio"
        }
    }
    public var tracksDistance: Bool {
        switch self {
        case .outdoorWalk, .indoorWalk, .outdoorRun, .indoorRun, .cycling, .hiking: true
        default: false
        }
    }
}

public struct WorkoutSummary: Codable, Sendable, Identifiable, Hashable {
    public var id: UUID
    public var kind: WorkoutKind
    public var start: Date
    public var end: Date
    public var duration: TimeInterval
    public var activeEnergy: Double?
    public var distance: Double?
    public var averageHeartRate: Double?
    public var maxHeartRate: Double?
    public var zoneSeconds: [Double]
    public var heartRateTimeline: [Double]
    public var isSimulated: Bool

    public init(id: UUID = UUID(), kind: WorkoutKind, start: Date, end: Date, duration: TimeInterval,
                activeEnergy: Double? = nil, distance: Double? = nil, averageHeartRate: Double? = nil,
                maxHeartRate: Double? = nil, zoneSeconds: [Double] = [], heartRateTimeline: [Double] = [],
                isSimulated: Bool) {
        self.id = id
        self.kind = kind
        self.start = start
        self.end = end
        self.duration = duration
        self.activeEnergy = activeEnergy
        self.distance = distance
        self.averageHeartRate = averageHeartRate
        self.maxHeartRate = maxHeartRate
        self.zoneSeconds = zoneSeconds
        self.heartRateTimeline = heartRateTimeline
        self.isSimulated = isSimulated
    }
}

public struct ECGRecording: Codable, Sendable, Identifiable, Hashable {
    public var id: UUID
    public var date: Date
    public var duration: TimeInterval
    public var averageHeartRate: Double?
    public var samplingFrequency: Double
    public var millivolts: [Double]
    /// Whatever the recording source reported. The app never produces its own classification.
    public var sourceClassification: String
    public var source: String
    public var isSynthetic: Bool

    public init(id: UUID = UUID(), date: Date, duration: TimeInterval, averageHeartRate: Double?, samplingFrequency: Double,
                millivolts: [Double], sourceClassification: String, source: String, isSynthetic: Bool) {
        self.id = id
        self.date = date
        self.duration = duration
        self.averageHeartRate = averageHeartRate
        self.samplingFrequency = samplingFrequency
        self.millivolts = millivolts
        self.sourceClassification = sourceClassification
        self.source = source
        self.isSynthetic = isSynthetic
    }
}

public struct DailyHealthSummary: Codable, Sendable, Identifiable, Hashable {
    public var day: Date
    public var values: [HealthMetric: Double]
    public var sampleCounts: [HealthMetric: Int]
    public var heartRateMin: Double?
    public var heartRateMax: Double?
    public var id: Date { day }

    public init(day: Date, values: [HealthMetric: Double] = [:], sampleCounts: [HealthMetric: Int] = [:],
                heartRateMin: Double? = nil, heartRateMax: Double? = nil) {
        self.day = day
        self.values = values
        self.sampleCounts = sampleCounts
        self.heartRateMin = heartRateMin
        self.heartRateMax = heartRateMax
    }
    public subscript(_ m: HealthMetric) -> Double? { values[m] }
}

/// Self-reported ratings from 1 (very low) to 5 (very high).
public struct CheckIn: Codable, Sendable, Hashable {
    public var day: Date
    public var energy: Int
    public var soreness: Int
    public var fatigue: Int
    public var stress: Int
    public var mood: Int

    public init(day: Date, energy: Int = 3, soreness: Int = 2, fatigue: Int = 2, stress: Int = 2, mood: Int = 3) {
        self.day = day
        self.energy = energy
        self.soreness = soreness
        self.fatigue = fatigue
        self.stress = stress
        self.mood = mood
    }
}

public struct UserGoals: Codable, Sendable, Hashable {
    public var sleepHours: Double = 8
    public var steps: Double = 8000
    public var activeEnergy: Double = 500
    public var exerciseMinutes: Double = 30
    public init() {}
}

/// Everything loaded from one provider. Never merged across providers.
public struct HealthDataset: Codable, Sendable {
    public var days: [DailyHealthSummary]
    public var sleep: [SleepSession]
    public var workouts: [WorkoutSummary]
    public var latest: [HealthMetric: HealthSample]
    public var todayHeartRate: [HealthSample]
    public var ecg: [ECGRecording]
    public var origin: DataOrigin
    public var sourceNames: [String]
    public var loadedAt: Date
    /// Queries that failed, by name. An empty result is not a failure.
    public var failures: [String]

    public init(days: [DailyHealthSummary] = [], sleep: [SleepSession] = [], workouts: [WorkoutSummary] = [],
                latest: [HealthMetric: HealthSample] = [:], todayHeartRate: [HealthSample] = [], ecg: [ECGRecording] = [],
                origin: DataOrigin = .unavailable, sourceNames: [String] = [], loadedAt: Date = .now, failures: [String] = []) {
        self.days = days
        self.sleep = sleep
        self.workouts = workouts
        self.latest = latest
        self.todayHeartRate = todayHeartRate
        self.ecg = ecg
        self.origin = origin
        self.sourceNames = sourceNames
        self.loadedAt = loadedAt
        self.failures = failures
    }
    public var isEmpty: Bool { days.allSatisfy { $0.values.isEmpty } && sleep.isEmpty && workouts.isEmpty }
}
