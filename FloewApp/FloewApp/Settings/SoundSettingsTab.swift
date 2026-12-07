import FloewCore
import Foundation
import SwiftUI

/// Settings → Sound: hardware gain deck plus the per-app CoreAudio mixer, using
/// Floew's shared settings card language and the tactile `FloewVolumeSlider`.
struct SoundSettingsTab<Controller: SoundStudioManaging>: View {
    @ObservedObject var controller: Controller
    @ObservedObject var settingsVM: SettingsStoreViewModel

    private var lang: AppLanguage { settingsVM.language }
    private var config: SoundConfig { settingsVM.sound }

    private var outputDevices: [AudioDeviceInfo] {
        controller.outputDevices.filter(\.isOutput)
    }

    private var inputDevices: [AudioDeviceInfo] {
        controller.inputDevices.filter(\.isInput)
    }

    private var playingCount: Int {
        visibleApps.filter(\.isPlayingAudio).count
    }

    /// System/helper rows folded behind the "Show system" pill.
    private var hiddenBackgroundCount: Int {
        SoundMixerFilter.hiddenBackgroundCount(controller.appEntries)
    }

    private var visibleApps: [AppAudioEntry] {
        SoundMixerFilter.visibleApps(
            controller.appEntries,
            showBackgroundProcesses: config.showBackgroundProcesses,
            showIdleApps: config.showIdleApps
        )
    }

    private var perAppStatus: (title: String, tint: Color) {
        if !controller.supportsPerAppMixing {
            return (lang.t("Unsupported", id: "Tidak didukung"), .secondary)
        }
        if !controller.hasAudioCapturePermission {
            return (lang.t("Permission needed", id: "Izin diperlukan"), SoundUI.amber)
        }
        return (lang.t("Active", id: "Aktif"), SoundUI.emerald)
    }

    var body: some View {
        SettingsScrollPage {
            headerSection
            systemAudioSection
            appMixerSection
            mixerPreferencesSection
        }
        .onAppear {
            controller.isObservingLevels = true
            controller.refreshAll()
        }
        .onDisappear {
            controller.isObservingLevels = false
        }
    }

    private func update(_ mutate: (inout SoundConfig) -> Void) {
        var next = settingsVM.sound
        mutate(&next)
        settingsVM.setSound(next)
    }

    private func boolBinding(_ keyPath: WritableKeyPath<SoundConfig, Bool>) -> Binding<Bool> {
        Binding(
            get: { settingsVM.sound[keyPath: keyPath] },
            set: { newValue in
                update { $0[keyPath: keyPath] = newValue }
            }
        )
    }

