#if os(watchOS)
import HealthKit
import Observation

/// A real workout using HKWorkoutSession. Writes to HealthKit only when the user taps Save.
@MainActor @Observable
public final class HealthKitWorkoutController: NSObject, WorkoutControlling {
    public private(set) var kind: WorkoutKind = .outdoorRun
    public private(set) var phase: WorkoutPhase = .idle
    public private(set) var metrics = LiveWorkoutMetrics()
    public var zones: HeartRateZones
    public let isSimulated = false
    public private(set) var errorMessage: String?

    private let store = HKHealthStore()
    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?
    private var ticker: Task<Void, Never>?

    public init(zones: HeartRateZones = HeartRateZones(age: 35)) { self.zones = zones }

    private func apply(_ action: WorkoutAction) -> Bool {
        guard let next = WorkoutStateMachine.next(phase, action) else { return false }
        phase = next
        return true
    }

    public func start(_ kind: WorkoutKind) async {
        guard phase == .idle else { return }
        errorMessage = nil
        self.kind = kind
        metrics = LiveWorkoutMetrics()
        let share: Set<HKSampleType> = [.workoutType(), HKQuantityType(.activeEnergyBurned), HKQuantityType(.heartRate),
                                        HKQuantityType(.distanceWalkingRunning), HKQuantityType(.distanceCycling)]
        do {
            try await store.requestAuthorization(toShare: share, read: [HKQuantityType(.heartRate), HKQuantityType(.activeEnergyBurned),
                                                                        HKQuantityType(.distanceWalkingRunning), HKQuantityType(.distanceCycling)])
            let configuration = HKWorkoutConfiguration()
            configuration.activityType = kind.activityType
            configuration.locationType = kind.isIndoor ? .indoor : .outdoor
            let session = try HKWorkoutSession(healthStore: store, configuration: configuration)
            let builder = session.associatedWorkoutBuilder()
            builder.dataSource = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: configuration)
            session.delegate = self
            builder.delegate = self
            self.session = session
            self.builder = builder
            let now = Date.now
            session.startActivity(with: now)
            try await builder.beginCollection(at: now)
            _ = apply(.start)
            ticker = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(1))
                    guard let self, let builder = self.builder else { return }
                    self.metrics.elapsed = builder.elapsedTime
                    if self.phase == .running, let bpm = self.metrics.heartRate {
                        let z = self.zones.zone(for: bpm)
                        if z > 0 { self.metrics.zoneSeconds[z - 1] += 1 }
                        self.metrics.timeline.append(bpm)
                    }
                }
            }
        } catch {
            session?.end()
            errorMessage = "Could not start the workout: \(error.localizedDescription)"
        }
    }

    public func pause() { if apply(.pause) { session?.pause() } }
    public func resume() { if apply(.resume) { session?.resume() } }

    public func end() async {
        guard apply(.end) else { return }
        ticker?.cancel()
        session?.end()
        do { try await builder?.endCollection(at: .now) } catch { errorMessage = error.localizedDescription }
    }

    public func save() async -> WorkoutSummary? {
        guard phase == .ended, let builder else { return nil }
        do {
            guard let workout = try await builder.finishWorkout() else { errorMessage = "The workout was not saved."; return nil }
            _ = apply(.save)
            return WorkoutSummary(
                id: workout.uuid, kind: kind, start: workout.startDate, end: workout.endDate, duration: workout.duration,
                activeEnergy: metrics.activeEnergy, distance: kind.tracksDistance ? metrics.distance : nil,
                averageHeartRate: metrics.averageHeartRate, maxHeartRate: metrics.maxHeartRate,
                zoneSeconds: metrics.zoneSeconds, heartRateTimeline: metrics.timeline, isSimulated: false)
        } catch {
            errorMessage = "Could not save: \(error.localizedDescription)"
            return nil
        }
    }

    public func discard() async {
        if apply(.discard) { builder?.discardWorkout() }
    }

    public func reset() {
        guard apply(.reset) else { return }
        session = nil
        builder = nil
        metrics = LiveWorkoutMetrics()
    }

    private func update(_ type: HKQuantityType, latest: Double?, average: Double?, maximum: Double?, sum: Double?) {
        switch type.identifier {
        case HKQuantityTypeIdentifier.heartRate.rawValue:
            metrics.heartRate = latest
            metrics.averageHeartRate = average
            metrics.maxHeartRate = maximum
        case HKQuantityTypeIdentifier.activeEnergyBurned.rawValue:
            metrics.activeEnergy = sum ?? metrics.activeEnergy
        default:
            metrics.distance = sum ?? metrics.distance
        }
    }
}

extension HealthKitWorkoutController: HKWorkoutSessionDelegate, HKLiveWorkoutBuilderDelegate {
    nonisolated public func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
                                           from fromState: HKWorkoutSessionState, date: Date) {}

    nonisolated public func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        let message = error.localizedDescription
        Task { @MainActor in
            self.errorMessage = "Workout interrupted: \(message)"
            await self.end()
        }
    }

    nonisolated public func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    nonisolated public func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        for case let type as HKQuantityType in collectedTypes {
            guard let s = workoutBuilder.statistics(for: type) else { continue }
            let isHR = type == HKQuantityType(.heartRate)
            let unit: HKUnit = isHR ? .count().unitDivided(by: .minute())
                : type == HKQuantityType(.activeEnergyBurned) ? .kilocalorie() : .meter()
            let latest = s.mostRecentQuantity()?.doubleValue(for: unit)
            let average = isHR ? s.averageQuantity()?.doubleValue(for: unit) : nil
            let maximum = isHR ? s.maximumQuantity()?.doubleValue(for: unit) : nil
            let sum = isHR ? nil : s.sumQuantity()?.doubleValue(for: unit)
            Task { @MainActor in self.update(type, latest: latest, average: average, maximum: maximum, sum: sum) }
        }
    }
}
#endif
