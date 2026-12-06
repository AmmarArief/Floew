import AppKit
import SwiftUI
import FloewCore

extension AppAppearance {
    var swiftUIColorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light:  return .light
        case .dark:   return .dark
        }
    }

    var nsAppearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light:  return NSAppearance(named: .aqua)
        case .dark:   return NSAppearance(named: .darkAqua)
        }
    }
}

/// Shared visual language for all Floew Settings tabs: adapts cleanly between
/// dark obsidian glass and crisp elevated luminous white cards in Light mode.
enum SettingsTheme {
    static let accentBlue = Color(red: 0.145, green: 0.455, blue: 0.955)
    static let cardFill = Color.primary.opacity(0.055)
    static let cardStroke = Color.primary.opacity(0.09)
    static let dividerColor = Color.primary.opacity(0.09)

    static func surfaceFill(for scheme: ColorScheme) -> Color {
        scheme == .light ? Color.white.opacity(0.86) : Color.primary.opacity(0.055)
    }

    static func surfaceStroke(for scheme: ColorScheme) -> Color {
        scheme == .light ? Color.black.opacity(0.075) : Color.primary.opacity(0.09)
    }

    static func surfaceShadow(for scheme: ColorScheme) -> Color {
        scheme == .light ? Color.black.opacity(0.045) : Color.clear
    }
}

struct SettingsScrollPage<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 20) {
                content()
            }
            .padding(.horizontal, 26)
            .padding(.vertical, 22)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct SettingsSectionHeading: View {
    let title: String

    init(_ title: String) {
        self.title = title
    }

    var body: some View {
        Text(title)
            .font(.system(size: 13.5, weight: .semibold))
            .foregroundStyle(.primary)
            .padding(.leading, 2)
    }
}

struct SettingsCard<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: () -> Content
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        content()
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(SettingsTheme.surfaceFill(for: colorScheme))
                    .shadow(
                        color: SettingsTheme.surfaceShadow(for: colorScheme),
                        radius: colorScheme == .light ? 6 : 0,
                        x: 0,
                        y: colorScheme == .light ? 2 : 0
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(SettingsTheme.surfaceStroke(for: colorScheme), lineWidth: 0.75)
            )
    }
}

struct SettingsDivider: View {
    var body: some View {
        Rectangle()
            .fill(SettingsTheme.dividerColor)
            .frame(height: 0.75)
    }
}

struct SettingsToggleRow: View {
    let title: String
    var subtitle: String? = nil
    @Binding var isOn: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.primary)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 10)
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(SettingsTheme.accentBlue)
        }
    }
}

struct SettingsPillButton: View {
    let title: String
    var systemImage: String? = nil
    var role: ButtonRole? = nil
    var isDisabled: Bool = false
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 12, weight: .medium))
                }
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
            }
            .foregroundStyle(foregroundColor)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(backgroundColor)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(borderColor, lineWidth: 0.75)
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.45 : 1.0)
        .onHover { hovering = $0 }
    }

    private var foregroundColor: Color {
        if role == .destructive {
            return Color(red: 1.0, green: 0.45, blue: 0.45)
        }
        return .primary.opacity(0.92)
    }

    private var backgroundColor: Color {
        if role == .destructive {
            return hovering && !isDisabled ? Color.red.opacity(0.22) : Color.red.opacity(0.11)
        }
        return hovering && !isDisabled ? Color.primary.opacity(0.15) : Color.primary.opacity(0.085)
    }

    private var borderColor: Color {
        if role == .destructive {
            return Color.red.opacity(0.28)
        }
        return Color.primary.opacity(0.11)
    }
}

/// Shared live persistence state displayed by auto-saving Settings tabs
/// (`WorkspacesTab` and `LayoutsTab`).
enum SettingsAutoSaveStatus: Equatable {
    case idle
    case saving
    case saved
    case error(String)
}

