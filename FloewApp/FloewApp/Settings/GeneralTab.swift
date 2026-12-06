import AppKit
import FloewCore
import SwiftUI

/// Settings → General tab: startup & system status, live appearance + glass controls,
/// global permission-free quick shortcuts, and updates/feedback.
struct GeneralTab: View {
    private static let issuesURL = URL(string: "https://github.com/AmmarArief/Floew/issues/new")!
    private static let liveGreen = Color(red: 0.20, green: 0.80, blue: 0.48)
    private static let warningAmber = Color(red: 0.96, green: 0.62, blue: 0.16)
    private static let errorCoral = Color(red: 0.96, green: 0.36, blue: 0.36)

    @EnvironmentObject var coordinator: Coordinator
    @EnvironmentObject var layoutVM: LayoutStoreViewModel
    @EnvironmentObject var workspaceVM: WorkspaceStoreViewModel
    @EnvironmentObject var settingsVM: SettingsStoreViewModel
    @EnvironmentObject var keepAwakeController: KeepAwakeController
    @EnvironmentObject var launchAtLogin: LaunchAtLoginController
    @EnvironmentObject var updateChecker: UpdateChecker

    let openUpdateModal: () -> Void
    let onSelectKeepAwakeTab: () -> Void

    private enum RecordingSlot: Equatable {
        case keepAwake
        case popover
    }

    @State private var recordingSlot: RecordingSlot?
    @State private var shortcutConflictMessage: String?

    private var lang: AppLanguage { settingsVM.language }

    private var generalBinding: Binding<GeneralConfig> {
        Binding(
            get: { settingsVM.general },
            set: { settingsVM.setGeneral($0) }
        )
    }

