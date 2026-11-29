import Foundation
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

enum Theme: String, CaseIterable, Identifiable, Sendable {
    case violet, orange, ember, gold, lime, mint, teal, blue, pink, silver
    var id: Self { self }
    var title: String { rawValue.capitalized }

    var rgb: UInt32 {
        switch self {
        case .violet: 0x9E6BFA
        case .orange: 0xFA7A2E
        case .ember: 0xEB4742
        case .gold: 0xF5BD38
        case .lime: 0x8FD93D
        case .mint: 0x3DD69E
        case .teal: 0x2EB8D1
        case .blue: 0x3D85FA
        case .pink: 0xF25794
        case .silver: 0xC7CCD6
        }
    }

    /// The solid accent, slightly deepened on light backgrounds and lifted on dark ones.
    var color: Color { Theme.accent(rgb) }
    /// High-contrast foreground drawn on top of the accent or gradient.
    var onColor: Color { Theme.onAccent(rgb) }
    /// A subtle wash of the accent for selected pills and tinted badges.
    var soft: Color { color.opacity(0.14) }
    /// Signature two-stop gradient matching the Binary app icon family.
    var gradient: LinearGradient { Theme.gradient(for: rgb) }
    /// Soft ambient glow tint used behind hero surfaces.
    var glow: Color { Theme.deepAccent(rgb) }

    /// Violet is the primary icon; every other theme has an alternate.
    var icon: String? { self == .violet ? nil : "AppIcon-\(title)" }

    /// The theme is shared with the widget extension through the app group.
    static let key = "theme"
    static var defaults: UserDefaults { UserDefaults(suiteName: HabitStore.groupID) ?? .standard }
    static var current: Theme { Theme(rawValue: defaults.string(forKey: key) ?? "") ?? .violet }

    /// Earlier builds stored the theme in standard defaults. Copy it across once.
    static func migrate() {
        let group = defaults
        guard group.string(forKey: key) == nil,
              let old = UserDefaults.standard.string(forKey: key) else { return }
        group.set(old, forKey: key)
    }

    // MARK: Design tokens ("Orbital"). Deep obsidian dark, crisp lunar alabaster light.

    static let background = dynamic(light: 0xF4F5F9, dark: 0x0D0E13)
    static let surface = dynamic(light: 0xFFFFFF, dark: 0x161822)
    static let surfaceElevated = dynamic(light: 0xECEEF5, dark: 0x1F2230)
    static let text = dynamic(light: 0x12141D, dark: 0xF5F6FA)
    static let secondary = dynamic(light: 0x64687A, dark: 0x8E92A4)
    static let tertiary = dynamic(light: 0x9DA1B3, dark: 0x55596B)
    static let line = dynamicColor(
        light: color(0x12141D).opacity(0.08),
        dark: Color.white.opacity(0.08)
    )
    /// Subtle specular hairline for elevated cards and pills.
    static let border = dynamicColor(
        light: color(0x12141D).opacity(0.07),
        dark: Color.white.opacity(0.09)
    )
    /// Empty rings, unfilled cadence notches, and segmented tracks.
    static let track = dynamicColor(
        light: color(0x12141D).opacity(0.08),
        dark: Color.white.opacity(0.09)
    )
    /// Completed historical days in the 7-day cadence strip.
    static let mark = dynamic(light: 0x262938, dark: 0xD8DCEB)
    /// High-contrast monochrome ink for secondary controls.
    static let ink = dynamic(light: 0x12141D, dark: 0xF5F6FA)
    static let onInk = dynamic(light: 0xFFFFFF, dark: 0x0D0E13)
    static let shadow = dynamicColor(
        light: color(0x12141D).opacity(0.06),
        dark: Color.black.opacity(0.35)
    )

    static func color(_ rgb: UInt32) -> Color {
        Color(
            red: Double((rgb >> 16) & 255) / 255,
            green: Double((rgb >> 8) & 255) / 255,
            blue: Double(rgb & 255) / 255
        )
    }

    private static func components(_ rgb: UInt32) -> (Double, Double, Double) {
        (Double((rgb >> 16) & 255) / 255,
         Double((rgb >> 8) & 255) / 255,
         Double(rgb & 255) / 255)
    }

    private static func mix(_ a: (Double, Double, Double), _ b: (Double, Double, Double), _ t: Double) -> (Double, Double, Double) {
        (a.0 + (b.0 - a.0) * t, a.1 + (b.1 - a.1) * t, a.2 + (b.2 - a.2) * t)
    }

    private static func makeColor(_ c: (Double, Double, Double)) -> Color {
        Color(red: min(1, max(0, c.0)), green: min(1, max(0, c.1)), blue: min(1, max(0, c.2)))
    }

