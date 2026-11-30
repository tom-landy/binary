import ActivityKit
import Foundation
import Observation
import UserNotifications

enum FocusPhase: String, Codable, Sendable {
    case work = "Work"
    case rest = "Rest"
}

struct FocusActivity: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var phase: String
        var end: Date?
        var seconds: Int
        /// Length of the whole interval in seconds, for progress bars.
        var total: Int = 0
        /// Active theme RGB, stored in ContentState so theme changes update live.
        var tint: UInt32 = Theme.violet.rgb
    }

    var habit: String
}

struct FocusSession: Codable, Equatable, Sendable {
    var phase = FocusPhase.work
    var work = 25
    var rest = 5
    var seconds: Double = 1500
    var end: Date?
    var habitID: UUID?
    var habitTitle: String?
    /// Updated Work duration from editing a habit mid-session, applied on Reset or next Work round.
    var nextWork: Int?
    /// Timestamp when the current Work round started, so midnight rollovers log on the intended day.
    var startedDay: Date?

    func remaining(at date: Date = .now) -> Double {
        max(0, end?.timeIntervalSince(date) ?? seconds)
    }

    /// Interval length in seconds for the current phase.
    var total: Int { (phase == .work ? work : rest) * 60 }

    /// True once an interval is running or paused partway through.
    var inProgress: Bool {
        end != nil || seconds < Double(total)
    }

    /// The intended calendar date to credit when the current Work round completes.
    func completionDate(fallback: Date) -> Date {
        startedDay ?? fallback
    }

    func activityState(tint: UInt32 = Theme.current.rgb) -> FocusActivity.ContentState {
        FocusActivity.ContentState(
            phase: phase.rawValue,
            end: end,
            seconds: Int(ceil(remaining())),
            total: total,
            tint: tint
        )
    }

    /// Formats remaining seconds as MM:SS under an hour, or H:MM:SS for 60+ minutes.
    static func clockString(_ seconds: Double) -> String {
        let rounded = max(0, Int(ceil(seconds)))
        let hours = rounded / 3600
        let minutes = (rounded % 3600) / 60
        let secs = rounded % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%02d:%02d", minutes, secs)
    }

    mutating func advance(at date: Date, autoStart: Bool) {
        phase = phase == .work ? .rest : .work
        if phase == .work, let pending = nextWork {
            work = pending
            nextWork = nil
        }
        seconds = Double((phase == .work ? work : rest) * 60)
        end = autoStart ? date.addingTimeInterval(seconds) : nil
        startedDay = (phase == .work && autoStart) ? date : nil
    }
}

@MainActor
@Observable
final class FocusEngine {
    static let shared = FocusEngine()
    private let defaults = UserDefaults(suiteName: HabitStore.groupID) ?? .standard
    private let key = "focusSession"
    private(set) var session = FocusSession()

    init() { reload() }

    func reload() {
        if let data = defaults.data(forKey: key),
           let saved = try? JSONDecoder().decode(FocusSession.self, from: data) {
            if saved != session { session = saved }
        }
    }

    func configure(work: Int, rest: Int, habit: Habit? = nil, autoStart: Bool = false) {
        let now = Date.now
        let duration = Double(work * 60)
        session = FocusSession(
            phase: .work,
            work: work,
            rest: rest,
            seconds: duration,
            end: autoStart ? now.addingTimeInterval(duration) : nil,
            habitID: habit?.id,
            habitTitle: habit?.title,
            nextWork: nil,
            startedDay: autoStart ? now : nil
        )
        persist()
    }

    func reset() {
        if let pending = session.nextWork {
            session.work = pending
            session.nextWork = nil
        }
        session.phase = .work
        session.seconds = Double(session.work * 60)
        session.end = nil
        session.startedDay = nil
        persist()
    }

    func toggle() {
        let now = Date.now
        if session.end != nil {
            session.seconds = session.remaining(at: now)
            session.end = nil
        } else {
            let duration = session.seconds > 0 ? session.seconds : Double(session.total)
            session.seconds = duration
            session.end = now.addingTimeInterval(duration)
            if session.phase == .work && session.startedDay == nil {
                session.startedDay = now
            }
        }
        persist()
    }

    func advance(at date: Date = .now, autoStart: Bool = false) {
        session.advance(at: date, autoStart: autoStart)
        persist()
    }

    /// Keeps the active or loaded session in sync when a habit is edited.
    func syncHabit(_ habit: Habit) {
        guard session.habitID == habit.id else { return }
        if habit.minutes == 0 {
            clearHabit(id: habit.id)
            return
        }
        session.habitTitle = habit.title
        if !session.inProgress {
            session.phase = .work
            session.work = habit.minutes
            session.nextWork = nil
            session.seconds = Double(habit.minutes * 60)
        } else {
            session.nextWork = (habit.minutes == session.work) ? nil : habit.minutes
        }
        persist()
    }

    /// Detaches a deleted or cleared habit from the focus session.
    func clearHabit(id: UUID? = nil) {
        if let id, session.habitID != id { return }
        guard session.habitID != nil else { return }
        session.habitID = nil
        session.habitTitle = nil
        session.nextWork = nil
        if !session.inProgress {
            session.phase = .work
            session.seconds = Double(session.work * 60)
            session.startedDay = nil
        }
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(session) {
            defaults.set(data, forKey: key)
        }
        refreshReminder()
    }

    func refreshReminder() {
        let center = UNUserNotificationCenter.current()
        let identifier = "binary.focus.end"
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        guard defaults.bool(forKey: "focusReminders"),
              let end = session.end, end > .now else { return }

        let content = UNMutableNotificationContent()
        content.title = session.phase == .work ? "Work done" : "Rest done"
        if let habitTitle = session.habitTitle {
            content.body = "\(habitTitle) finished."
        } else {
            content.body = "Time for the next round."
        }
        if defaults.string(forKey: "chime") != "Off" { content.sound = .default }
        let trigger = UNTimeIntervalNotificationTrigger(
            timeInterval: max(1, end.timeIntervalSinceNow),
            repeats: false
        )
        center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
    }

    /// Updates matching Live Activities, ends mismatched ones, and optionally starts one when running.
    func syncActivity(allowStart: Bool) async {
        let targetHabit = session.habitTitle ?? ""
        let content = ActivityContent(state: session.activityState(), staleDate: session.end)
        var hasMatching = false

        for activity in Activity<FocusActivity>.activities {
            if activity.attributes.habit == targetHabit {
                hasMatching = true
                await activity.update(content)
            } else {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }

        if allowStart, !hasMatching, session.end != nil {
            try? startActivity()
        }
    }

    func startActivity() throws {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let content = ActivityContent(state: session.activityState(), staleDate: session.end)
        _ = try Activity<FocusActivity>.request(
            attributes: FocusActivity(habit: session.habitTitle ?? ""),
            content: content,
            pushType: nil
        )
    }

    func endActivity() async {
        for activity in Activity<FocusActivity>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }
}
