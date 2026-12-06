import AppKit
import FloewCore
import Foundation
import SwiftUI
import UniformTypeIdentifiers

/// Dedicated Keep Awake Settings tab matching Floew's card-based macOS Settings language.
struct KeepAwakeSettingsTab<Controller: KeepAwakeManaging>: View {
    @ObservedObject var controller: Controller
    @Binding var config: KeepAwakeConfig
    let language: AppLanguage

    @State private var showAppsEditor = false

    private static var liveGreen: Color { Color(red: 0.20, green: 0.80, blue: 0.48) }
    private static var pausedAmber: Color { Color(red: 0.94, green: 0.64, blue: 0.20) }
    private static var errorCoral: Color { Color(red: 0.96, green: 0.36, blue: 0.36) }

    private static var lowBatteryChoices: [Int?] { [nil, 10, 15, 20, 30] }
    private static var pointerIntervalChoices: [(seconds: Int, label: String)] {
        [
            (60, "1m"),
            (180, "3m"),
            (300, "5m"),
            (600, "10m"),
        ]
    }

    private var accent: Color {
        config.activeIconColor.swiftUIColor
    }

    private var hasAnyTriggerAppRunning: Bool {
        config.triggerAppBundleIDs.contains { controller.environment.runningAppBundleIDs.contains($0) }
    }

    var body: some View {
        SettingsScrollPage {
            headerSection

            sessionAndSensorDeck

            automationSection

            behaviorSection

            menuBarSection
        }
    }