    private static func luminance(_ rgb: UInt32) -> Double {
        let (r, g, b) = components(rgb)
        return 0.2126 * r + 0.7152 * g + 0.0722 * b
    }

    /// Lighter top stop of the icon-matched gradient.
    static func lightAccent(_ rgb: UInt32) -> Color {
        if rgb == Theme.violet.rgb { return color(0xFF9BC8) }
        let base = components(rgb)
        let warm = mix(base, components(0xFF9BC8), 0.28)
        return makeColor(mix(warm, (1, 1, 1), 0.22))
    }

    /// Deeper bottom stop of the icon-matched gradient.
    static func deepAccent(_ rgb: UInt32) -> Color {
        if rgb == Theme.violet.rgb { return color(0x7448EE) }
        return makeColor(mix(components(rgb), (0, 0, 0), 0.12))
    }

    /// Two-stop luminous gradient matching the Warhound Binary app icons.
    static func gradient(
        for rgb: UInt32,
        startPoint: UnitPoint = .topLeading,
        endPoint: UnitPoint = .bottomTrailing
    ) -> LinearGradient {
        LinearGradient(
            colors: [lightAccent(rgb), deepAccent(rgb)],
            startPoint: startPoint,
            endPoint: endPoint
        )
    }

    static func accent(_ rgb: UInt32) -> Color {
        let base = components(rgb)
        return dynamicColor(
            light: makeColor(mix(base, (0, 0, 0), 0.14)),
            dark: makeColor(mix(base, (1, 1, 1), 0.08))
        )
    }

    static func onAccent(_ rgb: UInt32) -> Color {
        luminance(rgb) > 0.62 ? color(0x12141D) : .white
    }

    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        dynamicColor(light: color(light), dark: color(dark))
    }

    private static func dynamicColor(light: Color, dark: Color) -> Color {
        #if os(iOS)
        Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(dark) : UIColor(light) })
        #else
        dark
        #endif
    }
}

/// How the app picks light or dark.
enum Appearance: String, CaseIterable, Identifiable, Sendable {
    case system, light, dark
    var id: Self { self }
    var title: String { rawValue.capitalized }
    var scheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

// MARK: - Shared Orbital Components

/// The Binary brand mark: tilted open orbital arc, moon in its gap, and inner planet.
struct BinaryMark: View {
    var tint: UInt32 = Theme.violet.rgb

    var body: some View {
        Canvas { context, size in
            let s = min(size.width, size.height)
            let cx = size.width / 2
            let cy = size.height / 2

            // Geometry mirrors Design/icon/generate.py (rx=330, ry=265, tilt=-40deg).
            let rx = 330.0
            let ry = 265.0
            let tilt = -40.0 * .pi / 180.0
            let cosT = cos(tilt)
            let sinT = sin(tilt)

            func point(_ angleDeg: Double, scale: Double = 1.0) -> CGPoint {
                let rad = angleDeg * .pi / 180.0
                let x = rx * scale * cos(rad)
                let y = ry * scale * sin(rad)
                return CGPoint(x: x * cosT - y * sinT, y: x * sinT + y * cosT)
            }

            let strokeDesign = 96.0
            let moonR = 58.0
            let planetR = 82.0
            // Bounding span of the mark in design units is ~730.
            let k = (s * 0.90) / 730.0

            func map(_ p: CGPoint) -> CGPoint {
                CGPoint(x: cx + p.x * k, y: cy + p.y * k)
            }

            let shading = GraphicsContext.Shading.linearGradient(
                Gradient(colors: [Theme.lightAccent(tint), Theme.deepAccent(tint)]),
                startPoint: CGPoint(x: cx, y: cy - s * 0.45),
                endPoint: CGPoint(x: cx, y: cy + s * 0.45)
            )

            var arc = Path()
            let steps = 120
            let startDeg = 32.0
            let endDeg = 328.0
            for i in 0...steps {
                let deg = startDeg + (endDeg - startDeg) * Double(i) / Double(steps)
                let pt = map(point(deg))
                if i == 0 { arc.move(to: pt) } else { arc.addLine(to: pt) }
            }
            context.stroke(
                arc,
                with: shading,
                style: StrokeStyle(lineWidth: strokeDesign * k, lineCap: .round, lineJoin: .round)
            )

            let moonCenter = map(point(0))
            let moonRadius = moonR * k
            context.fill(
                Path(ellipseIn: CGRect(
                    x: moonCenter.x - moonRadius, y: moonCenter.y - moonRadius,
                    width: moonRadius * 2, height: moonRadius * 2
                )),
                with: shading
            )

            let planetCenter = map(point(180, scale: 0.42))
            let planetRadius = planetR * k
            context.fill(
                Path(ellipseIn: CGRect(
                    x: planetCenter.x - planetRadius, y: planetCenter.y - planetRadius,
                    width: planetRadius * 2, height: planetRadius * 2
                )),
                with: shading
            )
        }
        .accessibilityHidden(true)
    }
}

/// Tactile binary state orb: dormant ring (0) or luminous gradient orb with crisp check (1).
struct BinaryOrb: View {
    let done: Bool
    let tint: UInt32
    var size: CGFloat = 34
    var monochrome: Bool = false

