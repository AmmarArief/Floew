import AppKit
import FloewCore
import Foundation
import SwiftUI

// MARK: - Shared Keep Awake Visual Extensions

extension KeepAwakeIconColor {
    /// SwiftUI accent color derived from the model's RGB triple.
    var swiftUIColor: Color {
        let components = rgb
        return Color(red: components.r, green: components.g, blue: components.b)
    }

    /// High-contrast foreground color for text/icons placed on top of a solid `swiftUIColor` pill.
    var onAccentForeground: Color {
        switch self {
        case .amber:
            return Color(red: 0.13, green: 0.08, blue: 0.01)
        case .emerald:
            return Color(red: 0.02, green: 0.15, blue: 0.08)
        case .cobalt, .coral, .violet:
            return .white
        }
    }
}

extension KeepAwakeActivationReason {
    /// Localized badge label explaining why Keep Awake is active.
    func badgeText(in lang: AppLanguage) -> String {
        switch self {
        case .manual:
            return lang.t("Manual", id: "Manual")
        case .externalDisplay:
            return lang.t("External Display", id: "Layar Eksternal")
        case .acPower:
            return lang.t("AC Power", id: "Daya AC")
        case .runningApp(let bundleID):
            return KeepAwakeAppLookup.displayName(for: bundleID)
        }
    }

    /// SF Symbol representing this activation trigger.
    var symbolName: String {
        switch self {
        case .manual:
            return "hand.tap.fill"
        case .externalDisplay:
            return "display"
        case .acPower:
            return "bolt.fill"
        case .runningApp:
            return "app.badge.checkmark.fill"
        }
    }
}

/// Resolves macOS application display names and icons from bundle identifiers.
enum KeepAwakeAppLookup {
    /// `urlForApplication(withBundleIdentifier:)` hits LaunchServices and re-reads
    /// the bundle's `Info.plist`, and it is called from row bodies that re-evaluate
    /// on every countdown tick. Cache both results in a bounded cache so a running
    /// Keep Awake session does not re-resolve the same app once per second.
    @MainActor private static let nameCache: NSCache<NSString, NSString> = {
        let cache = NSCache<NSString, NSString>()
        cache.countLimit = 64
        return cache
    }()

    @MainActor private static let iconCache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 32
        cache.totalCostLimit = 2 * 1024 * 1024
        return cache
    }()

    @MainActor
    static func displayName(for bundleID: String) -> String {
        let key = bundleID as NSString
        if let cached = nameCache.object(forKey: key) { return cached as String }
        let resolved: String
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            let raw = FileManager.default.displayName(atPath: url.path)
            resolved = raw.hasSuffix(".app") ? String(raw.dropLast(4)) : raw
        } else {
            resolved = bundleID.components(separatedBy: ".").last ?? bundleID
        }
        nameCache.setObject(resolved as NSString, forKey: key)
        return resolved
    }

    @MainActor
    static func icon(for bundleID: String) -> NSImage? {
        let key = bundleID as NSString
        if let cached = iconCache.object(forKey: key) { return cached }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return nil
        }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        let cost = Int(icon.size.width * icon.size.height * 4)
        iconCache.setObject(icon, forKey: key, cost: cost)
        return icon
    }
}

/// Renders the selected Keep Awake glyph (Floew template mark or SF Symbol).
struct KeepAwakeGlyph: View {
    let style: KeepAwakeIconStyle
    let size: CGFloat
    var weight: Font.Weight = .semibold

    var body: some View {
        if let symbol = style.symbolName {
            Image(systemName: symbol)
                .font(.system(size: size, weight: weight))
        } else {
            Image("MenuBarIcon")
                .renderingMode(.template)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: size * 1.44, height: size)
        }
    }
}

// MARK: - Interactive Countdown Dial