    // MARK: - Header

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Keep Awake")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(.primary)
            Text(
                language.t(
                    "Keep your Mac awake on demand, on a timer, or automatically.",
                    id: "Jaga Mac tetap menyala sesuai kebutuhan, timer, atau otomatis."
                )
            )
            .font(.system(size: 12.5))
            .foregroundStyle(.secondary)
        }
        .padding(.leading, 2)
    }

    // MARK: - Card 1: Live Session & Sensor Deck

    private var sessionAndSensorDeck: some View {
        SettingsCard {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .center, spacing: 20) {
                    VStack(spacing: 10) {
                        KeepAwakeDialView(
                            controller: controller,
                            iconStyle: config.activeIconStyle,
                            iconColor: config.activeIconColor,
                            language: language,
                            diameter: 96
                        )

                        if controller.isActive {
                            HStack(spacing: 5) {
                                if controller.remainingSeconds != nil {
                                    SettingsQuickActionChip(title: "+15m", tint: accent, isDestructive: false) {
                                        controller.extend(byMinutes: 15)
                                    }
                                    SettingsQuickActionChip(title: "+1h", tint: accent, isDestructive: false) {
                                        controller.extend(byMinutes: 60)
                                    }
                                }
                                SettingsQuickActionChip(
                                    title: language.t("Stop", id: "Hentikan"),
                                    tint: Self.errorCoral,
                                    isDestructive: true
                                ) {
                                    controller.stop()
                                }
                            }
                        }
                    }
                    .frame(minWidth: 112)

                    VStack(alignment: .leading, spacing: 10) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(sessionHeadline)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(.primary)

                            sessionReasonRow
                        }

                        // Live hardware telemetry pills
                        HStack(spacing: 8) {
                            SensorStatusPill(
                                symbol: powerSensorSymbol,
                                label: powerSensorLabel,
                                isLive: controller.environment.isOnACPower,
                                dotColor: controller.environment.isOnACPower ? Self.liveGreen : .secondary
                            )

                            SensorStatusPill(
                                symbol: "display",
                                label: controller.environment.hasExternalDisplay
                                    ? language.t("External connected", id: "Eksternal tersambung")
                                    : language.t("Built-in only", id: "Layar bawaan"),
                                isLive: controller.environment.hasExternalDisplay,
                                dotColor: controller.environment.hasExternalDisplay ? Self.liveGreen : .secondary
                            )

                            SensorStatusPill(
                                symbol: controller.environment.isScreenLocked ? "lock.fill" : "lock.open.fill",
                                label: controller.environment.isScreenLocked
                                    ? language.t("Locked", id: "Terkunci")
                                    : language.t("Unlocked", id: "Terbuka"),
                                isLive: controller.environment.isScreenLocked,
                                dotColor: controller.environment.isScreenLocked ? Self.pausedAmber : Self.liveGreen
                            )
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                if let errorMessage = controller.lastError {
                    settingsErrorBanner(message: errorMessage)
                }

                SettingsDivider()

                // Default duration row
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(language.t("Default duration", id: "Durasi default"))
                            .font(.system(size: 13, weight: .medium))
                        Text(
                            language.t(
                                "Used when toggling Keep Awake from the dial or menu bar.",
                                id: "Dipakai saat mengaktifkan Keep Awake dari dial atau menu bar."
                            )
                        )
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 8)

                    HStack(spacing: 4) {
                        ForEach(KeepAwakeDuration.defaultDurationChoices, id: \.self) { choice in
                            let selected = config.defaultDuration == choice
                            SegmentedOptionChip(
                                label: choice.shortLabel,
                                isSelected: selected,
                                accent: accent,
                                onAccentForeground: config.activeIconColor.onAccentForeground
                            ) {
                                withAnimation(.easeOut(duration: 0.14)) {
                                    config.defaultDuration = choice
                                }
                            }
                            .help(choice.displayLabel(in: language))
                        }
                    }
                    .padding(3)
                    .background(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(Color.primary.opacity(0.07))
                    )
                }

                SettingsDivider()

                // Low-battery auto-stop row
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(language.t("Low-battery auto-stop", id: "Henti otomatis baterai lemah"))
                            .font(.system(size: 13, weight: .medium))
                        Text(
                            language.t(
                                "Automatically stop Keep Awake on battery below this charge level.",
                                id: "Hentikan Keep Awake otomatis saat daya baterai di bawah batas ini."
                            )
                        )
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 8)

                    HStack(spacing: 4) {
                        ForEach(Self.lowBatteryChoices, id: \.self) { pct in
                            let selected = config.lowBatteryCutoffPercent == pct
                            let label = pct.map { "\($0)%" } ?? language.t("Off", id: "Mati")
                            SegmentedOptionChip(
                                label: label,
                                isSelected: selected,
                                accent: accent,
                                onAccentForeground: config.activeIconColor.onAccentForeground
                            ) {
                                withAnimation(.easeOut(duration: 0.14)) {
                                    config.lowBatteryCutoffPercent = pct
                                }
                            }
                        }
                    }
                    .padding(3)
                    .background(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(Color.primary.opacity(0.07))
                    )
                }
            }
        }
    }

    private var sessionHeadline: String {
        if controller.isPausedForLock {
            return language.t("Paused while Mac is locked", id: "Dijeda saat Mac terkunci")
        }
        if controller.isActive {
            if let duration = controller.activeDuration {
                return language.t(
                    "Staying awake · \(duration.displayLabel(in: language))",
                    id: "Tetap menyala · \(duration.displayLabel(in: language))"
                )
            }
            return language.t("Staying awake", id: "Tetap menyala")
        }
        return language.t("Keep Awake is off", id: "Keep Awake sedang mati")
    }

    @ViewBuilder
    private var sessionReasonRow: some View {
        if controller.isPausedForLock {
            HStack(spacing: 5) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 10, weight: .semibold))
                Text(language.t("Resumes automatically on unlock", id: "Otomatis lanjut saat kunci dibuka"))
                    .font(.system(size: 11.5, weight: .medium))
            }
            .foregroundStyle(Self.pausedAmber)
        } else if controller.isActive, let reason = controller.activationReason {
            HStack(spacing: 5) {
                Image(systemName: reason.symbolName)
                    .font(.system(size: 10, weight: .semibold))
                Text(
                    language.t(
                        "Triggered by \(reason.badgeText(in: language))",
                        id: "Dipicu oleh \(reason.badgeText(in: language))"
                    )
                )
                .font(.system(size: 11.5, weight: .semibold))
            }
            .foregroundStyle(accent)
            .padding(.horizontal, 9)
            .padding(.vertical, 3)
            .background(
                Capsule()
                    .fill(accent.opacity(0.14))
            )
        } else {
            Text(
                language.t(
                    "Tap the dial to start a \(config.defaultDuration.displayLabel(in: language)) session.",
                    id: "Ketuk dial untuk memulai sesi \(config.defaultDuration.displayLabel(in: language))."
                )
            )
            .font(.system(size: 11.5))
            .foregroundStyle(.secondary)
        }
    }

    private var powerSensorSymbol: String {
        if controller.environment.isOnACPower {
            return "bolt.fill"
        }
        guard let pct = controller.environment.batteryPercent else {
            return "battery.50percent"
        }
        switch pct {
        case 88...100: return "battery.100percent"
        case 63..<88:  return "battery.75percent"
        case 38..<63:  return "battery.50percent"
        case 13..<38:  return "battery.25percent"
        default:       return "battery.0percent"
        }
    }

    private var powerSensorLabel: String {
        if controller.environment.isOnACPower {
            if let pct = controller.environment.batteryPercent {
                return language.t("AC Power · \(pct)%", id: "Daya AC · \(pct)%")
            }
            return language.t("AC Power", id: "Daya AC")
        }
        if let pct = controller.environment.batteryPercent {
            return language.t("Battery \(pct)%", id: "Baterai \(pct)%")
        }
        return language.t("Battery", id: "Baterai")
    }

    private func settingsErrorBanner(message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Self.errorCoral)
            Text(message)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 6)
            Button {
                controller.clearError()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(language.t("Dismiss", id: "Tutup"))
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Self.errorCoral.opacity(0.12))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(Self.errorCoral.opacity(0.28), lineWidth: 0.75)
        )
    }

    // MARK: - Card 2: Smart Automation (Bento Grid + Trigger Apps)

    private var automationSection: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 3)
        let appCount = config.triggerAppBundleIDs.count
        let appCountBadge = language.t(
            appCount == 1 ? "1 app" : "\(appCount) apps",
            id: "\(appCount) aplikasi"
        )

        return VStack(alignment: .leading, spacing: 10) {
            SettingsSectionHeading(language.t("Automation", id: "Otomatisasi"))

            SettingsCard {
                VStack(alignment: .leading, spacing: 14) {
                    Text(
                        language.t(
                            "Automatically keep awake while any selected condition is active.",
                            id: "Aktif otomatis selama salah satu kondisi berikut terpenuhi."
                        )
                    )
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)

                    LazyVGrid(columns: columns, spacing: 10) {
                        BentoTriggerTile(
                            symbol: "display",
                            title: language.t("External display", id: "Layar eksternal"),
                            statusText: controller.environment.hasExternalDisplay
                                ? language.t("Connected", id: "Tersambung")
                                : language.t("Not connected", id: "Tidak tersambung"),
                            badgeText: nil,
                            isEnabled: config.triggerOnExternalDisplay,
                            isHardwareLive: controller.environment.hasExternalDisplay,
                            accent: accent
                        ) {
                            withAnimation(.easeOut(duration: 0.16)) {
                                config.triggerOnExternalDisplay.toggle()
                            }
                        }

                        BentoTriggerTile(
                            symbol: "powerplug.fill",
                            title: language.t("AC power", id: "Tersambung charger"),
                            statusText: controller.environment.isOnACPower
                                ? language.t("Plugged in", id: "Terpasang")
                                : language.t("On battery", id: "Baterai"),
                            badgeText: nil,
                            isEnabled: config.triggerOnACPower,
                            isHardwareLive: controller.environment.isOnACPower,
                            accent: accent
                        ) {
                            withAnimation(.easeOut(duration: 0.16)) {
                                config.triggerOnACPower.toggle()
                            }
                        }

                        BentoTriggerTile(
                            symbol: "app.badge.checkmark.fill",
                            title: language.t("Running apps", id: "Aplikasi aktif"),
                            statusText: hasAnyTriggerAppRunning
                                ? language.t("Match active", id: "Sedang berjalan")
                                : (showAppsEditor
                                    ? language.t("Hide list", id: "Tutup daftar")
                                    : language.t("Configure list", id: "Atur daftar")),
                            badgeText: appCountBadge,
                            isEnabled: !config.triggerAppBundleIDs.isEmpty || showAppsEditor,
                            isHardwareLive: hasAnyTriggerAppRunning,
                            accent: accent
                        ) {
                            withAnimation(.easeOut(duration: 0.18)) {
                                showAppsEditor.toggle()
                            }
                        }
                    }

                    if showAppsEditor || !config.triggerAppBundleIDs.isEmpty {
                        triggerAppsEditor
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }

                    SettingsDivider()

                    SettingsToggleRow(
                        title: language.t("Pause while Mac is locked", id: "Jeda saat Mac terkunci"),
                        subtitle: language.t(
                            "Temporarily pause Keep Awake when the lock screen appears and resume when unlocked.",
                            id: "Jeda Keep Awake sementara saat layar terkunci dan lanjutkan lagi saat dibuka."
                        ),
                        isOn: $config.pauseWhenLocked
                    )
                }
            }
        }
    }

    private var triggerAppsEditor: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(language.t("Trigger apps", id: "Aplikasi pemicu"))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text(
                        language.t(
                            "Keep awake automatically whenever any app below is open.",
                            id: "Aktif otomatis setiap kali salah satu aplikasi berikut sedang terbuka."
                        )
                    )
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                }

                Spacer(minLength: 8)

                SettingsPillButton(
                    title: language.t("Add App…", id: "Tambah Aplikasi…"),
                    systemImage: "plus"
                ) {
                    presentAppOpenPanel()
                }
            }

            if config.triggerAppBundleIDs.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "app.dashed")
                        .font(.system(size: 13))
                        .foregroundStyle(.tertiary)
                    Text(
                        language.t(
                            "No apps selected yet. Add apps like Xcode, Final Cut Pro, or OBS.",
                            id: "Belum ada aplikasi dipilih. Tambahkan aplikasi seperti Xcode, Final Cut Pro, atau OBS."
                        )
                    )
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                }
                .padding(.vertical, 6)
            } else {
                VStack(spacing: 6) {
                    ForEach(config.triggerAppBundleIDs, id: \.self) { bundleID in
                        TriggerAppRow(
                            bundleID: bundleID,
                            isRunning: controller.environment.runningAppBundleIDs.contains(bundleID),
                            language: language
                        ) {
                            withAnimation(.easeOut(duration: 0.14)) {
                                config.triggerAppBundleIDs.removeAll { $0 == bundleID }
                            }
                        }
                    }
                }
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
    }

    private func presentAppOpenPanel() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        guard panel.runModal() == .OK else { return }

        var updated = config.triggerAppBundleIDs
        for url in panel.urls {
            guard url.pathExtension.lowercased() == "app",
                  let bundle = Bundle(url: url),
                  let bundleID = bundle.bundleIdentifier else {
                continue
            }
            if !updated.contains(bundleID) {
                updated.append(bundleID)
            }
        }
        if updated != config.triggerAppBundleIDs {
            config.triggerAppBundleIDs = updated
        }
    }

    // MARK: - Card 3: Behavior & Pointer

    private var closedLidBinding: Binding<Bool> {
        Binding(
            get: { controller.isClosedLidActive },
            set: { controller.setClosedLidEnabled($0) }
        )
    }

    private var behaviorSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SettingsSectionHeading(language.t("Behavior", id: "Perilaku"))

            SettingsCard {
                VStack(alignment: .leading, spacing: 14) {
                    SettingsToggleRow(
                        title: language.t("Start when Floew opens", id: "Aktifkan saat Floew dibuka"),
                        subtitle: language.t(
                            "Begin a session using your default duration automatically on launch.",
                            id: "Langsung mulai sesi sesuai durasi default setiap kali Floew dibuka."
                        ),
                        isOn: $config.activateOnLaunch
                    )

                    SettingsDivider()

                    SettingsToggleRow(
                        title: language.t("Allow display to sleep", id: "Izinkan layar mati"),
                        subtitle: language.t(
                            "Let the screen dim and turn off while background tasks keep running.",
                            id: "Biarkan layar meredup dan mati sementara tugas latar belakang tetap berjalan."
                        ),
                        isOn: $config.allowDisplaySleep
                    )

                    SettingsDivider()

                    SettingsToggleRow(
                        title: language.t("Keep awake with lid closed", id: "Tetap menyala saat laptop ditutup"),
                        subtitle: language.t(
                            "Requires administrator approval. Restores normal sleep when turned off or when Floew quits.",
                            id: "Memerlukan persetujuan admin. Mode tidur normal kembali saat dimatikan atau Floew keluar."
                        ),
                        isOn: closedLidBinding
                    )

                    SettingsDivider()

                    VStack(alignment: .leading, spacing: 10) {
                        SettingsToggleRow(
                            title: language.t("Move pointer slightly", id: "Gerakkan kursor sedikit"),
                            subtitle: language.t(
                                "Nudges the cursor by a tiny offset on a schedule to keep idle-sensitive apps active.",
                                id: "Geser kursor sedikit secara berkala agar aplikasi yang sensitif idle tetap aktif."
                            ),
                            isOn: $config.movePointerSlightly
                        )

                        if config.movePointerSlightly {
                            HStack(alignment: .center, spacing: 10) {
                                Text(language.t("Nudge interval", id: "Interval gerak"))
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(.secondary)

                                Spacer()

                                HStack(spacing: 4) {
                                    ForEach(Self.pointerIntervalChoices, id: \.seconds) { choice in
                                        let selected = config.pointerMoveIntervalSeconds == choice.seconds
                                        SegmentedOptionChip(
                                            label: choice.label,
                                            isSelected: selected,
                                            accent: accent,
                                            onAccentForeground: config.activeIconColor.onAccentForeground
                                        ) {
                                            withAnimation(.easeOut(duration: 0.14)) {
                                                config.pointerMoveIntervalSeconds = choice.seconds
                                            }
                                        }
                                    }
                                }
                                .padding(3)
                                .background(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(Color.primary.opacity(0.07))
                                )
                            }
                            .padding(.top, 2)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                    }
                }
            }
        }
    }

    // MARK: - Card 4: Menu Bar Appearance

    private var menuBarSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SettingsSectionHeading(language.t("Menu bar", id: "Menu bar"))

            SettingsCard {
                VStack(alignment: .leading, spacing: 14) {
                    liveMenuBarPreview

                    SettingsDivider()

                    SettingsToggleRow(
                        title: language.t(
                            "Right-click menu bar icon to toggle",
                            id: "Klik kanan ikon menu bar untuk aktif/mati"
                        ),
                        subtitle: language.t(
                            "Quickly start or stop Keep Awake without opening the popover.",
                            id: "Aktifkan atau hentikan Keep Awake dengan cepat tanpa membuka popover."
                        ),
                        isOn: $config.rightClickMenuBarToToggle
                    )

                    SettingsDivider()

                    SettingsToggleRow(
                        title: language.t(
                            "Show remaining time next to icon",
                            id: "Tampilkan sisa waktu di sebelah ikon"
                        ),
                        subtitle: language.t(
                            "Displays a compact countdown beside Floew's menu bar icon while a session is active.",
                            id: "Tampilkan hitung mundur ringkas di sebelah ikon menu bar Floew saat aktif."
                        ),
                        isOn: $config.showRemainingTimeInMenuBar
                    )

                    SettingsDivider()

                    // Active icon 5-tile selector
                    VStack(alignment: .leading, spacing: 9) {
                        Text(language.t("Active icon", id: "Ikon saat aktif"))
                            .font(.system(size: 13, weight: .medium))

                        HStack(spacing: 8) {
                            ForEach(KeepAwakeIconStyle.allCases) { style in
                                IconStyleTile(
                                    style: style,
                                    label: style.displayName(in: language),
                                    isSelected: config.activeIconStyle == style,
                                    accent: accent
                                ) {
                                    withAnimation(.easeOut(duration: 0.14)) {
                                        config.activeIconStyle = style
                                    }
                                }
                            }
                        }
                    }

                    SettingsDivider()

                    // Active icon color 5-swatch selector
                    VStack(alignment: .leading, spacing: 9) {
                        Text(language.t("Active icon color", id: "Warna ikon aktif"))
                            .font(.system(size: 13, weight: .medium))

                        HStack(spacing: 8) {
                            ForEach(KeepAwakeIconColor.allCases) { swatch in
                                IconColorSwatchTile(
                                    colorChoice: swatch,
                                    label: swatch.displayName(in: language),
                                    isSelected: config.activeIconColor == swatch
                                ) {
                                    withAnimation(.easeOut(duration: 0.14)) {
                                        config.activeIconColor = swatch
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private var liveMenuBarPreview: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(language.t("Live menu bar preview", id: "Pratinjau menu bar"))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(language.t("Active state", id: "Saat aktif"))
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.tertiary)
            }

            HStack(spacing: 12) {
                HStack(spacing: 5) {
                    Circle().fill(Color.white.opacity(0.22)).frame(width: 6, height: 6)
                    Circle().fill(Color.white.opacity(0.14)).frame(width: 6, height: 6)
                    Circle().fill(Color.white.opacity(0.10)).frame(width: 6, height: 6)
                }

                Spacer()

                // Highlighted Floew Keep Awake status item
                HStack(spacing: 5) {
                    KeepAwakeGlyph(style: config.activeIconStyle, size: 13, weight: .semibold)
                        .foregroundStyle(accent)

                    if config.showRemainingTimeInMenuBar {
                        Text("1h 45m")
                            .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.94))
                            .transition(.opacity.combined(with: .scale(scale: 0.92)))
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(accent.opacity(0.18))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(accent.opacity(0.35), lineWidth: 0.75)
                )
                .animation(.easeOut(duration: 0.16), value: config.showRemainingTimeInMenuBar)

                Image(systemName: "wifi")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.72))

                Image(systemName: "battery.100percent")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.72))

                Text("09:41")
                    .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.78))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(
                Capsule()
                    .fill(Color(red: 0.11, green: 0.12, blue: 0.145))
            )
            .overlay(
                Capsule()
                    .stroke(Color.white.opacity(0.12), lineWidth: 0.75)
            )
            .shadow(color: Color.black.opacity(0.16), radius: 6, x: 0, y: 2)
        }
    }
}

