import ActivityKit
import AppIntents
import SwiftData
import SwiftUI
import WidgetKit

/// Seconds until the next midnight, when habit widgets need fresh data.
private func nextMidnight(after date: Date) -> Date {
    let start = Calendar.current.startOfDay(for: date)
    return Calendar.current.date(byAdding: .day, value: 1, to: start) ?? date.addingTimeInterval(3600)
}

// MARK: - Single habit widget

struct HabitEntry: TimelineEntry, Sendable {
    var date: Date
    var habit: HabitChoice?
    var done = false
    var tint: UInt32 = Theme.violet.rgb
}

struct HabitWidgetConfiguration: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Choose a Habit"
    @Parameter(title: "Habit") var habit: HabitChoice?
}

struct HabitProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> HabitEntry {
        HabitEntry(date: .now, habit: HabitChoice(id: UUID(), title: "Read"))
    }

    func snapshot(for configuration: HabitWidgetConfiguration, in context: Context) async -> HabitEntry {
        if context.isPreview { return placeholder(in: context) }
        return await entry(choice: configuration.habit)
    }

    func timeline(for configuration: HabitWidgetConfiguration, in context: Context) async -> Timeline<HabitEntry> {
        let current = await entry(choice: configuration.habit)
        return Timeline(entries: [current], policy: .after(nextMidnight(after: current.date)))
    }

    @MainActor
    private func entry(choice: HabitChoice?) -> HabitEntry {
        let now = Date.now
        let tint = Theme.current.rgb
        do {
            let container = try HabitStore.shared(sync: false)
            let descriptor = FetchDescriptor<Habit>(sortBy: [SortDescriptor(\.createdAt)])
            let habits = try container.mainContext.fetch(descriptor).filter {
                $0.minutes == 0 && $0.scheduled(now)
            }
            let selected = choice.map { choice in habits.first { $0.id == choice.id } } ?? habits.first
            guard let habit = selected else { return HabitEntry(date: now, tint: tint) }
            return HabitEntry(
                date: now,
                habit: HabitChoice(id: habit.id, title: habit.title),
                done: habit.completed(now),
                tint: tint
            )
        } catch {
            return HabitEntry(date: now, tint: tint)
        }
    }
}

struct HabitWidgetView: View {
    let entry: HabitEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if let habit = entry.habit {
                switch family {
                case .accessoryCircular:
                    ZStack {
                        AccessoryWidgetBackground()
                        Button(intent: LogHabit(habit: habit)) {
                            BinaryOrb(done: entry.done, tint: entry.tint, size: 32, monochrome: true)
                                .widgetAccentable()
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(habit.title), \(entry.done ? "done" : "not done")")
                    }
                case .accessoryRectangular:
                    Button(intent: LogHabit(habit: habit)) {
                        HStack(spacing: 10) {
                            BinaryOrb(done: entry.done, tint: entry.tint, size: 24, monochrome: true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(habit.title)
                                    .font(.system(size: 14, weight: .bold))
                                    .lineLimit(2)
                                Text(entry.done ? "Done" : "Tap to check off")
                                    .font(.system(size: 11, weight: .medium))
                                    .opacity(0.75)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(habit.title), \(entry.done ? "done" : "not done")")
                default:
                    Button(intent: LogHabit(habit: habit)) {
                        VStack(alignment: .leading, spacing: 0) {
                            HStack {
                                BinaryOrb(done: entry.done, tint: entry.tint, size: 44)
                                Spacer()
                                Text(entry.done ? "1" : "0")
                                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                                    .foregroundStyle(entry.done ? Theme.accent(entry.tint) : Theme.tertiary)
                            }
                            Spacer(minLength: 0)
                            Text(habit.title)
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(Theme.text)
                                .lineLimit(2)
                            Text(entry.done ? "Done" : "Tap to check off")
                                .font(.system(size: 11, weight: .medium, design: .monospaced))
                                .foregroundStyle(Theme.secondary)
                                .padding(.top, 3)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(habit.title), \(entry.done ? "done" : "not done")")
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    BinaryMark(tint: entry.tint)
                        .frame(width: 28, height: 28)
                        .opacity(0.6)
                    Text("Nothing to check off today")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
        }
        .containerBackground(Theme.surface, for: .widget)
    }
}

struct HabitWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: "Habit",
            intent: HabitWidgetConfiguration.self,
            provider: HabitProvider()
        ) { HabitWidgetView(entry: $0) }
            .configurationDisplayName("Binary Habit")
            .description("Check off one daily habit with a tap.")
            .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular])
    }
}

// MARK: - Today widget

struct TodayEntry: TimelineEntry, Sendable {
    struct Item: Sendable, Identifiable {
        var habit: HabitChoice
        var done: Bool
        var id: UUID { habit.id }
    }

