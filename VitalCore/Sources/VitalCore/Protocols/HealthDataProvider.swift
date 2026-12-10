import Foundation

public enum HealthFeature: String, Codable, Sendable, CaseIterable {
    case heart, activity, sleep, respiratory, ecg, body
}

public enum HealthDataError: LocalizedError {
    case unavailable
    case queryFailed(String)

    public var errorDescription: String? {
        switch self {
        case .unavailable: "Health data is not available on this device."
        case .queryFailed(let what): "Could not read \(what) from Health."
        }
    }
}

public protocol HealthDataProvider: Sendable {
    var origin: DataOrigin { get }
    var isAvailable: Bool { get }
    func requestAuthorization(for features: Set<HealthFeature>) async throws
    /// Loads `days` calendar days ending on the day containing `now`.
    func load(days: Int, now: Date, calendar: Calendar) async throws -> HealthDataset
}
