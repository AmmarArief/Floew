import SwiftUI
import FloewCore

struct InteractionTab: View {
    @EnvironmentObject var settingsVM: SettingsStoreViewModel
    @State private var previewToggle: Bool = false

    private var lang: AppLanguage { settingsVM.language }

    var body: some View {
        SettingsScrollPage {
            // MARK: Language
            VStack(alignment: .leading, spacing: 10) {
                SettingsSectionHeading(lang.t("Language", id: "Bahasa"))

                SettingsCard {
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(lang.t("App display language", id: "Bahasa tampilan aplikasi"))
                                .font(.system(size: 13, weight: .medium))
                            Text(lang.t(
                                "Default is English. Changes apply right away across the menu bar and Settings.",
                                id: "Default adalah Inggris. Perubahan langsung berlaku di menu bar dan Pengaturan."
                            ))
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 10)
                        LanguageSegmentedControl(selection: lang, style: .full) { selected in
                            settingsVM.setLanguage(selected)
                        }
                    }
                }
            }

            // MARK: Animation
            VStack(alignment: .leading, spacing: 10) {
                SettingsSectionHeading(lang.t("Animation", id: "Animasi"))

                SettingsCard {
                    VStack(alignment: .leading, spacing: 14) {
                        SettingsToggleRow(
                            title: lang.t("Smooth window animations", id: "Animasi jendela halus"),
                            subtitle: lang.t(
                                "Glide windows smoothly into their target slots when applying layouts.",
                                id: "Gerakkan jendela secara halus ke slot tujuan saat menerapkan layout."
                            ),
                            isOn: enabledBinding
                        )

                        SettingsDivider()

                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(lang.t("Duration", id: "Durasi"))
                                    .font(.system(size: 13, weight: .medium))
                                Spacer()
                                Text("\(settingsVM.animation.durationMs) ms")
                                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(Color.primary.opacity(0.08)))
                            }

                            Slider(value: durationBinding, in: 100...500, step: 25)
                                .tint(SettingsTheme.accentBlue)

                            HStack(spacing: 6) {
                                ForEach([150, 250, 350, 450], id: \.self) { ms in
                                    let selected = settingsVM.animation.durationMs == ms
                                    Button {
                                        let c = settingsVM.animation
                                        try? settingsVM.store.setAnimation(
                                            AnimationConfig(enabled: c.enabled, durationMs: ms, easing: c.easing)
                                        )
                                    } label: {
                                        Text("\(ms) ms")
                                            .font(.system(size: 11, weight: .semibold).monospacedDigit())
                                            .foregroundStyle(selected ? .white : .primary.opacity(0.82))
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 4.5)
                                            .background(
                                                Capsule()
                                                    .fill(selected ? SettingsTheme.accentBlue : Color.primary.opacity(0.08))
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                                Spacer()
                            }
                        }
                        .disabled(!settingsVM.animation.enabled)
                        .opacity(settingsVM.animation.enabled ? 1.0 : 0.45)

                        SettingsDivider()

                        HStack(alignment: .center, spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(lang.t("Easing curve", id: "Kurva gerak"))
                                    .font(.system(size: 13, weight: .medium))
                                Text(lang.t(
                                    "Controls acceleration and settle feel.",
                                    id: "Mengatur rasa percepatan dan berhentinya animasi."
                                ))
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            HStack(spacing: 4) {
                                ForEach(EasingCurve.allCases, id: \.self) { curve in
                                    let selected = settingsVM.animation.easing == curve
                                    Button {
                                        let c = settingsVM.animation
                                        try? settingsVM.store.setAnimation(
                                            AnimationConfig(enabled: c.enabled, durationMs: c.durationMs, easing: curve)
                                        )
                                    } label: {
                                        Text(label(for: curve))
                                            .font(.system(size: 11.5, weight: .semibold))
                                            .foregroundStyle(selected ? .white : .primary.opacity(0.82))
                                            .padding(.horizontal, 11)
                                            .padding(.vertical, 5.5)
                                            .background(
                                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                                    .fill(selected ? SettingsTheme.accentBlue : Color.clear)
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(3)
                            .background(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(Color.primary.opacity(0.07))
                            )
                        }
                        .disabled(!settingsVM.animation.enabled)
                        .opacity(settingsVM.animation.enabled ? 1.0 : 0.45)

                        SettingsDivider()

                        previewSection
                    }
                }
            }

            // MARK: Drag-to-Swap
            VStack(alignment: .leading, spacing: 10) {
                SettingsSectionHeading(lang.t("Drag-to-Swap & Seam Resize", id: "Geser untuk Tukar & Ubah Ukuran"))

                SettingsCard {
                    VStack(alignment: .leading, spacing: 14) {
                        SettingsToggleRow(
                            title: lang.t("Enable drag-to-swap", id: "Aktifkan geser untuk tukar posisi"),
                            subtitle: lang.t(
                                "Drag a tiled window onto another slot to swap positions, or pull a shared edge to resize neighbors. Hold ⌥ while dragging to temporarily bypass.",
                                id: "Tarik satu jendela ke slot lain untuk menukar posisi, atau tarik garis batas di tengah untuk mengubah ukuran. Tahan ⌥ saat menggeser untuk menonaktifkan sementara."
                            ),
                            isOn: dragSwapEnabledBinding
                        )

                        SettingsDivider()

                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(lang.t("Drag distance threshold", id: "Ambang jarak geser"))
                                    .font(.system(size: 13, weight: .medium))
                                Spacer()
                                Text("\(Int(settingsVM.dragSwap.distanceThresholdPt)) pt")
                                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(Color.primary.opacity(0.08)))
                            }
                            Slider(value: dragSwapThresholdBinding, in: 10...100, step: 5)
                                .tint(SettingsTheme.accentBlue)
                        }
                        .disabled(!settingsVM.dragSwap.enabled)
                        .opacity(settingsVM.dragSwap.enabled ? 1.0 : 0.45)
                    }
                }
            }