    var date: Date
    var done = 0
    var total = 0
    var items: [Item] = []
    var tint: UInt32 = Theme.violet.rgb
}

struct TodayProvider: TimelineProvider {
    func placeholder(in context: Context) -> TodayEntry {
        TodayEntry(date: .now, done: 2, total: 4, items: [
            .init(habit: HabitChoice(id: UUID(), title: "No phone in bed"), done: false),
            .init(habit: HabitChoice(id: UUID(), title: "Read"), done: true),
            .init(habit: HabitChoice(id: UUID(), title: "Stretch"), done: true),
        ])
    }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (TodayEntry) -> Void) {
        if context.isPreview { return completion(placeholder(in: context)) }
        Task { @MainActor in completion(Self.current()) }
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<TodayEntry>) -> Void) {
        Task { @MainActor in
            let entry = Self.current()
            completion(Timeline(entries: [entry], policy: .after(nextMidnight(after: entry.date))))
        }
    }

    @MainActor
    private static func current() -> TodayEntry {
        let now = Date.now
        let tint = Theme.current.rgb
        guard let container = try? HabitStore.shared(sync: false),
              let habits = try? container.mainContext.fetch(
                FetchDescriptor<Habit>(sortBy: [SortDescriptor(\.createdAt)])
              )
        else { return TodayEntry(date: now, tint: tint) }

        let due = habits.filter { $0.scheduled(now) }
        // Surface remaining undone instant habits first so checking them off advances the list.
        let instant = due.filter { $0.minutes == 0 }
        let ordered = instant.filter { !$0.completed(now) } + instant.filter { $0.completed(now) }
        let items = ordered.prefix(3).map {
            TodayEntry.Item(habit: HabitChoice(id: $0.id, title: $0.title), done: $0.completed(now))
        }
        return TodayEntry(
            date: now,
            done: due.filter { $0.completed(now) }.count,
            total: due.count,
            items: Array(items),
            tint: tint
        )
    }
}

struct TodayWidgetView: View {
    let entry: TodayEntry

    var body: some View {
        let progress = entry.total == 0 ? 0 : Double(entry.done) / Double(entry.total)

        HStack(spacing: 16) {
            OrbitalProgressRing(
                value: progress,
                tint: entry.tint,
                lineWidth: 8,
                showNode: entry.done > 0 && entry.done < entry.total
            ) {
                VStack(spacing: 1) {
                    Text("\(entry.done)/\(entry.total)")
                        .font(.system(size: 20, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.text)
                    Text("TODAY")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .tracking(0.8)
                        .foregroundStyle(Theme.secondary)
                }
            }
            .frame(width: 92, height: 92)

            VStack(alignment: .leading, spacing: 10) {
                if entry.items.isEmpty {
                    Text("Nothing to check off today")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.secondary)
                } else {
                    ForEach(entry.items) { item in
                        Button(intent: LogHabit(habit: item.habit)) {
                            HStack(spacing: 10) {
                                BinaryOrb(done: item.done, tint: entry.tint, size: 24)
                                Text(item.habit.title)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(item.done ? Theme.secondary : Theme.text)
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(item.habit.title), \(item.done ? "done" : "not done")")
                    }
                }
            }
        }
        .containerBackground(Theme.surface, for: .widget)
    }
}

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Today", provider: TodayProvider()) { TodayWidgetView(entry: $0) }
            .configurationDisplayName("Binary Today")
            .description("See today’s progress and check off habits in one tap.")
            .supportedFamilies([.systemMedium])
    }
}

// MARK: - Focus widget

struct FocusEntry: TimelineEntry, Sendable {
    var date: Date
    var session: FocusSession
    var tint: UInt32
}

struct FocusProvider: TimelineProvider {
    /// Read straight from the app group so the provider needs no main-actor engine.
    private func current(at date: Date = .now) -> FocusEntry {
        let defaults = UserDefaults(suiteName: HabitStore.groupID) ?? .standard
        let session = defaults.data(forKey: "focusSession")
            .flatMap { try? JSONDecoder().decode(FocusSession.self, from: $0) } ?? FocusSession()
        return FocusEntry(date: date, session: session, tint: Theme.current.rgb)
    }

