import Foundation

public enum SimulationProfile: String, Codable, Sendable, CaseIterable, Identifiable {
    case typical, sedentary, athlete, poorSleep, reducedRecovery, elevatedRestingHR, reducedHRV
    case highActivity, missingData, irregularSampling, longRun, interruptedSleep

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .typical: "Typical active day"
        case .sedentary: "Sedentary day"
        case .athlete: "Athlete training day"
        case .poorSleep: "Poor sleep night"
        case .reducedRecovery: "Reduced recovery day"
        case .elevatedRestingHR: "Elevated resting HR (demo)"
        case .reducedHRV: "Reduced HRV (demo)"
        case .highActivity: "High activity day"
        case .missingData: "Missing sensor data"
        case .irregularSampling: "Irregular sampling"
        case .longRun: "Long-distance run"
        case .interruptedSleep: "Interrupted sleep (demo)"
        }
    }
}

public struct SimulationConfig: Codable, Sendable, Hashable {
    public var profile: SimulationProfile = .typical
    public var seed: UInt64 = 42
    /// Days the demonstration clock has been advanced past the real date.
    public var dayOffset: Int = 0
    public var activityScale: Double = 1
    public var heartRateOffset: Double = 0
    public var simulateMissingData = false
    /// Extra generated nights: day offset from the demo "today" to hours asleep.
    public var sleepOverrides: [Int: Double] = [:]
    public init() {}
}
