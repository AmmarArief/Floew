import AppKit
import FloewCore
import Foundation
import SwiftUI

/// Shared visual language for Floew's Sound Studio surfaces (popover + Settings).
enum SoundUI {
    static let accent = Color(red: 0.145, green: 0.455, blue: 0.955)
    static let emerald = Color(red: 0.20, green: 0.80, blue: 0.48)
    static let amber = Color(red: 0.96, green: 0.62, blue: 0.16)
    static let coral = Color(red: 0.96, green: 0.36, blue: 0.36)
    static let listMaxHeight: CGFloat = 252

    /// Cobalt → emerald for normal levels, amber → coral once an app is boosted.
    static func meterColor(fraction: Double, isBoosted: Bool) -> Color {
        let t = min(max(fraction, 0), 1)
        let start: (Double, Double, Double) = isBoosted ? (0.96, 0.62, 0.16) : (0.145, 0.455, 0.955)
        let end: (Double, Double, Double) = isBoosted ? (0.96, 0.36, 0.36) : (0.20, 0.80, 0.48)
        return Color(
            red: start.0 + (end.0 - start.0) * t,
            green: start.1 + (end.1 - start.1) * t,
            blue: start.2 + (end.2 - start.2) * t
        )
    }
}

// MARK: - Tactile Slider

/// Custom-drawn Floew volume slider: glowing fill, unity detent, hover/drag thumb
/// scale, tap-anywhere track and boost-aware amber → coral glow above 100%.
struct FloewVolumeSlider: View {
    @Binding var value: Double
    var range: ClosedRange<Double> = 0...1
    var accent: Color = SoundUI.accent
    var accessibilityTitle: String = "Volume"

    @State private var isHovering = false
    @State private var isDragging = false
    @State private var dragValue: Double?

    private let thumbDiameter: CGFloat = 12

    private var displayedValue: Double { dragValue ?? value }

    private var ratio: CGFloat {
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return 0 }
        let raw = (displayedValue - range.lowerBound) / span
        return CGFloat(min(max(raw, 0), 1))
    }

    private var isBoosted: Bool {
        range.upperBound > 1.005 && displayedValue > 1.005
    }

    private var fillColors: [Color] {
        isBoosted ? [SoundUI.amber, SoundUI.coral] : [accent, accent.opacity(0.82)]
    }

    private var thumbScale: CGFloat {
        if isDragging { return 1.16 }
        return isHovering ? 1.07 : 1.0
    }

    var body: some View {
        GeometryReader { geometry in
            let travel = max(geometry.size.width - thumbDiameter, 1)
            let centerX = thumbDiameter / 2 + travel * ratio
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.11))
                    .frame(width: travel, height: 5)
                    .offset(x: thumbDiameter / 2)
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: fillColors,
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: max(travel * ratio, 0.001), height: 5)
                    .offset(x: thumbDiameter / 2)
                    .shadow(
                        color: (isBoosted ? SoundUI.amber : accent).opacity(isDragging ? 0.65 : 0.42),
                        radius: isBoosted ? 5 : 3.5
                    )
                if range.upperBound > 1.005 {
                    unityTick(travel: travel)
                }
                Circle()
                    .fill(Color.white)
                    .overlay(
                        Circle()
                            .stroke(Color.black.opacity(0.10), lineWidth: 0.5)
                    )
                    .frame(width: thumbDiameter, height: thumbDiameter)
                    .shadow(color: Color.black.opacity(0.22), radius: 2, y: 1)
                    .scaleEffect(thumbScale)
                    .offset(x: centerX - thumbDiameter / 2)
            }
            .frame(height: geometry.size.height, alignment: .center)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        if !isDragging { isDragging = true }
                        let raw = (drag.location.x - thumbDiameter / 2) / travel
                        let clamped = min(max(raw, 0), 1)
                        let span = range.upperBound - range.lowerBound
                        let next = range.lowerBound + Double(clamped) * span
                        let snapped = (next * 100).rounded() / 100
                        dragValue = snapped
                        if abs(snapped - value) > 0.0001 {
                            value = snapped
                        }
                    }
                    .onEnded { _ in
                        dragValue = nil
                        isDragging = false
                    }
            )
        }
        .frame(height: 18)
        .animation(.easeOut(duration: 0.12), value: thumbScale)
        .onHover { hovering in
            isHovering = hovering
        }
        .onDisappear {
            dragValue = nil
            isDragging = false
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(accessibilityTitle))
        .accessibilityValue(Text("\(Int((displayedValue * 100).rounded()))%"))
        .accessibilityAdjustableAction { direction in
            let step = (range.upperBound - range.lowerBound) / 100 * 5
            switch direction {
            case .increment:
                value = min(value + step, range.upperBound)
            case .decrement:
                value = max(value - step, range.lowerBound)
            @unknown default:
                break
            }
        }
    }

    @ViewBuilder
    private func unityTick(travel: CGFloat) -> some View {
        let span = range.upperBound - range.lowerBound
        let unityRatio = span > 0 ? CGFloat((1.0 - range.lowerBound) / span) : 1
        Capsule()
            .fill(Color.white.opacity(0.55))
            .frame(width: 1.5, height: 9)
            .offset(x: thumbDiameter / 2 + travel * unityRatio - 0.75)
    }
}

