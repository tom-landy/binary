import ActivityKit
import AudioToolbox
import SwiftData
import SwiftUI
import UIKit
import WidgetKit

@main
struct BinaryApp: App {
    @State private var store: ModelContainer?
    @State private var syncAvailable = true
    @State private var loadError: String?
    @AppStorage("appearance") private var appearance = Appearance.system

    init() { Theme.migrate() }

    var body: some Scene {
        WindowGroup {
            Group {
                if let store {
                    Workspace(syncAvailable: syncAvailable).modelContainer(store)
                } else if let loadError {
                    ContentUnavailableView {
                        Label("Habits unavailable", systemImage: "externaldrive.badge.exclamationmark")
                    } description: {
                        Text(loadError)
                    } actions: {
                        Button("Retry", action: openStore)
                    }
                } else {
                    ProgressView().task { openStore() }
                }
            }
            .background(Theme.background.ignoresSafeArea())
            .preferredColorScheme(appearance.scheme)
        }
    }

    private func openStore() {
        loadError = nil
        do {
            let container = try HabitStore.make(sync: true)
            HabitStore.register(container, synced: true)
            store = container
            syncAvailable = true
        } catch {
            do {
                let container = try HabitStore.make(sync: false)
                HabitStore.register(container, synced: false)
                store = container
                syncAvailable = false
            } catch {
                loadError = error.localizedDescription
            }
        }
    }
}

struct Workspace: View {
    enum Page: Hashable {
        case habits, focus
    }

    /// A change to the timer that would throw away a session in progress.
    enum Replacement: Identifiable {
        case habit(Habit)
        case intervals(work: Int, rest: Int)
        case reset
        case skip
        case clearHabit

        var id: String {
            switch self {
            case .habit(let habit): "habit-\(habit.id)"
            case .intervals(let work, let rest): "intervals-\(work)-\(rest)"
            case .reset: "reset"
            case .skip: "skip"
            case .clearHabit: "clearHabit"
            }
        }
    }

    private struct DeadlineKey: Equatable {
        var active: Bool
        var end: Date?
    }

    let syncAvailable: Bool
    @Environment(\.scenePhase) private var scene
    @Environment(\.modelContext) private var context
    @Environment(\.horizontalSizeClass) private var size
    @Query(sort: \Habit.createdAt) private var habits: [Habit]
    @AppStorage(Theme.key, store: Theme.defaults) private var theme = Theme.violet
    @AppStorage("autoTransition") private var autoTransition = false
    @AppStorage("keepAwake") private var keepAwake = false
    @AppStorage("haptics") private var haptics = "Soft"
    @AppStorage("chime", store: UserDefaults(suiteName: HabitStore.groupID)) private var chime = "Soft"
    @State private var page = Page.habits
    @State private var engine = FocusEngine.shared
    @State private var settings = false
    @State private var replacement: Replacement?
    @State private var failure: String?
    @State private var failedDeadline: Date?

    var body: some View {
        Group {
            if size == .regular {
                HStack(spacing: 0) {
                    habitPane.frame(maxWidth: .infinity)
                    Rectangle().fill(Theme.line).frame(width: 1).ignoresSafeArea()
                    focusPane(showsSettings: false).frame(maxWidth: .infinity)
                }
            } else {
                TabView(selection: $page) {
                    Tab("Today", systemImage: "circle.grid.2x2.fill", value: Page.habits) {
                        habitPane
                    }
                    Tab("Focus", systemImage: "scope", value: Page.focus) {
                        focusPane(showsSettings: true)
                    }
                }
                .toolbarBackground(Theme.background, for: .tabBar)
                .toolbarBackground(.visible, for: .tabBar)
            }
        }
        .background(Theme.background.ignoresSafeArea())
        .foregroundStyle(Theme.text)
        .tint(theme.color)
        .sheet(isPresented: $settings) { SettingsView(syncAvailable: syncAvailable) }
        .confirmationDialog(
            replacementTitle,
            isPresented: Binding(get: { replacement != nil }, set: { if !$0 { replacement = nil } }),
            titleVisibility: .visible,
            presenting: replacement
        ) { change in
            Button(replacementAction(change), role: .destructive) { apply(change) }
        } message: { _ in
            Text("The current \(engine.session.phase.rawValue.lowercased()) interval will be lost.")
        }
        .alert("Binary", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK") { failure = nil }
        } message: { Text(failure ?? "") }
        .task(id: scene) {
            updateIdleTimer()
            guard scene == .active else { return }
            failedDeadline = nil
            if syncAvailable {
                HabitStore.drainWidgetSync(into: context)
            }
            engine.reload()
            await reconcile()
        }
        .task(id: DeadlineKey(active: scene == .active, end: engine.session.end)) {
            guard scene == .active, let end = engine.session.end else { return }
            let remaining = end.timeIntervalSinceNow
            if remaining > 0 {
                try? await Task.sleep(for: .seconds(remaining + 0.05))
            }
            guard !Task.isCancelled else { return }
            engine.reload()
            await reconcile()
        }
        .onChange(of: keepAwake, initial: true) { updateIdleTimer() }
        .onChange(of: engine.session.end) { updateIdleTimer() }
        .onChange(of: theme) {
            WidgetCenter.shared.reloadAllTimelines()
            Task { await engine.syncActivity(allowStart: false) }
        }
    }

