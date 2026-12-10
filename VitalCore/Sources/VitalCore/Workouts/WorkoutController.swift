import Foundation
import Observation

public enum WorkoutPhase: String, Codable, Sendable { case idle, running, paused, ended, saved, discarded }
public enum WorkoutAction: Sendable { case start, pause, resume, end, save, discard, reset }

/// The only legal workout transitions. Returns nil for an illegal one.
public enum WorkoutStateMachine {
    public static func next(_ phase: WorkoutPhase, _ action: WorkoutAction) -> WorkoutPhase? {
        switch (phase, action) {
        case (.idle, .start): .running
        case (.running, .pause): .paused
        case (.paused, .resume): .running
        case (.running, .end), (.paused, .end): .ended
        case (.ended, .save): .saved
        case (.ended, .discard): .discarded
        case (.saved, .reset), (.discarded, .reset), (.idle, .reset): .idle
        default: nil
        }
    }
}

public struct LiveWorkoutMetrics: Sendable, Equatable {
    public var elapsed: TimeInterval = 0
    public var heartRate: Double?
    public var averageHeartRate: Double?
    public var maxHeartRate: Double?
    public var activeEnergy: Double = 0
    public var distance: Double = 0
    public var zoneSeconds: [Double] = [0, 0, 0, 0, 0]
    public var timeline: [Double] = []
    public init() {}
    /// Seconds per kilometre.
    public var pace: Double? { distance > 20 ? elapsed / (distance / 1000) : nil }
}

@MainActor
public protocol WorkoutControlling: AnyObject, Observable {
    var kind: WorkoutKind { get }
    var phase: WorkoutPhase { get }
    var metrics: LiveWorkoutMetrics { get }
    var zones: HeartRateZones { get set }
    var isSimulated: Bool { get }
    var errorMessage: String? { get }
    func start(_ kind: WorkoutKind) async
    func pause()
    func resume()
    func end() async
    /// Returns the summary to record. Real controllers also write to HealthKit.
    func save() async -> WorkoutSummary?
    func discard() async
    func reset()
}

@MainActor @Observable
public final class SimulatedWorkoutController: WorkoutControlling {
    public private(set) var kind: WorkoutKind = .outdoorRun
    public private(set) var phase: WorkoutPhase = .idle
    public private(set) var metrics = LiveWorkoutMetrics()
    public var zones: HeartRateZones
    public var targetHeartRate: Double = 142
    public let isSimulated = true
    public private(set) var errorMessage: String?

    private var rng: SeededGenerator
    private var ticker: Task<Void, Never>?
    private var startDate = Date.now
    private var endDate = Date.now
    private let seed: UInt64

    public init(zones: HeartRateZones = HeartRateZones(age: 35), seed: UInt64 = 42) {
        self.zones = zones
        self.seed = seed
        rng = SeededGenerator(seed: seed)
    }

    private func apply(_ action: WorkoutAction) -> Bool {
        guard let next = WorkoutStateMachine.next(phase, action) else { return false }
        phase = next
        return true
    }

    public func start(_ kind: WorkoutKind) async {
        guard apply(.start) else { return }
        self.kind = kind
        metrics = LiveWorkoutMetrics()
        rng = SeededGenerator(seed: seed)
        startDate = .now
        tick()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, !Task.isCancelled else { return }
                if self.phase == .running { self.tick() }
            }
        }
    }

    /// Advances one simulated second.
    public func tick() {
        guard phase == .running else { return }
        metrics.elapsed += 1
        let warmup = max(0, 45 - metrics.elapsed) * 0.9
        let bpm = Stats.clamp(targetHeartRate - warmup + rng.normal(0, 2.5), 60, 195).rounded()
        metrics.heartRate = bpm
        metrics.timeline.append(bpm)
        metrics.maxHeartRate = max(metrics.maxHeartRate ?? bpm, bpm)
        metrics.averageHeartRate = Stats.mean(metrics.timeline)
        metrics.activeEnergy += max(0, bpm - 60) / 600
        if kind.tracksDistance {
            let speed = kind == .cycling ? 6.0 : (kind == .outdoorRun || kind == .indoorRun) ? 2.8 : 1.35
            metrics.distance += max(0, speed + rng.normal(0, 0.2))
        }
        let z = zones.zone(for: bpm)
        if z > 0 { metrics.zoneSeconds[z - 1] += 1 }
    }

    public func pause() { _ = apply(.pause) }
    public func resume() { _ = apply(.resume) }

    public func end() async {
        guard apply(.end) else { return }
        ticker?.cancel()
        endDate = .now
    }

    public func save() async -> WorkoutSummary? {
        guard apply(.save) else { return nil }
        return WorkoutSummary(
            kind: kind, start: startDate, end: endDate, duration: metrics.elapsed, activeEnergy: metrics.activeEnergy,
            distance: kind.tracksDistance ? metrics.distance : nil, averageHeartRate: metrics.averageHeartRate,
            maxHeartRate: metrics.maxHeartRate, zoneSeconds: metrics.zoneSeconds, heartRateTimeline: metrics.timeline, isSimulated: true)
    }

    public func discard() async { _ = apply(.discard) }

    public func reset() {
        if apply(.reset) { metrics = LiveWorkoutMetrics() }
    }
}