            // MARK: Dock Space
            VStack(alignment: .leading, spacing: 10) {
                SettingsSectionHeading(lang.t("Dock Space", id: "Ruang Dock"))

                SettingsCard {
                    SettingsToggleRow(
                        title: lang.t("Reserve Dock space on every display", id: "Sisakan ruang Dock di semua layar"),
                        subtitle: lang.t(
                            "Off by default so displays without the Dock use full height. Turn on to keep a Dock-sized strip free on every display so the Dock never covers windows when it moves screens.",
                            id: "Mati secara default agar layar tanpa Dock memakai tinggi penuh. Aktifkan untuk menyisakan jarak di bawah semua layar supaya Dock tidak menutupi jendela."
                        ),
                        isOn: dockReserveBinding
                    )
                }
            }
        }
    }

    private var previewSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(lang.t("Motion preview", id: "Pratinjau gerak"))
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                SettingsPillButton(title: lang.t("Run preview", id: "Coba animasi"), systemImage: "play.fill") {
                    previewToggle.toggle()
                }
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.primary.opacity(0.06))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(Color.primary.opacity(0.08), lineWidth: 0.75)
                        )

                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(SettingsTheme.accentBlue)
                        .frame(width: 72, height: 34)
                        .overlay(
                            HStack(spacing: 3) {
                                Circle().fill(.white.opacity(0.55)).frame(width: 4, height: 4)
                                Circle().fill(.white.opacity(0.35)).frame(width: 4, height: 4)
                                Spacer()
                            }
                            .padding(.top, 5)
                            .padding(.leading, 6),
                            alignment: .topLeading
                        )
                        .offset(x: previewToggle ? max(geo.size.width - 82, 10) : 10)
                        .animation(settingsVM.animation.enabled ? swiftUIAnimation : nil, value: previewToggle)
                }
            }
            .frame(height: 54)
        }
    }

    private var swiftUIAnimation: Animation {
        let dur = Double(settingsVM.animation.durationMs) / 1000.0
        switch settingsVM.animation.easing {
        case .linear:  return .linear(duration: dur)
        case .easeOut: return .easeOut(duration: dur)
        case .spring:  return .spring(duration: dur, bounce: 0.3)
        }
    }

    private var enabledBinding: Binding<Bool> {
        Binding(
            get: { settingsVM.animation.enabled },
            set: { v in
                let c = settingsVM.animation
                try? settingsVM.store.setAnimation(AnimationConfig(enabled: v, durationMs: c.durationMs, easing: c.easing))
            }
        )
    }

    private var durationBinding: Binding<Double> {
        Binding(
            get: { Double(settingsVM.animation.durationMs) },
            set: { v in
                let c = settingsVM.animation
                try? settingsVM.store.setAnimation(AnimationConfig(enabled: c.enabled, durationMs: Int(v), easing: c.easing))
            }
        )
    }

    private var dragSwapEnabledBinding: Binding<Bool> {
        Binding(
            get: { settingsVM.dragSwap.enabled },
            set: { v in
                let c = settingsVM.dragSwap
                try? settingsVM.store.setDragSwap(DragSwapConfig(enabled: v, distanceThresholdPt: c.distanceThresholdPt))
            }
        )
    }

    private var dragSwapThresholdBinding: Binding<Double> {
        Binding(
            get: { Double(settingsVM.dragSwap.distanceThresholdPt) },
            set: { v in
                let c = settingsVM.dragSwap
                try? settingsVM.store.setDragSwap(DragSwapConfig(enabled: c.enabled, distanceThresholdPt: CGFloat(v)))
            }
        )
    }

    private var dockReserveBinding: Binding<Bool> {
        Binding(
            get: { settingsVM.dockReserveAllDisplays },
            set: { try? settingsVM.store.setDockReserveAllDisplays($0) }
        )
    }

    private func label(for curve: EasingCurve) -> String {
        switch curve {
        case .linear:  return "Linear"
        case .easeOut: return "Ease Out"
        case .spring:  return "Spring"
        }
    }
}