    private var habitPane: some View {
        HabitsView(
            habits: habits,
            theme: theme,
            toggle: toggleHabit,
            focus: activateHabit,
            openSettings: { settings = true }
        )
    }

    private func focusPane(showsSettings: Bool) -> some View {
        FocusView(
            engine: engine,
            theme: theme,
            showsSettings: showsSettings,
            openSettings: { settings = true },
            play: play,
            reset: { request(.reset) },
            skip: { request(.skip) },
            clearHabit: { request(.clearHabit) },
            configure: { work, rest in request(.intervals(work: work, rest: rest)) }
        )
    }

    // MARK: Session changes

    private var replacementTitle: String {
        switch replacement {
        case .reset: "Reset this session?"
        case .skip: "Skip this interval?"
        case .clearHabit: "Switch to a free session?"
        default: "Replace this session?"
        }
    }

    private func replacementAction(_ change: Replacement) -> String {
        switch change {
        case .habit(let habit): "Start \(habit.title)"
        case .intervals(let work, let rest): "Switch to \(work) / \(rest)"
        case .reset: "Reset"
        case .skip: "Skip to \(engine.session.phase == .work ? "Rest" : "Work")"
        case .clearHabit: "Switch to free session"
        }
    }

    private func request(_ change: Replacement) {
        if engine.session.inProgress { replacement = change } else { apply(change) }
    }

    private func apply(_ change: Replacement) {
        switch change {
        case .habit(let habit):
            engine.configure(work: habit.minutes, rest: engine.session.rest, habit: habit)
            finishSessionSwitch(endLiveActivity: true)
        case .intervals(let work, let rest):
            engine.configure(work: work, rest: rest)
            finishSessionSwitch(endLiveActivity: true)
        case .reset:
            engine.reset()
            finishSessionSwitch(endLiveActivity: true)
        case .skip:
            engine.advance()
            finishSessionSwitch(endLiveActivity: false)
        case .clearHabit:
            engine.configure(work: engine.session.work, rest: engine.session.rest, habit: nil)
            finishSessionSwitch(endLiveActivity: true)
        }
        replacement = nil
    }

    private func finishSessionSwitch(endLiveActivity: Bool) {
        Task {
            if endLiveActivity {
                await engine.endActivity()
            } else {
                await engine.syncActivity(allowStart: false)
            }
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    private func activateHabit(_ habit: Habit) {
        page = .focus
        if engine.session.habitID == habit.id {
            if !engine.session.inProgress &&
                (engine.session.work != habit.minutes || engine.session.habitTitle != habit.title) {
                engine.syncHabit(habit)
                WidgetCenter.shared.reloadAllTimelines()
            }
            return
        }
        request(.habit(habit))
    }

    // MARK: Habits

    private func toggleHabit(_ habit: Habit) {
        let today = Date.now
        do {
            try habit.setCompleted(!habit.completed(today), date: today, in: context)
            feedback()
            WidgetCenter.shared.reloadAllTimelines()
        } catch { failure = error.localizedDescription }
    }

    private func feedback() {
        if haptics != "Off" {
            UIImpactFeedbackGenerator(style: haptics == "Firm" ? .rigid : .soft).impactOccurred()
        }
    }

    // MARK: Timer

    private func updateIdleTimer() {
        UIApplication.shared.isIdleTimerDisabled = scene == .active && keepAwake && engine.session.end != nil
    }

    private func play() {
        if let end = engine.session.end, end <= .now {
            failedDeadline = nil
            Task { await reconcile() }
            return
        }
        engine.toggle()
        feedback()
        Task { await refreshSurfaces() }
    }

    private func refreshSurfaces() async {
        await engine.syncActivity(allowStart: true)
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func reconcile() async {
        guard let end = engine.session.end, end <= .now, end != failedDeadline else { return }
        if engine.session.phase == .work,
           let habit = habits.first(where: { $0.id == engine.session.habitID }) {
            do {
                try habit.setCompleted(true, date: end, in: context)
            } catch {
                failedDeadline = end
                failure = "Couldn’t log the completed habit. Tap the timer control to retry. \(error.localizedDescription)"
                return
            }
        }
        let recentlyEnded = Date.now.timeIntervalSince(end) < 300
        engine.advance(autoStart: autoTransition && recentlyEnded)
        if recentlyEnded {
            feedback()
            if chime != "Off" { AudioServicesPlaySystemSound(chime == "Bright" ? 1025 : 1057) }
        }
        await refreshSurfaces()
    }
}
