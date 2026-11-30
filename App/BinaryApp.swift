import ActivityKit
import AudioToolbox
import CoreData
import Observation
import SwiftData
import SwiftUI
import UIKit
import WidgetKit

enum CloudSyncState: Equatable, Sendable {
    case unavailable
    case enabled
    case synced(Date)
    case error(String)
}

@MainActor
@Observable
final class CloudSyncMonitor {
    static let shared = CloudSyncMonitor()
    private(set) var state: CloudSyncState = .enabled
    private var observing = false

    func configure(available: Bool) {
        if !available {
            state = .unavailable
            return
        }
        if state == .unavailable {
            state = .enabled
        }
        guard !observing else { return }
        observing = true
        _ = NotificationCenter.default.addObserver(
            forName: NSPersistentCloudKitContainer.eventChangedNotification,
            object: nil,
            queue: nil
        ) { notification in
            guard let event = notification.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                    as? NSPersistentCloudKitContainer.Event,
                  let endDate = event.endDate else { return }
            let next: CloudSyncState?
            if let error = event.error {
                next = .error(error.localizedDescription)
            } else if event.succeeded && (event.type == .import || event.type == .export) {
                next = .synced(endDate)
            } else {
                next = nil
            }
            guard let next else { return }
            Task { @MainActor in
                CloudSyncMonitor.shared.state = next
            }
        }
    }
}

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
                        Label("Couldn’t open your habits", systemImage: "externaldrive.badge.exclamationmark")
                    } description: {
                        Text(loadError)
                    } actions: {
                        Button("Try again", action: openStore)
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
        CloudSyncMonitor.shared.configure(available: true)
        do {
            let container = try HabitStore.make(sync: true)
            HabitStore.register(container, synced: true)
            store = container
            syncAvailable = true
        } catch {
            CloudSyncMonitor.shared.configure(available: false)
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
    @AppStorage("hasSeenIntro") private var hasSeenIntro = false
    @AppStorage("autoTransition") private var autoTransition = false
    @AppStorage("keepAwake") private var keepAwake = false
    @AppStorage("haptics") private var haptics = "Soft"
    @AppStorage("chime", store: UserDefaults(suiteName: HabitStore.groupID)) private var chime = "Soft"
    @State private var page = Page.habits
    @State private var engine = FocusEngine.shared
    @State private var settings = false
    @State private var openNewHabitAfterIntro = false
    @State private var newHabitTrigger = 0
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
                    Tab("Focus", systemImage: "timer", value: Page.focus) {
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
        .sheet(isPresented: $settings) { SettingsView() }
        .fullScreenCover(
            isPresented: Binding(get: { !hasSeenIntro }, set: { if !$0 { hasSeenIntro = true } }),
            onDismiss: {
                if openNewHabitAfterIntro {
                    openNewHabitAfterIntro = false
                    newHabitTrigger += 1
                }
            }
        ) {
            if habits.isEmpty {
                OnboardingView(
                    theme: theme,
                    primaryTitle: "Add a habit",
                    secondaryTitle: "Skip",
                    primaryAction: {
                        page = .habits
                        openNewHabitAfterIntro = true
                        hasSeenIntro = true
                    },
                    secondaryAction: {
                        hasSeenIntro = true
                    }
                )
            } else {
                OnboardingView(
                    theme: theme,
                    primaryTitle: "Get started",
                    primaryAction: { hasSeenIntro = true }
                )
            }
        }
        .confirmationDialog(
            replacementTitle,
            isPresented: Binding(get: { replacement != nil }, set: { if !$0 { replacement = nil } }),
            titleVisibility: .visible,
            presenting: replacement
        ) { change in
            Button(replacementAction(change), role: .destructive) { apply(change) }
        } message: { _ in
            Text("Your current \(engine.session.phase.rawValue.lowercased()) timer will be lost.")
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
            newHabitTrigger: newHabitTrigger,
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
        case .reset: "Reset timer?"
        case .skip: "Skip to \(engine.session.phase == .work ? "Rest" : "Work")?"
        case .clearHabit: "Clear this habit?"
        default: "Switch timer?"
        }
    }

    private func replacementAction(_ change: Replacement) -> String {
        switch change {
        case .habit(let habit): "Start \(habit.title)"
        case .intervals(let work, let rest): "Switch to \(work) / \(rest)"
        case .reset: "Reset"
        case .skip: "Skip"
        case .clearHabit: "Clear"
        }
    }

    private func request(_ change: Replacement) {
        if engine.session.inProgress { replacement = change } else { apply(change) }
    }

    private func apply(_ change: Replacement) {
        switch change {
        case .habit(let habit):
            engine.configure(work: habit.minutes, rest: engine.session.rest, habit: habit, autoStart: true)
            feedback()
            Task { await refreshSurfaces() }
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
            }
            if engine.session.end == nil {
                play()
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
            HabitStore.recordAppEdit(habitID: habit.id, date: today)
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
            let targetDate = engine.session.completionDate(fallback: end)
            if habit.scheduled(targetDate) {
                do {
                    try habit.setCompleted(true, date: targetDate, in: context)
                    HabitStore.recordAppEdit(habitID: habit.id, date: targetDate)
                } catch {
                    failedDeadline = end
                    failure = "Couldn’t save your habit. Tap the timer to try again. \(error.localizedDescription)"
                    return
                }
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

// MARK: - First Run Guide

struct OnboardingView: View {
    let theme: Theme
    let primaryTitle: String
    var secondaryTitle: String? = nil
    let primaryAction: () -> Void
    var secondaryAction: (() -> Void)? = nil

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack(alignment: .top) {
            Theme.background.ignoresSafeArea()

            RadialGradient(
                colors: [
                    theme.glow.opacity(colorScheme == .dark ? 0.34 : 0.14),
                    theme.glow.opacity(0)
                ],
                center: .top,
                startRadius: 16,
                endRadius: 340
            )
            .frame(height: 320)
            .ignoresSafeArea()
            .allowsHitTesting(false)

            VStack(alignment: .leading, spacing: 0) {
                Spacer(minLength: 16)

                HStack(spacing: 14) {
                    BinaryMark(tint: theme.rgb)
                        .frame(width: 54, height: 54)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Binary")
                            .font(.system(size: 32, weight: .bold))
                            .tracking(-0.8)
                            .foregroundStyle(Theme.text)
                        Text("A daily habit tracker with a built-in focus timer.")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(Theme.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Spacer(minLength: 24)

                VStack(spacing: 12) {
                    guideRow(
                        title: "Track your habits",
                        detail: "Mark habits as complete and view your seven-day history."
                    ) {
                        BinaryOrb(done: true, tint: theme.rgb, size: 34)
                    }

                    guideRow(
                        title: "Set a timer",
                        detail: "Set a duration for any habit. It is automatically marked as complete when the timer ends."
                    ) {
                        Image(systemName: "timer")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(theme.color)
                            .frame(width: 34, height: 34)
                            .background(theme.soft, in: Circle())
                    }

                    guideRow(
                        title: "Manage your habits",
                        detail: "Press and hold to edit a habit. Complete habits directly from your Home Screen using widgets."
                    ) {
                        Image(systemName: "hand.tap")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(theme.color)
                            .frame(width: 34, height: 34)
                            .background(theme.soft, in: Circle())
                    }
                }

                Spacer(minLength: 24)

                VStack(spacing: 12) {
                    OrbitalPrimaryButton(title: primaryTitle, theme: theme, action: primaryAction)
                    if let secondaryTitle, let secondaryAction {
                        Button(secondaryTitle, action: secondaryAction)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.secondary)
                            .frame(height: 36)
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 24)
            .frame(maxWidth: 500, maxHeight: .infinity)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .foregroundStyle(Theme.text)
        .tint(theme.color)
    }

    private func guideRow<Icon: View>(
        title: String,
        detail: String,
        @ViewBuilder icon: () -> Icon
    ) -> some View {
        HStack(alignment: .top, spacing: 14) {
            icon()
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.text)
                Text(detail)
                    .font(.system(size: 14, weight: .regular))
                    .lineSpacing(2)
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .orbitalCard(cornerRadius: 18)
    }
}