// MARK: - Live VU Meter

/// Lime segment VU bar driven by `AppAudioEntry.audioLevel`.
struct FloewVUMeter: View {
    let level: Float
    var isBoosted: Bool = false

    private let segmentCount = 12

    var body: some View {
        HStack(spacing: 1.6) {
            ForEach(0..<segmentCount, id: \.self) { index in
                let fraction = Double(index + 1) / Double(segmentCount)
                let isLit = level >= Float(fraction - 0.0001)
                Capsule()
                    .fill(
                        isLit
                            ? SoundUI.meterColor(fraction: fraction, isBoosted: isBoosted)
                            : Color.primary.opacity(0.10)
                    )
                    .frame(width: 2.6, height: 6.5)
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Compact Device Menu

/// Capsule-styled audio device picker shared by the popover and Settings.
///
/// A bare SwiftUI `Menu` loses its capsule chrome (fill, stroke, indicator)
/// inside AppKit-hosted cards, which made devices look like plain text. The
/// capsule is a real button and the choices open as a native `NSMenu`
/// anchored to it.
struct FloewDeviceMenu: View {
    let devices: [AudioDeviceInfo]
    let selectedUID: String?
    let language: AppLanguage
    var maxLabelWidth: CGFloat = 92
    var includesDefaultOption: Bool = true
    let onSelect: (String?) -> Void

    @State private var isHovering = false
    @State private var anchorStore = DeviceMenuAnchorStore()

    private var selectedDevice: AudioDeviceInfo? {
        guard let selectedUID else { return nil }
        return devices.first { $0.uid == selectedUID }
    }

    private var selectedName: String {
        selectedDevice?.name ?? language.t("Default", id: "Bawaan")
    }

    /// `true` when no alternative choice exists, so the menu explains itself.
    private var hasSingleDevice: Bool {
        !includesDefaultOption && devices.count <= 1
    }

    var body: some View {
        Button(action: showMenu) {
            HStack(spacing: 4.5) {
                Image(systemName: selectedDevice?.isBluetooth == true ? "dot.radiowaves.left.and.right" : "hifispeaker.fill")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(
                        selectedDevice?.isBluetooth == true
                            ? SoundUI.accent
                            : Color.primary.opacity(0.55)
                    )
                Text(selectedName)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Color.primary.opacity(0.88))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(width: maxLabelWidth, alignment: .leading)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 7.5, weight: .bold))
                    .foregroundStyle(isHovering ? SoundUI.accent : Color.primary.opacity(0.55))
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 3.5)
            .background(
                Capsule()
                    .fill(isHovering ? SoundUI.accent.opacity(0.16) : Color.primary.opacity(0.07))
            )
            .overlay(
                Capsule()
                    .stroke(
                        isHovering ? SoundUI.accent.opacity(0.40) : Color.primary.opacity(0.16),
                        lineWidth: 0.75
                    )
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottomLeading) {
            DeviceMenuAnchor(store: anchorStore)
                .frame(width: 1, height: 1)
                .allowsHitTesting(false)
        }
        .onHover { hovering in
            if hovering, !isHovering {
                NSCursor.pointingHand.push()
            } else if !hovering, isHovering {
                NSCursor.pop()
            }
            isHovering = hovering
        }
        .onDisappear {
            if isHovering {
                NSCursor.pop()
                isHovering = false
            }
        }
        .animation(.easeOut(duration: 0.14), value: isHovering)
        .help(
            hasSingleDevice
                ? language.t(
                    "Connect another device to switch.",
                    id: "Sambungkan perangkat lain untuk beralih."
                )
                : selectedName
        )
        .accessibilityLabel(Text(selectedName))
        .accessibilityHint(Text(language.t("Choose an audio device", id: "Pilih perangkat audio")))
    }

    private func showMenu() {
        guard let view = anchorStore.view, view.window != nil else { return }
        let menu = NSMenu()
        menu.autoenablesItems = false
        let forwarder = DeviceMenuActionForwarder()

        func addItem(title: String, isActive: Bool, action: (() -> Void)?) {
            let item = NSMenuItem(
                title: title,
                action: action == nil ? nil : #selector(DeviceMenuActionForwarder.invoke(_:)),
                keyEquivalent: ""
            )
            item.target = forwarder
            item.state = isActive ? .on : .off
            item.isEnabled = action != nil
            if let action {
                item.tag = forwarder.actions.count
                forwarder.actions.append(action)
            }
            menu.addItem(item)
        }

        if includesDefaultOption {
            addItem(title: language.t("Default", id: "Bawaan"), isActive: selectedUID == nil) {
                onSelect(nil)
            }
            if !devices.isEmpty {
                menu.addItem(.separator())
            }
        }
        for device in devices {
            addItem(title: device.name, isActive: selectedUID == device.uid) {
                onSelect(device.uid)
            }
        }
        if hasSingleDevice {
            menu.addItem(.separator())
            addItem(
                title: language.t(
                    "Connect another device to switch",
                    id: "Sambungkan perangkat lain untuk beralih"
                ),
                isActive: false,
                action: nil
            )
        }
        // `popUp` runs the menu modally; keep the forwarder alive explicitly so
        // Release ARC cannot free the items' weak target before a click lands.
        _ = withExtendedLifetime(forwarder) {
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: 1), in: view)
        }
    }
}