/// Compact pinned status badge showing auto-save readiness, in-flight debounce,
/// brief green "Saved" confirmation, or error state.
struct SettingsAutoSaveBadge: View {
    let status: SettingsAutoSaveStatus
    var language: AppLanguage = .english

    var body: some View {
        Group {
            switch status {
            case .idle:
                HStack(spacing: 4) {
                    Image(systemName: "checkmark.circle")
                        .font(.system(size: 11))
                    Text(language.t("Auto-save", id: "Simpan otomatis"))
                        .font(.system(size: 11, weight: .medium))
                }
                .foregroundStyle(.tertiary)
            case .saving:
                HStack(spacing: 4) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.system(size: 10.5))
                    Text(language.t("Saving…", id: "Menyimpan…"))
                        .font(.system(size: 11, weight: .medium))
                }
                .foregroundStyle(.secondary)
            case .saved:
                HStack(spacing: 4) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 11))
                    Text(language.t("Saved", id: "Tersimpan"))
                        .font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(Color(red: 0.22, green: 0.78, blue: 0.44))
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .background(
                    Capsule()
                        .fill(Color(red: 0.22, green: 0.78, blue: 0.44).opacity(0.14))
                )
            case .error(let message):
                HStack(spacing: 4) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                    Text(language.t("Not saved", id: "Gagal disimpan"))
                        .font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(.red)
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .background(
                    Capsule()
                        .fill(Color.red.opacity(0.14))
                )
                .help(message)
            }
        }
        .fixedSize()
        .animation(.easeInOut(duration: 0.16), value: status)
    }
}

/// Two-option segmented switcher for `English` / `Bahasa Indonesia`.
/// - `.compact`: equal-width full-row bar (`English | Indonesia`) for sidebars & popovers.
/// - `.full`: intrinsic-width bar (`English | Bahasa Indonesia`) for Settings cards.
struct LanguageSegmentedControl: View {
    enum Style {
        case compact
        case full
    }

    let selection: AppLanguage
    var style: Style = .compact
    let onSelect: (AppLanguage) -> Void

    private func label(for option: AppLanguage) -> String {
        switch (style, option) {
        case (.compact, .english):    return "English"
        case (.compact, .indonesian): return "Indonesia"
        case (.full, .english):       return "English"
        case (.full, .indonesian):    return "Bahasa Indonesia"
        }
    }

    var body: some View {
        HStack(spacing: 3) {
            ForEach(AppLanguage.allCases) { option in
                let isSelected = selection == option
                Button {
                    withAnimation(.easeOut(duration: 0.14)) {
                        onSelect(option)
                    }
                } label: {
                    Text(label(for: option))
                        .font(.system(
                            size: style == .compact ? 11 : 11.5,
                            weight: .semibold
                        ))
                        .lineLimit(1)
                        .fixedSize(horizontal: style == .full, vertical: true)
                        .foregroundStyle(isSelected ? .white : .primary.opacity(0.8))
                        .frame(maxWidth: style == .compact ? .infinity : nil)
                        .padding(.horizontal, style == .compact ? 8 : 12)
                        .padding(.vertical, style == .compact ? 5 : 5.5)
                        .background(
                            RoundedRectangle(cornerRadius: style == .compact ? 6.5 : 7, style: .continuous)
                                .fill(isSelected ? SettingsTheme.accentBlue : Color.clear)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: style == .compact ? 6.5 : 7, style: .continuous))
                }
                .buttonStyle(.plain)
                .help(option.displayName)
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: style == .compact ? 8.5 : 9, style: .continuous)
                .fill(Color.primary.opacity(0.08))
        )
        .overlay(
            RoundedRectangle(cornerRadius: style == .compact ? 8.5 : 9, style: .continuous)
                .stroke(Color.primary.opacity(0.1), lineWidth: 0.75)
        )
        .fixedSize(horizontal: style == .full, vertical: true)
    }
}