// MARK: - Settings Subcomponents

private struct SensorStatusPill: View {
    let symbol: String
    let label: String
    let isLive: Bool
    let dotColor: Color

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(dotColor)
                .frame(width: 6, height: 6)
            Image(systemName: symbol)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(isLive ? Color.primary.opacity(0.88) : Color.secondary)
            Text(label)
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(.primary.opacity(0.88))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5.5)
        .background(
            Capsule()
                .fill(Color.primary.opacity(0.065))
        )
        .overlay(
            Capsule()
                .stroke(Color.primary.opacity(0.09), lineWidth: 0.75)
        )
    }
}

private struct SettingsQuickActionChip: View {
    let title: String
    let tint: Color
    let isDestructive: Bool
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(isDestructive ? tint : .primary.opacity(0.9))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    Capsule()
                        .fill(
                            isDestructive
                                ? tint.opacity(isHovering ? 0.22 : 0.12)
                                : Color.primary.opacity(isHovering ? 0.15 : 0.085)
                        )
                )
                .overlay(
                    Capsule()
                        .stroke(
                            isDestructive ? tint.opacity(0.30) : Color.primary.opacity(0.10),
                            lineWidth: 0.75
                        )
                )
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
    }
}

private struct SegmentedOptionChip: View {
    let label: String
    let isSelected: Bool
    let accent: Color
    let onAccentForeground: Color
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(isSelected ? onAccentForeground : .primary.opacity(0.82))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                        .fill(isSelected ? accent : (isHovering ? Color.primary.opacity(0.08) : Color.clear))
                )
                .contentShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
    }
}