/// Keeps the capsule's backing `NSView` so `NSMenu` can anchor to it without
/// mutating SwiftUI state during view updates.
private final class DeviceMenuAnchorStore {
    weak var view: NSView?
}

private struct DeviceMenuAnchor: NSViewRepresentable {
    let store: DeviceMenuAnchorStore

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        store.view = view
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        store.view = nsView
    }
}

private final class DeviceMenuActionForwarder: NSObject {
    var actions: [() -> Void] = []

    @objc func invoke(_ sender: NSMenuItem) {
        guard sender.tag >= 0, sender.tag < actions.count else { return }
        actions[sender.tag]()
    }
}

// MARK: - Background Process Pill

/// Small capsule that folds daemons and helper processes into the App Mixer.
/// Shows the hidden count while off and reads "Showing system" while on.
struct SoundBackgroundProcessPill: View {
    let hiddenCount: Int
    let isShowing: Bool
    let language: AppLanguage
    var compact: Bool = false
    let action: () -> Void

    @State private var isHovering = false

    private var title: String {
        if isShowing {
            return language.t("Showing system", id: "Sistem ditampilkan")
        }
        return compact
            ? language.t("+\(hiddenCount) system", id: "+\(hiddenCount) sistem")
            : language.t("Show system (+\(hiddenCount))", id: "Tampilkan sistem (+\(hiddenCount))")
    }

