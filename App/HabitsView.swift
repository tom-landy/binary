import SwiftData
import SwiftUI
import WidgetKit

// MARK: - Today

struct HabitsView: View {
    let habits: [Habit]
    let theme: Theme
    var newHabitTrigger: Int = 0
    let toggle: (Habit) -> Void
    let focus: (Habit) -> Void
    let openSettings: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var editor: HabitEditor.Draft?
    @State private var now = Date.now

    private var calendar: Calendar { .current }
    private var today: [Habit] { habits.filter { $0.scheduled(now) } }
    private var offToday: [Habit] { habits.filter { !$0.scheduled(now) } }

    /// The last seven days, oldest first, ending today.
    private var week: [Date] {
        let start = calendar.startOfDay(for: now)
        return (0..<7).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: start) }
    }

    private var dayEyebrow: String {
        now.formatted(.dateTime.month(.abbreviated).day())
    }

    var body: some View {
        ZStack(alignment: .top) {
            Theme.background.ignoresSafeArea()

            // Subtle ambient aura matching the Warhound Binary app icon.
            RadialGradient(
                colors: [
                    theme.glow.opacity(colorScheme == .dark ? 0.28 : 0.12),
                    theme.glow.opacity(0)
                ],
                center: .top,
                startRadius: 10,
                endRadius: 320
            )
            .frame(height: 300)
            .ignoresSafeArea()
            .allowsHitTesting(false)

            VStack(alignment: .leading, spacing: 0) {
                header
                    .padding(.horizontal, 20)
                    .padding(.top, 4)

                if habits.isEmpty {
                    empty
                        .padding(.horizontal, 20)
                    Spacer(minLength: 0)
                } else {
                    telemetryBar
                        .padding(.horizontal, 20)

                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            VStack(spacing: 10) {
                                ForEach(today) { habitRow($0) }
                                addHabitRow
                            }
                            if !offToday.isEmpty {
                                Text("Not today").eyebrow()
                                    .padding(.top, 28)
                                    .padding(.bottom, 10)
                                    .padding(.leading, 4)
                                VStack(spacing: 10) {
                                    ForEach(offToday) { habitRow($0).opacity(0.55) }
                                }
                            }
                            Text("Press and hold a habit to edit")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(Theme.tertiary)
                                .frame(maxWidth: .infinity)
                                .padding(.top, 22)
                        }
                        .padding(.horizontal, 20)
                        .padding(.bottom, 24)
                    }
                    .scrollIndicators(.hidden)
                    .scrollBounceBehavior(.basedOnSize)
                }
            }
            .frame(maxWidth: 640, maxHeight: .infinity)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .task {
            while !Task.isCancelled {
                now = .now
                try? await Task.sleep(for: .seconds(30))
            }
        }
        .onChange(of: newHabitTrigger) {
            editor = HabitEditor.Draft()
        }
        .sheet(item: $editor) { HabitEditor(draft: $0) }
    }

    // MARK: Header

    private var header: some View {
        let due = today
        let done = due.filter { $0.completed(now) }.count
        let progress = due.isEmpty ? 0 : Double(done) / Double(due.count)

        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(dayEyebrow).eyebrow()
                Spacer()
                HStack(spacing: 8) {
                    OrbitalIconButton(systemImage: "plus", label: "New habit") {
                        editor = HabitEditor.Draft()
                    }
                    OrbitalIconButton(systemImage: "gearshape", label: "Settings", action: openSettings)
                }
            }
            .frame(height: 48)

            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(now, format: .dateTime.weekday(.wide))
                        .font(.system(size: 34, weight: .bold))
                        .tracking(-0.8)
                        .foregroundStyle(Theme.text)
                }
                Spacer()
                if !due.isEmpty {
                    OrbitalProgressRing(
                        value: progress,
                        tint: theme.rgb,
                        lineWidth: 5.5,
                        showNode: done > 0 && done < due.count
                    ) {
                        Text("\(done)/\(due.count)")
                            .font(.system(size: 14, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(Theme.text)
                    }
                    .frame(width: 58, height: 58)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(done) of \(due.count) done today")
                }
            }
            .padding(.top, 2)
        }
    }

    private var telemetryBar: some View {
        let due = today
        let doneFlags = due.map { $0.completed(now) }
        let left = doneFlags.filter { !$0 }.count
        let streak = Habit.perfectStreak(habits, today: now)

        return HStack(spacing: 8) {
            if streak > 0 {
                StatusPill(
                    systemImage: "flame.fill",
                    iconColor: theme.color,
                    text: streak == 1 ? "1 day streak" : "\(streak) day streak",
                    emphasis: true
                )
            }
            if !due.isEmpty {
                StatusPill(
                    systemImage: left == 0 ? "checkmark" : nil,
                    iconColor: theme.color,
                    text: left == 0 ? "All done" : "\(left) left",
                    emphasis: left == 0
                )
            }
            Spacer(minLength: 8)
            if !due.isEmpty && due.count <= 10 {
                HStack(spacing: 4) {
                    ForEach(Array(doneFlags.enumerated()), id: \.offset) { _, isDone in
                        Circle()
                            .fill(isDone ? AnyShapeStyle(theme.gradient) : AnyShapeStyle(Theme.track))
                            .frame(width: 7, height: 7)
                    }
                }
                .accessibilityHidden(true)
            }
        }
        .padding(.top, 16)
        .padding(.bottom, 18)
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 14) {
            ZStack {
                Circle()
                    .fill(theme.glow.opacity(colorScheme == .dark ? 0.30 : 0.14))
                    .frame(width: 88, height: 88)
                    .blur(radius: 18)
                BinaryMark(tint: theme.rgb)
                    .frame(width: 68, height: 68)
            }
            .padding(.bottom, 6)

            Text("No habits yet")
                .font(.system(size: 26, weight: .bold))
                .tracking(-0.5)
                .foregroundStyle(Theme.text)

            Text("Add something you want to do every day, or pick specific days of the week.")
                .font(.system(size: 15, weight: .regular))
                .lineSpacing(3)
                .foregroundStyle(Theme.secondary)

            OrbitalPrimaryButton(
                title: "Add a habit",
                systemImage: "plus",
                theme: theme
            ) {
                editor = HabitEditor.Draft()
            }
            .padding(.top, 10)
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .orbitalCard(cornerRadius: 24)
        .padding(.top, 24)
    }

    // MARK: Habit Row

    private func habitRow(_ habit: Habit) -> some View {
        let logged = habit.loggedDays()
        let timed = habit.minutes > 0
        let scheduled = habit.scheduled(now)
        let todayStart = calendar.startOfDay(for: now)
        let done = logged.contains(todayStart)
        let meta = scheduled
            ? (timed ? "\(habit.minutes) min" : Habit.scheduleText(habit.weekdays))
            : Habit.scheduleText(habit.weekdays)

        return HStack(spacing: 12) {
            Button { toggle(habit) } label: {
                BinaryOrb(done: done, tint: theme.rgb, size: 34)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!scheduled)
            .accessibilityLabel("\(habit.title), \(done ? "done" : "not done")")
            .accessibilityHint("Toggles today")

            VStack(alignment: .leading, spacing: 6) {
                Text(habit.title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(done ? Theme.secondary : Theme.text)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                HStack(spacing: 10) {
                    Text(meta)
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .foregroundStyle(Theme.secondary)

                    CadenceStrip(
                        habit: habit,
                        week: week,
                        logged: logged,
                        today: todayStart,
                        tint: theme.rgb
                    )
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if timed && scheduled {
                Button { focus(habit) } label: {
                    if done {
                        Image(systemName: "play.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(Theme.secondary)
                            .frame(width: 34, height: 34)
                            .background(Theme.surfaceElevated, in: Circle())
                            .overlay { Circle().strokeBorder(Theme.border, lineWidth: 1) }
                    } else {
                        HStack(spacing: 5) {
                            Image(systemName: "play.fill")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(theme.color)
                            Text("\(habit.minutes)m")
                                .font(.system(size: 12, weight: .bold, design: .monospaced))
                                .foregroundStyle(Theme.text)
                        }
                        .padding(.horizontal, 12)
                        .frame(height: 34)
                        .background(Theme.surfaceElevated, in: Capsule())
                        .overlay { Capsule().strokeBorder(Theme.border, lineWidth: 1) }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Start \(habit.title), \(habit.minutes) minutes")
            }
        }
        .padding(.vertical, 12)
        .padding(.leading, 8)
        .padding(.trailing, 14)
        .orbitalCard(cornerRadius: 20, highlight: done && scheduled ? theme.color.opacity(0.28) : nil)
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .onTapGesture {
            guard scheduled else { return }
            if timed { focus(habit) } else { toggle(habit) }
        }
        .contextMenu {
            if scheduled {
                Button(
                    done ? "Mark as not done" : "Mark as done",
                    systemImage: done ? "circle" : "checkmark.circle"
                ) { toggle(habit) }
            }
            if timed && scheduled {
                Button("Start focus", systemImage: "play.fill") { focus(habit) }
            }
            Button("Edit habit", systemImage: "pencil") { editor = HabitEditor.Draft(habit) }
        }
    }

    private var addHabitRow: some View {
        Button { editor = HabitEditor.Draft() } label: {
            HStack(spacing: 8) {
                Image(systemName: "plus")
                    .font(.system(size: 13, weight: .bold))
                Text("Add habit")
                    .font(.system(size: 14, weight: .semibold))
            }
            .foregroundStyle(Theme.secondary)
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Theme.border, style: StrokeStyle(lineWidth: 1.25, dash: [5, 5]))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.top, 2)
    }
}

// MARK: - Shared UI Pieces

/// Seven precision vertical cadence notches for the last week.
struct CadenceStrip: View {
    let habit: Habit
    let week: [Date]
    let logged: Set<Date>
    let today: Date
    let tint: UInt32

    var body: some View {
        HStack(spacing: 3) {
            ForEach(week, id: \.self) { day in
                let isLogged = logged.contains(day)
                let isToday = day == today
                Group {
                    if isLogged {
                        Capsule()
                            .fill(isToday ? AnyShapeStyle(Theme.gradient(for: tint)) : AnyShapeStyle(Theme.mark))
                    } else if habit.due(on: day) {
                        Capsule().fill(Theme.track)
                    } else {
                        Capsule().strokeBorder(Theme.border, lineWidth: 1)
                    }
                }
                .frame(width: 4.5, height: isToday ? 12 : 9)
            }
        }
        .accessibilityHidden(true)
    }
}

struct StatusPill: View {
    var systemImage: String?
    var iconColor: Color = Theme.secondary
    let text: String
    var emphasis = false

    var body: some View {
        HStack(spacing: 6) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(iconColor)
            }
            Text(text)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(emphasis ? Theme.text : Theme.secondary)
        }
        .padding(.horizontal, 12)
        .frame(height: 30)
        .background(Theme.surface, in: Capsule())
        .overlay { Capsule().strokeBorder(Theme.border, lineWidth: 1) }
    }
}

struct OrbitalIconButton: View {
    let systemImage: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Theme.text)
                .frame(width: 44, height: 44)
                .background(Theme.surface, in: Circle())
                .overlay { Circle().strokeBorder(Theme.border, lineWidth: 1) }
                .frame(width: 48, height: 48)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Luminous gradient capsule used for primary actions.
struct OrbitalPrimaryButton: View {
    let title: String
    var systemImage: String?
    let theme: Theme
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 15, weight: .bold))
                }
                Text(title)
                    .font(.system(size: 16, weight: .bold))
            }
            .foregroundStyle(theme.onColor)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(theme.gradient, in: Capsule())
            .shadow(color: theme.glow.opacity(0.32), radius: 14, y: 6)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Editor