    private var appVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0.0"
    }

    var body: some View {
        SettingsScrollPage {
            headerSection

            startupAndLanguageCard

            appearanceAndGlassSection

            globalShortcutsSection

            updatesAndFeedbackSection
        }
        .onAppear {
            launchAtLogin.refresh()
        }
    }

    // MARK: - Header & Live Health Strip

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(lang.t("General", id: "Umum"))
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.primary)
                Text(lang.t(
                    "Startup behavior, theme & translucency, global quick shortcuts, and updates.",
                    id: "Perilaku startup, tema & kaca transparan, pintasan cepat global, dan pembaruan."
                ))
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
            }

            HStack(spacing: 8) {
                if coordinator.permissionGranted {
                    statusChip(
                        symbol: "checkmark.shield.fill",
                        text: lang.t("Accessibility active", id: "Aksesibilitas aktif"),
                        tint: Self.liveGreen
                    )
                } else {
                    Button {
                        coordinator.openOnboarding()
                    } label: {
                        statusChip(
                            symbol: "exclamationmark.shield.fill",
                            text: lang.t("Grant Accessibility ›", id: "Izinkan Aksesibilitas ›"),
                            tint: Self.warningAmber
                        )
                    }
                    .buttonStyle(.plain)
                }

                if launchAtLogin.requiresApproval {
                    Button {
                        launchAtLogin.openLoginItemsSettings()
                    } label: {
                        statusChip(
                            symbol: "person.badge.clock.fill",
                            text: lang.t("Approve login item ›", id: "Setujui login item ›"),
                            tint: Self.warningAmber
                        )
                    }
                    .buttonStyle(.plain)
                } else {
                    statusChip(
                        symbol: "power",
                        text: launchAtLogin.isEnabled
                            ? lang.t("Starts at login", id: "Aktif saat login")
                            : lang.t("Manual launch", id: "Buka manual"),
                        tint: launchAtLogin.isEnabled ? Self.liveGreen : .secondary
                    )
                }

                Button {
                    onSelectKeepAwakeTab()
                } label: {
                    let awakeText: String = {
                        guard keepAwakeController.isActive else {
                            return lang.t("Keep Awake off", id: "Keep Awake mati")
                        }
                        if let badge = keepAwakeController.menuBarBadgeText {
                            return lang.t("Awake · \(badge)", id: "Aktif · \(badge)")
                        }
                        return lang.t("Keep Awake on", id: "Keep Awake aktif")
                    }()
                    statusChip(
                        symbol: "sun.max.fill",
                        text: awakeText,
                        tint: keepAwakeController.isActive
                            ? settingsVM.keepAwake.activeIconColor.swiftUIColor
                            : .secondary
                    )
                }
                .buttonStyle(.plain)

                Spacer()
            }
        }
    }

    private func statusChip(symbol: String, text: String, tint: Color) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(tint)
            Text(text)
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(.primary.opacity(0.86))
                .lineLimit(1)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4.5)
        .background(
            Capsule()
                .fill(tint == .secondary ? Color.primary.opacity(0.06) : tint.opacity(0.13))
        )
        .overlay(
            Capsule()
                .stroke(
                    tint == .secondary ? Color.primary.opacity(0.08) : tint.opacity(0.28),
                    lineWidth: 0.75
                )
        )
    }

    // MARK: - Card 1: Startup & Language

    private var launchAtLoginBinding: Binding<Bool> {
        Binding(
            get: { launchAtLogin.isEnabled },
            set: { launchAtLogin.setEnabled($0, language: lang) }
        )
    }

    private var startupAndLanguageCard: some View {
        SettingsCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center, spacing: 12) {
                    iconBadge("laptopcomputer", tint: SettingsTheme.accentBlue)

                    VStack(alignment: .leading, spacing: 2.5) {
                        Text(lang.t("Launch at login", id: "Buka saat login"))
                            .font(.system(size: 13, weight: .semibold))
                        Text(lang.t(
                            "Starts Floew automatically in the menu bar whenever you turn on your Mac.",
                            id: "Membuka Floew otomatis di menu bar setiap kali Mac dinyalakan."
                        ))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: 10)

                    Toggle("", isOn: launchAtLoginBinding)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .tint(SettingsTheme.accentBlue)
                }

                if launchAtLogin.requiresApproval {
                    HStack(spacing: 10) {
                        Image(systemName: "info.circle.fill")
                            .foregroundStyle(Self.warningAmber)
                        Text(lang.t(
                            "macOS requires one-time approval in Login Items to allow Floew to start automatically.",
                            id: "macOS memerlukan persetujuan sekali di Login Items agar Floew bisa mulai otomatis."
                        ))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        Spacer()
                        SettingsPillButton(
                            title: lang.t("Open Login Items", id: "Buka Login Items")
                        ) {
                            launchAtLogin.openLoginItemsSettings()
                        }
                    }
                    .padding(10)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Self.warningAmber.opacity(0.10))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(Self.warningAmber.opacity(0.28), lineWidth: 0.75)
                    )
                }

                if let error = launchAtLogin.lastError {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(Self.errorCoral)
                        Text(error)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.primary.opacity(0.9))
                        Spacer()
                        Button {
                            launchAtLogin.clearError()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(10)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Self.errorCoral.opacity(0.11))
                    )
                }

                SettingsDivider()

                HStack(alignment: .center, spacing: 12) {
                    iconBadge("globe", tint: Color(red: 0.30, green: 0.62, blue: 1.0))

                    VStack(alignment: .leading, spacing: 2.5) {
                        Text(lang.t("Language", id: "Bahasa"))
                            .font(.system(size: 13, weight: .semibold))
                        Text(lang.t(
                            "Switches every Floew window and menu bar panel live.",
                            id: "Mengubah bahasa di seluruh jendela dan panel menu bar Floew secara langsung."
                        ))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 10)

                    LanguageSegmentedControl(selection: lang, style: .full) { selected in
                        settingsVM.setLanguage(selected)
                    }
                }
            }
        }
    }

    // MARK: - Card 2: Appearance & Glass

    private var appearanceAndGlassSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SettingsSectionHeading(lang.t("Appearance & Glass", id: "Tampilan & Kaca"))

            SettingsCard {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 10) {
                        let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: 3)
                        LazyVGrid(columns: columns, spacing: 12) {
                            ForEach(AppAppearance.allCases) { mode in
                                AppearancePreviewTile(
                                    mode: mode,
                                    label: mode.displayName(in: lang),
                                    isSelected: settingsVM.general.appearance == mode
                                ) {
                                    withAnimation(.easeOut(duration: 0.18)) {
                                        var updated = settingsVM.general
                                        updated.appearance = mode
                                        settingsVM.setGeneral(updated)
                                    }
                                }
                            }
                        }

                        Text(lang.t(
                            "Applies only to Floew's own windows and menu bar panel — your Mac's system theme stays untouched.",
                            id: "Hanya berlaku untuk jendela dan panel menu bar Floew — tema sistem Mac kamu tetap tidak berubah."
                        ))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    }

                    SettingsDivider()

                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 10) {
                            iconBadge("sparkles", tint: Color(red: 0.44, green: 0.65, blue: 1.0))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(lang.t("Translucent Glass", id: "Efek Kaca Transparan"))
                                    .font(.system(size: 13, weight: .semibold))
                                Text(lang.t(
                                    "Frosted translucent surfaces that blend softly with your desktop wallpaper.",
                                    id: "Permukaan kaca buram transparan yang menyatu lembut dengan wallpaper desktop."
                                ))
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                            }
                        }

                        SettingsToggleRow(
                            title: lang.t("Settings & dialog windows", id: "Jendela Pengaturan & dialog"),
                            subtitle: lang.t(
                                "Uses a translucent frosted backdrop on Settings, Welcome, and What's New windows.",
                                id: "Menggunakan latar kaca transparan pada jendela Pengaturan, Sambutan, dan Yang Baru."
                            ),
                            isOn: generalBinding.translucentWindows
                        )

                        SettingsToggleRow(
                            title: lang.t("Menu bar popover panel", id: "Panel popover menu bar"),
                            subtitle: lang.t(
                                "Keep Floew's floating menu bar panel see-through instead of solid.",
                                id: "Biarkan panel menu bar Floew tetap transparan alih-alih solid."
                            ),
                            isOn: generalBinding.translucentPopover
                        )
                    }
                }
            }
        }
    }

    // MARK: - Card 3: Global Quick Shortcuts

    private var globalShortcutsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                SettingsSectionHeading(lang.t("Global Quick Shortcuts", id: "Pintasan Cepat Global"))
                Text(lang.t("Works in any app · No extra permissions", id: "Aktif di semua aplikasi · Tanpa izin tambahan"))
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Self.liveGreen)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2.5)
                    .background(Capsule().fill(Self.liveGreen.opacity(0.13)))
                Spacer()
            }

            SettingsCard {
                VStack(alignment: .leading, spacing: 14) {
                    if let conflict = shortcutConflictMessage {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(Self.warningAmber)
                            Text(conflict)
                                .font(.system(size: 11.5, weight: .medium))
                            Spacer()
                            Button {
                                shortcutConflictMessage = nil
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(9)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Self.warningAmber.opacity(0.12))
                        )
                    }

                    quickShortcutBlock(
                        slot: .keepAwake,
                        symbol: "sun.max.fill",
                        tint: settingsVM.keepAwake.activeIconColor.swiftUIColor,
                        title: lang.t("Toggle Keep Awake", id: "Aktif/matikan Keep Awake"),
                        subtitle: lang.t(
                            "Start or stop Keep Awake immediately from anywhere on your Mac.",
                            id: "Nyalakan atau matikan Keep Awake langsung dari aplikasi mana pun."
                        ),
                        isEnabled: generalBinding.keepAwakeShortcutEnabled,
                        chord: settingsVM.general.keepAwakeShortcut,
                        defaultChord: GeneralConfig.defaultKeepAwakeShortcut
                    )

                    SettingsDivider()

                    quickShortcutBlock(
                        slot: .popover,
                        symbol: "menubar.rectangle",
                        tint: SettingsTheme.accentBlue,
                        title: lang.t("Open Floew menu", id: "Buka menu Floew"),
                        subtitle: lang.t(
                            "Toggle Floew's menu bar panel right from your keyboard.",
                            id: "Buka atau tutup panel menu bar Floew langsung dari keyboard."
                        ),
                        isEnabled: generalBinding.popoverShortcutEnabled,
                        chord: settingsVM.general.popoverShortcut,
                        defaultChord: GeneralConfig.defaultPopoverShortcut
                    )
                }
            }
        }
    }

    private func quickShortcutBlock(
        slot: RecordingSlot,
        symbol: String,
        tint: Color,
        title: String,
        subtitle: String,
        isEnabled: Binding<Bool>,
        chord: HotkeyBinding,
        defaultChord: HotkeyBinding
    ) -> some View {
        let isRecording = recordingSlot == slot

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                iconBadge(symbol, tint: tint)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 13, weight: .semibold))
                    Text(subtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 10)

                Toggle("", isOn: isEnabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .tint(SettingsTheme.accentBlue)
            }

            HStack(spacing: 8) {
                Text(lang.t("Shortcut", id: "Pintasan"))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 40)

                Spacer()

                if isRecording {
                    HotkeyCaptureView { captured in
                        assignQuickShortcut(captured, to: slot)
                        recordingSlot = nil
                    }
                    .frame(width: 144, height: 26)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(SettingsTheme.accentBlue, lineWidth: 1.5)
                    )

                    Button(lang.t("Cancel", id: "Batal")) {
                        recordingSlot = nil
                    }
                    .controlSize(.small)
                } else {
                    Button {
                        shortcutConflictMessage = nil
                        recordingSlot = slot
                    } label: {
                        Text(chord.displayString)
                            .font(.system(size: 12, weight: .semibold).monospaced())
                            .foregroundStyle(isEnabled.wrappedValue ? .primary : .secondary)
                            .padding(.horizontal, 12)
                            .frame(minWidth: 78, minHeight: 26)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(Color.primary.opacity(0.08))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .stroke(Color.primary.opacity(0.11), lineWidth: 0.75)
                            )
                    }
                    .buttonStyle(.plain)
                    .help(lang.t("Click to record a new shortcut", id: "Klik untuk merekam pintasan baru"))

                    Button(lang.t("Reset", id: "Reset")) {
                        shortcutConflictMessage = nil
                        assignQuickShortcut(defaultChord, to: slot)
                    }
                    .controlSize(.small)
                    .disabled(chord == defaultChord)
                }
            }
            .opacity(isEnabled.wrappedValue ? 1.0 : 0.55)
        }
    }

    private func assignQuickShortcut(_ binding: HotkeyBinding, to slot: RecordingSlot) {
        if let layoutConflict = layoutVM.layouts.first(where: { $0.hotkey == binding }) {
            shortcutConflictMessage = lang.t(
                "\(binding.displayString) is already used by layout \"\(layoutConflict.name)\".",
                id: "\(binding.displayString) sudah dipakai oleh layout \"\(layoutConflict.name)\"."
            )
            return
        }
        if let presetConflict = workspaceVM.workspaces.first(where: { $0.hotkey == binding }) {
            shortcutConflictMessage = lang.t(
                "\(binding.displayString) is already used by Fast Launch preset \"\(presetConflict.name)\".",
                id: "\(binding.displayString) sudah dipakai oleh preset Fast Launch \"\(presetConflict.name)\"."
            )
            return
        }
        var updated = settingsVM.general
        switch slot {
        case .keepAwake:
            if updated.popoverShortcutEnabled && binding.conflicts(with: updated.popoverShortcut) {
                shortcutConflictMessage = lang.t(
                    "\(binding.displayString) is already assigned to Open Floew menu.",
                    id: "\(binding.displayString) sudah dipakai untuk Buka menu Floew."
                )
                return
            }
            updated.keepAwakeShortcut = binding
            updated.keepAwakeShortcutEnabled = true
        case .popover:
            if updated.keepAwakeShortcutEnabled && binding.conflicts(with: updated.keepAwakeShortcut) {
                shortcutConflictMessage = lang.t(
                    "\(binding.displayString) is already assigned to Toggle Keep Awake.",
                    id: "\(binding.displayString) sudah dipakai untuk Aktif/matikan Keep Awake."
                )
                return
            }
            updated.popoverShortcut = binding
            updated.popoverShortcutEnabled = true
        }
        shortcutConflictMessage = nil
        settingsVM.setGeneral(updated)
    }

    // MARK: - Card 4: Updates & Feedback

    private var updatesAndFeedbackSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SettingsSectionHeading(lang.t("Updates & Feedback", id: "Pembaruan & Masukan"))

            SettingsCard {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .center, spacing: 12) {
                        iconBadge("arrow.down.circle.fill", tint: SettingsTheme.accentBlue)

                        VStack(alignment: .leading, spacing: 2.5) {
                            Text(lang.t("Software updates", id: "Pembaruan aplikasi"))
                                .font(.system(size: 13, weight: .semibold))
                            Text(updateStatusText)
                                .font(.system(size: 11.5))
                                .foregroundStyle(updateChecker.availableVersion != nil ? Color(red: 0.96, green: 0.27, blue: 0.23) : .secondary)
                        }

                        Spacer(minLength: 10)

                        if updateChecker.availableVersion != nil {
                            SettingsPillButton(
                                title: lang.t("View update", id: "Lihat pembaruan"),
                                systemImage: "sparkles"
                            ) {
                                openUpdateModal()
                            }
                        } else {
                            SettingsPillButton(
                                title: updateChecker.isChecking
                                    ? lang.t("Checking…", id: "Memeriksa…")
                                    : lang.t("Check now", id: "Periksa sekarang"),
                                systemImage: "arrow.clockwise",
                                isDisabled: updateChecker.isChecking
                            ) {
                                updateChecker.forceCheck()
                            }
                        }
                    }

                    SettingsDivider()

                    HStack(alignment: .center, spacing: 12) {
                        iconBadge("bubble.left.and.text.bubble.right.fill", tint: Color(red: 0.36, green: 0.66, blue: 1.0))

                        VStack(alignment: .leading, spacing: 2.5) {
                            Text(lang.t("Feedback & bug reports", id: "Masukan & laporan bug"))
                                .font(.system(size: 13, weight: .semibold))
                            Text(lang.t(
                                "Share an idea or report an issue directly on Floew's GitHub repository.",
                                id: "Kirim ide fitur atau laporkan kendala langsung ke repositori GitHub Floew."
                            ))
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                        }

                        Spacer(minLength: 10)

                        SettingsPillButton(
                            title: lang.t("Send feedback", id: "Kirim masukan"),
                            systemImage: "arrow.up.right"
                        ) {
                            NSWorkspace.shared.open(Self.issuesURL)
                        }
                    }
                }
            }
        }
    }

    private var updateStatusText: String {
        if updateChecker.isChecking {
            return lang.t("Checking GitHub releases…", id: "Memeriksa rilis di GitHub…")
        }
        if let v = updateChecker.availableVersion {
            return lang.t("Floew v\(v) is available to install.", id: "Floew v\(v) siap dipasang.")
        }
        return lang.t("Floew v\(appVersion) is up to date.", id: "Floew v\(appVersion) sudah paling baru.")
    }

    // MARK: - Helpers

    private func iconBadge(_ symbol: String, tint: Color) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(tint.opacity(0.15))
                .frame(width: 28, height: 28)
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(tint)
        }
    }
}