private struct BentoTriggerTile: View {
    let symbol: String
    let title: String
    let statusText: String
    let badgeText: String?
    let isEnabled: Bool
    let isHardwareLive: Bool
    let accent: Color
    let action: () -> Void

    @State private var isHovering = false

    private static let liveGreen = Color(red: 0.20, green: 0.80, blue: 0.48)

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(isEnabled ? accent.opacity(0.18) : Color.primary.opacity(0.075))
                            .frame(width: 30, height: 30)
                        Image(systemName: symbol)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(isEnabled ? accent : .secondary)
                    }

                    Spacer()

                    if let badgeText {
                        Text(badgeText)
                            .font(.system(size: 10, weight: .semibold).monospacedDigit())
                            .foregroundStyle(isEnabled ? accent : .secondary)
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 2.5)
                            .background(
                                Capsule()
                                    .fill(isEnabled ? accent.opacity(0.15) : Color.primary.opacity(0.08))
                            )
                    }

                    Circle()
                        .fill(isHardwareLive ? Self.liveGreen : Color.primary.opacity(0.16))
                        .frame(width: 7.5, height: 7.5)
                        .shadow(
                            color: isHardwareLive ? Self.liveGreen.opacity(0.55) : .clear,
                            radius: 3
                        )
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(statusText)
                        .font(.system(size: 11))
                        .foregroundStyle(isHardwareLive ? Self.liveGreen : .secondary)
                        .lineLimit(1)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(tileBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .stroke(tileBorder, lineWidth: isEnabled ? 1.2 : 0.75)
            )
            .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
    }

    private var tileBackground: Color {
        if isEnabled {
            return accent.opacity(isHovering ? 0.14 : 0.095)
        }
        return Color.primary.opacity(isHovering ? 0.085 : 0.045)
    }

    private var tileBorder: Color {
        if isEnabled {
            return accent.opacity(isHovering ? 0.65 : 0.48)
        }
        return Color.primary.opacity(isHovering ? 0.16 : 0.09)
    }
}

