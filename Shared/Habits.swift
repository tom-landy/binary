import Foundation
import SwiftData

@Model
final class Habit {
    var id = UUID()
    var title = ""
    var minutes = 0
    var weekdays = 127
    var createdAt = Date.now
    @Relationship(deleteRule: .cascade, inverse: \HabitLog.habit)
    var logs: [HabitLog]?

    init(title: String, minutes: Int, weekdays: Int) {
        self.title = title
        self.minutes = minutes
        self.weekdays = weekdays
    }

    func scheduled(_ date: Date, calendar: Calendar = .current) -> Bool {
        let day = calendar.component(.weekday, from: date)
        return weekdays & (1 << (day - 1)) != 0
    }

    /// A short description of a weekday bitmask (bit 0 = Sunday).
    static func scheduleText(_ weekdays: Int, calendar: Calendar = .current) -> String {
        switch weekdays {
        case 127: return "Daily"
        case 62: return "Weekdays"
        case 65: return "Weekends"
        default:
            return calendar.orderedWeekdays
                .filter { weekdays & (1 << $0) != 0 }
                .map { calendar.shortWeekdaySymbols[$0] }
                .joined(separator: ", ")
        }
    }

    /// Start-of-day dates this habit was logged on.
    func loggedDays(calendar: Calendar = .current) -> Set<Date> {
        Set((logs ?? []).map { calendar.startOfDay(for: $0.date) })
    }

    /// Whether the habit existed and was due on this day.
    func due(on day: Date, calendar: Calendar = .current) -> Bool {
        scheduled(day, calendar: calendar) && calendar.startOfDay(for: createdAt) <= calendar.startOfDay(for: day)
    }

    /// Consecutive days, counting back from today, on which every due habit was logged.
    /// Today counts once it is complete but never breaks the run while it is still in progress.
    /// Days with nothing due are skipped.
    static func perfectStreak(_ habits: [Habit], today: Date = .now, calendar: Calendar = .current) -> Int {
        guard let earliest = habits.map({ calendar.startOfDay(for: $0.createdAt) }).min() else { return 0 }
        let logged = Dictionary(habits.map { ($0.id, $0.loggedDays(calendar: calendar)) }, uniquingKeysWith: { $0.union($1) })
        var day = calendar.startOfDay(for: today)
        var streak = 0
        var offset = 0
        while day >= earliest && offset < 10_000 {
            let due = habits.filter { $0.due(on: day, calendar: calendar) }
            if !due.isEmpty {
                if due.allSatisfy({ logged[$0.id]?.contains(day) == true }) {
                    streak += 1
                } else if offset > 0 {
                    break
                }
            }
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
            offset += 1
        }
        return streak
    }

    func completed(_ date: Date, calendar: Calendar = .current) -> Bool {
        (logs ?? []).contains { calendar.isDate($0.date, inSameDayAs: date) }
    }

    func setCompleted(_ value: Bool, date: Date, in context: ModelContext, calendar: Calendar = .current) throws {
        let matches = (logs ?? []).filter { calendar.isDate($0.date, inSameDayAs: date) }
        if value {
            if matches.isEmpty {
                context.insert(HabitLog(date: date, habit: self))
            }
        } else {
            for log in matches { context.delete(log) }
        }
        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }
}

@Model
final class HabitLog {
    var date = Date.now
    var habit: Habit?

    init(date: Date, habit: Habit) {
        self.date = date
        self.habit = habit
    }
}

/// Records a widget-process write so the main app can re-commit it into its CloudKit-backed context.
struct PendingHabitSync: Codable, Sendable {
    var habitID: UUID
    var date: Date
    var completed: Bool
    var recordedAt: Date = .now
}

@MainActor
enum HabitStore {
    nonisolated static let cloudID = "iCloud.com.warhound.binary"
    nonisolated static let groupID = "group.com.warhound.binary"
    private static let pendingSyncKey = "pendingWidgetHabitSync"
    private static let localEditsKey = "habitLocalEditTimestamps"
    static let schema = Schema([Habit.self, HabitLog.self])

    private static var cached: ModelContainer?
    private static var cachedSynced = false

    static func make(sync: Bool) throws -> ModelContainer {
        #if os(watchOS)
        let group: ModelConfiguration.GroupContainer = .none
        #else
        let group: ModelConfiguration.GroupContainer = .identifier(groupID)
        #endif
        let configuration = ModelConfiguration(
            schema: schema,
            groupContainer: group,
            cloudKitDatabase: sync ? .private(cloudID) : .none
        )
        return try ModelContainer(for: schema, configurations: configuration)
    }

    /// Registers the active app's primary container so in-process AppIntents reuse it instead of opening a second one.
    static func register(_ container: ModelContainer, synced: Bool) {
        cached = container
        cachedSynced = synced
    }

    /// Returns a cached container for the current process, opening one if needed.
    static func shared(sync: Bool) throws -> ModelContainer {
        if let cached { return cached }
        let container = try make(sync: sync)
        cached = container
        cachedSynced = sync
        return container
    }

    /// Opens or reuses the right container for AppIntents: CloudKit-backed in the main app, local in the widget extension.
    static func containerForIntent() throws -> (container: ModelContainer, isSynced: Bool) {
        if let cached { return (cached, cachedSynced) }
        #if WIDGET_EXTENSION
        let container = try make(sync: false)
        cached = container
        cachedSynced = false
        return (container, false)
        #else
        do {
            let container = try make(sync: true)
            cached = container
            cachedSynced = true
            return (container, true)
        } catch {
            let container = try make(sync: false)
            cached = container
            cachedSynced = false
            return (container, false)
        }
        #endif
    }