// MARK: - Floew-Signature Miniature Appearance Previews

private struct AppearancePreviewTile: View {
    let mode: AppAppearance
    let label: String
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovering = false

    private static let accentBlue = SettingsTheme.accentBlue

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                ZStack(alignment: .topTrailing) {
                    previewCanvas
                        .frame(height: 86)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(
                                    isSelected
                                        ? Self.accentBlue
                                        : (isHovering ? Color.primary.opacity(0.24) : Color.primary.opacity(0.11)),
                                    lineWidth: isSelected ? 2 : 0.85
                                )
                        )
                        .shadow(
                            color: isSelected ? Self.accentBlue.opacity(0.22) : Color.clear,
                            radius: 8,
                            y: 2
                        )

                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white, Self.accentBlue)
                            .padding(6)
                    }
                }

                Text(label)
                    .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? Self.accentBlue : .secondary)
            }
            .contentShape(Rectangle())
            .scaleEffect(isHovering && !isSelected ? 1.015 : 1.0)
            .animation(.easeOut(duration: 0.14), value: isHovering)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
    }

    @ViewBuilder
    private var previewCanvas: some View {
        switch mode {
        case .light:
            floewMiniDesktop(isDark: false)
        case .dark:
            floewMiniDesktop(isDark: true)
        case .system:
            GeometryReader { geo in
                ZStack {
                    floewMiniDesktop(isDark: false)
                        .frame(width: geo.size.width, height: geo.size.height)
                    floewMiniDesktop(isDark: true)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .mask(
                            DiagonalRightHalf()
                                .frame(width: geo.size.width, height: geo.size.height)
                        )
                    Path { p in
                        p.move(to: CGPoint(x: geo.size.width * 0.60, y: 0))
                        p.addLine(to: CGPoint(x: geo.size.width * 0.40, y: geo.size.height))
                    }
                    .stroke(Color.white.opacity(0.28), lineWidth: 1)
                }
            }
        }
    }

    /// Miniature Floew desktop: top menu bar strip, two tiled app panes, and a
    /// floating menu-bar popover — visually distinct from generic Finder mockups.
    private func floewMiniDesktop(isDark: Bool) -> some View {
        let wallTop = isDark
            ? Color(red: 0.10, green: 0.12, blue: 0.20)
            : Color(red: 0.78, green: 0.87, blue: 0.99)
        let wallBottom = isDark
            ? Color(red: 0.06, green: 0.07, blue: 0.12)
            : Color(red: 0.90, green: 0.93, blue: 0.99)
        let barBg = isDark ? Color.black.opacity(0.55) : Color.white.opacity(0.78)
        let tileBg = isDark ? Color(red: 0.16, green: 0.18, blue: 0.24) : Color.white.opacity(0.92)
        let popBg = isDark ? Color(red: 0.13, green: 0.15, blue: 0.21) : Color.white
        let ink = isDark ? Color.white : Color(red: 0.12, green: 0.14, blue: 0.19)

        return ZStack(alignment: .top) {
            LinearGradient(colors: [wallTop, wallBottom], startPoint: .topLeading, endPoint: .bottomTrailing)

            VStack(spacing: 0) {
                // Miniature macOS menu bar with Floew dot
                HStack(spacing: 4) {
                    Circle().fill(ink.opacity(0.35)).frame(width: 4, height: 4)
                    RoundedRectangle(cornerRadius: 1).fill(ink.opacity(0.22)).frame(width: 14, height: 2.5)
                    Spacer()
                    Circle().fill(Self.accentBlue).frame(width: 4.5, height: 4.5)
                    RoundedRectangle(cornerRadius: 1).fill(ink.opacity(0.28)).frame(width: 8, height: 2.5)
                }
                .padding(.horizontal, 7)
                .frame(height: 12)
                .background(barBg)

                // Tiled layout preview + floating Floew popover
                ZStack(alignment: .topTrailing) {
                    HStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(tileBg)
                            .overlay(
                                VStack(alignment: .leading, spacing: 3) {
                                    RoundedRectangle(cornerRadius: 1.5).fill(ink.opacity(0.18)).frame(width: 24, height: 3)
                                    RoundedRectangle(cornerRadius: 1.5).fill(ink.opacity(0.10)).frame(width: 34, height: 2.5)
                                    Spacer()
                                }
                                .padding(5),
                                alignment: .topLeading
                            )

                        VStack(spacing: 4) {
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(tileBg)
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(tileBg)
                        }
                        .frame(width: 42)
                    }
                    .padding(7)

                    // Anchored miniature Floew popover
                    VStack(spacing: 3.5) {
                        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                            .fill(Self.accentBlue)
                            .frame(height: 8)
                        HStack(spacing: 3) {
                            RoundedRectangle(cornerRadius: 2).fill(ink.opacity(0.14)).frame(height: 7)
                            RoundedRectangle(cornerRadius: 2).fill(ink.opacity(0.14)).frame(height: 7)
                        }
                        RoundedRectangle(cornerRadius: 2).fill(ink.opacity(0.10)).frame(height: 6)
                    }
                    .padding(5)
                    .frame(width: 48)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(popBg)
                            .shadow(color: Color.black.opacity(isDark ? 0.45 : 0.14), radius: 5, y: 2)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(ink.opacity(0.12), lineWidth: 0.6)
                    )
                    .padding(.top, 3)
                    .padding(.trailing, 8)
                }
            }
        }
    }
}

private struct DiagonalRightHalf: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.width * 0.60, y: 0))
        p.addLine(to: CGPoint(x: rect.width, y: 0))
        p.addLine(to: CGPoint(x: rect.width, y: rect.height))
        p.addLine(to: CGPoint(x: rect.width * 0.40, y: rect.height))
        p.closeSubpath()
        return p
    }
}