private struct TriggerAppRow: View {
    let bundleID: String
    let isRunning: Bool
    let language: AppLanguage
    let onRemove: () -> Void

    @State private var isHoveringRemove = false

    private static let liveGreen = Color(red: 0.20, green: 0.80, blue: 0.48)

    var body: some View {
        HStack(spacing: 9) {
            if let icon = KeepAwakeAppLookup.icon(for: bundleID) {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 20, height: 20)
                    .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))
            } else {
                Image(systemName: "app.dashed")
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
                    .frame(width: 20, height: 20)
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(KeepAwakeAppLookup.displayName(for: bundleID))
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(bundleID)
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }

            Spacer(minLength: 6)

            if isRunning {
                HStack(spacing: 4) {
                    Circle()
                        .fill(Self.liveGreen)
                        .frame(width: 5.5, height: 5.5)
                    Text(language.t("Running", id: "Berjalan"))
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Self.liveGreen)
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .background(
                    Capsule()
                        .fill(Self.liveGreen.opacity(0.14))
                )
            }

            Button(action: onRemove) {
                Image(systemName: "xmark")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(isHoveringRemove ? .primary : .secondary)
                    .frame(width: 22, height: 22)
                    .background(
                        Circle()
                            .fill(isHoveringRemove ? Color.primary.opacity(0.12) : Color.clear)
                    )
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .onHover { isHoveringRemove = $0 }
            .help(language.t("Remove app", id: "Hapus aplikasi"))
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.05))
        )
    }
}