/// Signature Floew circular countdown dial with a precision tick rim,
/// animated progress ring, and tactile center toggle orb.
struct KeepAwakeDialView<Controller: KeepAwakeManaging>: View {
    @ObservedObject var controller: Controller
    let iconStyle: KeepAwakeIconStyle
    let iconColor: KeepAwakeIconColor
    let language: AppLanguage
    var diameter: CGFloat = 112

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovering = false

    private static var pausedAmber: Color { Color(red: 0.90, green: 0.64, blue: 0.22) }

    private var accent: Color {
        iconColor.swiftUIColor
    }

    private var ringTint: Color {
        if controller.isPausedForLock {
            return Self.pausedAmber
        }
        return controller.isActive ? accent : Color.primary.opacity(0.28)
    }

    private var ringWidth: CGFloat {
        max(5.5, diameter * 0.056)
    }

    private var orbDiameter: CGFloat {
        max(56, diameter - (ringWidth * 2) - 12)
    }

    private var primaryReadout: String {
        guard controller.isActive else {
            return language.t("Off", id: "Mati")
        }
        return controller.formattedRemaining
    }

    private var readoutFontSize: CGFloat {
        let base = diameter * 0.145
        if !controller.isActive {
            return max(12.5, base)
        }
        if primaryReadout.count >= 7 {
            return max(11.0, diameter * 0.122)
        }
        if primaryReadout == "∞" {
            return max(15.5, diameter * 0.185)
        }
        return max(12.5, base)
    }

    private var statusSubtitle: String {
        if controller.isPausedForLock {
            return language.t("Paused", id: "Jeda")
        }
        if controller.isActive {
            return language.t("Active", id: "Aktif")
        }
        return language.t("Tap to start", id: "Ketuk mulai")
    }

    private var accessibilityStatusLabel: String {
        if controller.isPausedForLock {
            return language.t(
                "Keep Awake paused while locked. Tap to stop.",
                id: "Keep Awake dijeda saat terkunci. Ketuk untuk menghentikan."
            )
        }
        if controller.isActive {
            return language.t(
                "Keep Awake active, \(controller.formattedRemaining) remaining. Tap to stop.",
                id: "Keep Awake aktif, tersisa \(controller.formattedRemaining). Ketuk untuk menghentikan."
            )
        }
        return language.t(
            "Keep Awake is off. Tap to start.",
            id: "Keep Awake mati. Ketuk untuk memulai."
        )
    }

    private var tooltipText: String {
        if controller.isActive {
            return language.t("Stop Keep Awake", id: "Hentikan Keep Awake")
        }
        return language.t("Start Keep Awake", id: "Mulai Keep Awake")
    }

