import Foundation
import SwiftData

@Model public final class CheckInRecord {
    @Attribute(.unique) public var day: Date
    public var data: Data
    public init(day: Date, data: Data) { self.day = day; self.data = data }
}

@Model public final class JournalRecord {
    public var id: UUID
    public var date: Date
    public var text: String
    public var mood: Int
    public init(date: Date, text: String, mood: Int) { id = UUID(); self.date = date; self.text = text; self.mood = mood }
}

@Model public final class BreathingRecord {
    public var date: Date
    public var seconds: Double
    public init(date: Date, seconds: Double) { self.date = date; self.seconds = seconds }
}

@Model public final class WorkoutRecord {
    @Attribute(.unique) public var id: UUID
    public var start: Date
    public var data: Data
    public init(id: UUID, start: Date, data: Data) { self.id = id; self.start = start; self.data = data }
}

public struct JournalItem: Identifiable, Sendable, Hashable {
    public var id: UUID
    public var date: Date
    public var text: String
    public var mood: Int
}

/// Local-only storage. Demo and personal records live in separate files and are never merged.
@MainActor
public final class LocalStore {
    public enum Space: String, CaseIterable, Sendable { case demo, personal }
    public let space: Space
    private let container: ModelContainer
    private var context: ModelContext { container.mainContext }
    /// True when the on-disk store could not be opened and nothing will persist.
    public private(set) var isTemporary = false

    public static var directory: URL {
        URL.applicationSupportDirectory.appending(path: "VitalStore", directoryHint: .isDirectory)
    }

    public init(space: Space, inMemory: Bool = false) {
        self.space = space
        let schema = Schema([CheckInRecord.self, JournalRecord.self, BreathingRecord.self, WorkoutRecord.self])
        var built: ModelContainer?
        if !inMemory {
            var dir = Self.directory
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? dir.setResourceValues(values)
            #if os(iOS) || os(watchOS)
            try? FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: dir.path)
            #endif
            let config = ModelConfiguration(schema: schema, url: dir.appending(path: "\(space.rawValue).store"), cloudKitDatabase: .none)
            built = try? ModelContainer(for: schema, configurations: config)
        }
        if let built {
            container = built
        } else {
            isTemporary = !inMemory
            container = try! ModelContainer(for: schema, configurations: ModelConfiguration(UUID().uuidString, schema: schema, isStoredInMemoryOnly: true))
        }
    }

    private func fetch<T: PersistentModel>(_ type: T.Type) -> [T] { (try? context.fetch(FetchDescriptor<T>())) ?? [] }
    private func commit() { try? context.save() }

    public func checkIns() -> [Date: CheckIn] {
        var out: [Date: CheckIn] = [:]
        for r in fetch(CheckInRecord.self) { out[r.day] = try? JSONDecoder().decode(CheckIn.self, from: r.data) }
        return out
    }
    public func save(_ checkIn: CheckIn) {
        guard let data = try? JSONEncoder().encode(checkIn) else { return }
        if let existing = fetch(CheckInRecord.self).first(where: { $0.day == checkIn.day }) { existing.data = data }
        else { context.insert(CheckInRecord(day: checkIn.day, data: data)) }
        commit()
    }

    public func journal() -> [JournalItem] {
        fetch(JournalRecord.self).sorted { $0.date > $1.date }.map { JournalItem(id: $0.id, date: $0.date, text: $0.text, mood: $0.mood) }
    }
    public func addJournal(_ text: String, mood: Int, date: Date = .now) {
        context.insert(JournalRecord(date: date, text: text, mood: mood))
        commit()
    }
    public func deleteJournal(_ id: UUID) {
        for r in fetch(JournalRecord.self) where r.id == id { context.delete(r) }
        commit()
    }

    public func breathingSessions() -> [(date: Date, seconds: Double)] {
        fetch(BreathingRecord.self).sorted { $0.date > $1.date }.map { ($0.date, $0.seconds) }
    }
    public func addBreathing(seconds: Double, date: Date = .now) {
        context.insert(BreathingRecord(date: date, seconds: seconds))
        commit()
    }

    public func workouts() -> [WorkoutSummary] {
        fetch(WorkoutRecord.self).sorted { $0.start > $1.start }.compactMap { try? JSONDecoder().decode(WorkoutSummary.self, from: $0.data) }
    }
    /// Enforces the boundary: simulated workouts only in the demo space, real only in personal.
    @discardableResult
    public func save(_ workout: WorkoutSummary) -> Bool {
        guard workout.isSimulated == (space == .demo), let data = try? JSONEncoder().encode(workout) else { return false }
        context.insert(WorkoutRecord(id: workout.id, start: workout.start, data: data))
        commit()
        return true
    }

    public func deleteAll() {
        try? context.delete(model: CheckInRecord.self)
        try? context.delete(model: JournalRecord.self)
        try? context.delete(model: BreathingRecord.self)
        try? context.delete(model: WorkoutRecord.self)
        commit()
    }
}