    func placeholder(in context: Context) -> FocusEntry {
        FocusEntry(date: .now, session: FocusSession(), tint: Theme.violet.rgb)
    }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (FocusEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : current())
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<FocusEntry>) -> Void) {
        let now = Date.now
        let entry = current(at: now)
        if let end = entry.session.end, end > now {
            // Emit a second entry at the exact deadline so the widget transitions immediately at 00:00.
            let expired = FocusEntry(date: end, session: entry.session, tint: entry.tint)
            completion(Timeline(entries: [entry, expired], policy: .after(end)))
        } else {
            completion(Timeline(entries: [entry], policy: .never))
        }
    }
}

struct FocusWidgetView: View {
    let entry: FocusEntry
    @Environment(\.widgetFamily) private var family

    private var running: Bool {
        if let end = entry.session.end { return end > entry.date }
        return false
    }

    var body: some View {
        let tint = Theme.accent(entry.tint)
        let session = entry.session
        Group {
            switch family {
            case .accessoryCircular:
                ZStack {
                    AccessoryWidgetBackground()
                    Button(intent: ToggleFocus()) {
                        VStack(spacing: 1) {
                            Text(session.phase.rawValue.uppercased())
                                .font(.system(size: 8, weight: .bold, design: .monospaced))
                            time(session)
                                .font(.system(size: 14, weight: .bold))
                                .minimumScaleFactor(0.7)
                                .lineLimit(1)
                        }
                    }
                    .buttonStyle(.plain)
                }
            case .accessoryRectangular:
                Button(intent: ToggleFocus()) {
                    VStack(alignment: .leading, spacing: 2) {
                        Label(session.phase.rawValue, systemImage: running ? "pause.fill" : "play.fill")
                            .font(.system(size: 12, weight: .bold))
                        time(session)
                            .font(.system(size: 24, weight: .bold))
                            .minimumScaleFactor(0.7)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
            default:
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text(session.phase.rawValue.uppercased())
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .tracking(0.9)
                            .foregroundStyle(running ? tint : Theme.secondary)
                        Spacer()
                        Button(intent: ToggleFocus()) {
                            Image(systemName: running ? "pause.fill" : "play.fill")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(Theme.onAccent(entry.tint))
                                .frame(width: 32, height: 32)
                                .background(Theme.gradient(for: entry.tint), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(running ? "Pause" : "Start")
                    }
                    Spacer(minLength: 0)
                    time(session)
                        .font(.system(size: 32, weight: .bold))
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                        .foregroundStyle(Theme.text)
                    progress(session, tint: tint)
                        .padding(.top, 8)
                    Text(session.habitTitle ?? "\(session.work)m work · \(session.rest)m rest")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.secondary)
                        .lineLimit(1)
                        .padding(.top, 6)
                }
            }
        }
        .containerBackground(Theme.surface, for: .widget)
    }

    @ViewBuilder private func time(_ session: FocusSession) -> some View {
        if let end = session.end, end > entry.date {
            let showsHours = end.timeIntervalSince(entry.date) >= 3600
            Text(timerInterval: entry.date...end, countsDown: true, showsHours: showsHours)
                .monospacedDigit()
        } else {
            Text(FocusSession.clockString(session.remaining(at: entry.date)))
                .monospacedDigit()
        }
    }

    @ViewBuilder private func progress(_ session: FocusSession, tint: Color) -> some View {
        let total = Double(session.total)
        if let end = session.end, end > entry.date {
            ProgressView(timerInterval: end.addingTimeInterval(-total)...end, countsDown: true) {
                EmptyView()
            } currentValueLabel: { EmptyView() }
                .progressViewStyle(.linear)
                .tint(tint)
        } else {
            ProgressView(value: min(1, session.remaining(at: entry.date) / max(total, 1)))
                .progressViewStyle(.linear)
                .tint(tint)
        }
    }
}

struct FocusWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Focus", provider: FocusProvider()) { FocusWidgetView(entry: $0) }
            .configurationDisplayName("Binary Timer")
            .description("See your countdown and start or pause it.")
            .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular])
    }
}

// MARK: - Live Activity

