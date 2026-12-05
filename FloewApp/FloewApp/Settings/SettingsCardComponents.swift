import SwiftUI

/// Shared visual language for all Floew Settings tabs: subtle dark translucent
/// grouped cards, consistent spacing, switch rows, and pill action buttons.
enum SettingsTheme {
    static let accentBlue = Color(red: 0.145, green: 0.455, blue: 0.955)
    static let cardFill = Color.primary.opacity(0.055)
    static let cardStroke = Color.primary.opacity(0.09)
    static let dividerColor = Color.primary.opacity(0.09)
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
            .frame(maxWidth: 700, alignment: .leading)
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

    var body: some View {
        content()
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(SettingsTheme.cardFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(SettingsTheme.cardStroke, lineWidth: 0.75)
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

    var body: some View {
        Group {
            switch status {
            case .idle:
                HStack(spacing: 4) {
                    Image(systemName: "checkmark.circle")
                        .font(.system(size: 11))
                    Text("Auto-save")
                        .font(.system(size: 11, weight: .medium))
                }
                .foregroundStyle(.tertiary)
            case .saving:
                HStack(spacing: 4) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.system(size: 10.5))
                    Text("Saving…")
                        .font(.system(size: 11, weight: .medium))
                }
                .foregroundStyle(.secondary)
            case .saved:
                HStack(spacing: 4) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 11))
                    Text("Saved")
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
                    Text("Not saved")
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