    // MARK: - Header & Live Health Strip

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(lang.t("Sound Studio", id: "Sound Studio"))
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.primary)
                Text(
                    lang.t(
                        "Mix every app, system audio and your microphone from one place.",
                        id: "Atur suara tiap aplikasi, audio sistem, dan mikrofon dari satu tempat."
                    )
                )
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
            }
            .padding(.leading, 2)
            if let message = controller.lastError {
                SoundErrorBanner(message: message, language: lang) {
                    controller.clearError()
                }
            }
            SettingsCard(padding: 12) {
                HStack(spacing: 16) {
                    healthItem(
                        symbol: "hifispeaker.fill",
                        title: lang.t("Output device", id: "Perangkat keluaran"),
                        value: outputDeviceName,
                        tint: SoundUI.accent
                    )
                    healthItem(
                        symbol: "waveform",
                        title: lang.t("Per-app audio", id: "Audio per aplikasi"),
                        value: perAppStatus.title,
                        tint: perAppStatus.tint
                    )
                    Spacer(minLength: 8)
                    SettingsPillButton(
                        title: lang.t("Refresh", id: "Segarkan"),
                        systemImage: "arrow.clockwise"
                    ) {
                        controller.refreshAll()
                    }
                }
            }
        }
    }

    private var outputDeviceName: String {
        guard let uid = controller.selectedOutputDeviceUID,
              let device = controller.outputDevices.first(where: { $0.uid == uid }) else {
            return lang.t("Default", id: "Bawaan")
        }
        return device.name
    }

    private func healthItem(symbol: String, title: String, value: String, tint: Color) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 26, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(tint.opacity(0.12))
                )
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(value)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
    }

    // MARK: - System Audio

    private var systemAudioSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SettingsSectionHeading(lang.t("System Audio", id: "Audio Sistem"))
            SettingsCard {
                VStack(alignment: .leading, spacing: 14) {
                    outputBlock
                    SettingsDivider()
                    systemSoundsBlock
                    SettingsDivider()
                    microphoneBlock
                }
            }
        }
    }

    private var outputBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                muteIconButton(
                    isMuted: controller.isMasterMuted,
                    onSymbol: "speaker.slash.fill",
                    offSymbol: "speaker.wave.2.fill",
                    helpMuted: lang.t("Unmute output", id: "Aktifkan keluaran"),
                    helpUnmuted: lang.t("Mute output", id: "Bisukan keluaran")
                ) {
                    controller.toggleMasterMute()
                }
                Text(lang.t("Output", id: "Keluaran"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
                if controller.isMasterMuted {
                    mutedPill
                }
                Spacer(minLength: 8)
                percentageText(controller.masterVolume)
            }
            HStack(spacing: 10) {
                FloewDeviceMenu(
                    devices: outputDevices,
                    selectedUID: controller.selectedOutputDeviceUID,
                    language: lang,
                    maxLabelWidth: 128,
                    includesDefaultOption: false
                ) { uid in
                    if let uid {
                        controller.selectOutputDevice(uid: uid)
                    }
                }
                FloewVolumeSlider(
                    value: Binding(
                        get: { controller.masterVolume },
                        set: { controller.setMasterVolume($0) }
                    ),
                    range: 0...1,
                    accent: SoundUI.accent,
                    accessibilityTitle: lang.t("Output volume", id: "Volume keluaran")
                )
                .opacity(controller.isMasterMuted ? 0.45 : 1)
            }
        }
    }

    private var systemSoundsBlock: some View {
        HStack(spacing: 8) {
            Image(systemName: "bell.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(SoundUI.accent)
                .frame(width: 26, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(SoundUI.accent.opacity(0.10))
                )
            VStack(alignment: .leading, spacing: 1) {
                Text(lang.t("System sounds", id: "Suara sistem"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
                Text(lang.t("Alerts, notifications and UI sounds", id: "Peringatan, notifikasi, dan suara antarmuka"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            FloewDeviceMenu(
                devices: outputDevices,
                selectedUID: controller.selectedSystemSoundDeviceUID,
                language: lang,
                maxLabelWidth: 128,
                includesDefaultOption: false
            ) { uid in
                if let uid {
                    controller.selectSystemSoundDevice(uid: uid)
                }
            }
        }
    }

    private var microphoneBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                muteIconButton(
                    isMuted: controller.isInputMuted,
                    onSymbol: "mic.slash.fill",
                    offSymbol: "mic.fill",
                    helpMuted: lang.t("Unmute microphone", id: "Aktifkan mikrofon"),
                    helpUnmuted: lang.t("Mute microphone", id: "Bisukan mikrofon")
                ) {
                    controller.toggleInputMute()
                }
                Text(lang.t("Microphone", id: "Mikrofon"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
                if controller.isInputMuted {
                    mutedPill
                }
                Spacer(minLength: 8)
                percentageText(controller.inputVolume)
            }
            HStack(spacing: 10) {
                FloewDeviceMenu(
                    devices: inputDevices,
                    selectedUID: controller.selectedInputDeviceUID,
                    language: lang,
                    maxLabelWidth: 128,
                    includesDefaultOption: false
                ) { uid in
                    if let uid {
                        controller.selectInputDevice(uid: uid)
                    }
                }
                FloewVolumeSlider(
                    value: Binding(
                        get: { controller.inputVolume },
                        set: { controller.setInputVolume($0) }
                    ),
                    range: 0...1,
                    accent: SoundUI.accent,
                    accessibilityTitle: lang.t("Microphone volume", id: "Volume mikrofon")
                )
                .opacity(controller.isInputMuted ? 0.45 : 1)
            }
        }
    }

    // MARK: - App Mixer

    private var appMixerSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                SettingsSectionHeading(lang.t("App Mixer", id: "Mixer Aplikasi"))
                if playingCount > 0 {
                    Text(lang.t("\(playingCount) playing", id: "\(playingCount) berbunyi"))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(SoundUI.emerald)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(SoundUI.emerald.opacity(0.14)))
                }
                if hiddenBackgroundCount > 0 || config.showBackgroundProcesses {
                    SoundBackgroundProcessPill(
                        hiddenCount: hiddenBackgroundCount,
                        isShowing: config.showBackgroundProcesses,
                        language: lang
                    ) {
                        update { $0.showBackgroundProcesses.toggle() }
                    }
                }
                Spacer(minLength: 8)
                if let soloID = controller.soloedBundleID {
                    clearSoloButton(soloID: soloID)
                }
                if controller.supportsPerAppMixing, !visibleApps.isEmpty {
                    SettingsPillButton(
                        title: lang.t("Reset all", id: "Reset semua"),
                        systemImage: "arrow.counterclockwise"
                    ) {
                        controller.resetAllApps()
                    }
                }
            }
            SettingsCard {
                mixerCardBody
            }
        }
    }

    @ViewBuilder
    private var mixerCardBody: some View {
        if !controller.supportsPerAppMixing {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "info.circle.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.top, 1)
                VStack(alignment: .leading, spacing: 3) {
                    Text(lang.t("Per-app mixing is unavailable", id: "Mixer per aplikasi tidak tersedia"))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text(
                        lang.t(
                            "Requires macOS 14.2 or later. Output, system sounds and microphone control still work.",
                            id: "Butuh macOS 14.2 atau lebih baru. Keluaran, suara sistem, dan mikrofon tetap bisa diatur."
                        )
                    )
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
        } else if !controller.hasAudioCapturePermission {
            SoundPermissionCard(
                language: lang,
                onEnable: { controller.requestAudioCapturePermission() },
                onOpenSettings: { controller.openAudioCaptureSettings() }
            )
        } else if visibleApps.isEmpty {
            VStack(spacing: 5) {
                Image(systemName: "speaker.slash")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(.tertiary)
                Text(lang.t("No apps are making sound", id: "Tidak ada aplikasi yang berbunyi"))
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Color.primary.opacity(0.8))
                Text(lang.t("Play audio in any app and it appears here.", id: "Putar audio di aplikasi mana pun, nanti muncul di sini."))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 18)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.primary.opacity(0.03))
            )
        } else if visibleApps.count > 6 {
            ScrollView(.vertical, showsIndicators: true) {
                LazyVStack(spacing: 8) {
                    ForEach(visibleApps) { entry in
                        appRow(for: entry)
                    }
                }
                .padding(.vertical, 1)
            }
            .frame(height: 420)
            .scrollBounceBehavior(.basedOnSize)
        } else {
            VStack(spacing: 8) {
                ForEach(visibleApps) { entry in
                    appRow(for: entry)
                }
            }
        }
    }

    private func appRow(for entry: AppAudioEntry) -> some View {
        SoundAppMixerRow(
            entry: entry,
            language: lang,
            outputDevices: outputDevices,
            maxVolumeMultiplier: config.maxVolumeMultiplier,
            isDimmed: controller.soloedBundleID != nil && !entry.isSolo,
            onVolume: { controller.setAppVolume(bundleID: entry.bundleID, volume: $0) },
            onToggleMute: { controller.toggleAppMute(bundleID: entry.bundleID) },
            onToggleSolo: { controller.toggleAppSolo(bundleID: entry.bundleID) },
            onReset: { controller.resetApp(bundleID: entry.bundleID) },
            onSelectOutput: { controller.setAppOutputDevice(bundleID: entry.bundleID, deviceUID: $0) }
        )
    }

    private func clearSoloButton(soloID: String) -> some View {
        let soloName = controller.appEntries.first { $0.bundleID == soloID }?.appName
        return Button {
            controller.toggleAppSolo(bundleID: soloID)
        } label: {
            HStack(spacing: 3) {
                Image(systemName: "person.wave.2.fill")
                    .font(.system(size: 9, weight: .semibold))
                Text(lang.t("Clear Solo", id: "Hapus Solo"))
                    .font(.system(size: 10.5, weight: .semibold))
                if let soloName {
                    Text(soloName)
                        .font(.system(size: 10.5, weight: .regular))
                        .lineLimit(1)
                }
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
            }
            .foregroundStyle(SoundUI.amber)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Capsule().fill(SoundUI.amber.opacity(0.15)))
            .overlay(Capsule().stroke(SoundUI.amber.opacity(0.28), lineWidth: 0.75))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Mixer Preferences

    private var mixerPreferencesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SettingsSectionHeading(lang.t("Mixer Preferences", id: "Preferensi Mixer"))
            SettingsCard {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 7) {
                        Text(lang.t("Max boost limit", id: "Batas boost maksimum"))
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.primary)
                        Text(
                            lang.t(
                                "Applies to every app slider. Boost above 100% runs through the soft-knee limiter.",
                                id: "Berlaku untuk semua slider aplikasi. Boost di atas 100% melewati limiter soft-knee."
                            )
                        )
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        boostSelector
                            .padding(.top, 2)
                    }
                    SettingsDivider()
                    SettingsToggleRow(
                        title: lang.t("Show idle apps", id: "Tampilkan aplikasi diam"),
                        subtitle: lang.t(
                            "Keep silent apps in the mixer list.",
                            id: "Tetap tampilkan aplikasi yang sedang diam."
                        ),
                        isOn: boolBinding(\.showIdleApps)
                    )
                    SettingsToggleRow(
                        title: lang.t("Show system & helpers", id: "Tampilkan sistem & helper"),
                        subtitle: lang.t(
                            "Include daemons and helper processes in the mixer list.",
                            id: "Sertakan proses daemon dan helper di daftar mixer."
                        ),
                        isOn: boolBinding(\.showBackgroundProcesses)
                    )
                }
            }
        }
    }

    private var boostSelector: some View {
        HStack(spacing: 6) {
            ForEach([100, 150, 200], id: \.self) { cap in
                let isSelected = config.maxBoostPercent == cap
                Button {
                    update { $0.maxBoostPercent = cap }
                } label: {
                    Text("\(cap)%")
                        .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(isSelected ? .white : Color.primary.opacity(0.82))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(isSelected ? SoundUI.accent : Color.primary.opacity(0.07))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .stroke(
                                    isSelected ? Color.white.opacity(0.18) : Color.primary.opacity(0.09),
                                    lineWidth: 0.75
                                )
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
                .help(lang.t("Limit boost to \(cap)%", id: "Batasi boost ke \(cap)%"))
            }
        }
    }

    // MARK: - Shared Bits

    private func muteIconButton(
        isMuted: Bool,
        onSymbol: String,
        offSymbol: String,
        helpMuted: String,
        helpUnmuted: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: isMuted ? onSymbol : offSymbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isMuted ? SoundUI.coral : SoundUI.accent)
                .frame(width: 26, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill((isMuted ? SoundUI.coral : SoundUI.accent).opacity(0.10))
                )
                .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(isMuted ? helpMuted : helpUnmuted)
    }

    private var mutedPill: some View {
        Text(lang.t("Muted", id: "Bisu"))
            .font(.system(size: 9.5, weight: .semibold))
            .foregroundStyle(SoundUI.coral)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(SoundUI.coral.opacity(0.14)))
    }

    private func percentageText(_ value: Double) -> some View {
        Text("\(Int((value * 100).rounded()))%")
            .font(.system(size: 11, weight: .semibold).monospacedDigit())
            .foregroundStyle(.secondary)
            .contentTransition(.numericText())
    }
}