struct FocusLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FocusActivity.self) { context in
            let tintRGB = context.state.tint
            let tint = Theme.accent(tintRGB)
            let hasHabitToLog = context.state.phase == FocusPhase.work.rawValue && !context.attributes.habit.isEmpty

            VStack(spacing: 12) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(
                            context.isStale
                                ? "\(context.state.phase.uppercased()) DONE"
                                : context.state.phase.uppercased()
                        )
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .tracking(0.9)
                        .foregroundStyle(tint)

                        Text(
                            context.isStale
                                ? (hasHabitToLog ? "Open Binary to save" : "Open Binary for the next round")
                                : title(context.attributes.habit)
                        )
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    }
                    Spacer()
                    if !context.isStale {
                        clock(context.state)
                            .font(.system(size: 28, weight: .bold))
                            .foregroundStyle(Theme.text)
                            .minimumScaleFactor(0.7)
                            .lineLimit(1)
                            .frame(maxWidth: 128, alignment: .trailing)
                        control(context.state, tintRGB: tintRGB)
                    }
                }
                if !context.isStale { progress(context.state, tint: tint) }
            }
            .padding(16)
            .activityBackgroundTint(Theme.surface)
            .activitySystemActionForegroundColor(Theme.text)
        } dynamicIsland: { context in
            let tintRGB = context.state.tint
            let tint = Theme.accent(tintRGB)

            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Text(context.state.phase.uppercased())
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .tracking(0.8)
                        .foregroundStyle(tint)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if !context.isStale { control(context.state, tintRGB: tintRGB) }
                }
                DynamicIslandExpandedRegion(.center) {
                    if context.isStale {
                        Text("Done")
                            .font(.system(size: 16, weight: .bold))
                    } else {
                        clock(context.state)
                            .font(.system(size: 26, weight: .bold))
                            .minimumScaleFactor(0.7)
                            .lineLimit(1)
                            .frame(maxWidth: 132)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 8) {
                        if !context.attributes.habit.isEmpty {
                            Text(context.attributes.habit)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(.secondary)
                        }
                        if !context.isStale { progress(context.state, tint: tint) }
                    }
                }
            } compactLeading: {
                Image(systemName: context.state.phase == FocusPhase.work.rawValue ? "circle.fill" : "circle")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(tint)
            } compactTrailing: {
                if context.isStale {
                    Image(systemName: "checkmark").foregroundStyle(tint)
                } else {
                    clock(context.state)
                        .font(.system(size: 13, weight: .bold))
                        .minimumScaleFactor(0.75)
                        .lineLimit(1)
                        .frame(minWidth: 44, maxWidth: 68, alignment: .trailing)
                }
            } minimal: {
                Image(systemName: "timer").foregroundStyle(tint)
            }
        }
    }

    private func title(_ habit: String) -> String {
        habit.isEmpty ? "Focus timer" : habit
    }

    private func clock(_ state: FocusActivity.ContentState) -> some View {
        Group {
            if let end = state.end {
                let start = end.addingTimeInterval(-Double(max(1, state.seconds)))
                Text(timerInterval: start...end, countsDown: true, showsHours: state.seconds >= 3600)
            } else {
                Text(FocusSession.clockString(Double(state.seconds)))
            }
        }
        .monospacedDigit()
    }

    /// A live bar for the whole interval, so it keeps moving between updates.
    @ViewBuilder
    private func progress(_ state: FocusActivity.ContentState, tint: Color) -> some View {
        let total = Double(max(1, state.total))
        if let end = state.end {
            ProgressView(timerInterval: end.addingTimeInterval(-total)...end, countsDown: true) {
                EmptyView()
            } currentValueLabel: { EmptyView() }
                .progressViewStyle(.linear)
                .tint(tint)
        } else {
            ProgressView(value: min(1, Double(state.seconds) / total))
                .progressViewStyle(.linear)
                .tint(tint)
        }
    }

    private func control(_ state: FocusActivity.ContentState, tintRGB: UInt32) -> some View {
        Button(intent: ToggleFocus()) {
            Image(systemName: state.end == nil ? "play.fill" : "pause.fill")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Theme.onAccent(tintRGB))
                .frame(width: 40, height: 40)
                .background(Theme.gradient(for: tintRGB), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(state.end == nil ? "Resume" : "Pause")
    }
}

@main
struct BinaryWidgetBundle: WidgetBundle {
    var body: some Widget {
        TodayWidget()
        HabitWidget()
        FocusWidget()
        FocusLiveActivity()
    }
}
