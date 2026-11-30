import SwiftUI
import UIKit
import UserNotifications

struct FocusView: View {
    let engine: FocusEngine
    let theme: Theme
    let showsSettings: Bool
    let openSettings: () -> Void
    let play: () -> Void
    let reset: () -> Void
    let skip: () -> Void
    let clearHabit: () -> Void
    let configure: (Int, Int) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var custom = false
    @State private var work = 25
    @State private var rest = 5

    static let presets = [(25, 5), (50, 10), (15, 3)]

    var body: some View {
        let session = engine.session
        let running = session.end != nil
        let working = session.phase == .work

        ZStack(alignment: .top) {
            Theme.background.ignoresSafeArea()

            // Ambient radial glow behind the dial; intensifies during active Work.
            RadialGradient(
                colors: [
                    theme.glow.opacity(
                        colorScheme == .dark
                            ? (running && working ? 0.38 : 0.22)
                            : (running && working ? 0.16 : 0.08)
                    ),
                    theme.glow.opacity(0)
                ],
                center: UnitPoint(x: 0.5, y: 0.34),
                startRadius: 20,
                endRadius: 260
            )
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .animation(.easeInOut(duration: 0.45), value: running)
            .animation(.easeInOut(duration: 0.45), value: working)

            VStack(spacing: 0) {
                header(session)

                Spacer(minLength: 10)

                phaseControl(session)

                Spacer(minLength: 14)

                TimelineView(.animation(minimumInterval: 0.25, paused: session.end == nil)) { tick in
                    dial(session, at: tick.date)
                }
                .layoutPriority(-1)

                Spacer(minLength: 14)

                controls(session)

                Spacer(minLength: 16)

                intervals(session)
            }
            .padding(.horizontal, 20)
            .padding(.top, 4)
            .padding(.bottom, 18)
            .frame(maxWidth: 500, maxHeight: .infinity)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .sheet(isPresented: $custom) { customSheet }
    }

    // MARK: Header

    private func header(_ session: FocusSession) -> some View {
        VStack(spacing: 4) {
            HStack {
                if session.habitID != nil {
                    Button(action: clearHabit) {
                        HStack(spacing: 5) {
                            Image(systemName: "xmark")
                                .font(.system(size: 11, weight: .bold))
                            Text("Clear")
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .foregroundStyle(Theme.secondary)
                        .padding(.horizontal, 14)
                        .frame(height: 38)
                        .background(Theme.surface, in: Capsule())
                        .overlay { Capsule().strokeBorder(Theme.border, lineWidth: 1) }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear linked habit")
                } else {
                    Color.clear.frame(width: 48, height: 48)
                }

                Spacer()

                Text(session.habitTitle == nil ? "Timer" : "Habit")
                    .eyebrow()

                Spacer()

                if showsSettings {
                    OrbitalIconButton(systemImage: "gearshape", label: "Settings", action: openSettings)
                } else {
                    Color.clear.frame(width: 48, height: 48)
                }
            }
            .frame(height: 48)

            Text(session.habitTitle ?? "Focus timer")
                .font(.system(size: 28, weight: .bold))
                .tracking(-0.6)
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
    }

    // MARK: Phase

    /// Work / Rest segmented control. Tapping the inactive side requests a protected skip.
    private func phaseControl(_ session: FocusSession) -> some View {
        HStack(spacing: 4) {
            phaseSegment("Work", active: session.phase == .work)
            phaseSegment("Rest", active: session.phase == .rest)
        }
        .padding(4)
        .background(Theme.surfaceElevated, in: Capsule())
        .overlay { Capsule().strokeBorder(Theme.border, lineWidth: 1) }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(session.phase.rawValue) timer")
        .accessibilityHint("Double tap to switch")
        .accessibilityAction { skip() }
    }

    private func phaseSegment(_ title: String, active: Bool) -> some View {
        Button { if !active { skip() } } label: {
            Text(title)
                .font(.system(size: 15, weight: active ? .bold : .semibold))
                .foregroundStyle(active ? Theme.text : Theme.secondary)
                .padding(.horizontal, 28)
                .frame(height: 40)
                .background {
                    if active {
                        Capsule()
                            .fill(Theme.surface)
                            .overlay { Capsule().strokeBorder(Theme.border, lineWidth: 1) }
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: Chronograph Dial

    private func dial(_ session: FocusSession, at date: Date) -> some View {
        let working = session.phase == .work
        let minutes = working ? session.work : session.rest
        let total = Double(minutes * 60)
        let remaining = session.remaining(at: date)
        let fraction = remaining / max(total, 1)
        let nextLabel = working ? "Then \(session.rest)m rest" : "Then \(session.work)m work"

        return ZStack {
            // Surface disc
            Circle()
                .fill(Theme.surface)
                .overlay { Circle().strokeBorder(Theme.border, lineWidth: 1) }
                .shadow(color: Theme.shadow, radius: 18, y: 8)

            // 60-tick precision chronograph bezel
            ChronographTicks(progress: fraction, tint: theme.rgb, dimmed: !working)
                .padding(14)

            // Luminous orbital arc with live moon node
            OrbitalProgressRing(
                value: fraction,
                tint: theme.rgb,
                lineWidth: 9,
                dimmed: !working,
                showNode: true
            ) {
                VStack(spacing: 6) {
                    Text("\(session.phase.rawValue) · \(minutes)m")
                        .eyebrow(working ? theme.color : Theme.secondary)

                    Text(FocusSession.clockString(remaining))
                        .font(.system(size: 56, weight: .bold))
                        .monospacedDigit()
                        .tracking(-1.5)
                        .lineLimit(1)
                        .minimumScaleFactor(0.55)
                        .foregroundStyle(Theme.text)

                    if let end = session.end, end > date {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(working ? theme.color : Theme.secondary)
                                .frame(width: 6, height: 6)
                            Text("Done at \(end.formatted(.dateTime.hour().minute()))")
                                .font(.system(size: 13, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(Theme.secondary)
                        }
                    } else {
                        Text(nextLabel)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Theme.secondary)
                    }
                }
                .padding(34)
            }
            .padding(26)
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(maxWidth: 296, maxHeight: 296)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "\(session.phase.rawValue), \(FocusSession.clockString(remaining)) remaining of \(minutes) minutes"
        )
    }

    // MARK: Controls

    private func controls(_ session: FocusSession) -> some View {
        let running = session.end != nil
        let label = running ? "Pause" : (session.inProgress ? "Resume" : "Start")

        return HStack(spacing: 24) {
            secondaryControl("Reset", systemImage: "arrow.counterclockwise", action: reset)

            Button(action: play) {
                Image(systemName: running ? "pause.fill" : "play.fill")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(theme.onColor)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 86, height: 86)
                    .background(theme.gradient, in: Circle())
                    .shadow(color: theme.glow.opacity(running ? 0.45 : 0.30), radius: 18, y: 8)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(label)

            secondaryControl("Skip interval", systemImage: "forward.end.fill", action: skip)
        }
    }

    private func secondaryControl(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Theme.text)
                .frame(width: 62, height: 62)
                .background(Theme.surface, in: Circle())
                .overlay { Circle().strokeBorder(Theme.border, lineWidth: 1) }
                .shadow(color: Theme.shadow, radius: 10, y: 4)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    // MARK: Intervals

    private func intervals(_ session: FocusSession) -> some View {
        let free = session.habitID == nil
        let isPreset = Self.presets.contains { $0 == (session.work, session.rest) }

        return VStack(spacing: 10) {
            Text("Presets").eyebrow()
            HStack(spacing: 10) {
                ForEach(Self.presets.indices, id: \.self) { index in
                    let preset = Self.presets[index]
                    intervalChip(
                        "\(preset.0)/\(preset.1)",
                        selected: free && session.work == preset.0 && session.rest == preset.1
                    ) {
                        configure(preset.0, preset.1)
                    }
                    .accessibilityLabel("\(preset.0) minutes work, \(preset.1) minutes rest")
                }
                intervalChip("Custom", selected: free && !isPreset) {
                    work = session.work
                    rest = session.rest
                    custom = true
                }
            }
        }
    }

    private func intervalChip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 15, weight: .bold, design: .monospaced))
                .foregroundStyle(selected ? theme.onColor : Theme.secondary)
                .frame(maxWidth: .infinity, minHeight: 50)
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
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var customSheet: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Custom timer")
                .font(.system(size: 22, weight: .bold))
                .tracking(-0.4)
                .padding(.top, 28)

            Text("Work").eyebrow().padding(.top, 22)
            Stepper("\(work) min", value: $work, in: 1...180)
                .font(.system(size: 16, weight: .semibold))
                .monospacedDigit()
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .orbitalCard(cornerRadius: 14)
                .padding(.top, 8)

            Text("Rest").eyebrow().padding(.top, 18)
            Stepper("\(rest) min", value: $rest, in: 1...60)
                .font(.system(size: 16, weight: .semibold))
                .monospacedDigit()
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .orbitalCard(cornerRadius: 14)
                .padding(.top, 8)

            Spacer()

            OrbitalPrimaryButton(title: "Set \(work) / \(rest)", theme: theme) {
                configure(work, rest)
                custom = false
            }
            .padding(.bottom, 10)
        }
        .padding(.horizontal, 20)
        .foregroundStyle(Theme.text)
        .tint(theme.color)
        .presentationDetents([.height(360)])
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.background)
    }
}

/// 60-tick radial chronograph ring framing the focus dial.
private struct ChronographTicks: View {
    let progress: Double
    let tint: UInt32
    let dimmed: Bool

    var body: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let outerRadius = min(size.width, size.height) / 2
            let totalTicks = 60
            let litTicks = Int(round(max(0, min(1, progress)) * Double(totalTicks)))

            for i in 0..<totalTicks {
                let isMajor = i % 5 == 0
                let angle = (Double(i) / Double(totalTicks)) * 2 * .pi - .pi / 2
                let tickLength: CGFloat = isMajor ? 7 : 3.5
                let innerRadius = outerRadius - tickLength

                let p1 = CGPoint(
                    x: center.x + CGFloat(cos(angle)) * innerRadius,
                    y: center.y + CGFloat(sin(angle)) * innerRadius
                )
                let p2 = CGPoint(
                    x: center.x + CGFloat(cos(angle)) * outerRadius,
                    y: center.y + CGFloat(sin(angle)) * outerRadius
                )

                var path = Path()
                path.move(to: p1)
                path.addLine(to: p2)

                let isLit = i < litTicks
                let strokeColor: Color = if isLit {
                    Theme.accent(tint).opacity(dimmed ? 0.35 : (isMajor ? 0.85 : 0.45))
                } else {
                    Theme.tertiary.opacity(isMajor ? 0.45 : 0.22)
                }

                context.stroke(
                    path,
                    with: .color(strokeColor),
                    style: StrokeStyle(lineWidth: isMajor ? 1.6 : 1, lineCap: .round)
                )
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Settings

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @AppStorage(Theme.key, store: Theme.defaults) private var theme = Theme.violet
    @AppStorage("appearance") private var appearance = Appearance.system
    @AppStorage("matchIcon") private var matchIcon = false
    @AppStorage("autoTransition") private var autoTransition = false
    @AppStorage("keepAwake") private var keepAwake = false
    @AppStorage("chime", store: UserDefaults(suiteName: HabitStore.groupID)) private var chime = "Soft"
    @AppStorage("focusReminders", store: UserDefaults(suiteName: HabitStore.groupID)) private var reminders = false
    @AppStorage("haptics") private var haptics = "Soft"
    @State private var iconError: String?
    @State private var notificationDenied = false
    @State private var showGuide = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Appearance") {
                    AppearancePicker(selection: $appearance, theme: theme)
                        .padding(.vertical, 6)
                }
                .listRowBackground(Theme.surface)

                Section("Accent") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 56))], spacing: 16) {
                        ForEach(Theme.allCases) { color in
                            Button { theme = color } label: {
                                VStack(spacing: 6) {
                                    ZStack {
                                        Circle()
                                            .fill(color.gradient)
                                            .frame(width: 34, height: 34)
                                            .shadow(
                                                color: theme == color ? color.glow.opacity(0.45) : .clear,
                                                radius: 8,
                                                y: 3
                                            )
                                        if theme == color {
                                            Image(systemName: "checkmark")
                                                .font(.system(size: 13, weight: .bold))
                                                .foregroundStyle(color.onColor)
                                        }
                                    }
                                    .padding(3)
                                    .overlay {
                                        if theme == color {
                                            Circle().strokeBorder(color.color, lineWidth: 1.5)
                                        }
                                    }

                                    Text(color.title)
                                        .font(.caption.weight(theme == color ? .bold : .medium))
                                        .foregroundStyle(theme == color ? Theme.text : Theme.secondary)
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(color.title)
                            .accessibilityAddTraits(theme == color ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, 8)
                    Toggle("Match app icon", isOn: $matchIcon)
                }
                .listRowBackground(Theme.surface)

                Section("Timer") {
                    Toggle("Start next round automatically", isOn: $autoTransition)
                    Toggle("Keep screen awake", isOn: $keepAwake)
                    Toggle("Notify when timer ends", isOn: $reminders)
                    if notificationDenied {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Notifications are off for Binary in iOS Settings.")
                                .font(.footnote)
                                .foregroundStyle(Theme.secondary)
                            Button("Open Settings") {
                                if let url = URL(string: UIApplication.openSettingsURLString) {
                                    openURL(url)
                                }
                            }
                            .font(.footnote.weight(.semibold))
                        }
                        .padding(.vertical, 2)
                    }
                    Picker("Sound", selection: $chime) {
                        ForEach(["Off", "Soft", "Bright"], id: \.self) { Text($0) }
                    }
                    Picker("Haptics", selection: $haptics) {
                        ForEach(["Off", "Soft", "Firm"], id: \.self) { Text($0) }
                    }
                }
                .listRowBackground(Theme.surface)

                Section("iCloud") {
                    switch CloudSyncMonitor.shared.state {
                    case .enabled:
                        Label("iCloud sync enabled", systemImage: "icloud")
                            .foregroundStyle(Theme.text)
                    case .synced(let date):
                        HStack {
                            Label("Synced with iCloud", systemImage: "checkmark.icloud")
                                .foregroundStyle(Theme.text)
                            Spacer()
                            Text(date, style: .relative)
                                .font(.footnote.monospacedDigit())
                                .foregroundStyle(Theme.secondary)
                        }
                    case .error(let message):
                        VStack(alignment: .leading, spacing: 4) {
                            Label("iCloud sync issue", systemImage: "exclamationmark.icloud")
                                .foregroundStyle(.orange)
                            Text(message)
                                .font(.footnote)
                                .foregroundStyle(Theme.secondary)
                        }
                        .padding(.vertical, 2)
                    case .unavailable:
                        Label("Saved on this device only (iCloud unavailable)", systemImage: "icloud.slash")
                            .foregroundStyle(Theme.secondary)
                    }
                }
                .listRowBackground(Theme.surface)

                Section("About") {
                    HStack {
                        Text("Binary - Habits & Focus")
                            .fontWeight(.semibold)
                            .foregroundStyle(Theme.text)
                        Spacer()
                        Text(appVersion)
                            .font(.footnote.monospacedDigit())
                            .foregroundStyle(Theme.secondary)
                    }
                    Button { showGuide = true } label: {
                        Label("How Binary works", systemImage: "questionmark.circle")
                            .foregroundStyle(Theme.text)
                    }
                }
                .listRowBackground(Theme.surface)
            }
            .scrollContentBackground(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            .background(Theme.background)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() }.fontWeight(.semibold) }
            .toolbarBackground(Theme.background, for: .navigationBar)
            .tint(theme.color)
            .sheet(isPresented: $showGuide) {
                OnboardingView(
                    theme: theme,
                    primaryTitle: "Got it",
                    primaryAction: { showGuide = false }
                )
            }
            .task {
                notificationDenied = await Self.notificationsDenied()
            }
            .onChange(of: reminders) {
                Task {
                    if reminders {
                        let center = UNUserNotificationCenter.current()
                        let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) == true
                        reminders = granted
                        if granted {
                            notificationDenied = false
                        } else {
                            notificationDenied = await Self.notificationsDenied()
                        }
                    } else {
                        notificationDenied = false
                    }
                    FocusEngine.shared.refreshReminder()
                }
            }
            .onChange(of: theme) { if matchIcon { updateIcon() } }
            .onChange(of: chime) { FocusEngine.shared.refreshReminder() }
            .onChange(of: matchIcon) { updateIcon() }
            .alert(
                "Couldn’t change app icon",
                isPresented: Binding(get: { iconError != nil }, set: { if !$0 { iconError = nil } })
            ) {
                Button("OK") { iconError = nil }
            } message: { Text(iconError ?? "") }
        }
        .presentationBackground(Theme.background)
    }

    private var appVersion: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "v\(short) (\(build))"
    }

    nonisolated private static func notificationsDenied() async -> Bool {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        return settings.authorizationStatus == .denied
    }

    private func updateIcon() {
        let app = UIApplication.shared
        let desired = matchIcon ? theme.icon : nil
        guard app.supportsAlternateIcons, app.alternateIconName != desired else { return }
        Task {
            do { try await app.setAlternateIconName(desired) }
            catch { iconError = error.localizedDescription }
        }
    }
}