    private static func editKey(habitID: UUID, date: Date) -> String {
        let day = Calendar.current.startOfDay(for: date)
        return "\(habitID.uuidString)-\(Int(day.timeIntervalSince1970))"
    }

    /// Records a newer completion change made directly through the synced store and drops any older queued widget action.
    static func recordAppEdit(habitID: UUID, date: Date, at timestamp: Date = .now) {
        guard let defaults = UserDefaults(suiteName: groupID) else { return }
        let key = editKey(habitID: habitID, date: date)
        var edits = (defaults.data(forKey: localEditsKey).flatMap {
            try? JSONDecoder().decode([String: Date].self, from: $0)
        }) ?? [:]
        edits[key] = timestamp
        // Keep only recent entries so defaults stay tiny.
        let cutoff = timestamp.addingTimeInterval(-14 * 86_400)
        edits = edits.filter { $0.value >= cutoff }
        if let encoded = try? JSONEncoder().encode(edits) {
            defaults.set(encoded, forKey: localEditsKey)
        }

        if let data = defaults.data(forKey: pendingSyncKey),
           var queue = try? JSONDecoder().decode([PendingHabitSync].self, from: data) {
            queue.removeAll {
                $0.habitID == habitID &&
                    Calendar.current.isDate($0.date, inSameDayAs: date) &&
                    $0.recordedAt <= timestamp
            }
            if queue.isEmpty {
                defaults.removeObject(forKey: pendingSyncKey)
            } else if let encoded = try? JSONEncoder().encode(queue) {
                defaults.set(encoded, forKey: pendingSyncKey)
            }
        }
    }

    /// Queues a local widget write so the main app re-saves it into CloudKit on its next foreground wake.
    static func queueWidgetSync(habitID: UUID, date: Date, completed: Bool, at timestamp: Date = .now) {
        guard let defaults = UserDefaults(suiteName: groupID) else { return }
        var queue = (defaults.data(forKey: pendingSyncKey).flatMap {
            try? JSONDecoder().decode([PendingHabitSync].self, from: $0)
        }) ?? []
        let day = Calendar.current.startOfDay(for: date)
        queue.removeAll { $0.habitID == habitID && Calendar.current.isDate($0.date, inSameDayAs: day) }
        queue.append(PendingHabitSync(habitID: habitID, date: date, completed: completed, recordedAt: timestamp))
        if let encoded = try? JSONEncoder().encode(queue) {
            defaults.set(encoded, forKey: pendingSyncKey)
        }
    }

    /// Re-commits queued widget mutations through the CloudKit-backed context so iCloud history exports them.
    /// Skips stale entries superseded by newer edits and retains entries whose fetch or save fails for retry.
    static func drainWidgetSync(into context: ModelContext) {
        guard let defaults = UserDefaults(suiteName: groupID),
              let data = defaults.data(forKey: pendingSyncKey),
              let queue = try? JSONDecoder().decode([PendingHabitSync].self, from: data),
              !queue.isEmpty else { return }

        let localEdits = (defaults.data(forKey: localEditsKey).flatMap {
            try? JSONDecoder().decode([String: Date].self, from: $0)
        }) ?? [:]

        var retryQueue: [PendingHabitSync] = []
        var didMutate = false

        for item in queue {
            let key = editKey(habitID: item.habitID, date: item.date)
            if let newerEdit = localEdits[key], newerEdit >= item.recordedAt {
                continue
            }

            let id = item.habitID
            let descriptor = FetchDescriptor<Habit>(predicate: #Predicate { $0.id == id })
            let fetched: [Habit]
            do {
                fetched = try context.fetch(descriptor)
            } catch {
                // Keep failed fetches in the queue so they can be retried later.
                retryQueue.append(item)
                continue
            }

            guard let habit = fetched.first else { continue }
            let matches = (habit.logs ?? []).filter { Calendar.current.isDate($0.date, inSameDayAs: item.date) }
            if let latestLog = matches.map(\.date).max(), latestLog > item.recordedAt {
                // A newer completion (e.g., from another device via iCloud) supersedes this widget write.
                continue
            }

            for log in matches {
                context.delete(log)
                didMutate = true
            }
            if item.completed {
                context.insert(HabitLog(date: item.date, habit: habit))
                didMutate = true
            }
        }

        if didMutate {
            do {
                try context.save()
                savePendingQueue(retryQueue, to: defaults)
            } catch {
                context.rollback()
            }
        } else {
            savePendingQueue(retryQueue, to: defaults)
        }
    }

    private static func savePendingQueue(_ queue: [PendingHabitSync], to defaults: UserDefaults) {
        if queue.isEmpty {
            defaults.removeObject(forKey: pendingSyncKey)
        } else if let encoded = try? JSONEncoder().encode(queue) {
            defaults.set(encoded, forKey: pendingSyncKey)
        }
    }
}

extension Calendar {
    /// Weekday indexes (0 = Sunday) in the order the user's locale starts the week.
    var orderedWeekdays: [Int] {
        (0..<7).map { (firstWeekday - 1 + $0) % 7 }
    }
}
