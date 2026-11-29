import SwiftData
import SwiftUI

@main
struct BinaryWatch: App {
    @State private var store: ModelContainer?
    @State private var loadError: String?

    var body: some Scene {
        WindowGroup {
            if let store {
                WatchHabits().modelContainer(store)
            } else if let loadError {
                ContentUnavailableView {
                    Label("Habits unavailable", systemImage: "icloud.slash")
                } description: {
                    Text(loadError)
                } actions: {
                    Button("Retry", action: openStore)
                }
            } else {
                ProgressView().task { openStore() }
            }
        }
    }

    private func openStore() {
        loadError = nil
        do {
            let container = try HabitStore.make(sync: true)
            HabitStore.register(container, synced: true)
            store = container
        } catch {
            do {
                let container = try HabitStore.make(sync: false)
                HabitStore.register(container, synced: false)
                store = container
            } catch {
                loadError = error.localizedDescription
            }
        }
    }
}

struct WatchHabits: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Query(sort: \Habit.createdAt) private var habits: [Habit]
    @State private var now = Date.now
    @State private var failure: String?

    var body: some View {
        NavigationStack {
            let due = habits.filter { $0.scheduled(now) }
            if due.isEmpty {
                VStack(spacing: 8) {
                    BinaryMark(tint: Theme.violet.rgb)
                        .frame(width: 34, height: 34)
                    Text("No habits today")
                        .font(.headline)
                    Text("Add habits on iPhone to sync here.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding()
                .navigationTitle("Binary")
            } else {
                List(due) { habit in
                    let done = habit.completed(now)
                    Button {
                        let tapDate = Date.now
                        now = tapDate
                        do {
                            try habit.setCompleted(!habit.completed(tapDate), date: tapDate, in: context)
                        } catch {
                            failure = error.localizedDescription
                        }
                    } label: {
                        HStack(spacing: 10) {
                            BinaryOrb(done: done, tint: Theme.violet.rgb, size: 24)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(habit.title)
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(done ? Theme.secondary : Theme.text)
                                    .lineLimit(2)
                                if habit.minutes > 0 {
                                    Text("\(habit.minutes)m focus")
                                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                                        .foregroundStyle(Theme.secondary)
                                }
                            }
                        }
                    }
                    .accessibilityLabel("\(habit.title), \(done ? "done" : "not done")")
                }
                .navigationTitle("Binary")
            }
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            now = .now
            while !Task.isCancelled {
                let start = Calendar.current.startOfDay(for: .now)
                let nextDay = Calendar.current.date(byAdding: .day, value: 1, to: start) ?? .now.addingTimeInterval(3600)
                let sleepSeconds = max(1, nextDay.timeIntervalSinceNow + 1)
                try? await Task.sleep(for: .seconds(sleepSeconds))
                guard !Task.isCancelled else { break }
                now = .now
            }
        }
        .alert(
            "Couldn’t update habit",
            isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })
        ) {
            Button("OK") { failure = nil }
        } message: { Text(failure ?? "") }
    }
}
