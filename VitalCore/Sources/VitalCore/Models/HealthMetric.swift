import Foundation

public enum MetricCategory: String, Codable, Sendable, CaseIterable {
    case heart, activity, sleep, recovery, mindfulness, respiratory, body
}

public enum Aggregation: Sendable { case sum, average, latest }

/// Every quantity the app understands. Values are always stored in `canonicalUnit`.
public enum HealthMetric: String, Codable, Sendable, CaseIterable, Identifiable, CodingKeyRepresentable {
    case heartRate, restingHeartRate, walkingHeartRate, hrvSDNN, heartRateRecovery, vo2Max
    case steps, distance, activeEnergy, basalEnergy, exerciseMinutes, standMinutes, flights
    case walkingSpeed, stepLength
    case respiratoryRate, oxygenSaturation, wristTemperature, bodyTemperature
    case bodyMass, mindfulMinutes, systolicPressure, diastolicPressure, bloodGlucose

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .heartRate: "Heart Rate"
        case .restingHeartRate: "Resting HR"
        case .walkingHeartRate: "Walking HR"
        case .hrvSDNN: "HRV (SDNN)"
        case .heartRateRecovery: "HR Recovery"
        case .vo2Max: "Cardio Fitness"
        case .steps: "Steps"
        case .distance: "Distance"
        case .activeEnergy: "Active Energy"
        case .basalEnergy: "Resting Energy"
        case .exerciseMinutes: "Exercise"
        case .standMinutes: "Stand Time"
        case .flights: "Flights"
        case .walkingSpeed: "Walking Speed"
        case .stepLength: "Step Length"
        case .respiratoryRate: "Respiratory Rate"
        case .oxygenSaturation: "Blood Oxygen"
        case .wristTemperature: "Wrist Temp"
        case .bodyTemperature: "Body Temp"
        case .bodyMass: "Body Mass"
        case .mindfulMinutes: "Mindful Minutes"
        case .systolicPressure: "Systolic BP"
        case .diastolicPressure: "Diastolic BP"
        case .bloodGlucose: "Blood Glucose"
        }
    }

    public var canonicalUnit: String {
        switch self {
        case .heartRate, .restingHeartRate, .walkingHeartRate, .heartRateRecovery: "bpm"
        case .hrvSDNN: "ms"
        case .vo2Max: "mL/kg·min"
        case .steps: "steps"
        case .distance: "m"
        case .activeEnergy, .basalEnergy: "kcal"
        case .exerciseMinutes, .standMinutes, .mindfulMinutes: "min"
        case .flights: "floors"
        case .walkingSpeed: "m/s"
        case .stepLength: "cm"
        case .respiratoryRate: "br/min"
        case .oxygenSaturation: "%"
        case .wristTemperature, .bodyTemperature: "°C"
        case .bodyMass: "kg"
        case .systolicPressure, .diastolicPressure: "mmHg"
        case .bloodGlucose: "mg/dL"
        }
    }

    public var symbol: String {
        switch self {
        case .heartRate: "heart.fill"
        case .restingHeartRate: "heart.circle"
        case .walkingHeartRate: "figure.walk"
        case .hrvSDNN: "waveform.path.ecg"
        case .heartRateRecovery: "arrow.down.heart"
        case .vo2Max: "lungs.fill"
        case .steps: "shoeprints.fill"
        case .distance: "point.topleft.down.to.point.bottomright.curvepath"
        case .activeEnergy: "flame.fill"
        case .basalEnergy: "flame"
        case .exerciseMinutes: "figure.run"
        case .standMinutes: "figure.stand"
        case .flights: "figure.stairs"
        case .walkingSpeed: "speedometer"
        case .stepLength: "ruler"
        case .respiratoryRate: "wind"
        case .oxygenSaturation: "drop.degreesign"
        case .wristTemperature, .bodyTemperature: "thermometer.medium"
        case .bodyMass: "scalemass"
        case .mindfulMinutes: "brain.head.profile"
        case .systolicPressure, .diastolicPressure: "gauge.with.needle"
        case .bloodGlucose: "drop.fill"
        }
    }

    public var category: MetricCategory {
        switch self {
        case .heartRate, .restingHeartRate, .walkingHeartRate, .hrvSDNN, .heartRateRecovery, .vo2Max,
             .systolicPressure, .diastolicPressure: .heart
        case .steps, .distance, .activeEnergy, .basalEnergy, .exerciseMinutes, .standMinutes, .flights,
             .walkingSpeed, .stepLength: .activity
        case .respiratoryRate, .oxygenSaturation: .respiratory
        case .mindfulMinutes: .mindfulness
        case .wristTemperature, .bodyTemperature, .bodyMass, .bloodGlucose: .body
        }
    }

    public var aggregation: Aggregation {
        switch self {
        case .steps, .distance, .activeEnergy, .basalEnergy, .exerciseMinutes, .standMinutes,
             .flights, .mindfulMinutes: .sum
        case .bodyMass, .vo2Max, .heartRateRecovery, .systolicPressure, .diastolicPressure,
             .bloodGlucose: .latest
        default: .average
        }
    }

    /// Metrics Apple Watch does not measure itself; they only appear if another source recorded them.
    public var requiresExternalSource: Bool {
        switch self {
        case .systolicPressure, .diastolicPressure, .bloodGlucose, .bodyMass, .bodyTemperature: true
        default: false
        }
    }
}