    private var helpText: String {
        isShowing
            ? language.t("Hide system & helper processes", id: "Sembunyikan proses sistem & helper")
            : language.t("Show system & helper processes", id: "Tampilkan proses sistem & helper")
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3.5) {
                Image(systemName: isShowing ? "checkmark.circle.fill" : "gearshape.2.fill")
                    .font(.system(size: 8.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 9.5, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize()
            }
            .foregroundStyle(isShowing ? SoundUI.accent : Color.primary.opacity(0.74))
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(
                Capsule()
                    .fill(isShowing ? SoundUI.accent.opacity(0.15) : Color.primary.opacity(0.06))
            )
            .overlay(
                Capsule()
                    .stroke(
                        isShowing
                            ? SoundUI.accent.opacity(0.36)
                            : (isHovering ? Color.primary.opacity(0.24) : Color.primary.opacity(0.11)),
                        lineWidth: 0.75
                    )
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help(helpText)
        .accessibilityLabel(Text(title))
        .accessibilityHint(Text(helpText))
    }
}

// MARK: - Shared App Mixer Row

/// One application in the mixer: icon, live VU meter, output routing,
/// tactile volume/boost slider, reset, solo and mute.
struct SoundAppMixerRow: View {
    let entry: AppAudioEntry
    let language: AppLanguage
    let outputDevices: [AudioDeviceInfo]
    let maxVolumeMultiplier: Double
    var isDimmed: Bool = false
    let onVolume: (Double) -> Void
    let onToggleMute: () -> Void
    let onToggleSolo: () -> Void
    let onReset: () -> Void
    let onSelectOutput: (String?) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovering = false

    private var isPlaying: Bool { entry.isPlayingAudio || entry.audioLevel > 0.004 }

    private var rowFill: Color {
        if entry.isSolo {
            return SoundUI.amber.opacity(colorScheme == .light ? 0.10 : 0.09)
        }
        if isPlaying {
            return SoundUI.accent.opacity(colorScheme == .light ? 0.055 : 0.06)
        }
        return colorScheme == .light ? Color.black.opacity(0.035) : Color.primary.opacity(0.045)
    }

    private var rowStroke: Color {
        if entry.isSolo {
            return SoundUI.amber.opacity(0.34)
        }
        if isPlaying {
            return SoundUI.accent.opacity(0.22)
        }
        return Color.primary.opacity(0.08)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                appIcon
                VStack(alignment: .leading, spacing: 3.5) {
                    HStack(spacing: 5) {
                        Text(entry.appName)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(Color.primary.opacity(0.92))
                            .lineLimit(1)
                        if entry.isMuted {
                            Image(systemName: "speaker.slash.fill")
                                .font(.system(size: 8.5, weight: .semibold))
                                .foregroundStyle(SoundUI.coral)
                        }
                        Spacer(minLength: 4)
                        if isPlaying {
                            FloewVUMeter(level: entry.audioLevel, isBoosted: entry.isBoosted)
                        }
                    }
                    HStack(spacing: 5) {
                        FloewDeviceMenu(
                            devices: outputDevices,
                            selectedUID: entry.outputDeviceUID,
                            language: language,
                            maxLabelWidth: 78,
                            includesDefaultOption: true,
                            onSelect: onSelectOutput
                        )
                        if entry.isOutputUnavailable {
                            Text(language.t("Unavailable", id: "Tidak tersedia"))
                                .font(.system(size: 8.5, weight: .semibold))
                                .foregroundStyle(SoundUI.amber)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background(Capsule().fill(SoundUI.amber.opacity(0.16)))
                        }
                    }
                }
            }
            if entry.isOutputUnavailable {
                Text(
                    language.t(
                        "Using default until this device returns.",
                        id: "Memakai perangkat bawaan sampai perangkat ini kembali."
                    )
                )
                .font(.system(size: 9.5))
                .foregroundStyle(SoundUI.amber.opacity(0.9))
                .lineLimit(1)
                .padding(.leading, 32)
            }
            HStack(spacing: 6) {
                FloewVolumeSlider(
                    value: Binding(
                        get: { entry.volume },
                        set: { onVolume($0) }
                    ),
                    range: 0...maxVolumeMultiplier,
                    accent: SoundUI.accent,
                    accessibilityTitle: language.t("\(entry.appName) volume", id: "Volume \(entry.appName)")
                )
                .opacity(entry.isMuted ? 0.45 : 1)
                percentageLabel
                resetButton
                soloButton
                muteButton
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(rowFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(rowStroke, lineWidth: 0.75)
        )
        .opacity(isDimmed ? 0.62 : 1)
        .animation(.easeOut(duration: 0.16), value: isDimmed)
        .animation(.easeOut(duration: 0.16), value: entry.isSolo)
        .onHover { hovering in
            isHovering = hovering
        }
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(
                    isHovering ? Color.primary.opacity(0.14) : Color.clear,
                    lineWidth: 0.75
                )
        )
    }

    @ViewBuilder
    private var appIcon: some View {
        if let image = AppIconCache.icon(for: entry.bundleID) {
            Image(nsImage: image)
                .resizable()
                .frame(width: 24, height: 24)
        } else {
            Image(systemName: "app.fill")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .frame(width: 24, height: 24)
        }
    }

    private var percentageLabel: some View {
        HStack(spacing: 1) {
            if entry.isBoosted {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 8, weight: .bold))
            }
            Text("\(entry.volumePercent)%")
                .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
        }
        .foregroundStyle(entry.isBoosted ? SoundUI.amber : Color.secondary)
        .frame(minWidth: 40, alignment: .trailing)
        .contentTransition(.numericText())
    }

    private var resetButton: some View {
        Button(action: onReset) {
            Image(systemName: "arrow.counterclockwise")
                .font(.system(size: 8.5, weight: .bold))
                .foregroundStyle(Color.primary.opacity(0.7))
                .frame(width: 16, height: 16)
                .background(
                    Circle()
                        .fill(Color.primary.opacity(0.07))
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .opacity(entry.volumePercent == 100 ? 0 : 1)
        .allowsHitTesting(entry.volumePercent != 100)
        .accessibilityHidden(entry.volumePercent == 100)
        .help(language.t("Reset \(entry.appName) to 100%", id: "Reset \(entry.appName) ke 100%"))
    }

    private var soloButton: some View {
        Button(action: onToggleSolo) {
            Text("S")
                .font(.system(size: 9, weight: .heavy))
                .foregroundStyle(entry.isSolo ? Color.black.opacity(0.82) : Color.primary.opacity(0.72))
                .frame(width: 17, height: 17)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(entry.isSolo ? SoundUI.amber : Color.primary.opacity(0.07))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .stroke(
                            entry.isSolo ? SoundUI.amber.opacity(0.9) : Color.primary.opacity(0.11),
                            lineWidth: 0.75
                        )
                )
                .contentShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(
            entry.isSolo
                ? language.t("Clear Solo for \(entry.appName)", id: "Hapus Solo untuk \(entry.appName)")
                : language.t("Solo \(entry.appName)", id: "Solo \(entry.appName)")
        )
    }

    private var muteButton: some View {
        Button(action: onToggleMute) {
            Image(systemName: entry.isMuted ? "speaker.slash.fill" : "speaker.wave.1.fill")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(entry.isMuted ? SoundUI.coral : Color.primary.opacity(0.72))
                .frame(width: 17, height: 17)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(entry.isMuted ? SoundUI.coral.opacity(0.14) : Color.primary.opacity(0.07))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .stroke(
                            entry.isMuted ? SoundUI.coral.opacity(0.32) : Color.primary.opacity(0.11),
                            lineWidth: 0.75
                        )
                )
                .contentShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(
            entry.isMuted
                ? language.t("Unmute \(entry.appName)", id: "Aktifkan suara \(entry.appName)")
                : language.t("Mute \(entry.appName)", id: "Bisukan \(entry.appName)")
        )
    }
}

// MARK: - Permission Onboarding

/// Inline System Audio Recording onboarding shown when the process-tap
/// permission has not been granted yet.
struct SoundPermissionCard: View {
    let language: AppLanguage
    let onEnable: () -> Void
    let onOpenSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "waveform.badge.mic")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(SoundUI.accent)
                Text(language.t("Mix per app without virtual drivers", id: "Mix per aplikasi tanpa driver virtual"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Color.primary.opacity(0.92))
            }
            Text(
                language.t(
                    "System Audio Recording lets Floew control each app's volume and output. Nothing is recorded or stored.",
                    id: "System Audio Recording memungkinkan Floew mengatur volume dan keluaran tiap aplikasi. Tidak ada yang direkam atau disimpan."
                )
            )
            .font(.system(size: 10.5))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 9) {
                Button(action: onEnable) {
                    HStack(spacing: 4) {
                        Image(systemName: "waveform")
                            .font(.system(size: 9, weight: .semibold))
                        Text(language.t("Enable Per-App Volume", id: "Aktifkan Volume per Aplikasi"))
                            .font(.system(size: 10.5, weight: .semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5.5)
                    .background(
                        Capsule()
                            .fill(SoundUI.accent)
                    )
                    .shadow(color: SoundUI.accent.opacity(0.35), radius: 5, y: 1)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                Button(action: onOpenSettings) {
                    Text(language.t("System Settings", id: "Pengaturan Sistem"))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(SoundUI.accent)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 1)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(SoundUI.accent.opacity(0.065))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(SoundUI.accent.opacity(0.22), lineWidth: 0.75)
        )
    }
}

// MARK: - Error Banner

struct SoundErrorBanner: View {
    let message: String
    let language: AppLanguage
    let onDismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(SoundUI.coral)
                .padding(.top, 1)
            Text(message)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(Color.primary.opacity(0.92))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(language.t("Dismiss", id: "Tutup"))
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(SoundUI.coral.opacity(0.12))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(SoundUI.coral.opacity(0.28), lineWidth: 0.75)
        )
    }
}

