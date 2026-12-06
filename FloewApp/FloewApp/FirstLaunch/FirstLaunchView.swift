import AppKit
import SwiftUI
import FloewCore

/// Flagship macOS Welcome window shown on first install and via
/// Settings → About → "Review welcome".
struct FirstLaunchView: View {
    @EnvironmentObject var settingsVM: SettingsStoreViewModel
    var onDismiss: () -> Void
    var onOpenSettings: () -> Void

    @State private var appeared = false

    private static let accentBlue = Color(red: 0.145, green: 0.455, blue: 0.955)
    private var lang: AppLanguage { settingsVM.language }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 20) {
                // MARK: Hero Identity
                VStack(spacing: 12) {
                    if let appIcon = NSApp.applicationIconImage {
                        Image(nsImage: appIcon)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: 68, height: 68)
                            .shadow(color: .black.opacity(0.32), radius: 14, y: 6)
                    }

                    VStack(spacing: 5) {
                        Text(lang.t("Welcome to Floew", id: "Selamat datang di Floew"))
                            .font(.system(size: 24, weight: .bold))
                            .tracking(-0.4)

                        Text(lang.t(
                            "Fast Launch presets, window layouts, and quick controls — right from your menu bar.",
                            id: "Preset Fast Launch, tata letak jendela, dan kontrol cepat — langsung dari menu bar kamu."
                        ))
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 380)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                // MARK: Menu Bar Spotlight
                MenuBarIllustration(language: lang)

                // MARK: Core Capabilities
                VStack(spacing: 0) {
                    WelcomeFeatureRow(
                        icon: "play.square.stack.fill",
                        title: "Fast Launch",
                        subtitle: lang.t(
                            "Open your whole app stack and snap every window in one click.",
                            id: "Buka seluruh aplikasi dan rapikan semua jendela dalam satu klik."
                        ),
                        shortcut: "⌥⌘1"
                    )
                    Divider()
                        .opacity(0.35)
                        .padding(.leading, 54)
                    WelcomeFeatureRow(
                        icon: "rectangle.split.2x2",
                        title: lang.t("Window Layouts", id: "Tata Letak Jendela"),
                        subtitle: lang.t(
                            "Arrange windows into Halves, Thirds, Quads, or custom grids.",
                            id: "Susun jendela ke Halves, Thirds, Quads, atau grid buatanmu sendiri."
                        ),
                        shortcut: "⌃⌘1"
                    )
                    Divider()
                        .opacity(0.35)
                        .padding(.leading, 54)
                    WelcomeFeatureRow(
                        icon: "switch.2",
                        title: lang.t("Quick Controls", id: "Kontrol Cepat"),
                        subtitle: lang.t(
                            "Tune animation speed, drag-to-swap, Dock clearance, or switch language anytime.",
                            id: "Atur kecepatan animasi, geser-tukar, jarak Dock, atau ganti bahasa kapan saja."
                        )
                    )
                }
                .background(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(Color.primary.opacity(0.045))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .stroke(Color.primary.opacity(0.09), lineWidth: 0.75)
                )
            }
            .padding(.horizontal, 28)
            .padding(.top, 28)
            .padding(.bottom, 20)

            Spacer(minLength: 0)

            Divider()
                .opacity(0.35)

            // MARK: Footer Actions
            HStack(spacing: 10) {
                WelcomeSecondaryButton(title: lang.t("Open Settings", id: "Buka Pengaturan"), systemName: "gearshape") {
                    onOpenSettings()
                }

                Spacer()

                WelcomePrimaryButton(title: lang.t("Get Started", id: "Mulai")) {
                    onDismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 14)
            .background(Color.primary.opacity(0.025))
        }
        .frame(width: 520, height: 540)
        .opacity(appeared ? 1 : 0)
        .offset(y: appeared ? 0 : 6)
        .onAppear {
            withAnimation(.easeOut(duration: 0.26)) {
                appeared = true
            }
        }
    }
}

private struct WelcomeFeatureRow: View {
    let icon: String
    let title: String
    let subtitle: String
    var shortcut: String? = nil

    private static let accentBlue = Color(red: 0.145, green: 0.455, blue: 0.955)

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Self.accentBlue.opacity(0.16))
                    .frame(width: 30, height: 30)
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(red: 0.36, green: 0.66, blue: 1.0))
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            if let shortcut {
                Text(shortcut)
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3.5)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.primary.opacity(0.07))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(Color.primary.opacity(0.09), lineWidth: 0.75)
                    )
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }
}

private struct WelcomePrimaryButton: View {
    let title: String
    let action: () -> Void
    @State private var hovering = false

    private static let accentBlue = Color(red: 0.145, green: 0.455, blue: 0.955)

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 18)
                .frame(height: 34)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(hovering ? Self.accentBlue.opacity(0.92) : Self.accentBlue)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .stroke(Color.white.opacity(0.18), lineWidth: 0.75)
                )
                .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

private struct WelcomeSecondaryButton: View {
    let title: String
    let systemName: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: systemName)
                    .font(.system(size: 12, weight: .medium))
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
            }
            .foregroundStyle(.primary.opacity(0.9))
            .padding(.horizontal, 14)
            .frame(height: 34)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(hovering ? Color.primary.opacity(0.12) : Color.primary.opacity(0.065))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .stroke(Color.primary.opacity(0.1), lineWidth: 0.75)
            )
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

#Preview {
    FirstLaunchView(onDismiss: {}, onOpenSettings: {})
}