private struct IconStyleTile: View {
    let style: KeepAwakeIconStyle
    let label: String
    let isSelected: Bool
    let accent: Color
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                KeepAwakeGlyph(style: style, size: 17, weight: .semibold)
                    .foregroundStyle(isSelected ? accent : .primary.opacity(0.75))
                    .frame(height: 20)

                Text(label)
                    .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .padding(.horizontal, 6)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(
                        isSelected
                            ? accent.opacity(0.14)
                            : Color.primary.opacity(isHovering ? 0.10 : 0.055)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(
                        isSelected ? accent.opacity(0.65) : Color.primary.opacity(isHovering ? 0.16 : 0.09),
                        lineWidth: isSelected ? 1.25 : 0.75
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
    }
}

private struct IconColorSwatchTile: View {
    let colorChoice: KeepAwakeIconColor
    let label: String
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovering = false

    private var swatchColor: Color {
        colorChoice.swiftUIColor
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack {
                    if isSelected {
                        Circle()
                            .stroke(swatchColor.opacity(0.55), lineWidth: 2)
                            .frame(width: 28, height: 28)
                    }

                    Circle()
                        .fill(swatchColor)
                        .frame(width: 20, height: 20)
                        .shadow(color: swatchColor.opacity(0.35), radius: 3, x: 0, y: 1)

                    if isSelected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(colorChoice.onAccentForeground)
                    }
                }
                .frame(height: 28)

                Text(label)
                    .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .padding(.horizontal, 6)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(
                        isSelected
                            ? swatchColor.opacity(0.12)
                            : Color.primary.opacity(isHovering ? 0.10 : 0.055)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(
                        isSelected ? swatchColor.opacity(0.6) : Color.primary.opacity(isHovering ? 0.16 : 0.09),
                        lineWidth: isSelected ? 1.2 : 0.75
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
    }
}
