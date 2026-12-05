import SwiftUI
import FloewCore

struct InteractionTab: View {
    @EnvironmentObject var settingsVM: SettingsStoreViewModel
    @State private var previewToggle: Bool = false

    var body: some View {
        SettingsScrollPage {
            // MARK: Animation
            VStack(alignment: .leading, spacing: 10) {
                SettingsSectionHeading("Animation")

                SettingsCard {
                    VStack(alignment: .leading, spacing: 14) {
                        SettingsToggleRow(
                            title: "Smooth window animations",
                            subtitle: "Glide windows smoothly into their target slots when applying layouts.",
                            isOn: enabledBinding
                        )

                        SettingsDivider()

                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("Duration")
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
                                Text("Easing curve")
                                    .font(.system(size: 13, weight: .medium))
                                Text("Controls acceleration and settle feel.")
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
                SettingsSectionHeading("Drag-to-Swap & Seam Resize")

                SettingsCard {
                    VStack(alignment: .leading, spacing: 14) {
                        SettingsToggleRow(
                            title: "Enable drag-to-swap",
                            subtitle: "Drag a tiled window onto another slot to swap positions, or pull a shared edge to resize neighbors. Hold ⌥ while dragging to temporarily bypass.",
                            isOn: dragSwapEnabledBinding
                        )

                        SettingsDivider()

                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("Drag distance threshold")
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
                SettingsSectionHeading("Dock Space")

                SettingsCard {
                    SettingsToggleRow(
                        title: "Reserve Dock space on every display",
                        subtitle: "Off by default so displays without the Dock use full height. Turn on to keep a Dock-sized strip free on every display so the Dock never covers windows when it moves screens.",
                        isOn: dockReserveBinding
                    )
                }
            }
        }
    }

    private var previewSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Motion preview")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                SettingsPillButton(title: "Run preview", systemImage: "play.fill") {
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