// MARK: - Popover

/// Sound Studio panel rendered inside Floew's menu bar popover.
struct SoundPopoverCard<Controller: SoundStudioManaging>: View {
    @ObservedObject var controller: Controller
    @Binding var config: SoundConfig
    let language: AppLanguage
    var isVisibleTab: Bool = true
    let onOpenSettings: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var showOptions = false
    @State private var hoveringFooter = false
    @State private var hoveringOptions = false

    private var outputDevices: [AudioDeviceInfo] {
        controller.outputDevices.filter(\.isOutput)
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

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let message = controller.lastError {
                SoundErrorBanner(message: message, language: language) {
                    controller.clearError()
                }
            }
            hardwareDeck
            mixerHeader
            mixerBody
            optionsSection
            popoverDivider
            settingsFooterButton
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(SettingsTheme.surfaceFill(for: colorScheme))
                .shadow(
                    color: SettingsTheme.surfaceShadow(for: colorScheme),
                    radius: colorScheme == .light ? 5 : 0,
                    x: 0,
                    y: colorScheme == .light ? 1.5 : 0
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(SettingsTheme.surfaceStroke(for: colorScheme), lineWidth: 0.75)
        )
        .onAppear {
            controller.isObservingLevels = isVisibleTab
            if isVisibleTab {
                controller.refreshAll()
            }
        }
        .onChange(of: isVisibleTab) { _, visible in
            controller.isObservingLevels = visible
            if visible {
                controller.refreshAll()
            }
        }
        .onDisappear {
            controller.isObservingLevels = false
        }
    }

