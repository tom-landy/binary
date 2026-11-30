import ActivityKit
import AppIntents
import Foundation
import SwiftData
import WidgetKit

struct HabitChoice: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Habit"
    static let defaultQuery = HabitChoices()
    var id: UUID
    var title: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(title)") }
}

struct HabitChoices: EntityQuery {
    @MainActor
    func entities(for identifiers: [UUID]) async throws -> [HabitChoice] {
        try await suggestedEntities().filter { identifiers.contains($0.id) }
    }

    @MainActor
    func suggestedEntities() async throws -> [HabitChoice] {
        let (container, _) = try HabitStore.containerForIntent()
        let context = container.mainContext
        return try context.fetch(FetchDescriptor<Habit>(sortBy: [SortDescriptor(\.title)]))
            .filter { $0.minutes == 0 }
            .map { HabitChoice(id: $0.id, title: $0.title) }
    }
}

struct LogHabit: AppIntent {
    static let title: LocalizedStringResource = "Log Habit in Binary"

    @Parameter(title: "Habit") var habit: HabitChoice

    @Parameter(title: "Toggle Existing Completion", default: false) var toggle: Bool

    init() {}
    init(habit: HabitChoice) {
        self.habit = habit
        self.toggle = true
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        let (container, isSynced) = try HabitStore.containerForIntent()
        let context = container.mainContext
        let id = habit.id
        let descriptor = FetchDescriptor<Habit>(predicate: #Predicate { $0.id == id })
        let today = Date.now
        if let record = try context.fetch(descriptor).first, record.minutes == 0, record.scheduled(today) {
            let nextValue = !toggle || !record.completed(today)
            try record.setCompleted(nextValue, date: today, in: context)
            if isSynced {
                HabitStore.recordAppEdit(habitID: record.id, date: today)
            } else {
                HabitStore.queueWidgetSync(habitID: record.id, date: today, completed: nextValue)
            }
        }
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

struct StartFocus: LiveActivityIntent {
    static let title: LocalizedStringResource = "Start Binary Focus"
    static let description = IntentDescription("Resumes a paused timer, or starts a Work round.")

    @MainActor
    func perform() async throws -> some IntentResult {
        let focus = FocusEngine.shared
        focus.reload()
        // Already running: nothing to do. Otherwise resume, or finish an expired interval and start the next.
        if let end = focus.session.end, end > .now { return .result() }
        _ = try await ToggleFocus().perform()
        return .result()
    }
}

struct ToggleFocus: LiveActivityIntent {
    static let title: LocalizedStringResource = "Pause or Resume Binary Focus"

    @MainActor
    func perform() async throws -> some IntentResult {
        let focus = FocusEngine.shared
        focus.reload()
        if let end = focus.session.end, end <= .now {
            // The interval finished while Binary wasn't running. Log it if scheduled on its intended day, then start the next one.
            if focus.session.phase == .work, let id = focus.session.habitID {
                let targetDate = focus.session.completionDate(fallback: end)
                let (container, isSynced) = try HabitStore.containerForIntent()
                let context = container.mainContext
                let descriptor = FetchDescriptor<Habit>(predicate: #Predicate { $0.id == id })
                if let record = try context.fetch(descriptor).first, record.scheduled(targetDate) {
                    try record.setCompleted(true, date: targetDate, in: context)
                    if isSynced {
                        HabitStore.recordAppEdit(habitID: record.id, date: targetDate)
                    } else {
                        HabitStore.queueWidgetSync(habitID: record.id, date: targetDate, completed: true)
                    }
                }
            }
            focus.advance(autoStart: true)
            await focus.syncActivity(allowStart: true)
            WidgetCenter.shared.reloadAllTimelines()
            return .result()
        }
        focus.toggle()
        await focus.syncActivity(allowStart: true)
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

struct BinaryShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartFocus(),
            phrases: ["Start focus in \(.applicationName)"],
            shortTitle: "Start Focus",
            systemImageName: "timer"
        )
        AppShortcut(
            intent: LogHabit(),
            phrases: ["Log a habit in \(.applicationName)"],
            shortTitle: "Log Habit",
            systemImageName: "checkmark.circle"
        )
    }
}

struct BinaryFocusFilter: SetFocusFilterIntent {
    static let title: LocalizedStringResource = "Binary Focus Preset"

    @Parameter(title: "Work Minutes", default: 25, inclusiveRange: (1, 180))
    var minutes: Int

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(minutes)-minute timer")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        let focus = FocusEngine.shared
        focus.reload()
        if !focus.session.inProgress && focus.session.habitID == nil {
            focus.configure(work: minutes, rest: focus.session.rest)
            WidgetCenter.shared.reloadAllTimelines()
        }
        return .result()
    }
}
