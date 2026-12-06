import AppKit
import SwiftUI
import FloewCore

/// Accessibility permission setup screen styled to match Floew's Welcome and
/// What's New windows: visual System Settings toggle preview, 3 clear steps,
/// local-only privacy reassurance, and a collapsible troubleshooting panel.
struct OnboardingView: View {
    @ObservedObject var settingsVM: SettingsStoreViewModel
    var onGrant: () -> Void

    @State private var showTroubleshooting: Bool = false
    @State private var showCopiedLabel: Bool = false
    @State private var appeared: Bool = false

    private static let accentBlue = Color(red: 0.145, green: 0.455, blue: 0.955)
    private static let brightBlue = Color(red: 0.34, green: 0.64, blue: 1.0)

    /// Hard-coded bundle ID so recovery stays reliable even under stale TCC grants.
    private let resetCommand = "tccutil reset Accessibility com.ammar.Floew"

    private var lang: AppLanguage { settingsVM.language }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 18) {
                // MARK: Hero Identity
                VStack(spacing: 12) {
                    ZStack(alignment: .bottomTrailing) {
                        if let appIcon = NSApp.applicationIconImage {
                            Image(nsImage: appIcon)
                                .resizable()
                                .interpolation(.high)
                                .frame(width: 62, height: 62)
                                .shadow(color: .black.opacity(0.32), radius: 12, y: 5)
                        }
                        ZStack {
                            Circle()
                                .fill(Self.accentBlue)
                                .frame(width: 24, height: 24)
                            Circle()
                                .stroke(Color.black.opacity(0.35), lineWidth: 1.5)
                                .frame(width: 24, height: 24)
                            Image(systemName: "hand.raised.fill")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.white)
                        }
                        .offset(x: 4, y: 4)
                    }

                    VStack(spacing: 5) {
                        Text(lang.t("Allow Floew to arrange windows", id: "Izinkan Floew menata jendela"))
                            .font(.system(size: 21, weight: .bold))
                            .tracking(-0.3)

                        Text(lang.t(
                            "macOS requires Accessibility access so Floew can move and resize your app windows into layouts.",
                            id: "macOS memerlukan izin Aksesibilitas agar Floew bisa memindahkan dan mengatur ukuran jendela aplikasimu."
                        ))
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 400)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                // MARK: Visual System Settings Guide Card
                VStack(alignment: .leading, spacing: 0) {
                    // Miniature System Settings toggle preview
                    VStack(alignment: .leading, spacing: 9) {
                        HStack(spacing: 5) {
                            Image(systemName: "gearshape.fill")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                            Text(lang.t("System Settings", id: "Pengaturan Sistem"))
                            Image(systemName: "chevron.right")
                                .font(.system(size: 8.5, weight: .semibold))
                                .foregroundStyle(.tertiary)
                            Text(lang.t("Privacy & Security", id: "Privasi & Keamanan"))
                            Image(systemName: "chevron.right")
                                .font(.system(size: 8.5, weight: .semibold))
                                .foregroundStyle(.tertiary)
                            Text(lang.t("Accessibility", id: "Aksesibilitas"))
                                .foregroundStyle(.primary.opacity(0.9))
                        }
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)

                        HStack(spacing: 10) {
                            if let appIcon = NSApp.applicationIconImage {
                                Image(nsImage: appIcon)
                                    .resizable()
                                    .interpolation(.high)
                                    .frame(width: 26, height: 26)
                            }
                            Text("Floew")
                                .font(.system(size: 13, weight: .semibold))
                            Spacer()
                            // Static visual illustration of the ON toggle switch
                            ZStack(alignment: .trailing) {
                                Capsule()
                                    .fill(Self.accentBlue)
                                    .frame(width: 34, height: 19)
                                Circle()
                                    .fill(.white)
                                    .frame(width: 15, height: 15)
                                    .shadow(color: .black.opacity(0.25), radius: 1.5, y: 0.5)
                                    .padding(.trailing, 2)
                            }
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(Color.primary.opacity(0.065))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .stroke(Self.accentBlue.opacity(0.55), lineWidth: 1)
                        )
                    }
                    .padding(14)

                    Divider()
                        .opacity(0.35)

                    // 3 plain-language steps
                    VStack(alignment: .leading, spacing: 9) {
                        stepRow(
                            number: "1",
                            text: lang.t(
                                "Click \"Open System Settings\" below.",
                                id: "Klik \"Buka Pengaturan Sistem\" di bawah."
                            )
                        )
                        stepRow(
                            number: "2",
                            text: lang.t(
                                "Turn on the switch next to Floew (unlock with Touch ID or password).",
                                id: "Aktifkan tombol di sebelah Floew (buka kunci dengan Touch ID atau kata sandi)."
                            )
                        )
                        stepRow(
                            number: "3",
                            text: lang.t(
                                "You're done — Floew detects access automatically within 2 seconds.",
                                id: "Selesai — Floew mendeteksi izin secara otomatis dalam 2 detik."
                            )
                        )
                    }
                    .padding(14)

                    Divider()
                        .opacity(0.35)

                    HStack(spacing: 7) {
                        Image(systemName: "lock.shield.fill")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Color(red: 0.25, green: 0.78, blue: 0.46))
                        Text(lang.t(
                            "100% local on your Mac — Floew never reads your typing, screen, or passwords.",
                            id: "100% lokal di Mac kamu — Floew tidak pernah membaca ketikan, layar, atau kata sandi."
                        ))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.primary.opacity(0.025))
                }
                .background(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(Color.primary.opacity(0.045))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .stroke(Color.primary.opacity(0.09), lineWidth: 0.75)
                )

                // MARK: Collapsible Troubleshooting (hidden until needed)
                VStack(alignment: .leading, spacing: 8) {
                    Button {
                        withAnimation(.easeOut(duration: 0.18)) {
                            showTroubleshooting.toggle()
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9.5, weight: .semibold))
                                .rotationEffect(.degrees(showTroubleshooting ? 90 : 0))
                            Text(lang.t(
                                "Already enabled, still not detected?",
                                id: "Sudah diaktifkan, tapi belum terdeteksi?"
                            ))
                                .font(.system(size: 11.5, weight: .medium))
                            Spacer()
                        }
                        .foregroundStyle(.secondary)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if showTroubleshooting {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(lang.t(
                                "After an update or rebuild, macOS can hold onto an outdated signature. Reset the stale entry and reopen Floew in one click, then turn the switch back on:",
                                id: "Setelah update atau build baru, macOS kadang masih menyimpan tanda tangan lama. Reset entri lama dan buka ulang Floew dalam satu klik, lalu nyalakan lagi sakelarnya:"
                            ))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)

                            HStack(spacing: 8) {
                                OnboardingSecondaryButton(
                                    title: lang.t("Reset & Reopen Floew", id: "Reset & Buka Ulang Floew"),
                                    systemImage: "arrow.triangle.2.circlepath",
                                    compact: true
                                ) {
                                    resetAndRelaunch()
                                }

                                OnboardingSecondaryButton(
                                    title: showCopiedLabel
                                        ? lang.t("Copied", id: "Tersalin")
                                        : lang.t("Copy command", id: "Salin perintah"),
                                    systemImage: showCopiedLabel ? "checkmark" : "doc.on.doc",
                                    compact: true
                                ) {
                                    copyResetCommand()
                                }

                                Spacer()
                            }
                        }
                        .padding(12)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color.primary.opacity(0.04))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(Color.primary.opacity(0.08), lineWidth: 0.75)
                        )
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
            }
            .padding(.horizontal, 26)
            .padding(.top, 30)
            .padding(.bottom, 18)
            }

            Divider()
                .opacity(0.35)

            // MARK: Footer Bar
            HStack(spacing: 8) {
                OnboardingSecondaryButton(title: lang.t("Quit", id: "Keluar")) {
                    NSApplication.shared.terminate(nil)
                }

                OnboardingSecondaryButton(
                    title: lang.t("Check again", id: "Periksa lagi"),
                    systemImage: "arrow.clockwise"
                ) {
                    onGrant()
                    if !AXPermission.forceRecheck() {
                        withAnimation(.easeOut(duration: 0.18)) {
                            showTroubleshooting = true
                        }
                    }
                }

                Spacer()

                OnboardingPrimaryButton(
                    title: lang.t("Open System Settings", id: "Buka Pengaturan Sistem")
                ) {
                    _ = AXPermission.requestWithPrompt()
                    if let url = AXPermission.systemSettingsURL {
                        NSWorkspace.shared.open(url)
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 14)
            .background(Color.primary.opacity(0.025))
        }
        .frame(width: 500, height: 550)
        .opacity(appeared ? 1 : 0)
        .offset(y: appeared ? 0 : 6)
        .onAppear {
            withAnimation(.easeOut(duration: 0.24)) {
                appeared = true
            }
        }
    }

    private func stepRow(number: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            ZStack {
                Circle()
                    .fill(Self.accentBlue.opacity(0.18))
                    .frame(width: 20, height: 20)
                Text(number)
                    .font(.system(size: 10.5, weight: .bold).monospacedDigit())
                    .foregroundStyle(Self.brightBlue)
            }
            Text(text)
                .font(.system(size: 12))
                .foregroundStyle(.primary.opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 1.5)
        }
    }

    private func resetAndRelaunch() {
        let bundleID = Bundle.main.bundleIdentifier ?? "com.ammar.Floew"
        let appPath = Bundle.main.bundleURL.path

        let reset = Process()
        reset.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        reset.arguments = ["reset", "Accessibility", bundleID]
        try? reset.run()
        reset.waitUntilExit()

        let reopen = Process()
        reopen.executableURL = URL(fileURLWithPath: "/bin/sh")
        reopen.arguments = ["-c", "sleep 0.6; /usr/bin/open \"$1\"", "_", appPath]
        try? reopen.run()

        NSApplication.shared.terminate(nil)
    }

    private func copyResetCommand() {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(resetCommand, forType: .string)
        withAnimation(.easeInOut(duration: 0.15)) {
            showCopiedLabel = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            withAnimation(.easeInOut(duration: 0.15)) {
                showCopiedLabel = false
            }
        }
    }
}