    var body: some View {
        Button {
            controller.toggleDefault()
        } label: {
            ZStack {
                // Precision dial tick marks around the outer track
                dialTicks

                // Base circular track
                Circle()
                    .stroke(Color.primary.opacity(0.09), lineWidth: ringWidth)

                // Animated remaining progress arc
                if controller.isActive {
                    Circle()
                        .trim(from: 0, to: max(0.015, controller.remainingFraction))
                        .stroke(
                            ringTint,
                            style: StrokeStyle(lineWidth: ringWidth, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .opacity(controller.isPausedForLock ? 0.55 : 1.0)
                        .shadow(
                            color: controller.isPausedForLock
                                ? Self.pausedAmber.opacity(0.18)
                                : accent.opacity(0.32),
                            radius: controller.isPausedForLock ? 4 : 7,
                            x: 0,
                            y: 2
                        )
                        .animation(
                            reduceMotion ? nil : .easeOut(duration: 0.32),
                            value: controller.remainingFraction
                        )
                }

                // Subtle hover halo around the center orb
                Circle()
                    .fill(ringTint.opacity(isHovering ? (controller.isActive ? 0.16 : 0.08) : 0))
                    .frame(width: orbDiameter + 6, height: orbDiameter + 6)
                    .animation(.easeOut(duration: 0.16), value: isHovering)

                // Center tactile orb
                Circle()
                    .fill(orbFillColor)
                    .frame(width: orbDiameter, height: orbDiameter)
                    .overlay(
                        Circle()
                            .stroke(orbBorderColor, lineWidth: 0.9)
                    )
                    .shadow(
                        color: Color.black.opacity(controller.isActive ? 0.14 : 0.08),
                        radius: 4,
                        x: 0,
                        y: 2
                    )

                // Glyph, tabular readout, and state subtitle
                VStack(spacing: max(1.5, diameter * 0.02)) {
                    KeepAwakeGlyph(
                        style: iconStyle,
                        size: max(14, diameter * 0.165),
                        weight: .semibold
                    )
                    .foregroundStyle(glyphForeground)

                    Text(primaryReadout)
                        .font(.system(size: readoutFontSize, weight: .bold).monospacedDigit())
                        .foregroundStyle(controller.isActive ? Color.primary : Color.primary.opacity(0.84))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .contentTransition(.numericText())

                    Text(statusSubtitle)
                        .font(.system(size: max(8.5, diameter * 0.084), weight: .medium))
                        .foregroundStyle(subtitleForeground)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .frame(width: orbDiameter - 12)
            }
            .frame(width: diameter, height: diameter)
            .contentShape(Circle())
        }
        .buttonStyle(DialOrbButtonStyle(isHovering: isHovering, reduceMotion: reduceMotion))
        .onHover { isHovering = $0 }
        .accessibilityLabel(accessibilityStatusLabel)
        .help(tooltipText)
    }

    private var dialTicks: some View {
        ZStack {
            ForEach(0..<12, id: \.self) { index in
                Capsule()
                    .fill(
                        controller.isActive
                            ? ringTint.opacity(index % 3 == 0 ? 0.34 : 0.16)
                            : Color.primary.opacity(index % 3 == 0 ? 0.16 : 0.08)
                    )
                    .frame(width: index % 3 == 0 ? 1.5 : 1.0, height: index % 3 == 0 ? 4.5 : 3.0)
                    .offset(y: -(diameter / 2) + ringWidth + 4.5)
                    .rotationEffect(.degrees(Double(index) * 30))
            }
        }
    }

    private var orbFillColor: Color {
        if controller.isPausedForLock {
            return Self.pausedAmber.opacity(isHovering ? 0.18 : 0.12)
        }
        if controller.isActive {
            return colorScheme == .light
                ? Color.white.opacity(isHovering ? 0.98 : 0.94)
                : accent.opacity(isHovering ? 0.18 : 0.11)
        }
        return colorScheme == .light
            ? Color.white.opacity(isHovering ? 0.96 : 0.88)
            : Color.primary.opacity(isHovering ? 0.105 : 0.06)
    }

    private var orbBorderColor: Color {
        if controller.isPausedForLock {
            return Self.pausedAmber.opacity(isHovering ? 0.50 : 0.34)
        }
        if controller.isActive {
            return accent.opacity(isHovering ? 0.55 : 0.36)
        }
        return Color.primary.opacity(isHovering ? 0.22 : 0.11)
    }

    private var glyphForeground: Color {
        if controller.isPausedForLock {
            return Self.pausedAmber
        }
        if controller.isActive {
            return accent
        }
        return .primary.opacity(isHovering ? 0.92 : 0.68)
    }

    private var subtitleForeground: Color {
        if controller.isPausedForLock {
            return Self.pausedAmber
        }
        if controller.isActive {
            return .secondary
        }
        return .secondary.opacity(0.85)
    }
}

private struct DialOrbButtonStyle: ButtonStyle {
    let isHovering: Bool
    let reduceMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        let targetScale: CGFloat = configuration.isPressed ? 0.97 : (isHovering ? 1.02 : 1.0)
        configuration.label
            .scaleEffect(reduceMotion ? 1.0 : targetScale)
            .animation(
                reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.72),
                value: configuration.isPressed
            )
            .animation(
                reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.76),
                value: isHovering
            )
    }
}
