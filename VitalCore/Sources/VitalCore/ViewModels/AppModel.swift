import Foundation
import Observation
#if canImport(HealthKit) && !os(macOS)
import HealthKit
#endif
#if canImport(WidgetKit)
import WidgetKit
#endif

public enum LoadState: Equatable, Sendable { case loading, loaded, empty, failed(String) }

/// Shared view model for both apps. Owns the active provider and its matching local store.
@MainActor @Observable
public final class AppModel {
    public private(set) var settings: AppSettings
    public private(set) var data = HealthDataset()
    public private(set) var analysis: HealthAnalysis?
    public private(set) var state: LoadState = .loading
    public private(set) var store: LocalStore
    public private(set) var companion: SyncPayload.Summary?
    public private(set) var syncStatus = "Not started"
    /// Apple's own Activity ring values, read-only. Nil in demo mode or when unavailable.
    public private(set) var appleActivity: String?
    private var lastSentSummary: SyncPayload.Summary?
    /// Bumped when local records change so views re-read the store.
    public private(set) var storeRevision = 0

    private let settingsStore: SettingsStore
    private let inMemory: Bool
    private var transport: SyncTransport?
    private var inbox = SyncInbox()
    private var loadGeneration = 0
    #if canImport(HealthKit) && !os(macOS)
    private let healthKit = HealthKitDataProvider()
    private var observing = false
    #endif

    public init(settingsStore: SettingsStore = SettingsStore(), transport: SyncTransport? = nil, inMemory: Bool = false,
                configure: ((inout AppSettings) -> Void)? = nil) {
        self.settingsStore = settingsStore
        self.inMemory = inMemory
        var loaded = settingsStore.load()
        configure?(&loaded)
        settings = loaded
        store = LocalStore(space: loaded.shared.demoMode ? .demo : .personal, inMemory: inMemory)
        self.transport = transport
        transport?.onReceive = { [weak self] message in self?.receive(message) }
        transport?.activate()
        syncStatus = transport?.statusDescription ?? "Not available"
    }

    public var isDemo: Bool { settings.shared.demoMode }
    public var units: UnitSystem { settings.shared.units }

    public var provider: HealthDataProvider {
        if isDemo { return SimulatedHealthDataProvider(config: settings.shared.simulation) }
        #if canImport(HealthKit) && !os(macOS)
        return healthKit
        #else
        return SimulatedHealthDataProvider(config: settings.shared.simulation)
        #endif
    }

    public func refresh() async {
        loadGeneration += 1
        let generation = loadGeneration
        let provider = provider
        let settings = settings.shared
        let checkIns = store.checkIns()
        let extra = store.workouts()
        if analysis == nil { state = .loading }
        do {
            let (dataset, result) = try await Self.compute(provider, settings: settings, checkIns: checkIns, localWorkouts: extra)
            guard generation == loadGeneration else { return }
            data = dataset
            analysis = result
            state = dataset.isEmpty ? .empty : .loaded
            publishWidget()
            publishSummary()
            await loadAppleActivity()
        } catch {
            guard generation == loadGeneration else { return }
            data = HealthDataset()
            analysis = nil
            state = .failed(error.localizedDescription)
        }
        syncStatus = transport?.statusDescription ?? "Not available"
    }

    /// Runs off the main actor.
    private nonisolated static func compute(_ provider: HealthDataProvider, settings: SharedSettings, checkIns: [Date: CheckIn],
                                            localWorkouts: [WorkoutSummary]) async throws -> (HealthDataset, HealthAnalysis) {
        var data = try await provider.load(days: 90, now: .now, calendar: .current)
        // Demo workouts the user ran in this app join the demo history. Real ones already come from HealthKit.
        if provider.origin == .simulated {
            data.workouts = (localWorkouts + data.workouts).sorted { $0.start > $1.start }
        }
        return (data, HealthAnalysis.analyze(data, settings: settings, checkIns: checkIns))
    }

