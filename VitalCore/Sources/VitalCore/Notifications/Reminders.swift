import Foundation
#if canImport(UserNotifications)
import UserNotifications
#endif

public enum ReminderCategory: String, Codable, Sendable, CaseIterable, Identifiable {
    case activity, bedtime, mindfulness, workout, dailyReview, weeklySummary, goals
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .activity: "Activity"
        case .bedtime: "Bedtime"
        case .mindfulness: "Mindfulness"
        case .workout: "Workout"
        case .dailyReview: "Daily wellness review"
        case .weeklySummary: "Weekly trend summary"
        case .goals: "Goal check"
        }
    }
    /// Neutral wording; no health values in the notification text.
    public var message: String {
        switch self {
        case .activity: "A short walk could fit in around now."
        case .bedtime: "Your chosen wind-down time is here."
        case .mindfulness: "Take a few minutes to breathe if you like."
        case .workout: "Your planned workout time is here."
        case .dailyReview: "Your daily wellness review is ready to open."
        case .weeklySummary: "See how this week compared with last."
        case .goals: "Check in on today's goals."
        }
    }
}

public enum ReminderFrequency: String, Codable, Sendable, CaseIterable { case daily, weekdays, weekly }

public struct Reminder: Codable, Sendable, Hashable, Identifiable {
    public var category: ReminderCategory
    public var enabled: Bool
    public var hour: Int
    public var minute: Int
    public var frequency: ReminderFrequency
    public var id: String { category.rawValue }

    public static var defaults: [Reminder] {
        let times: [ReminderCategory: (Int, ReminderFrequency)] = [
            .activity: (14, .weekdays), .bedtime: (22, .daily), .mindfulness: (12, .daily), .workout: (17, .weekdays),
            .dailyReview: (9, .daily), .weeklySummary: (10, .weekly), .goals: (19, .daily)]
        return ReminderCategory.allCases.map {
            Reminder(category: $0, enabled: false, hour: times[$0]!.0, minute: 0, frequency: times[$0]!.1)
        }
    }
}

public struct QuietHours: Codable, Sendable, Hashable {
    public var enabled = true
    public var startHour = 22
    public var endHour = 7
    public init() {}
    public func contains(hour: Int) -> Bool {
        guard enabled, startHour != endHour else { return false }
        return startHour < endHour ? (startHour..<endHour).contains(hour) : hour >= startHour || hour < endHour
    }
}

public struct PlannedNotification: Sendable, Hashable {
    public var id: String
    public var category: ReminderCategory
    public var hour: Int
    public var minute: Int
    public var weekday: Int?
}

public enum ReminderPlanner {
    /// Reminders inside quiet hours are skipped, except bedtime which the user timed deliberately.
    public static func plan(_ reminders: [Reminder], quiet: QuietHours) -> [PlannedNotification] {
        reminders.filter { $0.enabled && ($0.category == .bedtime || !quiet.contains(hour: $0.hour)) }.flatMap { r -> [PlannedNotification] in
            let weekdays: [Int?] = switch r.frequency {
            case .daily: [nil]
            case .weekdays: [2, 3, 4, 5, 6]
            case .weekly: [1]
            }
            return weekdays.map {
                PlannedNotification(id: "\(r.category.rawValue)-\($0 ?? 0)", category: r.category, hour: r.hour, minute: r.minute, weekday: $0)
            }
        }
    }
}

#if canImport(UserNotifications)
public enum NotificationScheduler {
    public static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    public static func apply(_ planned: [PlannedNotification]) async {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        for p in planned {
            let content = UNMutableNotificationContent()
            content.title = p.category.title
            content.body = p.category.message
            content.sound = .default
            var date = DateComponents()
            date.hour = p.hour
            date.minute = p.minute
            date.weekday = p.weekday
            let trigger = UNCalendarNotificationTrigger(dateMatching: date, repeats: true)
            try? await center.add(UNNotificationRequest(identifier: p.id, content: content, trigger: trigger))
        }
    }
}
#endif