    var body: some View {
        ZStack {
            if done {
                if monochrome {
                    Circle().fill(Color.white)
                } else {
                    Circle()
                        .fill(Theme.gradient(for: tint))
                        .shadow(color: Theme.deepAccent(tint).opacity(0.35), radius: size * 0.22, y: size * 0.08)
                }
                Image(systemName: "checkmark")
                    .font(.system(size: size * 0.40, weight: .bold))
                    .foregroundStyle(monochrome ? Color.black : Theme.onAccent(tint))
            } else {
                Circle()
                    .strokeBorder(
                        monochrome ? Color.white.opacity(0.85) : Theme.border,
                        lineWidth: max(1.5, size * 0.06)
                    )
                    .background(
                        Circle().fill(monochrome ? Color.clear : Theme.track.opacity(0.5))
                    )
                Circle()
                    .fill(monochrome ? Color.white.opacity(0.35) : Theme.tertiary.opacity(0.45))
                    .frame(width: max(4, size * 0.16), height: max(4, size * 0.16))
            }
        }
        .frame(width: size, height: size)
        .animation(.spring(response: 0.28, dampingFraction: 0.72), value: done)
    }
}

/// Precision orbital ring gauge with zero-state clarity and optional orbiting tip node.
struct OrbitalProgressRing<Content: View>: View {
    let value: Double
    let tint: UInt32
    var lineWidth: CGFloat = 6
    var dimmed: Bool = false
    var showNode: Bool = false
    @ViewBuilder var label: Content

    private var clamped: Double { max(0, min(1, value)) }

    var body: some View {
        GeometryReader { proxy in
            let diameter = min(proxy.size.width, proxy.size.height)
            let radius = (diameter - lineWidth) / 2
            let angle = Angle.degrees(-90 + clamped * 360)
            let nodeX = proxy.size.width / 2 + CGFloat(cos(angle.radians)) * radius
            let nodeY = proxy.size.height / 2 + CGFloat(sin(angle.radians)) * radius

            ZStack {
                Circle()
                    .inset(by: lineWidth / 2)
                    .stroke(Theme.track, lineWidth: lineWidth)

                if clamped > 0 {
                    Circle()
                        .inset(by: lineWidth / 2)
                        .trim(from: 0, to: clamped)
                        .stroke(
                            Theme.gradient(for: tint, startPoint: .topLeading, endPoint: .bottomTrailing),
                            style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                        )
                        .opacity(dimmed ? 0.55 : 1)
                        .rotationEffect(.degrees(-90))
                        .shadow(
                            color: dimmed ? .clear : Theme.deepAccent(tint).opacity(0.32),
                            radius: lineWidth * 0.8
                        )
                        .animation(.spring(response: 0.45, dampingFraction: 0.84), value: clamped)
                }

                if showNode && clamped > 0.01 {
                    Circle()
                        .fill(Theme.lightAccent(tint))
                        .overlay {
                            Circle().strokeBorder(Theme.surface, lineWidth: 2)
                        }
                        .frame(width: lineWidth * 1.45, height: lineWidth * 1.45)
                        .shadow(color: Theme.lightAccent(tint).opacity(0.6), radius: 6)
                        .position(x: nodeX, y: nodeY)
                        .opacity(dimmed ? 0.65 : 1)
                        .animation(.spring(response: 0.45, dampingFraction: 0.84), value: clamped)
                }

                label
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
    }
}

extension Text {
    /// Crisp tracked uppercase section eyebrow.
    func eyebrow(_ color: Color = Theme.secondary) -> some View {
        self.font(.system(size: 11, weight: .bold, design: .monospaced))
            .tracking(1.1)
            .textCase(.uppercase)
            .foregroundStyle(color)
    }
}

extension View {
    /// Crisp elevated surface card with hairline border and subtle ambient shadow.
    func orbitalCard(cornerRadius: CGFloat = 20, highlight: Color? = nil) -> some View {
        background(Theme.surface, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(highlight ?? Theme.border, lineWidth: highlight == nil ? 1 : 1.25)
            }
            .shadow(color: Theme.shadow, radius: 12, x: 0, y: 4)
    }
}