private struct OnboardingPrimaryButton: View {
    let title: String
    let action: () -> Void
    @State private var hovering = false

    private static let accentBlue = Color(red: 0.145, green: 0.455, blue: 0.955)

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .frame(height: 32)
                .background(
                    RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                        .fill(hovering ? Self.accentBlue.opacity(0.9) : Self.accentBlue)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                        .stroke(Color.white.opacity(0.18), lineWidth: 0.75)
                )
                .contentShape(RoundedRectangle(cornerRadius: 8.5, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

private struct OnboardingSecondaryButton: View {
    let title: String
    var systemImage: String? = nil
    var compact: Bool = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: compact ? 10.5 : 11, weight: .medium))
                }
                Text(title)
                    .font(.system(size: compact ? 11.5 : 12, weight: .medium))
            }
            .foregroundStyle(.primary.opacity(0.88))
            .padding(.horizontal, compact ? 10 : 12)
            .frame(height: compact ? 27 : 32)
            .background(
                RoundedRectangle(cornerRadius: compact ? 7 : 8.5, style: .continuous)
                    .fill(hovering ? Color.primary.opacity(0.13) : Color.primary.opacity(0.07))
            )
            .overlay(
                RoundedRectangle(cornerRadius: compact ? 7 : 8.5, style: .continuous)
                    .stroke(Color.primary.opacity(0.1), lineWidth: 0.75)
            )
            .contentShape(RoundedRectangle(cornerRadius: compact ? 7 : 8.5, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