    public func requestHealthAccess() async {
        do {
            try await provider.requestAuthorization(for: Set(HealthFeature.allCases))
            #if canImport(HealthKit) && !os(macOS)
            if !isDemo && !observing {
                observing = true
                healthKit.observeChanges { [weak self] in Task { @MainActor in await self?.refresh() } }
            }
            #endif
            await refresh()
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    public func update(_ change: (inout AppSettings) -> Void, sync: Bool = true) {
        let before = settings
        change(&settings)
        guard settings != before else { return }
        settingsStore.save(settings)
        if settings.shared.demoMode != before.shared.demoMode {
            store = LocalStore(space: settings.shared.demoMode ? .demo : .personal, inMemory: inMemory)
            // Drop the other mode's data immediately so the two never share a screen.
            data = HealthDataset()
            analysis = nil
            storeRevision += 1
        }
        if sync && settings.shared != before.shared {
            try? transport?.send(SyncInbox.encode(SyncPayload(settings: settings.shared)), delivery: .latestState)
        }
        if settings.shared != before.shared || settings.showRealValuesOnWidgets != before.showRealValuesOnWidgets {
            Task { await refresh() }
        }
        if settings.reminders != before.reminders || settings.quietHours != before.quietHours {
            let planned = ReminderPlanner.plan(settings.reminders, quiet: settings.quietHours)
            Task { await NotificationScheduler.apply(planned) }
        }
    }

    // MARK: Local records

    public func save(_ checkIn: CheckIn) { store.save(checkIn); storeRevision += 1; Task { await refresh() } }
    public func addJournal(_ text: String, mood: Int) { store.addJournal(text, mood: mood); storeRevision += 1 }
    public func deleteJournal(_ id: UUID) { store.deleteJournal(id); storeRevision += 1 }
    public func addBreathing(seconds: Double) { store.addBreathing(seconds: seconds); storeRevision += 1 }
    public func record(_ workout: WorkoutSummary) {
        if !store.save(workout) && workout.isSimulated {
            // A simulator workout run with demo mode off still belongs to the demo space only.
            LocalStore(space: .demo, inMemory: inMemory).save(workout)
        }
        storeRevision += 1
        Task { await refresh() }
    }
    public var todayCheckIn: CheckIn {
        let day = analysis?.today ?? Calendar.current.startOfDay(for: .now)
        return store.checkIns()[day] ?? CheckIn(day: day)
    }

    public func exportFile() throws -> URL {
        let export = DataExport(exportedAt: .now, isDemoData: isDemo, days: data.days, workouts: data.workouts,
                                checkIns: store.checkIns().values.sorted { $0.day < $1.day },
                                journal: store.journal().map { "\($0.date.formatted(.iso8601)) \($0.text)" })
        let url = URL.temporaryDirectory.appending(path: isDemo ? "vital-demo-export.json" : "vital-export.json")
        var options: Data.WritingOptions = [.atomic]
        #if os(iOS) || os(watchOS)
        options.insert(.completeFileProtection)
        #endif
        try export.json().write(to: url, options: options)
        return url
    }

    /// Erases both local stores, preferences, widget snapshot, exports and pending reminders.
    public func deleteAllLocalData() async {
        for space in LocalStore.Space.allCases {
            let target = space == store.space ? store : LocalStore(space: space, inMemory: inMemory)
            target.deleteAll()
        }
        for name in ["vital-demo-export.json", "vital-export.json"] {
            try? FileManager.default.removeItem(at: URL.temporaryDirectory.appending(path: name))
        }
        settingsStore.erase()
        settingsStore.defaults.removeObject(forKey: WidgetSnapshot.key)
        let seen = settings.hasSeenWelcome
        settings = AppSettings()
        settings.hasSeenWelcome = seen
        settingsStore.save(settings)
        store = LocalStore(space: settings.shared.demoMode ? .demo : .personal, inMemory: inMemory)
        storeRevision += 1
        await NotificationScheduler.apply([])
        await refresh()
    }

    private func loadAppleActivity() async {
        appleActivity = nil
        #if canImport(HealthKit) && !os(macOS)
        guard !isDemo, let s = try? await healthKit.activitySummary() else { return }
        let move = Int(s.activeEnergyBurned.doubleValue(for: .kilocalorie()))
        let moveGoal = Int(s.activeEnergyBurnedGoal.doubleValue(for: .kilocalorie()))
        let exercise = Int(s.appleExerciseTime.doubleValue(for: .minute()))
        let stand = Int(s.appleStandHours.doubleValue(for: .count()))
        appleActivity = "Move \(move) of \(moveGoal) kcal · Exercise \(exercise) min · Stand \(stand) h"
        #endif
    }

    // MARK: Sync and widgets

    private func publishWidget() {
        guard let analysis else { return }
        analysis.widgetSnapshot(data, settings: settings).write(to: settingsStore.defaults)
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }

    private func publishSummary() {
        guard let analysis else { return }
        let summary = SyncPayload.Summary(wellness: analysis.wellness?.score, recovery: analysis.recovery?.score, isDemo: isDemo, day: analysis.today)
        // Queue only real changes; every refresh would otherwise pile up identical transfers.
        guard summary != lastSentSummary else { return }
        lastSentSummary = summary
        try? transport?.send(SyncInbox.encode(SyncPayload(summary: summary)), delivery: .guaranteed)
    }

    public func sendWorkoutStatus(_ status: String) {
        try? transport?.send(SyncInbox.encode(SyncPayload(workoutStatus: status)), delivery: .immediate)
    }
    public private(set) var companionWorkoutStatus: String?

    private func receive(_ message: [String: Any]) {
        let (result, payload) = inbox.receive(message)
        if result == .versionMismatch { syncStatus = "Update both apps: sync versions differ"; return }
        guard result == .accepted, let payload else { return }
        if let incoming = payload.settings { update({ $0.shared = incoming }, sync: false) }
        if let summary = payload.summary { companion = summary }
        if let status = payload.workoutStatus { companionWorkoutStatus = status }
        syncStatus = transport?.statusDescription ?? syncStatus
    }
}