private struct AppearancePicker: View {
    @Binding var selection: Appearance
    let theme: Theme

    var body: some View {
        HStack(spacing: 12) {
            ForEach(Appearance.allCases) { option in
                let selected = selection == option
                Button { selection = option } label: {
                    VStack(spacing: 10) {
                        preview(for: option)
                            .frame(maxWidth: .infinity)
                            .frame(height: 106)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(
                                        selected ? theme.color : Theme.border,
                                        lineWidth: selected ? 2.5 : 1
                                    )
                            }

                        HStack(spacing: 5) {
                            Image(systemName: icon(for: option))
                                .font(.system(size: 13, weight: selected ? .semibold : .regular))
                            Text(option.title)
                                .font(.system(size: 13, weight: selected ? .semibold : .regular))
                        }
                        .foregroundStyle(selected ? Theme.text : Theme.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(option.title)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    private func icon(for option: Appearance) -> String {
        switch option {
        case .system: "circle.lefthalf.filled"
        case .light: "sun.max"
        case .dark: "moon"
        }
    }

    @ViewBuilder
    private func preview(for option: Appearance) -> some View {
        switch option {
        case .system:
            HStack(spacing: 0) {
                AppearancePreviewPane(dark: false, theme: theme, split: true)
                AppearancePreviewPane(dark: true, theme: theme, split: true)
            }
        case .light:
            AppearancePreviewPane(dark: false, theme: theme, split: false)
        case .dark:
            AppearancePreviewPane(dark: true, theme: theme, split: false)
        }
    }
}

private struct AppearancePreviewPane: View {
    let dark: Bool
    let theme: Theme
    let split: Bool

    var body: some View {
        let bg = dark ? Theme.color(0x0D0E13) : Theme.color(0xF6F7FA)
        let header = dark ? Theme.color(0xE0E3EE) : Theme.color(0x2C2F3E)
        let primaryBar = dark ? Color.white.opacity(0.45) : Color.black.opacity(0.42)
        let secondaryBar = dark ? Color.white.opacity(0.22) : Color.black.opacity(0.20)

        VStack(alignment: .leading, spacing: 8) {
            Capsule()
                .fill(header)
                .frame(width: split ? 24 : 30, height: 5)
                .padding(.bottom, 2)

            ForEach(0..<3, id: \.self) { _ in
                HStack(spacing: split ? 4 : 7) {
                    Circle()
                        .fill(theme.gradient)
                        .frame(width: 12, height: 12)
                    VStack(alignment: .leading, spacing: 3) {
                        Capsule()
                            .fill(primaryBar)
                            .frame(maxWidth: .infinity)
                            .frame(height: 3)
                        Capsule()
                            .fill(secondaryBar)
                            .frame(width: split ? 14 : 26, height: 3)
                    }
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, split ? 7 : 10)
        .padding(.top, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(bg)
    }
}