struct HabitEditor: View {
    struct Draft: Identifiable {
        let id = UUID()
        var habit: Habit?
        var title = ""
        var timed = false
        var minutes = 25
        var days = 127

        init(_ habit: Habit? = nil) {
            self.habit = habit
            if let habit {
                title = habit.title
                timed = habit.minutes > 0
                minutes = timed ? habit.minutes : 25
                days = habit.weekdays
            }
        }
    }

    static let durations = [10, 15, 25, 45, 60]

    @State var draft: Draft
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @AppStorage(Theme.key, store: Theme.defaults) private var theme = Theme.violet
    @FocusState private var nameFocused: Bool
    @State private var customDuration = false
    @State private var confirmDelete = false
    @State private var failure: String?

    private var title: String { draft.title.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canSave: Bool { !title.isEmpty && draft.days != 0 }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("Cancel") { dismiss() }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.secondary)
                Spacer()
                Text(draft.habit == nil ? "New habit" : "Edit habit")
                    .font(.system(size: 16, weight: .bold))
                Spacer()
                Button("Cancel") {}
                    .font(.system(size: 15, weight: .semibold))
                    .hidden()
            }
            .frame(height: 44)
            .padding(.horizontal, 20)
            .padding(.top, 12)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    TextField("e.g. Read, Walk, Stretch", text: $draft.title)
                        .font(.system(size: 22, weight: .bold))
                        .focused($nameFocused)
                        .submitLabel(.done)
                        .padding(.horizontal, 18)
                        .frame(height: 60)
                        .orbitalCard(cornerRadius: 18)
                        .padding(.top, 14)

                    section("How you do it") {
                        HStack(spacing: 10) {
                            typeOption(timed: false, title: "Check off", detail: "One tap when done")
                            typeOption(timed: true, title: "Timer", detail: "Count down & auto-log")
                        }
                    }

                    if draft.timed {
                        section("Length") { durationPicker }
                    }

                    section("Days") {
                        HStack(spacing: 6) {
                            ForEach(Calendar.current.orderedWeekdays, id: \.self) { dayChip($0) }
                        }
                        HStack(spacing: 8) {
                            presetPill("Every day", 127)
                            presetPill("Weekdays", 62)
                            presetPill("Weekends", 65)
                        }
                        .padding(.top, 10)
                    }

                    if draft.habit != nil {
                        Button("Delete habit", role: .destructive) { confirmDelete = true }
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.red)
                            .padding(.top, 30)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 16)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
        }
        .safeAreaInset(edge: .bottom) {
            OrbitalPrimaryButton(
                title: draft.habit == nil ? "Add habit" : "Save",
                theme: theme,
                action: save
            )
            .disabled(!canSave)
            .opacity(canSave ? 1 : 0.35)
            .padding(.horizontal, 20)
            .padding(.bottom, 10)
        }
        .foregroundStyle(Theme.text)
        .tint(theme.color)
        .presentationBackground(Theme.background)
        .presentationDragIndicator(.visible)
        .onAppear {
            customDuration = !Self.durations.contains(draft.minutes)
            if draft.habit == nil { nameFocused = true }
        }
        .confirmationDialog(
            "Delete this habit and all its history?",
            isPresented: $confirmDelete,
            titleVisibility: .visible
        ) {
            Button("Delete habit", role: .destructive) { deleteHabit() }
        }
        .alert("Couldn’t save", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK") { failure = nil }
        } message: { Text(failure ?? "") }
    }

    private func section<Content: View>(_ name: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(name).eyebrow().padding(.leading, 4)
            VStack(alignment: .leading, spacing: 0, content: content)
        }
        .padding(.top, 24)
    }

    private func typeOption(timed: Bool, title: String, detail: String) -> some View {
        let selected = draft.timed == timed
        return Button { draft.timed = timed } label: {
            VStack(alignment: .leading, spacing: 3) {
                Group {
                    if timed {
                        Image(systemName: "timer")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(selected ? theme.onColor : Theme.secondary)
                            .frame(width: 32, height: 32)
                            .background {
                                if selected {
                                    Circle().fill(theme.gradient)
                                } else {
                                    Circle().fill(Theme.surfaceElevated)
                                }
                            }
                    } else {
                        BinaryOrb(done: selected, tint: theme.rgb, size: 32)
                    }
                }
                .padding(.bottom, 10)

                Text(title)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Theme.text)
                Text(detail)
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(Theme.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .orbitalCard(cornerRadius: 18, highlight: selected ? theme.color : nil)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var durationPicker: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                ForEach(Self.durations, id: \.self) { value in
                    chip("\(value)", selected: !customDuration && draft.minutes == value) {
                        customDuration = false
                        draft.minutes = value
                    }
                    .accessibilityLabel("\(value) minutes")
                }
                chip(customDuration ? "\(draft.minutes)" : "•••", selected: customDuration) {
                    customDuration = true
                }
                .accessibilityLabel("Custom duration")
            }
            if customDuration {
                Stepper("\(draft.minutes) minutes", value: $draft.minutes, in: 1...180)
                    .font(.system(size: 15, weight: .semibold))
                    .monospacedDigit()
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .orbitalCard(cornerRadius: 14)
            }
        }
    }

    private func chip(_ text: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text)
                .font(.system(size: 14, weight: .bold, design: .monospaced))
                .foregroundStyle(selected ? theme.onColor : Theme.secondary)
                .frame(maxWidth: .infinity, minHeight: 42)
                .background {
                    if selected {
                        Capsule().fill(theme.gradient)
                    } else {
                        Capsule().fill(Theme.surface)
                    }
                }
                .overlay {
                    Capsule().strokeBorder(selected ? .clear : Theme.border, lineWidth: 1)
                }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func dayChip(_ day: Int) -> some View {
        let bit = 1 << day
        let on = draft.days & bit != 0
        return chip(Calendar.current.veryShortWeekdaySymbols[day], selected: on) {
            if on { draft.days &= ~bit } else { draft.days |= bit }
        }
        .accessibilityLabel(Calendar.current.weekdaySymbols[day])
    }

    private func presetPill(_ title: String, _ days: Int) -> some View {
        let selected = draft.days == days
        return Button(title) { draft.days = days }
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(selected ? theme.color : Theme.secondary)
            .padding(.horizontal, 14)
            .frame(height: 32)
            .background(selected ? theme.soft : Theme.surfaceElevated, in: Capsule())
            .overlay { Capsule().strokeBorder(selected ? theme.color.opacity(0.35) : Theme.border, lineWidth: 1) }
            .buttonStyle(.plain)
    }

    private func save() {
        let minutes = draft.timed ? draft.minutes : 0
        if let habit = draft.habit {
            habit.title = title
            habit.minutes = minutes
            habit.weekdays = draft.days
            if persist() {
                FocusEngine.shared.syncHabit(habit)
                Task { await FocusEngine.shared.syncActivity(allowStart: false) }
            }
        } else {
            context.insert(Habit(title: title, minutes: minutes, weekdays: draft.days))
            _ = persist()
        }
    }

    private func deleteHabit() {
        let deletedID = draft.habit?.id
        if let habit = draft.habit { context.delete(habit) }
        if persist(), let deletedID {
            let wasLoaded = FocusEngine.shared.session.habitID == deletedID
            FocusEngine.shared.clearHabit(id: deletedID)
            if wasLoaded {
                Task { await FocusEngine.shared.endActivity() }
            }
        }
    }

    private func persist() -> Bool {
        do {
            try context.save()
            WidgetCenter.shared.reloadAllTimelines()
            dismiss()
            return true
        } catch {
            context.rollback()
            failure = error.localizedDescription
            return false
        }
    }
}