    // MARK: Hardware Deck

    private var hardwareDeck: some View {
        VStack(spacing: 8) {
            outputRow
            miniDivider
            systemSoundsRow
            miniDivider
            microphoneRow
        }
        .padding(9)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.035))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.primary.opacity(0.07), lineWidth: 0.75)
        )
    }

    private var outputRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Button {
                    controller.toggleMasterMute()
                } label: {
                    Image(systemName: controller.isMasterMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(controller.isMasterMuted ? SoundUI.coral : SoundUI.accent)
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(Color.primary.opacity(0.06)))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(
                    controller.isMasterMuted
                        ? language.t("Unmute output", id: "Aktifkan keluaran")
                        : language.t("Mute output", id: "Bisukan keluaran")
                )
                Text(language.t("Output", id: "Keluaran"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Color.primary.opacity(0.9))
                Spacer(minLength: 6)
                percentageLabel(controller.masterVolume)
            }
            HStack(spacing: 8) {
                FloewDeviceMenu(
                    devices: outputDevices,
                    selectedUID: controller.selectedOutputDeviceUID,
                    language: language,
                    maxLabelWidth: 84,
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
                    accessibilityTitle: language.t("Output volume", id: "Volume keluaran")
                )
                .opacity(controller.isMasterMuted ? 0.45 : 1)
            }
        }
    }

    private var systemSoundsRow: some View {
        HStack(spacing: 6) {
            Image(systemName: "bell.fill")
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(SoundUI.accent.opacity(0.9))
                .frame(width: 20, height: 20)
            Text(language.t("System sounds", id: "Suara sistem"))
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Color.primary.opacity(0.86))
            Spacer(minLength: 6)
            FloewDeviceMenu(
                devices: outputDevices,
                selectedUID: controller.selectedSystemSoundDeviceUID,
                language: language,
                maxLabelWidth: 84,
                includesDefaultOption: false
            ) { uid in
                if let uid {
                    controller.selectSystemSoundDevice(uid: uid)
                }
            }
        }
    }

    private var microphoneRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Button {
                    controller.toggleInputMute()
                } label: {
                    Image(systemName: controller.isInputMuted ? "mic.slash.fill" : "mic.fill")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(controller.isInputMuted ? SoundUI.coral : SoundUI.accent)
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(Color.primary.opacity(0.06)))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(
                    controller.isInputMuted
                        ? language.t("Unmute microphone", id: "Aktifkan mikrofon")
                        : language.t("Mute microphone", id: "Bisukan mikrofon")
                )
                Text(language.t("Microphone", id: "Mikrofon"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Color.primary.opacity(0.9))
                Spacer(minLength: 6)
                percentageLabel(controller.inputVolume)
            }
            HStack(spacing: 8) {
                FloewDeviceMenu(
                    devices: controller.inputDevices.filter(\.isInput),
                    selectedUID: controller.selectedInputDeviceUID,
                    language: language,
                    maxLabelWidth: 84,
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
                    accessibilityTitle: language.t("Microphone volume", id: "Volume mikrofon")
                )
                .opacity(controller.isInputMuted ? 0.45 : 1)
            }
        }
    }

    // MARK: Mixer

    private var mixerHeader: some View {
        HStack(spacing: 6) {
            Text(language.t("App Mixer", id: "Mixer Aplikasi"))
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(.primary)
            if playingCount > 0 {
                Text(language.t("\(playingCount) playing", id: "\(playingCount) berbunyi"))
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(SoundUI.emerald)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(SoundUI.emerald.opacity(0.14)))
            }
            if hiddenBackgroundCount > 0 || config.showBackgroundProcesses {
                SoundBackgroundProcessPill(
                    hiddenCount: hiddenBackgroundCount,
                    isShowing: config.showBackgroundProcesses,
                    language: language,
                    compact: true
                ) {
                    withAnimation(.easeOut(duration: 0.16)) {
                        config.showBackgroundProcesses.toggle()
                    }
                }
            }
            Spacer(minLength: 4)
            if let soloID = controller.soloedBundleID {
                let soloName = controller.appEntries.first { $0.bundleID == soloID }?.appName
                Button {
                    controller.toggleAppSolo(bundleID: soloID)
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "person.wave.2.fill")
                            .font(.system(size: 8.5, weight: .semibold))
                        Text(language.t("Solo active", id: "Solo aktif"))
                            .font(.system(size: 9.5, weight: .semibold))
                        Image(systemName: "xmark")
                            .font(.system(size: 7.5, weight: .bold))
                    }
                    .foregroundStyle(SoundUI.amber)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2.5)
                    .background(Capsule().fill(SoundUI.amber.opacity(0.15)))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(
                    language.t(
                        "Clear Solo\(soloName.map { " for \($0)" } ?? "")",
                        id: "Hapus Solo\(soloName.map { " untuk \($0)" } ?? "")"
                    )
                )
            }
        }
    }

    @ViewBuilder
    private var mixerBody: some View {
        if !controller.supportsPerAppMixing {
            unsupportedBanner
        } else if !controller.hasAudioCapturePermission {
            SoundPermissionCard(
                language: language,
                onEnable: { controller.requestAudioCapturePermission() },
                onOpenSettings: { controller.openAudioCaptureSettings() }
            )
        } else if visibleApps.isEmpty {
            emptyState
        } else {
            appList
        }
    }

    private var unsupportedBanner: some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "info.circle.fill")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.top, 0.5)
            Text(
                language.t(
                    "Per-app mixing requires macOS 14.2 or later. Master output, system sounds and microphone still work.",
                    id: "Mixer per aplikasi butuh macOS 14.2 atau lebih baru. Keluaran utama, suara sistem, dan mikrofon tetap berfungsi."
                )
            )
            .font(.system(size: 10.5))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 0.75)
        )
    }

    private var emptyState: some View {
        VStack(spacing: 4) {
            Image(systemName: "speaker.slash")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.tertiary)
            Text(language.t("No apps are making sound", id: "Tidak ada aplikasi yang berbunyi"))
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Color.primary.opacity(0.8))
            Text(language.t("Play audio in any app and it appears here.", id: "Putar audio di aplikasi mana pun, nanti muncul di sini."))
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.primary.opacity(0.035))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(Color.primary.opacity(0.07), lineWidth: 0.75)
        )
    }

    @ViewBuilder
    private var appList: some View {
        if visibleApps.count > 4 {
            ScrollView(.vertical, showsIndicators: true) {
                LazyVStack(spacing: 6) {
                    ForEach(visibleApps) { entry in
                        appRow(for: entry)
                    }
                }
                .padding(.vertical, 1)
            }
            .frame(height: SoundUI.listMaxHeight)
            .scrollBounceBehavior(.basedOnSize)
        } else {
            VStack(spacing: 6) {
                ForEach(visibleApps) { entry in
                    appRow(for: entry)
                }
            }
        }
    }

    private func appRow(for entry: AppAudioEntry) -> some View {
        SoundAppMixerRow(
            entry: entry,
            language: language,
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

    // MARK: Options & Footer

    private var optionsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(.easeOut(duration: 0.16)) {
                    showOptions.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Text(language.t("Options", id: "Opsi"))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Color.primary.opacity(0.86))
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(showOptions ? 90 : 0))
                }
                .padding(.vertical, 2)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering in
                hoveringOptions = hovering
            }
            .opacity(hoveringOptions ? 1.0 : 0.9)
            if showOptions {
                VStack(alignment: .leading, spacing: 9) {
                    compactToggle(
                        title: language.t("Show idle apps", id: "Tampilkan aplikasi diam"),
                        isOn: $config.showIdleApps
                    )
                    compactToggle(
                        title: language.t("Show system & helpers", id: "Tampilkan sistem & helper"),
                        isOn: $config.showBackgroundProcesses
                    )
                    VStack(alignment: .leading, spacing: 5) {
                        Text(language.t("Boost cap", id: "Batas boost"))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color.primary.opacity(0.86))
                        boostSelector
                    }
                    Button {
                        controller.resetAllApps()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.counterclockwise")
                                .font(.system(size: 9, weight: .semibold))
                            Text(language.t("Reset all apps to 100%", id: "Reset semua aplikasi ke 100%"))
                                .font(.system(size: 10.5, weight: .medium))
                        }
                        .foregroundStyle(Color.primary.opacity(0.78))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 2)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private var boostSelector: some View {
        HStack(spacing: 4) {
            ForEach([100, 150, 200], id: \.self) { cap in
                let isSelected = config.maxBoostPercent == cap
                Button {
                    config.maxBoostPercent = cap
                } label: {
                    Text("\(cap)%")
                        .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(isSelected ? .white : Color.primary.opacity(0.8))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(isSelected ? SoundUI.accent : Color.primary.opacity(0.07))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .stroke(
                                    isSelected ? Color.white.opacity(0.18) : Color.primary.opacity(0.09),
                                    lineWidth: 0.75
                                )
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
                .help(language.t("Limit boost to \(cap)%", id: "Batasi boost ke \(cap)%"))
            }
        }
    }

    private func compactToggle(title: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 11.5))
                .foregroundStyle(Color.primary.opacity(0.88))
                .lineLimit(1)
            Spacer(minLength: 6)
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
                .tint(SoundUI.accent)
        }
    }

    private var settingsFooterButton: some View {
        Button(action: onOpenSettings) {
            HStack {
                Text(language.t("Sound settings", id: "Pengaturan Suara"))
                    .font(.system(size: 11.5, weight: .medium))
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .foregroundStyle(hoveringFooter ? Color.primary : Color.primary.opacity(0.86))
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            hoveringFooter = hovering
        }
        .accessibilityLabel(language.t("Open Sound settings", id: "Buka Pengaturan Suara"))
    }

    private var popoverDivider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.09))
            .frame(height: 0.75)
    }

    private var miniDivider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.06))
            .frame(height: 0.75)
    }

    private func percentageLabel(_ value: Double) -> some View {
        Text("\(Int((value * 100).rounded()))%")
            .font(.system(size: 10, weight: .semibold).monospacedDigit())
            .foregroundStyle(.secondary)
            .contentTransition(.numericText())
    }
}

// MARK: - App Icon Cache

/// Lightweight in-memory cache so the mixer does not hit the file system on every
/// VU-meter redraw (~20 Hz while audio is playing).
@MainActor
private enum AppIconCache {
    private static var icons: [String: NSImage] = [:]
    private static var misses: Set<String> = []

    static func icon(for bundleID: String) -> NSImage? {
        if let cached = icons[bundleID] {
            return cached
        }
        if misses.contains(bundleID) {
            return nil
        }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            misses.insert(bundleID)
            return nil
        }
        let image = NSWorkspace.shared.icon(forFile: url.path)
        icons[bundleID] = image
        return image
    }
}
